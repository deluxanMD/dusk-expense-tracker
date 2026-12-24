import Foundation

struct Totals: Equatable {
    var assets: Decimal = 0
    /// Zero or negative.
    var owed: Decimal = 0
    var net: Decimal { assets + owed }
    /// Currencies left out because they have no rate.
    var missing: Set<String> = []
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

    /// A transaction's value in the default currency.
    static func value(_ txn: Txn, _ converter: Converter) -> Decimal {
        converter.toBase(txn.amount, from: txn.account?.currencyCode ?? converter.base) ?? 0
    }

    static func sum(_ txns: [Txn], _ kind: TxnKind, in interval: DateInterval, _ converter: Converter) -> Decimal {
        txns.filter { $0.kind == kind && $0.date >= interval.start && $0.date < interval.end }
            .reduce(0) { $0 + value($1, converter) }
    }
}
