import SwiftData
import SwiftUI

enum AppTab: String, Hashable { case home, activity, budgets, reports, add }

struct MainTabs: View {
    @State private var tab = AppTab.initial
    @State private var adding = LaunchRoute.current == "add"
    @Environment(\.modelContext) private var context

    var body: some View {
        TabView(selection: $tab) {
            Tab("Home", systemImage: "house", value: AppTab.home) { HomeView() }
            Tab("Activity", systemImage: "list.bullet", value: AppTab.activity) { ActivityView() }
            Tab("Budgets", systemImage: "chart.pie", value: AppTab.budgets) { BudgetsView() }
            Tab("Reports", systemImage: "chart.bar", value: AppTab.reports) { ReportsView() }
            Tab("Add", systemImage: "plus", value: AppTab.add, role: addRole) { ScreenBackground() }
        }
        // Add is an action, not a place: go straight back and present the form. The bar
        // ignores a selection binding that merely refuses the new value, so revert it.
        .onChange(of: tab) { previous, new in
            guard new == .add else { return }
            tab = previous
            adding = true
        }
        .fullScreenCover(isPresented: $adding) { AddTransactionView() }
        .task {
            Store.seedCategories(context)
            await Notifications.scheduleBills(context)
        }
    }

    /// The separate trailing button. `.prominent` arrives in iOS 27; iOS 26 borrows the search slot.
    private var addRole: TabRole {
        if #available(iOS 27.0, *) { .prominent } else { .search }
    }
}

/// Debug-only launch arguments that open a given screen, for checking layouts.
enum LaunchRoute {
    static var current: String? {
        #if DEBUG
        UserDefaults.standard.string(forKey: "screen")
        #else
        nil
        #endif
    }
}

extension AppTab {
    static var initial: AppTab {
        switch LaunchRoute.current {
        case "activity": .activity
        case "budgets", "budgetDetail", "newBudget": .budgets
        case "reports": .reports
        default: .home
        }
    }
}
