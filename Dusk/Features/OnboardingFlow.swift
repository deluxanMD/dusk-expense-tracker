import SwiftData
import SwiftUI

private enum OnboardingStep: Hashable { case currency, account, sms }

struct OnboardingFlow: View {
    @State private var path: [OnboardingStep] = OnboardingFlow.initialPath
    @AppStorage(SettingsKey.onboarded) private var onboarded = false

    private static var initialPath: [OnboardingStep] {
        switch LaunchRoute.current {
        case "currency": [.currency]
        case "firstAccount": [.currency, .account]
        case "sms": [.currency, .account, .sms]
        default: []
        }
    }

    var body: some View {
        NavigationStack(path: $path) {
            WelcomeView { path.append(.currency) }
                .navigationDestination(for: OnboardingStep.self) { step in
                    switch step {
                    case .currency:
                        CurrencyPickerView(continueTitle: "Continue with") { path.append(.account) }
                    case .account:
                        AccountFormView(title: "Add your first account", actionTitle: "Continue") { path.append(.sms) }
                    case .sms:
                        SMSSetupView(skipTitle: "Not now, I’ll add them myself") { onboarded = true }
                    }
                }
        }
    }
}

private struct WelcomeView: View {
    let start: () -> Void

    var body: some View {
        ScreenScroll(spacing: 22) {
            artwork
            VStack(alignment: .leading, spacing: 8) {
                Text("Dusk").textRole(.bodyStrong).foregroundStyle(Theme.accent)
                Text("All your money, in one calm place")
                    .textRole(.titleLarge, size: 33).foregroundStyle(Theme.ink)
                    .accessibilityAddTraits(.isHeader)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Card(isList: true) {
                IconRow(symbol: "wallet.bifold", tile: 1, title: "Every account",
                        subtitle: "Bank, cash and cards in any currency", minHeight: 68) {}
                Hairline()
                IconRow(symbol: "star", tile: 2, title: "Flexible budgets",
                        subtitle: "Mix categories, tags and date ranges", minHeight: 68) {}
                Hairline()
                IconRow(symbol: "shield", tile: 5, title: "Private by design",
                        subtitle: "Lock with Face ID", minHeight: 68) {}
            }
        }
        .bottomAction { PrimaryButton(title: "Get started", action: start) }
        .toolbarVisibility(.hidden, for: .navigationBar)
    }

    /// Two overlapping discs under a glass sample card.
    private var artwork: some View {
        ZStack(alignment: .topLeading) {
            Circle().fill(LinearGradient(colors: [Color(hex: 0xFF9A76), Color(hex: 0xD93A5E)],
                                         startPoint: .topLeading, endPoint: .bottomTrailing))
                .frame(width: 170, height: 170).offset(x: 28, y: 16)
            Circle().fill(LinearGradient(colors: [Color(hex: 0xB44BA8), Color(hex: 0x4E1A62)],
                                         startPoint: .topLeading, endPoint: .bottomTrailing))
                .frame(width: 150, height: 150).offset(x: 132, y: 60)
            VStack(alignment: .leading, spacing: 6) {
                Text("Total assets").font(.system(size: 12, weight: .semibold))
                Text("1,574,850").font(.system(size: 27, weight: .bold, design: .rounded)).monospacedDigit()
                Text("LKR · EUR · USD").font(.system(size: 12))
            }
            .foregroundStyle(.white)
            .padding(18)
            .frame(width: 200, height: 122, alignment: .topLeading)
            .glassEffect(.regular.tint(Color(hex: 0x3E0E4A, opacity: 0.56)), in: .rect(cornerRadius: 30))
            .offset(x: 60, y: 70)
        }
        .frame(width: 318, height: 220, alignment: .topLeading)
        .accessibilityHidden(true)
    }
}

struct CurrencyPickerView: View {
    var continueTitle: String? = nil
    var done: () -> Void = {}
    @AppStorage(SettingsKey.currency) private var stored = SettingsKey.baseCurrency
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @State private var selected = SettingsKey.baseCurrency
    @State private var needsRate = false

    var body: some View {
        ScreenScroll {
            Text("Totals are converted into this. Each account can keep its own currency.")
                .textRole(.body).foregroundStyle(Theme.inkMuted)
                .frame(maxWidth: .infinity, alignment: .leading)
            ListCard(data: Currency.all) { currency in
                Button {
                    selected = currency.code
                    if continueTitle == nil { apply() }
                } label: {
                    IconRow(symbol: "", tile: currency.tile, tileText: currency.symbol,
                            title: currency.name, subtitle: currency.code, minHeight: 62) {
                        Image(systemName: "checkmark").fontWeight(.semibold)
                            .foregroundStyle(Theme.accent)
                            .opacity(selected == currency.code ? 1 : 0)
                    }
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(selected == currency.code ? .isSelected : [])
            }
        }
        .navigationTitle("Default currency")
        .navigationBarTitleDisplayMode(.inline)
        .bottomAction {
            if let continueTitle {
                PrimaryButton(title: "\(continueTitle) \(selected)") {
                    apply()
                    done()
                }
            }
        }
        .onAppear { selected = stored }
        .alert("Add an exchange rate first", isPresented: $needsRate) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("Your budgets need converting. Add a rate for this currency under Exchange rates, then choose it again.")
        }
    }

    private func apply() {
        guard Store.changeBase(from: stored, to: selected, context) else {
            selected = stored
            needsRate = true
            return
        }
        stored = selected
        if continueTitle == nil { dismiss() }
    }
}

struct SMSSetupView: View {
    var skipTitle: String? = nil
    let done: () -> Void
    @Environment(\.openURL) private var openURL

    var body: some View {
        ScreenScroll {
            VStack(alignment: .leading, spacing: 6) {
                Text("Card spending that logs itself").textRole(.titleLarge, size: 28).foregroundStyle(Theme.ink)
                    .accessibilityAddTraits(.isHeader)
                Text("When your bank texts you about a card payment, it shows up here as a transaction.")
                    .textRole(.body).foregroundStyle(Theme.inkMuted)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            example
            Card(isList: true) {
                step(1, "Add a Message automation", "In Shortcuts, choose your bank as sender")
                Hairline()
                step(2, "Add “Log card transaction”", "Our action, which receives the text")
                Hairline()
                step(3, "Let it run without asking", "So new payments log on their own")
            }
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: "shield").foregroundStyle(Theme.accent)
                Text("iPhone never gives us your inbox. We get only the texts your automation sends, read them on this device and ignore one-time codes.")
                    .textRole(.caption).foregroundStyle(Theme.inkMuted)
            }
            .padding(.horizontal, 6)
        }
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) { Tag(text: "Optional") }
                .sharedBackgroundVisibility(.hidden)
        }
        .bottomAction {
            PrimaryButton(title: "Set up in Shortcuts") {
                if let url = URL(string: "shortcuts://") { openURL(url) }
                done()
            }
            if let skipTitle {
                Button(skipTitle, action: done)
                    .textRole(.bodyStrong, size: 13.5)
                    .frame(minHeight: 44)
            }
        }
    }

    private var example: some View {
        VStack(spacing: 4) {
            VStack(alignment: .leading, spacing: 3) {
                Text("MYBANK · sample SMS").textRole(.caption, weight: .bold).foregroundStyle(Theme.inkMuted)
                Text("Card ending 4417 used for LKR 8,450.00 at SUPERMARKET on 24 Dec.")
                    .textRole(.body, size: 13.5).foregroundStyle(Theme.ink)
            }
            .padding(.horizontal, 15).padding(.vertical, 12)
            .frame(maxWidth: 300, alignment: .leading)
            .glassEffect(.regular, in: UnevenRoundedRectangle(topLeadingRadius: 22, bottomLeadingRadius: 6,
                                                              bottomTrailingRadius: 22, topTrailingRadius: 22))
            .frame(maxWidth: .infinity, alignment: .leading)
            Image(systemName: "arrow.down").fontWeight(.bold).foregroundStyle(.white)
                .frame(width: 34, height: 34)
                .background(Theme.primaryGradient, in: Circle())
                .accessibilityHidden(true)
            Card(isList: true) {
                IconRow(symbol: "cart", tile: 1, title: "Supermarket", subtitle: "Groceries · card 4417") {
                    Text("\(Money.minus)8,450").textRole(.amount).foregroundStyle(Theme.expense)
                }
            }
        }
    }

    private func step(_ number: Int, _ title: String, _ detail: String) -> some View {
        HStack(spacing: Theme.Space.m) {
            Text("\(number)").font(.system(size: 14, weight: .bold, design: .rounded)).foregroundStyle(.white)
                .frame(width: 30, height: 30).background(Theme.tile(2), in: Circle())
            VStack(alignment: .leading, spacing: 2) {
                Text(title).textRole(.bodyStrong).foregroundStyle(Theme.ink)
                Text(detail).textRole(.caption).foregroundStyle(Theme.inkMuted)
            }
            Spacer(minLength: 0)
        }
        .frame(minHeight: 62)
        .accessibilityElement(children: .combine)
    }
}
