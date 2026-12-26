import Foundation

public protocol SessionTailing: Sendable {
    func events() -> AsyncStream<TailerEvent>
}

public protocol WorkerTraffic: Sendable {
    func events() -> AsyncStream<ProxyEvent>
}

public protocol WalletPolling: Sendable {
    func updates() -> AsyncStream<BalanceUpdate>
}

public struct SessionDescriptor: Identifiable, Codable, Sendable, Equatable {
    public let id: String
    public let projectPath: String
    public let provider: String
    public let modelName: String
    public let maxContextWindow: Int
    public let occurredAt: Date
    /// Which harness wrote this session, and by which transport. Nil for a source that cannot say.
    public let harness: HarnessIdentity?
    /// The session that spawned this one, when the harness records the link. A sub-agent inherits
    /// its parent's billing account instead of resolving its own.
    public let parentSessionID: String?
    /// The host-native reference for exact session or pane targeting, when the source records one.
    public let nativeSession: NativeSessionReference?
    /// False when the tailer resumed mid-session, so the store's token counters start at the resume.
    public let countsFromStart: Bool
    /// True when this appearance begins a replay of turns that already existed on disk.
    public let isReplay: Bool

    public init(
        id: String,
        projectPath: String,
        provider: String,
        modelName: String,
        maxContextWindow: Int,
        occurredAt: Date,
        harness: HarnessIdentity? = nil,
        parentSessionID: String? = nil,
        nativeSession: NativeSessionReference? = nil,
        countsFromStart: Bool = true,
        isReplay: Bool = false
    ) {
        self.id = id
        self.projectPath = projectPath
        self.provider = provider
        self.modelName = modelName
        self.maxContextWindow = maxContextWindow
        self.occurredAt = occurredAt
        self.harness = harness
        self.parentSessionID = parentSessionID
        self.nativeSession = nativeSession
        self.countsFromStart = countsFromStart
        self.isReplay = isReplay
    }

    private enum CodingKeys: String, CodingKey {
        case id
        case projectPath
        case provider
        case modelName
        case maxContextWindow
        case occurredAt
        case harness
        case parentSessionID
        case nativeSession
        case countsFromStart
        case isReplay
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(String.self, forKey: .id)
        projectPath = try container.decode(String.self, forKey: .projectPath)
        provider = try container.decode(String.self, forKey: .provider)
        modelName = try container.decode(String.self, forKey: .modelName)
        maxContextWindow = try container.decode(Int.self, forKey: .maxContextWindow)
        occurredAt = try container.decode(Date.self, forKey: .occurredAt)
        harness = try container.decodeIfPresent(HarnessIdentity.self, forKey: .harness)
        parentSessionID = try container.decodeIfPresent(String.self, forKey: .parentSessionID)
        nativeSession = try container.decodeIfPresent(NativeSessionReference.self, forKey: .nativeSession)
        countsFromStart = try container.decodeIfPresent(Bool.self, forKey: .countsFromStart) ?? true
        isReplay = try container.decodeIfPresent(Bool.self, forKey: .isReplay) ?? false
    }
}

/// Token counts on a turn event are per-turn increments. `currentContextTokens` is a snapshot of the prompt size.
public struct TurnAppended: Codable, Sendable, Equatable {
    public let sessionID: String
    public let modelName: String
    public let inputTokens: Int
    public let outputTokens: Int
    public let cacheHitTokens: Int
    public let currentContextTokens: Int
    public let occurredAt: Date
    /// The record's own id within its harness. Repeats from branched, resumed or sub-agent writes
    /// must not be counted twice, so the store de-duplicates on it inside a session tree.
    public let eventID: String?
    /// The harness's cumulative cost for the session at this turn, at its own list prices. The
    /// store books only the increase. Claude Code's `totalCostUSD` is this figure, and it is not
    /// the bill when the session is routed to a different provider.
    public let harnessReportedCostUSD: Double?
    /// The amount the provider billed for this turn, when the record carried one.
    public let turnProviderReportedUSD: Double?
    /// The amount the harness itself computed for this turn, when the record carried one. pi writes
    /// this on every message, so a turn the local price table cannot price is still not free.
    public let turnHarnessReportedUSD: Double?
    /// The provider that billed this turn, when known (e.g. `"openrouter"`, `"deepseek"`).
    /// Nil when the source cannot say or the turn predates per-turn provider tracking.
    public let provider: String?
    /// True when the harness marks the turn as ended. A transcript turn end is not a host-reported
    /// approval, so the store uses it only to settle the agent to idle.
    public let awaitsUser: Bool
    /// The context window the record reported for this turn, when it names one.
    public let maxContextWindow: Int?
    /// True on the last turn drained as part of an initial replay, so replay state can settle.
    public let endsReplay: Bool

    enum CodingKeys: String, CodingKey {
        case sessionID
        case modelName
        case inputTokens
        case outputTokens
        case cacheHitTokens
        case currentContextTokens
        case occurredAt
        case eventID
        case harnessReportedCostUSD
        case turnProviderReportedUSD
        case turnHarnessReportedUSD
        case provider
        case awaitsUser
        case maxContextWindow
        case endsReplay
    }

    public init(
        sessionID: String,
        modelName: String,
        inputTokens: Int,
        outputTokens: Int,
        cacheHitTokens: Int,
        currentContextTokens: Int,
        occurredAt: Date,
        eventID: String? = nil,
        harnessReportedCostUSD: Double? = nil,
        turnProviderReportedUSD: Double? = nil,
        turnHarnessReportedUSD: Double? = nil,
        provider: String? = nil,
        awaitsUser: Bool = false,
        maxContextWindow: Int? = nil,
        endsReplay: Bool = false
    ) {
        self.sessionID = sessionID
        self.modelName = modelName
        self.inputTokens = inputTokens
        self.outputTokens = outputTokens
        self.cacheHitTokens = cacheHitTokens
        self.currentContextTokens = currentContextTokens
        self.occurredAt = occurredAt
        self.eventID = eventID
        self.harnessReportedCostUSD = harnessReportedCostUSD
        self.turnProviderReportedUSD = turnProviderReportedUSD
        self.turnHarnessReportedUSD = turnHarnessReportedUSD
        self.provider = provider
        self.awaitsUser = awaitsUser
        self.maxContextWindow = maxContextWindow
        self.endsReplay = endsReplay
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        sessionID = try container.decode(String.self, forKey: .sessionID)
        modelName = try container.decode(String.self, forKey: .modelName)
        inputTokens = try container.decode(Int.self, forKey: .inputTokens)
        outputTokens = try container.decode(Int.self, forKey: .outputTokens)
        cacheHitTokens = try container.decode(Int.self, forKey: .cacheHitTokens)
        currentContextTokens = try container.decode(Int.self, forKey: .currentContextTokens)
        occurredAt = try container.decode(Date.self, forKey: .occurredAt)
        eventID = try container.decodeIfPresent(String.self, forKey: .eventID)
        harnessReportedCostUSD = try container.decodeIfPresent(Double.self, forKey: .harnessReportedCostUSD)
        turnProviderReportedUSD = try container.decodeIfPresent(Double.self, forKey: .turnProviderReportedUSD)
        turnHarnessReportedUSD = try container.decodeIfPresent(Double.self, forKey: .turnHarnessReportedUSD)
        provider = try container.decodeIfPresent(String.self, forKey: .provider)
        awaitsUser = try container.decodeIfPresent(Bool.self, forKey: .awaitsUser) ?? false
        maxContextWindow = try container.decodeIfPresent(Int.self, forKey: .maxContextWindow)
        endsReplay = try container.decodeIfPresent(Bool.self, forKey: .endsReplay) ?? false
    }
}

/// A host's explicit verdict on a run. A turn end alone is not one of these.
public struct RunOutcome: Codable, Sendable, Equatable {
    public enum Kind: String, Codable, Sendable, Equatable {
        case succeeded
        case failed
        case cancelled
    }

    public let sessionID: String
    public let kind: Kind
    public let occurredAt: Date

    public init(sessionID: String, kind: Kind, occurredAt: Date) {
        self.sessionID = sessionID
        self.kind = kind
        self.occurredAt = occurredAt
    }
}

public enum TranscriptActivity: String, Codable, Sendable {
    case working, waitingForYou, idle
}

public enum TailerEvent: Codable, Sendable, Equatable {
    case sessionAppeared(SessionDescriptor)
    case turnAppended(TurnAppended)
    case runOutcome(RunOutcome)
    case status(sessionID: String, activity: TranscriptActivity, occurredAt: Date)
    case sessionEnded(sessionID: String, occurredAt: Date)
}

public struct WorkerDescriptor: Identifiable, Codable, Sendable, Equatable {
    public let id: String
    public let provider: String
    public let modelName: String
    public let projectPath: String
    public let parentSessionID: String?
    public let occurredAt: Date
    /// A proxy worker is not a harness: it is whatever program pointed its base URL at True Sight.
    public let harness: HarnessIdentity?
    /// SHA-256 hex prefix of the API key used by this worker, when available.
    public let keyFingerprint: String?

    public init(
        id: String,
        provider: String,
        modelName: String,
        projectPath: String,
        parentSessionID: String?,
        occurredAt: Date,
        harness: HarnessIdentity? = nil,
        keyFingerprint: String? = nil
    ) {
        self.id = id
        self.provider = provider
        self.modelName = modelName
        self.projectPath = projectPath
        self.parentSessionID = parentSessionID
        self.occurredAt = occurredAt
        self.harness = harness
        self.keyFingerprint = keyFingerprint
    }
}

/// Token counts on usage events are per-request increments. `currentContextTokens` is the prompt size of that request.
/// `reportedCostUSD` is the provider's own exact cost for the call when it reports one; it is
/// authoritative and needs no local price table.
public struct ProxyUsage: Codable, Sendable, Equatable {
    public let workerID: String
    public let provider: String
    public let modelName: String
    public let inputTokens: Int
    public let outputTokens: Int
    public let cacheHitTokens: Int
    public let currentContextTokens: Int
    public let occurredAt: Date
    public let reportedCostUSD: Double?
    /// SHA-256 hex prefix of the API key used for this request, when available.
    public let keyFingerprint: String?

    public init(
        workerID: String,
        provider: String,
        modelName: String,
        inputTokens: Int,
        outputTokens: Int,
        cacheHitTokens: Int,
        currentContextTokens: Int,
        occurredAt: Date,
        reportedCostUSD: Double? = nil,
        keyFingerprint: String? = nil
    ) {
        self.workerID = workerID
        self.provider = provider
        self.modelName = modelName
        self.inputTokens = inputTokens
        self.outputTokens = outputTokens
        self.cacheHitTokens = cacheHitTokens
        self.currentContextTokens = currentContextTokens
        self.occurredAt = occurredAt
        self.reportedCostUSD = reportedCostUSD
        self.keyFingerprint = keyFingerprint
    }
}

public enum ProxyEvent: Codable, Sendable, Equatable {
    case workerAppeared(WorkerDescriptor)
    case usage(ProxyUsage)
}

public enum BalanceUpdate: Codable, Sendable, Equatable {
    case loaded(AccountBalance)
    case unavailable(provider: String, lastPolledAt: Date)
}
