import SwiftData
import SwiftUI

struct MonthlyPlanView: View {
    @Query(sort: \RecurringExpense.dayOfMonth) private var bills: [RecurringExpense]
    @Query private var entries: [ExpenseItem]
    @AppStorage("planEnabled") private var enabled = false
    @AppStorage("planIncome") private var income = 0.0
    @AppStorage("planSaving") private var saving = 0.0
    @AppStorage("planRate") private var rate = 0.0
    @AppStorage("planPercentage") private var percentage = false
    @AppStorage("currency") private var currency = LedgerCurrency.generic
    @AppStorage("hideAmounts") private var hidden = false
    @State private var adding = false
    @State private var editing: RecurringExpense?

    private var plan: MonthlyAllocation {
        MonthlyAllocation(income: income, saving: percentage ? rate : saving, percentage: percentage,
                          bills: bills, entries: entries)
    }

    private func money(_ value: Double) -> String {
        hidden ? "••••" : currency + value.formatted(.number.precision(.fractionLength(0...2)))
    }

    var body: some View {
        Form {
            Section {
                VStack(alignment: .leading, spacing: 6) {
                    Label("本月日常開支上限", systemImage: "sun.max.fill")
                    Text(money(plan.limit)).font(.system(.largeTitle, design: .rounded).bold())
                    if plan.available < 0 {
                        Text("固定開支同儲蓄目標超出收入 \(money(-plan.available))")
                    } else {
                        Text("今日建議上限 \(money(plan.daily))")
                    }
                }.foregroundStyle(Journal.ink).padding(.vertical, 8)
            }.listRowBackground(JournalPaper())
            Section("每月實收") {
                amountField("到手收入", $income)
            }
            Section {
                ForEach(bills) { bill in
                    Button { editing = bill } label: {
                        LabeledContent(bill.title, value: bill.isEnabled ? money(bill.amount) : "已暫停")
                    }
                }
                Button { adding = true } label: { Label("新增固定開支", systemImage: "plus.circle") }
                LabeledContent("本月預留及已付", value: money(plan.fixed))
            } header: { Text("每月必要開支") } footer: {
                Text("到期後，固定帳單會喺打開 App 時自動記帳。信用卡只填未逐筆記錄嘅欠款或分期。")
            }
            Section("每月想儲起") {
                Picker("儲蓄方式", selection: $percentage) {
                    Text("固定金額").tag(false)
                    Text("按比例").tag(true)
                }.pickerStyle(.segmented)
                if percentage {
                    Stepper("扣除固定開支後儲起 \(Int(rate))%", value: $rate, in: 0...100)
                    LabeledContent("儲蓄目標", value: money(plan.savings))
                } else {
                    amountField("儲蓄目標", $saving)
                }
            }
            Section {
                LabeledContent("日常已用", value: money(plan.spent))
                LabeledContent(plan.remaining < 0 ? "本月日常超額" : "本月日常尚餘", value: money(abs(plan.remaining)))
                Toggle("採用呢個計劃", isOn: $enabled).disabled(income <= 0 && !enabled)
            } header: { Text("套用至首頁及語音記帳") } footer: {
                Text("用實收收入扣除固定開支同儲蓄目標，再按本月剩餘日數分配。關閉後會用返手動月預算。")
            }
        }
        .journalPage().navigationTitle("每月規劃")
        .sheet(isPresented: $adding) { AddRecurringBillSheet() }
        .sheet(item: $editing) { bill in AddRecurringBillSheet(bill: bill) }
    }

    private func amountField(_ title: String, _ binding: Binding<Double>) -> some View {
        HStack {
            Text(title)
            Spacer()
            TextField("0", value: Binding(get: { binding.wrappedValue },
                set: { binding.wrappedValue = max(0, $0) }), format: .number)
                .keyboardType(.decimalPad).multilineTextAlignment(.trailing)
        }
    }
}
