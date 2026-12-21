import SwiftUI
import TrueSightCore

/// Brand family for an AI model or provider, used to render a recognizable vector glyph.
public enum BrandKind: String, Sendable, Equatable, CaseIterable {
    case claude
    case deepseek
    case meta
    case gemini
    case openai
    case openrouter
    case antigravity
    case other

    /// Resolves a brand from `modelName` first (for multi-provider hosts like OpenRouter),
    /// then falls back to `provider` and optional `harness`.
    public static func resolve(
        modelName: String,
        provider: Provider,
        harness: HarnessIdentity.Kind? = nil
    ) -> BrandKind {
        let lower = modelName.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if let fromModel = resolveFromModelName(lower) {
            return fromModel
        }

        switch provider {
        case .anthropic: return .claude
        case .deepseek: return .deepseek
        case .google: return .gemini
        case .openai: return .openai
        case .openrouter: return .openrouter
        case .other: return harness == .antigravity ? .antigravity : .other
        }
    }

    private static func resolveFromModelName(_ lower: String) -> BrandKind? {
        guard !lower.isEmpty else { return nil }
        if lower.contains("claude") { return .claude }
        if lower.contains("deepseek") { return .deepseek }
        if lower.contains("meta") || lower.contains("llama") { return .meta }
        if lower.contains("gemini") { return .gemini }
        if isOpenAIModel(lower) { return .openai }
        return nil
    }

    private static func isOpenAIModel(_ lower: String) -> Bool {
        if ["gpt", "codex", "openai"].contains(where: { lower.contains($0) }) {
            return true
        }
        return ["o1", "o3", "o4"].contains { prefix in
            lower == prefix || lower.hasPrefix("\(prefix)-") || lower.hasPrefix("\(prefix) ")
        }
    }

    func color(for scheme: ColorScheme) -> Color {
        switch self {
        case .claude:
            TrueSightColors.caution(for: scheme)
        case .deepseek:
            TrueSightColors.cobalt(for: scheme)
        case .meta:
            TrueSightColors.cobalt(for: scheme)
        case .gemini:
            TrueSightColors.cobalt(for: scheme)
        case .openai:
            TrueSightColors.emerald(for: scheme)
        case .openrouter:
            TrueSightColors.magenta(for: scheme)
        case .antigravity:
            TrueSightColors.violet(for: scheme)
        case .other:
            TrueSightInk.secondary(for: scheme)
        }
    }
}

/// Crisp custom vector glyph for an AI model or provider brand.
public struct BrandIcon: View {
    public static let defaultSize: CGFloat = 12

    private let brand: BrandKind
    private let size: CGFloat
    @Environment(\.colorScheme) private var colorScheme

    public init(brand: BrandKind, size: CGFloat = BrandIcon.defaultSize) {
        self.brand = brand
        self.size = size
    }

    public var body: some View {
        glyph
            .frame(width: size, height: size)
            .foregroundStyle(brand.color(for: colorScheme))
            .accessibilityHidden(true)
    }

    @ViewBuilder
    private var glyph: some View {
        switch brand {
        case .meta:
            MetaInfinityShape()
                .stroke(style: StrokeStyle(lineWidth: max(1.3, size * 0.13), lineCap: .round, lineJoin: .round))
        case .deepseek:
            DeepSeekWhaleShape()
                .fill()
        case .claude:
            ClaudeStarburstShape()
                .stroke(style: StrokeStyle(lineWidth: max(1.2, size * 0.12), lineCap: .round))
        case .gemini:
            GeminiSparkleShape()
                .fill()
        case .openai:
            OpenAIRosetteShape()
                .stroke(style: StrokeStyle(lineWidth: max(1.1, size * 0.105), lineCap: .round, lineJoin: .round))
        case .openrouter:
            OpenRouterSplitShape()
                .stroke(style: StrokeStyle(lineWidth: max(1.2, size * 0.12), lineCap: .round, lineJoin: .round))
        case .antigravity:
            AntigravityOrbitalShape()
                .stroke(style: StrokeStyle(lineWidth: max(1.2, size * 0.12), lineCap: .round, lineJoin: .round))
        case .other:
            OtherDiamondShape()
                .stroke(style: StrokeStyle(lineWidth: max(1.2, size * 0.12), lineJoin: .round))
        }
    }
}

private struct MetaInfinityShape: Shape {
    func path(in rect: CGRect) -> Path {
        let width = rect.width
        let height = rect.height
        let centerX = rect.midX
        let centerY = rect.midY
        var path = Path()
        path.move(to: CGPoint(x: centerX, y: centerY))
        path.addCurve(
            to: CGPoint(x: rect.minX + width * 0.08, y: centerY),
            control1: CGPoint(x: centerX - width * 0.18, y: rect.minY + height * 0.12),
            control2: CGPoint(x: rect.minX + width * 0.08, y: rect.minY + height * 0.16)
        )
        path.addCurve(
            to: CGPoint(x: centerX, y: centerY),
            control1: CGPoint(x: rect.minX + width * 0.08, y: rect.maxY - height * 0.16),
            control2: CGPoint(x: centerX - width * 0.18, y: rect.maxY - height * 0.12)
        )
        path.addCurve(
            to: CGPoint(x: rect.maxX - width * 0.08, y: centerY),
            control1: CGPoint(x: centerX + width * 0.18, y: rect.minY + height * 0.12),
            control2: CGPoint(x: rect.maxX - width * 0.08, y: rect.minY + height * 0.16)
        )
        path.addCurve(
            to: CGPoint(x: centerX, y: centerY),
            control1: CGPoint(x: rect.maxX - width * 0.08, y: rect.maxY - height * 0.16),
            control2: CGPoint(x: centerX + width * 0.18, y: rect.maxY - height * 0.12)
        )
        return path
    }
}

/// DeepSeek whale silhouette: rounded whale body facing right with raised forked tail fluke on the left.
private struct DeepSeekWhaleShape: Shape {
    func path(in rect: CGRect) -> Path {
        let width = rect.width
        let height = rect.height
        var path = Path()
        // Start at the belly-to-tail notch
        path.move(to: CGPoint(x: rect.minX + width * 0.28, y: rect.minY + height * 0.62))
        // Lower tail fluke sweeping up-left
        path.addQuadCurve(
            to: CGPoint(x: rect.minX + width * 0.04, y: rect.minY + height * 0.42),
            control: CGPoint(x: rect.minX + width * 0.14, y: rect.minY + height * 0.60)
        )
        // Notch between tail flukes
        path.addQuadCurve(
            to: CGPoint(x: rect.minX + width * 0.16, y: rect.minY + height * 0.36),
            control: CGPoint(x: rect.minX + width * 0.12, y: rect.minY + height * 0.44)
        )
        // Upper tail fluke tip
        path.addQuadCurve(
            to: CGPoint(x: rect.minX + width * 0.18, y: rect.minY + height * 0.16),
            control: CGPoint(x: rect.minX + width * 0.12, y: rect.minY + height * 0.24)
        )
        // Tail back into dorsal curve
        path.addQuadCurve(
            to: CGPoint(x: rect.minX + width * 0.36, y: rect.minY + height * 0.42),
            control: CGPoint(x: rect.minX + width * 0.28, y: rect.minY + height * 0.26)
        )
        // Rounded whale head and back
        path.addCurve(
            to: CGPoint(x: rect.maxX - width * 0.04, y: rect.minY + height * 0.56),
            control1: CGPoint(x: rect.minX + width * 0.54, y: rect.minY + height * 0.16),
            control2: CGPoint(x: rect.maxX - width * 0.04, y: rect.minY + height * 0.24)
        )
        // Rounded jaw and belly back to tail
        path.addCurve(
            to: CGPoint(x: rect.minX + width * 0.28, y: rect.minY + height * 0.62),
            control1: CGPoint(x: rect.maxX - width * 0.04, y: rect.maxY - height * 0.12),
            control2: CGPoint(x: rect.minX + width * 0.50, y: rect.maxY - height * 0.12)
        )
        path.closeSubpath()
        return path
    }
}

struct ClaudeStarburstShape: Shape {
    func path(in rect: CGRect) -> Path {
        let center = CGPoint(x: rect.midX, y: rect.midY)
        let outer = min(rect.width, rect.height) * 0.44
        let inner = outer * 0.18
        var path = Path()
        for index in 0..<8 {
            let angle = Double(index) * (.pi / 4.0)
            let cosA = cos(angle)
            let sinA = sin(angle)
            path.move(to: CGPoint(x: center.x + inner * cosA, y: center.y + inner * sinA))
            path.addLine(to: CGPoint(x: center.x + outer * cosA, y: center.y + outer * sinA))
        }
        return path
    }
}

private struct GeminiSparkleShape: Shape {
    func path(in rect: CGRect) -> Path {
        let centerX = rect.midX
        let centerY = rect.midY
        let radius = min(rect.width, rect.height) * 0.46
        var path = Path()
        path.move(to: CGPoint(x: centerX, y: centerY - radius))
        path.addQuadCurve(
            to: CGPoint(x: centerX + radius, y: centerY),
            control: CGPoint(x: centerX + radius * 0.18, y: centerY - radius * 0.18)
        )
        path.addQuadCurve(
            to: CGPoint(x: centerX, y: centerY + radius),
            control: CGPoint(x: centerX + radius * 0.18, y: centerY + radius * 0.18)
        )
        path.addQuadCurve(
            to: CGPoint(x: centerX - radius, y: centerY),
            control: CGPoint(x: centerX - radius * 0.18, y: centerY + radius * 0.18)
        )
        path.addQuadCurve(
            to: CGPoint(x: centerX, y: centerY - radius),
            control: CGPoint(x: centerX - radius * 0.18, y: centerY - radius * 0.18)
        )
        path.closeSubpath()
        return path
    }
}

struct OpenAIRosetteShape: Shape {
    func path(in rect: CGRect) -> Path {
        let center = CGPoint(x: rect.midX, y: rect.midY)
        let radius = min(rect.width, rect.height) * 0.42
        let petalR = radius * 0.56
        var path = Path()
        for index in 0..<6 {
            let angle = Double(index) * (.pi / 3.0) - (.pi / 6.0)
            let petalCenter = CGPoint(
                x: center.x + (radius - petalR * 0.72) * cos(angle),
                y: center.y + (radius - petalR * 0.72) * sin(angle)
            )
            path.addEllipse(
                in: CGRect(
                    x: petalCenter.x - petalR * 0.55,
                    y: petalCenter.y - petalR * 0.55,
                    width: petalR * 1.1,
                    height: petalR * 1.1
                )
            )
        }
        return path
    }
}

private struct OpenRouterSplitShape: Shape {
    func path(in rect: CGRect) -> Path {
        let width = rect.width
        let height = rect.height
        let midY = rect.midY
        var path = Path()
        // Left stem splitting into upper and lower right arrows
        path.move(to: CGPoint(x: rect.minX + width * 0.12, y: midY))
        path.addLine(to: CGPoint(x: rect.minX + width * 0.46, y: midY))
        path.addLine(to: CGPoint(x: rect.maxX - width * 0.14, y: rect.minY + height * 0.22))

        path.move(to: CGPoint(x: rect.minX + width * 0.46, y: midY))
        path.addLine(to: CGPoint(x: rect.maxX - width * 0.14, y: rect.maxY - height * 0.22))

        // Upper arrowhead
        path.move(to: CGPoint(x: rect.maxX - width * 0.32, y: rect.minY + height * 0.20))
        path.addLine(to: CGPoint(x: rect.maxX - width * 0.14, y: rect.minY + height * 0.22))
        path.addLine(to: CGPoint(x: rect.maxX - width * 0.18, y: rect.minY + height * 0.40))

        // Lower arrowhead
        path.move(to: CGPoint(x: rect.maxX - width * 0.32, y: rect.maxY - height * 0.20))
        path.addLine(to: CGPoint(x: rect.maxX - width * 0.14, y: rect.maxY - height * 0.22))
        path.addLine(to: CGPoint(x: rect.maxX - width * 0.18, y: rect.maxY - height * 0.40))
        return path
    }
}

struct AntigravityOrbitalShape: Shape {
    func path(in rect: CGRect) -> Path {
        let width = rect.width
        let height = rect.height
        var path = Path()
        // Upward chevron
        path.move(to: CGPoint(x: rect.minX + width * 0.20, y: rect.maxY - height * 0.22))
        path.addLine(to: CGPoint(x: rect.midX, y: rect.minY + height * 0.16))
        path.addLine(to: CGPoint(x: rect.maxX - width * 0.20, y: rect.maxY - height * 0.22))
        // Orbital arc below
        path.move(to: CGPoint(x: rect.minX + width * 0.14, y: rect.maxY - height * 0.12))
        path.addQuadCurve(
            to: CGPoint(x: rect.maxX - width * 0.14, y: rect.maxY - height * 0.12),
            control: CGPoint(x: rect.midX, y: rect.maxY - height * 0.34)
        )
        return path
    }
}

private struct OtherDiamondShape: Shape {
    func path(in rect: CGRect) -> Path {
        let inset = min(rect.width, rect.height) * 0.16
        var path = Path()
        path.move(to: CGPoint(x: rect.midX, y: rect.minY + inset))
        path.addLine(to: CGPoint(x: rect.maxX - inset, y: rect.midY))
        path.addLine(to: CGPoint(x: rect.midX, y: rect.maxY - inset))
        path.addLine(to: CGPoint(x: rect.minX + inset, y: rect.midY))
        path.closeSubpath()
        return path
    }
}
