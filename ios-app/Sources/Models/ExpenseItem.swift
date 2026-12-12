import Foundation
import SwiftData
import SwiftUI

@Model
final class ExpenseItem {
    var id: UUID
    var amount: Double
    var title: String
    var category: String
    var rawText: String
    var source: String
    var notes: String
    var aiAnalyzed: Bool
    var createdAt: Date
    var tag: String = "個人"
    var paymentMethod: String = ""
    var isIncome: Bool = false

    init(
        amount: Double,
        title: String,
        category: String = "其他",
        rawText: String = "",
        source: String = "manual",
        notes: String = "",
        aiAnalyzed: Bool = false,
        createdAt: Date = .now,
        tag: String = "個人",
        paymentMethod: String = "",
        isIncome: Bool = false
    ) {
        self.id = UUID()
        self.amount = (amount * 100).rounded() / 100
        self.title = title
        self.category = category
        self.rawText = rawText
        self.source = source
        self.notes = notes
        self.aiAnalyzed = aiAnalyzed
        self.createdAt = createdAt
        self.tag = tag
        self.paymentMethod = paymentMethod
        self.isIncome = isIncome
    }
}

extension ExpenseItem {
    var isFixedPayment: Bool { source == "recurring" || source.hasPrefix("recurring:") }
}

extension Array where Element == ExpenseItem {
    func entries(on day: Date, calendar: Calendar = .current) -> [ExpenseItem] {
        filter { calendar.isDate($0.createdAt, inSameDayAs: day) }
    }

    var spendingTotal: Double {
        reduce(0) { $0 + ($1.isIncome ? 0 : $1.amount) }
    }
}

@Model
final class RecurringExpense {
    var id: UUID
    var title: String
    var amount: Double
    var category: String
    var dayOfMonth: Int
    var lastAppliedMonth: String
    var isEnabled: Bool

    init(
        title: String,
        amount: Double,
        category: String = "居住",
        dayOfMonth: Int = 1,
        lastAppliedMonth: String = "",
        isEnabled: Bool = true
    ) {
        self.id = UUID()
        self.title = title
        self.amount = (amount * 100).rounded() / 100
        self.category = category
        self.dayOfMonth = max(1, min(31, dayOfMonth))
        self.lastAppliedMonth = lastAppliedMonth
        self.isEnabled = isEnabled
    }
}

/// Local personal habit memory: remembers user category corrections.
enum CategoryMemoryStore {
    private static let key = "customCategoryMemory"

    static func allRules() -> [String: String] {
        UserDefaults.standard.dictionary(forKey: key) as? [String: String] ?? [:]
    }

    static func learn(keyword: String, category: String) {
        let cleaned = keyword.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard cleaned.count >= 2 else { return }
        var rules = allRules()
        rules[cleaned] = category
        UserDefaults.standard.set(rules, forKey: key)
    }

    static func match(in text: String) -> String? {
        let lower = text.lowercased()
        let rules = allRules().sorted { $0.key.count > $1.key.count }
        for (kw, cat) in rules {
            if lower.contains(kw) {
                return cat
            }
        }
        return nil
    }
}

enum ExpenseTag: String, CaseIterable, Identifiable {
    case personal = "個人"
    case family = "家庭"
    case reimburse = "報銷"

    var id: String { rawValue }

    var color: Color {
        switch self {
        case .personal: return .blue
        case .family: return .orange
        case .reimburse: return .green
        }
    }
}

enum PaymentMethodOption: String, CaseIterable, Identifiable {
    case none = ""
    case cash = "現金"
    case octopus = "八達通"
    case creditCard = "信用卡"
    case payme = "PayMe"
    case alipay = "Alipay"
    case fps = "轉數快"

    var id: String { rawValue }
    var display: String { rawValue.isEmpty ? "未指定" : rawValue }
}

enum ExpenseCategory: String, CaseIterable, Identifiable {
    case food = "餐飲"
    case transport = "交通"
    case shopping = "購物"
    case daily = "日用品"
    case entertainment = "娛樂"
    case medical = "醫療"
    case housing = "居住"
    case other = "其他"

    var id: String { rawValue }

    var icon: String {
        switch self {
        case .food: return "🍜"
        case .transport: return "🚇"
        case .shopping: return "🛍️"
        case .daily: return "🧴"
        case .entertainment: return "🎬"
        case .medical: return "💊"
        case .housing: return "🏠"
        case .other: return "📦"
        }
    }

    var chartColor: Color {
        switch self {
        case .food: return .orange
        case .transport: return .cyan
        case .shopping: return .pink
        case .daily: return .mint
        case .entertainment: return .purple
        case .medical: return .red
        case .housing: return .indigo
        case .other: return .gray
        }
    }

    static func icon(for name: String) -> String {
        ExpenseCategory(rawValue: name)?.icon ?? "📦"
    }

    static func color(for name: String) -> Color {
        ExpenseCategory(rawValue: name)?.chartColor ?? .gray
    }
}

/// Current-month cash allocation. A posted bill replaces its reservation.
struct MonthlyAllocation {
    let fixed: Double
    let savings: Double
    let available: Double
    let spent: Double
    let todaySpent: Double
    let daysLeft: Int
    let postedFixed: Double

    var limit: Double { max(0, available) }
    var remaining: Double { limit - spent }
    var daily: Double { max(0, (limit - (spent - todaySpent)) / Double(daysLeft)) }
    var todayLeft: Double { daily - todaySpent }
    var ledgerBudget: Double { limit + postedFixed }

    init(income: Double, saving: Double, percentage: Bool, bills: [RecurringExpense],
         entries: [ExpenseItem], date: Date = .now, calendar: Calendar = .current) {
        let current = entries.filter {
            !$0.isIncome && calendar.isDate($0.createdAt, equalTo: date, toGranularity: .month)
        }
        let payments = current.filter { $0.isFixedPayment }
        var unpaid = payments
        var reserved = 0.0
        for bill in bills where bill.isEnabled {
            let match = unpaid.firstIndex { entry in
                entry.source == "recurring:" + bill.id.uuidString ||
                (entry.source == "recurring" && entry.title == bill.title && entry.amount == bill.amount)
            }
            if let match { reserved += unpaid.remove(at: match).amount }
            else { reserved += bill.amount }
        }
        fixed = reserved + unpaid.spendingTotal
        let afterBills = max(0, income - fixed)
        savings = percentage ? (afterBills * min(100, max(0, saving))).rounded() / 100 : max(0, saving)
        available = income - fixed - savings
        postedFixed = payments.spendingTotal
        spent = current.spendingTotal - postedFixed
        todaySpent = current.entries(on: date, calendar: calendar).spendingTotal -
            payments.entries(on: date, calendar: calendar).spendingTotal
        daysLeft = max(1, (calendar.range(of: .day, in: .month, for: date)?.count ?? 30) -
                       calendar.component(.day, from: date) + 1)
    }

    static func current(bills: [RecurringExpense], entries: [ExpenseItem]) -> MonthlyAllocation {
        let defaults = UserDefaults.standard
        let percentage = defaults.bool(forKey: "planPercentage")
        return MonthlyAllocation(income: defaults.double(forKey: "planIncome"),
            saving: defaults.double(forKey: percentage ? "planRate" : "planSaving"), percentage: percentage,
            bills: bills, entries: entries)
    }
}
