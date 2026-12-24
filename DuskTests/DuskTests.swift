import SwiftData
import XCTest
@testable import Dusk

final class MoneyTests: XCTestCase {
    private let us = Locale(identifier: "en_US")

    func testFormatting() {
        XCTAssertEqual(Money.plain(485_250, locale: us), "485,250")
        XCTAssertEqual(Money.plain(-42_300, locale: us), "\u{2212}42,300")
        XCTAssertEqual(Money.plain(420_000, showPlus: true, locale: us), "+420,000")
        XCTAssertEqual(Money.foreign(2_400, "EUR", locale: us), "€2,400.00")
    }

    func testConversionAndRebase() {
        let converter = Converter(base: "LKR", rates: ["EUR": 340, "USD": 300])
        XCTAssertEqual(converter.toBase(2_400, from: "EUR"), 816_000)
        XCTAssertEqual(converter.convert(340, from: "LKR", to: "EUR"), 1)
        XCTAssertNil(converter.toBase(1, from: "GBP"))
        let rebased = converter.rebased(to: "USD")
        XCTAssertEqual(rebased["EUR"].map { ($0 * 300).rounded2 }, 340)
        XCTAssertNil(rebased["USD"])
        XCTAssertTrue(converter.rebased(to: "GBP").isEmpty)
    }
}

final class BudgetTests: XCTestCase {
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }
    private func date(_ y: Int, _ m: Int, _ d: Int) -> Date {
        calendar.date(from: DateComponents(year: y, month: m, day: d))!
    }
    private func window(_ period: BudgetPeriod, start: Date, on: Date, offset: Int = 0) -> DateInterval {
        BudgetMath.window(period: period, start: start, end: nil, customDays: 10, on: on, offset: offset, calendar: calendar)
    }

    func testWindows() {
        let month = window(.monthly, start: date(2026, 9, 1), on: date(2026, 12, 24))
        XCTAssertEqual(month, DateInterval(start: date(2026, 12, 1), end: date(2027, 1, 1)))
        XCTAssertEqual(window(.monthly, start: date(2026, 9, 1), on: date(2026, 12, 24), offset: -1).start, date(2026, 11, 1))
        XCTAssertEqual(window(.weekly, start: date(2026, 12, 21), on: date(2026, 12, 28)).start, date(2026, 12, 28))
        XCTAssertEqual(window(.custom, start: date(2026, 12, 1), on: date(2026, 12, 24)).start, date(2026, 12, 21))
        XCTAssertEqual(BudgetMath.daysLeft(in: month, from: date(2026, 12, 24), calendar: calendar), 8)
    }

    func testMatching() {
        var rule = BudgetRule(categoryIDs: ["food"], tagNames: ["#holiday"])
        XCTAssertTrue(rule.matches(categoryIDs: ["food"], tags: [], accountID: nil))
        XCTAssertTrue(rule.matches(categoryIDs: ["other"], tags: ["#holiday"], accountID: nil))
        rule.matchAll = true
        XCTAssertFalse(rule.matches(categoryIDs: ["food"], tags: [], accountID: nil))
        XCTAssertTrue(rule.matches(categoryIDs: ["food"], tags: ["#holiday"], accountID: nil))
        rule.accountIDs = ["a"]
        XCTAssertFalse(rule.matches(categoryIDs: ["food"], tags: ["#holiday"], accountID: "b"))
        XCTAssertTrue(BudgetRule().matches(categoryIDs: [], tags: [], accountID: nil))
    }

    func testMonthEndBillsStayAtMonthEnd() {
        let february = BillFrequency.monthly.next(after: date(2027, 1, 31), anchorDay: 31, calendar: calendar)
        XCTAssertEqual(february, date(2027, 2, 28))
        XCTAssertEqual(BillFrequency.monthly.next(after: february, anchorDay: 31, calendar: calendar), date(2027, 3, 31))
    }
}

final class CardMessageTests: XCTestCase {
    private func parse(_ text: String) -> CardPayment? {
        CardMessageParser.parse(text, defaultCurrency: "LKR")
    }

    func testSampleMessage() {
        XCTAssertEqual(parse("Card ending 4417 used for LKR 8,450.00 at SUPERMARKET on 24 Dec."),
                       CardPayment(amount: 8_450, currency: "LKR", merchant: "Supermarket", last4: "4417"))
    }

    func testSkipsBalanceAndReadsSymbols() {
        let payment = parse("Avl Bal USD 900.00. Purchase of $12.50 at Coffee House, card XX1234")
        XCTAssertEqual(payment?.amount, 12.5)
        XCTAssertEqual(payment?.currency, "USD")
        XCTAssertEqual(payment?.merchant, "Coffee House")
        XCTAssertEqual(parse("Rs.1,200 debited from card 9999 at Fuel Station.")?.currency, "LKR")
    }

    func testIgnoresCodesAndOtherMessages() {
        XCTAssertNil(parse("Your OTP is 123456 for a payment of LKR 8,450.00 at SHOP."))
        XCTAssertNil(parse("Use one-time code 4411 to approve your transaction of LKR 50."))
        XCTAssertNil(parse("Transaction of LKR 500.00 at SHOP was declined."))
        XCTAssertNil(parse("LKR 420,000.00 credited to your account."))
        XCTAssertNil(parse("Lunch at 1?"))
    }
}

@MainActor
final class StoreTests: XCTestCase {
    func testLoggingACardMessageOnce() throws {
        let contextStore = Store.make(inMemory: true)
        let context = contextStore.mainContext
        defer { withExtendedLifetime(contextStore) {} }
        Store.seedCategories(context)
        let card = Account(name: "Card", kind: .card, currencyCode: "LKR")
        card.cardLast4 = "4417"
        context.insert(card)
        let message = "Card ending 4417 used for LKR 8,450.00 at SUPERMARKET on 24 Dec."

        let first = try CardLogger.log(message, context: context, base: "LKR")
        XCTAssertEqual(first, .logged(title: "Supermarket", amount: Money.foreign(8_450, "LKR"), needsRate: false))
        XCTAssertEqual(try CardLogger.log(message, context: context, base: "LKR"), .duplicate)

        let txns = try context.fetch(FetchDescriptor<Txn>())
        XCTAssertEqual(txns.count, 1)
        XCTAssertEqual(txns.first?.category?.name, "Groceries")
        XCTAssertEqual(Ledger.balance(of: card), -8_450)
    }

    func testForeignPaymentWithoutRateIsKept() throws {
        let contextStore = Store.make(inMemory: true)
        let context = contextStore.mainContext
        defer { withExtendedLifetime(contextStore) {} }
        context.insert(Account(name: "Card", kind: .card, currencyCode: "LKR"))
        _ = try CardLogger.log("Card used for USD 9.99 at STREAMING.", context: context, base: "LKR")
        let txn = try XCTUnwrap(context.fetch(FetchDescriptor<Txn>()).first)
        XCTAssertEqual(txn.amount, 0)
        XCTAssertEqual(txn.originalAmount, Decimal(string: "9.99"))
    }

    func testSubcategoriesCountTowardsTheirParent() throws {
        let store = Store.make(inMemory: true)
        let context = store.mainContext
        defer { withExtendedLifetime(store) {} }
        let dining = SpendCategory(name: "Dining out", symbol: "fork.knife", tile: 4)
        let coffee = SpendCategory(name: "Coffee", symbol: "fork.knife", tile: 4)
        context.insert(dining)
        context.insert(coffee)
        coffee.parent = dining
        let txn = Txn(kind: .expense, amount: 500, title: "Cafe", category: coffee)
        context.insert(txn)

        let onParent = BudgetRule(categoryIDs: [dining.id.uuidString])
        let onChild = BudgetRule(categoryIDs: [coffee.id.uuidString])
        XCTAssertTrue(onParent.matches(categoryIDs: coffee.lineage, tags: [], accountID: nil))
        XCTAssertFalse(onChild.matches(categoryIDs: dining.lineage, tags: [], accountID: nil))

        let targetStore = Store.make(inMemory: true)
        let target = targetStore.mainContext
        defer { withExtendedLifetime(targetStore) {} }
        _ = try CSV.importRows(CSV.export([txn]), context: target, base: "LKR")
        let imported = try XCTUnwrap(target.fetch(FetchDescriptor<Txn>()).first?.category)
        XCTAssertEqual(imported.fullName, "Dining out › Coffee")
    }

    func testDeletingATagGroupKeepsItsTags() throws {
        let store = Store.make(inMemory: true)
        let context = store.mainContext
        defer { withExtendedLifetime(store) {} }
        let group = TagGroup(name: "Occasions", tile: 1, sortOrder: 0)
        context.insert(group)
        let tag = TagItem(name: "#holiday")
        context.insert(tag)
        tag.group = group
        try context.save()
        XCTAssertEqual([tag].sections([group]).map(\.title), ["Occasions"])

        context.delete(group)
        try context.save()
        let kept = try context.fetch(FetchDescriptor<TagItem>())
        XCTAssertEqual(kept.map(\.name), ["#holiday"])
        XCTAssertNil(kept.first?.group)
    }

    func testDebitCardPaymentComesOutOfItsBankAccount() throws {
        let store = Store.make(inMemory: true)
        let context = store.mainContext
        defer { withExtendedLifetime(store) {} }
        let bank = Account(name: "Bank", kind: .bank, currencyCode: "LKR", openingBalance: 10_000)
        let card = Account(name: "Debit card", kind: .card, currencyCode: "LKR")
        card.cardTypeRaw = "debit"
        card.cardLast4 = "4417"
        context.insert(bank)
        context.insert(card)
        card.linkedAccount = bank

        _ = try CardLogger.log("Card ending 4417 used for LKR 8,450.00 at SUPERMARKET on 24 Dec.",
                               context: context, base: "LKR")
        XCTAssertEqual(Ledger.balance(of: bank), 1_550)
        XCTAssertEqual(Ledger.balance(of: card), 0)
        XCTAssertEqual([bank, card].holdingMoney.map(\.name), ["Bank"])
    }

    func testCSVRoundTrip() throws {
        let sourceStore = Store.make(inMemory: true)
        let source = sourceStore.mainContext
        defer { withExtendedLifetime(sourceStore) {} }
        SampleData.seed(source)
        let txns = try source.fetch(FetchDescriptor<Txn>())
        let text = CSV.export(txns)
        let targetStore = Store.make(inMemory: true)
        let target = targetStore.mainContext
        defer { withExtendedLifetime(targetStore) {} }
        XCTAssertEqual(try CSV.importRows(text, context: target, base: "LKR"), txns.count)
        XCTAssertEqual(try CSV.importRows(text, context: target, base: "LKR"), 0)
    }

    func testAssetSeriesEndsWithTheCurrentTotals() throws {
        let container = Store.make(inMemory: true)
        let context = container.mainContext
        defer { withExtendedLifetime(container) {} }
        SampleData.seed(context)
        let accounts = try context.fetch(FetchDescriptor<Account>())
        let converter = Store.converter(context, base: "LKR")
        let thisYear = Calendar.current.component(.month, from: .now) + 1
        let counts: [AssetRange: Int] = [.week: 7, .month: 31, .quarter: 14, .half: 6,
                                         .yearToDate: thisYear, .year: 12, .twoYears: 24, .all: 2]
        for range in AssetRange.allCases {
            let points = Ledger.series(accounts, converter: converter, dates: range.dates())
            XCTAssertEqual(points.count, counts[range], range.rawValue)
            XCTAssertEqual(points.map(\.date), points.map(\.date).sorted())
            XCTAssertEqual(points.last?.totals, Ledger.totals(accounts, converter: converter))
        }
        let earliest = Calendar.current.date(byAdding: .month, value: -20, to: .now)!
        XCTAssertEqual(AssetRange.all.dates(earliest: earliest).count, 21)
    }

    func testSampleTotalsMatchTheArtboards() throws {
        let contextStore = Store.make(inMemory: true)
        let context = contextStore.mainContext
        defer { withExtendedLifetime(contextStore) {} }
        SampleData.seed(context)
        let accounts = try context.fetch(FetchDescriptor<Account>())
        let totals = Ledger.totals(accounts, converter: Store.converter(context, base: "LKR"))
        XCTAssertEqual(totals.assets, 1_574_850)
        XCTAssertEqual(totals.net, 1_532_550)
    }
}
