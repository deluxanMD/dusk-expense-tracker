import SwiftData
import SwiftUI

/// New or existing account. A card is debit or credit. Credit card balances are entered as the amount owed.
struct AccountFormView: View {
    var account: Account? = nil
    var title = "New account"
    var actionTitle = "Add account"
    var done: (() -> Void)? = nil

    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Environment(\.baseCurrency) private var base
    @Query private var rates: [ExchangeRate]
    @Query(sort: \Account.createdAt) private var accounts: [Account]

    @State private var kind = AccountKind.bank
    @State private var name = ""
    @State private var balance = ""
    @State private var code = ""
    @State private var rate = ""
    @State private var included = true
    @State private var limit = ""
    @State private var dueDay = 0
    @State private var last4 = ""
    @State private var debit = false
    @State private var linkedID: UUID?
    @State private var loaded = false
    @State private var confirmingDelete = false
    /// Set once the first-account step has saved, so going back edits it.
    @State private var created: Account?

    private var target: Account? { account ?? created }
    private var needsRate: Bool { code != base }
    private var balanceValue: Decimal? { balance.isEmpty ? 0 : Money.parse(balance) }
    private var rateValue: Decimal? { Money.parse(rate).flatMap { $0 > 0 ? $0 : nil } }
    private static let linkableKinds: [AccountKind] = [.bank, .savings, .wallet]
    private var linkable: [Account] { accounts.filter { Self.linkableKinds.contains($0.kind) && $0 !== target } }
    private var linked: Account? { linkable.first { $0.id == linkedID } ?? linkable.first }
    private var isDebit: Bool { kind == .card && debit }
    /// An account with its own transactions can't turn into a debit card, which holds none.
    private var canBeDebit: Bool {
        (target?.outgoing ?? []).isEmpty && (target?.incoming ?? []).isEmpty
    }
    private var valid: Bool {
        guard !name.trimmingCharacters(in: .whitespaces).isEmpty else { return false }
        if isDebit { return linked != nil }
        return balanceValue != nil && (!needsRate || rateValue != nil)
    }

    var body: some View {
        ScreenScroll {
            FlowLayout {
                ForEach(AccountKind.allCases) { option in
                    Chip(title: option.title, isOn: kind == option) { kind = option }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if kind == .card && canBeDebit {
                Picker("Card type", selection: $debit) {
                    Text("Debit").tag(true)
                    Text("Credit").tag(false)
                }
                .pickerStyle(.segmented)
            }
            Card(isList: true) {
                field("Name", text: $name, prompt: isDebit ? "Debit card" : kind == .card ? "Credit card" : "Everyday bank")
                Hairline()
                if isDebit { debitFields } else { moneyFields }
            }
            if isDebit {
                Card {
                    Text(linkable.isEmpty ? "Add a bank account first, then link this card to it."
                         : "Payments on this card come out of the linked account.")
                        .textRole(.caption).foregroundStyle(Theme.inkMuted)
                }
            }
            Card {
                Text("You can add more accounts, including other currencies, at any time.")
                    .textRole(.caption).foregroundStyle(Theme.inkMuted)
            }
            if account != nil {
                Button("Delete account", role: .destructive) { confirmingDelete = true }
                    .frame(minHeight: 44)
            }
        }
        .navigationTitle(account == nil ? title : "Edit account")
        .navigationBarTitleDisplayMode(.inline)
        .toolbarVisibility(.hidden, for: .tabBar)
        .bottomAction {
            PrimaryButton(title: account == nil ? actionTitle : "Save account", action: save).disabled(!valid)
        }
        .onAppear(perform: load)
        .onChange(of: code) { _, new in
            rate = rates.first { $0.code == new }.map { "\($0.rate)" } ?? ""
        }
        .confirmationDialog("Delete this account and its transactions?", isPresented: $confirmingDelete,
                            titleVisibility: .visible) {
            Button("Delete account", role: .destructive) {
                // Leave the screen before the model goes away.
                if let account {
                    let context = context
                    dismiss()
                    Task {
                        try? await Task.sleep(for: .milliseconds(600))
                        context.delete(account)
                    }
                }
            }
        }
    }

    @ViewBuilder private var debitFields: some View {
        FieldRow(title: "Draws from") {
            Picker("Draws from", selection: Binding(get: { linked?.id }, set: { linkedID = $0 })) {
                if linkable.isEmpty { Text("No account").tag(UUID?.none) }
                ForEach(linkable) { Text($0.name).tag(Optional($0.id)) }
            }
            .labelsHidden()
            .fixedSize()
        }
        Hairline()
        field("Card ends in", text: $last4, prompt: "4 digits", keyboard: .numberPad)
    }

    @ViewBuilder private var moneyFields: some View {
        field(kind == .card ? "Amount owed" : target == nil ? "Opening balance" : "Balance",
              text: $balance, prompt: "0", keyboard: .numbersAndPunctuation)
        Hairline()
        FieldRow(title: "Currency") {
            Picker("Currency", selection: $code) {
                ForEach(Currency.all) { Text($0.code == base ? "\($0.code) (default)" : $0.code).tag($0.code) }
            }
            .labelsHidden()
            .disabled(!(target?.outgoing ?? []).isEmpty)
        }
        if needsRate {
            Hairline()
            field("1 \(code) in \(base)", text: $rate, prompt: "Rate", keyboard: .decimalPad)
        }
        if kind == .card {
            Hairline()
            field("Credit limit", text: $limit, prompt: "Optional", keyboard: .decimalPad)
            Hairline()
            FieldRow(title: "Payment due day") {
                Picker("Payment due day", selection: $dueDay) {
                    Text("None").tag(0)
                    ForEach(1...31, id: \.self) { Text("\($0)").tag($0) }
                }
                .labelsHidden()
            }
            Hairline()
            field("Card ends in", text: $last4, prompt: "4 digits", keyboard: .numberPad)
        }
        Hairline()
        Toggle(isOn: $included) {
            Text("Include in total").textRole(.bodyStrong).foregroundStyle(Theme.ink)
        }
        .tint(Theme.switchTint)
        .frame(minHeight: 48)
    }

    private func field(_ title: String, text: Binding<String>, prompt: String,
                       keyboard: UIKeyboardType = .default) -> some View {
        FieldRow(title: title) {
            TextField(prompt, text: text)
                .textRole(.bodyStrong)
                .multilineTextAlignment(.trailing)
                .keyboardType(keyboard)
                .foregroundStyle(Theme.ink)
                .accessibilityLabel(title)
        }
    }

    private func load() {
        guard !loaded else { return }
        loaded = true
        code = account?.currencyCode ?? base
        guard let account else { return }
        kind = account.kind
        name = account.name
        let current = Ledger.balance(of: account)
        balance = "\(account.kind == .card ? -current : current)"
        debit = account.isDebitCard
        linkedID = account.linkedAccount?.id
        included = account.isDebitCard || account.includeInTotal
        limit = account.creditLimit.map { "\($0)" } ?? ""
        dueDay = account.dueDay ?? 0
        last4 = account.cardLast4 ?? ""
        rate = rates.first { $0.code == account.currencyCode }.map { "\($0.rate)" } ?? ""
    }

    private func save() {
        guard valid else { return }
        let source = isDebit ? linked : nil
        var value = isDebit ? 0 : balanceValue ?? 0
        if kind == .card { value = -value }
        let currency = source?.currencyCode ?? code
        let item = target ?? Account(name: "", kind: kind, currencyCode: currency)
        if target == nil { context.insert(item) }
        item.name = name.trimmingCharacters(in: .whitespaces)
        item.kind = kind
        item.currencyCode = currency
        // The field shows the current balance; keep history and move the opening balance.
        item.openingBalance += value - Ledger.balance(of: item)
        item.includeInTotal = !isDebit && included
        item.cardTypeRaw = kind == .card ? (debit ? "debit" : "credit") : nil
        item.linkedAccount = source
        item.creditLimit = kind == .card && !debit ? Money.parse(limit) : nil
        item.dueDay = kind == .card && !debit && dueDay > 0 ? dueDay : nil
        item.cardLast4 = kind == .card && last4.count == 4 ? last4 : nil
        // Debit cards can't stay linked to something that is no longer a bank-like account.
        if !Self.linkableKinds.contains(kind) {
            for card in item.debitCards ?? [] { card.linkedAccount = nil }
        }
        if !isDebit && needsRate, let rateValue { Store.setRate(code, rateValue, context) }
        try? context.save()
        if let done {
            created = item
            done()
        } else {
            dismiss()
        }
    }
}
