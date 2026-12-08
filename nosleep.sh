#!/bin/bash
# NoSleepAgent daemon — runs as root via a LaunchDaemon.
#
# Keeps the Mac awake (including with the lid closed) while a Claude Code or
# Codex session has been active recently, then restores normal sleep once it
# goes quiet. There is no state machine: the only thing stored is the time of
# the last activity (the mtime of $ACTIVITY, touched by the agent hooks).
#
#   recent activity  -> pmset disablesleep 1  (stay awake, lid open or closed)
#   gone quiet        -> pmset disablesleep 0  (sleep normally)
#
# Usage: nosleep.sh <activity-file> <enabled-flag>
set -u

ACTIVITY="${1:?activity file path required}"
ENABLED="${2:?enabled flag path required}"

WINDOW=600     # consider the session active if touched within the last 10 min
INTERVAL=30    # how often to re-check activity
TICK=2         # how often to re-check the on/off switch, so a pause applies at once

# What pmset currently says, so we only call it when it actually changes.
state=""

set_sleep() {   # $1: 1 = stay awake (disable sleep), 0 = allow normal sleep
    [ "$1" = "$state" ] && return
    pmset -a disablesleep "$1" >/dev/null 2>&1
    state="$1"
}

# Master switch (`/nosleep on|off`, menu bar Pause/Resume) -> $on. Missing or
# anything but 0 means on. Builtin read, so checking it every TICK costs no fork.
read_switch() {
    local v=""
    { read -r v < "$ENABLED"; } 2>/dev/null
    if [ "$v" = 0 ]; then on=0; else on=1; fi
}

# Always leave the machine able to sleep again if we're told to stop or die.
cleanup() { set_sleep 0; exit 0; }
trap cleanup TERM INT

set_sleep 0   # start from a known-safe baseline

while true; do
    # Sync with ground truth, in case something else flipped disablesleep.
    state=$(pmset -g | awk '/SleepDisabled/ {print $2}')
    read_switch
    want=0
    # Off switch wins, and we only act on a real activity file.
    if [ "$on" = 1 ] && [ -f "$ACTIVITY" ]; then
        now=$(date +%s)
        mtime=$(stat -f %m "$ACTIVITY" 2>/dev/null || echo 0)
        [ $((now - mtime)) -le "$WINDOW" ] && want=1
    fi
    set_sleep "$want"
    # Wait for the next activity check, but cut it short as soon as the switch
    # flips, so pause/resume takes effect within TICK seconds, not INTERVAL.
    was="$on"
    for ((t = 0; t < INTERVAL; t += TICK)); do
        sleep "$TICK"
        read_switch
        [ "$on" != "$was" ] && break
    done
done
