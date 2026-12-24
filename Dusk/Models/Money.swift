import Foundation

struct Currency: Identifiable, Hashable, Sendable {
    let code: String
    let name: String
    let symbol: String
    let tile: Int
    var id: String { code }

    static let all: [Currency] = [
        .init(code: "LKR", name: "Sri Lankan rupee", symbol: "Rs", tile: 1),
        .init(code: "USD", name: "US dollar", symbol: "$", tile: 6),
        .init(code: "EUR", name: "Euro", symbol: "€", tile: 5),
        .init(code: "GBP", name: "British pound", symbol: "£", tile: 2),
        .init(code: "SGD", name: "Singapore dollar", symbol: "S$", tile: 3),
        .init(code: "INR", name: "Indian rupee", symbol: "₹", tile: 4),
        .init(code: "AUD", name: "Australian dollar", symbol: "A$", tile: 1),
    ]
    static func named(_ code: String) -> Currency {
        all.first { $0.code == code } ?? .init(code: code, name: code, symbol: code, tile: 1)
    }
}

enum Money {
    static let minus = "\u{2212}"

    /// Grouped digits; decimals only when there are any, unless `cents` is set.
    static func digits(_ value: Decimal, cents: Bool = false, locale: Locale = .current) -> String {
        var source = abs(value), rounded = Decimal()
        NSDecimalRound(&rounded, &source, 2, .plain)
        var whole = Decimal(), copy = rounded
        NSDecimalRound(&whole, &copy, 0, .down)
        let places = cents || rounded != whole ? 2 : 0
        return rounded.formatted(.number.precision(.fractionLength(places)).grouping(.automatic).locale(locale))
    }

    /// Default-currency figure: `485,250`, `−42,300`, `+420,000`.
    static func plain(_ value: Decimal, showPlus: Bool = false, locale: Locale = .current) -> String {
        sign(value, showPlus) + digits(value, locale: locale)
    }

    /// Figure in its own currency: `€2,400.00`, `LKR 8,450.00`.
    static func foreign(_ value: Decimal, _ code: String, locale: Locale = .current) -> String {
        let symbol = code == "LKR" ? "LKR " : Currency.named(code).symbol
        return sign(value, false) + symbol + digits(value, cents: true, locale: locale)
    }

    private static func sign(_ value: Decimal, _ showPlus: Bool) -> String {
        value < 0 ? minus : (showPlus && value > 0 ? "+" : "")
    }

    static func parse(_ text: String) -> Decimal? {
        let grouping = Locale.current.groupingSeparator ?? ","
        let decimal = Locale.current.decimalSeparator ?? "."
        let cleaned = text
            .replacingOccurrences(of: grouping, with: "")
            .replacingOccurrences(of: decimal, with: ".")
            .replacingOccurrences(of: minus, with: "-")
            .trimmingCharacters(in: .whitespaces)
        guard cleaned.wholeMatch(of: /-?\d+(\.\d*)?|-?\.\d+/) != nil else { return nil }
        return Decimal(string: cleaned, locale: Locale(identifier: "en_US_POSIX"))
    }
}

extension Decimal {
    var double: Double { NSDecimalNumber(decimal: self).doubleValue }
    var rounded2: Decimal {
        var source = self, result = Decimal()
        NSDecimalRound(&result, &source, 2, .plain)
        return result
    }
}

/// Converts into the default currency using the user's own rates.
struct Converter: Sendable {
    var base: String
    var rates: [String: Decimal]

    func rate(_ code: String) -> Decimal? {
        code == base ? 1 : rates[code]
    }

    func toBase(_ amount: Decimal, from code: String) -> Decimal? {
        rate(code).map { (amount * $0).rounded2 }
    }

    func convert(_ amount: Decimal, from: String, to: String) -> Decimal? {
        if from == to { return amount }
        guard let a = rate(from), let b = rate(to), b != 0 else { return nil }
        return (amount * a / b).rounded2
    }

    /// Rates re-expressed against a new default currency. Empty if the new one has no rate.
    func rebased(to newBase: String) -> [String: Decimal] {
        if newBase == base { return rates }
        guard let pivot = rates[newBase], pivot != 0 else { return [:] }
        var result = rates.mapValues { $0 / pivot }
        result[base] = 1 / pivot
        result[newBase] = nil
        return result
    }
}
