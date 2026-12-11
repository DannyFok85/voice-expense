import SwiftData
import SwiftUI

struct ContentView: View {
    @Environment(\.modelContext) private var context
    @Query private var recurringBills: [RecurringExpense]
    @State private var selectedMonth: Date = .now

    var body: some View {
        TabView {
            ExpensesHomeView(selectedMonth: $selectedMonth)
                .tabItem {
                    Label("明細", systemImage: "list.bullet.rectangle")
                }

            StatsView(selectedMonth: $selectedMonth)
                .tabItem {
                    Label("統計", systemImage: "chart.pie.fill")
                }

            AIAssistantPlaceholderView()
                .tabItem {
                    Label("AI 助手", systemImage: "sparkles")
                }

            SettingsView(selectedMonth: selectedMonth)
                .tabItem {
                    Label("設定", systemImage: "gearshape.fill")
                }
        }
        .preferredColorScheme(.dark)
        .onAppear(perform: applyDueRecurringBills)
    }

    private func applyDueRecurringBills() {
        let cal = Calendar.current
        let now = Date.now
        let currentDay = cal.component(.day, from: now)
        let ym = Self.monthKey(for: now)

        var inserted = false
        for bill in recurringBills where bill.isEnabled && bill.lastAppliedMonth != ym && currentDay >= bill.dayOfMonth {
            let item = ExpenseItem(
                amount: bill.amount,
                title: bill.title,
                category: bill.category,
                rawText: "固定帳單自動入帳",
                source: "recurring",
                createdAt: now
            )
            context.insert(item)
            bill.lastAppliedMonth = ym
            inserted = true
        }
        if inserted {
            try? context.save()
        }
    }

    static func monthKey(for date: Date) -> String {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM"
        return f.string(from: date)
    }
}

struct ExpensesHomeView: View {
    @Environment(\.modelContext) private var context
    @Query(sort: \ExpenseItem.createdAt, order: .reverse) private var allExpenses: [ExpenseItem]
    @AppStorage("monthlyBudget") private var monthlyBudget: Double = 5000
    @AppStorage("currency") private var currency: String = "HK$"

    @Binding var selectedMonth: Date
    @State private var quickInput: String = ""
    @State private var selectedCategory: String = "全部"
    @State private var searchText: String = ""
    @State private var editingItem: ExpenseItem?

    private var monthExpenses: [ExpenseItem] {
        let cal = Calendar.current
        return allExpenses.filter { cal.isDate($0.createdAt, equalTo: selectedMonth, toGranularity: .month) }
    }

    private var filteredExpenses: [ExpenseItem] {
        monthExpenses.filter { item in
            let catOK = selectedCategory == "全部" || item.category == selectedCategory
            let q = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            let searchOK = q.isEmpty
                || item.title.lowercased().contains(q)
                || item.notes.lowercased().contains(q)
                || item.category.lowercased().contains(q)
            return catOK && searchOK
        }
    }

    private var monthTotal: Double {
        monthExpenses.reduce(0) { $0 + $1.amount }
    }

    private var todayTotal: Double {
        let cal = Calendar.current
        return allExpenses
            .filter { cal.isDateInToday($0.createdAt) }
            .reduce(0) { $0 + $1.amount }
    }

    private var monthTitle: String {
        let f = DateFormatter()
        f.dateFormat = "yyyy年M月"
        return f.string(from: selectedMonth)
    }

    var body: some View {
        NavigationStack {
            List {
                summarySection
                quickInputSection
                categoryFilterSection
                expenseListSection
            }
            .navigationTitle("語音記帳本")
            .searchable(text: $searchText, prompt: "搜尋項目（例如：奶茶）")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    HStack(spacing: 4) {
                        Button { shiftMonth(-1) } label: { Image(systemName: "chevron.left") }
                        Text(monthTitle)
                            .font(.caption.bold())
                            .foregroundStyle(Color.secondary)
                        Button { shiftMonth(1) } label: { Image(systemName: "chevron.right") }
                    }
                }
            }
            .sheet(item: $editingItem) { item in
                EditExpenseSheet(item: item)
            }
        }
    }

    @ViewBuilder
    private var summarySection: some View {
        let progress = monthlyBudget > 0 ? min(1.0, monthTotal / monthlyBudget) : 0
        let remain = monthlyBudget - monthTotal
        Section {
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("\(monthTitle)總消費")
                            .font(.caption)
                            .foregroundStyle(Color.secondary)
                        Text(formatMoney(monthTotal))
                            .font(.system(size: 32, weight: .bold, design: .rounded))
                    }
                    Spacer()
                    VStack(alignment: .trailing, spacing: 2) {
                        Text("今日")
                            .font(.caption2)
                            .foregroundStyle(Color.secondary)
                        Text(formatMoney(todayTotal))
                            .font(.subheadline.bold())
                            .foregroundStyle(Color.cyan)
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(Color.cyan.opacity(0.15), in: RoundedRectangle(cornerRadius: 10))
                }

                VStack(spacing: 6) {
                    HStack {
                        Text("預算進度 \(Int(progress * 100))%（\(monthExpenses.count) 筆）")
                        Spacer()
                        Text(remain >= 0 ? "剩餘 \(formatMoney(remain))" : "超支 \(formatMoney(abs(remain)))")
                            .foregroundStyle(remain >= 0 ? Color.secondary : Color.red)
                    }
                    .font(.caption)
                    .foregroundStyle(Color.secondary)

                    ProgressView(value: progress)
                        .tint(remain >= 0 ? Color.blue : Color.red)
                }
            }
            .padding(.vertical, 6)
        }
    }

    @ViewBuilder
    private var quickInputSection: some View {
        Section {
            HStack {
                TextField("試下輸入：尋日買奶茶30蚊同埋搭的士85蚊", text: $quickInput)
                    .submitLabel(.done)
                    .onSubmit(addQuickExpense)
                Button("記錄", action: addQuickExpense)
                    .buttonStyle(.borderedProminent)
                    .disabled(quickInput.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
    }

    @ViewBuilder
    private var categoryFilterSection: some View {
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
    }

    @ViewBuilder
    private var expenseListSection: some View {
        let filteredSum = filteredExpenses.reduce(0) { $0 + $1.amount }
        Section(searchText.isEmpty ? "\(monthTitle)明細" : "搜尋結果（共 \(formatMoney(filteredSum))）") {
            if filteredExpenses.isEmpty {
                ContentUnavailableView(
                    "未有消費紀錄",
                    systemImage: "mic.fill",
                    description: Text("喊「記錄」直接語音記帳，或在上方輸入測試。")
                )
            } else {
                ForEach(filteredExpenses) { item in
                    expenseRow(item)
                }
                .onDelete(perform: deleteItems)
            }
        }
    }

    private func expenseRow(_ item: ExpenseItem) -> some View {
        Button {
            editingItem = item
        } label: {
            HStack(spacing: 12) {
                Text(ExpenseCategory.icon(for: item.category))
                    .font(.title2)
                    .frame(width: 40, height: 40)
                    .background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 10))

                VStack(alignment: .leading, spacing: 3) {
                    Text(item.title)
                        .font(.body.weight(.semibold))
                        .foregroundStyle(Color.primary)
                        .lineLimit(1)
                    HStack(spacing: 6) {
                        Text("\(item.category) · \(item.createdAt.formatted(date: .abbreviated, time: .shortened))")
                            .font(.caption)
                            .foregroundStyle(Color.secondary)
                        if item.source == "siri" {
                            badgeTag("Siri", color: .cyan)
                        } else if item.source == "recurring" {
                            badgeTag("固定", color: .purple)
                        }
                    }
                }

                Spacer()

                Text("-\(formatMoney(item.amount))")
                    .font(.body.bold())
                    .foregroundStyle(Color.primary)
            }
        }
    }

    private func badgeTag(_ text: String, color: Color) -> some View {
        Text(text)
            .font(.caption2.bold())
            .padding(.horizontal, 6)
            .padding(.vertical, 1)
            .background(color.opacity(0.2), in: Capsule())
            .foregroundStyle(color)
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
                .foregroundStyle(active ? Color.white : Color.secondary)
        }
        .buttonStyle(.plain)
    }

    private func shiftMonth(_ delta: Int) {
        if let next = Calendar.current.date(byAdding: .month, value: delta, to: selectedMonth) {
            selectedMonth = next
        }
    }

    private func addQuickExpense() {
        let trimmed = quickInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        let items = LocalExpenseParser().parseMultiple(trimmed)
        for parsed in items {
            let item = ExpenseItem(
                amount: parsed.amount,
                title: parsed.title,
                category: parsed.category,
                rawText: parsed.rawText,
                source: "manual",
                createdAt: parsed.date
            )
            context.insert(item)
        }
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
                DatePicker("日期", selection: $item.createdAt)
                TextField("備註", text: $item.notes)

                if !item.rawText.isEmpty {
                    Section("原始語音") {
                        Text(item.rawText)
                            .foregroundStyle(Color.secondary)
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
    @Binding var selectedMonth: Date

    private var monthExpenses: [ExpenseItem] {
        let cal = Calendar.current
        return allExpenses.filter { cal.isDate($0.createdAt, equalTo: selectedMonth, toGranularity: .month) }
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

    private var monthTitle: String {
        let f = DateFormatter()
        f.dateFormat = "yyyy年M月"
        return f.string(from: selectedMonth)
    }

    var body: some View {
        NavigationStack {
            List {
                Section("\(monthTitle)分類佔比（總計 \(currency)\(String(format: "%.0f", total))）") {
                    if byCategory.isEmpty {
                        Text("暫無統計資料").foregroundStyle(Color.secondary)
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
                                    .tint(Color.cyan)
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
                    .background(Color.blue.opacity(0.2), in: Capsule())
                    .foregroundStyle(Color.blue)

                Text("伺服器 AI 財務助手")
                    .font(.title2.bold())

                Text("後期連通你的伺服器 AI 後，你可以直接在這裡問任何消費問題，AI 亦會自動幫語音記帳做精準分類同拆單。")
                    .foregroundStyle(Color.secondary)

                VStack(alignment: .leading, spacing: 10) {
                    Text("「我今個月飲奶茶洗咗幾多錢？」")
                    Text("「幫我分析今個月邊類洗得最多」")
                    Text("「上星期五食飯同搭車總共幾錢？」")
                }
                .font(.subheadline)
                .padding()
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 14))

                Spacer()
            }
            .padding()
            .navigationTitle("AI 助手")
        }
    }
}

struct SettingsView: View {
    @Environment(\.modelContext) private var context
    @Query(sort: \ExpenseItem.createdAt, order: .reverse) private var allExpenses: [ExpenseItem]
    @Query(sort: \RecurringExpense.dayOfMonth) private var recurringBills: [RecurringExpense]
    @AppStorage("monthlyBudget") private var monthlyBudget: Double = 5000
    @AppStorage("currency") private var currency: String = "HK$"

    let selectedMonth: Date
    @State private var showAddBill = false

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

                Section {
                    if recurringBills.isEmpty {
                        Text("尚未設定固定帳單（例如房租、電話費）")
                            .font(.footnote)
                            .foregroundStyle(Color.secondary)
                    } else {
                        ForEach(recurringBills) { bill in
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("\(ExpenseCategory.icon(for: bill.category)) \(bill.title)")
                                        .font(.subheadline.weight(.medium))
                                    Text("每月 \(bill.dayOfMonth) 號自動入帳")
                                        .font(.caption)
                                        .foregroundStyle(Color.secondary)
                                }
                                Spacer()
                                Text("\(currency)\(String(format: "%.0f", bill.amount))")
                                    .bold()
                            }
                        }
                        .onDelete { offsets in
                            for idx in offsets {
                                context.delete(recurringBills[idx])
                            }
                        }
                    }
                    Button("＋ 新增每月固定帳單") {
                        showAddBill = true
                    }
                } header: {
                    Text("固定帳單自動記帳")
                }

                Section("匯出資料") {
                    if let csvURL = generateCSVFile() {
                        ShareLink(item: csvURL) {
                            Label("匯出本月 CSV 報表", systemImage: "square.and.arrow.up")
                        }
                    }
                }

                Section("語音功能小技巧") {
                    Text("• 一句話拆多筆：「買奶茶30蚊同埋搭的士85蚊」\n• 補記過去日期：「尋日食飯120蚊」\n• 語音查帳：在捷徑加入「查詢消費」，喊「查帳」即可聽今日與本月花費！")
                        .font(.footnote)
                        .foregroundStyle(Color.secondary)
                }
            }
            .navigationTitle("設定")
            .sheet(isPresented: $showAddBill) {
                AddRecurringBillSheet()
            }
        }
    }

    private func generateCSVFile() -> URL? {
        let cal = Calendar.current
        let items = allExpenses.filter { cal.isDate($0.createdAt, equalTo: selectedMonth, toGranularity: .month) }
        var csv = "\u{FEFF}時間,項目,分類,金額,來源,備註\n"
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd HH:mm"
        for item in items {
            let safeTitle = item.title.replacingOccurrences(of: ",", with: " ")
            let safeNotes = item.notes.replacingOccurrences(of: ",", with: " ")
            csv += "\(f.string(from: item.createdAt)),\(safeTitle),\(item.category),\(item.amount),\(item.source),\(safeNotes)\n"
        }
        let name = "expenses-\(ContentView.monthKey(for: selectedMonth)).csv"
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(name)
        try? csv.write(to: url, atomically: true, encoding: .utf8)
        return url
    }
}

struct AddRecurringBillSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context

    @State private var title = ""
    @State private var amount: Double = 0
    @State private var category = "居住"
    @State private var dayOfMonth = 1

    var body: some View {
        NavigationStack {
            Form {
                TextField("帳單名稱（例如：電話費、Netflix）", text: $title)
                TextField("金額", value: $amount, format: .number)
                    .keyboardType(.decimalPad)
                Picker("分類", selection: $category) {
                    ForEach(ExpenseCategory.allCases) { cat in
                        Text("\(cat.icon) \(cat.rawValue)").tag(cat.rawValue)
                    }
                }
                Stepper("每月 \(dayOfMonth) 號自動入帳", value: $dayOfMonth, in: 1...28)
            }
            .navigationTitle("新增固定帳單")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("儲存") {
                        let bill = RecurringExpense(
                            title: title.trimmingCharacters(in: .whitespaces),
                            amount: amount,
                            category: category,
                            dayOfMonth: dayOfMonth
                        )
                        context.insert(bill)
                        dismiss()
                    }
                    .disabled(title.trimmingCharacters(in: .whitespaces).isEmpty || amount <= 0)
                }
            }
        }
    }
}
