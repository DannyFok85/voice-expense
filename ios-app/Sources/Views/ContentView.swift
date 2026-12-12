import Charts
import LocalAuthentication
import SwiftData
import SwiftUI
import UniformTypeIdentifiers

enum Journal {
    static let blue = Color(red: 0.02, green: 0.34, blue: 0.77)
    static let cover = Color(red: 0.46, green: 0.77, blue: 1)
    static let barInk = Color(red: 0.04, green: 0.12, blue: 0.24)
    static let sun = Color(red: 1.00, green: 0.87, blue: 0.43)
    static let ink = Color(uiColor: UIColor { $0.userInterfaceStyle == .dark ? .white : UIColor(red: 0.04, green: 0.12, blue: 0.35, alpha: 1) })
    static let paper = Color(uiColor: UIColor { t in
        t.userInterfaceStyle == .dark ? UIColor.secondarySystemBackground : UIColor(red: 1, green: 0.99, blue: 0.95, alpha: 1)
    })
    static let accent = Color(uiColor: UIColor { t in
        t.userInterfaceStyle == .dark ? UIColor.systemCyan : UIColor(red: 0.02, green: 0.31, blue: 0.69, alpha: 1)
    })
}

struct JournalPaper: View {
    @Environment(\.colorScheme) private var scheme
    var body: some View {
        ZStack {
            Journal.paper
            if scheme != .dark { Rectangle().fill(ImagePaint(image: Image("ivory"), scale: 0.65)) }
        }.accessibilityHidden(true)
    }
}

extension View {
    func journalPage() -> some View {
        self.scrollContentBackground(.hidden).background(JournalPaper().ignoresSafeArea())
            .fontDesign(.serif)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .topBarTrailing) { Image("ribbon").resizable().frame(width: 18, height: 34).accessibilityHidden(true) } }
            .toolbarBackground(Journal.cover, for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
            .toolbarColorScheme(.light, for: .navigationBar)
    }
}

struct ContentView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.scenePhase) private var scenePhase
    @Query private var recurringBills: [RecurringExpense]

    @AppStorage("appearanceMode") private var appearanceMode: String = "system"
    @AppStorage("requireFaceID") private var requireFaceID: Bool = false
    @AppStorage("hasSeenOnboarding") private var hasSeenOnboarding: Bool = false

    @State private var tab = 0
    @State private var selectedMonth: Date = .now
    @State private var lastToday = Date.now
    @State private var isUnlocked: Bool = false
    @State private var showOnboarding: Bool = false

    private var colorScheme: ColorScheme? {
        switch appearanceMode {
        case "light": return .light
        case "dark": return .dark
        default: return nil
        }
    }

    var body: some View {
        ZStack {
            TabView(selection: $tab) {
                ExpensesHomeView(selectedMonth: $selectedMonth)
                    .tabItem {
                        Label("日誌", systemImage: "book")
                    }.tag(0)

                StatsView(selectedMonth: $selectedMonth)
                    .tabItem {
                        Label("統計", systemImage: "chart.pie.fill")
                    }.tag(1)

                AIAssistantView()
                    .tabItem {
                        Label("AI 助手", systemImage: "sparkles")
                    }.tag(2)

                SettingsView(selectedMonth: selectedMonth)
                    .tabItem {
                        Label("設定", systemImage: "gearshape.fill")
                    }.tag(3)
                QuickEntryView {
                    selectedMonth = .now
                    tab = 0
                }.tabItem { Label("快速記帳", systemImage: "plus.circle") }.tag(4)
            }
            .blur(radius: (requireFaceID && !isUnlocked) ? 18 : 0)

            if requireFaceID && !isUnlocked {
                lockOverlay
            }
        }
        .tint(Journal.accent)
        .preferredColorScheme(colorScheme)
        .onAppear {
            applyDueRecurringBills()
            if !hasSeenOnboarding { showOnboarding = true }
            if requireFaceID && !isUnlocked {
                authenticate()
            } else {
                isUnlocked = true
            }
        }
        .sheet(isPresented: $showOnboarding) {
            OnboardingView()
        }
        .onReceive(NotificationCenter.default.publisher(for: .NSCalendarDayChanged)) { _ in refreshDay(); applyDueRecurringBills() }
        .onChange(of: scenePhase) { _, newPhase in
            if newPhase == .active { refreshDay(); applyDueRecurringBills() }
            if newPhase == .background && requireFaceID {
                isUnlocked = false
            } else if newPhase == .active && requireFaceID && !isUnlocked {
                authenticate()
            }
        }
    }

    private func refreshDay() {
        if Calendar.current.isDate(selectedMonth, inSameDayAs: lastToday) { selectedMonth = .now }
        lastToday = .now
    }

    private var lockOverlay: some View {
        VStack(spacing: 18) {
            Image(systemName: "lock.shield.fill")
                .font(.system(size: 48))
                .foregroundStyle(Journal.accent)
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
        let lastDay = cal.range(of: .day, in: .month, for: now)?.count ?? 28
        let currentDay = cal.component(.day, from: now)
        let ym = Self.monthKey(for: now)

        var inserted = false
        for bill in recurringBills where bill.isEnabled && bill.lastAppliedMonth != ym && currentDay >= min(lastDay, bill.dayOfMonth) {
            let item = ExpenseItem(
                amount: bill.amount,
                title: bill.title,
                category: bill.category,
                rawText: "固定帳單自動入帳",
                source: "recurring:" + bill.id.uuidString,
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
    @AppStorage("hourlyWage") private var hourlyWage: Double = 100
    @AppStorage("currency") private var currency: String = LedgerCurrency.generic
    @AppStorage("hideAmounts") private var hideAmounts: Bool = false

    @Query private var planBills: [RecurringExpense]
    @AppStorage("planEnabled") private var planEnabled = false
    @AppStorage("planIncome") private var planIncome = 0.0
    @AppStorage("planSaving") private var planSaving = 0.0
    @AppStorage("planRate") private var planRate = 0.0
    @AppStorage("planPercentage") private var planPercentage = false
    private var allocation: MonthlyAllocation {
        MonthlyAllocation(income: planIncome, saving: planPercentage ? planRate : planSaving,
                          percentage: planPercentage, bills: planBills, entries: allExpenses)
    }
    @Binding var selectedMonth: Date
    @State private var quickInput: String = ""
    @State private var selectedCategory: String = "全部"
    @State private var selectedTag: String = "全部"
    @State private var searchText: String = ""
    @State private var editingItem: ExpenseItem?
    @State private var showReceiptScanner: Bool = false
    @State private var showQuickAddSheet: Bool = false
    @StateObject private var quickVoice = VoiceInputManager()

    private var monthItems: [ExpenseItem] {
        let cal = Calendar.current
        return allExpenses.filter { cal.isDate($0.createdAt, equalTo: selectedMonth, toGranularity: .month) }
    }

    private var filteredExpenses: [ExpenseItem] {
        dayItems.filter { item in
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

    private var monthExpenseTotal: Double {
        monthItems.filter { !$0.isIncome }.reduce(0) { $0 + $1.amount }
    }

    private var monthIncomeTotal: Double {
        monthItems.filter { $0.isIncome }.reduce(0) { $0 + $1.amount }
    }

    private var todayTotal: Double {
        let cal = Calendar.current
        return allExpenses
            .filter { !$0.isIncome && cal.isDateInToday($0.createdAt) }
            .reduce(0) { $0 + $1.amount }
    }

    private var streakDays: Int {
        let cal = Calendar.current
        let uniqueDays = Set(allExpenses.map { cal.startOfDay(for: $0.createdAt) })
        var streak = 0
        var checkDay = cal.startOfDay(for: .now)
        if !uniqueDays.contains(checkDay), let yesterday = cal.date(byAdding: .day, value: -1, to: checkDay) {
            checkDay = yesterday
        }
        while uniqueDays.contains(checkDay) {
            streak += 1
            guard let prev = cal.date(byAdding: .day, value: -1, to: checkDay) else { break }
            checkDay = prev
        }
        return streak
    }

    private var monthTitle: String {
        let f = DateFormatter()
        f.dateFormat = "yyyy年M月"
        return f.string(from: selectedMonth)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 18) {
                    heroBudgetCard
                    NavigationLink(destination: MonthlyPlanView()) {
                        Label("每月規劃", systemImage: "sun.max.fill")
                        Spacer()
                        Image(systemName: "chevron.right")
                    }.font(.subheadline.bold())
                    compactFilterStrip
                    expenseFeedCard
                }
                .padding(.horizontal, 16)
                .padding(.top, 8)
                .padding(.bottom, 104)
            }
            .journalPage()
            .navigationTitle("日誌")
            .searchable(text: $searchText, prompt: Text("搜尋消費項目或備註").foregroundColor(Journal.barInk))
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    HStack(spacing: 14) {
                        Button { showReceiptScanner = true } label: {
                            Image(systemName: "camera.viewfinder")
                        }
                        Button { hideAmounts.toggle() } label: {
                            Image(systemName: hideAmounts ? "eye.slash.fill" : "eye")
                        }
                    }.tint(Journal.barInk)
                }
                ToolbarItem(placement: .topBarTrailing) {
                    HStack(spacing: 10) {
                        Button { showQuickAddSheet = true } label: {
                            Image(systemName: "plus.circle.fill")
                                .font(.title3)
                        }
                    }.tint(Journal.barInk)
                }
            }
            .sheet(item: $editingItem) { item in
                EditExpenseSheet(item: item)
            }
            .sheet(isPresented: $showReceiptScanner) {
                ReceiptScannerSheet()
            }
            .sheet(isPresented: $showQuickAddSheet) {
                quickAddSheetView
                    .presentationDetents([.medium])
            }
            .overlay(alignment: .bottomTrailing) {
                Button {
                    let impact = UIImpactFeedbackGenerator(style: .medium)
                    impact.impactOccurred()
                    quickVoice.toggleRecording { spoken in
                        quickInput = spoken
                        addQuickExpense()
                    }
                } label: {
                    Image(systemName: quickVoice.isRecording ? "waveform" : "mic.fill")
                        .font(.title2.bold())
                        .foregroundStyle(Color.white)
                        .frame(width: 58, height: 58)
                        .background(
                            (quickVoice.isRecording ? Color.red : Journal.accent).gradient,
                            in: Circle()
                        )
                        .shadow(color: (quickVoice.isRecording ? Color.red : Journal.accent).opacity(0.42), radius: 12, y: 5)
                }
                .padding(.trailing, 20)
                .padding(.bottom, 18)
            }
            .onChange(of: quickVoice.transcript) { _, newText in
                if quickVoice.isRecording && !newText.isEmpty {
                    quickInput = newText
                }
            }
        }
    }

    private var quickAddSheetView: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 18) {
                HStack(spacing: 10) {
                    TextField("例如：兩斤豬肉每斤40蚊、食飯450蚊AA三人", text: $quickInput)
                        .textFieldStyle(.roundedBorder)
                        .submitLabel(.done)
                        .onSubmit {
                            addQuickExpense()
                            showQuickAddSheet = false
                        }
                    Button("記錄") {
                        addQuickExpense()
                        showQuickAddSheet = false
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(quickInput.trimmingCharacters(in: .whitespaces).isEmpty)
                }

                Text("常用一鍵快記")
                    .font(.caption.bold())
                    .foregroundStyle(Color.secondary)

                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
                    quickPresetTile("☕ 咖啡", amount: 38, category: "餐飲")
                    quickPresetTile("🧋 奶茶", amount: 30, category: "餐飲")
                    quickPresetTile("🍜 午餐", amount: 55, category: "餐飲")
                    quickPresetTile("🚇 港鐵", amount: 15, category: "交通")
                }

                Spacer()
            }
            .padding(20)
            .journalPage()
            .navigationTitle("快速記帳")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("關閉") { showQuickAddSheet = false }
                }
            }
        }
    }

    private func quickPresetTile(_ label: String, amount: Double, category: String) -> some View {
        Button {
            let impact = UIImpactFeedbackGenerator(style: .light)
            impact.impactOccurred()
            let cleanTitle = label.split(separator: " ").last.map(String.init) ?? label
            context.insert(ExpenseItem(amount: amount, title: cleanTitle, category: category, source: "quick"))
            showQuickAddSheet = false
        } label: {
            HStack {
                Text(label).font(.subheadline.weight(.medium))
                Spacer()
                Text("\(currency)\(Int(amount))").font(.subheadline.bold()).foregroundStyle(Journal.accent)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 14)
            .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 14))
        }
        .buttonStyle(.plain)
    }

    private var dayItems: [ExpenseItem] {
        allExpenses.entries(on: selectedMonth)
    }

    private var dayLabel: String {
        if Calendar.current.isDateInToday(selectedMonth) { return "今日" }
        if Calendar.current.isDateInYesterday(selectedMonth) { return "昨日" }
        return selectedMonth.formatted(.dateTime.locale(Locale(identifier: "zh_HK")).month().day())
    }

    private var weekDays: [Date] {
        let cal = Calendar.current
        let offset = (cal.component(.weekday, from: selectedMonth) + 5) % 7
        return (0..<7).compactMap { cal.date(byAdding: .day, value: $0 - offset, to: selectedMonth) }
    }

    private var heroBudgetCard: some View {
        let total = dayItems.spendingTotal
        return VStack(spacing: 14) {
            HStack {
                DatePicker("選擇日期", selection: $selectedMonth, displayedComponents: .date)
                    .labelsHidden().environment(\.locale, Locale(identifier: "zh_HK"))
                Spacer()
                Button("今日") { selectedMonth = .now }
            }
            HStack(spacing: 2) {
                ForEach(weekDays, id: \.self) { day in
                    let active = Calendar.current.isDate(day, inSameDayAs: selectedMonth)
                    Button { selectedMonth = day } label: {
                        VStack(spacing: 5) {
                            Text(["日","一","二","三","四","五","六"][Calendar.current.component(.weekday, from: day) - 1]).font(.caption)
                            Text(String(Calendar.current.component(.day, from: day))).font(.headline)
                        }.frame(maxWidth: .infinity, minHeight: 50)
                            .foregroundStyle(active ? Color.white : Color.primary)
                            .background(active ? Journal.blue : Color.clear, in: RoundedRectangle(cornerRadius: 9))
                    }.buttonStyle(.plain)
                }
            }
            VStack(spacing: 10) {
                HStack(alignment: .top, spacing: 8) {
                    summaryAmount("\(dayLabel)支出", value: total)
                    if Calendar.current.isDateInToday(selectedMonth) && (planEnabled || monthlyBudget > 0) {
                        let left = planEnabled ? allocation.todayLeft : dailySafeAllowance - todayTotal
                        Divider()
                        summaryAmount(left < 0 ? "今日超額" : "今日可用餘額", value: abs(left))
                    }
                }
                if Calendar.current.isDateInToday(selectedMonth) && planEnabled {
                    Text("今日建議上限  \(formatMoney(allocation.daily))").font(.subheadline)
                }
            }.foregroundStyle(Journal.ink).padding(.vertical, 16)
                .overlay(alignment: .bottom) { Divider() }
        }
    }

    private func summaryAmount(_ label: String, value: Double) -> some View {
        VStack(spacing: 6) {
            Text(label).font(.headline)
            Text(formatMoney(value))
                .font(.system(.title, design: .serif).bold())
                .monospacedDigit().lineLimit(1).minimumScaleFactor(0.5)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }

    private var compactFilterStrip: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                filterChip("全部")
                ForEach(ExpenseCategory.allCases) { cat in
                    filterChip(cat.rawValue, icon: cat.icon)
                }
            }
            .padding(.vertical, 2)
        }
    }

    private var expenseFeedCard: some View {
        let filteredSum = filteredExpenses.filter { !$0.isIncome }.reduce(0) { $0 + $1.amount }
        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(searchText.isEmpty && selectedCategory == "全部" ? "\(dayLabel)明細" : "篩選結果（\(filteredExpenses.count) 筆）")
                    .font(.subheadline.bold())
                    .foregroundStyle(Color.secondary)
                Spacer()
                if !filteredExpenses.isEmpty {
                    Text("共 \(formatMoney(filteredSum))")
                        .font(.caption.bold())
                        .foregroundStyle(Color.secondary)
                }
            }
            .padding(.horizontal, 4)

            if filteredExpenses.isEmpty {
                VStack(spacing: 10) {
                    Image(systemName: "leaf.fill")
                        .font(.largeTitle)
                        .foregroundStyle(Color.mint)
                    Text("暫無消費紀錄")
                        .font(.subheadline.bold())
                    Text("長按動作按鈕或點右下角麥克風，3 秒語音記帳")
                        .font(.caption)
                        .foregroundStyle(Color.secondary)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 36)
                .background(JournalPaper())
            } else {
                VStack(spacing: 0) {
                    ForEach(Array(filteredExpenses.enumerated()), id: \.element.id) { index, item in
                        expenseRow(item)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 12)
                        if index < filteredExpenses.count - 1 {
                            Divider().padding(.leading, 66)
                        }
                    }
                }
                .background(JournalPaper())
                .shadow(color: Color.black.opacity(0.04), radius: 8, y: 3)
            }
        }
    }

    private var dailySafeAllowance: Double {
        let cal = Calendar.current
        let daysInMonth = cal.range(of: .day, in: .month, for: selectedMonth)?.count ?? 30
        let dayOfMonth = cal.isDate(selectedMonth, equalTo: .now, toGranularity: .month)
            ? max(1, cal.component(.day, from: .now))
            : daysInMonth
        let remainingDays = max(1, daysInMonth - dayOfMonth + 1)
        let spendBeforeToday = max(0, monthExpenseTotal - todayTotal)
        return max(0, (monthlyBudget - spendBeforeToday) / Double(remainingDays))
    }

    private var mindfulMessage: String {
        if todayTotal == 0 {
            return "今日一蚊都未洗，保持呢份清醒 🌿"
        }
        let todayLeft = dailySafeAllowance - todayTotal
        if todayLeft < 0 {
            return "今日已超出安全額度，下一筆諗多 3 秒 👀"
        }
        let progress = monthlyBudget > 0 ? monthExpenseTotal / monthlyBudget : 0
        if progress >= 0.85 {
            return "本月預算就快見底，一齊忍忍手 🛑"
        } else if progress >= 0.60 {
            return "仲有空間，但開始要留意非必要消費 🧡"
        }
        return "每記一筆都係覺察，仲喺安全線以內 ✨"
    }

    @ViewBuilder
    private var summarySection: some View {
        let progress = monthlyBudget > 0 ? min(1.0, monthExpenseTotal / monthlyBudget) : 0
        let remain = monthlyBudget - monthExpenseTotal
        let todayLeft = dailySafeAllowance - todayTotal
        let isOver = progress >= 0.85 || remain < 0
        let isWarn = !isOver && progress >= 0.60

        let bgColors: [Color] = isOver
            ? [Color(red: 0.30, green: 0.10, blue: 0.14), Color(red: 0.18, green: 0.06, blue: 0.09)]
            : (isWarn
                ? [Color(red: 0.28, green: 0.18, blue: 0.07), Color(red: 0.17, green: 0.11, blue: 0.05)]
                : [Color(red: 0.08, green: 0.16, blue: 0.26), Color(red: 0.05, green: 0.10, blue: 0.18)])
        let ringColors: [Color] = isOver ? [.red, .pink] : (isWarn ? [.orange, .yellow] : [.mint, .cyan])

        Section {
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 16) {
                    // Apple Fitness-style Budget Energy Ring
                    ZStack {
                        Circle()
                            .stroke(Color.white.opacity(0.14), lineWidth: 10)
                        Circle()
                            .trim(from: 0, to: CGFloat(max(0.03, 1.0 - progress)))
                            .stroke(
                                AngularGradient(colors: ringColors, center: .center),
                                style: StrokeStyle(lineWidth: 10, lineCap: .round)
                            )
                            .rotationEffect(.degrees(-90))
                            .animation(.easeOut(duration: 0.5), value: progress)

                        VStack(spacing: 1) {
                            Text("\(Int(max(0, (1.0 - progress) * 100)))%")
                                .font(.system(size: 16, weight: .bold, design: .rounded))
                                .foregroundStyle(Color.white)
                            Text("剩餘")
                                .font(.system(size: 9))
                                .foregroundStyle(Color.white.opacity(0.7))
                        }
                    }
                    .frame(width: 72, height: 72)

                    VStack(alignment: .leading, spacing: 5) {
                        HStack(spacing: 6) {
                            Text(todayTotal == 0 ? "🌿 今日零消費" : "今日安全額度")
                                .font(.caption.bold())
                                .foregroundStyle(todayTotal == 0 ? Color.mint : Color.white.opacity(0.8))
                            if streakDays > 0 {
                                Text("🔥 \(streakDays)天")
                                    .font(.caption2.bold())
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 2)
                                    .background(Color.orange.opacity(0.28), in: Capsule())
                                    .foregroundStyle(Color.orange)
                            }
                        }

                        Text(todayLeft >= 0 ? formatMoney(todayLeft) : "超支 \(formatMoney(abs(todayLeft)))")
                            .font(.system(size: 30, weight: .heavy, design: .rounded))
                            .foregroundStyle(todayLeft >= 0 ? Color.white : Color.red)

                        Text("\(monthTitle)已花 \(formatMoney(monthExpenseTotal)) / \(formatMoney(monthlyBudget))")
                            .font(.caption2)
                            .foregroundStyle(Color.white.opacity(0.72))
                    }
                    Spacer(minLength: 0)
                }

                // Gentle Cantonese Mindful Microcopy
                Text(mindfulMessage)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(Color.white.opacity(0.9))
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color.white.opacity(0.10), in: RoundedRectangle(cornerRadius: 12))
            }
            .padding(18)
            .background(
                LinearGradient(colors: bgColors, startPoint: .topLeading, endPoint: .bottomTrailing),
                in: RoundedRectangle(cornerRadius: 22)
            )
            .listRowInsets(EdgeInsets(top: 6, leading: 0, bottom: 6, trailing: 0))
            .listRowBackground(Color.clear)
        }
    }

    @ViewBuilder
    private var quickInputSection: some View {
        Section {
            VStack(spacing: 10) {
                HStack {
                    TextField("輸入消費或收入（例如：兩斤豬肉每斤40蚊）", text: $quickInput)
                        .submitLabel(.done)
                        .onSubmit(addQuickExpense)
                    Button("記錄", action: addQuickExpense)
                        .buttonStyle(.borderedProminent)
                        .disabled(quickInput.trimmingCharacters(in: .whitespaces).isEmpty)
                }
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        quickPresetButton("☕ 咖啡", amount: 38, category: "餐飲")
                        quickPresetButton("🧋 奶茶", amount: 30, category: "餐飲")
                        quickPresetButton("🍜 午餐", amount: 55, category: "餐飲")
                        quickPresetButton("🚇 港鐵", amount: 15, category: "交通")
                    }
                }
            }
        }
    }

    private func quickPresetButton(_ label: String, amount: Double, category: String) -> some View {
        Button {
            let impact = UIImpactFeedbackGenerator(style: .light)
            impact.impactOccurred()
            let cleanTitle = label.split(separator: " ").last.map(String.init) ?? label
            context.insert(ExpenseItem(amount: amount, title: cleanTitle, category: category, source: "quick"))
        } label: {
            Text("\(label) \(currency)\(Int(amount))")
                .font(.caption.weight(.medium))
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(Journal.accent.opacity(0.12), in: Capsule())
                .foregroundStyle(Journal.accent)
        }
        .buttonStyle(.plain)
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
        let filteredSum = filteredExpenses.filter { !$0.isIncome }.reduce(0) { $0 + $1.amount }
        let headerTitle = (searchText.isEmpty && selectedTag == "全部" && selectedCategory == "全部")
            ? "\(monthTitle)明細"
            : "篩選結果（\(filteredExpenses.count) 筆 · 支出 \(formatMoney(filteredSum))）"
        Section(headerTitle) {
            if filteredExpenses.isEmpty {
                ContentUnavailableView(
                    "未有紀錄",
                    systemImage: "mic.fill",
                    description: Text("喊「記錄」語音記帳，或點左上角相機離線掃描收據。")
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
                JournalIllustration(category: item.category, title: item.title, income: item.isIncome)
                    .frame(width: 54, height: 44)

                VStack(alignment: .leading, spacing: 3) {
                    Text(item.title)
                        .font(.body.weight(.semibold))
                        .foregroundStyle(Color.primary)
                        .lineLimit(1)
                    HStack(spacing: 5) {
                        Text("\(item.isIncome ? "收入" : item.category) · \(item.createdAt.formatted(date: .omitted, time: .shortened))")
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
                        } else if item.source == "receipt" {
                            badgeTag("收據", color: .mint)
                        }
                    }
                }

                Spacer()

                Text("\(item.isIncome ? "+" : "-")\(formatMoney(item.amount))")
                    .font(.body.bold())
                    .foregroundStyle(item.isIncome ? Color.green : Journal.accent)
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
                .background(active ? Journal.accent : Color.secondary.opacity(0.15), in: Capsule())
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
                paymentMethod: parsed.paymentMethod,
                isIncome: parsed.isIncome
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
        if hideAmounts { return "\(currency)****" }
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
                Toggle("此筆為「收入」（非支出）", isOn: $item.isIncome)
                TextField("項目名稱", text: $item.title)
                TextField("金額", value: $item.amount, format: .number)
                    .keyboardType(.decimalPad)
                if !item.isIncome {
                    Picker("分類", selection: $item.category) {
                        ForEach(ExpenseCategory.allCases) { cat in
                            Text("\(cat.icon) \(cat.rawValue)").tag(cat.rawValue)
                        }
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
                    Section("原始紀錄") {
                        Text(item.rawText)
                            .foregroundStyle(Color.secondary)
                    }
                }

                Section {
                    Button("刪除此筆紀錄", role: .destructive) {
                        context.delete(item)
                        dismiss()
                    }
                }
            }
            .navigationTitle("編輯紀錄")
            .navigationBarTitleDisplayMode(.inline)
            .onAppear { originalCategory = item.category }
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") {
                        if !item.isIncome && item.category != originalCategory {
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
    @AppStorage("currency") private var currency: String = LedgerCurrency.generic
    @AppStorage("monthlyBudget") private var monthlyBudget: Double = 5000
    @AppStorage("hourlyWage") private var hourlyWage: Double = 100
    @Binding var selectedMonth: Date
    @State private var rangeMode: String = "month"

    @Query private var planBills: [RecurringExpense]
    @AppStorage("planEnabled") private var planEnabled = false

    private var activeExpenses: [ExpenseItem] {
        let cal = Calendar.current
        let onlySpending = allExpenses.filter { !$0.isIncome }
        if rangeMode == "week" {
            return onlySpending.filter { cal.isDate($0.createdAt, equalTo: .now, toGranularity: .weekOfYear) }
        }
        return onlySpending.filter { cal.isDate($0.createdAt, equalTo: selectedMonth, toGranularity: .month) }
    }

    private var previousMonthTotal: Double {
        let cal = Calendar.current
        guard let prevMonth = cal.date(byAdding: .month, value: -1, to: selectedMonth) else { return 0 }
        return allExpenses
            .filter { !$0.isIncome && cal.isDate($0.createdAt, equalTo: prevMonth, toGranularity: .month) }
            .reduce(0) { $0 + $1.amount }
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

    private var byDay: [(day: String, total: Double)] {
        let f = DateFormatter()
        f.dateFormat = "MM/dd"
        let grouped = Dictionary(grouping: activeExpenses) { f.string(from: $0.createdAt) }
        return grouped
            .map { (day: $0.key, total: $0.value.reduce(0) { $0 + $1.amount }) }
            .sorted { $0.day < $1.day }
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

                Section {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("\(rangeTitle)支出").font(.headline)
                        Text("\(currency)\(total.formatted(.number.precision(.fractionLength(0...2))))")
                            .font(.system(.largeTitle, design: .serif).bold())
                    }.foregroundStyle(Journal.ink).padding(.vertical, 8)
                }.listRowBackground(JournalPaper())

                if rangeMode == "month" {
                    mindfulAwarenessSection
                    monthComparisonSection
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
                        .frame(height: 200)
                        .chartBackground { _ in
                            VStack(spacing: 2) {
                                Text(rangeTitle)
                                    .font(.caption)
                                    .foregroundStyle(Color.secondary)
                                Text("\(currency)\(String(format: "%.0f", total))")
                                    .font(.title3.bold())
                            }
                        }
                        .padding(.vertical, 6)
                    }

                    Section("\(rangeTitle)每日趨勢") {
                        Chart(byDay, id: \.day) { row in
                            BarMark(
                                x: .value("日期", row.day),
                                y: .value("金額", row.total)
                            )
                            .foregroundStyle(Color.cyan.gradient)
                            .cornerRadius(4)
                        }
                        .frame(height: 150)
                        .padding(.vertical, 6)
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
            .journalPage()
            .navigationTitle("統計")
        }
    }

    @ViewBuilder
    private var mindfulAwarenessSection: some View {
        let cal = Calendar.current
        let daysInMonth = cal.range(of: .day, in: .month, for: selectedMonth)?.count ?? 30
        let currentDay = cal.isDate(selectedMonth, equalTo: .now, toGranularity: .month)
            ? cal.component(.day, from: .now)
            : daysInMonth
        let currentPlan = planEnabled && cal.isDate(selectedMonth, equalTo: .now, toGranularity: .month)
        let limit = currentPlan ? MonthlyAllocation.current(bills: planBills, entries: allExpenses).limit : monthlyBudget
        let dailyLimit = limit / Double(max(1, daysInMonth))
        let everyday = currentPlan ? activeExpenses.filter { !$0.isFixedPayment } : activeExpenses
        let everydayByDay = Dictionary(grouping: everyday) { cal.component(.day, from: $0.createdAt) }
            .mapValues { $0.spendingTotal }
        let spendByDayNum: [Int: Double] = Dictionary(grouping: activeExpenses) {
            cal.component(.day, from: $0.createdAt)
        }.mapValues { $0.reduce(0) { $0 + $1.amount } }
        let noSpendCount = (1...max(1, currentDay)).filter { (spendByDayNum[$0] ?? 0) == 0 }.count
        let workHours = hourlyWage > 0 ? total / hourlyWage : 0

        Section("消費覺察") {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Label("零消費日：\(noSpendCount) 天", systemImage: "leaf.fill")
                        .font(.subheadline.bold())
                        .foregroundStyle(Color.green)
                    Spacer()
                    if hourlyWage > 0 {
                        Text("⏱️ ≈ \(String(format: "%.1f", workHours)) 小時工時")
                            .font(.caption.bold())
                            .foregroundStyle(Color.orange)
                    }
                }

                // Compact Monthly Spending Heatmap
                let columns = Array(repeating: GridItem(.flexible(), spacing: 5), count: 10)
                LazyVGrid(columns: columns, spacing: 5) {
                    ForEach(1...daysInMonth, id: \.self) { day in
                        let spent = spendByDayNum[day] ?? 0
                        let isFuture = day > currentDay
                        let dotColor: Color = isFuture
                            ? Color.secondary.opacity(0.15)
                            : (spent == 0 ? Color.green.opacity(0.75) : ((everydayByDay[day] ?? 0) <= dailyLimit ? Color.cyan.opacity(0.75) : Color.red.opacity(0.8)))
                        Text("\(day)")
                            .font(.system(size: 10, weight: .semibold, design: .rounded))
                            .frame(maxWidth: .infinity)
                            .frame(height: 22)
                            .background(dotColor, in: RoundedRectangle(cornerRadius: 6))
                            .foregroundStyle(isFuture ? Color.secondary : Color.white)
                    }
                }

                HStack(spacing: 12) {
                    legendDot(.green, "零消費")
                    legendDot(.cyan, "安全內")
                    legendDot(.red, "超日額")
                }
                .font(.caption2)
                .foregroundStyle(Color.secondary)
            }
            .padding(.vertical, 4)
        }
    }

    private func legendDot(_ color: Color, _ label: String) -> some View {
        HStack(spacing: 4) {
            Circle().fill(color).frame(width: 7, height: 7)
            Text(label)
        }
    }

    @ViewBuilder
    private var monthComparisonSection: some View {
        let diff = total - previousMonthTotal
        Section("與上月對比") {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text("上月支出：\(currency)\(String(format: "%.0f", previousMonthTotal))")
                        .font(.caption)
                        .foregroundStyle(Color.secondary)
                    if previousMonthTotal == 0 {
                        Text("上月暫無紀錄")
                            .font(.subheadline)
                            .foregroundStyle(Color.secondary)
                    } else if diff > 0 {
                        Text("較上月增加 \(currency)\(String(format: "%.0f", diff)) (+\(Int((diff / previousMonthTotal) * 100))%)")
                            .font(.subheadline.bold())
                            .foregroundStyle(Color.red)
                    } else {
                        Text("較上月節省 \(currency)\(String(format: "%.0f", abs(diff))) (-\(Int((abs(diff) / previousMonthTotal) * 100))%)")
                            .font(.subheadline.bold())
                            .foregroundStyle(Color.green)
                    }
                }
                Spacer()
                Image(systemName: previousMonthTotal == 0 ? "minus.circle.fill" : (diff > 0 ? "arrow.up.right.circle.fill" : "arrow.down.right.circle.fill"))
                    .font(.title2)
                    .foregroundStyle(previousMonthTotal == 0 ? Color.secondary : (diff > 0 ? Color.red : Color.green))
            }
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
                    .background(Journal.accent.opacity(0.2), in: Capsule())
                    .foregroundStyle(Journal.accent)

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
    @AppStorage("hourlyWage") private var hourlyWage: Double = 100
    @AppStorage("currency") private var currency: String = LedgerCurrency.generic
    @AppStorage("hideAmounts") private var hideAmounts: Bool = false
    @AppStorage("appearanceMode") private var appearanceMode: String = "system"
    @AppStorage("requireFaceID") private var requireFaceID: Bool = false
    @AppStorage("dailyReminderEnabled") private var dailyReminderEnabled: Bool = false
    @AppStorage("dailyReminderHour") private var dailyReminderHour: Int = 21
    @AppStorage("voiceReplyStyle") private var voiceReplyStyle: String = "detailed"
    @AppStorage("directAPIKey") private var directAPIKey: String = ""
    @AppStorage("directBaseURL") private var directBaseURL: String = "https://api.deepseek.com/chat/completions"
    @AppStorage("directModel") private var directModel: String = "deepseek-flash"
    @AppStorage("useCloudAI") private var useCloudAI: Bool = false
    @AppStorage("aiServerURL") private var aiServerURL: String = "https://nova-satisfied-assumptions-genetics.trycloudflare.com"

    let selectedMonth: Date
    @State private var showAddBill = false
    @State private var exportTag: String = "全部"
    @State private var showRestorePicker = false
    @State private var restoreMessage: String = ""
    @State private var showOnboarding = false
    @State private var showPaywall = false

    var body: some View {
        NavigationStack {
            Form {
                Section("語音記帳本 Pro") {
                    Button {
                        showPaywall = true
                    } label: {
                        Label("升級終身買斷版（無月費）", systemImage: "crown.fill")
                            .foregroundStyle(Color.orange)
                    }
                    Button {
                        showOnboarding = true
                    } label: {
                        Label("查看新手語音教學", systemImage: "book.fill")
                    }
                }

                Section("AI 引擎與語音") {
                    NavigationLink {
                        AISettingsDetailView()
                    } label: {
                        HStack {
                            Label("AI 引擎設定", systemImage: "sparkles")
                            Spacer()
                            Text(DirectAIService.hasAPIKey ? "已加密連線" : (useCloudAI ? "私人伺服器" : "離線模式"))
                                .font(.caption)
                                .foregroundStyle(DirectAIService.hasAPIKey ? Color.green : Color.secondary)
                        }
                    }
                    Picker("語音確認長度", selection: $voiceReplyStyle) {
                        Text("詳細").tag("detailed")
                        Text("極簡").tag("brief")
                    }
                }

                Section("外觀與隱私") {
                    Picker("介面外觀", selection: $appearanceMode) {
                        Text("跟隨系統").tag("system")
                        Text("淺色模式").tag("light")
                        Text("深色模式").tag("dark")
                    }
                    Toggle("開啟 Face ID / 密碼鎖定 App", isOn: $requireFaceID)
                }

                Section("每日記帳提醒") {
                    Toggle("開啟每日提醒", isOn: $dailyReminderEnabled)
                        .onChange(of: dailyReminderEnabled) { _, on in
                            ReminderService.scheduleDailyReminder(enabled: on, hour: dailyReminderHour, minute: 0)
                        }
                    if dailyReminderEnabled {
                        Stepper("提醒時間：每日 \(dailyReminderHour):00", value: $dailyReminderHour, in: 8...23)
                            .onChange(of: dailyReminderHour) { _, h in
                                ReminderService.scheduleDailyReminder(enabled: true, hour: h, minute: 0)
                            }
                    }
                }

                Section("預算與幣別") {
                    NavigationLink("每月規劃", destination: MonthlyPlanView())
                    HStack {
                        Text("手動月預算")
                        Spacer()
                        TextField("5000", value: $monthlyBudget, format: .number)
                            .keyboardType(.numberPad)
                            .multilineTextAlignment(.trailing)
                    }
                    HStack {
                        Text("時薪換算")
                        Spacer()
                        TextField("100", value: $hourlyWage, format: .number)
                            .keyboardType(.numberPad)
                            .multilineTextAlignment(.trailing)
                    }
                    Picker("主幣別", selection: $currency) {
                        Text("$（通用貨幣）").tag(LedgerCurrency.generic)
                        Text("MOP（澳門元）").tag("MOP")
                        Text("USD（美元）").tag("USD")
                        Text("HK$ (港幣)").tag("HK$")
                        Text("NT$ (台幣)").tag("NT$")
                        Text("¥ (人民幣)").tag("¥")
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

                Section("備份、還原與匯出") {
                    Picker("CSV 匯出範圍", selection: $exportTag) {
                        Text("全部標籤").tag("全部")
                        ForEach(ExpenseTag.allCases) { t in
                            Text(t.rawValue).tag(t.rawValue)
                        }
                    }
                    if let csvURL = generateCSVFile() {
                        ShareLink(item: csvURL) {
                            Label("匯出本月 CSV 報表", systemImage: "tablecells")
                        }
                    }
                    ShareLink(item: generateTextSummary()) {
                        Label("分享本月文字帳單摘要（WhatsApp 夫妻對帳）", systemImage: "message.fill")
                    }
                    if let backupURL = BackupService.createBackupFile(expenses: allExpenses, recurring: recurringBills) {
                        ShareLink(item: backupURL) {
                            Label("一鍵備份全部資料 (JSON)", systemImage: "icloud.and.arrow.up")
                        }
                    }
                    Button {
                        showRestorePicker = true
                    } label: {
                        Label("從備份檔還原資料", systemImage: "icloud.and.arrow.down")
                    }
                    if !restoreMessage.isEmpty {
                        Text(restoreMessage)
                            .font(.caption)
                            .foregroundStyle(Color.green)
                    }
                }
            }
            .journalPage()
            .navigationTitle("設定")
            .sheet(isPresented: $showAddBill) {
                AddRecurringBillSheet()
            }
            .sheet(isPresented: $showOnboarding) {
                OnboardingView()
            }
            .sheet(isPresented: $showPaywall) {
                PaywallView()
            }
            .fileImporter(isPresented: $showRestorePicker, allowedContentTypes: [.json]) { result in
                if case .success(let url) = result {
                    let count = BackupService.restore(from: url, context: context, existingExpenses: allExpenses)
                    restoreMessage = "已成功還原 \(count) 筆紀錄！"
                }
            }
        }
    }

    private func generateCSVFile() -> URL? {
        let cal = Calendar.current
        let items = allExpenses.filter {
            cal.isDate($0.createdAt, equalTo: selectedMonth, toGranularity: .month)
                && (exportTag == "全部" || $0.tag == exportTag)
        }
        var csv = "\u{FEFF}時間,類型,項目,分類,標籤,支付方式,金額,來源,備註\n"
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd HH:mm"
        for item in items {
            let safeTitle = item.title.replacingOccurrences(of: ",", with: " ")
            let safeNotes = item.notes.replacingOccurrences(of: ",", with: " ")
            csv += "\(f.string(from: item.createdAt)),\(item.isIncome ? "收入" : "支出"),\(safeTitle),\(item.category),\(item.tag),\(item.paymentMethod),\(item.amount),\(item.source),\(safeNotes)\n"
        }
        let name = "expenses-\(ContentView.monthKey(for: selectedMonth))-\(exportTag).csv"
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(name)
        try? csv.write(to: url, atomically: true, encoding: .utf8)
        return url
    }

    private func generateTextSummary() -> String {
        let cal = Calendar.current
        let items = allExpenses.filter {
            !$0.isIncome
                && cal.isDate($0.createdAt, equalTo: selectedMonth, toGranularity: .month)
                && (exportTag == "全部" || $0.tag == exportTag)
        }
        let total = items.reduce(0) { $0 + $1.amount }
        let grouped = Dictionary(grouping: items, by: \.category)
            .map { (cat: $0.key, sum: $0.value.reduce(0) { $0 + $1.amount }, count: $0.value.count) }
            .sorted { $0.sum > $1.sum }
        var lines = ["📊 \(ContentView.monthKey(for: selectedMonth)) 帳單摘要（\(exportTag)）", "總支出：\(currency)\(String(format: "%.0f", total))（\(items.count) 筆）", ""]
        for row in grouped {
            lines.append("\(ExpenseCategory.icon(for: row.cat)) \(row.cat)：\(currency)\(String(format: "%.0f", row.sum))（\(row.count) 筆）")
        }
        return lines.joined(separator: "\n")
    }
}

struct AISettingsDetailView: View {
    @AppStorage("directBaseURL") private var directBaseURL: String = "https://api.deepseek.com/chat/completions"
    @AppStorage("directModel") private var directModel: String = "deepseek-flash"
    @AppStorage("useCloudAI") private var useCloudAI: Bool = false
    @AppStorage("aiServerURL") private var aiServerURL: String = "https://nova-satisfied-assumptions-genetics.trycloudflare.com"

    @State private var newKeyInput: String = ""
    @State private var maskedDisplay: String = KeychainHelper.maskedKey()
    @State private var hasKey: Bool = DirectAIService.hasAPIKey

    var body: some View {
        Form {
            Section {
                HStack {
                    Text("Keychain 加密狀態")
                    Spacer()
                    Text(hasKey ? maskedDisplay : "未設定")
                        .font(.caption.monospaced())
                        .foregroundStyle(hasKey ? Color.green : Color.secondary)
                }

                SecureField(hasKey ? "輸入新 API Key 以覆蓋" : "貼上 DeepSeek / OpenAI API Key", text: $newKeyInput)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()

                Button("安全儲存至 iOS 鑰匙圈") {
                    KeychainHelper.save(newKeyInput)
                    newKeyInput = ""
                    hasKey = DirectAIService.hasAPIKey
                    maskedDisplay = KeychainHelper.maskedKey()
                }
                .disabled(newKeyInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)

                if hasKey {
                    Button("清除已儲存的 API Key", role: .destructive) {
                        KeychainHelper.delete()
                        hasKey = false
                        maskedDisplay = "未設定"
                    }
                }
            } header: {
                Text("直連真 AI（免電腦）")
            } footer: {
                Text("API Key 以 iOS 系統 Keychain 加密儲存，不會在主設定頁暴露，截圖安全無憂。")
            }

            if hasKey {
                Section("進階模型設定") {
                    TextField("API 網址", text: $directBaseURL)
                        .font(.caption)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    TextField("模型名稱（如 deepseek-flash）", text: $directModel)
                        .font(.caption)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                }
            } else {
                Section("備用：私人電腦伺服器（Hermes）") {
                    Toggle("連通私人電腦伺服器", isOn: $useCloudAI)
                    if useCloudAI {
                        TextField("https://...", text: $aiServerURL)
                            .keyboardType(.URL)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                    }
                }
            }
        }
        .journalPage()
            .navigationTitle("AI 引擎設定")
        .navigationBarTitleDisplayMode(.inline)
    }
}

struct AddRecurringBillSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context

    @State private var title = ""
    @State private var amount: Double = 0
    @State private var category = "居住"
    @State private var dayOfMonth = 1

    let bill: RecurringExpense?
    @State private var enabled: Bool

    init(bill: RecurringExpense? = nil) {
        self.bill = bill
        _title = State(initialValue: bill?.title ?? "")
        _amount = State(initialValue: bill?.amount ?? 0)
        _category = State(initialValue: bill?.category ?? "居住")
        _dayOfMonth = State(initialValue: bill?.dayOfMonth ?? 1)
        _enabled = State(initialValue: bill?.isEnabled ?? true)
    }

    var body: some View {
        NavigationStack {
            Form {
                Menu("選擇常見開支") {
                    ForEach(["屋租", "車位租金", "貸款供款", "子女學費", "水電網費", "信用卡還款", "保險"], id: \.self) { name in
                        Button(name) { title = name }
                    }
                }
                TextField("帳單名稱", text: $title)
                TextField("金額", value: $amount, format: .number)
                    .keyboardType(.decimalPad)
                Picker("分類", selection: $category) {
                    ForEach(ExpenseCategory.allCases) { cat in
                        Text("\(cat.icon) \(cat.rawValue)").tag(cat.rawValue)
                    }
                }
                Toggle("啟用帳單", isOn: $enabled)
                Stepper("每月 \(dayOfMonth) 號自動入帳", value: $dayOfMonth, in: 1...31)
            }
            .journalPage()
            .navigationTitle(bill == nil ? "新增固定帳單" : "編輯固定帳單")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("儲存") {
                        let name = title.trimmingCharacters(in: .whitespacesAndNewlines)
                        if let bill {
                            bill.title = name
                            bill.amount = (amount * 100).rounded() / 100
                            bill.category = category
                            bill.dayOfMonth = dayOfMonth
                            bill.isEnabled = enabled
                        } else {
                            context.insert(RecurringExpense(title: name, amount: amount, category: category,
                                dayOfMonth: dayOfMonth, isEnabled: enabled))
                        }
                        dismiss()
                    }
                    .disabled(title.trimmingCharacters(in: .whitespaces).isEmpty || amount <= 0)
                }
            }
        }
    }
}
