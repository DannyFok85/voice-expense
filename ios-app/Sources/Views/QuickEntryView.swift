import SwiftData
import SwiftUI

struct JournalIllustration: View {
    let category: String
    var title = ""
    var income = false

    private var asset: String {
        if title.contains("早餐") { return "breakfast" }
        if title.contains("超市") { return "groceries" }
        switch ExpenseCategory(rawValue: category) {
        case .food: return "food"
        case .shopping: return "shopping"
        case .transport: return "transport"
        case .daily: return "daily"
        case .entertainment: return "entertainment"
        case .medical: return "medical"
        default: return "other"
        }
    }

    var body: some View {
        Group {
            if income || category == "居住" {
                Image(systemName: income ? "banknote" : "house").font(.title2).foregroundStyle(Journal.accent)
            } else {
                Image(asset).resizable().scaledToFit().clipShape(RoundedRectangle(cornerRadius: 8))
            }
        }.accessibilityHidden(true)
    }
}

struct QuickEntryView: View {
    @Environment(\.modelContext) private var context
    @AppStorage("currency") private var currency = LedgerCurrency.generic
    @State private var amount = ""
    @State private var note = ""
    @State private var category = ExpenseCategory.food
    @State private var income = false
    @State private var failed = false
    var onSave: () -> Void

    private var value: Double? {
        guard let n = try? Double(amount, format: .number), n.isFinite, n >= 0.01, n < 1e12 else { return nil }
        return n
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 20) {
                    Picker("記帳類型", selection: $income) {
                        Text("支出").tag(false)
                        Text("收入").tag(true)
                    }.pickerStyle(.segmented)
                    HStack {
                        Text(currency)
                        TextField("0", text: $amount).keyboardType(.decimalPad)
                            .accessibilityLabel("金額")
                    }.font(.system(.largeTitle, design: .serif).bold()).foregroundStyle(Journal.ink)
                    if !income {
                        LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 3), spacing: 10) {
                            ForEach(ExpenseCategory.allCases) { cat in
                                Button { category = cat } label: {
                                    VStack {
                                        JournalIllustration(category: cat.rawValue).frame(height: 35)
                                        Text(cat.rawValue).font(.subheadline)
                                    }.frame(maxWidth: .infinity).padding(.vertical, 10)
                                        .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 12))
                                        .overlay(RoundedRectangle(cornerRadius: 12).stroke(category == cat ? Journal.accent : .secondary.opacity(0.22)))
                                }.buttonStyle(.plain)
                            }
                        }
                    }
                    TextField("備註（選填）", text: $note).textFieldStyle(.roundedBorder)
                    Button {
                        guard let value else { return }
                        let label = income ? "收入" : category.rawValue
                        let item = ExpenseItem(amount: value, title: note.isEmpty ? label : note,
                                               category: label, source: "manual", notes: note, isIncome: income)
                        context.insert(item)
                        do {
                            try context.save()
                            amount = ""
                            note = ""
                            onSave()
                        } catch {
                            context.delete(item)
                            failed = true
                        }
                    } label: {
                        Text(income ? "記錄收入" : "記錄支出").frame(maxWidth: .infinity)
                    }.buttonStyle(.borderedProminent).disabled(value == nil)
                }.padding(20)
            }.journalPage().navigationTitle("快速記帳")
                .alert("儲存失敗，請再試一次", isPresented: $failed) { Button("好") {} }
        }
    }
}
