import SwiftData
import SwiftUI

@main
struct VoiceExpenseApp: App {
    var body: some Scene {
        WindowGroup {
            ContentView()
        }
        .modelContainer(ExpenseStore.sharedContainer)
    }
}
