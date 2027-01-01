#!/bin/bash
# Root LaunchDaemon. ctl.sh sources the same policy for CLI and menu status.
# Only this file is installed in the root-owned helper directory.
WINDOW=600
TICK=2
INTERVAL=30

read_switch() {
    setting=""
    if [[ -f "$ENABLED" && ! -L "$ENABLED" ]]; then
        # The switch belongs to a user. Bound the read and only accept literals.
        { IFS= read -r -n 40 setting < "$ENABLED"; } 2>/dev/null || :
    fi
}

resolve_mode() {
    local timed='^(awake|pause) ([1-9][0-9]{0,9})$'
    mode=auto
    expiry=0
    case "$setting" in
        0|pause) mode=pause ;;
        awake) mode=awake ;;
        *) if [[ "$setting" =~ $timed && ${BASH_REMATCH[2]} -gt $now ]]; then
               mode=${BASH_REMATCH[1]}
               expiry=${BASH_REMATCH[2]}
           fi ;;
    esac
    want=0
    case "$mode" in
        awake) want=1 ;;
        auto) if (( mtime > 0 && mtime <= now && now - mtime < WINDOW )); then
                  want=1
              fi ;;
    esac
}

read_policy() {
    read_switch
    now=$(date +%s)
    mtime=0
    if [[ -f "$ACTIVITY" && ! -L "$ACTIVITY" ]]; then
        mtime=$(stat -f %m "$ACTIVITY" 2>/dev/null || echo 0)
    fi
    resolve_mode
}

sleep_state() {
    pmset -g | awk '$1 == "SleepDisabled" && $2 ~ /^[01]$/ { print $2; exit }'
}

run_daemon() {
    ACTIVITY="${1:?activity file path required}"
    ENABLED="${2:?enabled flag path required}"
    trap 'exit 0' TERM INT
    trap 'pmset -a disablesleep 0' EXIT
    while true; do
        read_policy
        state=$(sleep_state)
        if [[ "$state" != "$want" ]]; then
            if ! pmset -a disablesleep "$want"; then
                echo "Could not set disablesleep to $want. Retrying." >&2
                sleep "$TICK"
                continue
            fi
        fi

        # Poll the switch cheaply between full pmset checks. Re-evaluate
        # timed overrides against wall time, including after waking from sleep.
        was="$setting"
        for ((t = 0; t < INTERVAL; t += TICK)); do
            sleep "$TICK"
            read_switch
            [[ "$setting" != "$was" ]] && break
            if (( expiry > 0 )) && (( $(date +%s) >= expiry )); then break; fi
            if [[ "$mode" = auto && "$want" = 0 && -f "$ACTIVITY" ]]; then
                [[ $(stat -f %m "$ACTIVITY" 2>/dev/null) != "$mtime" ]] && break
            fi
        done
    done
}

if [[ "${BASH_SOURCE[0]}" = "$0" ]]; then
    set -u
    run_daemon "$@"
fi
