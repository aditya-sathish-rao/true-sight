# Adding a Transcript Adapter

This guide explains how to add a new coding harness (such as Gemini CLI or Cursor) to `TrueSightIngestTailer`.

## 1. Register the harness in `TrueSightCore`

Open `Packages/TrueSightCore/Sources/TrueSightCore/Billing.swift` and add a case to `HarnessIdentity.Kind` (along with its display `name`), if it is not already present:

```swift
public enum Kind: String, Codable, Sendable, Equatable, CaseIterable {
    case claudeCode = "claude-code"
    case piAgent = "pi"
    case codex
    case antigravity
    case opencode
    case copilotCLI = "copilot-cli"
    case geminiCLI = "gemini-cli" // new harness
    case generic
```

`HarnessIdentity.Kind` is part of `TrueSightCore`, so only add cases; do not rename or remove existing ones.

## 2. Add the source kind and default root

Open `Packages/TrueSightIngestTailer/Sources/TrueSightIngestTailer/TranscriptSource.swift`:

1. Add a case to `TranscriptSourceKind` and map it in `TranscriptSourceKind.harnessKind`.
2. Add a default root URL property (for example `defaultGeminiCLIRoot`) and a factory helper (for example `TranscriptSource.geminiCLI(root:)`).
3. Include the new source in `TranscriptSource.defaults`.

## 3. Implement the adapter and reader

Create `Packages/TrueSightIngestTailer/Sources/TrueSightIngestTailer/<Name>Source.swift` with two types:

- `<Name>Adapter: TranscriptSourceAdapter` - exposes `info: TranscriptSourceInfo`, `discover(now:)` (typically using `SourceScanner` and a `SourceLayout` helper), and `makeReader(sessionID:)`.
- `<Name>Reader: TranscriptFileReader` - implements `mutating func ingest(line: Data, at date: Date) -> SourceEntry`.

### Strict privacy rule

`Decodable` structs in your reader must declare **only** metadata and token/cost fields (such as `timestamp`, `model`, `cwd`, `sessionId`, `usage`, `cost`, and record/parent IDs). Never declare content-bearing keys such as `content`, `prompt`, `text`, `arguments`, or `output` in `Decodable` models. `JSONDecoder` skips unmapped keys, so prompt, response, and tool-output text never enters memory.

### Implementation notes

- Use `TranscriptTimestamp.parse(_:)` and `TokenCount.int(in:forKey:)` from `SourceAdapter.swift`.
- Keep any cross-line state (such as current model, `projectPath`, `harnessVersion`, or previous cumulative token totals) as properties on your `TranscriptFileReader` struct so the tailer never re-reads earlier bytes.
- Set `SourceCapabilities` accurately. If a harness does not report USD cost, set `providesCost: false` and return `.locallyEstimated(...)` or `.unavailable` in `TurnCost` rather than inventing numbers.
- Set `eventID` on `SourceTurn` when the log format includes a record ID so repeated writes are deduplicated.
- Set `awaitsUser` on `SourceTurn` only when the record itself says the agent stopped and is waiting on the user, for example a completed step with no pending tool call. The tailer clears the flag for any session that names a parent, so a sub-agent transcript never shows Waiting for you.

## 4. Wire the tailer and write tests

1. Open `Packages/TrueSightIngestTailer/Sources/TrueSightIngestTailer/TranscriptTailer.swift` and add the new `TranscriptSourceKind` case to `TranscriptTailer.adapter(for:pricing:clock:)`.
2. Add deterministic Swift Testing (`import Testing`) fixtures and tests in `Packages/TrueSightIngestTailer/Tests/TrueSightIngestTailerTests/<Name>TailerTests.swift` using `TailerFixture` and an injected clock. Cover:
   - Partial lines split across two writes
   - File truncation / rotation
   - Resuming from saved `TailerCheckpoint` byte offsets
   - Duplicate event deduplication
   - Multi-line state (such as model or workspace metadata appearing before token usage)
3. Run lint and the full test suite from the repo root:

```sh
make lint && make test
```
