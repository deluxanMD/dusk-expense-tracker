import CryptoKit
import Foundation
import SwiftData

/// Turns a parsed card payment into a transaction.
@MainActor
enum CardLogger {
    enum Outcome: Equatable {
        case logged(title: String, amount: String, needsRate: Bool)
        case duplicate, ignored, noAccount
    }

    static func log(_ message: String, context: ModelContext, base: String, now: Date = .now) throws -> Outcome {
        guard let payment = CardMessageParser.parse(message, defaultCurrency: base) else { return .ignored }
        let normalized = message.lowercased().split(whereSeparator: \.isWhitespace).joined(separator: " ")
        let fingerprint = SHA256.hash(data: Data(normalized.utf8)).map { String(format: "%02x", $0) }.joined()

        // Automations can fire twice for one message.
        let recent = now.addingTimeInterval(-120)
        let earlier = try context.fetch(FetchDescriptor<Txn>(predicate: #Predicate { $0.fingerprint == fingerprint }))
        if earlier.contains(where: { $0.createdAt > recent }) { return .duplicate }

        let accounts = try context.fetch(FetchDescriptor<Account>(sortBy: [SortDescriptor(\.createdAt)]))
        let matched = accounts.first { payment.last4 != nil && $0.cardLast4 == payment.last4 }
        let holding = accounts.holdingMoney
        // A debit card payment comes out of its bank account.
        let account = matched.flatMap { $0.isDebitCard ? $0.linkedAccount : $0 }
            ?? holding.first { $0.kind == .card }
            ?? holding.first { $0.currencyCode == payment.currency }
            ?? holding.first
        guard let account else { return .noAccount }

        let categories = try context.fetch(FetchDescriptor<SpendCategory>())
        let merchant = payment.merchant
        let history = try context.fetch(FetchDescriptor<Txn>(
            predicate: #Predicate { $0.title == merchant }, sortBy: [SortDescriptor(\.date, order: .reverse)]))
        let category = history.first?.category
            ?? categories.first { $0.parent == nil && $0.name == CardMessageParser.categoryName(forMerchant: merchant) }

        let converted = Store.converter(context, base: base)
            .convert(payment.amount, from: payment.currency, to: account.currencyCode)
        let txn = Txn(kind: .expense, amount: converted ?? 0, date: now, title: merchant,
                      account: account, category: category)
        txn.fromSMS = true
        txn.fingerprint = fingerprint
        txn.createdAt = now
        if converted == nil {
            txn.originalAmount = payment.amount
            txn.originalCurrency = payment.currency
        }
        context.insert(txn)
        try context.save()
        return .logged(title: merchant, amount: Money.foreign(payment.amount, payment.currency), needsRate: converted == nil)
    }
}
