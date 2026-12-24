import Charts
import SwiftData
import SwiftUI

struct ReportsView: View {
    private enum Range: String, CaseIterable, Identifiable {
        case week = "Week", month = "Month", half = "6 months"
        var id: String { rawValue }
    }

    @Query private var txns: [Txn]
    @Query private var accounts: [Account]
    @Query private var rates: [ExchangeRate]
    @Query(sort: \SpendCategory.sortOrder) private var categories: [SpendCategory]
    @Environment(\.baseCurrency) private var base
    @Environment(\.hideBalances) private var hidden
    @State private var range = Range.month

    private var converter: Converter {
        Converter(base: base, rates: Dictionary(rates.map { ($0.code, $0.rate) }, uniquingKeysWith: { a, _ in a }))
    }

    private var data: ReportData {
        let converter = converter
        return ReportData(
            expenses: txns.filter { $0.kind == .expense }
                .map { ($0.date, Ledger.value($0, converter).double, $0.category?.root.name ?? "Uncategorised",
                       $0.category?.parent == nil ? nil : $0.category?.name) },
            incomes: txns.filter { $0.kind == .income }.map { ($0.date, Ledger.value($0, converter).double) })
    }

    /// The first six spending categories own the six chart colours.
    private var slots: [String: Int] {
        Dictionary(categories.filter { !$0.isIncome }.roots.prefix(6).enumerated().map { ($1.name, $0) },
                   uniquingKeysWith: { a, _ in a })
    }

    private func color(_ name: String) -> Color {
        slots[name].map { Theme.chart[$0] } ?? Theme.inkMuted
    }

    var body: some View {
        NavigationStack {
            let data = data
            ScreenScroll {
                if txns.isEmpty {
                    ContentUnavailableView("Nothing to report yet", systemImage: "chart.bar",
                                           description: Text("Add a few transactions first."))
                } else {
                    Picker("Range", selection: $range) {
                        ForEach(Range.allCases) { Text($0.rawValue).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    spending(data)
                    byCategory(data)
                    weekByWeek(data)
                    pace(data)
                    against(data)
                    cashFlow(data)
                    netWorth(data)
                }
            }
            .navigationTitle("Reports")
        }
    }

    // MARK: Cards

    private func report<Content: View>(_ title: String, _ figure: String, _ caption: String,
                                       masked: Bool = true, @ViewBuilder content: () -> Content) -> some View {
        Card {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).textRole(.caption, weight: .bold).foregroundStyle(Theme.inkMuted)
                if masked {
                    MoneyText(text: figure, size: 24)
                } else {
                    Text(figure).textRole(.amount, size: 24).foregroundStyle(Theme.ink)
                }
                Text(caption).textRole(.caption).foregroundStyle(Theme.inkMuted)
            }
            .accessibilityElement(children: .combine)
            content()
        }
    }

    private func number(_ value: Double) -> String { Money.digits(Decimal(Int(value.rounded()))) }
    private func monthName(_ offset: Int, _ data: ReportData) -> String {
        data.month(offset).start.formatted(.dateTime.month(.wide))
    }

    private func spending(_ data: ReportData) -> some View {
        let points = range == .week ? data.lastSevenDays : range == .month ? data.thisMonthDaily : data.sixMonths
        let total = points.reduce(0) { $0 + $1.value }
        let average = points.isEmpty ? 0 : total / Double(points.count)
        let top = points.max { $0.value < $1.value }
        let unit: Calendar.Component = range == .half ? .month : .day
        let short = Date.FormatStyle.dateTime.day().month(.abbreviated)
        let caption: String = switch range {
        case .week: "\(base) · \(points.first?.date.formatted(short) ?? "") to \(points.last?.date.formatted(short) ?? "")"
        case .month: "\(base) · \(monthName(0, data)) so far"
        case .half: "\(base) · \(monthName(-5, data)) to \(monthName(0, data))"
        }
        return report("Total spent", number(total), caption) {
            Chart {
                ForEach(points) { point in
                    BarMark(x: .value("Date", point.date, unit: unit), y: .value("Spent", point.value),
                            width: .ratio(0.6))
                        .foregroundStyle(Theme.barGradient)
                        .cornerRadius(4)
                        .annotation(position: .top, spacing: 2, overflowResolution: .init(x: .fit, y: .disabled)) {
                            if range != .half, !hidden, point.id == top?.id, point.value > 0 {
                                Text("\(point.date.formatted(short)) · \(number(point.value))")
                                    .font(.caption2.bold()).foregroundStyle(Theme.ink)
                            }
                        }
                }
                RuleMark(y: .value("Average", average))
                    .lineStyle(StrokeStyle(lineWidth: 1.3, dash: [4, 4]))
                    .foregroundStyle(Theme.ink.opacity(0.7))
                    .annotation(position: .top, alignment: .leading) {
                        if !hidden { Text("Avg \(number(average))").font(.caption2.bold()).foregroundStyle(Theme.ink) }
                    }
            }
            .chartXAxis {
                switch range {
                case .week:
                    AxisMarks(values: .stride(by: .day)) { AxisValueLabel(format: .dateTime.weekday(.abbreviated), centered: true) }
                case .month:
                    AxisMarks(values: .stride(by: .day, count: 7)) { AxisValueLabel(format: .dateTime.day()) }
                case .half:
                    AxisMarks(values: .stride(by: .month)) { AxisValueLabel(format: .dateTime.month(.abbreviated), centered: true) }
                }
            }
            .trailingAmountAxis(hidden: hidden)
            .frame(height: 180)
        }
    }

    private func byCategory(_ data: ReportData) -> some View {
        let slices = data.categories(slots: slots)
        let total = slices.reduce(0) { $0 + $1.value }
        let count = "\(slices.count) \(slices.count == 1 ? "category" : "categories")"
        return report("By category", count, monthName(0, data), masked: false) {
            Chart(slices) { slice in
                SectorMark(angle: .value("Spent", slice.value), innerRadius: .ratio(0.68), angularInset: 1.5)
                    .cornerRadius(4)
                    .foregroundStyle(color(slice.name))
                    .accessibilityLabel(slice.name)
            }
            .chartBackground { _ in
                VStack(spacing: 0) {
                    MoneyText(text: number(total), size: 24, weight: .heavy)
                    Text(base).textRole(.caption).foregroundStyle(Theme.inkMuted)
                }
                .frame(maxWidth: 110)
            }
            .frame(height: 196)
            VStack(spacing: 2) {
                ForEach(slices) { slice in
                    HStack(spacing: 8) {
                        Circle().fill(color(slice.name)).frame(width: 10, height: 10)
                        Text(slice.name).textRole(.caption).foregroundStyle(Theme.inkMuted)
                        Spacer()
                        MoneyText(text: number(slice.value), size: 13)
                        Text("\(total > 0 ? Int((slice.value / total * 100).rounded()) : 0)%")
                            .textRole(.caption).foregroundStyle(Theme.inkMuted)
                            .frame(minWidth: 34, alignment: .trailing)
                    }
                    .frame(minHeight: 26)
                    .accessibilityElement(children: .combine)
                    ForEach(slice.subs, id: \.name) { part in
                        HStack(spacing: 8) {
                            Text(part.name).textRole(.caption).foregroundStyle(Theme.inkMuted)
                            Spacer()
                            MoneyText(text: number(part.value), size: 13)
                            // Lines up with the percentage column above.
                            Color.clear.frame(width: 34, height: 1)
                        }
                        .padding(.leading, 18)
                        .frame(minHeight: 22)
                        .accessibilityElement(children: .combine)
                        .accessibilityLabel("\(part.name), part of \(slice.name), \(number(part.value))")
                    }
                }
            }
        }
    }

    private func legend(_ items: [(String, Color)]) -> some View {
        FlowLayout(spacing: 12, lineSpacing: 6) {
            ForEach(items, id: \.0) { item in
                HStack(spacing: 5) {
                    Circle().fill(item.1).frame(width: 9, height: 9)
                    Text(item.0).textRole(.caption).foregroundStyle(Theme.inkMuted)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func weekByWeek(_ data: ReportData) -> some View {
        let parts = data.weeks(slots: slots)
        let totals = parts.reduce(into: [String: Double]()) { $0[$1.week, default: 0] += $1.value }
        let top = totals.max { $0.value < $1.value }
        let names = data.categories(slots: slots).map(\.name)
        return report("Week by week", number(top?.value ?? 0),
                      top.map { "Highest week, \($0.key) \(monthName(0, data))" } ?? "No spending this month") {
            Chart(parts) { part in
                BarMark(x: .value("Days", part.week), y: .value("Spent", part.value), width: 34)
                    .foregroundStyle(color(part.name))
                    .cornerRadius(2)
                    .accessibilityLabel("\(part.name), days \(part.week)")
            }
            .chartXScale(domain: parts.map(\.week).reduce(into: [String]()) { if !$0.contains($1) { $0.append($1) } })
            .chartXAxis { AxisMarks { AxisValueLabel().foregroundStyle(Theme.inkMuted) } }
            .trailingAmountAxis(hidden: hidden)
            .frame(height: 170)
            legend(names.map { ($0, color($0)) })
        }
    }

    private func pace(_ data: ReportData) -> some View {
        let current = data.pace(monthOffset: 0), previous = data.pace(monthOffset: -1)
        let today = current.last?.total ?? 0
        let then = previous.prefix(current.count).last?.total ?? 0
        let change = then > 0 ? Int(((today - then) / then * 100).rounded()) : nil
        let figure = change.map { $0 == 0 ? "Level" : "\(abs($0))% \($0 > 0 ? "higher" : "lower")" } ?? "No comparison"
        let now = monthName(0, data), last = monthName(-1, data)
        return report("Spending pace", figure, "Than at this point in \(last)", masked: false) {
            Chart {
                ForEach(current, id: \.day) { point in
                    AreaMark(x: .value("Day", point.day), y: .value("Total", point.total))
                        .foregroundStyle(Theme.areaGradient)
                    LineMark(x: .value("Day", point.day), y: .value("Total", point.total), series: .value("Month", now))
                        .lineStyle(StrokeStyle(lineWidth: 2.6))
                        .foregroundStyle(Theme.paceLine)
                }
                ForEach(previous, id: \.day) { point in
                    LineMark(x: .value("Day", point.day), y: .value("Total", point.total), series: .value("Month", last))
                        .lineStyle(StrokeStyle(lineWidth: 2, dash: [5, 5]))
                        .foregroundStyle(Theme.inkMuted)
                }
                if let point = current.last {
                    PointMark(x: .value("Day", point.day), y: .value("Total", point.total)).foregroundStyle(Theme.paceLine)
                }
            }
            .chartXScale(domain: 1...31)
            .chartXAxis { AxisMarks(values: [1, 8, 16, 24]) { AxisValueLabel() } }
            .trailingAmountAxis(hidden: hidden)
            .frame(height: 170)
            legend([(now, Theme.paceLine), (last, Theme.inkMuted)])
        }
    }

    private func against(_ data: ReportData) -> some View {
        let slices = data.categories(slots: slots)
        let difference = data.total(in: data.month()) - data.total(in: data.month(-1))
        let top = slices.map { max($0.value, $0.previous) }.max() ?? 1
        let now = monthName(0, data), last = monthName(-1, data)
        return report("Against \(last)", "\(number(abs(difference))) \(difference > 0 ? "more" : "less")",
                      "\(now) so far, against all of \(last)") {
            VStack(spacing: 10) {
                ForEach(slices) { slice in
                    VStack(spacing: 3) {
                        HStack {
                            Text(slice.name).textRole(.caption).foregroundStyle(Theme.ink)
                            Spacer()
                            Text(change(slice)).textRole(.caption, weight: .semibold).foregroundStyle(Theme.inkMuted)
                        }
                        Chart {
                            BarMark(x: .value(now, slice.value), y: .value("Month", now), height: 8)
                                .foregroundStyle(color(slice.name)).cornerRadius(4)
                            BarMark(x: .value(last, slice.previous), y: .value("Month", last), height: 5)
                                .foregroundStyle(Theme.inkMuted.opacity(0.4)).cornerRadius(2.5)
                        }
                        .chartXScale(domain: 0...max(top, 1))
                        .chartYScale(domain: [now, last])
                        .chartXAxis(.hidden)
                        .chartYAxis(.hidden)
                        .frame(height: 20)
                    }
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("\(slice.name), \(change(slice)) against \(last)")
                }
            }
            Text("Colour bar is \(now), grey bar is \(last).").textRole(.caption).foregroundStyle(Theme.inkMuted)
        }
    }

    private func change(_ slice: ReportData.Slice) -> String {
        guard slice.previous > 0 else { return "New" }
        let percent = Int(((slice.value - slice.previous) / slice.previous * 100).rounded())
        return percent == 0 ? "0%" : "\(percent > 0 ? "▲" : "▼") \(abs(percent))%"
    }

    private func cashFlow(_ data: ReportData) -> some View {
        let flows = data.cashFlow
        let saved = flows.last?.saved ?? 0
        let figure = (saved > 0 ? "+" : saved < 0 ? Money.minus : "") + number(abs(saved))
        return report("Cash flow", figure, "Saved in \(monthName(0, data))") {
            Chart {
                ForEach(flows) { flow in
                    BarMark(x: .value("Month", flow.month, unit: .month), y: .value("Amount", flow.income), width: 10)
                        .foregroundStyle(Theme.chart[5]).cornerRadius(3)
                        .position(by: .value("Type", "Income"))
                    BarMark(x: .value("Month", flow.month, unit: .month), y: .value("Amount", flow.spent), width: 10)
                        .foregroundStyle(Theme.chart[0]).cornerRadius(3)
                        .position(by: .value("Type", "Spent"))
                    LineMark(x: .value("Month", flow.month, unit: .month), y: .value("Saved", flow.saved))
                        .lineStyle(StrokeStyle(lineWidth: 2))
                        .foregroundStyle(Theme.ink)
                        .symbol(.circle)
                }
            }
            .chartXAxis { AxisMarks(values: .stride(by: .month)) { AxisValueLabel(format: .dateTime.month(.abbreviated), centered: true) } }
            .trailingAmountAxis(hidden: hidden)
            .frame(height: 160)
            legend([("Income", Theme.chart[5]), ("Spent", Theme.chart[0]), ("Saved", Theme.ink)])
        }
    }

    private func netWorth(_ data: ReportData) -> some View {
        // Month ends, valued at today's exchange rates.
        let points = (-5...0).map { offset in
            let end = offset == 0 ? Date.distantFuture : data.month(offset).end.addingTimeInterval(-1)
            return ReportData.Point(date: data.month(offset).start,
                                    value: Ledger.totals(accounts, converter: converter, asOf: end).net.double)
        }
        let now = points.last?.value ?? 0
        let change = now - (points.first?.value ?? 0)
        let figure = (now < 0 ? Money.minus : "") + number(abs(now))
        let caption = hidden ? "Since \(monthName(-5, data))"
            : "\(change < 0 ? "Down" : "Up") \(number(abs(change))) since \(monthName(-5, data))"
        return report("Net worth", figure, caption) {
            Chart(points) { point in
                AreaMark(x: .value("Month", point.date, unit: .month), y: .value("Net worth", point.value))
                    .foregroundStyle(Theme.areaGradient)
                LineMark(x: .value("Month", point.date, unit: .month), y: .value("Net worth", point.value))
                    .lineStyle(StrokeStyle(lineWidth: 2.6))
                    .foregroundStyle(Theme.paceLine)
                if point.date == points.last?.date {
                    PointMark(x: .value("Month", point.date, unit: .month), y: .value("Net worth", point.value))
                        .foregroundStyle(Theme.paceLine)
                }
            }
            .chartXAxis { AxisMarks(values: .stride(by: .month)) { AxisValueLabel(format: .dateTime.month(.abbreviated), centered: true) } }
            .trailingAmountAxis(hidden: hidden)
            .frame(height: 170)
        }
    }
}
