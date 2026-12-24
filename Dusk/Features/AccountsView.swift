import SwiftData
import SwiftUI

struct AccountsView: View {
    @Query(sort: \Account.createdAt) private var accounts: [Account]
    @Query private var rates: [ExchangeRate]
    @Query private var goals: [Goal]
    @Environment(\.baseCurrency) private var base

    private var converter: Converter {
        Converter(base: base, rates: Dictionary(rates.map { ($0.code, $0.rate) }, uniquingKeysWith: { a, _ in a }))
    }

    private var sections: [(String, [Account])] {
        [("Bank and savings", accounts.filter { $0.kind == .bank || $0.kind == .savings }),
         ("Cash and wallets", accounts.filter { $0.kind == .cash || $0.kind == .wallet }),
         ("Cards", accounts.filter { $0.kind == .card })].filter { !$0.1.isEmpty }
    }

    var body: some View {
        let totals = Ledger.totals(accounts, converter: converter)
        ScreenScroll {
            Card {
                AdaptiveStack(alignment: .top, spacing: 0) {
                    summary("Assets", Money.plain(totals.assets), Theme.ink, .leading)
                    summary("Owed", Money.plain(totals.owed), Theme.expense, .leading)
                    summary("Net · \(base)", Money.plain(totals.net), Theme.ink, .trailing)
                }
            }
            ForEach(sections, id: \.0) { section in
                SectionHeader(title: section.0)
                ListCard(data: section.1) { account in
                    NavigationLink {
                        AccountFormView(account: account)
                    } label: {
                        AccountRow(account: account, converter: converter, detail: detail(account))
                    }
                    .buttonStyle(.plain)
                }
            }
            NavigationLink(value: HomeRoute.goals) {
                Card {
                    HStack {
                        Text("Savings goals").textRole(.bodyStrong).foregroundStyle(Theme.ink)
                        Spacer()
                        Text("\(goals.count) active").textRole(.bodyStrong, size: 13.5).foregroundStyle(Theme.accent)
                    }
                }
            }
            .buttonStyle(.plain)
        }
        .navigationTitle("Accounts")
        .navigationBarTitleDisplayMode(.inline)
        .toolbarVisibility(.hidden, for: .tabBar)
        .toolbar {
            NavigationLink { AccountFormView() } label: { Image(systemName: "plus") }
                .accessibilityLabel("Add account")
        }
    }

    private func summary(_ title: String, _ value: String, _ color: Color, _ alignment: HorizontalAlignment) -> some View {
        VStack(alignment: alignment, spacing: 2) {
            Text(title).textRole(.caption).foregroundStyle(Theme.inkMuted)
            MoneyText(text: value, size: 18, color: color)
        }
        .frame(maxWidth: .infinity, alignment: alignment == .leading ? .leading : .trailing)
        .accessibilityElement(children: .combine)
    }

    /// Foreign accounts show their rate; cards show their limit.
    private func detail(_ account: Account) -> String? {
        if account.isDebitCard { return nil }
        if account.kind == .card {
            let parts = [account.creditLimit.map { "Limit \(Money.digits($0))" },
                         account.dueDay.map { "due \(AccountText.nextDue(day: $0))" }].compactMap { $0 }
            return parts.isEmpty ? nil : parts.joined(separator: " · ")
        }
        guard account.currencyCode != base, let rate = converter.rate(account.currencyCode) else { return nil }
        let own = Money.foreign(Ledger.balance(of: account), account.currencyCode)
        return "\(own) · 1 \(Currency.named(account.currencyCode).symbol) = \(Money.digits(rate))"
    }
}
