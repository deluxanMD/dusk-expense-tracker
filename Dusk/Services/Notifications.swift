import Foundation
import SwiftData
import UserNotifications

@MainActor
enum Notifications {
    static func requestPermission() async -> Bool {
        (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])) ?? false
    }

    /// One alert per budget per period once spending passes 80%.
    static func checkBudgets(_ context: ModelContext) async {
        guard UserDefaults.standard.bool(forKey: SettingsKey.budgetAlerts) else { return }
        let budgets = (try? context.fetch(FetchDescriptor<Budget>())) ?? []
        let txns = (try? context.fetch(FetchDescriptor<Txn>())) ?? []
        let converter = Store.converter(context, base: SettingsKey.baseCurrency)
        for budget in budgets where budget.alertAt80 {
            let status = budget.status(txns, converter: converter)
            let key = "\(Int(status.window.start.timeIntervalSince1970))"
            guard status.window.contains(.now), status.fraction >= 0.8, budget.lastAlertKey != key else { continue }
            budget.lastAlertKey = key
            let content = UNMutableNotificationContent()
            content.title = budget.name
            content.body = "You have used \(Int(status.fraction * 100))% of this budget."
            try? await UNUserNotificationCenter.current()
                .add(UNNotificationRequest(identifier: "budget-\(budget.id)-\(key)", content: content, trigger: nil))
        }
    }

    /// Replaces pending bill reminders: two days before each due date, at 9 am.
    static func scheduleBills(_ context: ModelContext) async {
        let center = UNUserNotificationCenter.current()
        let pending = await center.pendingNotificationRequests().map(\.identifier).filter { $0.hasPrefix("bill-") }
        center.removePendingNotificationRequests(withIdentifiers: pending)
        guard UserDefaults.standard.bool(forKey: SettingsKey.billReminders) else { return }
        for bill in (try? context.fetch(FetchDescriptor<Bill>())) ?? [] {
            let calendar = Calendar.current
            guard let day = calendar.date(byAdding: .day, value: -2, to: bill.nextDue),
                  let when = calendar.date(bySettingHour: 9, minute: 0, second: 0, of: day), when > .now else { continue }
            let content = UNMutableNotificationContent()
            content.title = "\(bill.name) bill"
            content.body = "Due \(bill.nextDue.formatted(.dateTime.day().month()))."
            let parts = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: when)
            try? await center.add(UNNotificationRequest(
                identifier: "bill-\(bill.id)", content: content,
                trigger: UNCalendarNotificationTrigger(dateMatching: parts, repeats: false)))
        }
    }
}
