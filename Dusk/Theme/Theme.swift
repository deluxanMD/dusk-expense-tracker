import SwiftUI
import UIKit

extension Color {
    init(hex: UInt32, opacity: Double = 1) {
        self.init(.sRGB,
                  red: Double((hex >> 16) & 0xFF) / 255,
                  green: Double((hex >> 8) & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255,
                  opacity: opacity)
    }

    init(light: UInt32, _ lightAlpha: Double = 1, dark: UInt32, _ darkAlpha: Double = 1) {
        self.init(uiColor: UIColor { traits in
            traits.userInterfaceStyle == .dark
                ? UIColor(Color(hex: dark, opacity: darkAlpha))
                : UIColor(Color(hex: light, opacity: lightAlpha))
        })
    }
}

/// Colour, spacing and radius tokens. See CLAUDE.md.
enum Theme {
    static let background = Color(light: 0xFFF5F1, dark: 0x140919)
    static let glowCoral = Color(light: 0xFF8064, 0.55, dark: 0xE0465A, 0.42)
    static let glowPlum = Color(light: 0xA846AA, 0.34, dark: 0x8030A0, 0.5)
    static let glowPeach = Color(light: 0xFFBC78, 0.45, dark: 0xBE5046, 0.28)
    static let surfaceCard = Color(light: 0xFFFFFF, 0.72, dark: 0x30183A, 0.66)
    static let surfaceSolid = Color(light: 0xFFFBFA, dark: 0x281430)
    static let glassRim = Color(light: 0xFFFFFF, 0.8, dark: 0xFFFFFF, 0.14)
    static let cardShadow = Color(light: 0x6E2470, 0.12, dark: 0x000000, 0.45)
    static let ink = Color(light: 0x2A1230, dark: 0xFFF1F4)
    static let inkMuted = Color(light: 0x654D6B, dark: 0xCDB6D3)
    static let accent = Color(light: 0x9E1F63, dark: 0xFF9E8E)
    static let income = Color(light: 0x0C6B40, dark: 0x5BE3A1)
    static let expense = Color(light: 0xB41830, dark: 0xFF8E9A)

    /// Green above zero, red below, ink at zero.
    static func signed(_ value: Decimal) -> Color {
        value > 0 ? income : value < 0 ? expense : ink
    }
    static let track = Color(light: 0x6E2470, 0.12, dark: 0xFFFFFF, 0.13)
    static let pill = Color(light: 0xC9306E, 0.13, dark: 0xFF9E8E, 0.18)
    static let primaryStart = Color(hex: 0xC42C55)
    static let primaryEnd = Color(hex: 0x6E2470)
    static let switchTint = Color(hex: 0xC4336B)
    static let overLimit = Color(hex: 0xC81E3A)
    static let paceLine = Color(hex: 0xD93A6A)

    static let primaryGradient = LinearGradient(
        colors: [primaryStart, primaryEnd], startPoint: .leading, endPoint: .bottomTrailing)
    static let heroGradient = LinearGradient(
        stops: [.init(color: Color(hex: 0xC9364F), location: 0),
                .init(color: Color(hex: 0x8E2870), location: 0.55),
                .init(color: Color(hex: 0x48195E), location: 1)],
        startPoint: .topLeading, endPoint: .bottomTrailing)
    static let budgetGradient = LinearGradient(
        stops: [.init(color: Color(hex: 0xFF8A62), location: 0),
                .init(color: Color(hex: 0xD93A6A), location: 0.6),
                .init(color: Color(hex: 0x8A2E8C), location: 1)],
        startPoint: .leading, endPoint: .trailing)
    static let ringGradient = LinearGradient(
        colors: [Color(hex: 0xFF8A62), Color(hex: 0x9B2C86)], startPoint: .top, endPoint: .bottom)
    static let barGradient = LinearGradient(
        colors: [Color(hex: 0xFF8A62), Color(hex: 0xB02C74)], startPoint: .top, endPoint: .bottom)
    static let areaGradient = fade(paceLine)

    /// A colour fading to clear, for the area under a line.
    static func fade(_ color: Color) -> LinearGradient {
        LinearGradient(colors: [color.opacity(0.45), color.opacity(0)], startPoint: .top, endPoint: .bottom)
    }

    static let chart: [Color] = [0xE2556A, 0x8E3A9E, 0xF08A4B, 0xE0699A, 0x6D66C9, 0x2A9D92].map { Color(hex: $0) }

    private static let tiles: [(UInt32, UInt32)] = [
        (0xF4735E, 0xD13B55), (0x9B4BB5, 0x5E2377), (0xE0618F, 0xA82566),
        (0xE88A45, 0xB45314), (0x6D6AD6, 0x423A9E), (0x2FA49A, 0x14665F),
    ]
    /// Icon tile gradient, 1...6.
    static func tile(_ index: Int) -> LinearGradient {
        let pair = tiles[(max(index, 1) - 1) % tiles.count]
        return LinearGradient(colors: [Color(hex: pair.0), Color(hex: pair.1)],
                              startPoint: .topLeading, endPoint: .bottomTrailing)
    }

    enum Space {
        static let xs: CGFloat = 4, s: CGFloat = 8, m: CGFloat = 12, l: CGFloat = 16
        static let screen: CGFloat = 18, xl: CGFloat = 24
    }
    enum Radius {
        static let tag: CGFloat = 10, icon: CGFloat = 14, card: CGFloat = 26, hero: CGFloat = 30
    }
}
