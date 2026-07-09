---
name: claude-control
description: >
  Use this skill when the user says "deploy claude-control", "rebuild claude-control",
  "restart ClaudeControl", "update the pill", "reinstall ClaudeControl", or anything about
  killing, building, or installing the ClaudeControl menu-bar app.
user-invocable: true
allowed-tools: Bash
---

# ClaudeControl – Kill → Build → Relaunch via LaunchAgent

Kill any running instance, rebuild from source, then wait for the LaunchAgent to restart it automatically (KeepAlive is set).

## Steps

```bash
# 1. Kill running instance (silent if not running)
pkill -x ClaudeControl 2>/dev/null; sleep 0.4

# 2. Build + install into .app bundle (LaunchAgent points to ~/Applications/ClaudeControl.app)
make install 2>&1

# 3. Wait for LaunchAgent to restart it (KeepAlive handles this)
sleep 1
```

Run those three commands in order. Report build success/failure and confirm exactly one process is running with `pgrep -x ClaudeControl`. Do NOT manually launch the binary — the LaunchAgent will restart it automatically.
