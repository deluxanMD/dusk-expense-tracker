import Foundation
import SwiftData

// Every property has a default and every relationship is optional, so CloudKit sync can be
// switched on later without a migration.

enum AccountKind: String, CaseIterable, Identifiable, Sendable {
    case bank, cash, card, savings, wallet
    var id: String { rawValue }
    var title: String { rawValue.capitalized }
    var symbol: String {
        switch self {
        case .bank: "building.columns"
        case .cash: "wallet.bifold"
        case .card: "creditcard"
        case .savings: "banknote"
        case .wallet: "paperplane"
        }
    }
    var tile: Int {
        switch self {
        case .bank: 1
        case .cash: 4
        case .card: 3
        case .savings: 5
        case .wallet: 6
        }
    }
}

enum TxnKind: String, CaseIterable, Identifiable, Sendable {
    case expense, income, transfer
    var id: String { rawValue }
    var title: String { rawValue.capitalized }
}

extension [Account] {
    /// Accounts that money can be recorded against.
    var holdingMoney: [Account] { filter { !$0.isDebitCard } }
}

@Model final class Account {
    var id: UUID = UUID()
    var name: String = ""
    var kindRaw: String = AccountKind.bank.rawValue
    var currencyCode: String = "LKR"
    var openingBalance: Decimal = 0
    var includeInTotal: Bool = true
    var creditLimit: Decimal?
    var dueDay: Int?
    var cardLast4: String?
    /// Cards only. Nil means credit, so cards saved before debit cards existed stay credit.
    var cardTypeRaw: String?
    /// Debit cards only: the account the money comes out of.
    var linkedAccount: Account?
    @Relationship(deleteRule: .nullify, inverse: \Account.linkedAccount) var debitCards: [Account]?
    var createdAt: Date = Date()
    @Relationship(deleteRule: .cascade, inverse: \Txn.account) var outgoing: [Txn]?
    @Relationship(deleteRule: .nullify, inverse: \Txn.toAccount) var incoming: [Txn]?

    var kind: AccountKind {
        get { AccountKind(rawValue: kindRaw) ?? .bank }
        set { kindRaw = newValue.rawValue }
    }

    /// A debit card has no money of its own: its payments are recorded on the linked account.
    var isDebitCard: Bool { kind == .card && cardTypeRaw == "debit" }

    init(name: String, kind: AccountKind, currencyCode: String, openingBalance: Decimal = 0) {
        self.name = name
        self.kindRaw = kind.rawValue
        self.currencyCode = currencyCode
        self.openingBalance = openingBalance
    }
}

@Model final class SpendCategory {
    var id: UUID = UUID()
    var name: String = ""
    var symbol: String = "circle"
    var tile: Int = 1
    var isIncome: Bool = false
    var sortOrder: Int = 0
    @Relationship(deleteRule: .nullify, inverse: \Txn.category) var txns: [Txn]?
    /// Set on a subcategory. There is only one level: a subcategory has no children.
    var parent: SpendCategory?
    @Relationship(deleteRule: .cascade, inverse: \SpendCategory.parent) var children: [SpendCategory]?

    init(name: String, symbol: String, tile: Int, isIncome: Bool = false, sortOrder: Int = 0) {
        self.name = name
        self.symbol = symbol
        self.tile = tile
        self.isIncome = isIncome
        self.sortOrder = sortOrder
    }
}

extension SpendCategory {
    /// The top-level category this counts towards.
    var root: SpendCategory { parent ?? self }
    var fullName: String { parent.map { "\($0.name) › \(name)" } ?? name }
    /// Own id and the parent's, so a budget on a category also counts its subcategories.
    var lineage: [String] { [id.uuidString] + (parent.map { [$0.id.uuidString] } ?? []) }
}

extension [SpendCategory] {
    var roots: [SpendCategory] { filter { $0.parent == nil }.sorted { $0.sortOrder < $1.sortOrder } }

    func children(of parent: SpendCategory) -> [SpendCategory] {
        filter { $0.parent?.id == parent.id }.sorted { $0.sortOrder < $1.sortOrder }
    }

    /// Each category followed by its subcategories.
    var tree: [SpendCategory] { roots.flatMap { [$0] + children(of: $0) } }

    /// Finds a category by name under `parent` (nil means top level).
    func named(_ name: String, under parent: SpendCategory? = nil) -> SpendCategory? {
        first { $0.name == name && $0.parent?.id == parent?.id }
    }
}

@Model final class TagItem {
    var id: UUID = UUID()
    var name: String = ""
    var group: TagGroup?
    init(name: String) { self.name = name }
}

/// Only for organising tags: transactions and budgets refer to tags by name.
@Model final class TagGroup {
    var id: UUID = UUID()
    var name: String = ""
    var tile: Int = 1
    var sortOrder: Int = 0
    @Relationship(deleteRule: .nullify, inverse: \TagItem.group) var tags: [TagItem]?

    init(name: String, tile: Int, sortOrder: Int) {
        self.name = name
        self.tile = tile
        self.sortOrder = sortOrder
    }
}

extension [TagItem] {
    /// Tags under their group names, then the rest. Empty groups are left out.
    func sections(_ groups: [TagGroup]) -> [(title: String, tags: [TagItem])] {
        let ordered = groups.sorted { $0.sortOrder < $1.sortOrder }
        var result = ordered.map { group in (title: group.name, tags: filter { $0.group?.id == group.id }) }
        result.append((title: ordered.isEmpty ? "Tags" : "Other tags", tags: filter { $0.group == nil }))
        return result.filter { !$0.tags.isEmpty }
    }
}

@Model final class Txn {
    var id: UUID = UUID()
    var kindRaw: String = TxnKind.expense.rawValue
    /// Always positive, in the account's currency.
    var amount: Decimal = 0
    /// Transfers: the amount received, in the destination account's currency.
    var receivedAmount: Decimal?
    var date: Date = Date()
    var title: String = ""
    var tags: [String] = []
    var account: Account?
    var toAccount: Account?
    var category: SpendCategory?
    var fromSMS: Bool = false
    /// Hash of a logged card message, to skip repeats. The message itself is never stored.
    var fingerprint: String?
    /// Set when a card message used a currency with no exchange rate yet.
    var originalAmount: Decimal?
    var originalCurrency: String?
    var createdAt: Date = Date()

    var kind: TxnKind {
        get { TxnKind(rawValue: kindRaw) ?? .expense }
        set { kindRaw = newValue.rawValue }
    }

    init(kind: TxnKind, amount: Decimal, date: Date = .now, title: String,
         account: Account? = nil, category: SpendCategory? = nil, tags: [String] = []) {
        self.kindRaw = kind.rawValue
        self.amount = amount
        self.date = date
        self.title = title
        self.account = account
        self.category = category
        self.tags = tags
    }
}

@Model final class Budget {
    var id: UUID = UUID()
    var name: String = ""
    /// In the default currency.
    var limit: Decimal = 0
    var categoryIDs: [String] = []
    var tagNames: [String] = []
    var accountIDs: [String] = []
    var matchAll: Bool = false
    var periodRaw: String = BudgetPeriod.monthly.rawValue
    var customDays: Int = 10
    var startDate: Date = Date()
    var endDate: Date?
    var rollover: Bool = false
    var alertAt80: Bool = true
    var lastAlertKey: String?
    var createdAt: Date = Date()

    init(name: String, limit: Decimal) {
        self.name = name
        self.limit = limit
    }
}

@Model final class Bill {
    var id: UUID = UUID()
    var name: String = ""
    var amount: Decimal = 0
    var currencyCode: String = "LKR"
    var nextDue: Date = Date()
    /// Day of month the series is anchored to, so 31st stays at month end.
    var anchorDay: Int = 1
    var frequencyRaw: String = BillFrequency.monthly.rawValue
    var symbol: String = "calendar"
    var tile: Int = 2
    var isEstimate: Bool = false
    var accountID: String?
    var categoryID: String?

    var frequency: BillFrequency {
        get { BillFrequency(rawValue: frequencyRaw) ?? .monthly }
        set { frequencyRaw = newValue.rawValue }
    }

    init(name: String, amount: Decimal, currencyCode: String, nextDue: Date,
         frequency: BillFrequency = .monthly, symbol: String = "calendar", tile: Int = 2) {
        self.name = name
        self.amount = amount
        self.currencyCode = currencyCode
        self.nextDue = nextDue
        self.anchorDay = Calendar.current.component(.day, from: nextDue)
        self.frequencyRaw = frequency.rawValue
        self.symbol = symbol
        self.tile = tile
    }
}

@Model final class Goal {
    var id: UUID = UUID()
    var name: String = ""
    var target: Decimal = 0
    var saved: Decimal = 0
    var monthly: Decimal = 0
    var currencyCode: String = "LKR"
    var symbol: String = "shield"
    var tile: Int = 6
    var createdAt: Date = Date()

    init(name: String, target: Decimal, saved: Decimal, monthly: Decimal, currencyCode: String) {
        self.name = name
        self.target = target
        self.saved = saved
        self.monthly = monthly
        self.currencyCode = currencyCode
    }
}

/// One unit of `code` in the default currency.
@Model final class ExchangeRate {
    var code: String = ""
    var rate: Decimal = 1
    var updatedAt: Date = Date()
    init(code: String, rate: Decimal) {
        self.code = code
        self.rate = rate
    }
}
