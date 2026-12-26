import SwiftUI
import TrueSightCore

/// Crisp vector icon for a coding agent harness (Claude Code, Codex, Antigravity, pi, OpenCode, Copilot CLI, proxy).
public struct HarnessIcon: View {
    public static let defaultSize: CGFloat = 10

    private let kind: HarnessIdentity.Kind
    private let size: CGFloat
    @Environment(\.colorScheme) private var colorScheme

    public init(kind: HarnessIdentity.Kind, size: CGFloat = HarnessIcon.defaultSize) {
        self.kind = kind
        self.size = size
    }

    public var body: some View {
        glyph
            .frame(width: size, height: size)
            .foregroundStyle(color)
            .accessibilityHidden(true)
    }

    private var color: Color {
        switch kind {
        case .claudeCode: TrueSightColors.caution(for: colorScheme)
        case .codex: TrueSightColors.emerald(for: colorScheme)
        case .antigravity: TrueSightColors.violet(for: colorScheme)
        case .piAgent: TrueSightColors.cobalt(for: colorScheme)
        case .opencode: TrueSightColors.magenta(for: colorScheme)
        case .copilotCLI: TrueSightColors.cobalt(for: colorScheme)
        case .generic: TrueSightInk.secondary(for: colorScheme)
        }
    }

    @ViewBuilder
    private var glyph: some View {
        switch kind {
        case .claudeCode:
            ClaudeStarburstShape()
                .stroke(style: StrokeStyle(lineWidth: max(1.1, size * 0.13), lineCap: .round))
        case .codex:
            OpenAIRosetteShape()
                .stroke(style: StrokeStyle(lineWidth: max(1.0, size * 0.11), lineCap: .round, lineJoin: .round))
        case .antigravity:
            AntigravityOrbitalShape()
                .stroke(style: StrokeStyle(lineWidth: max(1.1, size * 0.13), lineCap: .round, lineJoin: .round))
        case .piAgent:
            PiGlyphShape()
                .stroke(style: StrokeStyle(lineWidth: max(1.2, size * 0.14), lineCap: .round, lineJoin: .round))
        case .opencode:
            Image(systemName: "chevron.left.forwardslash.chevron.right")
                .font(.system(size: size * 0.85, weight: .semibold))
        case .copilotCLI:
            Image(systemName: "sparkles")
                .font(.system(size: size * 0.85, weight: .semibold))
        case .generic:
            Image(systemName: "arrow.triangle.branch")
                .font(.system(size: size * 0.85, weight: .semibold))
        }
    }
}

private struct PiGlyphShape: Shape {
    func path(in rect: CGRect) -> Path {
        let width = rect.width
        let height = rect.height
        var path = Path()
        // Top horizontal bar with slight calligraphic lift
        path.move(to: CGPoint(x: rect.minX + width * 0.10, y: rect.minY + height * 0.28))
        path.addLine(to: CGPoint(x: rect.maxX - width * 0.10, y: rect.minY + height * 0.24))
        // Left vertical leg
        path.move(to: CGPoint(x: rect.minX + width * 0.34, y: rect.minY + height * 0.27))
        path.addQuadCurve(
            to: CGPoint(x: rect.minX + width * 0.26, y: rect.maxY - height * 0.14),
            control: CGPoint(x: rect.minX + width * 0.32, y: rect.minY + height * 0.68)
        )
        // Right vertical leg with small foot
        path.move(to: CGPoint(x: rect.minX + width * 0.68, y: rect.minY + height * 0.25))
        path.addLine(to: CGPoint(x: rect.minX + width * 0.68, y: rect.maxY - height * 0.20))
        path.addQuadCurve(
            to: CGPoint(x: rect.maxX - width * 0.12, y: rect.maxY - height * 0.16),
            control: CGPoint(x: rect.minX + width * 0.72, y: rect.maxY - height * 0.10)
        )
        return path
    }
}
