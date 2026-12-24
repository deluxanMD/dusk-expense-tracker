import SwiftData
import SwiftUI

struct GoalsView: View {
    @Query(sort: \Goal.createdAt) private var goals: [Goal]
    @Environment(\.baseCurrency) private var base
    @State private var editing: Goal?
    @State private var adding = false

    var body: some View {
        ScreenScroll {
            if goals.isEmpty {
                ContentUnavailableView("No goals yet", systemImage: "target",
                                       description: Text("Set something to save towards."))
            }
            ForEach(goals) { goal in
                Button { editing = goal } label: { card(goal) }.buttonStyle(.plain)
            }
        }
        .navigationTitle("Savings goals")
        .navigationBarTitleDisplayMode(.inline)
        .toolbarVisibility(.hidden, for: .tabBar)
        .bottomAction { PrimaryButton(title: "New goal") { adding = true } }
        .sheet(isPresented: $adding) { GoalFormView() }
        .sheet(item: $editing) { GoalFormView(goal: $0) }
    }

    private func card(_ goal: Goal) -> some View {
        let fraction = goal.target > 0 ? (goal.saved / goal.target).double : 0
        let own = goal.currencyCode != base
        func figure(_ value: Decimal) -> String {
            own ? Currency.named(goal.currencyCode).symbol + Money.digits(value) : Money.digits(value)
        }
        return Card {
            IconRow(symbol: goal.symbol, tile: goal.tile, title: goal.name, subtitle: forecast(goal), minHeight: 40) {}
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(alignment: .firstTextBaseline, spacing: 4) {
                        MoneyText(text: figure(goal.saved), size: 22)
                        Text("of \(figure(goal.target))\(own ? "" : " \(base)")")
                            .textRole(.caption).foregroundStyle(Theme.inkMuted)
                    }
                    if goal.monthly > 0 {
                        Text("Save \(figure(goal.monthly)) a month").textRole(.caption).foregroundStyle(Theme.inkMuted)
                    }
                }
                Spacer()
                Gauge(value: min(max(fraction, 0), 1)) { Text(goal.name) } currentValueLabel: {
                    Text("\(Int((fraction * 100).rounded()))%")
                }
                .gaugeStyle(RingGaugeStyle(side: 72, lineWidth: 9, fontSize: 14))
            }
        }
        .accessibilityElement(children: .combine)
    }

    private func forecast(_ goal: Goal) -> String {
        let left = goal.target - goal.saved
        if left <= 0 { return "Reached" }
        guard goal.monthly > 0 else { return "Set a monthly amount" }
        let months = Int((left / goal.monthly).double.rounded(.up))
        guard months <= 600, let date = Calendar.current.date(byAdding: .month, value: months, to: .now) else {
            return "More than 50 years away"
        }
        return "On track for \(date.formatted(.dateTime.month(.abbreviated).year()))"
    }
}

struct GoalFormView: View {
    var goal: Goal? = nil
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Environment(\.baseCurrency) private var base

    @State private var name = ""
    @State private var target = ""
    @State private var saved = ""
    @State private var monthly = ""
    @State private var code = ""
    @State private var loaded = false

    private var targetValue: Decimal? { Money.parse(target).flatMap { $0 > 0 ? $0 : nil } }
    private var valid: Bool { !name.trimmingCharacters(in: .whitespaces).isEmpty && targetValue != nil }

    var body: some View {
        NavigationStack {
            Form {
                TextField("Name", text: $name)
                Picker("Currency", selection: $code) {
                    ForEach(Currency.all) { Text($0.code).tag($0.code) }
                }
                LabeledContent("Target") { amountField($target) }
                LabeledContent("Saved so far") { amountField($saved) }
                LabeledContent("Each month") { amountField($monthly) }
                if let goal {
                    Button("Delete goal", role: .destructive) {
                        dismiss()
                        context.delete(goal)
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background(ScreenBackground())
            .navigationTitle(goal == nil ? "New goal" : "Edit goal")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Save", action: save).disabled(!valid) }
            }
            .onAppear(perform: load)
        }
    }

    private func amountField(_ text: Binding<String>) -> some View {
        TextField("0", text: text).keyboardType(.decimalPad).multilineTextAlignment(.trailing)
    }

    private func load() {
        guard !loaded else { return }
        loaded = true
        code = goal?.currencyCode ?? base
        guard let goal else { return }
        name = goal.name
        target = "\(goal.target)"
        saved = "\(goal.saved)"
        monthly = "\(goal.monthly)"
    }

    private func save() {
        guard valid, let targetValue else { return }
        let item = goal ?? Goal(name: name, target: targetValue, saved: 0, monthly: 0, currencyCode: code)
        if goal == nil { context.insert(item) }
        item.name = name.trimmingCharacters(in: .whitespaces)
        item.target = targetValue
        item.saved = Money.parse(saved) ?? 0
        item.monthly = Money.parse(monthly) ?? 0
        item.currencyCode = code
        try? context.save()
        dismiss()
    }
}
