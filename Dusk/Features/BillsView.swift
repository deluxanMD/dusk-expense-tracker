import SwiftData
import SwiftUI

enum BillText {
    static func due(_ date: Date, now: Date = .now) -> String {
        let calendar = Calendar.current
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: now),
                                           to: calendar.startOfDay(for: date)).day ?? 0
        if days < 0 { return "Overdue" }
        if days == 0 { return "Due today" }
        return "Due in \(days) \(days == 1 ? "day" : "days")"
    }

    static func amount(_ bill: Bill, _ converter: Converter) -> String {
        converter.toBase(bill.amount, from: bill.currencyCode).map { Money.plain($0) }
            ?? Money.foreign(bill.amount, bill.currencyCode)
    }
}

struct BillsView: View {
    @Query(sort: \Bill.nextDue) private var bills: [Bill]
    @Query private var rates: [ExchangeRate]
    @Query private var accounts: [Account]
    @Query private var categories: [SpendCategory]
    @Environment(\.baseCurrency) private var base
    @Environment(\.modelContext) private var context
    @AppStorage(SettingsKey.billReminders) private var remind = false
    @State private var editing: Bill?
    @State private var adding = false
    @State private var paidCount = 0

    private var converter: Converter {
        Converter(base: base, rates: Dictionary(rates.map { ($0.code, $0.rate) }, uniquingKeysWith: { a, _ in a }))
    }

    var body: some View {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: .now)
        let week = calendar.date(byAdding: .day, value: 7, to: today)!
        let month = calendar.date(byAdding: .day, value: 31, to: today)!
        let upcoming = bills.filter { $0.nextDue < month }
        let total = upcoming.reduce(Decimal(0)) { $0 + (converter.toBase($1.amount, from: $1.currencyCode) ?? 0) }
        let soon = bills.filter { $0.nextDue < week }
        let later = bills.filter { $0.nextDue >= week }
        ScreenScroll {
            Card(spacing: 2) {
                Text("Due in the next 30 days").textRole(.caption).foregroundStyle(Theme.inkMuted)
                MoneyText(text: "\(Money.plain(total)) \(base)", size: 30)
                Text("\(upcoming.count) \(upcoming.count == 1 ? "payment" : "payments")")
                    .textRole(.caption).foregroundStyle(Theme.inkMuted)
            }
            if !soon.isEmpty {
                SectionHeader(title: "This week")
                ForEach(soon) { bill in
                    Card(spacing: 6) {
                        row(bill)
                        Chip(title: "Mark as paid", isOn: false) { pay(bill) }
                    }
                }
            }
            if !later.isEmpty {
                SectionHeader(title: "Later")
                ListCard(data: later) { row($0) }
            }
            Card(isList: true) {
                Toggle(isOn: $remind) {
                    Text("Remind me 2 days before").textRole(.bodyStrong).foregroundStyle(Theme.ink)
                }
                .tint(Theme.switchTint)
                .frame(minHeight: 48)
            }
        }
        .navigationTitle("Recurring bills")
        .navigationBarTitleDisplayMode(.inline)
        .toolbarVisibility(.hidden, for: .tabBar)
        .toolbar {
            Button { adding = true } label: { Image(systemName: "plus") }
                .accessibilityLabel("Add recurring bill")
        }
        .sheet(isPresented: $adding) { BillFormView() }
        .sheet(item: $editing) { BillFormView(bill: $0) }
        .sensoryFeedback(.success, trigger: paidCount)
        .onChange(of: remind) { _, on in
            Task {
                if on, await !Notifications.requestPermission() { remind = false }
                await Notifications.scheduleBills(context)
            }
        }
    }

    private func row(_ bill: Bill) -> some View {
        let date = bill.nextDue.formatted(.dateTime.day().month(.abbreviated))
        let detail = bill.isEstimate ? "estimate"
            : bill.currencyCode != base ? Money.foreign(bill.amount, bill.currencyCode)
            : bill.frequency.title.lowercased()
        return Button { editing = bill } label: {
            IconRow(symbol: bill.symbol, tile: bill.tile, title: bill.name, subtitle: "\(date) · \(detail)") {
                MoneyText(text: BillText.amount(bill, converter))
            }
        }
        .buttonStyle(.plain)
    }

    /// Records the payment and moves the bill to its next date.
    private func pay(_ bill: Bill) {
        if let account = accounts.first(where: { $0.id.uuidString == bill.accountID }),
           let amount = converter.convert(bill.amount, from: bill.currencyCode, to: account.currencyCode) {
            let category = categories.first { $0.id.uuidString == bill.categoryID }
            context.insert(Txn(kind: .expense, amount: amount, title: bill.name, account: account, category: category))
        }
        bill.nextDue = bill.frequency.next(after: bill.nextDue, anchorDay: bill.anchorDay)
        try? context.save()
        paidCount += 1
        Task { await Notifications.scheduleBills(context) }
    }
}

struct BillFormView: View {
    var bill: Bill? = nil
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Environment(\.baseCurrency) private var base
    @Query(sort: \Account.createdAt) private var accounts: [Account]
    @Query(sort: \SpendCategory.sortOrder) private var categories: [SpendCategory]

    @State private var name = ""
    @State private var amount = ""
    @State private var code = ""
    @State private var due = Date.now
    @State private var frequency = BillFrequency.monthly
    @State private var accountID = ""
    @State private var categoryID = ""
    @State private var estimate = false
    @State private var loaded = false

    private var value: Decimal? { Money.parse(amount).flatMap { $0 > 0 ? $0 : nil } }
    private var valid: Bool { !name.trimmingCharacters(in: .whitespaces).isEmpty && value != nil }

    var body: some View {
        NavigationStack {
            Form {
                TextField("Name", text: $name)
                TextField("Amount", text: $amount).keyboardType(.decimalPad)
                Picker("Currency", selection: $code) {
                    ForEach(Currency.all) { Text($0.code).tag($0.code) }
                }
                DatePicker("Next due", selection: $due, displayedComponents: .date)
                Picker("Repeats", selection: $frequency) {
                    ForEach(BillFrequency.allCases) { Text($0.title).tag($0) }
                }
                Picker("Paid from", selection: $accountID) {
                    Text("Not set").tag("")
                    ForEach(accounts.holdingMoney) { Text($0.name).tag($0.id.uuidString) }
                }
                Picker("Category", selection: $categoryID) {
                    Text("Not set").tag("")
                    ForEach(categories.filter { !$0.isIncome }.tree) { Text($0.fullName).tag($0.id.uuidString) }
                }
                Toggle("Amount is an estimate", isOn: $estimate).tint(Theme.switchTint)
                if let bill {
                    Button("Delete bill", role: .destructive) {
                        dismiss()
                        context.delete(bill)
                        Task { await Notifications.scheduleBills(context) }
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background(ScreenBackground())
            .navigationTitle(bill == nil ? "New bill" : "Edit bill")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Save", action: save).disabled(!valid) }
            }
            .onAppear(perform: load)
        }
    }

    private func load() {
        guard !loaded else { return }
        loaded = true
        code = bill?.currencyCode ?? base
        accountID = bill?.accountID ?? accounts.holdingMoney.first?.id.uuidString ?? ""
        guard let bill else { return }
        name = bill.name
        amount = "\(bill.amount)"
        due = bill.nextDue
        frequency = bill.frequency
        categoryID = bill.categoryID ?? ""
        estimate = bill.isEstimate
    }

    private func save() {
        guard valid, let value else { return }
        let item = bill ?? Bill(name: name, amount: value, currencyCode: code, nextDue: due)
        if bill == nil { context.insert(item) }
        item.name = name.trimmingCharacters(in: .whitespaces)
        item.amount = value
        item.currencyCode = code
        if bill == nil || item.nextDue != due { item.anchorDay = Calendar.current.component(.day, from: due) }
        item.nextDue = due
        item.frequency = frequency
        item.accountID = accountID.isEmpty ? nil : accountID
        item.categoryID = categoryID.isEmpty ? nil : categoryID
        if let category = categories.first(where: { $0.id.uuidString == categoryID }) {
            item.symbol = category.symbol
            item.tile = category.tile
        }
        item.isEstimate = estimate
        try? context.save()
        Task { await Notifications.scheduleBills(context) }
        dismiss()
    }
}
