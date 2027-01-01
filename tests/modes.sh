#!/bin/bash
# macOS integration test. Isolate state and substitute pmset, never use sudo.
set -euo pipefail
cd "$(dirname "$0")/.."
export HOME="$(mktemp -d)"
export PATH="$HOME:$PATH"
pid=""
stop_daemon() {
    if [[ -n "$pid" ]]; then
        kill "$pid"
        wait "$pid"
        pid=""
    fi
}
trap 'stop_daemon; rm -rf "$HOME"' EXIT
cat > "$HOME/pmset" <<'STUB'
#!/bin/bash
if [[ "$1" == -g ]]; then
    echo "SleepDisabled   $(cat "$HOME/power")"
elif [[ "$1 $2" == "-a disablesleep" ]]; then
    if [[ -f "$HOME/fail" ]]; then rm "$HOME/fail"; exit 1; fi
    echo "$3" > "$HOME/power"
else
    exit 2
fi
STUB
chmod +x "$HOME/pmset"
[[ $(command -v pmset) = "$HOME/pmset" ]]
echo 0 > "$HOME/power"
ACTIVITY="$HOME/.nosleepagent/activity"
ENABLED="$HOME/.nosleepagent/enabled"
source ./nosleep.sh
check() {
    read_policy
    [[ "$mode:$want" = "$1" ]] || { echo "Expected $1, got $mode:$want" >&2; exit 1; }
}
control() { ./ctl.sh "$@" > /dev/null; }
wait_for() {
    for ((i=0; i<80; i++)); do
        if [[ $(cat "$HOME/power") = "$1" ]]; then return; fi
        sleep 0.1
    done
    echo "Timed out waiting for disablesleep $1" >&2
    exit 1
}
check auto:0
control awake
check awake:1
control on
check auto:0
touch "$ACTIVITY"
check auto:1
control off
check pause:0
control pause 15m
check pause:0
[[ $((expiry - now)) -ge 895 ]]
control awake 2h
check awake:1
[[ $((expiry - now)) -ge 7195 ]]
for invalid in "awake 0m" "pause -1h" "awake abc" "auto 1h" "off 1h" "awake 1h more" "unknown" "pause 10000d"; do
    if control $invalid 2>/dev/null; then echo "Accepted $invalid" >&2; exit 1; fi
    check awake:1
done
printf 'pause %s\n' "$((now - 1))" > "$ENABLED"
check auto:1
touch -t "$(date -v-11M +%Y%m%d%H%M.%S)" "$ACTIVITY"
check auto:0
for bad in "awake forever" "awake 000" "awake 1+2" "awake 123456789012" " "; do
    echo "$bad" > "$ENABLED"
    check auto:0
done
echo "Mode selection, expiry, activity window and input checks passed."

control awake
touch "$HOME/fail"
./nosleep.sh "$ACTIVITY" "$ENABLED" 2>"$HOME/log" &
pid=$!
wait_for 1
grep -q Retrying "$HOME/log"
control pause
wait_for 0
touch "$ACTIVITY"
check pause:0
control pause 3s
wait_for 1
check auto:1
rm "$ACTIVITY"
control awake 4s
wait_for 0
check auto:0
touch "$ACTIVITY"
wait_for 1
stop_daemon
wait_for 0
echo "Daemon retry, manual overrides, timed return, new activity and shutdown passed."
