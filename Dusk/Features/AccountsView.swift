import Charts
import SwiftData
import SwiftUI

struct AccountsView: View {
    @Query(sort: \Account.createdAt) private var accounts: [Account]
    @Query private var rates: [ExchangeRate]
    @Query private var goals: [Goal]
    @Environment(\.baseCurrency) private var base
    @Environment(\.hideBalances) private var hidden

    @State private var range = AssetRange.half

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
            if !accounts.isEmpty {
                assetsChart
                rangePicker
            }
            Card {
                AdaptiveStack(alignment: .top, spacing: 0) {
                    summary("Assets", Money.plain(totals.assets), Theme.signed(totals.assets), .leading)
                    summary("Owed", Money.plain(totals.owed), Theme.signed(totals.owed), .center)
                    summary("Net · \(base)", Money.plain(totals.net), Theme.signed(totals.net), .trailing)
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

    private var assetsChart: some View {
        let earliest = accounts.flatMap { ($0.outgoing ?? []) + ($0.incoming ?? []) }.map(\.date).min()
        let points = Ledger.series(accounts, converter: converter, dates: range.dates(earliest: earliest))
        let now = points.last!.totals.assets
        let change = now - points.first!.totals.assets
        let first = points.first!.date
        let since = !range.isByMonth ? first.formatted(.dateTime.day().month(.abbreviated))
            : points.count < 12 ? first.formatted(.dateTime.month(.wide))
            : first.formatted(.dateTime.month(.abbreviated).year())
        let period = range == .yearToDate ? "this year" : "since \(since)"
        let caption = hidden || change == 0 ? period.prefix(1).uppercased() + period.dropFirst()
            : "\(change < 0 ? "Down" : "Up") \(Money.digits(change)) \(period)"
        let unit: Calendar.Component = range.isByMonth ? .month : .day
        // Red when assets fell over the range. Hidden balances don't give the direction away.
        let trend = !hidden && change < 0 ? Theme.expense : Theme.income
        return Card {
            VStack(alignment: .leading, spacing: 2) {
                Text("Total assets").textRole(.caption, weight: .bold).foregroundStyle(Theme.inkMuted)
                MoneyText(text: Money.plain(now), size: 24, color: Theme.signed(now))
                Text(caption).textRole(.caption)
                    .foregroundStyle(hidden || change == 0 ? Theme.inkMuted : Theme.signed(change))
            }
            .accessibilityElement(children: .combine)
            Chart(points, id: \.date) { point in
                let value = point.totals.assets.double
                let label = range.isByMonth ? point.date.formatted(.dateTime.month(.wide).year())
                    : point.date.formatted(.dateTime.day().month(.wide))
                AreaMark(x: .value("Date", point.date, unit: unit), y: .value("Assets", value))
                    .foregroundStyle(Theme.fade(trend))
                    .accessibilityHidden(true)
                LineMark(x: .value("Date", point.date, unit: unit), y: .value("Assets", value))
                    .lineStyle(StrokeStyle(lineWidth: 2.6))
                    .foregroundStyle(trend)
                    .accessibilityLabel(label)
                    .accessibilityValue(hidden ? "Amount hidden" : Money.plain(point.totals.assets))
                if point.date == points.last?.date {
                    PointMark(x: .value("Date", point.date, unit: unit), y: .value("Assets", value))
                        .foregroundStyle(trend)
                        .accessibilityHidden(true)
                }
            }
            .chartXAxis {
                switch range {
                case .week:
                    AxisMarks(values: .stride(by: .day)) { AxisValueLabel(format: .dateTime.weekday(.abbreviated), centered: true) }
                case .month:
                    // Stops short of the last day, whose label would be cut off.
                    AxisMarks(values: stride(from: 0, to: points.count - 5, by: 8).map { points[$0].date }) { AxisValueLabel(format: .dateTime.day().month(.abbreviated)) }
                case .quarter, .half:
                    AxisMarks(values: .stride(by: .month)) { AxisValueLabel(format: .dateTime.month(.abbreviated), centered: range.isByMonth) }
                case .yearToDate:
                    AxisMarks(values: stride(from: 0, to: points.count - 1, by: 3).map { points[$0].date }) {
                        AxisValueLabel(format: .dateTime.month(.abbreviated))
                    }
                case .year:
                    AxisMarks(values: .stride(by: .month, count: 2)) { AxisValueLabel(format: .dateTime.month(.abbreviated)) }
                case .twoYears, .all:
                    AxisMarks(values: .automatic(desiredCount: 4)) { AxisValueLabel(format: .dateTime.month(.abbreviated).year()) }
                }
            }
            .trailingAmountAxis(hidden: hidden)
            .frame(height: 150)
        }
    }

    private var rangePicker: some View {
        Picker("Range", selection: $range) {
            ForEach(AssetRange.allCases) { Text($0.rawValue).accessibilityLabel($0.spoken).tag($0) }
        }
        .pickerStyle(.segmented)
    }

    private func summary(_ title: String, _ value: String, _ color: Color, _ alignment: HorizontalAlignment) -> some View {
        VStack(alignment: alignment, spacing: 2) {
            Text(title).textRole(.caption).foregroundStyle(Theme.inkMuted)
            MoneyText(text: value, size: 18, color: color)
        }
        .frame(maxWidth: .infinity, alignment: Alignment(horizontal: alignment, vertical: .center))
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
