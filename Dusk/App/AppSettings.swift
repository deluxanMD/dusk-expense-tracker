import SwiftUI

enum AppearanceChoice: String, CaseIterable, Identifiable {
    case system, light, dark
    var id: String { rawValue }
    var title: String { rawValue.capitalized }
    var scheme: ColorScheme? {
        switch self {
        case .system: nil
        case .light: .light
        case .dark: .dark
        }
    }
}

/// Small preferences. The App Intent reads the same keys.
enum SettingsKey {
    static let onboarded = "onboarded"
    static let currency = "defaultCurrency"
    static let name = "userName"
    static let faceID = "lockWithFaceID"
    static let hideBalances = "hideBalances"
    static let budgetAlerts = "budgetAlerts"
    static let billReminders = "billReminders"
    static let appearance = "appearance"

    static var baseCurrency: String {
        if let stored = UserDefaults.standard.string(forKey: currency) { return stored }
        let local = Locale.current.currency?.identifier
        return Currency.all.contains { $0.code == local } ? local! : "USD"
    }
}

extension EnvironmentValues {
    @Entry var baseCurrency: String = "LKR"
    @Entry var hideBalances: Bool = false
}
