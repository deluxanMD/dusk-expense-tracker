import Foundation

/// A card payment read from a bank's text message.
struct CardPayment: Equatable, Sendable {
    var amount: Decimal
    var currency: String
    var merchant: String
    var last4: String?
}

/// Runs on device. Returns nil for one-time codes and anything that is not a card payment.
enum CardMessageParser {
    static func parse(_ message: String, defaultCurrency: String) -> CardPayment? {
        let text = message.replacingOccurrences(of: "\n", with: " ")
        let lower = text.lowercased()
        let codeWords = /\b(otp|one[- ]?time|verification code|passcode|security code|authentication code)\b/
        let notAPayment = /\b(declined|failed|unsuccessful|reversed|reversal|refund(ed)?|credited|received)\b/
        let payment = /\b(used|spent|purchase|debited|charged|paid|payment|withdrawn|withdrawal|transaction|txn)\b/
        guard lower.firstMatch(of: codeWords) == nil,
              lower.firstMatch(of: notAPayment) == nil,
              lower.firstMatch(of: payment) != nil,
              let found = amount(in: text, defaultCurrency: defaultCurrency) else { return nil }
        return CardPayment(amount: found.0, currency: found.1,
                           merchant: merchant(in: text) ?? "Card payment", last4: last4(in: text))
    }

    private static func amount(in text: String, defaultCurrency: String) -> (Decimal, String)? {
        let pattern = /(?i)(?:^|[^a-z])(LKR|USD|EUR|GBP|SGD|INR|AUD|Rs\.?|S\$|A\$|US\$|\$|€|£|₹)\s?([0-9][0-9,]*(?:\.[0-9]{1,2})?)/
        for match in text.matches(of: pattern) {
            // Skip balances and limits quoted alongside the payment.
            let lead = String(text[..<match.range.lowerBound].suffix(24)).lowercased()
            if lead.firstMatch(of: /(bal|balance|limit|available|avl)[^0-9]*$/) != nil { continue }
            guard let value = Decimal(string: match.2.replacingOccurrences(of: ",", with: ""),
                                      locale: Locale(identifier: "en_US_POSIX")), value > 0 else { continue }
            return (value, code(for: String(match.1), defaultCurrency: defaultCurrency))
        }
        return nil
    }

    private static func code(for symbol: String, defaultCurrency: String) -> String {
        switch symbol.uppercased() {
        case "RS", "RS.": ["INR", "LKR"].contains(defaultCurrency) ? defaultCurrency : "LKR"
        case "$": ["USD", "SGD", "AUD"].contains(defaultCurrency) ? defaultCurrency : "USD"
        case "US$": "USD"
        case "S$": "SGD"
        case "A$": "AUD"
        case "€": "EUR"
        case "£": "GBP"
        case "₹": "INR"
        default: symbol.uppercased()
        }
    }

    private static func merchant(in text: String) -> String? {
        let pattern = /(?i)\bat\s+(.+?)(?=\s+on\s+\d|\s+dated?\b|\s+using\b|\.\s|\.$|,\s|;|\s+-\s|$)/
        for match in text.matches(of: pattern) {
            let name = String(match.1).trimmingCharacters(in: .whitespacesAndNewlines)
            // "at 14:05" is a time, not a shop.
            if name.isEmpty || name.first?.isNumber == true && name.contains(":") { continue }
            return name == name.uppercased() ? name.capitalized : name
        }
        return nil
    }

    private static func last4(in text: String) -> String? {
        let pattern = /(?i)(?:card|a\/c|account)[^0-9]{0,24}?(\d{4})(?!\d)/
        return text.firstMatch(of: pattern).map { String($0.1) }
    }

    /// Keyword fallback when there is no earlier payment to the same shop.
    static func categoryName(forMerchant merchant: String) -> String? {
        let lower = merchant.lowercased()
        let words: [(String, [String])] = [
            ("Groceries", ["supermarket", "grocer", "market", "mart", "food city"]),
            ("Dining out", ["restaurant", "cafe", "café", "coffee", "pizza", "burger", "bakery", "dining"]),
            ("Transport", ["fuel", "petrol", "station", "uber", "taxi", "parking"]),
            ("Health", ["pharmacy", "hospital", "clinic", "medical"]),
            ("Fun", ["cinema", "theatre", "game", "streaming"]),
            ("Travel", ["airline", "hotel", "airways"]),
            ("Bills", ["electric", "water board", "telecom", "internet", "insurance"]),
            ("Shopping", ["shop", "store", "fashion", "mall"]),
        ]
        return words.first { $0.1.contains { lower.contains($0) } }?.0
    }
}
