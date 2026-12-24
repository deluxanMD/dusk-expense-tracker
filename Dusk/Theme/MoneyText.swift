import SwiftUI

/// An amount in rounded tabular digits, masked when balances are hidden.
struct MoneyText: View {
    let text: String
    var size: CGFloat = 15
    var weight: Font.Weight = .bold
    var color: Color = Theme.ink
    var role: TextRole = .amount
    @Environment(\.hideBalances) private var hidden

    var body: some View {
        Text(hidden ? "••••" : text)
            .textRole(role, size: size, weight: weight)
            .foregroundStyle(color)
            .lineLimit(1)
            .minimumScaleFactor(0.6)
            .accessibilityLabel(hidden ? "Amount hidden" : text)
    }
}

extension MoneyText {
    /// Default-currency figure, coloured and signed for money in or out.
    static func txn(_ txn: Txn, converter: Converter) -> MoneyText {
        if let amount = txn.originalAmount, let code = txn.originalCurrency, txn.amount == 0 {
            return MoneyText(text: Money.foreign(-amount, code), color: Theme.expense)
        }
        let code = txn.account?.currencyCode ?? converter.base
        let signed = txn.kind == .expense ? -txn.amount : txn.amount
        let showPlus = txn.kind == .income
        let color = txn.kind == .expense ? Theme.expense : txn.kind == .income ? Theme.income : Theme.ink
        let value = txn.kind == .transfer ? txn.amount : signed
        if let converted = converter.toBase(value, from: code) {
            return MoneyText(text: Money.plain(converted, showPlus: showPlus), color: color)
        }
        return MoneyText(text: Money.foreign(value, code), color: color)
    }
}
