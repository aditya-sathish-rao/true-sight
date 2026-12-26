import Dispatch
import Foundation
import TrueSightCore

/// A byte offset the tailer resumes from the first time it sees a transcript file.
public struct TailerCheckpoint: Codable, Sendable, Equatable {
    public let path: String
    public let offset: UInt64

    public init(path: String, offset: UInt64) {
        self.path = path
        self.offset = offset
    }
}

/// Tuning points for transcript tailing.
public enum TailerDefaults {
    /// A session is ended once its transcript has had no new bytes for this long.
    public static let sessionEndedIdleSeconds: TimeInterval = 600

    static let sweepSeconds: TimeInterval = 2
    /// Copilot emits permission requests before its automatic approval decision, so a request
    /// only becomes a human wait after this short confirmation window.
    static let permissionConfirmationSeconds: TimeInterval = 2
    static let transcriptExtension = "jsonl"
    static let subagentsDirectory = "subagents"
}

/// Carries the single event stream a consumer iterates.
final class TailerEventSink: Sendable {
    let stream: AsyncStream<TailerEvent>
    private let continuation: AsyncStream<TailerEvent>.Continuation

    init() {
        let (stream, continuation) = AsyncStream<TailerEvent>.makeStream()
        self.stream = stream
        self.continuation = continuation
    }

    func publish(_ event: TailerEvent) {
        continuation.yield(event)
    }

    func finish() {
        continuation.finish()
    }
}

/// Watches one transcript file for writes through a `DispatchSource`.
///
/// `@unchecked Sendable` is safe because the only stored value is a `DispatchSource`,
/// which is thread-safe, and the type has no mutable Swift state. `cancel` is idempotent.
final class TranscriptFileWatcher: @unchecked Sendable {
    private let source: DispatchSourceFileSystemObject

    init?(path: String, onChange: @escaping @Sendable () -> Void) {
        let descriptor = open(path, O_EVTONLY)
        guard descriptor >= 0 else { return nil }
        let source = DispatchSource.makeFileSystemObjectSource(
            fileDescriptor: descriptor,
            eventMask: [.write, .extend, .delete, .rename, .revoke],
            queue: .global(qos: .utility)
        )
        source.setEventHandler(handler: onChange)
        source.setCancelHandler { close(descriptor) }
        source.resume()
        self.source = source
    }

    func cancel() {
        source.cancel()
    }
}

/// What the tailer keeps for one transcript file.
struct FileState {
    let sourceKind: TranscriptSourceKind
    /// The provider family that bills this session. A source that names it per record updates it
    /// as records arrive; it is never the harness name.
    var provider: String
    let transport: HarnessIdentity.Transport
    let sessionID: String
    var parentSessionID: String?
    var projectPath: String?
    var harnessVersion: String?
    /// The host-native reference for exact targeting, when the source supplies one.
    var nativeSession: NativeSessionReference?
    /// The context window reported by the source itself, when it names one.
    var modelContextWindow: Int?
    /// The last model named on a turn, so a re-published appearance still describes the session.
    var lastModelName: String?
    var lastUsageAt: Date?
    var question: SourceActivity?
    var pendingPermissions: [String: PendingPermission] = [:]
    var reader: any TranscriptFileReader
    var offset: UInt64
    var pending: Data
    var fileNumber: UInt64?
    var appeared: Bool
    var ended: Bool
    var lastActivity: Date
    var cost: SessionCostAccumulator
    /// Record ids already counted. A branched or resumed write can repeat an id, and the same
    /// tokens must never be added twice.
    var seenEventIDs: Set<String>
    /// True when the tailer started at the beginning of the transcript rather than at a resume offset.
    var countsFromStart: Bool
    var appearanceDirty: Bool
    /// True until the turns read from an initial replay have all been published.
    var replaying: Bool
}
