import LocalAuthentication
import SwiftUI
import UIKit

/// The Face ID cover. It lives in its own window so it also hides sheets and full-screen covers.
@MainActor @Observable
final class AppLock {
    private(set) var locked = UserDefaults.standard.bool(forKey: SettingsKey.faceID)
    /// One automatic prompt per lock, or cancelling Face ID would ask again straight away.
    private var prompted = false
    private var window: UIWindow?

    func update(phase: ScenePhase, enabled: Bool) {
        guard enabled else {
            locked = false
            show(false)
            return
        }
        if phase == .background {
            locked = true
            prompted = false
        }
        // Also covers the app switcher snapshot.
        show(locked || phase != .active)
        if phase == .active && locked && !prompted {
            prompted = true
            Task { await unlock() }
        }
    }

    func unlock() async {
        let context = LAContext()
        // Falls back to the passcode. With no passcode set there is nothing to check against.
        if context.canEvaluatePolicy(.deviceOwnerAuthentication, error: nil) {
            let passed = try? await context.evaluatePolicy(.deviceOwnerAuthentication,
                                                           localizedReason: "Unlock your money")
            guard passed == true else { return }
        }
        locked = false
        show(false)
    }

    private func show(_ visible: Bool) {
        guard visible else {
            window?.isHidden = true
            window = nil
            return
        }
        guard window == nil,
              let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first
        else { return }
        let cover = UIWindow(windowScene: scene)
        cover.windowLevel = .alert + 1
        // Match an in-app light or dark choice.
        switch UserDefaults.standard.string(forKey: SettingsKey.appearance) {
        case AppearanceChoice.light.rawValue: cover.overrideUserInterfaceStyle = .light
        case AppearanceChoice.dark.rawValue: cover.overrideUserInterfaceStyle = .dark
        default: break
        }
        cover.rootViewController = UIHostingController(rootView: LockView(lock: self))
        cover.isHidden = false
        window = cover
    }
}

private struct LockView: View {
    let lock: AppLock

    var body: some View {
        ZStack {
            ScreenBackground()
            VStack(spacing: Theme.Space.l) {
                Image(systemName: "lock.fill").font(.largeTitle).foregroundStyle(Theme.accent)
                Text("Dusk is locked").textRole(.titleInline).foregroundStyle(Theme.ink)
                if lock.locked {
                    PrimaryButton(title: "Unlock") { Task { await lock.unlock() } }
                        .frame(maxWidth: 260)
                }
            }
        }
    }
}
