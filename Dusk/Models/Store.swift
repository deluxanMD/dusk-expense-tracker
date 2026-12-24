import Foundation
import SwiftData

enum Store {
    static let schema = Schema([Account.self, SpendCategory.self, TagItem.self, TagGroup.self, Txn.self,
                                Budget.self, Bill.self, Goal.self, ExchangeRate.self])

    /// Shared by the app and the App Intent. Local only for now.
    static let shared: ModelContainer = {
        #if DEBUG
        let inMemory = ProcessInfo.processInfo.arguments.contains("-sampleData")
        #else
        let inMemory = false
        #endif
        return make(inMemory: inMemory)
    }()

    static func make(inMemory: Bool) -> ModelContainer {
        let configuration = ModelConfiguration(schema: schema, isStoredInMemoryOnly: inMemory, cloudKitDatabase: .none)
        do {
            return try ModelContainer(for: schema, configurations: configuration)
        } catch {
            fatalError("Could not open the data store: \(error)")
        }
    }

    static func seedCategories(_ context: ModelContext) {
        guard (try? context.fetchCount(FetchDescriptor<SpendCategory>())) == 0 else { return }
        // The first six expense categories take chart colours 1...6 in this order.
        let expense = [("Groceries", "cart", 1), ("Bills", "doc.text", 2), ("Dining out", "fork.knife", 4),
                       ("Shopping", "bag", 3), ("Transport", "car", 5), ("Fun", "gamecontroller", 6),
                       ("Health", "heart", 3), ("Travel", "airplane", 5)]
        let income = [("Salary", "banknote", 6), ("Freelance", "laptopcomputer", 5),
                      ("Interest", "percent", 2), ("Gift", "gift", 3)]
        for (index, item) in expense.enumerated() {
            context.insert(SpendCategory(name: item.0, symbol: item.1, tile: item.2, sortOrder: index))
        }
        for (index, item) in income.enumerated() {
            context.insert(SpendCategory(name: item.0, symbol: item.1, tile: item.2, isIncome: true,
                                         sortOrder: expense.count + index))
        }
    }

    static func converter(_ context: ModelContext, base: String) -> Converter {
        let rates = (try? context.fetch(FetchDescriptor<ExchangeRate>())) ?? []
        return Converter(base: base, rates: Dictionary(rates.map { ($0.code, $0.rate) }, uniquingKeysWith: { a, _ in a }))
    }

    static func setRate(_ code: String, _ rate: Decimal, _ context: ModelContext) {
        let existing = (try? context.fetch(FetchDescriptor<ExchangeRate>()))?.first { $0.code == code }
        if let existing {
            existing.rate = rate
            existing.updatedAt = .now
        } else {
            context.insert(ExchangeRate(code: code, rate: rate))
        }
    }

    /// Re-expresses rates and budget limits when the default currency changes.
    /// Returns false, changing nothing, when budgets exist and the new currency has no rate.
    @discardableResult
    static func changeBase(from old: String, to new: String, _ context: ModelContext) -> Bool {
        guard old != new else { return true }
        let converter = converter(context, base: old)
        let budgets = (try? context.fetch(FetchDescriptor<Budget>())) ?? []
        if !budgets.isEmpty, converter.rate(new) == nil { return false }
        for budget in budgets {
            budget.limit = converter.convert(budget.limit, from: old, to: new) ?? budget.limit
        }
        let rebased = converter.rebased(to: new)
        for rate in (try? context.fetch(FetchDescriptor<ExchangeRate>())) ?? [] { context.delete(rate) }
        for (code, value) in rebased { context.insert(ExchangeRate(code: code, rate: value)) }
        return true
    }
}
