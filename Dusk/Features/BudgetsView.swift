import Charts
import SwiftData
import SwiftUI

struct BudgetsView: View {
    @Query(sort: \Budget.createdAt) private var budgets: [Budget]
    @Query private var txns: [Txn]
    @Query private var rates: [ExchangeRate]
    @Environment(\.baseCurrency) private var base
    @Environment(\.modelContext) private var context
    @State private var path: [Budget] = []
    @State private var creating = LaunchRoute.current == "newBudget"

    private var converter: Converter {
        Converter(base: base, rates: Dictionary(rates.map { ($0.code, $0.rate) }, uniquingKeysWith: { a, _ in a }))
    }

    var body: some View {
        NavigationStack(path: $path) {
            let rows = budgets.map { (budget: $0, status: $0.status(txns, converter: converter)) }
            let active = rows.filter { $0.status.window.end > .now }
            ScreenScroll {
                if budgets.isEmpty {
                    ContentUnavailableView("No budgets yet", systemImage: "chart.pie",
                                           description: Text("Create one to keep an eye on spending."))
                    Button("Create budget") { creating = true }.buttonStyle(.glass).controlSize(.large)
                } else {
                    Text("\(active.count) active · \(active.filter { $0.status.fraction >= 0.8 }.count) past the 80% alert line")
                        .textRole(.body).foregroundStyle(Theme.inkMuted)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    ForEach(rows, id: \.budget.id) { row in
                        NavigationLink(value: row.budget) {
                            BudgetCard(budget: row.budget, status: row.status)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .navigationTitle("Budgets")
            .toolbar {
                Button { creating = true } label: { Image(systemName: "plus") }
                    .accessibilityLabel("New budget")
            }
            .navigationDestination(for: Budget.self) { budget in
                BudgetDetailView(budget: budget) { delete(budget) }
            }
            .navigationDestination(isPresented: $creating) { BudgetFormView() }
            .onAppear {
                if LaunchRoute.current == "budgetDetail", path.isEmpty, let first = budgets.first { path = [first] }
            }
        }
    }

    /// Pops the detail and form first, so neither reads a deleted budget.
    private func delete(_ budget: Budget) {
        path = []
        Task {
            try? await Task.sleep(for: .milliseconds(600))
            context.delete(budget)
        }
    }
}

private struct BudgetCard: View {
    let budget: Budget
    let status: BudgetStatus
    @Query private var categories: [SpendCategory]

    var body: some View {
        Card(spacing: 9) {
            HStack {
                Text(budget.name).textRole(.bodyStrong, size: 16).foregroundStyle(Theme.ink)
                Spacer()
                if status.isOver { Tag(text: "Over") } else if status.isClose { Tag(text: "Close") }
            }
            FlowLayout(spacing: 6, lineSpacing: 6) {
                ForEach(categories.filter { budget.categoryIDs.contains($0.id.uuidString) }.sorted { $0.sortOrder < $1.sortOrder }) {
                    Tag(text: $0.fullName)
                }
                ForEach(budget.tagNames, id: \.self) { Tag(text: $0) }
                Text(BudgetText.period(budget)).textRole(.caption).foregroundStyle(Theme.inkMuted)
            }
            Gauge(value: min(max(status.fraction, 0), 1)) { Text(budget.name) }
                .gaugeStyle(BudgetGaugeStyle(over: status.isOver))
                .accessibilityValue("\(Int((status.fraction * 100).rounded())) percent used")
            AdaptiveStack(alignment: .firstTextBaseline) {
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    MoneyText(text: Money.plain(status.spent))
                    Text("of \(Money.digits(status.limit))").textRole(.caption).foregroundStyle(Theme.inkMuted)
                }
                Spacer(minLength: 0)
                Text(BudgetText.remaining(status)).textRole(.caption)
                    .foregroundStyle(status.isOver ? Theme.expense : Theme.inkMuted)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

enum BudgetText {
    static func period(_ budget: Budget) -> String {
        switch budget.period {
        case .range:
            let format = Date.FormatStyle.dateTime.day().month(.abbreviated)
            return "\(budget.startDate.formatted(format)) – \((budget.endDate ?? budget.startDate).formatted(format))"
        case .custom: return "Every \(budget.customDays) days"
        case .twoWeeks: return "Every 2 weeks"
        default: return budget.period.title
        }
    }

    static func remaining(_ status: BudgetStatus) -> String {
        if status.isOver { return "\(Money.digits(status.left)) over" }
        let left = "\(Money.digits(status.left)) left"
        if status.window.end <= .now { return left + " · ended" }
        return left + " · \(status.daysLeft) \(status.daysLeft == 1 ? "day" : "days")"
    }
}

struct BudgetDetailView: View {
    let budget: Budget
    let onDelete: () -> Void
    @Query private var txns: [Txn]
    @Query private var rates: [ExchangeRate]
    @Environment(\.baseCurrency) private var base
    @Environment(\.hideBalances) private var hidden
    @State private var editing = false

    private var converter: Converter {
        Converter(base: base, rates: Dictionary(rates.map { ($0.code, $0.rate) }, uniquingKeysWith: { a, _ in a }))
    }

    private struct Share: Identifiable {
        let id: String
        let symbol: String
        let tile: Int
        let total: Decimal
    }

    private func shares(_ status: BudgetStatus) -> [Share] {
        Dictionary(grouping: status.items) { $0.category?.fullName ?? "Uncategorised" }
            .map { name, items in
                Share(id: name, symbol: items.first?.category?.symbol ?? "creditcard",
                      tile: items.first?.category?.tile ?? 2,
                      total: items.reduce(0) { $0 + Ledger.value($1, converter) })
            }
            .sorted { $0.total > $1.total }
    }

    private struct Past: Identifiable {
        let id: Date
        let label: String
        let spent: Double
        let over: Bool
    }

    private var history: [Past] {
        guard budget.period != .range else { return [] }
        return (-3...0).compactMap { offset in
            let status = budget.status(txns, converter: converter, offset: offset)
            guard status.window.end > budget.startDate else { return nil }
            let format: Date.FormatStyle = budget.period == .monthly ? .dateTime.month(.abbreviated)
                : budget.period == .yearly ? .dateTime.year() : .dateTime.day().month(.abbreviated)
            return Past(id: status.window.start, label: status.window.start.formatted(format),
                        spent: status.spent.double, over: status.spent > budget.limit)
        }
    }

    var body: some View {
        let status = budget.status(txns, converter: converter)
        let shares = shares(status)
        ScreenScroll {
            Card {
                HStack(spacing: 18) {
                    Gauge(value: min(max(status.fraction, 0), 1)) { Text("Used") } currentValueLabel: {
                        Text("\(Int((status.fraction * 100).rounded()))%")
                    }
                    .gaugeStyle(RingGaugeStyle(side: 118, lineWidth: 14, fontSize: 24))
                    VStack(alignment: .leading, spacing: 4) {
                        MoneyText(text: Money.digits(status.left), size: 26)
                        Text("\(status.isOver ? "over" : "left of") \(Money.digits(status.limit)) \(base)")
                            .textRole(.caption).foregroundStyle(status.isOver ? Theme.expense : Theme.inkMuted)
                        if !status.isOver && status.daysLeft > 0 && !hidden {
                            Text("About \(Money.digits(Decimal(Int((status.left.double / Double(status.daysLeft)).rounded())))) a day for \(status.daysLeft) days")
                                .textRole(.caption).foregroundStyle(Theme.inkMuted)
                        }
                    }
                    Spacer(minLength: 0)
                }
            }
            if !shares.isEmpty {
                SectionHeader(title: "Where it went")
                ListCard(data: shares) { share in
                    IconRow(symbol: share.symbol, tile: share.tile, title: share.id,
                            subtitle: status.spent > 0 ? "\(Int((share.total / status.spent).double * 100 + 0.5))% of spend" : nil) {
                        MoneyText(text: Money.plain(share.total))
                    }
                }
            }
            if !history.isEmpty {
                SectionHeader(title: budget.period == .monthly ? "Past months" : "Past periods")
                Card(spacing: 6) {
                    Text("Dashed line is the \(Money.digits(budget.limit)) limit. Red periods went over.")
                        .textRole(.caption).foregroundStyle(Theme.inkMuted)
                    Chart {
                        ForEach(history) { past in
                            BarMark(x: .value("Period", past.label), y: .value("Spent", past.spent), width: 34)
                                .foregroundStyle(past.over ? AnyShapeStyle(Theme.overLimit) : AnyShapeStyle(Theme.barGradient))
                                .cornerRadius(4)
                                .accessibilityValue(past.over ? "\(Int(past.spent)), over limit" : "\(Int(past.spent))")
                        }
                        RuleMark(y: .value("Limit", budget.limit.double))
                            .lineStyle(StrokeStyle(lineWidth: 1.3, dash: [4, 4]))
                            .foregroundStyle(Theme.ink.opacity(0.7))
                            .annotation(position: .top, alignment: .leading) {
                                Text("Limit").font(.caption2.bold()).foregroundStyle(Theme.ink)
                            }
                    }
                    .chartXAxis { AxisMarks { AxisValueLabel().foregroundStyle(Theme.inkMuted) } }
                    .trailingAmountAxis(hidden: hidden)
                    .frame(height: 180)
                }
            }
            Card(isList: true) {
                FieldRow(title: "Repeats") { value(budget.period == .range ? "Never" : BudgetText.period(budget)) }
                Hairline()
                FieldRow(title: "Rollover") { value(budget.rollover ? "On" : "Off") }
                Hairline()
                FieldRow(title: "Alert me at") { value(budget.alertAt80 ? "80%" : "Off") }
            }
        }
        .navigationTitle(budget.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbarVisibility(.hidden, for: .tabBar)
        .toolbar {
            Button { editing = true } label: { Image(systemName: "pencil") }
                .accessibilityLabel("Edit budget")
        }
        .navigationDestination(isPresented: $editing) { BudgetFormView(budget: budget, onDelete: onDelete) }
    }

    private func value(_ text: String) -> some View {
        Text(text).textRole(.caption).foregroundStyle(Theme.inkMuted)
    }
}

extension View {
    /// Trailing y-axis with light gridlines and compact figures.
    func trailingAmountAxis(hidden: Bool) -> some View {
        chartYAxis {
            AxisMarks(position: .trailing, values: .automatic(desiredCount: 3)) { mark in
                AxisGridLine().foregroundStyle(Theme.track)
                if !hidden, let value = mark.as(Double.self) {
                    AxisValueLabel {
                        Text(value.formatted(.number.notation(.compactName))).foregroundStyle(Theme.inkMuted)
                    }
                }
            }
        }
    }
}
