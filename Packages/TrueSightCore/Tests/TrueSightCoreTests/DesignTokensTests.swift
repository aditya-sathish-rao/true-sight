import AppKit
import SwiftUI
import Testing
import TrueSightCore

struct DesignTokensTests {
    @Test func missingSansFamilyFallsBackToSystemFont() {
        let font = TrueSightTypography.resolvedFont(
            family: TrueSightTypography.sansFamilyName,
            role: .sans,
            size: 13,
            weight: .regular,
            isAvailable: false
        )

        #expect(font == .system(size: 13, weight: .regular))
    }

    @Test func missingMonoFamilyFallsBackToSystemMonospacedFont() {
        let font = TrueSightTypography.resolvedFont(
            family: TrueSightTypography.monoFamilyName,
            role: .mono,
            size: 11,
            weight: .regular,
            isAvailable: false
        )

        #expect(font == .system(size: 11, weight: .regular, design: .monospaced))
    }

    @Test func availableSansFamilyUsesTheCustomFace() {
        let font = TrueSightTypography.resolvedFont(
            family: TrueSightTypography.sansFamilyName,
            role: .sans,
            size: 13,
            weight: .regular,
            isAvailable: true
        )

        #expect(font == .custom(TrueSightTypography.sansFamilyName, fixedSize: 13).weight(.regular))
    }

    @Test func clearWeightFallsBackToNearestStandardWeight() {
        #expect(TrueSightWeight.clear.rawValue == 350)
        #expect(TrueSightWeight.clear.standardWeight == .regular)

        let font = TrueSightTypography.resolvedFont(
            family: "True Sight Missing Variable Family",
            role: .sans,
            size: 15,
            weight: .clear,
            isAvailable: true
        )

        #expect(font == .custom("True Sight Missing Variable Family", fixedSize: 15).weight(.regular))
    }

    @Test func fontFamiliesAreGeistAndFiraCode() {
        #expect(TrueSightTypography.sansFamilyName == "Geist")
        #expect(TrueSightTypography.monoFamilyName == "Fira Code")
    }

    @Test func designWeightsUseTheDocumentedValues() {
        #expect(TrueSightWeight.light.rawValue == 300)
        #expect(TrueSightWeight.clear.rawValue == 350)
        #expect(TrueSightWeight.regular.rawValue == 400)
        #expect(TrueSightWeight.medium.rawValue == 500)
        #expect(TrueSightWeight.semibold.rawValue == 600)
    }

    @Test func adaptiveLightAndDarkTokensMeetContrastFloors() throws {
        for scheme in [ColorScheme.light, ColorScheme.dark] {
            let card = TrueSightColors.card(for: scheme)
            let tile = TrueSightColors.tile(for: scheme)

            for surface in [card, tile] {
                #expect(try contrastRatio(TrueSightInk.primary(for: scheme), on: surface) >= 4.5)
                #expect(try contrastRatio(TrueSightInk.secondary(for: scheme, contrast: .standard), on: surface) >= 4.5)
                #expect(
                    try contrastRatio(TrueSightInk.secondary(for: scheme, contrast: .increased), on: surface) >= 4.5)
                #expect(try contrastRatio(TrueSightInk.tertiary(for: scheme, contrast: .standard), on: surface) >= 4.5)
                #expect(try contrastRatio(TrueSightInk.tertiary(for: scheme, contrast: .increased), on: surface) >= 4.5)
            }
        }

        for provider in Provider.allCases {
            for scheme in [ColorScheme.light, ColorScheme.dark] {
                #expect(try contrastRatio(provider.color(for: scheme), on: TrueSightColors.card(for: scheme)) >= 3.0)
                #expect(try contrastRatio(provider.color(for: scheme), on: TrueSightColors.tile(for: scheme)) >= 3.0)
            }
        }
    }

    private func contrastRatio(_ foreground: Color, on background: Color) throws -> Double {
        let foregroundColor = try #require(NSColor(foreground).usingColorSpace(.sRGB))
        let backgroundColor = try #require(NSColor(background).usingColorSpace(.sRGB))
        let alpha = Double(foregroundColor.alphaComponent)
        let red = Double(foregroundColor.redComponent) * alpha + Double(backgroundColor.redComponent) * (1 - alpha)
        let green =
            Double(foregroundColor.greenComponent) * alpha + Double(backgroundColor.greenComponent) * (1 - alpha)
        let blue = Double(foregroundColor.blueComponent) * alpha + Double(backgroundColor.blueComponent) * (1 - alpha)

        let foregroundLuminance = relativeLuminance(red: red, green: green, blue: blue)
        let backgroundLuminance = relativeLuminance(
            red: Double(backgroundColor.redComponent),
            green: Double(backgroundColor.greenComponent),
            blue: Double(backgroundColor.blueComponent)
        )
        return (max(foregroundLuminance, backgroundLuminance) + 0.05)
            / (min(foregroundLuminance, backgroundLuminance) + 0.05)
    }

    private func relativeLuminance(red: Double, green: Double, blue: Double) -> Double {
        func linear(_ channel: Double) -> Double {
            channel <= 0.04045 ? channel / 12.92 : pow((channel + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * linear(red) + 0.7152 * linear(green) + 0.0722 * linear(blue)
    }
}
