import AppIntents
import Foundation
import SwiftData

@MainActor
enum ExpenseStore {
    static func allocation(_ context: ModelContext, _ entries: [ExpenseItem]) -> MonthlyAllocation? {
        guard UserDefaults.standard.bool(forKey: "planEnabled"),
              let bills = try? context.fetch(FetchDescriptor<RecurringExpense>()) else { return nil }
        return MonthlyAllocation.current(bills: bills, entries: entries)
    }

    static let sharedContainer: ModelContainer = {
        let schema = Schema([ExpenseItem.self, RecurringExpense.self])
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: false)
        do {
            return try ModelContainer(for: schema, configurations: [config])
        } catch {
            fatalError("無法建立 SwiftData 資料庫: \(error)")
        }
    }()
}

struct RecordExpenseIntent: AppIntent {
    static var title: LocalizedStringResource = "記錄消費"
    static var description = IntentDescription("免解鎖直接用語音記錄一筆或多筆消費，支援AA、外幣換算、標籤與尋日補記。")
    static var openAppWhenRun: Bool = false

    @Parameter(
        title: "消費內容",
        description: "例如：豬肉48蚊菜心15蚊、食飯450蚊AA三人、搭的士85蚊報銷",
        requestValueDialog: IntentDialog("請問買咗咩同幾錢？")
    )
    var utterance: String

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<String> & ProvidesDialog {
        let context = ExpenseStore.sharedContainer.mainContext
        let currency = UserDefaults.standard.string(forKey: "currency") ?? "HK$"
        let trimmed = utterance.trimmingCharacters(in: .whitespacesAndNewlines)

        guard !trimmed.isEmpty else {
            let msg = "聽唔清楚，請再講一次。"
            return .result(value: msg, dialog: IntentDialog("\(msg)"))
        }

        // 1. All-in-One: Undo command
        if OfflineFinanceQA.isUndoCommand(trimmed) {
            var desc = FetchDescriptor<ExpenseItem>(sortBy: [SortDescriptor(\.createdAt, order: .reverse)])
            desc.fetchLimit = 1
            if let latest = try? context.fetch(desc).first {
                let msg = "已取消上一筆：\(latest.title)（\(currency)\(formatAmt(latest.amount))）。"
                context.delete(latest)
                try? context.save()
                return .result(value: msg, dialog: IntentDialog("\(msg)"))
            }
            let msg = "目前沒有可取消的消費紀錄。"
            return .result(value: msg, dialog: IntentDialog("\(msg)"))
        }

        // 2. All-in-One: Question / Query command (Direct AI -> Cloud AI -> Offline QA)
        if OfflineFinanceQA.isQuestion(trimmed) {
            let all = (try? context.fetch(FetchDescriptor<ExpenseItem>(sortBy: [SortDescriptor(\.createdAt, order: .reverse)]))) ?? []
            let budget = UserDefaults.standard.double(forKey: "monthlyBudget")
            let activeBudget = ExpenseStore.allocation(context, all)?.ledgerBudget ?? (budget > 0 ? budget : 5000)
            if DirectAIService.hasAPIKey,
               let directReply = await DirectAIService.ask(question: trimmed, allExpenses: all, monthlyBudget: activeBudget, currency: currency) {
                return .result(value: directReply, dialog: IntentDialog("\(directReply)"))
            }
            let useCloudAI = UserDefaults.standard.bool(forKey: "useCloudAI")
            if useCloudAI, let aiReply = await AskAIExpenseIntent.askCloudAI(question: trimmed, all: all, budget: activeBudget, currency: currency) {
                return .result(value: aiReply, dialog: IntentDialog("\(aiReply)"))
            }
            let reply = OfflineFinanceQA.answer(question: trimmed, allExpenses: all, monthlyBudget: activeBudget, currency: currency)
            return .result(value: reply, dialog: IntentDialog("\(reply)"))
        }

        // 3. Default: Expense / Income logging (with 5-second duplicate guard)
        let parser = LocalExpenseParser()
        let items = parser.parseMultiple(trimmed)
        guard !items.isEmpty else {
            let msg = "聽唔清楚，請再講一次。"
            return .result(value: msg, dialog: IntentDialog("\(msg)"))
        }

        var recentDesc = FetchDescriptor<ExpenseItem>(sortBy: [SortDescriptor(\.createdAt, order: .reverse)])
        recentDesc.fetchLimit = 5
        let recentItems = (try? context.fetch(recentDesc)) ?? []
        let now = Date.now

        var savedItems: [ParsedExpense] = []
        for parsed in items {
            let isDuplicate = recentItems.contains {
                $0.title == parsed.title
                    && abs($0.amount - parsed.amount) < 0.01
                    && abs(now.timeIntervalSince($0.createdAt)) < 8.0
            }
            if isDuplicate { continue }
            let item = ExpenseItem(
                amount: parsed.amount,
                title: parsed.title,
                category: parsed.category,
                rawText: parsed.rawText,
                source: "siri",
                notes: parsed.notes,
                createdAt: parsed.date,
                tag: parsed.tag,
                paymentMethod: parsed.paymentMethod,
                isIncome: parsed.isIncome
            )
            context.insert(item)
            savedItems.append(parsed)
        }
        try context.save()

        let briefReply = (UserDefaults.standard.string(forKey: "voiceReplyStyle") ?? "detailed") == "brief"
        let budget = UserDefaults.standard.double(forKey: "monthlyBudget")
        let activeBudget = budget > 0 ? budget : 5000
        let allNow = (try? context.fetch(FetchDescriptor<ExpenseItem>())) ?? []
        let cal = Calendar.current
        let monthSpend = allNow.filter { !$0.isIncome && cal.isDate($0.createdAt, equalTo: .now, toGranularity: .month) }.reduce(0) { $0 + $1.amount }
        let todaySpend = allNow.filter { !$0.isIncome && cal.isDateInToday($0.createdAt) }.reduce(0) { $0 + $1.amount }
        let daysInMonth = cal.range(of: .day, in: .month, for: .now)?.count ?? 30
        let dayOfMonth = max(1, cal.component(.day, from: .now))
        let remainingDays = max(1, daysInMonth - dayOfMonth + 1)
        let dailySafe = max(0, (activeBudget - (monthSpend - todaySpend)) / Double(remainingDays))
        let todayLeft = ExpenseStore.allocation(context, allNow)?.todayLeft ?? (dailySafe - todaySpend)
        let quotaHint = todayLeft >= 0
            ? "今日仲有 \(currency)\(formatAmt(todayLeft)) 額度。"
            : "今日已超出安全額度 \(currency)\(formatAmt(abs(todayLeft)))，下一筆忍忍手！"

        let effectiveItems = savedItems.isEmpty ? items : savedItems
        if effectiveItems.count == 1, let first = effectiveItems.first {
            let amt = formatAmt(first.amount)
            if first.amount > 0 {
                let tagNote = first.tag != "個人" ? " #\(first.tag)" : ""
                let msg = briefReply
                    ? "記咗 \(currency)\(amt)，\(quotaHint)"
                    : "已記錄：\(first.title)，\(currency)\(amt)（\(first.category)\(tagNote)）。\(quotaHint)"
                return .result(value: msg, dialog: IntentDialog("\(msg)"))
            }
            let msg = "已記錄：\(first.title)，但未偵測到金額，請稍後補填。"
            return .result(value: msg, dialog: IntentDialog("\(msg)"))
        } else {
            let sum = effectiveItems.reduce(0) { $0 + $1.amount }
            let msg = briefReply
                ? "記咗 \(effectiveItems.count) 筆共 \(currency)\(formatAmt(sum))，\(quotaHint)"
                : "已自動拆單記錄 \(effectiveItems.count) 筆，合共 \(currency)\(formatAmt(sum))。\(quotaHint)"
            return .result(value: msg, dialog: IntentDialog("\(msg)"))
        }
    }

    private func formatAmt(_ value: Double) -> String {
        value.truncatingRemainder(dividingBy: 1) == 0 ? String(Int(value)) : String(format: "%.2f", value)
    }
}

struct UndoLastExpenseIntent: AppIntent {
    static var title: LocalizedStringResource = "取消上一筆"
    static var description = IntentDescription("刪除最近一筆記錄的消費。")
    static var openAppWhenRun: Bool = false

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let context = ExpenseStore.sharedContainer.mainContext
        var descriptor = FetchDescriptor<ExpenseItem>(sortBy: [SortDescriptor(\.createdAt, order: .reverse)])
        descriptor.fetchLimit = 1
        guard let latest = try? context.fetch(descriptor).first else {
            return .result(dialog: IntentDialog("目前沒有可取消的消費紀錄。"))
        }
        let title = latest.title
        let amount = latest.amount
        let currency = UserDefaults.standard.string(forKey: "currency") ?? "HK$"
        let amtStr = amount.truncatingRemainder(dividingBy: 1) == 0 ? String(Int(amount)) : String(format: "%.2f", amount)

        context.delete(latest)
        try? context.save()
        return .result(dialog: IntentDialog("已取消上一筆：\(title)（\(currency)\(amtStr)）。"))
    }
}

struct QueryExpenseIntent: AppIntent {
    static var title: LocalizedStringResource = "查詢消費"
    static var description = IntentDescription("語音查詢今日與本月消費總額及剩餘預算。")
    static var openAppWhenRun: Bool = false

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let context = ExpenseStore.sharedContainer.mainContext
        let descriptor = FetchDescriptor<ExpenseItem>()
        let all = (try? context.fetch(descriptor)) ?? []

        let cal = Calendar.current
        let monthItems = all.filter { !$0.isIncome && cal.isDate($0.createdAt, equalTo: .now, toGranularity: .month) }
        let todayTotal = monthItems.filter { cal.isDateInToday($0.createdAt) }.reduce(0) { $0 + $1.amount }
        let monthTotal = monthItems.reduce(0) { $0 + $1.amount }

        let currency = UserDefaults.standard.string(forKey: "currency") ?? "HK$"
        let budget = UserDefaults.standard.double(forKey: "monthlyBudget")
        let activeBudget = ExpenseStore.allocation(context, all)?.ledgerBudget ?? (budget > 0 ? budget : 5000)
        let remain = activeBudget - monthTotal

        let todayStr = todayTotal.truncatingRemainder(dividingBy: 1) == 0 ? String(Int(todayTotal)) : String(format: "%.2f", todayTotal)
        let monthStr = monthTotal.truncatingRemainder(dividingBy: 1) == 0 ? String(Int(monthTotal)) : String(format: "%.2f", monthTotal)
        let remainStr = abs(remain).truncatingRemainder(dividingBy: 1) == 0 ? String(Int(abs(remain))) : String(format: "%.2f", abs(remain))

        let budgetNote = remain >= 0 ? "預算剩餘 \(currency)\(remainStr)" : "已超支 \(currency)\(remainStr)"
        return .result(dialog: IntentDialog("今日消費 \(currency)\(todayStr)，本月共 \(monthItems.count) 筆合共 \(currency)\(monthStr)，\(budgetNote)。"))
    }
}

struct AskAIExpenseIntent: AppIntent {
    static var title: LocalizedStringResource = "問財務助手"
    static var description = IntentDescription("免開屏、免開 App，直接用語音詢問 Hermes 財務助手並語音回覆。")
    static var openAppWhenRun: Bool = false

    @Parameter(
        title: "問題",
        description: "例如：我今個月飲奶茶洗咗幾多錢？",
        requestValueDialog: IntentDialog("請問想問咩帳務問題？")
    )
    var question: String

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<String> & ProvidesDialog {
        let context = ExpenseStore.sharedContainer.mainContext
        let descriptor = FetchDescriptor<ExpenseItem>(sortBy: [SortDescriptor(\.createdAt, order: .reverse)])
        let all = (try? context.fetch(descriptor)) ?? []

        let cal = Calendar.current
        let monthItems = all.filter { cal.isDate($0.createdAt, equalTo: .now, toGranularity: .month) }
        let spending = monthItems.filter { !$0.isIncome }
        let income = monthItems.filter { $0.isIncome }
        let totalSpend = spending.reduce(0) { $0 + $1.amount }
        let totalIncome = income.reduce(0) { $0 + $1.amount }

        let currency = UserDefaults.standard.string(forKey: "currency") ?? "HK$"
        let budget = UserDefaults.standard.double(forKey: "monthlyBudget")
        let activeBudget = ExpenseStore.allocation(context, all)?.ledgerBudget ?? (budget > 0 ? budget : 5000)

        // 100% Offline instant answer by default
        let useCloudAI = UserDefaults.standard.bool(forKey: "useCloudAI")
        if !useCloudAI {
            let reply = OfflineFinanceQA.answer(question: question, allExpenses: all, monthlyBudget: activeBudget, currency: currency)
            return .result(value: reply, dialog: IntentDialog("\(reply)"))
        }

        let f = DateFormatter()
        f.dateFormat = "MM-dd HH:mm"
        var lines: [String] = [
            "幣別：\(currency)，每月預算：\(Int(activeBudget))",
            "本月總支出：\(String(format: "%.2f", totalSpend))（\(spending.count)筆），本月總收入：\(String(format: "%.2f", totalIncome))",
            "近期明細（最多80筆）："
        ]
        for item in monthItems.prefix(80) {
            let typeStr = item.isIncome ? "收入" : "支出"
            lines.append("- \(f.string(from: item.createdAt)) [\(typeStr)/\(item.category)/\(item.tag)] \(item.title): \(item.amount)")
        }
        let summary = lines.joined(separator: "\n")

        let storedURL = UserDefaults.standard.string(forKey: "aiServerURL")
            ?? "https://nova-satisfied-assumptions-genetics.trycloudflare.com"
        if let aiReply = await Self.askCloudAI(question: question, all: all, budget: activeBudget, currency: currency, overrideURL: storedURL) {
            return .result(value: aiReply, dialog: IntentDialog("\(aiReply)"))
        }
        let fallback = OfflineFinanceQA.answer(question: question, allExpenses: all, monthlyBudget: activeBudget, currency: currency)
        return .result(value: fallback, dialog: IntentDialog("\(fallback)"))
    }

    static func askCloudAI(
        question: String,
        all: [ExpenseItem],
        budget: Double,
        currency: String,
        overrideURL: String? = nil
    ) async -> String? {
        let cal = Calendar.current
        let monthItems = all.filter { cal.isDate($0.createdAt, equalTo: .now, toGranularity: .month) }
        let spending = monthItems.filter { !$0.isIncome }
        let income = monthItems.filter { $0.isIncome }
        let totalSpend = spending.reduce(0) { $0 + $1.amount }
        let totalIncome = income.reduce(0) { $0 + $1.amount }

        let f = DateFormatter()
        f.dateFormat = "MM-dd HH:mm"
        var lines: [String] = [
            "幣別：\(currency)，每月預算：\(Int(budget))",
            "本月總支出：\(String(format: "%.2f", totalSpend))（\(spending.count)筆），本月總收入：\(String(format: "%.2f", totalIncome))",
            "近期明細（最多80筆）："
        ]
        for item in monthItems.prefix(80) {
            let typeStr = item.isIncome ? "收入" : "支出"
            lines.append("- \(f.string(from: item.createdAt)) [\(typeStr)/\(item.category)/\(item.tag)] \(item.title): \(item.amount)")
        }
        let summary = lines.joined(separator: "\n")

        let storedURL = overrideURL
            ?? UserDefaults.standard.string(forKey: "aiServerURL")
            ?? "https://nova-satisfied-assumptions-genetics.trycloudflare.com"
        let base = storedURL.trimmingCharacters(in: .whitespacesAndNewlines).trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        guard let url = URL(string: "\(base)/api/ai/chat") else { return nil }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.timeoutInterval = 25
        let body: [String: String] = ["question": question, "summary": summary]
        request.httpBody = try? JSONSerialization.data(withJSONObject: body)

        guard let (data, _) = try? await URLSession.shared.data(for: request),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let rawReply = json["reply"] as? String, !rawReply.isEmpty else {
            return nil
        }
        return rawReply.replacingOccurrences(of: "**", with: "")
    }
}

struct VoiceExpenseShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: RecordExpenseIntent(),
            phrases: [
                "用 \(.applicationName) 記帳",
                "用 \(.applicationName) 記錄消費"
            ],
            shortTitle: "語音記帳",
            systemImageName: "mic.fill"
        )
        AppShortcut(
            intent: QueryExpenseIntent(),
            phrases: [
                "用 \(.applicationName) 查帳"
            ],
            shortTitle: "語音查帳",
            systemImageName: "chart.bar.fill"
        )
        AppShortcut(
            intent: UndoLastExpenseIntent(),
            phrases: [
                "用 \(.applicationName) 取消上一筆"
            ],
            shortTitle: "取消上一筆",
            systemImageName: "arrow.uturn.backward"
        )
        AppShortcut(
            intent: AskAIExpenseIntent(),
            phrases: [
                "問 \(.applicationName) 助手",
                "用 \(.applicationName) 問AI"
            ],
            shortTitle: "問財務助手",
            systemImageName: "sparkles"
        )
    }
}
