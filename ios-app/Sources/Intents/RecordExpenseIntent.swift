import AppIntents
import Foundation
import SwiftData

@MainActor
enum ExpenseStore {
    static let sharedContainer: ModelContainer = {
        let schema = Schema([ExpenseItem.self])
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: false)
        do {
            return try ModelContainer(for: schema, configurations: [config])
        } catch {
            fatalError("無法建立 SwiftData 資料庫: \(error)")
        }
    }()
}

struct RecordExpenseIntent: AppIntent {
    static var title: LocalizedStringResource = "記錄消費"
    static var description = IntentDescription("免解鎖直接用語音記錄一筆消費，例如：買左一杯奶茶30蚊。")
    static var openAppWhenRun: Bool = false

    @Parameter(
        title: "消費內容",
        description: "例如：買左一杯奶茶30蚊",
        requestValueDialog: IntentDialog("請問買咗咩同幾錢？")
    )
    var utterance: String

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let parser = LocalExpenseParser()
        let parsed = parser.parse(utterance)

        let context = ExpenseStore.sharedContainer.mainContext
        let item = ExpenseItem(
            amount: parsed.amount,
            title: parsed.title,
            category: parsed.category,
            rawText: parsed.rawText,
            source: "siri"
        )
        context.insert(item)
        try context.save()

        let currency = UserDefaults.standard.string(forKey: "currency") ?? "HK$"
        let amountText = parsed.amount.truncatingRemainder(dividingBy: 1) == 0
            ? String(Int(parsed.amount))
            : String(format: "%.2f", parsed.amount)

        if parsed.amount > 0 {
            return .result(dialog: IntentDialog("已記錄：\(parsed.title)，\(currency)\(amountText)（\(parsed.category)）"))
        } else {
            return .result(dialog: IntentDialog("已記錄：\(parsed.title)，但未偵測到金額，請稍後在 App 補填。"))
        }
    }
}

struct VoiceExpenseShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: RecordExpenseIntent(),
            phrases: [
                "用 \(.applicationName) 記帳",
                "用 \(.applicationName) 記錄消費",
                "在 \(.applicationName) 記低消費",
                "Record expense with \(.applicationName)"
            ],
            shortTitle: "語音記帳",
            systemImageName: "mic.fill"
        )
    }
}
