import SwiftUI
import Testing
import TrueSightCore

@testable import TrueSightUI

struct ContrastTests {
    @Test func everyTokenPairMeetsItsFloor() {
        let pairs = TrueSightContrastPairs.all
        #expect(!pairs.isEmpty)

        for pair in pairs {
            let ratio = pair.ratio
            #expect(ratio != nil, "\(pair.name) did not resolve")
            #expect(
                pair.passes,
                "\(pair.name) is \(ratio ?? 0):1, below \(pair.minimumRatio):1"
            )
        }
    }

    @Test func textPairsAreCheckedAtFourPointFiveToOne() throws {
        let textPairs = TrueSightContrastPairs.textPairs
        #expect(textPairs.count == 14)
        #expect(textPairs.allSatisfy { $0.kind == .text })
        #expect(textPairs.allSatisfy { $0.minimumRatio == 4.5 })
    }

    @Test func lightModeTextPairsMeetFourPointFiveToOne() throws {
        let lightPairs = TrueSightContrastPairs.lightTextPairs
        #expect(lightPairs.count == 14)
        #expect(lightPairs.allSatisfy { $0.kind == .text })
        #expect(lightPairs.allSatisfy { $0.minimumRatio == 4.5 })
        for pair in lightPairs {
            let value = try #require(pair.ratio)
            #expect(pair.passes, "\(pair.name) is \(value):1, below \(pair.minimumRatio):1")
        }
    }

    @Test func graphicsAreCheckedAtThreeToOne() throws {
        let graphics = TrueSightContrastPairs.graphicPairs
        #expect(graphics.allSatisfy { $0.kind == .graphic })
        #expect(graphics.allSatisfy { $0.minimumRatio == 3 })
        #expect(graphics.contains { $0.name.hasPrefix("light ") })
    }

    @Test func computedRatiosMatchTheDesignSystem() throws {
        #expect(try ratio(TrueSightInk.primary(), on: TrueSightColors.card) == 18.08)
        #expect(try ratio(TrueSightInk.secondary(.standard), on: TrueSightColors.card) == 9.23)
        #expect(try ratio(TrueSightInk.tertiary(.standard), on: TrueSightColors.card) == 6.13)
        #expect(try ratio(TrueSightInk.tertiary(.standard), on: TrueSightColors.tile) == 5.6)
        #expect(try ratio(TrueSightColors.violet, on: TrueSightColors.card) == 4.94)
        #expect(try ratio(TrueSightColors.alert, on: TrueSightColors.card) == 7.23)
        #expect(try ratio(TrueSightColors.caution, on: TrueSightColors.card) == 9.57)
    }

    @Test func increasedContrastLiftsEveryTextToken() throws {
        for surface in [TrueSightColors.card, TrueSightColors.tile] {
            let standard = try ratio(TrueSightInk.secondary(.standard), on: surface)
            let increased = try ratio(TrueSightInk.secondary(.increased), on: surface)
            #expect(increased > standard)

            let tertiaryStandard = try ratio(TrueSightInk.tertiary(.standard), on: surface)
            let tertiaryIncreased = try ratio(TrueSightInk.tertiary(.increased), on: surface)
            #expect(tertiaryIncreased > tertiaryStandard)
        }

        for surface in [TrueSightColors.card(for: .light), TrueSightColors.tile(for: .light)] {
            let standard = try ratio(TrueSightInk.secondary(for: .light, contrast: .standard), on: surface)
            let increased = try ratio(TrueSightInk.secondary(for: .light, contrast: .increased), on: surface)
            #expect(increased > standard)

            let tertiaryStandard = try ratio(TrueSightInk.tertiary(for: .light, contrast: .standard), on: surface)
            let tertiaryIncreased = try ratio(TrueSightInk.tertiary(for: .light, contrast: .increased), on: surface)
            #expect(tertiaryIncreased > tertiaryStandard)
        }
    }

    @Test func compositingFollowsSourceOver() throws {
        let white = try #require(TrueSightSRGB(Color.white))
        let card = try #require(TrueSightSRGB(TrueSightColors.card))
        let translucent = TrueSightSRGB(red: white.red, green: white.green, blue: white.blue, alpha: 0.5)
        let over = translucent.composited(over: card)

        #expect(abs(over.red - (0.5 + 0.5 * card.red)) < 0.000_1)
        #expect(abs(white.composited(over: card).red - 1) < 0.000_1)
        #expect(over.alpha == 1)
    }

    @Test func contrastMathsIsSymmetricAndBounded() throws {
        let white = try #require(TrueSightSRGB(Color.white))
        let black = try #require(TrueSightSRGB(Color.black))

        #expect(abs(white.contrastRatio(with: black) - 21) < 0.01)
        #expect(abs(white.contrastRatio(with: white) - 1) < 0.000_1)
        #expect(
            abs(white.contrastRatio(with: black) - black.contrastRatio(with: white)) < 0.000_1
        )
    }

    private func ratio(_ foreground: Color, on background: Color) throws -> Double {
        let pair = TrueSightContrastPair(
            name: "test",
            foreground: foreground,
            background: background,
            kind: .text
        )
        let value = try #require(pair.ratio)
        return (value * 100).rounded() / 100
    }
}
