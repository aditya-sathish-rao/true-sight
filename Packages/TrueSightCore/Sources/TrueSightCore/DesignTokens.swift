import CoreText
import SwiftUI

public enum TrueSightColors {
    public static let card = Color(hex: 0x161617)
    public static let tile = Color(hex: 0x262627)
    public static let lime = Color(hex: 0xDFE301)
    public static let green = Color(hex: 0x03C37B)
    public static let emerald = Color(hex: 0x0D9674)
    public static let cobalt = Color(hex: 0x367AF6)
    public static let magenta = Color(hex: 0xFF79FB)
    public static let violet = Color(hex: 0xA86BD6)
    public static let alert = Color(hex: 0xFF7D6B)
    public static let danger = Color(hex: 0xE5484D)
    public static let caution = Color(hex: 0xFFAA4F)
    public static let hairline = Color.white.opacity(0.15)
    public static let hairlineIncreasedContrast = Color.white.opacity(0.35)

    public static func card(for scheme: ColorScheme) -> Color {
        switch scheme {
        case .light: Color(hex: 0xFFFFFF)
        case .dark: card
        @unknown default: card
        }
    }

    public static func tile(for scheme: ColorScheme) -> Color {
        switch scheme {
        case .light: Color(hex: 0xF2F2F5)
        case .dark: tile
        @unknown default: tile
        }
    }

    public static func lime(for scheme: ColorScheme) -> Color {
        adaptive(scheme, light: 0x6E7500, dark: lime)
    }

    public static func green(for scheme: ColorScheme) -> Color {
        adaptive(scheme, light: 0x007A4D, dark: green)
    }

    public static func emerald(for scheme: ColorScheme) -> Color {
        adaptive(scheme, light: 0x0A6B55, dark: emerald)
    }

    public static func cobalt(for scheme: ColorScheme) -> Color {
        adaptive(scheme, light: 0x256BDB, dark: cobalt)
    }

    public static func magenta(for scheme: ColorScheme) -> Color {
        adaptive(scheme, light: 0xA62A9F, dark: magenta)
    }

    public static func violet(for scheme: ColorScheme) -> Color {
        adaptive(scheme, light: 0x8446B0, dark: violet)
    }

    public static func alert(for scheme: ColorScheme) -> Color {
        adaptive(scheme, light: 0xB3261E, dark: alert)
    }

    public static func danger(for scheme: ColorScheme) -> Color {
        adaptive(scheme, light: 0xB00020, dark: danger)
    }

    public static func caution(for scheme: ColorScheme) -> Color {
        adaptive(scheme, light: 0xA34E00, dark: caution)
    }

    public static func hairline(
        for scheme: ColorScheme,
        contrast: ColorSchemeContrast = .standard
    ) -> Color {
        switch scheme {
        case .light:
            Color.black.opacity(contrast == .increased ? 0.25 : 0.10)
        case .dark:
            contrast == .increased ? hairlineIncreasedContrast : hairline
        @unknown default:
            contrast == .increased ? hairlineIncreasedContrast : hairline
        }
    }

    private static func adaptive(_ scheme: ColorScheme, light: UInt32, dark: Color) -> Color {
        switch scheme {
        case .light: Color(hex: light)
        case .dark: dark
        @unknown default: dark
        }
    }
}

extension Color {
    public static var trueSightCard: Color { TrueSightColors.card }
    public static var trueSightAlert: Color { TrueSightColors.alert }
    public static var trueSightCaution: Color { TrueSightColors.caution }
}

extension Provider {
    public var color: Color { color(for: .dark) }

    public func color(for scheme: ColorScheme) -> Color {
        switch self {
        case .anthropic: TrueSightColors.lime(for: scheme)
        case .deepseek: TrueSightColors.green(for: scheme)
        case .openrouter: TrueSightColors.magenta(for: scheme)
        case .openai: TrueSightColors.emerald(for: scheme)
        case .google: TrueSightColors.cobalt(for: scheme)
        case .other: TrueSightColors.violet(for: scheme)
        }
    }
}

public enum TrueSightInk {
    public static func primary() -> Color {
        .white
    }

    public static func secondary(_ contrast: ColorSchemeContrast = .standard) -> Color {
        .white.opacity(contrast == .increased ? 0.85 : 0.70)
    }

    public static func tertiary(_ contrast: ColorSchemeContrast = .standard) -> Color {
        .white.opacity(contrast == .increased ? 0.75 : 0.55)
    }

    public static func primary(for scheme: ColorScheme) -> Color {
        switch scheme {
        case .light: Color(hex: 0x161617)
        case .dark: primary()
        @unknown default: primary()
        }
    }

    public static func secondary(
        for scheme: ColorScheme,
        contrast: ColorSchemeContrast = .standard
    ) -> Color {
        switch scheme {
        case .light:
            Color(hex: contrast == .increased ? 0x2C2C32 : 0x4A4A52)
        case .dark:
            secondary(contrast)
        @unknown default:
            secondary(contrast)
        }
    }

    public static func tertiary(
        for scheme: ColorScheme,
        contrast: ColorSchemeContrast = .standard
    ) -> Color {
        switch scheme {
        case .light:
            Color(hex: contrast == .increased ? 0x4A4A52 : 0x6E6E77)
        case .dark:
            tertiary(contrast)
        @unknown default:
            tertiary(contrast)
        }
    }
}

public enum TrueSightWeight: CGFloat, CaseIterable, Sendable {
    case light = 300
    case clear = 350
    case regular = 400
    case medium = 500
    case semibold = 600

    /// The closest standard SwiftUI weight. Clear 350 has no standard weight.
    public var standardWeight: Font.Weight {
        switch self {
        case .light: .light
        case .clear: .regular
        case .regular: .regular
        case .medium: .medium
        case .semibold: .semibold
        }
    }
}

public enum TrueSightFontRole: Sendable {
    case sans
    case mono
}

public enum TrueSightTypography {
    public static let sansFamilyName = "Geist"
    public static let monoFamilyName = "Fira Code"
    public static let minimumSize: CGFloat = 10
    public static let widgetMinimumSize: CGFloat = 11

    public static func sans(_ size: CGFloat, weight: TrueSightWeight = .regular) -> Font {
        resolvedFont(
            family: sansFamilyName,
            role: .sans,
            size: size,
            weight: weight,
            isAvailable: isFamilyAvailable(sansFamilyName)
        )
    }

    public static func mono(_ size: CGFloat, weight: TrueSightWeight = .regular) -> Font {
        resolvedFont(
            family: monoFamilyName,
            role: .mono,
            size: size,
            weight: weight,
            isAvailable: isFamilyAvailable(monoFamilyName)
        )
    }

    /// Picks the system font when the family is missing, otherwise the custom family with a variable weight.
    public static func resolvedFont(
        family: String,
        role: TrueSightFontRole,
        size: CGFloat,
        weight: TrueSightWeight,
        isAvailable: Bool
    ) -> Font {
        guard isAvailable else {
            switch role {
            case .sans:
                return .system(size: size, weight: weight.standardWeight)
            case .mono:
                return .system(size: size, weight: weight.standardWeight, design: .monospaced)
            }
        }
        if weight == .clear, let variable = variableFont(family: family, size: size, weight: weight.rawValue) {
            return variable
        }
        return .custom(family, fixedSize: size).weight(weight.standardWeight)
    }

    public static func displayTracking(forSize size: CGFloat) -> CGFloat {
        -0.03 * size
    }

    public static let readoutXL = sans(40, weight: .light)
    public static let readoutL = sans(28, weight: .light)
    public static let readoutM = sans(22, weight: .light)
    public static let title = sans(15, weight: .clear)
    public static let body = sans(13)
    public static let meta = sans(11)
    public static let label = sans(10)
    public static let widgetMeta = sans(11)
    public static let path = mono(11)

    private static let weightAxisIdentifier = 0x7767_6874  // 'wght'

    private static func isFamilyAvailable(_ family: String) -> Bool {
        let font = CTFontCreateWithName(family as CFString, 13, nil)
        let resolvedFamily = CTFontCopyFamilyName(font) as String
        return resolvedFamily.caseInsensitiveCompare(family) == .orderedSame
    }

    private static func variableFont(family: String, size: CGFloat, weight: CGFloat) -> Font? {
        let base = CTFontCreateWithName(family as CFString, size, nil)
        let resolvedFamily = CTFontCopyFamilyName(base) as String
        guard resolvedFamily.caseInsensitiveCompare(family) == .orderedSame else { return nil }
        guard
            let axes = CTFontCopyVariationAxes(base) as? [[String: Any]],
            axes.contains(where: { axis in
                let identifier = axis[kCTFontVariationAxisIdentifierKey as String] as? NSNumber
                return identifier?.intValue == weightAxisIdentifier
            })
        else {
            return nil
        }

        let variation = [NSNumber(value: weightAxisIdentifier): NSNumber(value: Double(weight))]
        let attributes = [kCTFontVariationAttribute: variation] as CFDictionary
        let baseDescriptor = CTFontDescriptorCreateWithNameAndSize(family as CFString, size)
        let descriptor = CTFontDescriptorCreateCopyWithAttributes(baseDescriptor, attributes)
        return Font(CTFontCreateWithFontDescriptor(descriptor, size, nil))
    }
}

public enum TrueSightSpacing {
    public static let space1: CGFloat = 4
    public static let space2: CGFloat = 8
    public static let cardGap: CGFloat = 6
    public static let cardPadding: CGFloat = 14
    public static let section: CGFloat = 12
}

public enum TrueSightRadius {
    public static let popover: CGFloat = 22
    public static let card: CGFloat = 16
    public static let tile: CGFloat = 12
    public static let row: CGFloat = 10
}

public enum TrueSightSize {
    public static let popoverWidth: CGFloat = 360
    public static let popoverMaxHeight: CGFloat = 720
    public static let pillTabHeight: CGFloat = 28
    public static let chipHeight: CGFloat = 24
    public static let menuBarItemHeight: CGFloat = 22
    public static let fuseRowHeight: CGFloat = 6
    public static let fuseHeroHeight: CGFloat = 10
}

extension Color {
    fileprivate init(hex: UInt32) {
        self.init(
            .sRGB,
            red: Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255,
            opacity: 1
        )
    }
}
