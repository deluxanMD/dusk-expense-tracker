import Foundation

struct Totals: Equatable {
    var assets: Decimal = 0
    /// Zero or negative.
    var owed: Decimal = 0
    var net: Decimal { assets + owed }
    /// Currencies left out because they have no rate.
    var missing: Set<String> = []
}

/// How far back the total assets chart goes.
enum AssetRange: String, CaseIterable, Identifiable {
    case week = "1W", month = "1M", quarter = "3M", half = "6M", yearToDate = "YTD", year = "1Y", twoYears = "2Y", all = "All"
    var id: String { rawValue }

    var spoken: String {
        switch self {
        case .week: "1 week"
        case .month: "1 month"
        case .quarter: "3 months"
        case .half: "6 months"
        case .yearToDate: "This year"
        case .year: "1 year"
        case .twoYears: "2 years"
        case .all: "All time"
        }
    }

    /// Short ranges plot days or weeks; the rest plot month ends.
    var isByMonth: Bool { self != .week && self != .month && self != .quarter }

    /// The dates to plot, oldest first, ending with `now`. `earliest` is the first transaction.
    func dates(now: Date = .now, earliest: Date? = nil, calendar: Calendar = .current) -> [Date] {
        func back(_ component: Calendar.Component, _ count: Int, step: Int = 1) -> [Date] {
            stride(from: count, through: 0, by: -step).map { calendar.date(byAdding: component, value: -$0, to: now)! }
        }
        func monthEnds(_ count: Int) -> [Date] {
            let current = calendar.dateInterval(of: .month, for: now)!.start
            return (1 - count...0).map { offset in
                offset == 0 ? now
                    : calendar.date(byAdding: .month, value: offset + 1, to: current)!.addingTimeInterval(-1)
            }
        }
        switch self {
        case .week: return back(.day, 6)
        case .month: return back(.day, 30)
        case .quarter: return back(.day, 91, step: 7)
        case .half: return monthEnds(6)
        // Starts at last December's end, the balance the year opened with.
        case .yearToDate: return monthEnds(calendar.component(.month, from: now) + 1)
        case .year: return monthEnds(12)
        case .twoYears: return monthEnds(24)
        case .all:
            let first = calendar.dateInterval(of: .month, for: min(earliest ?? now, now))!.start
            let current = calendar.dateInterval(of: .month, for: now)!.start
            // At least two points, so there is a line to draw.
            return monthEnds(max(2, calendar.dateComponents([.month], from: first, to: current).month! + 1))
        }
    }
}

enum Ledger {
    static func balance(of account: Account, asOf date: Date = .distantFuture) -> Decimal {
        var total = account.openingBalance
        for txn in account.outgoing ?? [] where txn.date <= date {
            total += txn.kind == .income ? txn.amount : -txn.amount
        }
        for txn in account.incoming ?? [] where txn.date <= date && txn.kind == .transfer {
            total += txn.receivedAmount ?? txn.amount
        }
        return total
    }

    static func totals(_ accounts: [Account], converter: Converter, asOf date: Date = .distantFuture) -> Totals {
        var totals = Totals()
        for account in accounts where account.includeInTotal {
            let balance = balance(of: account, asOf: date)
            guard let value = converter.toBase(balance, from: account.currencyCode) else {
                totals.missing.insert(account.currencyCode)
                continue
            }
            if value < 0 { totals.owed += value } else { totals.assets += value }
        }
        return totals
    }

    /// Totals as of each date. The last one is today's and counts every transaction.
    /// Past dates convert at today's rate.
    static func series(_ accounts: [Account], converter: Converter, dates: [Date]) -> [(date: Date, totals: Totals)] {
        dates.enumerated().map { index, date in
            (date, totals(accounts, converter: converter, asOf: index == dates.count - 1 ? .distantFuture : date))
        }
    }

    /// A transaction's value in the default currency.
    static func value(_ txn: Txn, _ converter: Converter) -> Decimal {
        converter.toBase(txn.amount, from: txn.account?.currencyCode ?? converter.base) ?? 0
    }

    static func sum(_ txns: [Txn], _ kind: TxnKind, in interval: DateInterval, _ converter: Converter) -> Decimal {
        txns.filter { $0.kind == kind && $0.date >= interval.start && $0.date < interval.end }
            .reduce(0) { $0 + value($1, converter) }
    }
}
