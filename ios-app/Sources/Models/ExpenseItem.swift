import Foundation
import SwiftData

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

    init(
        amount: Double,
        title: String,
        category: String = "其他",
        rawText: String = "",
        source: String = "manual",
        notes: String = "",
        aiAnalyzed: Bool = false,
        createdAt: Date = .now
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
    }
}

@Model
final class RecurringExpense {
    var id: UUID
    var title: String
    var amount: Double
    var category: String
    var dayOfMonth: Int
    var lastAppliedMonth: String // "yyyy-MM"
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

    static func icon(for name: String) -> String {
        ExpenseCategory(rawValue: name)?.icon ?? "📦"
    }
}
