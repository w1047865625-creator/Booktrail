#!/bin/sh

BASE="${BOOKTRAIL_BASEDIR:-/mnt/us/extensions/booktrail}"
PID_FILE="$BASE/etc/collector.pid"
FIFO="$BASE/etc/collector.events"
SIGNATURE_FILE="$BASE/etc/collector_signature"
EXPECTED_SIGNATURE=$(cksum "$BASE/bin/krg_collector.sh" 2>/dev/null | awk '{print $1 ":" $2}')
[ -n "$EXPECTED_SIGNATURE" ] || {
    echo "Cannot determine Booktrail Collector script signature." >&2
    exit 1
}

collector_process_alive() {
    [ -r "$PID_FILE" ] || return 1
    pid=$(cat "$PID_FILE" 2>/dev/null)
    case "$pid" in
        ''|*[!0-9]*) return 1 ;;
    esac
    kill -0 "$pid" 2>/dev/null || return 1
    cmdline=$(tr '\000' ' ' < "/proc/$pid/cmdline" 2>/dev/null)
    case "$cmdline" in
        *krg_collector.sh*) return 0 ;;
        *) return 1 ;;
    esac
}

collector_alive() {
    collector_process_alive || return 1
    [ -p "$FIFO" ] || return 1
    running_signature=$(cat "$SIGNATURE_FILE" 2>/dev/null)
    [ "$running_signature" = "$EXPECTED_SIGNATURE" ]
}

if collector_process_alive; then
    if collector_alive; then
        exit 0
    fi

    echo "Restarting stale Booktrail Collector after script update." >> "$BASE/log/collector_errors.log"
    kill "$pid" 2>/dev/null || exit 1
    attempt=0
    while kill -0 "$pid" 2>/dev/null && [ "$attempt" -lt 120 ]; do
        usleep 100000
        attempt=$((attempt + 1))
    done
    if kill -0 "$pid" 2>/dev/null; then
        echo "Booktrail Collector did not stop after a script update." >&2
        exit 1
    fi
fi

mkdir -p "$BASE/etc" "$BASE/log" || exit 1
rm -f "$PID_FILE"
KRG_OUT="$BASE" setsid sh "$BASE/bin/krg_collector.sh" </dev/null >/dev/null 2>&1 &
attempt=0
stable=0
while [ "$attempt" -lt 50 ]; do
    if collector_alive; then
        stable=$((stable + 1))
        if [ "$stable" -ge 10 ]; then
            exit 0
        fi
    else
        stable=0
    fi
    usleep 100000
    attempt=$((attempt + 1))
done

echo "Booktrail Collector failed to start or exited during startup." >&2
exit 1
