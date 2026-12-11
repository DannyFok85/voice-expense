import Foundation
import SwiftData
import UserNotifications

struct BackupPayload: Codable {
    let version: Int
    let exportedAt: Date
    let expenses: [ExpenseDTO]
    let recurring: [RecurringDTO]
    let customMemory: [String: String]
}

struct ExpenseDTO: Codable {
    let id: UUID
    let amount: Double
    let title: String
    let category: String
    let rawText: String
    let source: String
    let notes: String
    let aiAnalyzed: Bool
    let createdAt: Date
    let tag: String
    let paymentMethod: String
    let isIncome: Bool
}

struct RecurringDTO: Codable {
    let id: UUID
    let title: String
    let amount: Double
    let category: String
    let dayOfMonth: Int
    let lastAppliedMonth: String
    let isEnabled: Bool
}

enum BackupService {
    static func createBackupFile(expenses: [ExpenseItem], recurring: [RecurringExpense]) -> URL? {
        let payload = BackupPayload(
            version: 1,
            exportedAt: .now,
            expenses: expenses.map {
                ExpenseDTO(
                    id: $0.id, amount: $0.amount, title: $0.title, category: $0.category,
                    rawText: $0.rawText, source: $0.source, notes: $0.notes,
                    aiAnalyzed: $0.aiAnalyzed, createdAt: $0.createdAt,
                    tag: $0.tag, paymentMethod: $0.paymentMethod, isIncome: $0.isIncome
                )
            },
            recurring: recurring.map {
                RecurringDTO(
                    id: $0.id, title: $0.title, amount: $0.amount, category: $0.category,
                    dayOfMonth: $0.dayOfMonth, lastAppliedMonth: $0.lastAppliedMonth, isEnabled: $0.isEnabled
                )
            },
            customMemory: CategoryMemoryStore.allRules()
        )

        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        guard let data = try? encoder.encode(payload) else { return nil }

        let f = DateFormatter()
        f.dateFormat = "yyyyMMdd-HHmm"
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("VoiceExpense-Backup-\(f.string(from: .now)).json")
        try? data.write(to: url)
        return url
    }

    @MainActor
    static func restore(from url: URL, context: ModelContext, existingExpenses: [ExpenseItem]) -> Int {
        let accessing = url.startAccessingSecurityScopedResource()
        defer { if accessing { url.stopAccessingSecurityScopedResource() } }

        guard let data = try? Data(contentsOf: url) else { return 0 }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard let payload = try? decoder.decode(BackupPayload.self, from: data) else { return 0 }

        let existingIDs = Set(existingExpenses.map(\.id))
        var added = 0
        for dto in payload.expenses where !existingIDs.contains(dto.id) {
            let item = ExpenseItem(
                amount: dto.amount, title: dto.title, category: dto.category,
                rawText: dto.rawText, source: dto.source, notes: dto.notes,
                aiAnalyzed: dto.aiAnalyzed, createdAt: dto.createdAt,
                tag: dto.tag, paymentMethod: dto.paymentMethod, isIncome: dto.isIncome
            )
            item.id = dto.id
            context.insert(item)
            added += 1
        }
        for (k, v) in payload.customMemory {
            CategoryMemoryStore.learn(keyword: k, category: v)
        }
        try? context.save()
        return added
    }
}

enum ReminderService {
    private static let id = "daily-expense-reminder"

    static func scheduleDailyReminder(enabled: Bool, hour: Int, minute: Int) {
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: [id])
        guard enabled else { return }

        center.requestAuthorization(options: [.alert, .sound]) { granted, _ in
            guard granted else { return }
            let content = UNMutableNotificationContent()
            content.title = "語音記帳本"
            content.body = "今日有冇漏記消費？喊聲「記錄」3 秒搞定！"
            content.sound = .default

            var comps = DateComponents()
            comps.hour = hour
            comps.minute = minute
            let trigger = UNCalendarNotificationTrigger(dateMatching: comps, repeats: true)
            let req = UNNotificationRequest(identifier: id, content: content, trigger: trigger)
            center.add(req)
        }
    }
}
