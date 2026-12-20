import Foundation

/// Persists 30 days of per-day token totals across app launches.
///
/// The state store holds live sessions rather than multi-day history, so this ledger watches each
/// agent's cumulative token counters and books only the increase into the day it arrives. Persisting
/// both the daily buckets and each agent's last-seen counters ensures relaunching never counts the
/// same tokens twice.
public struct DailyTokenLedger: Codable, Sendable, Equatable {
    public static let retentionDays = 30

    public struct DayTokens: Codable, Sendable, Equatable {
        public var input: Int
        public var output: Int
        public var cacheHit: Int

        public var total: Int { input + output + cacheHit }

        public init(input: Int = 0, output: Int = 0, cacheHit: Int = 0) {
            self.input = input
            self.output = output
            self.cacheHit = cacheHit
        }
    }

    private var days: [Date: DayTokens]
    private var agentTokens: [String: AgentTokens]
    private var activeAgents: Set<String>
    private var seenAgents: Set<String>
    private var calendar: Calendar

    private enum CodingKeys: String, CodingKey {
        case days
        case agentTokens
    }

    public init(calendar: Calendar = .current) {
        days = [:]
        agentTokens = [:]
        activeAgents = []
        seenAgents = []
        self.calendar = calendar
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        days = try container.decodeIfPresent([Date: DayTokens].self, forKey: .days) ?? [:]
        agentTokens = try container.decodeIfPresent([String: AgentTokens].self, forKey: .agentTokens) ?? [:]
        activeAgents = []
        seenAgents = []
        calendar = .current
    }

    public static func == (lhs: DailyTokenLedger, rhs: DailyTokenLedger) -> Bool {
        lhs.days == rhs.days && lhs.agentTokens == rhs.agentTokens
    }

    /// Books what the live workspace sessions have added since the last call and prunes day
    /// history older than `retentionDays`. Per-session baselines are kept so a resumed transcript
    /// never re-books its history into today.
    public mutating func record(workspaces: [WorkspaceSession], at now: Date) {
        let day = calendar.startOfDay(for: now)
        var present: Set<String> = []
        for workspace in workspaces {
            for agent in [workspace.orchestrator] + workspace.workers {
                guard !agent.isReplaying else { continue }
                present.insert(agent.id)
                let current = (
                    input: max(agent.inputTokens, 0),
                    output: max(agent.outputTokens, 0),
                    cacheHit: max(agent.cacheHitTokens, 0)
                )
                let previous = agentTokens[agent.id]
                let wasActive = activeAgents.contains(agent.id)
                let returnedAfterAbsence = seenAgents.contains(agent.id) && !wasActive
                let decreased =
                    previous.map {
                        current.input < $0.input || current.output < $0.output || current.cacheHit < $0.cacheHit
                    } ?? false
                let plan = LedgerBaselinePlan(
                    previousIsPartialBaseline: previous?.isPartialBaseline,
                    countsFromStart: agent.countsFromStart,
                    wasActive: wasActive,
                    returnedAfterAbsence: returnedAfterAbsence,
                    decreased: decreased
                )
                let inputIncrease = plan.increase(previous: previous?.input, current: current.input)
                let outputIncrease = plan.increase(previous: previous?.output, current: current.output)
                let cacheHitIncrease = plan.increase(previous: previous?.cacheHit, current: current.cacheHit)

                if inputIncrease > 0 || outputIncrease > 0 || cacheHitIncrease > 0 {
                    var record = days[day] ?? DayTokens()
                    record.input += inputIncrease
                    record.output += outputIncrease
                    record.cacheHit += cacheHitIncrease
                    days[day] = record
                }

                agentTokens[agent.id] = AgentTokens(
                    input: plan.baseline(previous: previous?.input, current: current.input),
                    output: plan.baseline(previous: previous?.output, current: current.output),
                    cacheHit: plan.baseline(previous: previous?.cacheHit, current: current.cacheHit),
                    lastSeenAt: now,
                    isPartialBaseline: plan.baselineIsPartial
                )
            }
        }
        activeAgents = present
        seenAgents.formUnion(present)
        prune(before: calendar.date(byAdding: .day, value: -Self.retentionDays, to: day))
    }

    public func dayTokens(at date: Date) -> DayTokens {
        days[calendar.startOfDay(for: date)] ?? DayTokens()
    }

    public func summary(at now: Date) -> TokenSummary {
        let todayStart = calendar.startOfDay(for: now)
        let today = days[todayStart]?.total ?? 0
        let week = total(overLastDays: 7, endingAt: todayStart)
        let month = total(overLastDays: Self.retentionDays, endingAt: todayStart)
        return TokenSummary(today: today, week: week, month: month)
    }

    public static func load(from url: URL, calendar: Calendar = .current) -> DailyTokenLedger {
        guard let data = try? Data(contentsOf: url),
            var ledger = try? JSONDecoder().decode(DailyTokenLedger.self, from: data)
        else {
            return DailyTokenLedger(calendar: calendar)
        }
        ledger.calendar = calendar
        return ledger
    }

    public func save(to url: URL) throws {
        let directory = url.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let data = try JSONEncoder().encode(self)
        try data.write(to: url, options: .atomic)
    }

    private func total(overLastDays count: Int, endingAt today: Date) -> Int {
        (0..<max(count, 1)).reduce(0) { sum, offset in
            guard let day = calendar.date(byAdding: .day, value: -offset, to: today) else { return sum }
            return sum + (days[day]?.total ?? 0)
        }
    }

    private mutating func prune(before cutoff: Date?) {
        guard let cutoff else { return }
        for day in days.keys where day < cutoff {
            days[day] = nil
        }
    }
}

/// Aggregated token counts for Today, 7 days, and 30 days.
public struct TokenSummary: Codable, Sendable, Equatable {
    public let today: Int
    public let week: Int
    public let month: Int

    public init(today: Int = 0, week: Int = 0, month: Int = 0) {
        self.today = today
        self.week = week
        self.month = month
    }
}

/// One agent's last-seen counters, kept beside the daily buckets so a relaunch books only the increase.
private struct AgentTokens: Codable, Sendable, Equatable {
    var input: Int
    var output: Int
    var cacheHit: Int
    var lastSeenAt: Date
    var isPartialBaseline: Bool

    enum CodingKeys: String, CodingKey {
        case input
        case output
        case cacheHit
        case lastSeenAt
        case isPartialBaseline
    }

    init(
        input: Int,
        output: Int,
        cacheHit: Int,
        lastSeenAt: Date,
        isPartialBaseline: Bool = false
    ) {
        self.input = input
        self.output = output
        self.cacheHit = cacheHit
        self.lastSeenAt = lastSeenAt
        self.isPartialBaseline = isPartialBaseline
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        input = try container.decode(Int.self, forKey: .input)
        output = try container.decode(Int.self, forKey: .output)
        cacheHit = try container.decode(Int.self, forKey: .cacheHit)
        lastSeenAt = try container.decode(Date.self, forKey: .lastSeenAt)
        isPartialBaseline = try container.decodeIfPresent(Bool.self, forKey: .isPartialBaseline) ?? false
    }
}
