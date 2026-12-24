import SwiftData
import SwiftUI

struct BudgetFormView: View {
    var budget: Budget? = nil
    var onDelete: () -> Void = {}

    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Environment(\.baseCurrency) private var base
    @Query(sort: \SpendCategory.sortOrder) private var categories: [SpendCategory]
    @Query(sort: \TagGroup.sortOrder) private var tagGroups: [TagGroup]
    @Query(sort: \TagItem.name) private var tags: [TagItem]
    @Query(sort: \Account.createdAt) private var accounts: [Account]

    @State private var name = ""
    @State private var limit = ""
    @State private var categoryIDs: Set<String> = []
    @State private var tagNames: Set<String> = []
    @State private var accountIDs: Set<String> = []
    @State private var matchAll = false
    @State private var isRange = false
    @State private var period = BudgetPeriod.monthly
    @State private var days = "10"
    @State private var start = Date.now
    @State private var end = Calendar.current.date(byAdding: .day, value: 10, to: .now) ?? .now
    @State private var rollover = false
    @State private var alert = true
    @State private var loaded = false
    @State private var confirmingDelete = false

    private var limitValue: Decimal? { Money.parse(limit).flatMap { $0 > 0 ? $0 : nil } }
    private var valid: Bool {
        !name.trimmingCharacters(in: .whitespaces).isEmpty && limitValue != nil
            && (period != .custom || isRange || (Int(days) ?? 0) > 0)
    }

    var body: some View {
        ScreenScroll {
            Card(isList: true) {
                FieldRow(title: "Name") {
                    TextField("Weekend life", text: $name).multilineTextAlignment(.trailing).textRole(.bodyStrong)
                        .accessibilityLabel("Name")
                }
                Hairline()
                FieldRow(title: "Limit (\(base))") {
                    TextField("40,000", text: $limit).multilineTextAlignment(.trailing).textRole(.amount)
                        .keyboardType(.decimalPad).accessibilityLabel("Limit")
                }
            }
            SectionHeader(title: "What counts")
            Card {
                caption("Categories, pick any number")
                FlowLayout {
                    ForEach(spending.roots) { item in
                        chip(item.name, item.id.uuidString, $categoryIDs)
                    }
                }
                if !narrower.isEmpty {
                    caption("Or only some subcategories")
                    FlowLayout { ForEach(narrower) { chip($0.fullName, $0.id.uuidString, $categoryIDs) } }
                }
                ForEach(tags.sections(tagGroups), id: \.title) { section in
                    caption(section.title)
                    FlowLayout { ForEach(section.tags) { chip($0.name, $0.name, $tagNames) } }
                }
                Hairline()
                FieldRow(title: "Accounts", minHeight: 44) {
                    Menu {
                        Button("All accounts") { accountIDs = [] }
                        ForEach(accounts.holdingMoney) { account in
                            Toggle(account.name, isOn: membership(account.id.uuidString, $accountIDs))
                        }
                    } label: {
                        Text(accountIDs.isEmpty ? "All accounts" : "\(accountIDs.count) selected").textRole(.body)
                    }
                }
                Picker("Match", selection: $matchAll) {
                    Text("Match any").tag(false)
                    Text("Match all").tag(true)
                }
                .pickerStyle(.segmented)
                caption(summary)
            }
            SectionHeader(title: "When")
            Card {
                Picker("Timing", selection: $isRange) {
                    Text("Repeats").tag(false)
                    Text("Date range").tag(true)
                }
                .pickerStyle(.segmented)
                if isRange {
                    DatePicker("From", selection: $start, displayedComponents: .date)
                    DatePicker("To", selection: $end, in: start..., displayedComponents: .date)
                } else {
                    FlowLayout {
                        ForEach(BudgetPeriod.repeating) { option in
                            Chip(title: option.title, isOn: period == option) { period = option }
                        }
                    }
                    if period == .custom {
                        FieldRow(title: "Every (days)") {
                            TextField("10", text: $days).multilineTextAlignment(.trailing).keyboardType(.numberPad)
                                .accessibilityLabel("Every, days")
                        }
                    }
                    DatePicker("Starts", selection: $start, displayedComponents: .date)
                }
            }
            Card(isList: true) {
                if !isRange {
                    toggle("Roll over what is left", $rollover)
                    Hairline()
                }
                toggle("Alert me at 80%", $alert)
            }
            if budget != nil {
                Button("Delete budget", role: .destructive) { confirmingDelete = true }.frame(minHeight: 44)
            }
        }
        .navigationTitle(budget == nil ? "New budget" : "Edit budget")
        .navigationBarTitleDisplayMode(.inline)
        .toolbarVisibility(.hidden, for: .tabBar)
        .bottomAction {
            PrimaryButton(title: budget == nil ? "Create budget" : "Save budget", action: save).disabled(!valid)
        }
        .onAppear(perform: load)
        .confirmationDialog("Delete this budget?", isPresented: $confirmingDelete, titleVisibility: .visible) {
            Button("Delete budget", role: .destructive, action: onDelete)
        }
    }

    private var spending: [SpendCategory] { categories.filter { !$0.isIncome } }

    /// Subcategories whose parent isn't already picked.
    private var narrower: [SpendCategory] {
        spending.tree.filter { item in
            item.parent.map { !categoryIDs.contains($0.id.uuidString) } ?? false
        }
    }

    /// A picked parent already covers its subcategories.
    private var chosenIDs: [String] {
        let covered = Set(spending.filter { item in
            item.parent.map { categoryIDs.contains($0.id.uuidString) } ?? false
        }.map(\.id.uuidString))
        return categoryIDs.filter { !covered.contains($0) }
    }

    private var summary: String {
        func count(_ n: Int, _ one: String, _ many: String) -> String { "\(n) \(n == 1 ? one : many)" }
        if categoryIDs.isEmpty && tagNames.isEmpty { return "Counts all spending." }
        return "Counts spending that matches \(matchAll ? "all" : "any") of \(count(chosenIDs.count, "category", "categories")) and \(count(tagNames.count, "tag", "tags"))."
    }

    private func caption(_ text: String) -> some View {
        Text(text).textRole(.caption).foregroundStyle(Theme.inkMuted)
    }

    private func toggle(_ title: String, _ value: Binding<Bool>) -> some View {
        Toggle(isOn: value) { Text(title).textRole(.bodyStrong).foregroundStyle(Theme.ink) }
            .tint(Theme.switchTint)
            .frame(minHeight: 48)
    }

    private func membership(_ id: String, _ set: Binding<Set<String>>) -> Binding<Bool> {
        Binding { set.wrappedValue.contains(id) } set: { on in
            if on { set.wrappedValue.insert(id) } else { set.wrappedValue.remove(id) }
        }
    }

    private func chip(_ title: String, _ id: String, _ set: Binding<Set<String>>) -> some View {
        let on = membership(id, set)
        return Chip(title: title, isOn: on.wrappedValue) { on.wrappedValue.toggle() }
    }

    private func load() {
        guard !loaded else { return }
        loaded = true
        guard let budget else { return }
        name = budget.name
        limit = "\(budget.limit)"
        categoryIDs = Set(budget.categoryIDs)
        tagNames = Set(budget.tagNames)
        accountIDs = Set(budget.accountIDs)
        matchAll = budget.matchAll
        isRange = budget.period == .range
        period = isRange ? .monthly : budget.period
        days = "\(budget.customDays)"
        start = budget.startDate
        end = budget.endDate ?? budget.startDate
        rollover = budget.rollover
        alert = budget.alertAt80
    }

    private func save() {
        guard valid, let limitValue else { return }
        let item = budget ?? Budget(name: name, limit: limitValue)
        if budget == nil { context.insert(item) }
        item.name = name.trimmingCharacters(in: .whitespaces)
        item.limit = limitValue
        item.categoryIDs = chosenIDs
        item.tagNames = tagNames.sorted()
        item.accountIDs = Array(accountIDs)
        item.matchAll = matchAll
        item.period = isRange ? .range : period
        item.customDays = Int(days) ?? 10
        item.startDate = start
        item.endDate = isRange ? max(end, start) : nil
        item.rollover = !isRange && rollover
        item.alertAt80 = alert
        item.lastAlertKey = nil
        try? context.save()
        Task {
            if alert, UserDefaults.standard.bool(forKey: SettingsKey.budgetAlerts) {
                await Notifications.checkBudgets(context)
            }
        }
        dismiss()
    }
}
