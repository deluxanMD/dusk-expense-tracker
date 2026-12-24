import SwiftUI

/// Shared parts of the two-pane lists: an icon rail on the left, details on the right.
struct RailItem: Identifiable {
    let id: UUID
    let name: String
    let tile: Int
    /// Nil shows the name's initial.
    var symbol: String? = nil
}

struct IconRail: View {
    let items: [RailItem]
    let selected: UUID?
    let addLabel: String
    let select: (UUID) -> Void
    let add: () -> Void

    var body: some View {
        ScrollView {
            VStack(spacing: Theme.Space.s) {
                ForEach(items) { item in
                    let isOn = item.id == selected
                    Button { select(item.id) } label: {
                        IconTile(symbol: item.symbol ?? "", tile: item.tile,
                                 text: item.symbol == nil ? String(item.name.prefix(1)).uppercased() : nil)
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
                Button(action: add) {
                    Image(systemName: "plus").font(.title3).foregroundStyle(Theme.accent)
                        .frame(width: 44, height: 44)
                        .background(Theme.surfaceCard, in: Circle())
                        .contentShape(.circle)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(addLabel)
            }
        }
        .scrollIndicators(.hidden)
        .frame(width: 56)
    }
}

struct DetailPane<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.Space.xs) { content }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, Theme.Space.l)
                .padding(.vertical, Theme.Space.m)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .modifier(CardSurface())
    }
}

/// The chosen parent's name at the top of the pane.
struct PaneHeader: View {
    let title: String
    var delete: (() -> Void)? = nil

    var body: some View {
        HStack(spacing: Theme.Space.s) {
            Text(title).textRole(.titleInline).foregroundStyle(Theme.ink)
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                .accessibilityAddTraits(.isHeader)
            if let delete { DeleteButton(name: title, action: delete) }
        }
        Hairline()
    }
}

struct DeleteButton: View {
    let name: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: "trash").foregroundStyle(Theme.inkMuted)
                .frame(width: 44, height: 44)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Delete \(name)")
    }
}

struct PaneAddButton: View {
    let title: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Label(title, systemImage: "plus")
                .textRole(.bodyStrong).foregroundStyle(Theme.accent)
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
    }
}

struct PaneNote: View {
    let text: String

    var body: some View {
        Text(text).textRole(.caption).foregroundStyle(Theme.inkMuted).frame(minHeight: 44)
    }
}
