import Foundation

public enum AgentStatus: Codable, Sendable, Equatable {
    case working
    case waitingForYou
    case stalled(since: Date)
    case compacting
    case idle(since: Date)
    case finished(since: Date)
    case failed(since: Date)
    case cancelled(since: Date)
    case inactive(since: Date?)
    case noSignal

    public var needsYou: Bool {
        switch self {
        case .stalled, .waitingForYou, .failed:
            true
        default:
            false
        }
    }

    public var symbol: String {
        switch self {
        case .working: "bolt.fill"
        case .waitingForYou: "hand.raised.fill"
        case .stalled: "exclamationmark.triangle.fill"
        case .compacting: "arrow.down.and.line.horizontal.and.arrow.up"
        case .idle: "pause.fill"
        case .finished: "checkmark.circle.fill"
        case .failed: "xmark.octagon.fill"
        case .cancelled: "slash.circle"
        case .inactive: "minus.circle"
        case .noSignal: "bolt.slash"
        }
    }

    /// True only for a host-confirmed success.
    public var isFinished: Bool {
        if case .finished = self { return true }
        return false
    }

    /// A terminal outcome ends a run. Activity starts a new one.
    public var isTerminalOutcome: Bool {
        switch self {
        case .finished, .failed, .cancelled:
            true
        default:
            false
        }
    }

    private enum CodingKeys: String, CodingKey {
        case working, waitingForYou, stalled, compacting, idle
        case finished, failed, cancelled, inactive, noSignal, done
    }

    private enum PayloadKeys: String, CodingKey {
        case since
    }

    /// The shape the snapshot has always used: a keyed object with one case and its payload.
    /// A snapshot written before the six-state model reads its old `done` case as Inactive.
    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        if container.contains(.done) {
            self = .inactive(since: nil)
            return
        }
        if let simple = Self.simpleStatus(in: container) {
            self = simple
            return
        }
        if let dated = try Self.datedStatus(in: container) {
            self = dated
            return
        }
        throw DecodingError.dataCorrupted(
            .init(codingPath: decoder.codingPath, debugDescription: "Unknown agent status")
        )
    }

    private static func simpleStatus(
        in container: KeyedDecodingContainer<CodingKeys>
    ) -> AgentStatus? {
        if container.contains(.working) { return .working }
        if container.contains(.waitingForYou) { return .waitingForYou }
        if container.contains(.compacting) { return .compacting }
        if container.contains(.noSignal) { return .noSignal }
        return nil
    }

    private static func datedStatus(
        in container: KeyedDecodingContainer<CodingKeys>
    ) throws -> AgentStatus? {
        if container.contains(.stalled) {
            return .stalled(since: try date(.since, from: container, key: .stalled))
        }
        if container.contains(.idle) {
            return .idle(since: try date(.since, from: container, key: .idle))
        }
        if container.contains(.finished) {
            return .finished(since: try date(.since, from: container, key: .finished))
        }
        if container.contains(.failed) {
            return .failed(since: try date(.since, from: container, key: .failed))
        }
        if container.contains(.cancelled) {
            return .cancelled(since: try date(.since, from: container, key: .cancelled))
        }
        if container.contains(.inactive) {
            let nested = try container.nestedContainer(keyedBy: PayloadKeys.self, forKey: .inactive)
            return .inactive(since: try nested.decodeIfPresent(Date.self, forKey: .since))
        }
        return nil
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .working:
            try container.encode([String: String](), forKey: .working)
        case .waitingForYou:
            try container.encode([String: String](), forKey: .waitingForYou)
        case .stalled(let since):
            try Self.encode(since: since, in: &container, key: .stalled)
        case .compacting:
            try container.encode([String: String](), forKey: .compacting)
        case .idle(let since):
            try Self.encode(since: since, in: &container, key: .idle)
        case .finished(let since):
            try Self.encode(since: since, in: &container, key: .finished)
        case .failed(let since):
            try Self.encode(since: since, in: &container, key: .failed)
        case .cancelled(let since):
            try Self.encode(since: since, in: &container, key: .cancelled)
        case .inactive(let since):
            var nested = container.nestedContainer(keyedBy: PayloadKeys.self, forKey: .inactive)
            try nested.encodeIfPresent(since, forKey: .since)
        case .noSignal:
            try container.encode([String: String](), forKey: .noSignal)
        }
    }

    private static func encode(
        since: Date,
        in container: inout KeyedEncodingContainer<CodingKeys>,
        key: CodingKeys
    ) throws {
        var nested = container.nestedContainer(keyedBy: PayloadKeys.self, forKey: key)
        try nested.encode(since, forKey: .since)
    }

    private static func date(
        _ payloadKey: PayloadKeys,
        from container: KeyedDecodingContainer<CodingKeys>,
        key: CodingKeys
    ) throws -> Date {
        let nested = try container.nestedContainer(keyedBy: PayloadKeys.self, forKey: key)
        return try nested.decode(Date.self, forKey: payloadKey)
    }
}
