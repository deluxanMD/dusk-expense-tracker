import SwiftData
import SwiftUI

enum HomeRoute: Hashable { case settings, accounts, bills, goals }

struct HomeView: View {
    @Query(sort: \Account.createdAt) private var accounts: [Account]
    @Query private var txns: [Txn]
    @Query private var rates: [ExchangeRate]
    @Query(sort: \Bill.nextDue) private var bills: [Bill]
    @Environment(\.baseCurrency) private var base
    @AppStorage(SettingsKey.name) private var name = ""
    @State private var path: [HomeRoute] = HomeView.initialPath

    private static var initialPath: [HomeRoute] {
        switch LaunchRoute.current {
        case "settings": [.settings]
        case "accounts": [.accounts]
        case "bills": [.bills]
        case "goals": [.accounts, .goals]
        default: []
        }
    }

    private var converter: Converter {
        Converter(base: base, rates: Dictionary(rates.map { ($0.code, $0.rate) }, uniquingKeysWith: { a, _ in a }))
    }

    var body: some View {
        NavigationStack(path: $path) {
            ScreenScroll {
                header
                hero
                HStack {
                    SectionHeader(title: "Accounts")
                    NavigationLink("See all", value: HomeRoute.accounts)
                        .textRole(.bodyStrong, size: 13.5)
                        .frame(minHeight: 44)
                }
                if accounts.isEmpty {
                    Card { Text("Add an account to see your money here.").textRole(.body).foregroundStyle(Theme.inkMuted) }
                } else {
                    ListCard(data: accounts) { AccountRow(account: $0, converter: converter) }
                }
                if let bill = bills.first {
                    NavigationLink(value: HomeRoute.bills) {
                        Card(isList: true) {
                            IconRow(symbol: bill.symbol, tile: bill.tile, title: "\(bill.name) bill",
                                    subtitle: "\(BillText.due(bill.nextDue)) · \(bill.frequency.title.lowercased())",
                                    minHeight: 60) {
                                MoneyText(text: BillText.amount(bill, converter))
                            }
                        }
                    }
                    .buttonStyle(.plain)
                }
            }
            .toolbarVisibility(.hidden, for: .navigationBar)
            .navigationDestination(for: HomeRoute.self) { route in
                switch route {
                case .settings: SettingsView()
                case .accounts: AccountsView()
                case .bills: BillsView()
                case .goals: GoalsView()
                }
            }
        }
    }

    private var header: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(greeting).textRole(.caption).foregroundStyle(Theme.inkMuted)
                Text(name.isEmpty ? "Welcome" : "Welcome, \(name)")
                    .textRole(.titleLarge, size: 26).foregroundStyle(Theme.ink)
                    .accessibilityAddTraits(.isHeader)
            }
            Spacer()
            NavigationLink(value: HomeRoute.settings) {
                Image(systemName: "person").font(.title3).frame(width: 30, height: 30)
            }
            .buttonStyle(.glass)
            .buttonBorderShape(.circle)
            .accessibilityLabel("Settings")
        }
    }

    private var greeting: String {
        switch Calendar.current.component(.hour, from: .now) {
        case 5..<12: "Good morning"
        case 12..<18: "Good afternoon"
        default: "Good evening"
        }
    }

    private var hero: some View {
        let totals = Ledger.totals(accounts, converter: converter)
        let month = Calendar.current.dateInterval(of: .month, for: .now)!
        let label = Date.now.formatted(.dateTime.month(.abbreviated))
        return VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text("Total assets").font(.footnote.weight(.semibold))
                Spacer()
                Text(base).font(.caption.weight(.bold))
                    .padding(.horizontal, 10).padding(.vertical, 4)
                    .background(.white.opacity(0.18), in: Capsule())
            }
            MoneyText(text: Money.plain(totals.assets), size: 38, weight: .heavy, color: .white, role: .amountHero)
            HeroCaption(totals: totals)
            AdaptiveStack(spacing: 10) {
                stat("Income · \(label)", Money.plain(Ledger.sum(txns, .income, in: month, converter), showPlus: true))
                stat("Spent · \(label)", Money.plain(-Ledger.sum(txns, .expense, in: month, converter)))
            }
            .padding(.top, 10)
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 20).padding(.vertical, 18)
        .background(Theme.heroGradient, in: RoundedRectangle(cornerRadius: Theme.Radius.hero, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: Theme.Radius.hero, style: .continuous).strokeBorder(.white.opacity(0.35)))
        .shadow(color: Color(hex: 0x821E64, opacity: 0.3), radius: 18, y: 14)
        .accessibilityElement(children: .combine)
    }

    private func stat(_ label: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label).font(.caption2)
            MoneyText(text: value, size: 16, color: .white)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 12).padding(.vertical, 9)
        .background(.white.opacity(0.16), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(.white.opacity(0.3)))
    }
}

private struct HeroCaption: View {
    let totals: Totals
    @Environment(\.hideBalances) private var hidden

    var body: some View {
        Text(text).font(.caption)
    }

    private var text: String {
        if !totals.missing.isEmpty { return "Add a rate for \(totals.missing.sorted().joined(separator: ", ")) to include it" }
        if hidden { return "Balances hidden" }
        if totals.owed == 0 { return "Net worth \(Money.plain(totals.net))" }
        return "Net worth \(Money.plain(totals.net)) after \(Money.digits(totals.owed)) owed"
    }
}

struct AccountRow: View {
    let account: Account
    let converter: Converter
    var detail: String? = nil

    var body: some View {
        let balance = Ledger.balance(of: account)
        let converted = converter.toBase(balance, from: account.currencyCode)
        IconRow(symbol: account.kind.symbol, tile: account.kind.tile, title: account.name,
                subtitle: detail ?? subtitle(balance)) {
            if !account.isDebitCard {
                MoneyText(text: converted.map { Money.plain($0) } ?? Money.foreign(balance, account.currencyCode),
                          color: balance < 0 ? Theme.expense : Theme.ink)
            }
        }
    }

    private func subtitle(_ balance: Decimal) -> String {
        if account.isDebitCard {
            return ["Debit", account.cardLast4.map { "ends \($0)" },
                    account.linkedAccount.map { "from \($0.name)" } ?? "not linked"]
                .compactMap { $0 }.joined(separator: " · ")
        }
        if account.currencyCode != converter.base {
            return Money.foreign(balance, account.currencyCode)
        }
        if account.kind == .card {
            return ["Owed", account.dueDay.map { "due \(AccountText.nextDue(day: $0))" }]
                .compactMap { $0 }.joined(separator: " · ")
        }
        let kind = account.kind == .bank ? "Current" : account.kind == .cash ? "Wallet" : account.kind.title
        return "\(kind) · \(account.currencyCode)"
    }
}

enum AccountText {
    static func nextDue(day: Int, from date: Date = .now) -> String {
        let calendar = Calendar.current
        let start = calendar.startOfDay(for: date).addingTimeInterval(-1)
        let next = calendar.nextDate(after: start, matching: DateComponents(day: day),
                                     matchingPolicy: .previousTimePreservingSmallerComponents) ?? date
        return next.formatted(.dateTime.day().month(.abbreviated))
    }
}
