#!/bin/bash
set -euo pipefail
DIR="$(cd "$(dirname "$0")" && pwd)"
source "$DIR/nosleep.sh"
STATE_DIR="$HOME/.nosleepagent"
ACTIVITY="$STATE_DIR/activity"
ENABLED="$STATE_DIR/enabled"

usage() {
    echo 'Usage: ctl.sh auto | awake [30m|2h|1d] | pause [duration] | status | menu' >&2
    echo 'Omit the duration to keep a manual mode until changed. on = auto, off = pause.' >&2
    exit 2
}

save_mode() {
    local value="$1" duration="${2-}" amount scale
    if [[ $# = 2 ]]; then
        [[ "$duration" =~ ^([1-9][0-9]{0,3})([smhd])$ ]] || usage
        amount=${BASH_REMATCH[1]}
        case "${BASH_REMATCH[2]}" in
            s) scale=1 ;; m) scale=60 ;; h) scale=3600 ;; d) scale=86400 ;;
        esac
        value="$value $(( $(date +%s) + amount * scale ))"
    fi
    case "$value" in auto) value=1 ;; pause) value=0 ;; esac
    mkdir -p "$STATE_DIR"
    tmp=$(mktemp "$STATE_DIR/.enabled.XXXXXXXX")
    trap 'rm -f "$tmp"' EXIT
    printf '%s\n' "$value" > "$tmp"
    [[ ! -d "$ENABLED" ]] || { echo "Invalid switch path: $ENABLED" >&2; exit 1; }
    mv -f "$tmp" "$ENABLED"
    trap - EXIT
}

(( $# <= 2 )) || usage
command=${1-status}
case "$command" in
    auto|on)  (( $# == 1 )) || usage; save_mode auto ;;
    off)      (( $# == 1 )) || usage; save_mode pause ;;
    awake|pause) save_mode "$@" ;;
    menu)
        (( $# == 1 )) || usage
        exec launchctl kickstart "gui/$(id -u)/com.nosleepagent.menubar" ;;
    status|snapshot) (( $# <= 1 )) || usage ;;
    *) usage ;;
esac

read_policy
actual=$(sleep_state) || actual=""
if [[ "$command" = snapshot ]]; then
    printf '%s %s %s %s %s\n' "$mode" "$expiry" "$want" "${actual:-unknown}" "$mtime"
    exit 0
fi

case "$mode" in
    auto)  label="Automatic" ;;
    awake) label="Keep Awake" ;;
    pause) label="Paused" ;;
esac
if (( expiry > 0 )); then
    label="$label until $(date -r "$expiry" '+%a %b %d %H:%M:%S %Z'), then Automatic"
elif [[ "$mode" != auto ]]; then
    label="$label until changed"
fi
echo "NoSleepAgent: $label"
if [[ "$mode" = auto ]]; then
    if (( want )); then
        echo "Last agent activity $((now - mtime))s ago."
    else
        echo "No recent agent activity."
    fi
fi
case "$actual" in
    1) echo "System sleep is disabled." ;;
    0) echo "System sleep is allowed." ;;
    *) echo "Unable to verify system sleep." ;;
esac
if [[ "$actual" != "$want" ]]; then
    echo "Waiting for the daemon. Check again with ./ctl.sh status in a few seconds."
fi
