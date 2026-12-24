#if DEBUG
import Foundation
import SwiftData

/// The artboards' placeholder figures, for previews and layout checks only.
/// Launch with `-sampleData YES`; the store is then held in memory.
@MainActor
enum SampleData {
    static func seedIfRequested() {
        guard ProcessInfo.processInfo.arguments.contains("-sampleData") else { return }
        seed(Store.shared.mainContext)
    }

    static func seed(_ context: ModelContext) {
        Store.seedCategories(context)
        context.insert(ExchangeRate(code: "EUR", rate: 340))
        context.insert(ExchangeRate(code: "USD", rate: 300))
        let categories = (try? context.fetch(FetchDescriptor<SpendCategory>())) ?? []
        var coffee: SpendCategory?
        if let dining = categories.named("Dining out") {
            for (offset, name) in ["Coffee", "Restaurants"].enumerated() {
                let child = SpendCategory(name: name, symbol: dining.symbol, tile: dining.tile,
                                          sortOrder: categories.count + offset)
                context.insert(child)
                child.parent = dining
                if name == "Coffee" { coffee = child }
            }
        }
        func category(_ name: String) -> SpendCategory? {
            name == "Coffee" ? coffee : categories.first { $0.name == name }
        }

        func account(_ name: String, _ kind: AccountKind, _ code: String, _ order: Double) -> Account {
            let account = Account(name: name, kind: kind, currencyCode: code)
            account.createdAt = Date(timeIntervalSince1970: order)
            context.insert(account)
            return account
        }
        let bank = account("Everyday bank", .bank, "LKR", 1)
        let euro = account("Euro savings", .savings, "EUR", 2)
        let travel = account("Travel wallet", .wallet, "USD", 3)
        let cash = account("Cash", .cash, "LKR", 4)
        let card = account("Credit card", .card, "LKR", 5)
        card.creditLimit = 150_000
        card.dueDay = 5
        card.cardLast4 = "4417"

        let calendar = Calendar.current
        let now = Date.now
        let month = calendar.dateInterval(of: .month, for: now)!.start
        func day(_ monthOffset: Int, _ day: Int) -> Date {
            let start = calendar.date(byAdding: .month, value: monthOffset, to: month)!
            let date = calendar.date(byAdding: .day, value: day - 1, to: start)!
            return min(calendar.date(byAdding: .hour, value: 12, to: date)!, now)
        }
        func ago(_ days: Int) -> Date { calendar.date(byAdding: .day, value: -days, to: now)! }

        @discardableResult
        func spend(_ title: String, _ amount: Decimal, _ name: String, _ date: Date,
                   _ from: Account, tags: [String] = []) -> Txn {
            let txn = Txn(kind: .expense, amount: amount, date: date, title: title,
                          account: from, category: category(name), tags: tags)
            context.insert(txn)
            return txn
        }

        spend("Supermarket", 8_450, "Groceries", now, card)
        spend("Fuel station", 4_200, "Transport", now, bank, tags: ["#fuel"])
        spend("Dinner with family", 12_600, "Dining out", ago(1), bank, tags: ["#holiday"])
        spend("Gift shop", 9_800, "Shopping", ago(1), bank, tags: ["#holiday"])

        // Five earlier months, then this month.
        let history: [(Int, Decimal)] = [(-5, 198_000), (-4, 236_000), (-3, 207_000), (-2, 231_000), (-1, 199_000)]
        let shares: [(String, Decimal)] = [("Groceries", 0.26), ("Bills", 0.25), ("Dining out", 0.17),
                                           ("Shopping", 0.13), ("Transport", 0.11), ("Fun", 0.08)]
        for (offset, total) in history {
            for (index, share) in shares.enumerated() {
                for week in 0..<4 {
                    spend(share.0, (total * share.1 / 4).rounded2, share.0, day(offset, 2 + week * 7 + index % 4), bank)
                }
            }
        }
        let thisMonth: [(String, String, Decimal)] = [
            ("Market", "Groceries", 40_150), ("Utilities", "Bills", 46_300), ("Cafe", "Coffee", 18_600),
            ("Clothes store", "Shopping", 13_200), ("Taxi", "Transport", 18_600), ("Cinema", "Fun", 14_500),
        ]
        for (index, item) in thisMonth.enumerated() {
            spend(item.0, (item.2 / 2).rounded2, item.1, day(0, 2 + index), bank)
            spend(item.0, (item.2 / 2).rounded2, item.1, day(0, 12 + index), bank)
        }
        for offset in -5...0 {
            let salary = Txn(kind: .income, amount: 420_000, date: offset == 0 ? ago(2) : day(offset, 22),
                             title: "Salary", account: bank, category: category("Salary"))
            context.insert(salary)
        }

        // Opening balances chosen so the current balances match the artboards.
        for (account, target) in [(bank, Decimal(485_250)), (euro, 2_400), (travel, 850), (cash, 18_600), (card, -42_300)] {
            account.openingBalance = target - Ledger.balance(of: account)
        }

        func budget(_ name: String, _ limit: Decimal, _ names: [String], tags: [String] = [],
                    period: BudgetPeriod = .monthly, order: Double) {
            let budget = Budget(name: name, limit: limit)
            budget.categoryIDs = names.compactMap { category($0)?.id.uuidString }
            budget.tagNames = tags
            budget.period = period
            budget.startDate = period == .monthly ? calendar.date(byAdding: .month, value: -3, to: month)! : ago(3)
            budget.createdAt = Date(timeIntervalSince1970: order)
            if period == .range { budget.startDate = ago(9); budget.endDate = ago(-12) }
            context.insert(budget)
        }
        budget("Food and dining", 90_000, ["Groceries", "Dining out"], order: 1)
        budget("Holiday season", 75_000, [], tags: ["#holiday"], period: .range, order: 2)
        budget("Getting around", 7_000, ["Transport"], tags: ["#fuel"], period: .weekly, order: 3)
        budget("Fun money", 45_000, ["Fun", "Shopping"], order: 4)
        for (index, group) in [("Occasions", ["#holiday", "#weekend", "#family"]), ("Purpose", ["#work", "#fuel"])].enumerated() {
            let tagGroup = TagGroup(name: group.0, tile: index * 2 + 2, sortOrder: index)
            context.insert(tagGroup)
            for name in group.1 {
                let tag = TagItem(name: name)
                context.insert(tag)
                tag.group = tagGroup
            }
        }

        func bill(_ name: String, _ amount: Decimal, _ code: String, _ days: Int, _ symbol: String, _ tile: Int,
                  estimate: Bool = false) {
            let bill = Bill(name: name, amount: amount, currencyCode: code, nextDue: ago(-days), symbol: symbol, tile: tile)
            bill.isEstimate = estimate
            bill.accountID = bank.id.uuidString
            bill.categoryID = category("Bills")?.id.uuidString
            context.insert(bill)
        }
        bill("Internet", 6_900, "LKR", 3, "wifi", 2)
        bill("Rent", 65_000, "LKR", 8, "house", 1)
        bill("Streaming", 9.99, "USD", 10, "play", 5)
        bill("Gym", 7_500, "LKR", 12, "dumbbell", 6)
        bill("Electricity", 12_400, "LKR", 17, "bolt", 4, estimate: true)

        func goal(_ name: String, _ target: Decimal, _ saved: Decimal, _ monthly: Decimal, _ code: String,
                  _ symbol: String, _ tile: Int, _ order: Double) {
            let goal = Goal(name: name, target: target, saved: saved, monthly: monthly, currencyCode: code)
            goal.symbol = symbol
            goal.tile = tile
            goal.createdAt = Date(timeIntervalSince1970: order)
            context.insert(goal)
        }
        goal("Emergency fund", 600_000, 450_000, 25_000, "LKR", "shield", 6, 1)
        goal("Japan trip", 3_000, 1_200, 150, "EUR", "paperplane", 1, 2)
        goal("New laptop", 450_000, 180_000, 30_000, "LKR", "laptopcomputer", 5, 3)
        try? context.save()
    }
}
#endif
