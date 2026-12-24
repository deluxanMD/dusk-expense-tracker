import SwiftData
import SwiftUI

/// A rail of category icons, and the chosen category with its subcategories.
struct CategoriesView: View {
    @Environment(\.modelContext) private var context
    @Query(sort: \SpendCategory.sortOrder) private var categories: [SpendCategory]
    @Query private var bills: [Bill]
    @State private var segment = Segment.spending
    @State private var selectedID: UUID?
    @State private var draft = ""
    @State private var adding: Kind?
    @State private var doomed: SpendCategory?

    private enum Segment: String, CaseIterable {
        case spending = "Spending", income = "Income"
    }

    private enum Kind {
        case category
        case sub(SpendCategory)
    }

    private var roots: [SpendCategory] {
        categories.filter { $0.isIncome == (segment == .income) }.roots
    }

    private var selected: SpendCategory? {
        roots.first { $0.id == selectedID } ?? roots.first
    }

    var body: some View {
        VStack(spacing: Theme.Space.m) {
            Picker("Show", selection: $segment) {
                ForEach(Segment.allCases, id: \.self) { Text($0.rawValue) }
            }
            .pickerStyle(.segmented)

            HStack(alignment: .top, spacing: Theme.Space.m) {
                IconRail(items: roots.map { item in
                    // Categories you add have no symbol of their own.
                    RailItem(id: item.id, name: item.name, tile: item.tile,
                             symbol: item.symbol == "tag" ? nil : item.symbol)
                }, selected: selected?.id, addLabel: "Add category",
                select: { selectedID = $0 }, add: { adding = .category })
                detailPane
            }
        }
        .padding(.horizontal, Theme.Space.screen)
        .padding(.vertical, Theme.Space.s)
        .background(ScreenBackground())
        .navigationTitle("Categories")
        .navigationBarTitleDisplayMode(.inline)
        .alert(alertTitle, isPresented: Binding(get: { adding != nil }, set: { if !$0 { adding = nil } })) {
            TextField("Name", text: $draft)
            Button("Add", action: add)
            Button("Cancel", role: .cancel) { draft = "" }
        }
        .alert("Delete \(doomed?.name ?? "")?",
               isPresented: Binding(get: { doomed != nil }, set: { if !$0 { doomed = nil } }),
               presenting: doomed) { item in
            Button("Delete", role: .destructive) { delete(item) }
            Button("Cancel", role: .cancel) {}
        } message: { item in
            Text(item.parent.map { "Its transactions move to \($0.name)." }
                 ?? "Its subcategories go too. Transactions become uncategorised.")
        }
    }

    private var detailPane: some View {
        DetailPane {
            if let category = selected {
                PaneHeader(title: category.name) { doomed = category }
                let children = categories.children(of: category)
                if children.isEmpty { PaneNote(text: "No subcategories yet.") }
                ForEach(children) { child in
                    HStack(spacing: Theme.Space.s) {
                        Text(child.name).textRole(.bodyStrong).foregroundStyle(Theme.ink)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        DeleteButton(name: child.name) { doomed = child }
                    }
                }
                PaneAddButton(title: "Add subcategory") { adding = .sub(category) }
            } else {
                PaneNote(text: "No categories yet.")
            }
        }
    }

    // MARK: Changes

    private var alertTitle: String {
        switch adding {
        case .category: segment == .income ? "New income category" : "New spending category"
        case .sub(let parent): "New subcategory in \(parent.name)"
        case nil: ""
        }
    }

    /// A deleted subcategory hands its transactions and bills to its parent.
    private func delete(_ item: SpendCategory) {
        if let parent = item.parent {
            for txn in item.txns ?? [] { txn.category = parent }
            for bill in bills where bill.categoryID == item.id.uuidString { bill.categoryID = parent.id.uuidString }
        }
        context.delete(item)
        try? context.save()
    }

    private func add() {
        // "›" and ">" separate a category from its subcategory.
        let name = draft.replacingOccurrences(of: ">", with: "").replacingOccurrences(of: "›", with: "")
            .trimmingCharacters(in: .whitespaces)
        draft = ""
        guard !name.isEmpty, let kind = adding else { return }
        let order = (categories.map(\.sortOrder).max() ?? 0) + 1
        switch kind {
        case .category:
            let isIncome = segment == .income
            guard roots.named(name) == nil else { return }
            let category = SpendCategory(name: name, symbol: "tag", tile: categories.roots.count % 6 + 1,
                                         isIncome: isIncome, sortOrder: order)
            context.insert(category)
            selectedID = category.id
        case .sub(let parent):
            guard categories.named(name, under: parent) == nil else { return }
            let child = SpendCategory(name: name, symbol: parent.symbol, tile: parent.tile,
                                      isIncome: parent.isIncome, sortOrder: order)
            context.insert(child)
            child.parent = parent
        }
        try? context.save()
    }
}
