import AppIntents
import Foundation

/// Run by a Shortcuts Message automation, which passes in the text. The app cannot read SMS.
struct LogCardTransactionIntent: AppIntent {
    static let title: LocalizedStringResource = "Log card transaction"
    static let description = IntentDescription("Logs a card payment from the text of a bank message.")
    static let openAppWhenRun = false

    @Parameter(title: "Message", inputOptions: String.IntentInputOptions(multiline: true))
    var message: String

    static var parameterSummary: some ParameterSummary {
        Summary("Log card transaction from \(\.$message)")
    }

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let context = Store.shared.mainContext
        Store.seedCategories(context)
        let outcome = try CardLogger.log(message, context: context, base: SettingsKey.baseCurrency)
        let dialog: IntentDialog
        switch outcome {
        case let .logged(title, amount, needsRate):
            await Notifications.checkBudgets(context)
            dialog = needsRate
                ? "Logged \(amount) at \(title). Add an exchange rate in Dusk to count it."
                : "Logged \(amount) at \(title)."
        case .duplicate: dialog = "Already logged."
        case .ignored: dialog = "Not a card payment, so nothing was logged."
        case .noAccount: dialog = "Add an account in Dusk first."
        }
        return .result(dialog: dialog)
    }
}

struct DuskShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: LogCardTransactionIntent(),
                    phrases: ["Log card transaction in \(.applicationName)"],
                    shortTitle: "Log card transaction",
                    systemImageName: "creditcard")
    }
}
