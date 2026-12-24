import SwiftUI
import UIKit

/// SF Pro for text, SF Pro Rounded for titles and amounts. Sizes scale with Dynamic Type.
enum TextRole {
    case amountHero, titleLarge, titleInline, headline, amount, bodyStrong, body, caption, tag

    var size: CGFloat {
        switch self {
        case .amountHero: 38
        case .titleLarge: 30
        case .titleInline: 20
        case .headline: 18
        case .amount, .bodyStrong: 15
        case .body: 14
        case .caption: 12.5
        case .tag: 11.5
        }
    }
    var weight: Font.Weight {
        switch self {
        case .amountHero, .titleLarge, .titleInline: .heavy
        case .headline, .amount, .tag: .bold
        case .bodyStrong: .semibold
        case .body, .caption: .regular
        }
    }
    var rounded: Bool {
        switch self {
        case .amountHero, .titleLarge, .titleInline, .headline, .amount: true
        default: false
        }
    }
    var relativeTo: Font.TextStyle {
        switch self {
        case .amountHero, .titleLarge: .largeTitle
        case .titleInline: .title3
        case .headline: .headline
        case .amount, .bodyStrong: .subheadline
        case .body: .callout
        case .caption: .footnote
        case .tag: .caption2
        }
    }
}

private struct RoleFont: ViewModifier {
    @ScaledMetric private var size: CGFloat
    private let weight: Font.Weight
    private let rounded: Bool

    init(size: CGFloat, weight: Font.Weight, rounded: Bool, relativeTo: Font.TextStyle) {
        _size = ScaledMetric(wrappedValue: size, relativeTo: relativeTo)
        self.weight = weight
        self.rounded = rounded
    }

    func body(content: Content) -> some View {
        let font = Font.system(size: size, weight: weight, design: rounded ? .rounded : .default)
        content.font(rounded ? font.monospacedDigit() : font)
    }
}

extension View {
    func textRole(_ role: TextRole, size: CGFloat? = nil, weight: Font.Weight? = nil) -> some View {
        modifier(RoleFont(size: size ?? role.size, weight: weight ?? role.weight,
                          rounded: role.rounded, relativeTo: role.relativeTo))
    }
}

@MainActor
enum Appearance {
    /// Rounded navigation titles. Only fonts are set, so the bars keep system Liquid Glass.
    static func configure() {
        func font(_ size: CGFloat, _ style: UIFont.TextStyle) -> UIFont {
            let base = UIFont.systemFont(ofSize: size, weight: .heavy)
            let descriptor = base.fontDescriptor.withDesign(.rounded) ?? base.fontDescriptor
            return UIFontMetrics(forTextStyle: style).scaledFont(for: UIFont(descriptor: descriptor, size: size))
        }
        UINavigationBar.appearance().largeTitleTextAttributes = [.font: font(30, .largeTitle)]
        UINavigationBar.appearance().titleTextAttributes = [.font: font(20, .headline)]
    }
}
