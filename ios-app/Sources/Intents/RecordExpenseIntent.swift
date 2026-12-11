import AppIntents
import Foundation
import SwiftData

@MainActor
enum ExpenseStore {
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
    static var description = IntentDescription("免解鎖直接用語音記錄一筆或多筆消費，支援尋日補記。")
    static var openAppWhenRun: Bool = false

    @Parameter(
        title: "消費內容",
        description: "例如：買左一杯奶茶30蚊同埋搭的士85蚊",
        requestValueDialog: IntentDialog("請問買咗咩同幾錢？")
    )
    var utterance: String

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let parser = LocalExpenseParser()
        let items = parser.parseMultiple(utterance)
        let context = ExpenseStore.sharedContainer.mainContext
        let currency = UserDefaults.standard.string(forKey: "currency") ?? "HK$"

        guard !items.isEmpty else {
            return .result(dialog: IntentDialog("聽唔清楚，請再講一次。"))
        }

        for parsed in items {
            let item = ExpenseItem(
                amount: parsed.amount,
                title: parsed.title,
                category: parsed.category,
                rawText: parsed.rawText,
                source: "siri",
                createdAt: parsed.date
            )
            context.insert(item)
        }
        try context.save()

        if items.count == 1, let first = items.first {
            let amt = formatAmt(first.amount)
            if first.amount > 0 {
                return .result(dialog: IntentDialog("已記錄：\(first.title)，\(currency)\(amt)（\(first.category)）"))
            }
            return .result(dialog: IntentDialog("已記錄：\(first.title)，但未偵測到金額，請稍後補填。"))
        } else {
            let sum = items.reduce(0) { $0 + $1.amount }
            return .result(dialog: IntentDialog("已自動拆單記錄 \(items.count) 筆消費，合共 \(currency)\(formatAmt(sum))。"))
        }
    }

    private func formatAmt(_ value: Double) -> String {
        value.truncatingRemainder(dividingBy: 1) == 0 ? String(Int(value)) : String(format: "%.2f", value)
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
        let monthItems = all.filter { cal.isDate($0.createdAt, equalTo: .now, toGranularity: .month) }
        let todayTotal = monthItems.filter { cal.isDateInToday($0.createdAt) }.reduce(0) { $0 + $1.amount }
        let monthTotal = monthItems.reduce(0) { $0 + $1.amount }

        let currency = UserDefaults.standard.string(forKey: "currency") ?? "HK$"
        let budget = UserDefaults.standard.double(forKey: "monthlyBudget")
        let activeBudget = budget > 0 ? budget : 5000
        let remain = activeBudget - monthTotal

        let todayStr = todayTotal.truncatingRemainder(dividingBy: 1) == 0 ? String(Int(todayTotal)) : String(format: "%.2f", todayTotal)
        let monthStr = monthTotal.truncatingRemainder(dividingBy: 1) == 0 ? String(Int(monthTotal)) : String(format: "%.2f", monthTotal)
        let remainStr = abs(remain).truncatingRemainder(dividingBy: 1) == 0 ? String(Int(abs(remain))) : String(format: "%.2f", abs(remain))

        let budgetNote = remain >= 0 ? "預算剩餘 \(currency)\(remainStr)" : "已超支 \(currency)\(remainStr)"
        return .result(dialog: IntentDialog("今日消費 \(currency)\(todayStr)，本月共 \(monthItems.count) 筆合共 \(currency)\(monthStr)，\(budgetNote)。"))
    }
}

struct VoiceExpenseShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: RecordExpenseIntent(),
            phrases: [
                "用 \(.applicationName) 記帳",
                "用 \(.applicationName) 記錄消費",
                "在 \(.applicationName) 記低消費"
            ],
            shortTitle: "語音記帳",
            systemImageName: "mic.fill"
        )
        AppShortcut(
            intent: QueryExpenseIntent(),
            phrases: [
                "用 \(.applicationName) 查帳",
                "問 \(.applicationName) 洗咗幾多錢"
            ],
            shortTitle: "語音查帳",
            systemImageName: "chart.bar.fill"
        )
    }
}
