import AppKit
import SwiftUI
import TrueSightCore

/// A colour resolved to sRGB components, so contrast can be computed from the token values
/// themselves instead of from a copy of the hex numbers.
public struct TrueSightSRGB: Sendable, Equatable, Hashable {
    public let red: Double
    public let green: Double
    public let blue: Double
    public let alpha: Double

    public init(red: Double, green: Double, blue: Double, alpha: Double = 1) {
        self.red = red
        self.green = green
        self.blue = blue
        self.alpha = alpha
    }

    /// Resolves a SwiftUI colour to sRGB. Returns nil when the colour cannot be converted,
    /// which keeps a platform conversion failure out of the contrast maths.
    public init?(_ color: Color) {
        guard let resolved = NSColor(color).usingColorSpace(.sRGB) else { return nil }
        self.init(
            red: Double(resolved.redComponent),
            green: Double(resolved.greenComponent),
            blue: Double(resolved.blueComponent),
            alpha: Double(resolved.alphaComponent)
        )
    }

    /// Source-over compositing of this colour onto an opaque background.
    public func composited(over background: TrueSightSRGB) -> TrueSightSRGB {
        TrueSightSRGB(
            red: red * alpha + background.red * (1 - alpha),
            green: green * alpha + background.green * (1 - alpha),
            blue: blue * alpha + background.blue * (1 - alpha),
            alpha: 1
        )
    }

    /// WCAG 2.x relative luminance.
    public var relativeLuminance: Double {
        0.2126 * Self.linear(red) + 0.7152 * Self.linear(green) + 0.0722 * Self.linear(blue)
    }

    /// WCAG 2.x contrast ratio, from 1:1 to 21:1.
    public func contrastRatio(with other: TrueSightSRGB) -> Double {
        let first = relativeLuminance
        let second = other.relativeLuminance
        let lighter = max(first, second)
        let darker = min(first, second)
        return (lighter + 0.05) / (darker + 0.05)
    }

    private static func linear(_ component: Double) -> Double {
        let clamped = min(max(component, 0), 1)
        return clamped <= 0.04045 ? clamped / 12.92 : pow((clamped + 0.055) / 1.055, 2.4)
    }
}

/// One foreground and background pair the design system promises a minimum contrast for.
public struct TrueSightContrastPair: Sendable {
    public enum Kind: String, Sendable, CaseIterable {
        /// Text the user reads, which must reach 4.5:1.
        case text
        /// A status or provider graphic, which must reach 3:1.
        case graphic
    }

    public let name: String
    public let foreground: Color
    public let background: Color
    public let kind: Kind

    public init(name: String, foreground: Color, background: Color, kind: Kind) {
        self.name = name
        self.foreground = foreground
        self.background = background
        self.kind = kind
    }

    public var minimumRatio: Double {
        kind == .text ? TrueSightContrastStandard.textMinimum : TrueSightContrastStandard.graphicMinimum
    }

    /// The computed ratio, or nil when either colour does not resolve on this platform.
    public var ratio: Double? {
        guard let surface = TrueSightSRGB(background), let ink = TrueSightSRGB(foreground) else { return nil }
        return ink.composited(over: surface).contrastRatio(with: surface)
    }

    public var passes: Bool {
        guard let ratio else { return false }
        return ratio >= minimumRatio
    }
}

public enum TrueSightContrastStandard {
    /// The accessibility floor for every text token.
    public static let textMinimum = 4.5
    /// The accessibility floor for every status and provider graphic.
    public static let graphicMinimum = 3.0
}

/// The colour pairs True Sight ships against. Every pair is checked in the test suite.
public enum TrueSightContrastPairs {
    public static var all: [TrueSightContrastPair] {
        textPairs + lightTextPairs + graphicPairs
    }

    static var textPairs: [TrueSightContrastPair] {
        let inks: [(String, Color)] = [
            ("primary text", TrueSightInk.primary()),
            ("secondary text", TrueSightInk.secondary(.standard)),
            ("secondary text, increased contrast", TrueSightInk.secondary(.increased)),
            ("tertiary text", TrueSightInk.tertiary(.standard)),
            ("tertiary text, increased contrast", TrueSightInk.tertiary(.increased)),
            ("caution status text", TrueSightColors.caution),
            ("alert status text", TrueSightColors.alert),
        ]
        return onBothSurfaces(inks, kind: .text)
    }

    static var lightTextPairs: [TrueSightContrastPair] {
        let inks: [(String, Color)] = [
            ("light primary text", TrueSightInk.primary(for: .light)),
            ("light secondary text", TrueSightInk.secondary(for: .light, contrast: .standard)),
            ("light secondary text, increased contrast", TrueSightInk.secondary(for: .light, contrast: .increased)),
            ("light tertiary text", TrueSightInk.tertiary(for: .light, contrast: .standard)),
            ("light tertiary text, increased contrast", TrueSightInk.tertiary(for: .light, contrast: .increased)),
            ("light caution status text", TrueSightColors.caution(for: .light)),
            ("light alert status text", TrueSightColors.alert(for: .light)),
        ]
        return onBothSurfaces(inks, scheme: .light, kind: .text)
    }

    static var graphicPairs: [TrueSightContrastPair] {
        let darkHues: [(String, Color)] = [
            ("lime provider dot", TrueSightColors.lime(for: .dark)),
            ("green provider dot", TrueSightColors.green(for: .dark)),
            ("emerald provider dot", TrueSightColors.emerald(for: .dark)),
            ("cobalt provider dot", TrueSightColors.cobalt(for: .dark)),
            ("magenta provider dot", TrueSightColors.magenta(for: .dark)),
            ("violet provider dot", TrueSightColors.violet(for: .dark)),
            ("caution status graphic", TrueSightColors.caution(for: .dark)),
            ("alert status graphic", TrueSightColors.alert(for: .dark)),
        ]
        let lightHues: [(String, Color)] = [
            ("light lime provider dot", TrueSightColors.lime(for: .light)),
            ("light green provider dot", TrueSightColors.green(for: .light)),
            ("light emerald provider dot", TrueSightColors.emerald(for: .light)),
            ("light cobalt provider dot", TrueSightColors.cobalt(for: .light)),
            ("light magenta provider dot", TrueSightColors.magenta(for: .light)),
            ("light violet provider dot", TrueSightColors.violet(for: .light)),
            ("light caution status graphic", TrueSightColors.caution(for: .light)),
            ("light alert status graphic", TrueSightColors.alert(for: .light)),
        ]
        return onBothSurfaces(darkHues, scheme: .dark, kind: .graphic)
            + onBothSurfaces(lightHues, scheme: .light, kind: .graphic)
            + [
                TrueSightContrastPair(
                    name: "increased contrast hairline on card",
                    foreground: TrueSightColors.hairlineIncreasedContrast,
                    background: TrueSightColors.card,
                    kind: .graphic
                )
            ]
    }

    private static func onBothSurfaces(
        _ colors: [(String, Color)],
        scheme: ColorScheme = .dark,
        kind: TrueSightContrastPair.Kind
    ) -> [TrueSightContrastPair] {
        let card = TrueSightColors.card(for: scheme)
        let tile = TrueSightColors.tile(for: scheme)
        return colors.flatMap { name, color in
            [
                TrueSightContrastPair(
                    name: "\(name) on card",
                    foreground: color,
                    background: card,
                    kind: kind
                ),
                TrueSightContrastPair(
                    name: "\(name) on tile",
                    foreground: color,
                    background: tile,
                    kind: kind
                ),
            ]
        }
    }
}
