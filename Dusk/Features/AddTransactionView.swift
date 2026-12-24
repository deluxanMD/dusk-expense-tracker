import SwiftData
import SwiftUI

struct AddTransactionView: View {
    var txn: Txn? = nil

    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Environment(\.baseCurrency) private var base
    @Query(sort: \Account.createdAt) private var allAccounts: [Account]
    private var accounts: [Account] { allAccounts.holdingMoney }
    @Query(sort: \SpendCategory.sortOrder) private var categories: [SpendCategory]
    @Query(sort: \TagGroup.sortOrder) private var tagGroups: [TagGroup]
    @Query(sort: \TagItem.name) private var tagItems: [TagItem]
    @Query private var rates: [ExchangeRate]

    @State private var kind = TxnKind.expense
    @State private var raw = ""
    @State private var categoryID: UUID?
    @State private var accountID: UUID?
    @State private var toID: UUID?
    @State private var date = Date.now
    @State private var title = ""
    @State private var tags: [String] = []
    @State private var newTag = ""
    @State private var addingTag = false
    @State private var repeats: BillFrequency?
    @State private var loaded = false
    @Environment(\.dynamicTypeSize) private var typeSize

    private var account: Account? { accounts.first { $0.id == accountID } }
    private var selectedRoot: SpendCategory? {
        categories.first { $0.id == categoryID && $0.isIncome == (kind == .income) }?.root
    }
    private var destination: Account? { accounts.first { $0.id == toID } }
    private var amount: Decimal { Decimal(string: raw, locale: Locale(identifier: "en_US_POSIX")) ?? 0 }
    private var converter: Converter {
        Converter(base: base, rates: Dictionary(rates.map { ($0.code, $0.rate) }, uniquingKeysWith: { a, _ in a }))
    }
    private var received: Decimal? {
        guard let account, let destination else { return nil }
        return converter.convert(amount, from: account.currencyCode, to: destination.currencyCode)
    }
    private var valid: Bool {
        amount > 0 && account != nil && (kind != .transfer || (destination != nil && destination !== account && received != nil))
    }

    var body: some View {
        NavigationStack {
            ScreenScroll(spacing: 6) {
                Picker("Type", selection: $kind) {
                    ForEach(TxnKind.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
                amountDisplay
                choices
                details
                // With very large text the keypad scrolls instead of covering the form.
                if typeSize.isAccessibilitySize { Keypad(raw: $raw) }
            }
            .navigationTitle(txn == nil ? "Add transaction" : "Edit transaction")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button { dismiss() } label: { Image(systemName: "xmark") }
                        .accessibilityLabel("Close")
                }
                if let txn {
                    ToolbarItem(placement: .destructiveAction) {
                        Button(role: .destructive) {
                            context.delete(txn)
                            dismiss()
                        } label: { Image(systemName: "trash") }
                            .accessibilityLabel("Delete transaction")
                    }
                }
            }
            .safeAreaBar(edge: .bottom) {
                VStack(spacing: Theme.Space.s) {
                    if !typeSize.isAccessibilitySize { Keypad(raw: $raw) }
                    PrimaryButton(title: "Save", action: save).disabled(!valid)
                }
                .padding(.horizontal, Theme.Space.screen)
                .padding(.bottom, Theme.Space.s)
            }
            .alert("New tag", isPresented: $addingTag) {
                TextField("Tag name", text: $newTag)
                Button("Add tag", action: addTag)
                Button("Cancel", role: .cancel) { newTag = "" }
            }
            .onAppear(perform: load)
        }
    }

    private var amountDisplay: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(account?.currencyCode ?? base).textRole(.bodyStrong).foregroundStyle(Theme.accent)
            Text(shown).textRole(.amountHero, size: 48).foregroundStyle(Theme.ink)
                .lineLimit(1).minimumScaleFactor(0.5)
        }
        .frame(minHeight: 50)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Amount \(shown) \(account?.currencyCode ?? base)")
    }

    /// The typed digits, grouped, keeping a trailing decimal point.
    private var shown: String {
        let parts = raw.split(separator: ".", omittingEmptySubsequences: false)
        let whole = (Int(parts.first ?? "") ?? 0).formatted(.number)
        guard parts.count > 1 else { return whole }
        return whole + (Locale.current.decimalSeparator ?? ".") + parts[1]
    }

    private var choices: some View {
        FlowLayout(centered: true) {
            if kind == .transfer {
                ForEach(accounts.filter { $0.id != accountID }) { option in
                    Chip(title: "To: \(option.name)", isOn: toID == option.id) { toID = option.id }
                }
            } else {
                ForEach(categories.filter { $0.isIncome == (kind == .income) }.roots) { option in
                    Chip(title: option.name, isOn: selectedRoot?.id == option.id) {
                        categoryID = selectedRoot?.id == option.id ? nil : option.id
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, minHeight: 84)
    }

    private var details: some View {
        Card(isList: true) {
            if kind != .transfer, let root = selectedRoot, !categories.children(of: root).isEmpty {
                FieldRow(title: "Subcategory", minHeight: 40) {
                    Picker("Subcategory", selection: $categoryID) {
                        Text("None").tag(Optional(root.id))
                        ForEach(categories.children(of: root)) { Text($0.name).tag(Optional($0.id)) }
                    }
                    .labelsHidden()
                    .fixedSize()
                }
                Hairline()
            }
            FieldRow(title: kind == .income ? "Into" : "From", minHeight: 40) {
                Picker("Account", selection: $accountID) {
                    ForEach(accounts) { Text($0.name).tag(Optional($0.id)) }
                }
                .labelsHidden()
                .fixedSize()
            }
            if kind == .transfer, let destination, let received, destination.currencyCode != account?.currencyCode {
                Hairline()
                FieldRow(title: "Receives", minHeight: 40) {
                    Text(Money.foreign(received, destination.currencyCode)).textRole(.caption).foregroundStyle(Theme.inkMuted)
                }
            }
            Hairline()
            FieldRow(title: "Date", minHeight: 40) {
                DatePicker("Date", selection: $date, displayedComponents: .date).labelsHidden()
            }
            Hairline()
            FieldRow(title: "Name", minHeight: 40) {
                TextField("Optional", text: $title).multilineTextAlignment(.trailing).textRole(.body)
                    .accessibilityLabel("Name")
            }
            Hairline()
            FieldRow(title: "Tags", minHeight: 40) {
                Menu {
                    ForEach(tagItems.sections(tagGroups), id: \.title) { section in
                        Section(section.title) {
                            ForEach(section.tags) { item in
                                Toggle(item.name, isOn: Binding(
                                    get: { tags.contains(item.name) },
                                    set: { on in if on { tags.append(item.name) } else { tags.removeAll { $0 == item.name } } }))
                            }
                        }
                    }
                    Divider()
                    Button("New tag", systemImage: "plus") { addingTag = true }
                } label: {
                    if tags.isEmpty {
                        Text("None").textRole(.body)
                    } else {
                        HStack(spacing: 4) { ForEach(tags, id: \.self) { Tag(text: $0) } }
                    }
                }
                .frame(minHeight: 40)
            }
            if txn == nil && kind == .expense {
                Hairline()
                FieldRow(title: "Repeat", minHeight: 40) {
                    Picker("Repeat", selection: $repeats) {
                        Text("Never").tag(BillFrequency?.none)
                        ForEach(BillFrequency.allCases) { Text($0.title).tag(Optional($0)) }
                    }
                    .labelsHidden()
                }
            }
        }
    }

    private func load() {
        guard !loaded else { return }
        loaded = true
        guard let txn else {
            accountID = accounts.first?.id
            return
        }
        kind = txn.kind
        let value = txn.amount == 0 ? txn.originalAmount.flatMap {
            converter.convert($0, from: txn.originalCurrency ?? base, to: txn.account?.currencyCode ?? base)
        } ?? 0 : txn.amount
        raw = value == 0 ? "" : "\(value)"
        categoryID = txn.category?.id
        accountID = txn.account?.id
        toID = txn.toAccount?.id
        date = txn.date
        title = txn.title
        tags = txn.tags
    }

    private func addTag() {
        var name = newTag.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: " ", with: "-").lowercased()
        newTag = ""
        guard !name.isEmpty else { return }
        if !name.hasPrefix("#") { name = "#" + name }
        if !tagItems.contains(where: { $0.name == name }) { context.insert(TagItem(name: name)) }
        if !tags.contains(name) { tags.append(name) }
    }

    private func save() {
        guard valid else { return }
        let category = kind == .transfer ? nil : categories.first { $0.id == categoryID && $0.isIncome == (kind == .income) }
        let name = title.trimmingCharacters(in: .whitespaces)
        let finalTitle = !name.isEmpty ? name : kind == .transfer ? "Transfer" : category?.name ?? kind.title
        let item = txn ?? Txn(kind: kind, amount: amount, title: finalTitle)
        if txn == nil { context.insert(item) }
        item.kind = kind
        item.amount = amount
        item.date = date
        item.title = finalTitle
        item.account = account
        item.toAccount = kind == .transfer ? destination : nil
        item.receivedAmount = kind == .transfer ? received : nil
        item.category = category
        item.tags = tags
        item.originalAmount = nil
        item.originalCurrency = nil

        if let repeats, txn == nil, kind == .expense, let account {
            let bill = Bill(name: finalTitle, amount: amount, currencyCode: account.currencyCode,
                            nextDue: date, frequency: repeats, symbol: category?.symbol ?? "calendar",
                            tile: category?.tile ?? 2)
            bill.nextDue = repeats.next(after: date, anchorDay: bill.anchorDay)
            bill.accountID = account.id.uuidString
            bill.categoryID = category?.id.uuidString
            context.insert(bill)
        }
        try? context.save()
        Task {
            await Notifications.checkBudgets(context)
            await Notifications.scheduleBills(context)
        }
        dismiss()
    }
}

private struct Keypad: View {
    @Binding var raw: String
    private let keys = ["1", "2", "3", "4", "5", "6", "7", "8", "9", ".", "0", "delete"]

    var body: some View {
        GlassEffectContainer(spacing: 4) {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 7), count: 3), spacing: 7) {
                ForEach(keys, id: \.self) { key in
                    Button { press(key) } label: {
                        Group {
                            if key == "delete" { Image(systemName: "delete.left") }
                            else { Text(key == "." ? Locale.current.decimalSeparator ?? "." : key) }
                        }
                        .font(.system(size: 20, weight: .semibold, design: .rounded))
                        .foregroundStyle(Theme.ink)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .contentShape(.capsule)
                        .glassEffect(.regular.interactive(), in: .capsule)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(key == "delete" ? "Delete" : key == "." ? "Decimal point" : key)
                }
            }
        }
    }

    private func press(_ key: String) {
        switch key {
        case "delete": if !raw.isEmpty { raw.removeLast() }
        case ".": if !raw.contains(".") { raw = (raw.isEmpty ? "0" : raw) + "." }
        default:
            // Two decimal places, at most eleven characters.
            if let dot = raw.firstIndex(of: "."), raw.distance(from: dot, to: raw.endIndex) > 2 { return }
            guard raw.count < 11 else { return }
            raw = raw == "0" ? key : raw + key
        }
    }
}
