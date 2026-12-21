import SwiftUI

/// Accessibility settings a preview or an offscreen render check can force.
///
/// SwiftUI exposes Increase Contrast and Reduce Motion as read-only environment values, so the
/// Xcode canvas toggles them for the user. Views read this optional override first so the same
/// states can be rendered and checked without changing the Mac's settings.
public struct TrueSightAppearance: Sendable, Equatable {
    public var contrast: ColorSchemeContrast
    public var reduceMotion: Bool

    public init(contrast: ColorSchemeContrast = .standard, reduceMotion: Bool = false) {
        self.contrast = contrast
        self.reduceMotion = reduceMotion
    }
}

private struct TrueSightAppearanceKey: EnvironmentKey {
    static let defaultValue: TrueSightAppearance? = nil
}

extension EnvironmentValues {
    public var trueSightAppearance: TrueSightAppearance? {
        get { self[TrueSightAppearanceKey.self] }
        set { self[TrueSightAppearanceKey.self] = newValue }
    }
}

extension View {
    public func trueSightAppearance(_ appearance: TrueSightAppearance) -> some View {
        environment(\.trueSightAppearance, appearance)
    }
}

enum TrueSightAccessibility {
    static func contrast(_ appearance: TrueSightAppearance?, system: ColorSchemeContrast) -> ColorSchemeContrast {
        appearance?.contrast ?? system
    }

    static func reduceMotion(_ appearance: TrueSightAppearance?, system: Bool) -> Bool {
        appearance?.reduceMotion ?? system
    }
}
