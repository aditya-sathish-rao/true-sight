<p align="center">
  <img src="App/SurgeMenuBarApp/Brand/AppIcon.svg" width="128" alt="Surge app icon">
</p>

<h1 align="center">Surge</h1>

<p align="center">
  A native macOS menu bar app and desktop widget for live multi-agent swarms.<br>
  See which agents are working, waiting on you, stalled or finished - without leaving your menu bar.
</p>

<p align="center">
  <a href="#what-surge-shows">Features</a> ·
  <a href="#install">Install</a> ·
  <a href="#privacy--security">Privacy</a> ·
  <a href="#how-it-works">How it works</a> ·
  <a href="#development">Development</a> ·
  <a href="#contributing">Contributing</a>
</p>

<p align="center">
  <a href="https://github.com/aditya-sathish-rao/surge/actions/workflows/ci.yml"><img src="https://github.com/aditya-sathish-rao/surge/actions/workflows/ci.yml/badge.svg?branch=main&event=push" alt="CI status"></a>
  <a href="#platform"><img src="https://img.shields.io/badge/macOS-14%2B-black" alt="macOS 14 or newer"></a>
  <a href="#platform"><img src="https://img.shields.io/badge/Swift-6-orange" alt="Swift 6"></a>
  <a href="LICENSE"><img src="https://img.shields.io/badge/license-Apache%202.0-blue" alt="License Apache 2.0"></a>
</p>

> Status: in progress. The app, the widget and the six Swift packages are implemented and working. What remains is polish, end-to-end hardening and packaging. See [`tasks/`](tasks/).

Surge watches what your coding agents are doing right now: which ones are working, waiting on you, stalled or finished, how full each context window is, how fast tokens are flowing, and what today's run costs. It reads existing transcripts and local agent state as well as a local pass-through proxy. No hooks or harness configuration changes are required.

**What it is not**: Surge is not a 100-provider billing dashboard. It is built specifically for watching live multi-agent swarms from one native macOS window.

## What Surge shows

Every surface reads from the same state and the same design system.

| Surface | What it is |
| --- | --- |
| Menu bar item | One compact template glyph: `exclamationmark.triangle.fill` when any agent needs you, otherwise `bolt.fill`. Its VoiceOver label speaks the running agents, how many need you, and today's spend. Never animates. |
| Popover and panel | A 360pt dashboard with native macOS Light and Dark themes and three tabs: Agents, Usage and Spend. Drag it off the menu bar to detach it as a floating panel. |
| Desktop widget | One widget, "Surge", in Small, Medium and Large, adapting to Light and Dark appearances. Small answers "is anything wrong?". Medium lists the four most urgent agents plus plans/balances. Large shows the full agent tree, a 7-day spend chart and plans/balances. |
| Notifications | Opt-in only, apart from "waiting for you" and an empty balance. Routine state never notifies. |

### Agents and harnesses

- **Transcript tailing for coding harnesses**: Claude Code, Codex, Antigravity and pi, including sub-agent trees.
- **Six-state status model**: Working, Waiting for you, Stalled, Finished, Failed and Idle, plus Compacting, Cancelled, Inactive and No signal. Finished is green and only appears on a host-confirmed success; an ordinary turn end settles to Idle. A structured question or a verified blocked Herdr pane can raise Waiting for you.
- **Structured question detection**: Surge reads calls such as `AskUserQuestion`, `request_user_input`, `ask_question` and `ask_user_question`. A matching reply or newer activity clears the wait. A verified Herdr pane can also report a blocked prompt. A missing pane retires a wait raised by Herdr. A failed poll leaves the state unchanged.
- **Confirmed outcomes**: Codex `task_complete` and Claude Code `result` with subtype `success` confirm completion. Explicit outcomes are preserved even when token usage is missing. Replayed events cannot overwrite confirmed outcomes. Resuming work starts a fresh stall window without adding tokens.
- **Direct session navigation**: every row offers the most precise verified destination: a Codex Desktop thread by `codex://threads/<thread-id>`, a unique Herdr pane matched by its native `agent_session` reference, a verified parent session, a known running host app, then the project folder. A folder, pane title or provider alone never identifies a session.
- **Provider-independent rules**: these rules work independently of the underlying AI provider, including DeepSeek and OpenRouter.

Ordinary pi stops, Antigravity planner responses without tool calls and Claude Code turn endings settle to Idle. A proxy-only request supplies usage, so Surge cannot infer a permission prompt or successful assignment from it. A question written only as prose is invisible to Surge. pi and Antigravity still lack a reliable assignment-success signal in their existing transcripts, so ordinary turn endings remain Idle.

### Agent states

Every agent is in exactly one state. Each state is carried by a symbol, a word and a meter treatment, so it reads without colour.

| State | Meaning |
| --- | --- |
| Working | Recent activity or resumed work within the stall threshold (120 seconds by default, configurable per model) |
| Waiting for you | Blocked on a permission prompt or a question |
| Stalled | The agent remained Working without new evidence of progress for at least the threshold |
| Finished | The harness explicitly reported success |
| Failed | The harness reported a run error |
| Cancelled | The harness reported an interruption or cancellation |
| Compacting | Context is being summarised |
| Idle | Session open, nothing requested |
| Inactive | No new activity past the idle timeout, shown for 10 minutes |
| No signal | The proxy is down or logs are unreadable |

Sub-agents sit under their parent and never change the parent's state. Workspaces and agents that need attention always sort first.

### Usage, spend and balances

- Active agents and sub-agents, grouped by project workspace
- Token throughput: input, output and cache hit and miss
- Context window usage per agent, shown on the Fuse meter with markers at 70% and 90%
- Estimated spend per agent and workspace, calculated locally from a bundled pricing table
- Prepaid balance per provider account (DeepSeek and OpenRouter), polled every 60 seconds, plus subscription plan windows (Claude, Codex, Antigravity) showing burn and headroom against a budget you set

### Local proxy

DeepSeek and OpenRouter workers can route through a local pass-through proxy at `127.0.0.1:8899`, with exact routed model IDs and per-key caps. Point a worker at the proxy by setting its base URL, for example `OPENAI_BASE_URL=http://127.0.0.1:8899/deepseek` or `http://127.0.0.1:8899/openrouter`. The proxy forwards the worker's own credentials untouched and only reads the usage figures from the response.

## Install

### Build from source

Release builds are not published yet. Requires macOS 14 (Sonoma) or later, full Xcode, and `xcodegen`, `swiftlint`, and `swift-format`:

```sh
brew install xcodegen swiftlint swift-format
make run
```

See [Development](#development) for Xcode setup, signing, and tests.

### Release build

```sh
make release
```

`make release` builds a Release `Surge.app`, wraps it in `build/Surge-<version>.dmg` and prints the SHA-256. Set `DEVELOPER_ID_APP` to sign with a Developer ID, and `NOTARY_PROFILE` to notarize and staple the DMG. Development builds stay unsigned until the MVP. The Homebrew Cask that installs a published DMG lives in `Casks/surge.rb`; replace its `sha256 :no_check` with the printed SHA-256 when tagging a release.

## Privacy & Security

Surge is local-first. It reads metadata from local transcripts and a loopback-only proxy, and keeps API keys in the macOS Keychain.

> - **Keychain-only keys**: API keys live in the macOS Keychain, never in plist files, UserDefaults, or disk logs.
> - **`127.0.0.1`-only proxy**: The local pass-through proxy binds exclusively to loopback and is never reachable from the network.
> - **Zero prompt/response text decoded or stored**: Transcript and proxy parsers use metadata such as tool names, call IDs, token counts, model names and timestamps. They skip message text, arguments and tool output.
> - **Apache 2.0**: Open-source licensed under Apache 2.0.

### What Surge reads vs. never reads

| What Surge reads | What Surge never reads |
| --- | --- |
| Token counts (input, output, cache hit/miss) | Prompt text or system instructions |
| Model IDs, timestamps, and harness versions | Assistant responses or reasoning traces |
| Project workspace paths and session/parent IDs | Tool call arguments, file contents, or command output |
| Prepaid balance endpoints (for configured keys) | Unconfigured provider accounts or third-party telemetry |

## Platform

Surge is a **macOS 14 (Sonoma) or later** app, written in Swift 6 and SwiftUI. It is not an iOS or iPadOS app. It is distributed outside the Mac App Store because it needs direct access to local harness directories (such as `~/.claude`) and the local process table, which the App Sandbox does not allow.

## How it works

Three independent pipelines feed one in-process state store, which drives all three surfaces.

```
Claude Code  -> ~/.claude/projects/**/*.jsonl                        -> Pipeline A (transcript tailer)
Codex        -> ~/.codex/sessions/YYYY/MM/DD/rollout-*.jsonl         -> Pipeline A (transcript tailer)
Antigravity  -> ~/.gemini/antigravity/brain/*/.system_generated/logs -> Pipeline A (transcript tailer)
pi           -> ~/.pi/agent/sessions/**/*.jsonl                      -> Pipeline A (transcript tailer)
Workers      -> 127.0.0.1:8899 (local proxy)                         -> Pipeline B (pass-through proxy) -> DeepSeek / OpenRouter
Balance APIs <- poll every 60s (configured API keys only)            -> Pipeline C (wallet poller)

Pipelines A, B, C -> SurgeStateStore (actor) -> menu bar and popover (live, in-process)
                                             -> snapshot -> widget extension
```

- Menu bar and popover are fully live. They observe the state store directly, with no polling.
- The widget is a separate process with a system refresh budget. It only reads a small snapshot file the app writes to `~/Library/Application Support/Surge/snapshot.json`; once a signed build has the App Group entitlement the same file moves to the App Group container. Snapshot writes are debounced to every 5 seconds and widget reloads to at most once a minute. Running timers such as "Possibly stalled 3m 14s" tick on their own, and the widget says "Updated 2 min ago" when data is more than 5 minutes old.

### Swift packages

Each package is a hard compile boundary with its own tests.

| Package | Responsibility |
| --- | --- |
| `SurgeCore` | Domain models, design tokens, pricing table, formatting, cross-package protocols, sample fixtures |
| `SurgeIngestTailer` | Incremental parsing of harness JSONL transcripts, sub-agent folder detection |
| `SurgeIngestProxy` | Local pass-through HTTP proxy, usage extraction, process-to-workspace linking |
| `SurgeWallets` | Balance polling for DeepSeek and OpenRouter accounts and named keys, retry and backoff |
| `SurgeUI` | All shared SwiftUI views: the Fuse, agent rows, tabs, charts, balances card |
| `SurgeStateStore` | The actor that merges all pipelines, detects stalls, sorts and totals |
| `SurgeMenuBarApp` | App target: menu bar, settings, shortcut, notifications, snapshot writer |
| `SurgeWidget` | Widget extension target, reads the snapshot only |

## Development

### Requirements

- A Mac running macOS 14 or later
- Full Xcode (not only the command line tools), selected as the active developer directory
- Node.js, only to install the agent skills below
- XcodeGen, SwiftLint and swift-format: `brew install xcodegen swiftlint swift-format`

If `xcodebuild` reports that it requires Xcode, point it at the app:

```sh
sudo xcode-select -s /Applications/Xcode.app/Contents/Developer
```

### Agent skills

Agents working in this repo follow these skills for Swift and design quality. Install them once per machine:

```sh
npx skills add dpearson2699/swift-ios-skills
npx skills add twostraws/swiftui-agent-skill --skill swiftui-pro
npx skills add dickwu/apple-design-skill
```

### Running the app

The Xcode project is generated from `project.yml` and is not committed. No simulator is needed.

From the terminal:

```sh
make run     # generate the project, build, and launch Surge
make stop    # quit it
```

The app has no Dock icon. Look for the bolt in the menu bar and click it to open the popover. It keeps running until you choose Quit Surge in the popover or run `make stop`.

From Xcode:

1. Run `make project`, then open `Surge.xcodeproj`.
2. Pick the `Surge` scheme and the `My Mac` destination, then press Run (Cmd+R).
3. Stopping the run in Xcode quits the app. To keep it running without Xcode open, use `make run`.

Signing defaults to "Sign to Run Locally", which is enough to run the menu bar app and see the widget in the widget gallery. Local development stays unsigned until the MVP. When you are ready for a signed build, add your Apple ID in Xcode (Settings, Accounts), then create `Config/Local.xcconfig` (not committed) with:

```
CODE_SIGN_STYLE = Automatic
DEVELOPMENT_TEAM = YOURTEAMID
```

Run `make project` again. The bundle ID prefix is `SURGE_BUNDLE_ID_PREFIX` in `Config/Base.xcconfig`. To add the widget, right-click the desktop, choose Edit Widgets, and add Surge.

### Fonts

The app and widget bundle the variable Geist Sans font (SIL Open Font License 1.1, from [vercel/geist-font](https://github.com/vercel/geist-font)) and Fira Code (SIL Open Font License 1.1, from [tonsky/FiraCode](https://github.com/tonsky/FiraCode)). Each licence text ships next to its font in `App/SurgeMenuBarApp/Fonts/` and `Widget/SurgeWidget/Fonts/`. The family names come from the `SurgeCore` design tokens, `SurgeTypography.sansFamilyName` and `SurgeTypography.monoFamilyName`.

### Tests and checks

```sh
make test    # run the tests of every package and the widget
make lint    # SwiftLint and swift-format, zero warnings allowed
make format  # apply swift-format
```

## Documentation

All product and engineering requirements live in [`docs/`](docs/). These files are read-only for every contributor and agent. See [Contributing](#contributing).

| File | Purpose |
| --- | --- |
| [`docs/Surge_PRD.docx`](docs/Surge_PRD.docx) | Product requirements: scope, behaviour, surfaces, definition of done |
| [`docs/Surge_TRD.docx`](docs/Surge_TRD.docx) | Technical requirements: architecture, packages, data model, testing, build plan |
| [`docs/surge-design-system.html`](docs/surge-design-system.html) | Visual and interaction reference |
| [`docs/surge.pdf`](docs/surge.pdf) | Original architecture blueprint |

Where documents disagree, the PRD wins. The TRD covers architecture where the PRD is silent, and the design file (v0.2) is the only visual and interaction reference. The menu bar itself is one compact template glyph; its accessibility label describes the running agents, how many need you, and today's spend.

## Contributing

The full rules are in [`AGENTS.md`](AGENTS.md). To add support for a new coding harness, see [`CONTRIBUTING-ADAPTERS.md`](CONTRIBUTING-ADAPTERS.md).

In short:

- `docs/` is read-only. Never edit the PRD, TRD, design file or blueprint. If they are unclear or wrong, stop and ask.
- One package, one owner, one branch. A change touches one package and its tests. Frozen public APIs are additive only.
- Test business logic through public behaviour, not code structure.
- Commit messages are short, plain English about what changed and why. No co-author lines, no tool attribution.
- Code must follow the three skills above and pass lint with no warnings.

## License

[Apache 2.0](LICENSE).

<p align="center">
  <sub>Built with SwiftUI for macOS.</sub>
</p>
