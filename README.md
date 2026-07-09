# ClaudeControl

A native Swift menu-bar app that watches `~/.claude` sessions live.

## Install

```bash
git clone https://github.com/ravi2519/claude-control.git
cd claude-control
make install
```

This builds the binary, wraps it in a `.app` bundle, signs it, and installs to `~/Applications/`.

> Notifications require the `.app` bundle — the bare binary won't show them.

### Auto-start on login

Create `~/Library/LaunchAgents/dev.rranjan.claudecontrol.plist`:

```xml
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>Label</key>
    <string>dev.rranjan.claudecontrol</string>
    <key>ProgramArguments</key>
    <array>
        <string>/Users/YOUR_USERNAME/Applications/ClaudeControl.app/Contents/MacOS/ClaudeControl</string>
    </array>
    <key>RunAtLoad</key>
    <true/>
    <key>KeepAlive</key>
    <true/>
</dict>
</plist>
```

Replace `YOUR_USERNAME` with your macOS username (`echo $USER`), then load it:

```bash
launchctl load ~/Library/LaunchAgents/dev.rranjan.claudecontrol.plist
```

### Uninstall

```bash
launchctl unload ~/Library/LaunchAgents/dev.rranjan.claudecontrol.plist
rm ~/Library/LaunchAgents/dev.rranjan.claudecontrol.plist
rm -rf ~/Applications/ClaudeControl.app
```

### Run without installing

```bash
swift build -c release && .build/release/ClaudeControl &
```

Or use the Claude Code skill: `/claude-control`

---

## Architecture

```mermaid
flowchart TD
    subgraph FS["File System (~/.claude)"]
        F1["projects/*/[session].jsonl"]
        F2["statusline-costs.jsonl"]
        F3["stats-cache.json"]
    end

    subgraph Core["Core Layer"]
        SW["SessionWatcher\n(Timer @ 2s, @MainActor)"]
        NM["NotificationManager\n(NSUserNotificationCenter)"]
        SW -->|"isWaitingForUser"| NM
    end

    subgraph Models["Data Models"]
        CS["ClaudeSession\n(id, status, usage, tools)"]
        TU["TokenUsage\n(input/output/cache)"]
        RT["RecentTool\n(name, icon, label)"]
        US["UsageSummary\n(today/month/7d cost)"]
        CS --> TU
        CS --> RT
    end

    subgraph App["App Layer"]
        AD["AppDelegate\n(NSStatusItem, menu bar icon)"]
        PWC["PillWindowController\n(floating NSPanel)"]
    end

    subgraph UI["View Layer (SwiftUI)"]
        PV["PillView\n(compact ↔ expanded toggle)"]
        CB["CompactBarView\n(project, tool, tokens)"]
        EP["ExpandedPanelView\n(header + session list)"]
        SRV["SessionRowView\n(status, model, tools ring)"]
        UPV["UsagePanelView\n(cost & activity stats)"]

        PV --> CB
        PV --> EP
        EP --> SRV
        EP --> UPV
    end

    FS -->|"poll / parseFile()\nTask.detached"| SW
    SW -->|"@Published sessions\nCombine .sink"| AD
    SW -->|"@Published activeSessions\nusageSummary"| PWC
    SW --> CS
    SW --> US

    AD -->|"left-click / right-click"| PWC
    PWC --> PV
```

### Data Flow

1. **Polling** — `SessionWatcher` fires a timer every 2 s, spawns a background task to scan `~/.claude/projects/`.
2. **Parsing** — Each `.jsonl` file is parsed for `assistant`, `user`, `ai-title`, `mode`, `queue-operation` events. Results are cached by file-modification date.
3. **Reactive update** — `@Published` properties on `SessionWatcher` push changes via Combine to `AppDelegate` (menu bar icon/badge) and `PillWindowController` (pill UI).
4. **Rendering** — `PillView` switches between a compact single-line bar and a full expanded panel. `SessionRowView` shows per-session status, token ring, and last 6 tool calls. Sessions are collapsible (idle sessions start collapsed).
5. **Notifications** — When a session's last JSONL entry is an `assistant` message and the session is no longer live (>30 s since last write), `NotificationManager` fires a macOS notification (deduped per session turn).

### Why notifications require the .app bundle

`UNUserNotificationCenter` (the modern notification API) silently rejects authorization requests from apps launched via `launchd` without a proper bundle, even when ad-hoc signed. ClaudeControl uses `NSUserNotificationCenter` instead, which:

- Requires **no user permission prompt**
- Works from any process context including LaunchAgents
- Does **not** appear in System Settings → Notifications (by design)
- Is deprecated since macOS 11 but functional on all current macOS versions

Notifications fire when Claude finishes a response turn and is waiting for your input (session transitions from `live` → `active`). A `🤚` icon appears in the session row header as a visual indicator.

### Testing notifications

Create a fake session file with a past modification date to trigger a notification immediately:

```bash
mkdir -p ~/.claude/projects/-fake-test-notification
FAKE_ID=$(uuidgen | tr '[:upper:]' '[:lower:]')
FAKE_FILE=~/.claude/projects/-fake-test-notification/${FAKE_ID}.jsonl
printf '%s\n' \
  '{"type":"user","message":{"content":[{"type":"text","text":"test"}]}}' \
  '{"type":"assistant","message":{"model":"claude-sonnet-4-6","content":[{"type":"text","text":"Done!"}],"usage":{"input_tokens":1000,"output_tokens":20}}}' \
  > "$FAKE_FILE"
touch -t "$(date -v-35S '+%Y%m%d%H%M.%S')" "$FAKE_FILE"
# Notification fires within 2 seconds
```

Clean up after testing:

```bash
rm -rf ~/.claude/projects/-fake-test-notification
```
