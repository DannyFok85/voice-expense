import Charts
import LocalAuthentication
import SwiftData
import SwiftUI

struct ContentView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.scenePhase) private var scenePhase
    @Query private var recurringBills: [RecurringExpense]

    @AppStorage("appearanceMode") private var appearanceMode: String = "system"
    @AppStorage("requireFaceID") private var requireFaceID: Bool = false

    @State private var selectedMonth: Date = .now
    @State private var isUnlocked: Bool = false

    private var colorScheme: ColorScheme? {
        switch appearanceMode {
        case "light": return .light
        case "dark": return .dark
        default: return nil
        }
    }

    var body: some View {
        ZStack {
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
            .blur(radius: (requireFaceID && !isUnlocked) ? 18 : 0)

            if requireFaceID && !isUnlocked {
                lockOverlay
            }
        }
        .preferredColorScheme(colorScheme)
        .onAppear {
            applyDueRecurringBills()
            if requireFaceID && !isUnlocked {
                authenticate()
            } else {
                isUnlocked = true
            }
        }
        .onChange(of: scenePhase) { _, newPhase in
            if newPhase == .background && requireFaceID {
                isUnlocked = false
            } else if newPhase == .active && requireFaceID && !isUnlocked {
                authenticate()
            }
        }
    }

    private var lockOverlay: some View {
        VStack(spacing: 18) {
            Image(systemName: "lock.shield.fill")
                .font(.system(size: 48))
                .foregroundStyle(Color.blue)
            Text("語音記帳本已鎖定")
                .font(.title3.bold())
            Text("語音記帳仍可隨時背景運作")
                .font(.caption)
                .foregroundStyle(Color.secondary)
            Button("使用 Face ID 解鎖", action: authenticate)
                .buttonStyle(.borderedProminent)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(.ultraThinMaterial)
    }

    private func authenticate() {
        let laContext = LAContext()
        var error: NSError?
        if laContext.canEvaluatePolicy(.deviceOwnerAuthentication, error: &error) {
            laContext.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: "解鎖以查看消費紀錄") { success, _ in
                DispatchQueue.main.async {
                    if success { isUnlocked = true }
                }
            }
        } else {
            isUnlocked = true
        }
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
                createdAt: now,
                tag: "家庭"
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
    @State private var selectedTag: String = "全部"
    @State private var searchText: String = ""
    @State private var editingItem: ExpenseItem?

    private var monthExpenses: [ExpenseItem] {
        let cal = Calendar.current
        return allExpenses.filter { cal.isDate($0.createdAt, equalTo: selectedMonth, toGranularity: .month) }
    }

    private var filteredExpenses: [ExpenseItem] {
        monthExpenses.filter { item in
            let catOK = selectedCategory == "全部" || item.category == selectedCategory
            let tagOK = selectedTag == "全部" || item.tag == selectedTag
            let q = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            let searchOK = q.isEmpty
                || item.title.lowercased().contains(q)
                || item.notes.lowercased().contains(q)
                || item.category.lowercased().contains(q)
                || item.paymentMethod.lowercased().contains(q)
            return catOK && tagOK && searchOK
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
                tagAndCategorySection
                expenseListSection
            }
            .navigationTitle("語音記帳本")
            .searchable(text: $searchText, prompt: "搜尋項目、支付方式或備註")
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
        let barColor: Color = remain < 0 ? .red : (progress >= 0.8 ? .orange : .blue)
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
                        .tint(barColor)
                }
            }
            .padding(.vertical, 6)
        }
    }

    @ViewBuilder
    private var quickInputSection: some View {
        Section {
            HStack {
                TextField("例如：豬肉48蚊菜心15蚊、食飯450蚊AA三人", text: $quickInput)
                    .submitLabel(.done)
                    .onSubmit(addQuickExpense)
                Button("記錄", action: addQuickExpense)
                    .buttonStyle(.borderedProminent)
                    .disabled(quickInput.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
    }

    @ViewBuilder
    private var tagAndCategorySection: some View {
        Section {
            VStack(alignment: .leading, spacing: 8) {
                Picker("帳本標籤", selection: $selectedTag) {
                    Text("全部").tag("全部")
                    ForEach(ExpenseTag.allCases) { t in
                        Text(t.rawValue).tag(t.rawValue)
                    }
                }
                .pickerStyle(.segmented)

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        filterChip("全部")
                        ForEach(ExpenseCategory.allCases) { cat in
                            filterChip(cat.rawValue, icon: cat.icon)
                        }
                    }
                }
            }
            .listRowInsets(EdgeInsets(top: 8, leading: 12, bottom: 8, trailing: 12))
        }
    }

    @ViewBuilder
    private var expenseListSection: some View {
        let filteredSum = filteredExpenses.reduce(0) { $0 + $1.amount }
        let headerTitle = (searchText.isEmpty && selectedTag == "全部" && selectedCategory == "全部")
            ? "\(monthTitle)明細"
            : "篩選結果（\(filteredExpenses.count) 筆 · 共 \(formatMoney(filteredSum))）"
        Section(headerTitle) {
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
                    .background(ExpenseCategory.color(for: item.category).opacity(0.16), in: RoundedRectangle(cornerRadius: 10))

                VStack(alignment: .leading, spacing: 3) {
                    Text(item.title)
                        .font(.body.weight(.semibold))
                        .foregroundStyle(Color.primary)
                        .lineLimit(1)
                    HStack(spacing: 5) {
                        Text("\(item.category) · \(item.createdAt.formatted(date: .abbreviated, time: .shortened))")
                            .font(.caption)
                            .foregroundStyle(Color.secondary)
                        if item.tag != "個人" {
                            badgeTag(item.tag, color: ExpenseTag(rawValue: item.tag)?.color ?? .orange)
                        }
                        if !item.paymentMethod.isEmpty {
                            badgeTag(item.paymentMethod, color: .gray)
                        }
                        if item.source == "siri" {
                            badgeTag("Siri", color: .cyan)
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
            .padding(.horizontal, 5)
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
                .background(active ? Color.blue : Color.secondary.opacity(0.15), in: Capsule())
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
                notes: parsed.notes,
                createdAt: parsed.date,
                tag: parsed.tag,
                paymentMethod: parsed.paymentMethod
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
    @State private var originalCategory: String = ""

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
                Picker("標籤", selection: $item.tag) {
                    ForEach(ExpenseTag.allCases) { t in
                        Text(t.rawValue).tag(t.rawValue)
                    }
                }
                Picker("支付方式", selection: $item.paymentMethod) {
                    ForEach(PaymentMethodOption.allCases) { p in
                        Text(p.display).tag(p.rawValue)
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
            .onAppear { originalCategory = item.category }
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") {
                        // Learn personal habit when user corrects category
                        if item.category != originalCategory {
                            CategoryMemoryStore.learn(keyword: item.title, category: item.category)
                        }
                        dismiss()
                    }
                }
            }
        }
    }
}

struct StatsView: View {
    @Query(sort: \ExpenseItem.createdAt, order: .reverse) private var allExpenses: [ExpenseItem]
    @AppStorage("currency") private var currency: String = "HK$"
    @Binding var selectedMonth: Date
    @State private var rangeMode: String = "month"

    private var activeExpenses: [ExpenseItem] {
        let cal = Calendar.current
        if rangeMode == "week" {
            return allExpenses.filter { cal.isDate($0.createdAt, equalTo: .now, toGranularity: .weekOfYear) }
        }
        return allExpenses.filter { cal.isDate($0.createdAt, equalTo: selectedMonth, toGranularity: .month) }
    }

    private var total: Double {
        activeExpenses.reduce(0) { $0 + $1.amount }
    }

    private var byCategory: [(category: String, total: Double, count: Int)] {
        let grouped = Dictionary(grouping: activeExpenses, by: \.category)
        return grouped
            .map { (category: $0.key, total: $0.value.reduce(0) { $0 + $1.amount }, count: $0.value.count) }
            .sorted { $0.total > $1.total }
    }

    private var rangeTitle: String {
        if rangeMode == "week" { return "本週" }
        let f = DateFormatter()
        f.dateFormat = "yyyy年M月"
        return f.string(from: selectedMonth)
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Picker("檢視範圍", selection: $rangeMode) {
                        Text("本月").tag("month")
                        Text("本週").tag("week")
                    }
                    .pickerStyle(.segmented)
                }

                if !byCategory.isEmpty {
                    Section("\(rangeTitle)消費分佈") {
                        Chart(byCategory, id: \.category) { row in
                            SectorMark(
                                angle: .value("金額", row.total),
                                innerRadius: .ratio(0.58),
                                angularInset: 2
                            )
                            .cornerRadius(6)
                            .foregroundStyle(ExpenseCategory.color(for: row.category))
                        }
                        .frame(height: 210)
                        .chartBackground { _ in
                            VStack(spacing: 2) {
                                Text(rangeTitle)
                                    .font(.caption)
                                    .foregroundStyle(Color.secondary)
                                Text("\(currency)\(String(format: "%.0f", total))")
                                    .font(.title3.bold())
                            }
                        }
                        .padding(.vertical, 8)
                    }
                }

                Section("\(rangeTitle)分類明細") {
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
                                    .tint(ExpenseCategory.color(for: row.category))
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
                .background(Color.secondary.opacity(0.12), in: RoundedRectangle(cornerRadius: 14))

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
    @AppStorage("appearanceMode") private var appearanceMode: String = "system"
    @AppStorage("requireFaceID") private var requireFaceID: Bool = false

    let selectedMonth: Date
    @State private var showAddBill = false
    @State private var exportTag: String = "全部"

    var body: some View {
        NavigationStack {
            Form {
                Section("外觀與隱私") {
                    Picker("介面外觀", selection: $appearanceMode) {
                        Text("跟隨系統").tag("system")
                        Text("淺色模式").tag("light")
                        Text("深色模式").tag("dark")
                    }
                    Toggle("開啟 Face ID / 密碼鎖定 App", isOn: $requireFaceID)
                }

                Section("預算與幣別") {
                    HStack {
                        Text("每月預算")
                        Spacer()
                        TextField("5000", value: $monthlyBudget, format: .number)
                            .keyboardType(.numberPad)
                            .multilineTextAlignment(.trailing)
                    }
                    Picker("主幣別", selection: $currency) {
                        Text("HK$ (港幣)").tag("HK$")
                        Text("NT$ (台幣)").tag("NT$")
                        Text("¥ (人民幣)").tag("¥")
                        Text("$ (通用)").tag("$")
                    }
                }

                Section("固定帳單自動記帳") {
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
                }

                Section("匯出資料") {
                    Picker("匯出範圍", selection: $exportTag) {
                        Text("全部標籤").tag("全部")
                        ForEach(ExpenseTag.allCases) { t in
                            Text(t.rawValue).tag(t.rawValue)
                        }
                    }
                    if let csvURL = generateCSVFile() {
                        ShareLink(item: csvURL) {
                            Label("匯出本月 CSV 報表", systemImage: "square.and.arrow.up")
                        }
                    }
                }

                Section("v1.2 語音神技") {
                    Text("• 免連接詞拆單：「豬肉48蚊菜心15蚊豆腐8蚊」\n• 自動 AA：「食飯450蚊AA三人」→ 記 150\n• 外幣折算：「拉麵1200円」「打車50人民幣」\n• 標籤／支付：「搭的士85蚊報銷」「八達通買奶茶30蚊」\n• 語音撤銷：在捷徑綁定「取消上一筆」即可撤銷！")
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
        let items = allExpenses.filter {
            cal.isDate($0.createdAt, equalTo: selectedMonth, toGranularity: .month)
                && (exportTag == "全部" || $0.tag == exportTag)
        }
        var csv = "\u{FEFF}時間,項目,分類,標籤,支付方式,金額,來源,備註\n"
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd HH:mm"
        for item in items {
            let safeTitle = item.title.replacingOccurrences(of: ",", with: " ")
            let safeNotes = item.notes.replacingOccurrences(of: ",", with: " ")
            csv += "\(f.string(from: item.createdAt)),\(safeTitle),\(item.category),\(item.tag),\(item.paymentMethod),\(item.amount),\(item.source),\(safeNotes)\n"
        }
        let name = "expenses-\(ContentView.monthKey(for: selectedMonth))-\(exportTag).csv"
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
