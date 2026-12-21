import Foundation

/// A subscription's window, which is what a plan reports instead of a wallet balance.
///
/// A window carries no provider dollar figure, so the budget is a notional ceiling the user sets
/// for one window. `resetsAt` and the burn inside it are real; the ceiling is the user's own.
public struct QuotaWindow: Codable, Sendable, Equatable, Hashable {
    public enum Preset: String, Codable, Sendable, Equatable, CaseIterable {
        case claudePro = "claude-pro"
        case claudeMax5x = "claude-max-5x"
        case claudeMax20x = "claude-max-20x"
        case chatgptPlus = "chatgpt-plus"
        case chatgptPro = "chatgpt-pro"
        case googleAIPro = "google-ai-pro"
        case googleAIUltra = "google-ai-ultra"
        case custom

        public var name: String {
            switch self {
            case .claudePro: "Claude Pro"
            case .claudeMax5x: "Claude Max 5x"
            case .claudeMax20x: "Claude Max 20x"
            case .chatgptPlus: "ChatGPT Plus"
            case .chatgptPro: "ChatGPT Pro"
            case .googleAIPro: "Google AI Pro"
            case .googleAIUltra: "Google AI Ultra"
            case .custom: "Custom window"
            }
        }

        public var provider: Provider? {
            switch self {
            case .claudePro, .claudeMax5x, .claudeMax20x: .anthropic
            case .chatgptPlus, .chatgptPro: .openai
            case .googleAIPro, .googleAIUltra: .google
            case .custom: nil
            }
        }

        /// The interval the plan enforces, and the notional budget a preset starts from. Every
        /// plan window is five hours, and the budget is the plan price until the user edits it.
        public var defaults: (interval: TimeInterval, budgetUSD: Double) {
            switch self {
            case .claudePro: (5 * 3600, 20)
            case .claudeMax5x: (5 * 3600, 100)
            case .claudeMax20x: (5 * 3600, 200)
            case .chatgptPlus: (5 * 3600, 20)
            case .chatgptPro: (5 * 3600, 200)
            case .googleAIPro: (5 * 3600, 20)
            case .googleAIUltra: (5 * 3600, 250)
            case .custom: (5 * 3600, 20)
            }
        }
    }

    /// A fixed schedule that resets on the grid, or a window that starts at the first spend and
    /// resets one interval later. Claude's five-hour window is the second kind.
    public enum Style: String, Codable, Sendable, Equatable, CaseIterable {
        case reset
        case rolling
    }

    public let preset: Preset
    public let style: Style
    public let interval: TimeInterval
    public let limitUSD: Double

    public init(preset: Preset, style: Style = .rolling, interval: TimeInterval? = nil, limitUSD: Double? = nil) {
        self.preset = preset
        self.style = style
        self.interval = max(interval ?? preset.defaults.interval, 60)
        self.limitUSD = max(limitUSD ?? preset.defaults.budgetUSD, 0)
    }

    public var title: String {
        switch preset {
        case .custom: "Custom window"
        default: preset.name
        }
    }
}

/// One window's running total: what has been booked inside it, and how much room is left.
public struct QuotaWindowState: Codable, Sendable, Equatable {
    public let window: QuotaWindow
    public private(set) var spentUSD: Double
    public private(set) var startedAt: Date

    public init(window: QuotaWindow, startedAt: Date, spentUSD: Double = 0) {
        self.window = window
        self.startedAt = startedAt
        self.spentUSD = max(spentUSD, 0)
    }

    public var usedUSD: Double { spentUSD }

    public var headroomUSD: Double { max(window.limitUSD - spentUSD, 0) }

    /// Clamped, so a window that went past its ceiling reads as full rather than over 100 percent.
    public var fractionUsed: Double {
        guard window.limitUSD > 0 else { return 0 }
        return min(max(spentUSD / window.limitUSD, 0), 1)
    }

    public var percentUsed: Int { Int((fractionUsed * 100).rounded()) }

    public var isOverWindow: Bool { spentUSD >= window.limitUSD }

    public var resetsAt: Date { startedAt.addingTimeInterval(window.interval) }

    public func remainingSeconds(at now: Date) -> TimeInterval {
        max(resetsAt.timeIntervalSince(now), 0)
    }

    public func isExpired(at now: Date) -> Bool { now >= resetsAt }

    /// Moves the window to the one that contains `now`, clearing the spend when it rolled over.
    ///
    /// A fixed window advances on its own grid so the reset does not drift with polling. A rolling
    /// window re-anchors when it expires, which is how a five-hour plan window behaves.
    public mutating func advance(to now: Date) {
        guard now >= resetsAt else { return }
        switch window.style {
        case .rolling:
            startedAt = now
        case .reset:
            let elapsed = now.timeIntervalSince(startedAt)
            let windows = floor(elapsed / window.interval)
            startedAt = startedAt.addingTimeInterval(windows * window.interval)
        }
        spentUSD = 0
    }

    public mutating func book(_ amount: Double) {
        guard amount > 0 else { return }
        spentUSD += amount
    }
}
