import SwiftData
import SwiftUI

struct RootView: View {
    @AppStorage(SettingsKey.onboarded) private var onboarded = false
    @AppStorage(SettingsKey.currency) private var currency = SettingsKey.baseCurrency
    @AppStorage(SettingsKey.hideBalances) private var hideBalances = false
    @AppStorage(SettingsKey.faceID) private var faceID = false
    @AppStorage(SettingsKey.appearance) private var appearance = AppearanceChoice.system.rawValue
    @Environment(\.scenePhase) private var scenePhase
    @State private var lock = AppLock()

    var body: some View {
        Group {
            if onboarded { MainTabs() } else { OnboardingFlow() }
        }
        .environment(\.baseCurrency, currency)
        .environment(\.hideBalances, hideBalances)
        .tint(Theme.accent)
        .preferredColorScheme(AppearanceChoice(rawValue: appearance)?.scheme)
        .onChange(of: scenePhase, initial: true) { _, phase in lock.update(phase: phase, enabled: faceID) }
        .onChange(of: faceID) { _, on in lock.update(phase: scenePhase, enabled: on) }
    }
}
