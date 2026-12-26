<p align="center">
  <img src="App/TrueSightMenuBarApp/Brand/AppIcon.svg?v=lookout" width="112" alt="True Sight’s violet eye with a lime pupil">
</p>

<h1 align="center">True Sight</h1>

<p align="center">
  Monitor Claude Code, Codex, Antigravity and pi from your Mac’s menu bar.<br>
  Free and open source. Requires macOS 14 or later.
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
  <a href="#development"><img src="https://img.shields.io/badge/macOS-14%2B-black" alt="macOS 14 or newer"></a>
  <a href="#development"><img src="https://img.shields.io/badge/Swift-6-A86BD6" alt="Swift 6"></a>
  <a href="LICENSE"><img src="https://img.shields.io/badge/license-Apache%202.0-03C37B" alt="License Apache 2.0"></a>
</p>

<picture>
  <source media="(prefers-reduced-motion: reduce)" srcset="screenshots/tour-still.png">
  <img src="screenshots/tour.gif" width="100%" alt="True Sight tour showing a working session, a project with three workers, and token usage by workspace">
</picture>

<p align="center">
  <a href="screenshots/working.png">Single session</a> ·
  <a href="screenshots/agents.png">All agents</a> ·
  <a href="screenshots/filtered.png">Filtered workspace</a> ·
  <a href="screenshots/usage.png">Token usage</a>
</p>

## What’s running?

You start a refactor in one project and a test run in another. When a session needs an answer, the menu bar bolt turns into a warning triangle. Click it to see which agent is waiting and jump back to its session or project folder.

- **Agents** groups workers under each project and puts waiting sessions first. If work goes quiet, you’ll see *Possibly stalled*.
- **Usage** shows token counts, cache hits and how much of each model’s context window is left.
- **Spend** estimates today’s cost by agent and workspace. Connect DeepSeek or OpenRouter to see your prepaid balance.

Drag the popover away from the menu bar to keep it open beside your editor. True Sight is read-only. You answer questions and approve commands in the original session.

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

> **Status** · The [v0.1.0 release](https://github.com/aditya-sathish-rao/true-sight/releases/tag/v0.1.0) includes four tools. [Build from source](#development) for OpenCode, GitHub Copilot CLI and Claude Code permission alerts.

| Tool | Available in | Setup |
| --- | --- | --- |
| Claude Code, Codex, Antigravity and pi | v0.1.0 and source | Start a session on this Mac. True Sight finds it automatically. |
| GitHub Copilot CLI | Source | Automatic. Shows token counts without converting Copilot credits to dollars. |
| OpenCode V2 | Source | Install the [local plugin](integrations/opencode/README.md#manual-installation) and restart OpenCode. |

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

<details>
<summary>How True Sight detects questions and stalled sessions</summary>

True Sight recognizes structured requests for input. It can miss questions written only in prose. A pause in activity can mean the model is still reasoning, so check the session before intervening.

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

## Private by default

Monitoring runs on your Mac. You don’t need a provider key to follow local sessions. True Sight reads session metadata such as workspace paths, model names, timestamps and token counts. It doesn’t save prompts, responses, tool arguments or command output.

Balance checks and the local proxy are optional. Provider keys are stored in the macOS Keychain. The app runs outside the Mac App Store because it needs access to local session files and the process table.

<details>
<summary>Track DeepSeek and OpenRouter workers through the local proxy</summary>

### Local proxy

DeepSeek and OpenRouter workers can route through a local pass-through proxy at `127.0.0.1:8899`, with exact routed model IDs and per-key caps. Point a worker at the proxy by setting its base URL, for example `OPENAI_BASE_URL=http://127.0.0.1:8899/deepseek` or `http://127.0.0.1:8899/openrouter`. The proxy forwards the worker's own credentials untouched and only reads the usage figures from the response.

</details>

## Development

Use macOS 14 or later, Xcode with Swift 6 and [Homebrew](https://brew.sh/). Local builds don’t require a paid Apple Developer account.

```sh
git clone https://github.com/aditya-sathish-rao/true-sight.git
cd true-sight
brew install xcodegen
make run
```

`make run` generates the Xcode project, builds True Sight and launches it in the menu bar. Use `make stop` to quit. To work in Xcode, run `make project`, open `TrueSight.xcodeproj` and choose **TrueSight** on **My Mac**. Regenerate the project after changing `project.yml`.

**Known limitation** · Live desktop widget data is unavailable in local builds. Use the menu bar or floating panel to follow active sessions.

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

Run the OpenCode plugin tests with Node.js 24 or later.

```sh
node --test integrations/opencode/test/*.test.ts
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

<details>
<summary>Fonts and licensing</summary>

### Fonts

The app and widget bundle the variable Geist Sans font (SIL Open Font License 1.1, from [vercel/geist-font](https://github.com/vercel/geist-font)) and Fira Code (SIL Open Font License 1.1, from [tonsky/FiraCode](https://github.com/tonsky/FiraCode)). Each licence text ships next to its font in `App/TrueSightMenuBarApp/Fonts/` and `Widget/TrueSightWidget/Fonts/`. The family names come from the `TrueSightCore` design tokens, `TrueSightTypography.sansFamilyName` and `TrueSightTypography.monoFamilyName`.

</details>

<details>
<summary>Packaging a local build</summary>

Run `ALLOW_UNSIGNED_RELEASE=1 make release` to build a universal DMG for local testing. Don’t distribute this image. See the [release script](scripts/release.sh) for signing options and the [Homebrew cask](Casks/true-sight.rb) for the published version and checksum.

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
