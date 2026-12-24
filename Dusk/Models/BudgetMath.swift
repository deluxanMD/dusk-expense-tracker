import Foundation

enum BudgetPeriod: String, CaseIterable, Identifiable, Sendable {
    case weekly, twoWeeks, monthly, yearly, custom, range
    var id: String { rawValue }
    static let repeating: [BudgetPeriod] = [.weekly, .twoWeeks, .monthly, .yearly, .custom]
    var title: String {
        switch self {
        case .weekly: "Weekly"
        case .twoWeeks: "2 weeks"
        case .monthly: "Monthly"
        case .yearly: "Yearly"
        case .custom: "Custom"
        case .range: "Date range"
        }
    }
}

enum BillFrequency: String, CaseIterable, Identifiable, Sendable {
    case weekly, monthly, yearly
    var id: String { rawValue }
    var title: String { rawValue.capitalized }

    func next(after date: Date, anchorDay: Int, calendar: Calendar = .current) -> Date {
        switch self {
        case .weekly: return calendar.date(byAdding: .day, value: 7, to: date) ?? date
        case .monthly, .yearly:
            let step = self == .monthly ? DateComponents(month: 1) : DateComponents(year: 1)
            guard let moved = calendar.date(byAdding: step, to: date),
                  let days = calendar.range(of: .day, in: .month, for: moved) else { return date }
            var parts = calendar.dateComponents([.year, .month, .hour, .minute], from: moved)
            parts.day = min(anchorDay, days.count)
            return calendar.date(from: parts) ?? moved
        }
    }
}

/// What a budget counts.
struct BudgetRule: Sendable {
    var categoryIDs: Set<String> = []
    var tagNames: Set<String> = []
    var accountIDs: Set<String> = []
    var matchAll = false

    func matches(categoryIDs lineage: [String], tags: [String], accountID: String?) -> Bool {
        if !accountIDs.isEmpty, !accountIDs.contains(accountID ?? "") { return false }
        // Each side is one condition: "is one of the categories", "has one of the tags".
        var conditions: [Bool] = []
        if !categoryIDs.isEmpty { conditions.append(lineage.contains(where: categoryIDs.contains)) }
        if !tagNames.isEmpty { conditions.append(!tagNames.isDisjoint(with: tags)) }
        if conditions.isEmpty { return true }
        return matchAll ? conditions.allSatisfy { $0 } : conditions.contains(true)
    }
}

enum BudgetMath {
    /// The period containing `date`, or the fixed range. `offset` steps back (negative) in periods.
    static func window(period: BudgetPeriod, start: Date, end: Date?, customDays: Int,
                       on date: Date, offset: Int = 0, calendar: Calendar = .current) -> DateInterval {
        let anchor = calendar.startOfDay(for: start)
        if period == .range {
            let last = calendar.startOfDay(for: end ?? start)
            let upper = calendar.date(byAdding: .day, value: 1, to: max(last, anchor)) ?? anchor
            return DateInterval(start: anchor, end: upper)
        }
        let unit: Calendar.Component
        let length: Int
        switch period {
        case .weekly: (unit, length) = (.day, 7)
        case .twoWeeks: (unit, length) = (.day, 14)
        case .custom: (unit, length) = (.day, max(customDays, 1))
        case .monthly: (unit, length) = (.month, 1)
        case .yearly: (unit, length) = (.year, 1)
        case .range: (unit, length) = (.day, 1)
        }
        func boundary(_ index: Int) -> Date {
            calendar.date(byAdding: unit, value: index * length, to: anchor) ?? anchor
        }
        let elapsed = calendar.dateComponents([unit], from: anchor, to: date).value(for: unit) ?? 0
        var index = elapsed / length
        while boundary(index) > date { index -= 1 }
        while boundary(index + 1) <= date { index += 1 }
        index += offset
        return DateInterval(start: boundary(index), end: boundary(index + 1))
    }

    static func daysLeft(in window: DateInterval, from date: Date, calendar: Calendar = .current) -> Int {
        let today = calendar.startOfDay(for: date)
        return max(calendar.dateComponents([.day], from: today, to: window.end).day ?? 0, 0)
    }
}

/// A budget's standing in one period, in the default currency.
struct BudgetStatus {
    var window: DateInterval
    var limit: Decimal
    var spent: Decimal
    var items: [Txn]
    var daysLeft: Int
    var left: Decimal { limit - spent }
    var fraction: Double { limit > 0 ? (spent / limit).double : 0 }
    var isClose: Bool { fraction >= 0.8 && fraction <= 1 }
    var isOver: Bool { fraction > 1 }
}

extension Budget {
    var period: BudgetPeriod {
        get { BudgetPeriod(rawValue: periodRaw) ?? .monthly }
        set { periodRaw = newValue.rawValue }
    }
    var rule: BudgetRule {
        BudgetRule(categoryIDs: Set(categoryIDs), tagNames: Set(tagNames),
                   accountIDs: Set(accountIDs), matchAll: matchAll)
    }

    func window(on date: Date = .now, offset: Int = 0) -> DateInterval {
        BudgetMath.window(period: period, start: startDate, end: endDate, customDays: customDays,
                          on: date, offset: offset)
    }

    private func items(in window: DateInterval, _ txns: [Txn]) -> [Txn] {
        let rule = rule
        return txns.filter {
            $0.kind == .expense && $0.date >= window.start && $0.date < window.end
                && rule.matches(categoryIDs: $0.category?.lineage ?? [], tags: $0.tags,
                                accountID: $0.account?.id.uuidString)
        }
    }

    func status(_ txns: [Txn], converter: Converter, on date: Date = .now, offset: Int = 0) -> BudgetStatus {
        let window = window(on: date, offset: offset)
        let matched = items(in: window, txns)
        let spent = matched.reduce(Decimal(0)) { $0 + Ledger.value($1, converter) }
        var available = limit
        if rollover, period != .range {
            let previous = self.window(on: date, offset: offset - 1)
            if previous.start >= Calendar.current.startOfDay(for: startDate) {
                let before = items(in: previous, txns).reduce(Decimal(0)) { $0 + Ledger.value($1, converter) }
                available += max(limit - before, 0)
            }
        }
        return BudgetStatus(window: window, limit: available, spent: spent, items: matched,
                            daysLeft: BudgetMath.daysLeft(in: window, from: date))
    }
}
