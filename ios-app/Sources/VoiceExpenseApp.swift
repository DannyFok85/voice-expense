import SwiftData
import SwiftUI

@main
struct VoiceExpenseApp: App {
    init() {
        let tabs = UITabBarAppearance()
        tabs.configureWithOpaqueBackground()
        tabs.backgroundColor = UIColor(Journal.cover)
        let ink = UIColor(Journal.barInk)
        for layout in [tabs.stackedLayoutAppearance, tabs.inlineLayoutAppearance, tabs.compactInlineLayoutAppearance] {
            layout.normal.iconColor = ink
            layout.normal.titleTextAttributes = [.foregroundColor: ink]
            layout.selected.iconColor = .black
            layout.selected.titleTextAttributes = [.foregroundColor: UIColor.black,
                                                    .font: UIFont.boldSystemFont(ofSize: 10)]
        }
        UITabBar.appearance().standardAppearance = tabs
        UITabBar.appearance().scrollEdgeAppearance = tabs
        UITabBar.appearance().unselectedItemTintColor = ink
        UISearchTextField.appearance(whenContainedInInstancesOf: [UISearchBar.self]).backgroundColor =
            UIColor(white: 1, alpha: 0.85)
    }

    var body: some Scene {
        WindowGroup {
            ContentView()
        }
        .modelContainer(ExpenseStore.sharedContainer)
    }
}
