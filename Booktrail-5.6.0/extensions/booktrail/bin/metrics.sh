#!/bin/sh
BASEDIR="${BOOKTRAIL_BASEDIR:-/mnt/us/extensions/booktrail}"
cd "$BASEDIR" || exit 1

# Stop a previous GUI before preparing or launching another instance.
# Validate the executable name before signaling a PID from the shared /tmp file.
GUI_PID_FILE="/tmp/booktrail.pid"
stop_existing_gui() {
    [ -r "$GUI_PID_FILE" ] || return 0
    pid=$(cat "$GUI_PID_FILE" 2>/dev/null)
    case "$pid" in
        ''|*[!0-9]*) rm -f "$GUI_PID_FILE"; return 0 ;;
    esac
    if ! kill -0 "$pid" 2>/dev/null; then
        rm -f "$GUI_PID_FILE"
        return 0
    fi
    cmdline=$(tr '\000' ' ' < "/proc/$pid/cmdline" 2>/dev/null)
    case "$cmdline" in
        *kindle-reading-gtk*) ;;
        *) rm -f "$GUI_PID_FILE"; return 0 ;;
    esac
    kill -TERM "$pid" 2>/dev/null || return 1
    attempt=0
    while kill -0 "$pid" 2>/dev/null && [ "$attempt" -lt 50 ]; do
        usleep 100000
        attempt=$((attempt + 1))
    done
    if kill -0 "$pid" 2>/dev/null; then
        echo "Existing Booktrail GUI did not exit; refusing to launch another instance." >&2
        return 1
    fi
    rm -f "$GUI_PID_FILE"
}
stop_existing_gui || exit 1

APPENDER="$BASEDIR/bin/booktrail-session-append"
DATABASE="$BASEDIR/booktrail.db"
if [ ! -f "$DATABASE" ]; then
    BOOKTRAIL_DB_PATH="$DATABASE" "$APPENDER" --initialize-database || exit 1
else
    BOOKTRAIL_DB_PATH="$DATABASE" "$APPENDER" --verify-database || exit 1
fi

[ "${1:-}" = "gui" ] || {
    echo "usage: $0 gui" >&2
    exit 2
}

# Ensure capture routing and persistent startup are configured.
if [ ! -f "$BASEDIR/etc/enable" ]; then
    sh "$BASEDIR/bin/metrics_setup.sh" enable || exit 1
else
    sh "$BASEDIR/bin/metrics_setup.sh" autostart || exit 1
fi

# KUAL launch means a full Booktrail refresh: stop the existing collector,
# wait for its shutdown handler to flush pending reading data, then start one
# fresh collector. Never remove journals, deduplication state, or the database.
sh "$BASEDIR/bin/booktrail-stop.sh" || exit 1
sh "$BASEDIR/bin/booktrail-start.sh" || exit 1

usleep 800000
export DISPLAY=:0
export BOOKTRAIL_LAYOUT_PROFILE=kpw6
cd "$BASEDIR/bin" || exit 1
exec ./kindle-reading-gtk
