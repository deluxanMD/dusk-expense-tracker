import Foundation

/// Figures behind the Reports charts, in the default currency.
struct ReportData {
    struct Point: Identifiable {
        let date: Date
        let value: Double
        var id: Date { date }
    }
    struct Slice: Identifiable {
        let name: String
        /// Index into the chart colours, or nil for "Other".
        let slot: Int?
        var value: Double
        var previous: Double = 0
        /// This month's amounts by subcategory, largest first.
        var subs: [(name: String, value: Double)] = []
        var id: String { name }
    }
    struct WeekPart: Identifiable {
        let week: String
        let name: String
        let value: Double
        var id: String { week + name }
    }
    struct Flow: Identifiable {
        let month: Date
        let income: Double
        let spent: Double
        var saved: Double { income - spent }
        var id: Date { month }
    }

    let expenses: [(date: Date, value: Double, category: String, sub: String?)]
    let incomes: [(date: Date, value: Double)]
    let now: Date
    var calendar = Calendar.current

    init(expenses: [(date: Date, value: Double, category: String, sub: String?)], incomes: [(date: Date, value: Double)], now: Date = .now) {
        self.expenses = expenses
        self.incomes = incomes
        self.now = now
    }

    func month(_ offset: Int = 0) -> DateInterval {
        let start = calendar.dateInterval(of: .month, for: now)!.start
        let shifted = calendar.date(byAdding: .month, value: offset, to: start)!
        return calendar.dateInterval(of: .month, for: shifted)!
    }

    func total(in interval: DateInterval) -> Double {
        expenses.filter { $0.date >= interval.start && $0.date < interval.end }.reduce(0) { $0 + $1.value }
    }

    /// One point per day from `start` for `count` days.
    func daily(from start: Date, count: Int) -> [Point] {
        (0..<count).map { index in
            let day = calendar.date(byAdding: .day, value: index, to: start)!
            let next = calendar.date(byAdding: .day, value: 1, to: day)!
            return Point(date: day, value: total(in: DateInterval(start: day, end: next)))
        }
    }

    var lastSevenDays: [Point] {
        daily(from: calendar.date(byAdding: .day, value: -6, to: calendar.startOfDay(for: now))!, count: 7)
    }

    var thisMonthDaily: [Point] {
        daily(from: month().start, count: calendar.component(.day, from: now))
    }

    var sixMonths: [Point] {
        (-5...0).map { Point(date: month($0).start, value: total(in: month($0))) }
    }

    /// This month by category, largest first, with last month alongside. Six slices at most.
    func categories(slots: [String: Int]) -> [Slice] {
        func totals(_ interval: DateInterval) -> [String: Double] {
            expenses.filter { $0.date >= interval.start && $0.date < interval.end }
                .reduce(into: [:]) { $0[$1.category, default: 0] += $1.value }
        }
        let current = totals(month()), previous = totals(month(-1))
        var slices = current.map { Slice(name: $0.key, slot: slots[$0.key], value: $0.value, previous: previous[$0.key] ?? 0) }
            .sorted { $0.value > $1.value }
        let named = Array(slices.filter { $0.slot != nil }.prefix(6))
        let rest = slices.filter { slice in !named.contains { $0.name == slice.name } }
        slices = named.map { slice in
            var slice = slice
            slice.subs = expenses
                .filter { $0.category == slice.name && $0.date >= month().start && $0.date < month().end }
                .reduce(into: [String: Double]()) { if let sub = $1.sub { $0[sub, default: 0] += $1.value } }
                .map { (name: $0.key, value: $0.value) }
                .sorted { $0.value > $1.value }
            return slice
        }
        if !rest.isEmpty {
            slices.append(Slice(name: "Other", slot: nil, value: rest.reduce(0) { $0 + $1.value },
                                previous: rest.reduce(0) { $0 + $1.previous }))
        }
        return slices
    }

    /// Days 1–7, 8–14, 15–21 and the rest of this month, split by category.
    func weeks(slots: [String: Int]) -> [WeekPart] {
        let month = month()
        let today = calendar.component(.day, from: now)
        let shown = Set(categories(slots: slots).map(\.name))
        return stride(from: 1, through: today, by: 7).flatMap { first -> [WeekPart] in
            let last = first >= 22 ? today : min(first + 6, today)
            if first > 22 { return [] }
            let start = calendar.date(byAdding: .day, value: first - 1, to: month.start)!
            let end = calendar.date(byAdding: .day, value: last, to: month.start)!
            let label = first == last ? "\(first)" : "\(first)–\(last)"
            return expenses.filter { $0.date >= start && $0.date < end }
                .reduce(into: [String: Double]()) { $0[shown.contains($1.category) ? $1.category : "Other", default: 0] += $1.value }
                .map { WeekPart(week: label, name: $0.key, value: $0.value) }
                .sorted { $0.name < $1.name }
        }
    }

    /// Running total by day of month.
    func pace(monthOffset: Int) -> [(day: Int, total: Double)] {
        let interval = month(monthOffset)
        let days = monthOffset == 0 ? calendar.component(.day, from: now)
            : calendar.range(of: .day, in: .month, for: interval.start)!.count
        var running = 0.0
        return daily(from: interval.start, count: days).enumerated().map { index, point in
            running += point.value
            return (index + 1, running)
        }
    }

    var cashFlow: [Flow] {
        (-5...0).map { offset in
            let interval = month(offset)
            let income = incomes.filter { $0.date >= interval.start && $0.date < interval.end }.reduce(0) { $0 + $1.value }
            return Flow(month: interval.start, income: income, spent: total(in: interval))
        }
    }
}
