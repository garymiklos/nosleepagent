#!/bin/bash
set -euo pipefail
DIR="$(cd "$(dirname "$0")" && pwd)"
LABEL="com.nosleepagent.daemon"
PLIST="/Library/LaunchDaemons/$LABEL.plist"
CMD_DIR="$HOME/.claude/commands"

# Tool-neutral state, shared by Claude Code and Codex hooks and read by the
# daemon. The mode and optional deadline are separate from agent activity.
STATE_DIR="$HOME/.nosleepagent"
ACTIVITY="$STATE_DIR/activity"
ENABLED="$STATE_DIR/enabled"

# The daemon runs as root, so its executable and log must live where only root
# can write — otherwise any local user could edit the script and get code run as
# root. /Library/Application Support is root-owned and not user-writable.
HELPER_DIR="/Library/Application Support/NoSleepAgent"
HELPER="$HELPER_DIR/nosleep.sh"
HELPER_LOG="$HELPER_DIR/nosleep.log"

chmod +x "$DIR/ctl.sh" "$DIR/build.sh"

# Build the menu bar indicator.
"$DIR/build.sh"

# Default to Automatic on first install. Don't seed the activity file: with no activity yet,
# the daemon correctly starts in the "let it sleep" state.
mkdir -p "$STATE_DIR"
[ -f "$ENABLED" ] || echo 1 > "$ENABLED"

# Merge the activity hooks into a tool's hook config. Claude Code (settings.json)
# and Codex (hooks.json) use the same nested shape under a top-level "hooks" key,
# so one routine handles both. JSON-aware + idempotent; backs up before changing.
# Every prompt and tool call refreshes the last-activity timestamp; there is
# deliberately no Stop hook, so a finished turn simply ages out of the window.
wire_hooks() {  # $1: hook-config json path, $2: activity file
  python3 - "$1" "$2" <<'PY'
import json, os, shlex, shutil, sys
path, activity = sys.argv[1], sys.argv[2]
touch = f"touch {shlex.quote(activity)}"
events = ["UserPromptSubmit", "PreToolUse", "PostToolUse"]
try:
    with open(path) as f: cfg = json.load(f)
except FileNotFoundError:
    cfg = {}
hooks = cfg.setdefault("hooks", {})
changed = False
for ev in events:
    arr = hooks.setdefault(ev, [])
    present = any(h.get("command") == touch
                 for grp in arr if isinstance(grp, dict)
                 for h in grp.get("hooks", []))
    if not present:
        arr.append({"hooks": [{"type": "command", "command": touch}]})
        changed = True
if changed:
    if os.path.exists(path): shutil.copy(path, path + ".bak")
    d = os.path.dirname(path)
    if d: os.makedirs(d, exist_ok=True)
    with open(path, "w") as f: json.dump(cfg, f, indent=2); f.write("\n")
    print(f"hooks: added to {path} (backup at {os.path.basename(path)}.bak)")
else:
    print(f"hooks: already present in {path}")
PY
}

wire_hooks "$HOME/.claude/settings.json" "$ACTIVITY"   # Claude Code
wire_hooks "$HOME/.codex/hooks.json"     "$ACTIVITY"   # Codex

# Install the /nosleep Claude Code command, pointed at this checkout's ctl.sh.
# (Codex has no equivalent; use ./ctl.sh there.)
mkdir -p "$CMD_DIR"
cat > "$CMD_DIR/nosleep.md" <<CMD_EOF
---
description: Control NoSleepAgent (auto, awake [duration], pause [duration], status)
allowed-tools: Bash($DIR/ctl.sh:*)
---
!\`$DIR/ctl.sh \$ARGUMENTS\`

Summarize the selected mode and observed sleep state in one short line. Mention any pending change or error.
CMD_EOF

# The daemon flips a root-only power setting (pmset disablesleep), so it must run
# as root via a LaunchDaemon.
echo "Installing the system daemon (requires sudo)…"

# Copy the daemon into a root-owned location and run it from there (never from
# the user-writable checkout). root:wheel + 755 means only root can modify it.
sudo install -d -m 755 -o root -g wheel "$HELPER_DIR"
sudo install -m 755 -o root -g wheel "$DIR/nosleep.sh" "$HELPER.new"
sudo mv -f "$HELPER.new" "$HELPER"

TMP_PLIST="$(mktemp)"
cat > "$TMP_PLIST" <<PLIST_EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>Label</key>
    <string>$LABEL</string>
    <key>ProgramArguments</key>
    <array>
        <string>$HELPER</string>
        <string>$ACTIVITY</string>
        <string>$ENABLED</string>
    </array>
    <key>RunAtLoad</key>
    <true/>
    <key>KeepAlive</key>
    <true/>
    <key>StandardOutPath</key>
    <string>$HELPER_LOG</string>
    <key>StandardErrorPath</key>
    <string>$HELPER_LOG</string>
</dict>
</plist>
PLIST_EOF

plutil -lint "$TMP_PLIST" >/dev/null
sudo install -m 644 -o root -g wheel "$TMP_PLIST" "$PLIST"
rm -f "$TMP_PLIST"

# (Re)load the daemon in the system domain.
# bootout can return before the old process has finished cleaning up.
reload_service() {
    local domain="$1" label="$2" plist="$3" attempt
    shift 3
    if "$@" launchctl print "$domain/$label" >/dev/null 2>&1; then
        "$@" launchctl bootout "$domain/$label"
        for ((attempt=0; attempt<150; attempt++)); do
            launchctl print "$domain/$label" >/dev/null 2>&1 || break
            sleep 0.1
        done
    fi
    "$@" launchctl bootstrap "$domain" "$plist"
}
reload_service system "$LABEL" "$PLIST" sudo

echo "Installed and loaded ($LABEL)."

# Only show the new controls once the matching daemon is loaded.
MENU_LABEL="com.nosleepagent.menubar"
MENU_PLIST="$HOME/Library/LaunchAgents/$MENU_LABEL.plist"
mkdir -p "$HOME/Library/LaunchAgents"
cat > "$MENU_PLIST" <<MENU_EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>Label</key>
    <string>$MENU_LABEL</string>
    <key>ProgramArguments</key>
    <array>
        <string>$DIR/bin/nosleep-menubar</string>
        <string>$DIR/ctl.sh</string>
    </array>
    <key>RunAtLoad</key>
    <true/>
    <key>KeepAlive</key>
    <dict>
        <key>SuccessfulExit</key>
        <false/>
    </dict>
</dict>
</plist>
MENU_EOF
plutil -lint "$MENU_PLIST" >/dev/null
reload_service "gui/$(id -u)" "$MENU_LABEL" "$MENU_PLIST"
echo "Menu bar indicator loaded ($MENU_LABEL)."
echo "Status: sudo launchctl print system/$LABEL | grep state"
echo "Logs:   $HELPER_LOG"
echo "Restart any open Claude Code sessions so the new hooks take effect."
echo "Codex: run /hooks in the Codex CLI and trust the new hooks."
