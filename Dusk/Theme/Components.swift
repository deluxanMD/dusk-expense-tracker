import SwiftUI

/// Screen base with the three soft glows that the glass refracts.
struct ScreenBackground: View {
    var body: some View {
        GeometryReader { proxy in
            let w = proxy.size.width, h = proxy.size.height, k = w / 390
            ZStack {
                Theme.background
                glow(Theme.glowCoral, rx: 360 * k, ry: 300 * k).position(x: w * 1.05, y: -h * 0.04)
                glow(Theme.glowPlum, rx: 330 * k, ry: 320 * k).position(x: -w * 0.15, y: h * 0.30)
                glow(Theme.glowPeach, rx: 380 * k, ry: 340 * k).position(x: w * 0.90, y: h * 0.82)
            }
        }
        .ignoresSafeArea()
        .accessibilityHidden(true)
    }

    private func glow(_ color: Color, rx: CGFloat, ry: CGFloat) -> some View {
        EllipticalGradient(colors: [color, color.opacity(0)], center: .center,
                           startRadiusFraction: 0, endRadiusFraction: 0.35)
            .frame(width: rx * 2, height: ry * 2)
    }
}

struct CardSurface: ViewModifier {
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous)
        let opaque = reduceTransparency || contrast == .increased
        content
            .background(opaque ? Theme.surfaceSolid : Theme.surfaceCard, in: shape)
            .overlay(shape.strokeBorder(contrast == .increased ? Theme.inkMuted : Theme.glassRim, lineWidth: 1))
            .background(shape.fill(.clear).shadow(color: Theme.cardShadow, radius: 14, y: 10))
    }
}

/// Content card. Do not nest.
struct Card<Content: View>: View {
    var spacing: CGFloat = 10
    var isList = false
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: isList ? 0 : spacing) { content }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, Theme.Space.l)
            .padding(.vertical, isList ? Theme.Space.xs : 14)
            .modifier(CardSurface())
    }
}

/// A card of rows divided by hairlines.
struct ListCard<Data: RandomAccessCollection, Row: View>: View where Data.Element: Identifiable {
    let data: Data
    @ViewBuilder let row: (Data.Element) -> Row

    var body: some View {
        Card(isList: true) {
            ForEach(data) { element in
                if element.id != data.first?.id { Hairline() }
                row(element)
            }
        }
    }
}

struct Hairline: View {
    var body: some View { Theme.track.frame(height: 1) }
}

/// Side by side normally; stacked at accessibility text sizes.
struct AdaptiveStack<Content: View>: View {
    var alignment: VerticalAlignment = .center
    var spacing: CGFloat = Theme.Space.m
    @ViewBuilder var content: Content
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
            : AnyLayout(HStackLayout(alignment: alignment, spacing: spacing))
        layout { content }
    }
}

struct IconTile: View {
    let symbol: String
    let tile: Int
    var text: String? = nil
    @ScaledMetric private var scaled: CGFloat = 40
    // The tile is decoration; let it grow only a little.
    private var side: CGFloat { min(scaled, 48) }

    var body: some View {
        Group {
            if let text {
                Text(text).font(.system(size: side * 0.36, weight: .bold, design: .rounded))
            } else {
                Image(systemName: symbol).font(.system(size: side * 0.45, weight: .medium))
            }
        }
        .foregroundStyle(.white)
        .frame(width: side, height: side)
        .background(Theme.tile(tile), in: RoundedRectangle(cornerRadius: side * 0.35, style: .continuous))
        .accessibilityHidden(true)
    }
}

/// Icon tile, title and subtitle, trailing content.
struct IconRow<Trailing: View>: View {
    let symbol: String
    let tile: Int
    var tileText: String? = nil
    let title: String
    var subtitle: String? = nil
    var minHeight: CGFloat = 58
    @ViewBuilder var trailing: Trailing

    var body: some View {
        HStack(spacing: Theme.Space.m) {
            IconTile(symbol: symbol, tile: tile, text: tileText)
            AdaptiveStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).textRole(.bodyStrong).foregroundStyle(Theme.ink)
                    if let subtitle { Text(subtitle).textRole(.caption).foregroundStyle(Theme.inkMuted) }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                trailing
            }
        }
        .frame(minHeight: minHeight)
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
    }
}

struct FieldRow<Trailing: View>: View {
    let title: String
    var minHeight: CGFloat = 48
    @ViewBuilder var trailing: Trailing
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        AdaptiveStack {
            Text(title).textRole(.bodyStrong).foregroundStyle(Theme.ink)
            if !typeSize.isAccessibilitySize { Spacer(minLength: 0) }
            trailing
        }
        .frame(maxWidth: .infinity, minHeight: minHeight, alignment: .leading)
        .contentShape(.rect)
    }
}

struct SectionHeader: View {
    let title: String
    var body: some View {
        Text(title)
            .textRole(.headline)
            .foregroundStyle(Theme.ink)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.top, Theme.Space.xs)
            .padding(.horizontal, 2)
            .accessibilityAddTraits(.isHeader)
    }
}

struct Tag: View {
    let text: String
    var body: some View {
        Text(text)
            .textRole(.tag)
            .foregroundStyle(Theme.accent)
            .padding(.horizontal, 9)
            .padding(.vertical, 3)
            .background(Theme.pill, in: RoundedRectangle(cornerRadius: Theme.Radius.tag))
    }
}

struct Chip: View {
    let title: String
    let isOn: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .textRole(.body, size: 13, weight: .semibold)
                .foregroundStyle(isOn ? .white : Theme.ink)
                .padding(.horizontal, 14)
                .frame(minHeight: 38)
                .background { if isOn { Capsule().fill(Theme.primaryGradient) } }
                .glassEffect(isOn ? .clear.interactive() : .regular.interactive(), in: .capsule)
                .frame(minHeight: 44)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

/// Wrapping row layout for chips and tags.
struct FlowLayout: Layout {
    var spacing: CGFloat = 8
    var lineSpacing: CGFloat = 2
    var centered = false

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let rows = rows(width: proposal.width ?? .infinity, subviews: subviews)
        let height = rows.map(\.height).reduce(0, +) + lineSpacing * CGFloat(max(rows.count - 1, 0))
        return CGSize(width: proposal.width ?? (rows.map(\.width).max() ?? 0), height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = bounds.minY
        for row in rows(width: bounds.width, subviews: subviews) {
            var x = bounds.minX + (centered ? (bounds.width - row.width) / 2 : 0)
            for index in row.indices {
                let size = subviews[index].sizeThatFits(.unspecified)
                subviews[index].place(at: CGPoint(x: x, y: y + (row.height - size.height) / 2),
                                      proposal: ProposedViewSize(size))
                x += size.width + spacing
            }
            y += row.height + lineSpacing
        }
    }

    private struct Line { var indices: [Int] = []; var width: CGFloat = 0; var height: CGFloat = 0 }

    private func rows(width: CGFloat, subviews: Subviews) -> [Line] {
        var lines: [Line] = []
        var line = Line()
        for index in subviews.indices {
            let size = subviews[index].sizeThatFits(.unspecified)
            if !line.indices.isEmpty, line.width + spacing + size.width > width {
                lines.append(line)
                line = Line()
            }
            line.width += (line.indices.isEmpty ? 0 : spacing) + size.width
            line.height = max(line.height, size.height)
            line.indices.append(index)
        }
        if !line.indices.isEmpty { lines.append(line) }
        return lines
    }
}

struct PrimaryButton: View {
    let title: String
    let action: () -> Void
    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        Button(action: action) {
            Text(title)
                .textRole(.bodyStrong, size: 17, weight: .bold)
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity, minHeight: 54)
                .background(Theme.primaryGradient, in: Capsule())
                .glassEffect(.clear.interactive(), in: .capsule)
                .contentShape(.capsule)
        }
        .buttonStyle(.plain)
        .opacity(isEnabled ? 1 : 0.5)
    }
}

extension View {
    /// Pins one primary action above the home indicator.
    func bottomAction<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        safeAreaBar(edge: .bottom) {
            VStack(spacing: Theme.Space.xs) { content() }
                .padding(.horizontal, Theme.Space.screen)
                .padding(.bottom, Theme.Space.s)
        }
    }
}

/// Standard scrolling screen: glows behind, 18pt margins, 12pt between cards.
struct ScreenScroll<Content: View>: View {
    var spacing: CGFloat = Theme.Space.m
    @ViewBuilder var content: Content

    var body: some View {
        ScrollView {
            VStack(spacing: spacing) { content }
                .padding(.horizontal, Theme.Space.screen)
                .padding(.vertical, Theme.Space.s)
        }
        .scrollDismissesKeyboard(.interactively)
        .background(ScreenBackground())
    }
}

/// Linear budget gauge with a dashed alert marker.
struct BudgetGaugeStyle: GaugeStyle {
    var over = false
    func makeBody(configuration: Configuration) -> some View {
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                Capsule().fill(Theme.track)
                Theme.budgetGradient
                    .overlay { if over { Theme.overLimit } }
                    .mask(alignment: .leading) {
                        Capsule().frame(width: proxy.size.width * min(max(configuration.value, 0), 1))
                    }
                Path { path in
                    path.move(to: CGPoint(x: proxy.size.width * 0.8, y: -4))
                    path.addLine(to: CGPoint(x: proxy.size.width * 0.8, y: 14))
                }
                .stroke(Theme.ink, style: StrokeStyle(lineWidth: 1.5, dash: [3, 2]))
            }
        }
        .frame(height: 10)
        .padding(.vertical, 4)
    }
}

struct RingGaugeStyle: GaugeStyle {
    var side: CGFloat
    var lineWidth: CGFloat
    var fontSize: CGFloat

    func makeBody(configuration: Configuration) -> some View {
        ZStack {
            Circle().stroke(Theme.track, lineWidth: lineWidth)
            Circle()
                .trim(from: 0, to: min(max(configuration.value, 0), 1))
                .stroke(Theme.ringGradient, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(.degrees(-90))
            configuration.currentValueLabel
                .font(.system(size: fontSize, weight: .heavy, design: .rounded))
                .foregroundStyle(Theme.ink)
        }
        .padding(lineWidth / 2)
        .frame(width: side, height: side)
    }
}
