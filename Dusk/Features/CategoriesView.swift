import SwiftData
import SwiftUI

/// Two panes: a rail of category icons, and the chosen category with its subcategories.
struct CategoriesView: View {
    @Environment(\.modelContext) private var context
    @Query(sort: \SpendCategory.sortOrder) private var categories: [SpendCategory]
    @Query(sort: \TagItem.name) private var tags: [TagItem]
    @Query private var bills: [Bill]
    @State private var segment = Segment.spending
    @State private var selectedID: UUID?
    @State private var draft = ""
    @State private var adding: Kind?
    @State private var doomed: SpendCategory?

    private enum Segment: String, CaseIterable {
        case spending = "Spending", income = "Income", tags = "Tags"
    }

    private enum Kind {
        case category, tag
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

            if segment == .tags {
                tagPane
            } else {
                HStack(alignment: .top, spacing: Theme.Space.m) {
                    rail
                    detailPane
                }
            }
        }
        .padding(.horizontal, Theme.Space.screen)
        .padding(.vertical, Theme.Space.s)
        .background(ScreenBackground())
        .navigationTitle("Categories and tags")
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

    // MARK: Rail

    private var rail: some View {
        ScrollView {
            VStack(spacing: Theme.Space.s) {
                ForEach(roots) { item in
                    let isOn = item.id == selected?.id
                    Button { selectedID = item.id } label: {
                        icon(item)
                            .opacity(isOn ? 1 : 0.55)
                            .padding(4)
                            .overlay {
                                if isOn {
                                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                                        .strokeBorder(Theme.accent, lineWidth: 2)
                                }
                            }
                            .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(item.name)
                    .accessibilityAddTraits(isOn ? .isSelected : [])
                }
                Button { adding = .category } label: {
                    Image(systemName: "plus").font(.title3).foregroundStyle(Theme.accent)
                        .frame(width: 44, height: 44)
                        .background(Theme.surfaceCard, in: Circle())
                        .contentShape(.circle)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Add category")
            }
        }
        .scrollIndicators(.hidden)
        .frame(width: 56)
    }

    /// Categories you add have no symbol of their own, so show their initial.
    private func icon(_ item: SpendCategory) -> some View {
        IconTile(symbol: item.symbol, tile: item.tile,
                 text: item.symbol == "tag" ? String(item.name.prefix(1)).uppercased() : nil)
    }

    // MARK: Panes

    private var detailPane: some View {
        pane {
            if let category = selected {
                HStack(spacing: Theme.Space.s) {
                    Text(category.name).textRole(.titleInline).foregroundStyle(Theme.ink)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .accessibilityAddTraits(.isHeader)
                    deleteButton(category.name) { doomed = category }
                }
                Hairline()
                let children = categories.children(of: category)
                if children.isEmpty {
                    Text("No subcategories yet.").textRole(.caption).foregroundStyle(Theme.inkMuted)
                        .frame(minHeight: 44)
                }
                ForEach(children) { child in
                    row(child.name) { doomed = child }
                }
                addButton("Add subcategory") { adding = .sub(category) }
            } else {
                Text("No categories yet.").textRole(.caption).foregroundStyle(Theme.inkMuted)
                    .frame(minHeight: 44)
            }
        }
    }

    private var tagPane: some View {
        pane {
            ForEach(tags) { tag in
                row(tag.name) { context.delete(tag) }
            }
            addButton("Add tag") { adding = .tag }
        }
    }

    private func pane<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.Space.xs) { content() }
                .padding(.horizontal, Theme.Space.l)
                .padding(.vertical, Theme.Space.m)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .modifier(CardSurface())
    }

    private func row(_ name: String, delete: @escaping () -> Void) -> some View {
        HStack(spacing: Theme.Space.s) {
            Text(name).textRole(.bodyStrong).foregroundStyle(Theme.ink)
                .frame(maxWidth: .infinity, alignment: .leading)
            deleteButton(name, action: delete)
        }
    }

    private func deleteButton(_ name: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: "trash").foregroundStyle(Theme.inkMuted)
                .frame(width: 44, height: 44)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Delete \(name)")
    }

    private func addButton(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: "plus")
                .textRole(.bodyStrong).foregroundStyle(Theme.accent)
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
    }

    // MARK: Changes

    private var alertTitle: String {
        switch adding {
        case .category: segment == .income ? "New income category" : "New spending category"
        case .tag: "New tag"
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
        var name = draft.replacingOccurrences(of: ">", with: "").replacingOccurrences(of: "›", with: "")
            .trimmingCharacters(in: .whitespaces)
        draft = ""
        guard !name.isEmpty, let kind = adding else { return }
        let order = (categories.map(\.sortOrder).max() ?? 0) + 1
        switch kind {
        case .tag:
            name = name.replacingOccurrences(of: " ", with: "-").lowercased()
            if !name.hasPrefix("#") { name = "#" + name }
            if !tags.contains(where: { $0.name == name }) { context.insert(TagItem(name: name)) }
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
