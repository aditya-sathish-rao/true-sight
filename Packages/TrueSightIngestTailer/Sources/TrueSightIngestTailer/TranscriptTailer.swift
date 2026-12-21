import Foundation
import TrueSightCore

/// Tails the configured transcript sources and publishes immutable events.
///
/// Each source adapter says where its files live, what a line means and what it can supply. One
/// JSONL file is one session. Each file keeps its own byte offset and its unterminated trailing
/// line, so a write only decodes the bytes that arrived since the last read and a line split
/// across two writes is joined before it is parsed.
///
/// Tool blocks expose structural metadata only. No prompt, response text, arguments or tool output are decoded.
public actor TranscriptTailer: SessionTailing {
    public static let defaultRoot = TranscriptSource.defaultClaudeCodeRoot

    public static let bundledPricing: PricingTable =
        (try? PricingTable.bundled()) ?? PricingTable(models: [:])

    private let adapters: [any TranscriptSourceAdapter]
    let pricing: PricingTable
    private let clock: @Sendable () -> Date
    let sink = TailerEventSink()
    let infoByKind: [TranscriptSourceKind: TranscriptSourceInfo]
    private var initialOffsets: [String: UInt64]
    let initialCheckpoints: [String: TailerCheckpoint]
    var files: [String: FileState] = [:]
    private var watchers: [String: TranscriptFileWatcher] = [:]
    /// Record id to the session that wrote it, so a sidechain turn can name its parent session.
    var messageOwners: [String: String] = [:]
    /// Session id to the parent turn it named before that turn's session was known.
    var unresolvedParentUUIDs: [String: String] = [:]
    private var sweepTask: Task<Void, Never>?
    private var isMonitoring = false

    /// What each configured source is, including what it can and cannot supply.
    public nonisolated let sources: [TranscriptSourceInfo]

    /// - Parameters:
    ///   - sources: The transcript sources to read. The default is every harness True Sight supports;
    ///     pass a single source, pointed at a test directory, to tail one harness in isolation.
    ///   - checkpoints: Offsets saved by a previous tailer, so an app restart resumes instead of replaying.
    ///   - pricing: The table that supplies each model's context window and a locally estimated cost.
    ///   - clock: Injected so idle sessions and ended detection are deterministic in tests.
    public init(
        sources: [TranscriptSource] = TranscriptSource.defaults,
        checkpoints: [TailerCheckpoint] = [],
        pricing: PricingTable = TranscriptTailer.bundledPricing,
        clock: @escaping @Sendable () -> Date = { Date() }
    ) {
        self.init(
            adapters: sources.map { TranscriptTailer.adapter(for: $0, pricing: pricing, clock: clock) },
            checkpoints: checkpoints,
            pricing: pricing,
            clock: clock
        )
    }

    /// Takes adapters directly, so a source that is not shipped yet can be tailed in a test.
    init(
        adapters: [any TranscriptSourceAdapter],
        checkpoints: [TailerCheckpoint] = [],
        pricing: PricingTable = TranscriptTailer.bundledPricing,
        clock: @escaping @Sendable () -> Date = { Date() }
    ) {
        self.adapters = adapters
        self.sources = adapters.map(\.info)
        self.infoByKind = Dictionary(adapters.map { ($0.info.kind, $0.info) }) { first, _ in first }
        self.pricing = pricing
        self.clock = clock
        self.initialOffsets = Dictionary(
            checkpoints.map { ($0.path, $0.offset) },
            uniquingKeysWith: { _, latest in latest }
        )
        self.initialCheckpoints = Dictionary(
            checkpoints.map { ($0.path, $0) },
            uniquingKeysWith: { _, latest in latest }
        )
    }

    private static func adapter(
        for source: TranscriptSource,
        pricing: PricingTable,
        clock: @escaping @Sendable () -> Date
    ) -> any TranscriptSourceAdapter {
        switch source.kind {
        case .claudeCode:
            ClaudeCodeAdapter(root: source.root, pricing: pricing, now: clock)
        case .piAgent:
            PiSessionAdapter(root: source.root, pricing: pricing, now: clock)
        case .antigravity:
            AntigravityAdapter(root: source.root, pricing: pricing, now: clock)
        case .codex:
            CodexAdapter(root: source.root, pricing: pricing, now: clock)
        case .opencode:
            OpenCodeAdapter(root: source.root, now: clock)
        case .copilotCLI:
            CopilotCLIAdapter(root: source.root, now: clock)
        }
    }

    /// Returns the event stream and starts watching. The stream is created once and shared.
    public nonisolated func events() -> AsyncStream<TailerEvent> {
        Task { await self.start() }
        return sink.stream
    }

    /// Starts the sweep that catches new files and files that have gone quiet.
    public func start() {
        guard !isMonitoring else { return }
        isMonitoring = true
        sweepTask = Task { [weak self] in
            while !Task.isCancelled {
                guard let self else { return }
                await self.refresh()
                try? await Task.sleep(for: .seconds(TailerDefaults.sweepSeconds))
            }
        }
    }

    /// Stops watching and completes the event stream.
    public func shutdown() {
        sweepTask?.cancel()
        sweepTask = nil
        isMonitoring = false
        for watcher in watchers.values {
            watcher.cancel()
        }
        watchers.removeAll()
        sink.finish()
    }

    /// Reads new bytes from every source and publishes what changed.
    public func refresh() {
        let now = clock()
        var discovered: [SourceFile] = []
        var seen = Set<String>()

        for adapter in adapters {
            for file in adapter.discover(now: now) {
                discovered.append(file)
                seen.insert(file.path)
                read(file, from: adapter, now: now)
            }
        }

        for path in Array(files.keys) where !seen.contains(path) {
            if let removed = files.removeValue(forKey: path) {
                forgetIndexEntries(forSession: removed.sessionID)
            }
            cancelWatcher(for: path)
        }

        publishRestoredWaits()
        confirmCandidatePermissions(now: now)
        resolvePendingParents()
        endIdleSessions(now: now)
        updateWatchers(discovered, now: now)
    }

    private struct SessionSeed {
        var projectPath: String?
        var provider: String
        var harnessVersion: String?
        var model: String?
        var nativeSession: NativeSessionReference?
    }

    private func makeState(
        for file: SourceFile,
        from adapter: any TranscriptSourceAdapter,
        now: Date
    ) -> FileState {
        var reader = adapter.makeReader(sessionID: file.sessionID)
        let offset = initialOffset(for: file, now: now)
        let seed = sessionSeed(
            for: file,
            reader: &reader,
            offset: offset,
            now: now,
            adapter: adapter
        )
        var state = FileState(
            sourceKind: adapter.info.kind,
            provider: seed.provider,
            transport: adapter.info.capabilities.transport.harnessTransport,
            sessionID: file.sessionID,
            parentSessionID: file.parentSessionID,
            projectPath: seed.projectPath,
            harnessVersion: seed.harnessVersion,
            nativeSession: seed.nativeSession,
            modelContextWindow: nil,
            lastModelName: seed.model,
            reader: reader,
            offset: offset,
            pending: Data(),
            fileNumber: file.fileNumber,
            appeared: false,
            ended: false,
            lastActivity: min(file.modificationDate, now),
            cost: SessionCostAccumulator(),
            seenEventIDs: [],
            countsFromStart: offset == 0,
            appearanceDirty: false,
            replaying: offset == 0
        )
        if initialCheckpoints[file.path] != nil {
            restoreActivityState(for: file, offset: offset, from: adapter, into: &state, now: now)
        }
        return state
    }

    private func sessionSeed(
        for file: SourceFile,
        reader: inout any TranscriptFileReader,
        offset: UInt64,
        now: Date,
        adapter: any TranscriptSourceAdapter
    ) -> SessionSeed {
        var seed = SessionSeed(
            projectPath: nil,
            provider: adapter.info.provider,
            harnessVersion: nil,
            model: nil,
            nativeSession: Self.defaultNativeSession(kind: adapter.info.kind, sessionID: file.sessionID)
        )
        // Sessions resumed from EOF or a checkpoint skip line 1, where pi and Codex record `cwd`.
        // Seed metadata from the first line without emitting any turn.
        guard offset > 0 else { return seed }
        let resumed = reader.prepareForResume(from: file.url, offset: offset)
        seed.projectPath = resumed.projectPath
        if let resumedProvider = resumed.provider { seed.provider = resumedProvider }
        seed.harnessVersion = resumed.harnessVersion
        seed.model = resumed.modelName ?? resumed.activity?.model ?? resumed.turn?.model
        if let recorded = resumed.nativeSession, !recorded.value.isEmpty {
            seed.nativeSession = recorded
        }
        guard let headerLine = Self.firstLine(of: file.url) else { return seed }
        let entry = reader.ingest(line: headerLine, at: now)
        if seed.projectPath == nil { seed.projectPath = entry.projectPath }
        if let entryProvider = entry.provider { seed.provider = entryProvider }
        if seed.harnessVersion == nil { seed.harnessVersion = entry.harnessVersion }
        if seed.model == nil {
            seed.model = entry.activity?.model ?? entry.modelName ?? entry.turn?.model
        }
        if let recorded = entry.nativeSession, !recorded.value.isEmpty {
            seed.nativeSession = recorded
        }
        return seed
    }

    /// A source's own file identity is the native reference until a record names a better one.
    static func defaultNativeSession(
        kind: TranscriptSourceKind,
        sessionID: String
    ) -> NativeSessionReference? {
        guard !sessionID.isEmpty else { return nil }
        let host: NativeSessionReference.Host
        switch kind {
        case .claudeCode: host = .claudeCode
        case .piAgent: host = .piAgent
        case .codex: host = .codexCLI
        case .antigravity: host = .antigravity
        case .opencode, .copilotCLI: host = .generic
        }
        return NativeSessionReference(host: host, kind: .id, value: sessionID)
    }

    private static func firstLine(of url: URL) -> Data? {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? handle.close() }
        var line = Data()
        while true {
            guard let chunk = try? handle.read(upToCount: 65_536), !chunk.isEmpty else {
                return line.isEmpty ? nil : line
            }
            if let newline = chunk.firstIndex(of: 0x0A) {
                line.append(chunk[chunk.startIndex..<newline])
                return line
            }
            line.append(chunk)
        }
    }

    /// A recently written transcript is read from the start so its first turn is visible at
    /// launch. An older transcript is tailed from its end instead of replaying its history.
    private func initialOffset(for file: SourceFile, now: Date) -> UInt64 {
        if let saved = initialOffsets[file.path] {
            return saved
        }
        let age = now.timeIntervalSince(file.modificationDate)
        return age < TailerDefaults.sessionEndedIdleSeconds ? 0 : file.size
    }
}

extension TranscriptTailer {
    private func endIdleSessions(now: Date) {
        for path in files.keys.sorted() {
            guard
                var state = files[path],
                state.appeared,
                !state.ended,
                state.pendingPermissions.isEmpty,
                state.candidatePermissions.isEmpty,
                state.question == nil,
                now.timeIntervalSince(state.lastActivity) >= TailerDefaults.sessionEndedIdleSeconds
            else { continue }
            state.ended = true
            files[path] = state
            sink.publish(.sessionEnded(sessionID: state.sessionID, occurredAt: now))
        }
    }

    private func updateWatchers(_ discovered: [SourceFile], now: Date) {
        let idleWindow = TailerDefaults.sessionEndedIdleSeconds
        for file in discovered {
            let isRecent = now.timeIntervalSince(file.modificationDate) < idleWindow
            let shouldWatch = isRecent && files[file.path]?.ended != true
            if shouldWatch {
                if watchers[file.path] == nil {
                    startWatcher(for: file.path)
                }
            } else {
                cancelWatcher(for: file.path)
            }
        }
    }

    private func startWatcher(for path: String) {
        guard
            let watcher = TranscriptFileWatcher(
                path: path,
                onChange: { [weak self] in
                    guard let self else { return }
                    Task { await self.refresh() }
                })
        else { return }
        watchers[path] = watcher
    }

    private func cancelWatcher(for path: String) {
        watchers.removeValue(forKey: path)?.cancel()
    }
}

extension TranscriptTailer {
    /// Reads the bytes that arrived since the last look, holding an unterminated line for the next
    /// write instead of parsing half of it.
    func read(_ file: SourceFile, from adapter: any TranscriptSourceAdapter, now: Date) {
        var state = files[file.path] ?? makeState(for: file, from: adapter, now: now)
        if let previous = state.fileNumber, let current = file.fileNumber, previous != current {
            // The file was replaced, so the saved offset points into a different file.
            rewind(&state, with: adapter)
        }
        if let current = file.fileNumber {
            state.fileNumber = current
        }
        if file.size < state.offset {
            // The file was truncated; read it again from the start.
            rewind(&state, with: adapter)
        }
        if file.size > state.offset, let data = read(from: file.url, offset: state.offset) {
            state.offset += UInt64(data.count)
            state.lastActivity = now
            state.pending.append(data)
            drain(&state, now: now)
        }
        files[file.path] = state
    }

    private func rewind(_ state: inout FileState, with adapter: any TranscriptSourceAdapter) {
        state.question = nil
        state.pendingPermissions = [:]
        state.candidatePermissions = [:]
        state.lastActivityDate = nil
        state.offset = 0
        state.pending = Data()
        state.reader = adapter.makeReader(sessionID: state.sessionID)
        state.countsFromStart = true
        if state.appeared {
            state.appearanceDirty = true
        }
    }
}
