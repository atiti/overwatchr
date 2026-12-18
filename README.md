# overwatchr

[![CI](https://github.com/atiti/overwatchr/actions/workflows/ci.yml/badge.svg)](https://github.com/atiti/overwatchr/actions/workflows/ci.yml)
[![Release](https://github.com/atiti/overwatchr/actions/workflows/release.yml/badge.svg)](https://github.com/atiti/overwatchr/actions/workflows/release.yml)
[![License](https://img.shields.io/github/license/atiti/overwatchr)](./LICENSE)
[![macOS 13+](https://img.shields.io/badge/macOS-13%2B-black)](https://www.apple.com/macos/)
[![Swift](https://img.shields.io/badge/Swift-5.10%2B-orange)](https://www.swift.org/)

overwatchr is a native macOS menu bar utility for terminal-based AI agents. It watches for turns that need a human, keeps a queue in the menu bar, and jumps you back to the right terminal tab before your attention gets shredded.

It is built with Swift, SwiftUI, and native macOS APIs only. No Electron. No tmux dependency. No Hammerspoon.

## Positioning Snapshot

- Core promise: never miss agent handoffs and recover focus instantly to the right terminal tab.
- Primary users: solo builders and small engineering teams running multiple local terminal agents.
- Secondary users: devrel and AI-heavy product teams that demo or operate parallel agent workflows.

## Screenshots

<p align="center">
  <img src="./Assets/screenshots/widget-queue.png" alt="Overwatchr queue widget showing active agent alerts" width="46%" />
  <img src="./Assets/screenshots/widget-idle.png" alt="Overwatchr settings panel with shortcut and sound controls" width="46%" />
</p>

## Why it exists

When Codex, Claude Code, OpenCode, or other terminal agents are running in parallel, the hard part is not starting them. It is noticing the exact moment one of them needs you, then getting back to the correct tab fast.

overwatchr gives you:

- a menu bar queue of live agent pings
- a global jump shortcut you can change in settings
- a hold-to-talk voice shortcut for dictating into the focused app with Azure Speech
- native terminal focusing for Ghostty, iTerm, and Terminal.app
- local `seen` behavior so opened alerts drop out until the next new event
- hook installers for Codex CLI, Claude Code, and OpenCode

### Agent progress overlay

In the menu bar popover, open **Settings → App → Agent progress overlay** to show short updates from local top-level Codex sessions. Up to three glass cards appear in the upper-right corner of the display you are working on. Each session keeps one card, which disappears after about nine seconds. Hover to hold the stack while you read. Click a card to expand it into the full, formatted message, and click again to collapse it. The cards are silent and never take keyboard focus.

Overwatchr reads Codex assistant messages from the local session directory. The overlay is off by default.

### AgentRoute subscription usage

If you route agents through [AgentRoute](https://github.com/atiti/agent-router), open **Settings → AgentRoute → Subscription usage** to add a Subscriptions card to the popover. It lists GPT and Claude accounts and the configured Grok subscription, with quota windows, usage, and resets where AgentRoute provides them. Accounts that hit their routing limit, use stale data, or need a fresh sign-in are marked.

**Menu bar summary**, on by default once usage is enabled, puts the active account of each provider next to the icon, for example `GPT 73%` and `Claude 78%`, each with a small bar. It uses the busiest window of that account.

Overwatchr runs `agentroute account list --json` and `agentroute capacity status --json` every five minutes and when you open the popover, if the last read is more than a minute old. Grok usage may be unavailable when its bridge or quota telemetry is unavailable. API-billed backends are not shown as subscriptions. It looks for `agentroute` on `PATH` and in `~/.agentroute/bin`; set `OVERWATCHR_AGENTROUTE_BIN` to use another location. The option is off by default.

## Install

One-line install:

```bash
curl -fsSL https://raw.githubusercontent.com/atiti/overwatchr/main/install.sh | bash
```

One-line install plus user-wide hook setup:

```bash
curl -fsSL https://raw.githubusercontent.com/atiti/overwatchr/main/install.sh | INSTALL_HOOKS=1 bash
```

By default, the installer:

- puts the CLI in `/usr/local/bin` if writable, otherwise `~/.local/bin`
- installs `Overwatchr.app` into `/Applications` if writable, otherwise `~/Applications`
- leaves hook config untouched unless you opt into `INSTALL_HOOKS=1`

From a local checkout:

```bash
./install.sh
```

If you only want the CLI:

```bash
INSTALL_APP=0 ./install.sh
```

If you want release artifacts without installing:

```bash
scripts/build_app_bundle.sh
```

## Quick Start

1. Install the app and launch `Overwatchr.app`.
2. Grant Accessibility access so terminal focusing works reliably.
3. Install hooks for the tools you use:

```bash
overwatchr hooks install all --scope user
overwatchr shell install --shell zsh
```

That sets up:

- Codex CLI via `~/.codex/config.toml` and `~/.codex/hooks.json`
- Claude Code via `~/.claude/settings.json`
- OpenCode via `~/.config/opencode/plugins/overwatchr.js`
- interactive shell title syncing via `~/.config/overwatchr/shell.zsh`

## Voice Input

Overwatchr can dictate into the currently focused app. In settings, save an Azure Speech key, set the Speech resource region such as `eastus`, and optionally adjust the locale list. Then hold the voice shortcut, speak, and release to insert the transcription.

Defaults:

- Voice shortcut: `⌃⌥⌘Space`
- Provider: Azure Speech Services short-audio recognition
- Locales: `en-US` by default, or comma-separated candidates such as `en-US,hu-HU` for automatic best-result selection
- Submit phrase mode: strips terminal phrases such as `press enter` and sends Return

The Azure Speech key is stored in Keychain. For development runs launched from a shell, these environment variables are also recognized:

```bash
AZURE_SPEECH_KEY=...
AZURE_SPEECH_REGION=eastus
AZURE_SPEECH_ENDPOINT=https://your-resource.cognitiveservices.azure.com
```

Voice input requires Microphone permission to capture audio and Accessibility permission to paste text and send Return.

Project-local setup also works:

```bash
overwatchr hooks install all --scope project
```

## First 10 Minutes

Use this loop to validate that setup is complete and jump-back behavior works end to end.

1. Install and launch:

```bash
curl -fsSL https://raw.githubusercontent.com/atiti/overwatchr/main/install.sh | bash
```

2. In macOS Settings, allow Accessibility for `Overwatchr.app`.
3. Install hooks and shell sync:

```bash
overwatchr hooks install all --scope user
overwatchr shell install --shell zsh
```

4. Trigger deterministic test alerts:

```bash
overwatchr alert --agent onboarding-smoke --project first-run --terminal ghostty --title "onboarding smoke"
overwatchr error --agent onboarding-smoke --project first-run --terminal ghostty --title "error path smoke"
```

5. Confirm success criteria:

- the menu bar queue count increases after the test events
- selecting an alert (or pressing your global shortcut) jumps to the expected terminal tab
- focused alerts disappear from queue as `seen`

## If activation fails

- Accessibility denied: reopen macOS Settings -> Privacy & Security -> Accessibility, enable `Overwatchr.app`, then relaunch app.
- Hooks missing/stale: rerun `overwatchr hooks install all --scope user` and verify your hook files in `~/.codex`, `~/.claude`, or `~/.config/opencode`.
- Shell title sync missing: run `overwatchr shell install --shell zsh`, restart shell, then retry test alert.
- Unsupported terminal: use Ghostty, iTerm, or Terminal.app; other terminals may emit events but cannot be focused reliably.

## Manual CLI Usage

You can also write events directly:

```bash
overwatchr alert --agent copy --project landing --terminal ghostty --title "landing:copy"
overwatchr error --agent api --project backend --terminal iTerm2 --title "backend:api"
overwatchr done --agent copy --project landing
```

Events are appended to `~/.overwatchr/events.jsonl`.

Queue behavior:

- `alert` and `error` create or refresh an active alert for that agent
- if the stopping session is already frontmost, overwatchr records the event but auto-marks it seen so you do not get a redundant queue item
- opening an alert marks it `seen` locally, so it disappears until a newer event arrives
- `done` clears it from the active stream
- alerts from a previous macOS boot are ignored because their terminal sessions no longer exist
- optional alert chime lives in the menu bar settings pane

Maintenance commands:

```bash
overwatchr events stats
overwatchr events compact
overwatchr events prune --older-than 30d
```

`compact` keeps the latest event per agent and writes a timestamped backup. `prune` drops older history while preserving the latest known event for every agent.

## Hook Bridge

overwatchr includes a native bridge for hook-enabled tools:

```bash
overwatchr hook-run codex
overwatchr hook-run claude
overwatchr hook-run opencode
```

You usually do not call these by hand. The generated hook configs call them for you.

## Supported Terminals

- Ghostty
- iTerm
- Terminal.app

Overwatchr now prefers exact `tty` session matching for iTerm and Terminal.app when the hook process can see a controlling terminal, then falls back to title matching. Ghostty still uses Accessibility window matching plus the `Window` menu fallback because its scripting surface is more limited.

For Ghostty and other terminals that honor standard OSC title sequences, install the shell integration too:

```bash
overwatchr shell install --shell zsh
```

That keeps `OVERWATCHR_TITLE` and the terminal tab title aligned to the current project directory, and appends a short terminal suffix like `ttys099` when available so same-project tabs stay distinguishable.

## Development

```bash
swift build
swift test
swift run overwatchr-app
scripts/build_app_bundle.sh
```

The repository layout is:

- `App/`: menu bar app
- `CLI/`: `overwatchr` executable
- `Core/`: shared queue, store, focus, hook, and installer logic
- `scripts/`: build and smoke helpers
- `Tests/OverwatchrCoreTests/`: unit tests

## Release Flow

- CI builds and tests on macOS via [`.github/workflows/ci.yml`](./.github/workflows/ci.yml)
- Tagged releases package the CLI and app via [`.github/workflows/release.yml`](./.github/workflows/release.yml)
- release tags should use `v*`, for example `v0.1.0`
- tagged GitHub releases require Developer ID signing and notarization secrets; the workflow fails rather than publishing a Gatekeeper-blocked app
- required release secrets are `MACOS_CODESIGN_IDENTITY`, `MACOS_CERTIFICATE_P12_BASE64`, `MACOS_CERTIFICATE_PASSWORD`, `APPLE_ID`, `APPLE_TEAM_ID`, and `APPLE_APP_SPECIFIC_PASSWORD`
- local signed builds use `CODESIGN_IDENTITY`; notarization can use either `NOTARY_KEYCHAIN_PROFILE` or direct Apple ID credentials

Local signed release example:

```bash
CODESIGN_IDENTITY="Developer ID Application: Example, Inc. (TEAMID1234)" \
APPLE_ID="dev@example.com" \
APPLE_TEAM_ID="TEAMID1234" \
APPLE_APP_SPECIFIC_PASSWORD="xxxx-xxxx-xxxx-xxxx" \
VERSION=0.2.1 \
scripts/build_app_bundle.sh
```

## Roadmap

- more hook targets
- better terminal title inference
- optional richer notifications beyond the menu bar

## Contributing

Bug reports, hook integrations, terminal support fixes, and installer hardening are all welcome. See [`CONTRIBUTING.md`](./CONTRIBUTING.md).

## Zellij and AgentRoute

Alerts can include `zellij_session`, `zellij_pane_id`, and (for managed Codex chats)
`zellij_thread_id`. Focus validates the live pane, selects it through Zellij's CLI,
then raises its outer terminal window. Zellij 0.45.1+ must be installed. Old events
remain compatible. Alerts are not auto-acknowledged merely because another pane in
the same terminal is frontmost.

Standalone hooks detect `ZELLIJ_SESSION_NAME` and `ZELLIJ_PANE_ID`. With AgentRoute's
`ar` cockpit, hooks running in the shared owner read per-chat addresses from
`$AGENTROUTE_HOME/shared-server/<CODEX_HOME hash>/zellij-targets/`. Start/attach with
`ar` to record the outer terminal's name and TTY. Keep its board running to receive
mid-turn approval/input notifications; ordinary turn completion uses Codex Stop hooks.

For other producers:

```sh
overwatchr alert --agent example --terminal ghostty --tty /dev/ttys012 \
  --zellij-session agentroute --zellij-pane-id 3
```

The release workflow can also build a signed, notarized installation artifact with
a numeric `version` input through workflow_dispatch. This does not publish a release.
