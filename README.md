<p align="center">
  <img src="App/TrueSightMenuBarApp/Brand/AppIcon.svg?v=lookout" width="176" alt="True Sight’s violet eye with a lime pupil">
</p>

<h1 align="center">True Sight</h1>

<p align="center">
  A free, open-source macOS menu bar app for keeping track of coding agents.<br>
  See who needs an answer, what’s still running and how much you’ve spent today.
</p>

<p align="center">
  <a href="https://github.com/aditya-sathish-rao/true-sight/releases/latest">Download for Mac</a> ·
  <a href="#install">Install</a> ·
  <a href="#supported-tools">Supported tools</a> ·
  <a href="#private-by-default">Privacy</a> ·
  <a href="#development">Build from source</a> ·
  <a href="#contributing">Contribute</a>
</p>

<p align="center">
  <a href="https://github.com/aditya-sathish-rao/true-sight/actions/workflows/ci.yml"><img src="https://github.com/aditya-sathish-rao/true-sight/actions/workflows/ci.yml/badge.svg?branch=main&event=push" alt="CI status"></a>
  <a href="#platform"><img src="https://img.shields.io/badge/macOS-14%2B-black" alt="macOS 14 or newer"></a>
  <a href="#platform"><img src="https://img.shields.io/badge/Swift-6-A86BD6" alt="Swift 6"></a>
  <a href="LICENSE"><img src="https://img.shields.io/badge/license-Apache%202.0-03C37B" alt="License Apache 2.0"></a>
</p>

<p align="center">
  <a href="screenshots/agents.png"><img src="screenshots/agents.png" width="35%" alt="Six coding agents grouped under Antigravity and firstmate, with workers nested under each parent"></a>
  &nbsp;
  <a href="screenshots/usage.png"><img src="screenshots/usage.png" width="43%" alt="Token throughput over 30 minutes, cache hits by workspace and context usage by agent"></a>
</p>

> **Status** · [v0.1.0](https://github.com/aditya-sathish-rao/true-sight/releases/tag/v0.1.0) is an early release for macOS 14 and later. OpenCode, GitHub Copilot CLI and Claude Code permission alerts require a [source build](#development). Desktop widget setup is still in progress.

## When a session needs you

Start a coding session and look for the bolt in your menu bar. When an agent asks a question, the bolt changes to a triangle. Click it to see the waiting session at the top of the list. Select the row to return to the session or open its project folder.

True Sight is read-only. You answer questions and approve commands in the tool you started them in.

| In the menu bar | What you can check |
| --- | --- |
| Agents | Which workers belong to each project, who’s waiting and which sessions may have stalled |
| Usage | Token counts, cache hits and how close each agent is to its context limit |
| Spend | Today’s estimated cost by agent or project, plus optional DeepSeek and OpenRouter balances |

Drag the popover away from the menu bar to keep it open while you work. You can also turn on notifications for questions and depleted balances.

<details>
<summary>See a single agent and a filtered workspace</summary>

<p align="center">
  <a href="screenshots/working.png"><img src="screenshots/working.png" width="51%" alt="Gemini working in Antigravity with 30% of its context used"></a>
  &nbsp;
  <a href="screenshots/filtered.png"><img src="screenshots/filtered.png" width="31%" alt="Antigravity selected to show one orchestrator and its three workers"></a>
</p>

</details>

## Install

[Download the DMG](https://github.com/aditya-sathish-rao/true-sight/releases/latest), drag **True Sight** to **Applications** and open it. Look for the bolt in the menu bar. There’s no Dock icon.

The current release is ad-hoc signed and hasn’t been notarized. If macOS blocks it, verify that you downloaded it from this repository before choosing **System Settings > Privacy & Security > Open Anyway**.

<details>
<summary>Install with Homebrew</summary>

```sh
brew tap aditya-sathish-rao/true-sight https://github.com/aditya-sathish-rao/true-sight.git
brew install --cask aditya-sathish-rao/true-sight/true-sight
```

If Homebrew asks you to trust the cask, [review it](Casks/true-sight.rb) before running `brew trust --cask aditya-sathish-rao/true-sight/true-sight` and retrying the install.

</details>

<details>
<summary>Install with curl</summary>

The [install script](scripts/install.sh) downloads the DMG, verifies its SHA-256 checksum and copies the app to Applications.

```sh
curl -fsSL https://raw.githubusercontent.com/aditya-sathish-rao/true-sight/main/scripts/install.sh | bash
```

</details>

## Supported tools

| Tool | Setup |
| --- | --- |
| Claude Code | Automatic. [Permission alerts](#optional-claude-code-permission-alerts) need the source build and a notification hook. |
| Codex, Antigravity and pi | Start a session on this Mac. True Sight finds it automatically. |
| GitHub Copilot CLI | Source build. Reads local session events and shows token counts. Copilot credits have no dollar estimate. |
| OpenCode | Source build. Install the [local plugin](#opencode-plugin) and restart OpenCode. |

<details>
<summary>Set up Claude Code permission alerts</summary>

### Optional Claude Code permission alerts

To show **Waiting for you** when Claude Code sends a permission notification, merge this into `~/.claude/settings.json`. If `hooks.Notification` already exists, append the matcher to its array. Restart Claude Code. Remove just this matcher to disable it.

```json
{
  "hooks": {
    "Notification": [
      {
        "matcher": "permission_prompt",
        "hooks": [
          {
            "type": "command",
            "command": "p=$(/usr/bin/plutil -extract transcript_path raw -o - - 2>/dev/null) && [ -f \"$p\" ] && /usr/bin/touch \"$p.true-sight-wait\" || :"
          }
        ]
      }
    ]
  }
}
```

Claude usually sends the notification after about six seconds. The hook updates an empty marker beside the transcript. It saves no message content and makes no permission decisions. True Sight clears the wait on the next tool result or newer activity. A long-running tool can still appear to be waiting until its result arrives.

</details>

### OpenCode plugin

For OpenCode V2, put all three plugin files in the same directory.

```sh
mkdir -p ~/.config/opencode/plugins/true-sight
for file in index.ts normalize.ts writer.ts; do
  curl -fsSL "https://raw.githubusercontent.com/aditya-sathish-rao/true-sight/main/integrations/opencode/$file" \
    -o "$HOME/.config/opencode/plugins/true-sight/$file"
done
```

Restart OpenCode. To install manually, copy `index.ts`, `normalize.ts` and `writer.ts` from [integrations/opencode](integrations/opencode) to `~/.config/opencode/plugins/true-sight/`. The plugin writes one metadata-only JSONL file per session under `~/Library/Application Support/True Sight/opencode/`. Remove it at any time:

```sh
rm -rf ~/.config/opencode/plugins/true-sight
```

True Sight never modifies OpenCode or Copilot CLI settings automatically.

## Desktop widget

The widget is in development. The v0.1.0 build can be missing from the widget gallery. The source build registers a sandboxed extension. With `make run`, expect a placeholder. Live widget data requires a shared App Group container, which local builds don’t use.

| Size | What it shows |
| --- | --- |
| Small | Working agents and workspace count, or the first agent waiting for you |
| Medium | Up to four agents in priority order and provider balances |
| Large | The agent tree and a seven-day spend chart |

Right-click the desktop, choose **Edit Widgets** and search for **True Sight**. With a shared container, you can follow one workspace or all of them. macOS schedules refreshes. For the latest activity, open the menu bar.

## Private by default

True Sight reads local session files for workspace paths, session IDs, model names, timestamps, permission events and token counts. It doesn’t save prompts, responses, tool arguments or command output. The desktop widget makes no network requests.

Provider balances and the local proxy are optional. Keys stay in the macOS Keychain. The proxy listens on `127.0.0.1` and forwards requests to the provider you configure. The [OpenCode plugin](integrations/opencode) writes only session metadata.

## How it works

True Sight combines local session updates, optional proxy usage and provider balances in one state store. The menu bar and popover update live. In builds with a shared App Group, the widget reads a snapshot on macOS’s refresh schedule.

<details>
<summary>Agent states and how True Sight detects them</summary>

### Agents and harnesses

- **Transcript tailing for coding harnesses**: Claude Code, Codex, Antigravity, pi, OpenCode and GitHub Copilot CLI. Claude Code sub-agent trees are nested under their parents. OpenCode needs the small metadata-only plugin described above; the other adapters work automatically.
- **Structured question detection**: True Sight reads calls such as `AskUserQuestion`, `request_user_input`, `ask_question` and `ask_user_question`. A matching reply or newer activity clears the wait. A verified Herdr pane can also report a blocked prompt. A missing pane retires a wait raised by Herdr. A failed poll leaves the state unchanged.
- **Confirmed outcomes**: Codex `task_complete`, Claude Code `result` with subtype `success`, OpenCode explicit failure or cancellation, and Copilot CLI `session.error` or `abort` report their outcomes. Explicit outcomes are preserved even when token usage is missing. Replayed events cannot overwrite confirmed outcomes. Resuming work starts a fresh stall window without adding tokens.
- **Direct session navigation**: every row offers the most precise verified destination: a Codex Desktop thread by `codex://threads/<thread-id>`, a unique Herdr pane matched by its native `agent_session` reference, a verified parent session, a known running host app, then the project folder. A folder, pane title or provider alone never identifies a session.
- **Provider-independent rules**: these rules work independently of the underlying AI provider, including DeepSeek and OpenRouter.

Ordinary pi stops, Antigravity planner responses without tool calls, Claude Code turn endings, OpenCode `session.idle` and Copilot CLI `assistant.turn_end` settle to Idle. Explicit permission requests show Waiting for you until a matching resolution arrives; Copilot permission requests wait through a short confirmation window so automatic approvals never trigger a false alert. A proxy-only request supplies usage, so True Sight cannot infer a permission prompt or successful assignment from it. A question written only as prose is invisible to True Sight. pi and Antigravity still lack a reliable assignment-success signal in their existing transcripts, so ordinary turn endings remain Idle.

### Agent states

Each agent has one state. Its symbol, label and meter make the state readable without colour.

| State | Meaning |
| --- | --- |
| Working | Recent activity or resumed work within the stall threshold (120 seconds by default, configurable per model) |
| Waiting for you | Blocked on a permission prompt or a question |
| Possibly stalled | The agent remained Working without new evidence of progress for at least the threshold |
| Finished | The harness explicitly reported success |
| Failed | The harness reported a run error |
| Cancelled | The harness reported an interruption or cancellation |
| Compacting | Context is being summarised |
| Idle | Session open, nothing requested |
| Inactive | No new activity past the idle timeout, shown for 10 minutes |
| No signal | The proxy is down or logs are unreadable |

Sub-agents sit under their parent and never change the parent's state. Workspaces and agents that need attention always sort first.

</details>

<details>
<summary>Data sources, local proxy and Swift packages</summary>

### Local proxy

DeepSeek and OpenRouter workers can route through a local pass-through proxy at `127.0.0.1:8899`, with exact routed model IDs and per-key caps. Point a worker at the proxy by setting its base URL, for example `OPENAI_BASE_URL=http://127.0.0.1:8899/deepseek` or `http://127.0.0.1:8899/openrouter`. The proxy forwards the worker's own credentials untouched and only reads the usage figures from the response.

```
Claude Code  -> ~/.claude/projects/**/*.jsonl                        -> Pipeline A (transcript tailer)
Codex        -> ~/.codex/sessions/YYYY/MM/DD/rollout-*.jsonl         -> Pipeline A (transcript tailer)
Antigravity  -> ~/.gemini/antigravity/brain/*/.system_generated/logs -> Pipeline A (transcript tailer)
pi           -> ~/.pi/agent/sessions/**/*.jsonl                      -> Pipeline A (transcript tailer)
OpenCode     -> ~/Library/Application Support/True Sight/opencode/*.jsonl -> Pipeline A (OpenCode plugin + adapter)
Copilot CLI  -> ~/.copilot/session-state/*/events.jsonl            -> Pipeline A (transcript tailer)
Workers      -> 127.0.0.1:8899 (local proxy)                         -> Pipeline B (pass-through proxy) -> DeepSeek / OpenRouter
Balance APIs <- poll every 60s (configured API keys only)            -> Pipeline C (wallet poller)

Pipelines A, B, C -> TrueSightStateStore (actor) -> menu bar and popover (live, in-process)
                                             -> snapshot -> widget extension
```

- Menu bar and popover are fully live. They observe the state store directly, with no polling.
- Local builds write `~/Library/Application Support/True Sight/snapshot.json` outside the widget sandbox. When both targets have the shared App Group entitlement, the app writes the snapshot to the group container instead. The app writes at most once every five seconds and requests a widget reload at most once a minute. The widget requests another timeline after five minutes and labels snapshots older than five minutes with their age.

### Swift packages

Each package is a hard compile boundary with its own tests.

| Package | Responsibility |
| --- | --- |
| `TrueSightCore` | Domain models, design tokens, pricing table, formatting, cross-package protocols, sample fixtures |
| `TrueSightIngestTailer` | Incremental parsing of harness JSONL transcripts, sub-agent folder detection |
| `TrueSightIngestProxy` | Local pass-through HTTP proxy, usage extraction, process-to-workspace linking |
| `TrueSightWallets` | Balance polling for DeepSeek and OpenRouter accounts and named keys, retry and backoff |
| `TrueSightUI` | All shared SwiftUI views: the Fuse, agent rows, tabs, charts, balances card |
| `TrueSightStateStore` | The actor that merges all pipelines, detects stalls, sorts and totals |
| `TrueSightMenuBarApp` | App target: menu bar, settings, shortcut, notifications, snapshot writer |
| `TrueSightWidget` | Widget extension target, reads the snapshot only |


</details>

## Platform

True Sight runs on **macOS 14 Sonoma or later** and uses Swift 6 and SwiftUI. It is distributed outside the Mac App Store because it needs direct access to local harness directories (such as `~/.claude`) and the local process table, which the App Sandbox does not allow.

## Development

### Build from source

On macOS 14 or later, install Xcode and [Homebrew](https://brew.sh/). XcodeGen generates the project for local builds.

```sh
git clone https://github.com/aditya-sathish-rao/true-sight.git
cd true-sight
brew install xcodegen
make run
```

If `xcodebuild` reports that it requires Xcode, point it at the app:

```sh
sudo xcode-select -s /Applications/Xcode.app/Contents/Developer
```

<details>
<summary>Optional setup for contributors using coding agents</summary>

### Agent skills

Contributors using coding agents can install the required skills with Node.js and npx.

```sh
npx skills add dpearson2699/swift-ios-skills
npx skills add twostraws/swiftui-agent-skill --skill swiftui-pro
npx skills add dickwu/apple-design-skill
```

</details>

### Running the app

The Xcode project is generated from `project.yml` and is not committed. No simulator is needed.

From the terminal:

```sh
make run     # generate the project, build, and launch True Sight
make stop    # quit it
```

The app has no Dock icon. Look for the bolt in the menu bar and click it to open the popover. It keeps running until you choose Quit True Sight in the popover or run `make stop`.

From Xcode:

1. Run `make project`, then open `TrueSight.xcodeproj`.
2. Pick the `TrueSight` scheme and the `My Mac` destination, then press Run (Cmd+R).
3. Stopping the run in Xcode quits the app. To keep it running without Xcode open, use `make run`.

Local builds use **Sign to Run Locally**. The menu bar app reads local session files. The widget runs in its own sandbox. Run `make project` after changing `project.yml`. The bundle ID prefix lives in [Config/Base.xcconfig](Config/Base.xcconfig).

<details>
<summary>Configure a development team for signed builds</summary>

Create `Config/Local.xcconfig` locally and keep it out of Git.

```
CODE_SIGN_STYLE = Automatic
DEVELOPMENT_TEAM = YOURTEAMID
```

Run `make project` again.

</details>

### Fonts

The app and widget bundle the variable Geist Sans font (SIL Open Font License 1.1, from [vercel/geist-font](https://github.com/vercel/geist-font)) and Fira Code (SIL Open Font License 1.1, from [tonsky/FiraCode](https://github.com/tonsky/FiraCode)). Each licence text ships next to its font in `App/TrueSightMenuBarApp/Fonts/` and `Widget/TrueSightWidget/Fonts/`. The family names come from the `TrueSightCore` design tokens, `TrueSightTypography.sansFamilyName` and `TrueSightTypography.monoFamilyName`.

### Tests and checks

Only contributors running the lint and formatting checks need these tools.

```sh
brew install swiftlint swift-format
```

```sh
make test    # run the tests of every package and the widget
make lint    # SwiftLint and swift-format, zero warnings allowed
make format  # apply swift-format
```

<details>
<summary>Maintainer guide to signing and packaging</summary>

### Release build

`make release` builds a universal Release (Apple Silicon and Intel), signs `TrueSightWidget.appex` and `True Sight.app` with hardened runtime, wraps them in `build/TrueSight-<version>.dmg`, signs the DMG, notarizes and staples it, verifies Gatekeeper accepts it, and updates the [Homebrew cask](Casks/true-sight.rb) and install script with the version and SHA-256. Publishing requires a Developer ID Application certificate in your Keychain and notarization credentials stored under a `notarytool` Keychain profile. Credentials stay on the Mac and are never written to the repo.

```sh
# One time: list the installed Developer ID identity.
security find-identity -v -p codesigning

# One time: store notarization credentials in the Keychain.
xcrun notarytool store-credentials "truesight-notary" \
  --apple-id you@example.com --team-id TEAMID --password APP_SPECIFIC_PASSWORD

export DEVELOPER_ID_APP="Developer ID Application: Your Name (TEAMID)"
export NOTARY_PROFILE="truesight-notary"
./scripts/release.sh 0.1.0
```

Then create tag `v0.1.0`, upload `build/TrueSight-0.1.0.dmg` to that GitHub release, and commit the updated `Casks/true-sight.rb`. Users install with `brew tap aditya-sathish-rao/true-sight https://github.com/aditya-sathish-rao/true-sight.git` and `brew install true-sight`.

For an ad-hoc signed release without notarization, set `ADHOC_RELEASE=1`. This builds the DMG and updates the cask SHA-256, but direct DMG downloads will still require approval in System Settings > Privacy & Security. For a local test DMG only, set `ALLOW_UNSIGNED_RELEASE=1`; it is not distributable.

</details>

<details>
<summary>Product and engineering references</summary>

## Documentation

All product and engineering requirements live in [`docs/`](docs/). These files are read-only for every contributor and agent. See [Contributing](#contributing).

| File | Purpose |
| --- | --- |
| [`docs/Surge_PRD.docx`](docs/Surge_PRD.docx) | Product requirements: scope, behaviour, surfaces, definition of done |
| [`docs/Surge_TRD.docx`](docs/Surge_TRD.docx) | Technical requirements: architecture, packages, data model, testing, build plan |
| [`docs/surge-design-system.html`](docs/surge-design-system.html) | Visual and interaction reference |
| [`docs/surge.pdf`](docs/surge.pdf) | Original architecture blueprint |

Where documents disagree, the PRD wins. The TRD covers architecture where the PRD is silent, and the design file (v0.2) is the only visual and interaction reference. The menu bar itself is one compact template glyph; its accessibility label describes the running agents, how many need you, and today's spend.

</details>

## Contributing

[Report a bug](https://github.com/aditya-sathish-rao/true-sight/issues/new) with your macOS version, the coding tool you use and what you expected to see. Redact project paths and session IDs. Please leave out transcripts, credentials and private code.

Adding another coding tool? Start with the [adapter guide](CONTRIBUTING-ADAPTERS.md). For other changes, read the [contributor rules](AGENTS.md) and [task list](tasks/README.md). Keep each change to one package and its tests. Run `make test` and `make lint` before opening a pull request.

## License

[Apache 2.0](LICENSE).

<p align="center">
  <sub>Built with SwiftUI for macOS.</sub>
</p>
