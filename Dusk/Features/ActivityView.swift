import SwiftData
import SwiftUI

struct ActivityView: View {
    private enum Filter: String, CaseIterable, Identifiable {
        case all = "All", expenses = "Expenses", income = "Income"
        var id: String { rawValue }
    }

    @Query(sort: \Txn.date, order: .reverse) private var txns: [Txn]
    @Query private var rates: [ExchangeRate]
    @Environment(\.baseCurrency) private var base
    @Environment(\.modelContext) private var context
    @State private var filter = Filter.all
    @State private var search = ""
    @State private var editing: Txn?

    private var converter: Converter {
        Converter(base: base, rates: Dictionary(rates.map { ($0.code, $0.rate) }, uniquingKeysWith: { a, _ in a }))
    }

    private var days: [(date: Date, items: [Txn])] {
        let query = search.lowercased()
        let matched = txns.filter { txn in
            (filter == .all || (filter == .expenses && txn.kind == .expense) || (filter == .income && txn.kind == .income))
                && (query.isEmpty || txn.title.lowercased().contains(query)
                    || (txn.category?.fullName.lowercased().contains(query) ?? false)
                    || txn.tags.contains { $0.lowercased().contains(query) }
                    || "\(txn.amount)".contains(query.replacingOccurrences(of: ",", with: "")))
        }
        return Dictionary(grouping: matched) { Calendar.current.startOfDay(for: $0.date) }
            .sorted { $0.key > $1.key }
            .map { ($0.key, $0.value) }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVStack(spacing: 10) {
                    Picker("Show", selection: $filter) {
                        ForEach(Filter.allCases) { Text($0.rawValue).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    if days.isEmpty {
                        ContentUnavailableView(search.isEmpty ? "No transactions yet" : "No matches",
                                               systemImage: "list.bullet",
                                               description: Text(search.isEmpty ? "Add one with the plus button." : "Try a name, tag or amount."))
                    }
                    ForEach(days, id: \.date) { day in
                        SectionHeader(title: title(day.date))
                        ListCard(data: day.items) { txn in
                            Button { editing = txn } label: { TxnRow(txn: txn, converter: converter) }
                                .buttonStyle(.plain)
                                .contextMenu {
                                    Button("Edit", systemImage: "pencil") { editing = txn }
                                    Button("Delete", systemImage: "trash", role: .destructive) { context.delete(txn) }
                                }
                        }
                    }
                }
                .padding(.horizontal, Theme.Space.screen)
                .padding(.vertical, Theme.Space.s)
            }
            .background(ScreenBackground())
            .navigationTitle("Activity")
            .searchable(text: $search, placement: .navigationBarDrawer(displayMode: .always), prompt: "Name, tag or amount")
            .fullScreenCover(item: $editing) { AddTransactionView(txn: $0) }
        }
    }

    private func title(_ date: Date) -> String {
        let calendar = Calendar.current
        if calendar.isDateInToday(date) { return "Today" }
        if calendar.isDateInYesterday(date) { return "Yesterday" }
        if calendar.isDate(date, equalTo: .now, toGranularity: .year) {
            return date.formatted(.dateTime.day().month(.wide))
        }
        return date.formatted(.dateTime.day().month(.wide).year())
    }
}

struct TxnRow: View {
    let txn: Txn
    let converter: Converter

    var body: some View {
        IconRow(symbol: symbol, tile: tile, title: txn.title, subtitle: subtitle) {
            MoneyText.txn(txn, converter: converter)
        }
    }

    private var symbol: String {
        switch txn.kind {
        case .transfer: "arrow.left.arrow.right"
        case .income: txn.category?.symbol ?? "banknote"
        case .expense: txn.category?.symbol ?? "creditcard"
        }
    }

    private var tile: Int { txn.kind == .transfer ? 5 : txn.category?.tile ?? 2 }

    private var subtitle: String {
        if txn.originalAmount != nil, txn.amount == 0 { return "Needs an exchange rate" }
        if txn.kind == .transfer {
            return "\(txn.account?.name ?? "Account") to \(txn.toAccount?.name ?? "account")"
        }
        let first = txn.kind == .income ? "Income" : txn.category?.fullName ?? "Uncategorised"
        let second = txn.tags.first ?? txn.account?.name
        return [first, second].compactMap { $0 }.joined(separator: " · ")
    }
}
