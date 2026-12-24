import SwiftData
import SwiftUI

/// A rail of tag groups, and the chosen group's tags.
struct TagsView: View {
    @Environment(\.modelContext) private var context
    @Query(sort: \TagGroup.sortOrder) private var groups: [TagGroup]
    @Query(sort: \TagItem.name) private var tags: [TagItem]
    @State private var selectedID: UUID?
    @State private var draft = ""
    @State private var adding: Kind?
    @State private var doomedGroup: TagGroup?
    @State private var doomedTag: TagItem?

    private enum Kind {
        case group
        case tag(TagGroup?)
    }

    /// Stands in the rail for tags that have no group.
    private static let ungroupedID = UUID()

    private var ungrouped: [TagItem] { tags.filter { $0.group == nil } }

    private var items: [RailItem] {
        var items = groups.map { RailItem(id: $0.id, name: $0.name, tile: $0.tile) }
        if !ungrouped.isEmpty || groups.isEmpty {
            items.append(RailItem(id: Self.ungroupedID, name: "Ungrouped", tile: 5, symbol: "tray"))
        }
        return items
    }

    private var selected: UUID? {
        items.contains { $0.id == selectedID } ? selectedID : items.first?.id
    }

    private var group: TagGroup? { groups.first { $0.id == selected } }

    var body: some View {
        HStack(alignment: .top, spacing: Theme.Space.m) {
            IconRail(items: items, selected: selected, addLabel: "Add tag group",
                     select: { selectedID = $0 }, add: { adding = .group })
            pane
        }
        .padding(.horizontal, Theme.Space.screen)
        .padding(.vertical, Theme.Space.s)
        .background(ScreenBackground())
        .navigationTitle("Tags")
        .navigationBarTitleDisplayMode(.inline)
        .alert(alertTitle, isPresented: Binding(get: { adding != nil }, set: { if !$0 { adding = nil } })) {
            TextField("Name", text: $draft)
            Button("Add", action: add)
            Button("Cancel", role: .cancel) { draft = "" }
        }
        .alert("Delete \(doomedGroup?.name ?? "")?",
               isPresented: Binding(get: { doomedGroup != nil }, set: { if !$0 { doomedGroup = nil } }),
               presenting: doomedGroup) { item in
            Button("Delete", role: .destructive) { delete(item) }
            Button("Cancel", role: .cancel) {}
        } message: { _ in
            Text("Its tags are kept and become ungrouped.")
        }
        .alert("Delete \(doomedTag?.name ?? "")?",
               isPresented: Binding(get: { doomedTag != nil }, set: { if !$0 { doomedTag = nil } }),
               presenting: doomedTag) { item in
            Button("Delete", role: .destructive) { delete(item) }
            Button("Cancel", role: .cancel) {}
        } message: { _ in
            Text("Transactions that already have it keep it.")
        }
    }

    private var pane: some View {
        DetailPane {
            let group = group
            if let group {
                PaneHeader(title: group.name) { doomedGroup = group }
            } else {
                PaneHeader(title: "Ungrouped")
            }
            let shown = group.map { group in tags.filter { $0.group?.id == group.id } } ?? ungrouped
            if shown.isEmpty { PaneNote(text: "No tags yet.") }
            ForEach(shown) { row($0) }
            PaneAddButton(title: "Add tag") { adding = .tag(group) }
        }
    }

    private func row(_ tag: TagItem) -> some View {
        HStack(spacing: 0) {
            Text(tag.name).textRole(.bodyStrong).foregroundStyle(Theme.ink)
                .frame(maxWidth: .infinity, alignment: .leading)
            if !groups.isEmpty {
                Menu {
                    Picker("Group", selection: Binding(get: { tag.group?.id }, set: { move(tag, to: $0) })) {
                        ForEach(groups) { Text($0.name).tag(Optional($0.id)) }
                        Text("Ungrouped").tag(UUID?.none)
                    }
                } label: {
                    Image(systemName: "folder").foregroundStyle(Theme.inkMuted)
                        .frame(width: 44, height: 44)
                        .contentShape(.rect)
                }
                .accessibilityLabel("Move \(tag.name) to a group")
            }
            DeleteButton(name: tag.name) { doomedTag = tag }
        }
    }

    private var alertTitle: String {
        switch adding {
        case .group: "New tag group"
        case .tag(let group): group.map { "New tag in \($0.name)" } ?? "New tag"
        case nil: ""
        }
    }

    private func move(_ tag: TagItem, to id: UUID?) {
        tag.group = groups.first { $0.id == id }
        try? context.save()
    }

    private func delete(_ group: TagGroup) {
        for tag in group.tags ?? [] { tag.group = nil }
        context.delete(group)
        try? context.save()
    }

    private func delete(_ tag: TagItem) {
        context.delete(tag)
        try? context.save()
    }

    private func add() {
        var name = draft.trimmingCharacters(in: .whitespaces)
        draft = ""
        guard !name.isEmpty, let kind = adding else { return }
        switch kind {
        case .group:
            if let existing = groups.first(where: { $0.name == name }) {
                selectedID = existing.id
                return
            }
            let group = TagGroup(name: name, tile: groups.count % 6 + 1,
                                 sortOrder: (groups.map(\.sortOrder).max() ?? -1) + 1)
            context.insert(group)
            selectedID = group.id
        case .tag(let group):
            name = name.replacingOccurrences(of: " ", with: "-").lowercased()
            if !name.hasPrefix("#") { name = "#" + name }
            // Names are unique across groups, because transactions refer to tags by name.
            if let existing = tags.first(where: { $0.name == name }) {
                existing.group = group
            } else {
                let tag = TagItem(name: name)
                context.insert(tag)
                tag.group = group
            }
        }
        try? context.save()
    }
}
