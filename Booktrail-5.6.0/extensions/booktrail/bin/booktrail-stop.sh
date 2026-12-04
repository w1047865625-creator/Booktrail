#!/bin/sh
set -u

BASE="${BOOKTRAIL_BASEDIR:-/mnt/us/extensions/booktrail}"
PID_FILE="$BASE/etc/collector.pid"
FIFO="$BASE/etc/collector.events"

[ -r "$PID_FILE" ] || exit 0
pid=$(cat "$PID_FILE" 2>/dev/null)
case "$pid" in
    ''|*[!0-9]*)
        echo "Invalid Booktrail Collector PID file; refusing to signal a process." >&2
        exit 1
        ;;
esac

if ! kill -0 "$pid" 2>/dev/null; then
    rm -f "$PID_FILE"
    exit 0
fi

cmdline=$(tr '\000' ' ' < "/proc/$pid/cmdline" 2>/dev/null)
case "$cmdline" in
    *"$BASE/bin/krg_collector.sh"*) ;;
    *)
        echo "Booktrail Collector PID does not match the expected executable; refusing to stop it." >&2
        exit 1
        ;;
esac

kill -TERM "$pid" 2>/dev/null || {
    echo "Could not request Booktrail Collector shutdown." >&2
    exit 1
}

attempt=0
while kill -0 "$pid" 2>/dev/null && [ "$attempt" -lt 120 ]; do
    usleep 100000
    attempt=$((attempt + 1))
done

if kill -0 "$pid" 2>/dev/null; then
    echo "Booktrail Collector did not stop within 12 seconds; refusing to start a second instance." >&2
    exit 1
fi

# The collector's EXIT handler removes its FIFO and PID file after flushing
# pending events. Remove only stale control files if the handler already exited.
if [ -e "$PID_FILE" ] && [ "$(cat "$PID_FILE" 2>/dev/null)" = "$pid" ]; then
    rm -f "$PID_FILE"
fi
if [ -p "$FIFO" ] && [ ! -s "$PID_FILE" ]; then
    rm -f "$FIFO"
fi

exit 0
