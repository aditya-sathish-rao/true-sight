import Foundation
import TrueSightCore

/// The state a pipeline last reported, before stall detection is applied on top.
enum AgentPhase: Equatable {
    case working
    case waitingForYou
    case compacting
    case idle(since: Date)
    case finished(since: Date)
    case failed(since: Date)
    case cancelled(since: Date)
    case inactive(since: Date?)
    case noSignal

    // A turn and its outcome often share a timestamp. Explicit evidence wins over replay.
    var precedence: Int {
        switch self {
        case .working: 0
        case .idle: 1
        case .compacting, .noSignal: 2
        case .inactive: 3
        case .waitingForYou: 4
        case .finished: 5
        case .cancelled: 6
        case .failed: 7
        }
    }
}

/// One agent as the store keeps it: the reported phase, the token counters, and when each last
/// moved. `AgentStatus` is derived from this on every publish so stall detection has one source.
struct AgentRecord: Equatable {
    let id: String
    var provider: String
    var modelName: String
    var phase: AgentPhase
    var phaseChangedAt: Date
    var waitingOnPane = false
    var inputTokens: Int
    var outputTokens: Int
    var cacheHitTokens: Int
    var currentContextTokens: Int
    var maxContextWindow: Int
    /// The accumulated amount, kept apart by source so a total can carry the right label.
    var costBySource = SpendBySource()
    /// Spend booked since this agent's account last reported a balance movement, kept by source so
    /// a derived figure replaces exactly what the window charged instead of adding to it.
    var windowSpend = SpendBySource()
    /// Tokens seen since that poll, used to share a balance drop between the agents that spent it.
    var tokensSinceBalancePoll = 0
    /// Tokens whose model could not be priced. While this is non-zero the cost is unavailable.
    var unpricedTokens = 0
    /// The harness's last reported running total, so only the increase is booked.
    var lastHarnessCumulativeUSD: Double?
    var lastTokenAt: Date
    var doneAt: Date?
    var parentSessionID: String?
    var nativeSession: NativeSessionReference?
    var isTopLevel: Bool
    var harness: HarnessIdentity?
    /// Which account pays for this agent's work, once one is resolved. A sub-agent inherits its
    /// tree's attribution rather than resolving its own model. Nil means not resolved yet.
    var attribution: BillingAttribution?
    /// Record ids already counted, kept on the tree root so a repeated id from any branch or
    /// sub-agent cannot add the same tokens twice.
    var seenEventIDs: Set<String> = []
    /// True when the tailer saw the transcript from its start, false when it resumed mid-session.
    var countsFromStart = true
    /// True while the tailer is replaying turns that already existed when the session appeared.
    var isReplaying = false
    /// The proxy key fingerprint this worker used, when one identified its request.
    var keyFingerprint: String?

    var billingAccount: BillingAccount? { attribution?.account }

    var balanceDerivedAccountID: String? {
        guard let account = billingAccount, account.authority == .balanceDerived else { return nil }
        return account.id
    }

    /// Working tokens go quiet for the model's threshold. Waiting for you is never stalled, and
    /// an explicit state like Compacting or Idle is reported as it is.
    func status(now: Date, stallThreshold: TimeInterval) -> AgentStatus {
        switch phase {
        case .working:
            let since = max(lastTokenAt, phaseChangedAt)
            if now.timeIntervalSince(since) >= stallThreshold {
                return .stalled(since: since)
            }
            return .working
        case .waitingForYou:
            return .waitingForYou
        case .compacting:
            return .compacting
        case .idle(let since):
            return .idle(since: since)
        case .finished(let since):
            return .finished(since: since)
        case .failed(let since):
            return .failed(since: since)
        case .cancelled(let since):
            return .cancelled(since: since)
        case .inactive(let since):
            return .inactive(since: since)
        case .noSignal:
            return .noSignal
        }
    }

    mutating func transition(to next: AgentPhase, at date: Date, resolvingWait: Bool = false) {
        if phase == .waitingForYou, next == .waitingForYou {
            if date >= phaseChangedAt { waitingOnPane = false }
            return
        }
        let resolvesWait: Bool = {
            guard resolvingWait, phase == .waitingForYou else { return false }
            switch next {
            case .working, .idle: return true
            default: return false
            }
        }()
        guard date > phaseChangedAt
            || (date == phaseChangedAt && (next.precedence > phase.precedence || resolvesWait))
        else { return }
        phase = next
        phaseChangedAt = date
        waitingOnPane = false
        switch next {
        case .finished, .failed, .cancelled, .inactive: doneAt = date
        default: doneAt = nil
        }
    }

    mutating func recordActivity(
        at occurredAt: Date,
        modelName: String?,
        provider: String?,
        contextTokens: Int?,
        maxContextWindow: Int?,
        preservingPhase: Bool = false
    ) {
        if occurredAt >= lastTokenAt {
            let modelChanged = modelName.map { $0 != self.modelName } ?? false
            if let contextTokens { currentContextTokens = contextTokens }
            if let maxContextWindow, maxContextWindow > 0 || modelChanged {
                self.maxContextWindow = max(maxContextWindow, 0)
            }
            if let modelName { self.modelName = modelName }
            if let provider { self.provider = provider }
            lastTokenAt = occurredAt
        }
        if !preservingPhase {
            transition(to: .working, at: occurredAt)
        }
    }

    func node(now: Date, stallThreshold: TimeInterval) -> AgentNode {
        AgentNode(
            id: id,
            provider: providerFamily,
            modelName: modelName,
            status: status(now: now, stallThreshold: stallThreshold),
            inputTokens: inputTokens,
            outputTokens: outputTokens,
            cacheHitTokens: cacheHitTokens,
            currentContextTokens: currentContextTokens,
            maxContextWindow: maxContextWindow,
            estimatedCostUSD: costBySource.totalUSD,
            costSource: costSource,
            lastTokenAt: lastTokenAt,
            harness: harness,
            billingAccount: billingAccount,
            nativeSession: nativeSession,
            parentSessionID: parentSessionID,
            countsFromStart: countsFromStart,
            isReplaying: isReplaying
        )
    }

    /// The billing provider family, which is what spend is grouped by. The account that pays
    /// decides when one is named: a harness is not a provider, and one harness can be billed by
    /// more than one account. `harness` stays the separate identity of the program that ran it.
    var providerFamily: String {
        if let family = billingAccount?.family { return family.rawValue }
        return (Provider(providerID: provider) ?? .other).rawValue
    }

    /// Nil while any turn on this agent was priced by nothing at all, so the UI says unavailable
    /// instead of showing a zero that looks like free.
    ///
    /// An account whose balance moves is the exception: once a movement has priced a window, the
    /// agent keeps that real figure while the next window's tokens wait for the next poll. Those
    /// tokens are pending, not unpriceable, so they never turn the figure back to unavailable.
    var costSource: CostSource? {
        if costBySource.balanceDerivedUSD > 0 {
            return costBySource.source
        }
        return unpricedTokens > 0 ? nil : (costBySource.source ?? .estimated)
    }
}

/// Every agent the store knows in one project folder. Top-level sessions are peers; workers are
/// sub-agents. The exported tree keeps one `WorkspaceSession` per folder, so it never shows two
/// headers for the same project.
struct WorkspaceRecord: Equatable {
    let projectPath: String
    var agents: [String: AgentRecord]

    init(projectPath: String, agents: [String: AgentRecord] = [:]) {
        self.projectPath = projectPath
        self.agents = agents
    }
}
