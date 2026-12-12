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
        self.dayOfMonth = max(1, min(28, dayOfMonth))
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
