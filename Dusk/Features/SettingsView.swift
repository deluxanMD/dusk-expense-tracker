import SwiftData
import SwiftUI

struct SettingsView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.baseCurrency) private var base
    @AppStorage(SettingsKey.name) private var name = ""
    @AppStorage(SettingsKey.appearance) private var appearance = AppearanceChoice.system.rawValue
    @AppStorage(SettingsKey.faceID) private var faceID = false
    @AppStorage(SettingsKey.hideBalances) private var hideBalances = false
    @AppStorage(SettingsKey.budgetAlerts) private var alerts = false
    @Query private var categories: [SpendCategory]
    @Query private var tags: [TagItem]
    @Query private var bills: [Bill]
    @Query private var txns: [Txn]
    @State private var exporting = false
    @State private var importing = false
    @State private var message: String?

    var body: some View {
        ScreenScroll(spacing: 10) {
            Card {
                HStack(spacing: Theme.Space.m) {
                    Text(name.first.map { String($0).uppercased() } ?? "?")
                        .font(.system(size: 20, weight: .bold, design: .rounded)).foregroundStyle(.white)
                        .frame(width: 52, height: 52).background(Theme.tile(2), in: Circle())
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 2) {
                        TextField("Your name", text: $name).textRole(.bodyStrong).accessibilityLabel("Your name")
                        Text("Stored on this iPhone").textRole(.caption).foregroundStyle(Theme.inkMuted)
                    }
                }
            }
            SectionHeader(title: "Money")
            Card(isList: true) {
                link("Default currency", base) { CurrencyPickerView() }
                Hairline()
                link("Exchange rates", "Set by you") { ExchangeRatesView() }
                Hairline()
                link("Categories and tags", "\(categories.count + tags.count)") { CategoriesView() }
                Hairline()
                link("Recurring bills", "\(bills.count)") { BillsView() }
                Hairline()
                link("Card messages", "Set up") { CardMessagesView() }
            }
            SectionHeader(title: "App")
            Card(isList: true) {
                FieldRow(title: "Appearance", minHeight: 44) {
                    Picker("Appearance", selection: $appearance) {
                        ForEach(AppearanceChoice.allCases) { Text($0.title).tag($0.rawValue) }
                    }
                    .labelsHidden()
                }
                Hairline()
                toggle("Lock with Face ID", $faceID)
                Hairline()
                toggle("Hide balances", $hideBalances)
                Hairline()
                toggle("Budget alerts", $alerts)
            }
            SectionHeader(title: "Data")
            Card(isList: true) {
                button("Export", "CSV") { exporting = true }
                Hairline()
                button("Import", "CSV") { importing = true }
            }
        }
        .navigationTitle("Settings")
        .navigationBarTitleDisplayMode(.inline)
        .toolbarVisibility(.hidden, for: .tabBar)
        .onChange(of: alerts) { _, on in
            Task {
                if on, await !Notifications.requestPermission() {
                    alerts = false
                    message = "Turn on notifications for Dusk in iPhone Settings."
                } else if on {
                    await Notifications.checkBudgets(context)
                }
            }
        }
        .fileExporter(isPresented: $exporting, document: CSVDocument(text: exporting ? CSV.export(txns) : ""),
                      contentType: .commaSeparatedText, defaultFilename: "Dusk transactions") { result in
            if case .failure = result { message = "The file could not be saved." }
        }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.commaSeparatedText]) { result in
            importFile(result)
        }
        .alert(message ?? "", isPresented: Binding(get: { message != nil }, set: { if !$0 { message = nil } })) {
            Button("OK", role: .cancel) {}
        }
    }

    private func importFile(_ result: Result<URL, Error>) {
        do {
            let url = try result.get()
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            let added = try CSV.importRows(String(contentsOf: url, encoding: .utf8), context: context, base: base)
            message = "Imported \(added) \(added == 1 ? "transaction" : "transactions")."
        } catch {
            message = "That file is not a Dusk CSV export."
        }
    }

    private func link<Destination: View>(_ title: String, _ value: String,
                                         @ViewBuilder destination: @escaping () -> Destination) -> some View {
        NavigationLink(destination: destination) {
            FieldRow(title: title, minHeight: 44) { detail(value) }
        }
        .buttonStyle(.plain)
    }

    private func button(_ title: String, _ value: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            FieldRow(title: title, minHeight: 44) { detail(value) }
        }
        .buttonStyle(.plain)
    }

    private func detail(_ value: String) -> some View {
        HStack(spacing: 4) {
            Text(value)
            Image(systemName: "chevron.right").font(.caption2)
        }
        .textRole(.caption)
        .foregroundStyle(Theme.inkMuted)
    }

    private func toggle(_ title: String, _ value: Binding<Bool>) -> some View {
        Toggle(isOn: value) { Text(title).textRole(.bodyStrong).foregroundStyle(Theme.ink) }
            .tint(Theme.switchTint)
            .frame(minHeight: 44)
    }
}

private struct CardMessagesView: View {
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        SMSSetupView { dismiss() }
    }
}

struct ExchangeRatesView: View {
    @Environment(\.baseCurrency) private var base
    @Environment(\.modelContext) private var context
    @Query private var rates: [ExchangeRate]
    @State private var drafts: [String: String] = [:]

    var body: some View {
        Form {
            Section {
                ForEach(Currency.all.filter { $0.code != base }) { currency in
                    LabeledContent("1 \(currency.code)") {
                        HStack {
                            TextField("Not set", text: Binding(
                                get: { drafts[currency.code] ?? rates.first { $0.code == currency.code }.map { "\($0.rate)" } ?? "" },
                                set: { text in
                                    drafts[currency.code] = text
                                    if let value = Money.parse(text), value > 0 { Store.setRate(currency.code, value, context) }
                                }))
                                .keyboardType(.decimalPad)
                                .multilineTextAlignment(.trailing)
                                .accessibilityLabel("1 \(currency.name) in \(base)")
                            Text(base).foregroundStyle(Theme.inkMuted)
                        }
                    }
                }
            } footer: {
                Text("Dusk does not fetch rates. Totals use the figures you enter here.")
            }
        }
        .scrollContentBackground(.hidden)
        .background(ScreenBackground())
        .navigationTitle("Exchange rates")
        .navigationBarTitleDisplayMode(.inline)
    }
}

struct CategoriesView: View {
    @Environment(\.modelContext) private var context
    @Query(sort: \SpendCategory.sortOrder) private var categories: [SpendCategory]
    @Query(sort: \TagItem.name) private var tags: [TagItem]
    @State private var draft = ""
    @State private var adding: Kind?

    private enum Kind: String { case expense = "New spending category", income = "New income category", tag = "New tag" }

    var body: some View {
        List {
            section("Spending", categories.filter { !$0.isIncome }, .expense)
            section("Income", categories.filter(\.isIncome), .income)
            Section("Tags") {
                ForEach(tags) { Text($0.name) }
                    .onDelete { offsets in offsets.map { tags[$0] }.forEach(context.delete) }
                Button("Add tag", systemImage: "plus") { adding = .tag }
            }
        }
        .scrollContentBackground(.hidden)
        .background(ScreenBackground())
        .navigationTitle("Categories and tags")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { EditButton() }
        .alert(adding?.rawValue ?? "", isPresented: Binding(get: { adding != nil }, set: { if !$0 { adding = nil } })) {
            TextField("Name", text: $draft)
            Button("Add", action: add)
            Button("Cancel", role: .cancel) { draft = "" }
        }
    }

    private func section(_ title: String, _ items: [SpendCategory], _ kind: Kind) -> some View {
        Section(title) {
            ForEach(items) { Label($0.name, systemImage: $0.symbol) }
                .onDelete { offsets in offsets.map { items[$0] }.forEach(context.delete) }
            Button("Add category", systemImage: "plus") { adding = kind }
        }
    }

    private func add() {
        var name = draft.trimmingCharacters(in: .whitespaces)
        draft = ""
        guard !name.isEmpty, let kind = adding else { return }
        if kind == .tag {
            name = name.replacingOccurrences(of: " ", with: "-").lowercased()
            if !name.hasPrefix("#") { name = "#" + name }
            if !tags.contains(where: { $0.name == name }) { context.insert(TagItem(name: name)) }
        } else if !categories.contains(where: { $0.name == name && $0.isIncome == (kind == .income) }) {
            context.insert(SpendCategory(name: name, symbol: "tag", tile: categories.count % 6 + 1,
                                         isIncome: kind == .income,
                                         sortOrder: (categories.map(\.sortOrder).max() ?? 0) + 1))
        }
    }
}
