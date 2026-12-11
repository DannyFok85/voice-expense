import SwiftData
import SwiftUI

struct ContentView: View {
    var body: some View {
        TabView {
            ExpensesHomeView()
                .tabItem {
                    Label("明細", systemImage: "list.bullet.rectangle")
                }

            StatsView()
                .tabItem {
                    Label("統計", systemImage: "chart.pie.fill")
                }

            AIAssistantPlaceholderView()
                .tabItem {
                    Label("AI 助手", systemImage: "sparkles")
                }

            SettingsView()
                .tabItem {
                    Label("設定", systemImage: "gearshape.fill")
                }
        }
        .preferredColorScheme(.dark)
    }
}

struct ExpensesHomeView: View {
    @Environment(\.modelContext) private var context
    @Query(sort: \ExpenseItem.createdAt, order: .reverse) private var allExpenses: [ExpenseItem]
    @AppStorage("monthlyBudget") private var monthlyBudget: Double = 5000
    @AppStorage("currency") private var currency: String = "HK$"

    @State private var quickInput: String = ""
    @State private var selectedCategory: String = "全部"
    @State private var editingItem: ExpenseItem?

    private var monthExpenses: [ExpenseItem] {
        let cal = Calendar.current
        return allExpenses.filter { cal.isDate($0.createdAt, equalTo: .now, toGranularity: .month) }
    }

    private var filteredExpenses: [ExpenseItem] {
        if selectedCategory == "全部" { return monthExpenses }
        return monthExpenses.filter { $0.category == selectedCategory }
    }

    private var monthTotal: Double {
        monthExpenses.reduce(0) { $0 + $1.amount }
    }

    private var todayTotal: Double {
        let cal = Calendar.current
        return monthExpenses
            .filter { cal.isDateInToday($0.createdAt) }
            .reduce(0) { $0 + $1.amount }
    }

    var body: some View {
        NavigationStack {
            List {
                // Summary Card
                Section {
                    VStack(alignment: .leading, spacing: 12) {
                        HStack(alignment: .top) {
                            VStack(alignment: .leading, spacing: 4) {
                                Text("本月總消費")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                Text(formatMoney(monthTotal))
                                    .font(.system(size: 32, weight: .bold, design: .rounded))
                            }
                            Spacer()
                            VStack(alignment: .trailing, spacing: 2) {
                                Text("今日")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                                Text(formatMoney(todayTotal))
                                    .font(.subheadline.bold())
                                    .foregroundStyle(.cyan)
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(.cyan.opacity(0.15), in: RoundedRectangle(cornerRadius: 10))
                        }

                        let progress = monthlyBudget > 0 ? min(1.0, monthTotal / monthlyBudget) : 0
                        let remain = monthlyBudget - monthTotal
                        VStack(spacing: 6) {
                            HStack {
                                Text("預算進度 \(Int(progress * 100))%（\(monthExpenses.count) 筆）")
                                Spacer()
                                Text(remain >= 0 ? "剩餘 \(formatMoney(remain))" : "超支 \(formatMoney(abs(remain)))")
                                    .foregroundStyle(remain >= 0 ? .secondary : .red)
                            }
                            .font(.caption)
                            .foregroundStyle(.secondary)

                            ProgressView(value: progress)
                                .tint(remain >= 0 ? .blue : .red)
                        }
                    }
                    .padding(.vertical, 6)
                }

                // Quick Voice-Text Test Input
                Section {
                    HStack {
                        TextField("試下輸入：買左一杯奶茶30紋", text: $quickInput)
                            .submitLabel(.done)
                            .onSubmit(addQuickExpense)
                        Button("記錄", action: addQuickExpense)
                            .buttonStyle(.borderedProminent)
                            .disabled(quickInput.trimmingCharacters(in: .whitespaces).isEmpty)
                    }
                }

                // Category Filter
                Section {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            filterChip("全部")
                            ForEach(ExpenseCategory.allCases) { cat in
                                filterChip(cat.rawValue, icon: cat.icon)
                            }
                        }
                    }
                    .listRowInsets(EdgeInsets(top: 6, leading: 12, bottom: 6, trailing: 12))
                }

                // Expense List
                Section("本月明細") {
                    if filteredExpenses.isEmpty {
                        ContentUnavailableView(
                            "未有消費紀錄",
                            systemImage: "mic.fill",
                            description: Text("鎖屏對 Siri 講「用 語音記帳本 記帳」，或在上方輸入測試。")
                        )
                    } else {
                        ForEach(filteredExpenses) { item in
                            Button {
                                editingItem = item
                            } label: {
                                HStack(spacing: 12) {
                                    Text(ExpenseCategory.icon(for: item.category))
                                        .font(.title2)
                                        .frame(width: 40, height: 40)
                                        .background(.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 10))

                                    VStack(alignment: .leading, spacing: 3) {
                                        Text(item.title)
                                            .font(.body.weight(.semibold))
                                            .foregroundStyle(.primary)
                                            .lineLimit(1)
                                        HStack(spacing: 6) {
                                            Text("\(item.category) · \(item.createdAt.formatted(date: .abbreviated, time: .shortened))")
                                                .font(.caption)
                                                .foregroundStyle(.secondary)
                                            if item.source == "siri" {
                                                Text("Siri")
                                                    .font(.caption2.bold())
                                                    .padding(.horizontal, 6)
                                                    .padding(.vertical, 1)
                                                    .background(.cyan.opacity(0.2), in: Capsule())
                                                    .foregroundStyle(.cyan)
                                            }
                                        }
                                    }

                                    Spacer()

                                    Text("-\(formatMoney(item.amount))")
                                        .font(.body.bold())
                                        .foregroundStyle(.primary)
                                }
                            }
                        }
                        .onDelete(perform: deleteItems)
                    }
                }
            }
            .navigationTitle("語音記帳本")
            .sheet(item: $editingItem) { item in
                EditExpenseSheet(item: item)
            }
        }
    }

    private func filterChip(_ name: String, icon: String = "") -> some View {
        let active = selectedCategory == name
        return Button {
            selectedCategory = name
        } label: {
            Text(icon.isEmpty ? name : "\(icon) \(name)")
                .font(.caption.weight(.medium))
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(active ? Color.blue : Color.white.opacity(0.08), in: Capsule())
                .foregroundStyle(active ? .white : .secondary)
        }
        .buttonStyle(.plain)
    }

    private func addQuickExpense() {
        let trimmed = quickInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        let parsed = LocalExpenseParser().parse(trimmed)
        let item = ExpenseItem(
            amount: parsed.amount,
            title: parsed.title,
            category: parsed.category,
            rawText: parsed.rawText,
            source: "manual"
        )
        context.insert(item)
        quickInput = ""
    }

    private func deleteItems(at offsets: IndexSet) {
        for idx in offsets {
            context.delete(filteredExpenses[idx])
        }
    }

    private func formatMoney(_ value: Double) -> String {
        if value.truncatingRemainder(dividingBy: 1) == 0 {
            return "\(currency)\(Int(value))"
        }
        return "\(currency)\(String(format: "%.2f", value))"
    }
}

struct EditExpenseSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @Bindable var item: ExpenseItem

    var body: some View {
        NavigationStack {
            Form {
                TextField("項目名稱", text: $item.title)
                TextField("金額", value: $item.amount, format: .number)
                    .keyboardType(.decimalPad)
                Picker("分類", selection: $item.category) {
                    ForEach(ExpenseCategory.allCases) { cat in
                        Text("\(cat.icon) \(cat.rawValue)").tag(cat.rawValue)
                    }
                }
                TextField("備註", text: $item.notes)

                if !item.rawText.isEmpty {
                    Section("原始語音") {
                        Text(item.rawText)
                            .foregroundStyle(.secondary)
                    }
                }

                Section {
                    Button("刪除此筆消費", role: .destructive) {
                        context.delete(item)
                        dismiss()
                    }
                }
            }
            .navigationTitle("編輯消費")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { dismiss() }
                }
            }
        }
    }
}

struct StatsView: View {
    @Query(sort: \ExpenseItem.createdAt, order: .reverse) private var allExpenses: [ExpenseItem]
    @AppStorage("currency") private var currency: String = "HK$"

    private var monthExpenses: [ExpenseItem] {
        let cal = Calendar.current
        return allExpenses.filter { cal.isDate($0.createdAt, equalTo: .now, toGranularity: .month) }
    }

    private var total: Double {
        monthExpenses.reduce(0) { $0 + $1.amount }
    }

    private var byCategory: [(category: String, total: Double, count: Int)] {
        let grouped = Dictionary(grouping: monthExpenses, by: \.category)
        return grouped
            .map { (category: $0.key, total: $0.value.reduce(0) { $0 + $1.amount }, count: $0.value.count) }
            .sorted { $0.total > $1.total }
    }

    var body: some View {
        NavigationStack {
            List {
                Section("本月分類佔比") {
                    if byCategory.isEmpty {
                        Text("暫無統計資料").foregroundStyle(.secondary)
                    } else {
                        ForEach(byCategory, id: \.category) { row in
                            let ratio = total > 0 ? row.total / total : 0
                            VStack(alignment: .leading, spacing: 6) {
                                HStack {
                                    Text("\(ExpenseCategory.icon(for: row.category)) \(row.category) (\(row.count)筆)")
                                    Spacer()
                                    Text("\(currency)\(String(format: "%.0f", row.total)) · \(Int(ratio * 100))%")
                                        .bold()
                                }
                                .font(.subheadline)
                                ProgressView(value: ratio)
                                    .tint(.cyan)
                            }
                            .padding(.vertical, 4)
                        }
                    }
                }
            }
            .navigationTitle("消費統計")
        }
    }
}

struct AIAssistantPlaceholderView: View {
    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 16) {
                Text("Phase 2 即將連通")
                    .font(.caption.bold())
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(.blue.opacity(0.2), in: Capsule())
                    .foregroundStyle(.blue)

                Text("伺服器 AI 財務助手")
                    .font(.title2.bold())

                Text("後期連通你的伺服器 AI 後，你可以直接在這裡問任何消費問題，AI 亦會自動幫語音記帳做精準分類同拆單。")
                    .foregroundStyle(.secondary)

                VStack(alignment: .leading, spacing: 10) {
                    Text("「我今個月飲奶茶洗咗幾多錢？」")
                    Text("「幫我分析今個月邊類洗得最多」")
                    Text("「上星期五食飯同搭車總共幾錢？」")
                }
                .font(.subheadline)
                .padding()
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 14))

                Spacer()
            }
            .padding()
            .navigationTitle("AI 助手")
        }
    }
}

struct SettingsView: View {
    @AppStorage("monthlyBudget") private var monthlyBudget: Double = 5000
    @AppStorage("currency") private var currency: String = "HK$"

    var body: some View {
        NavigationStack {
            Form {
                Section("偏好設定") {
                    HStack {
                        Text("每月預算")
                        Spacer()
                        TextField("5000", value: $monthlyBudget, format: .number)
                            .keyboardType(.numberPad)
                            .multilineTextAlignment(.trailing)
                    }
                    Picker("幣別", selection: $currency) {
                        Text("HK$ (港幣)").tag("HK$")
                        Text("NT$ (台幣)").tag("NT$")
                        Text("¥ (人民幣)").tag("¥")
                        Text("$ (通用)").tag("$")
                    }
                }

                Section("鎖屏 Siri 語音記帳說明") {
                    Text("安裝後直接鎖屏對 iPhone 講：\n「Hey Siri，用 語音記帳本 記帳」\n等 Siri 問你後直接講：「買左一杯奶茶30蚊」即可在背景自動記錄，免解鎖、免開 App。")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
            .navigationTitle("設定")
        }
    }
}
