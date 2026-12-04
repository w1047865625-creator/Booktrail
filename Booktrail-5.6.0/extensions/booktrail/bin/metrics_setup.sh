#!/bin/sh
BASEDIR="${BOOKTRAIL_BASEDIR:-/mnt/us/extensions/booktrail}"
TARGET="${BOOKTRAIL_SYSLOG_CONFIG:-/etc/syslog-ng/syslog-ng.conf}"
RULES="$BASEDIR/etc/syslog-ng.conf"
LEGACY_BACKUP="$BASEDIR/etc/syslog-ng.conf.bak"
AUTOSTART_SOURCE="$BASEDIR/etc/upstart/booktrail.conf"
AUTOSTART_TARGET="${BOOKTRAIL_UPSTART_CONFIG:-/etc/upstart/booktrail.conf}"
BEGIN_MARKER='# BEGIN BOOKTRAIL MANAGED RULES'
END_MARKER='# END BOOKTRAIL MANAGED RULES'
cd "$BASEDIR" || exit 1

prepare_database()
{
    appender="${BOOKTRAIL_SESSION_APPENDER:-$BASEDIR/bin/booktrail-session-append}"
    database="${BOOKTRAIL_DB_PATH:-$BASEDIR/booktrail.db}"
    [ -x "$appender" ] || return 1
    if [ ! -f "$database" ]; then
        BOOKTRAIL_DB_PATH="$database" "$appender" --initialize-database
        return $?
    fi
    BOOKTRAIL_DB_PATH="$database" "$appender" --verify-database
}

validate_config()
{
    command -v syslog-ng >/dev/null 2>&1 || return 0
    syslog-ng -s -f "$1" >/dev/null 2>&1
}

restore_installed_file()
{
    restore_target="$1"
    restore_backup="$2"
    restore_had_target="$3"
    if ! mntroot rw; then
        echo "Cannot remount root filesystem to roll back $restore_target; backup retained at $restore_backup." >&2
        return 1
    fi
    if [ "$restore_had_target" = 1 ]; then
        restore_temp=$(mktemp "$restore_target.rollback.XXXXXX") || {
            mntroot ro >/dev/null 2>&1 || true
            return 1
        }
        if ! cp -p "$restore_backup" "$restore_temp" ||
           ! cmp -s "$restore_backup" "$restore_temp" ||
           ! mv -f "$restore_temp" "$restore_target" ||
           ! cmp -s "$restore_backup" "$restore_target"; then
            rm -f "$restore_temp"
            mntroot ro >/dev/null 2>&1 || true
            echo "Cannot restore $restore_target; backup retained at $restore_backup." >&2
            return 1
        fi
    else
        if ! rm -f "$restore_target"; then
            mntroot ro >/dev/null 2>&1 || true
            return 1
        fi
    fi
    if ! mntroot ro; then
        echo "Rollback restored $restore_target, but root filesystem remains read-write; backup retained at $restore_backup." >&2
        return 1
    fi
    return 0
}

atomic_install_file()
{
    install_source="$1"
    install_target="$2"
    install_label="$3"
    INSTALL_HAD_TARGET=0
    INSTALL_BACKUP=""

    if [ -e "$install_target" ] || [ -L "$install_target" ]; then
        if [ ! -f "$install_target" ] || [ -L "$install_target" ]; then
            echo "Refusing to replace non-regular managed target: $install_target" >&2
            return 1
        fi
        INSTALL_HAD_TARGET=1
        INSTALL_BACKUP=$(mktemp "$BASEDIR/etc/${install_label}.rollback.XXXXXX") || return 1
        if ! cp -p "$install_target" "$INSTALL_BACKUP"; then
            rm -f "$INSTALL_BACKUP"
            INSTALL_BACKUP=""
            return 1
        fi
    fi

    if ! mntroot rw; then
        [ -z "$INSTALL_BACKUP" ] || rm -f "$INSTALL_BACKUP"
        INSTALL_BACKUP=""
        echo "Cannot remount root filesystem read-write for $install_target." >&2
        return 1
    fi

    install_temp=$(mktemp "$install_target.tmp.XXXXXX") || {
        if mntroot ro; then
            [ -z "$INSTALL_BACKUP" ] || rm -f "$INSTALL_BACKUP"
            INSTALL_BACKUP=""
        else
            echo "Cannot restore root filesystem to read-only mode after staging failed; backup retained at ${INSTALL_BACKUP:-none}." >&2
        fi
        return 1
    }
    if ! cp -p "$install_source" "$install_temp" ||
       ! cmp -s "$install_source" "$install_temp"; then
        rm -f "$install_temp"
        if mntroot ro; then
            [ -z "$INSTALL_BACKUP" ] || rm -f "$INSTALL_BACKUP"
            INSTALL_BACKUP=""
        else
            echo "Staging failed and root filesystem could not be remounted read-only; backup retained at ${INSTALL_BACKUP:-none}." >&2
        fi
        return 1
    fi
    if ! mv -f "$install_temp" "$install_target"; then
        rm -f "$install_temp"
        if mntroot ro; then
            [ -z "$INSTALL_BACKUP" ] || rm -f "$INSTALL_BACKUP"
            INSTALL_BACKUP=""
        else
            echo "Atomic replacement failed and root filesystem could not be remounted read-only; backup retained at ${INSTALL_BACKUP:-none}." >&2
        fi
        return 1
    fi
    if ! cmp -s "$install_source" "$install_target"; then
        echo "Installed file verification failed for $install_target; rolling back." >&2
        if restore_installed_file "$install_target" "$INSTALL_BACKUP" "$INSTALL_HAD_TARGET"; then
            [ -z "$INSTALL_BACKUP" ] || rm -f "$INSTALL_BACKUP"
            INSTALL_BACKUP=""
        fi
        return 1
    fi

    if ! mntroot ro; then
        echo "Cannot restore root filesystem to read-only mode after installing $install_target; rolling back." >&2
        if restore_installed_file "$install_target" "$INSTALL_BACKUP" "$INSTALL_HAD_TARGET"; then
            [ -z "$INSTALL_BACKUP" ] || rm -f "$INSTALL_BACKUP"
            INSTALL_BACKUP=""
        fi
        return 1
    fi
    return 0
}

atomic_remove_file()
{
    remove_target="$1"
    remove_label="$2"
    [ -e "$remove_target" ] || [ -L "$remove_target" ] || return 0
    if [ ! -f "$remove_target" ] || [ -L "$remove_target" ]; then
        echo "Refusing to remove non-regular managed target: $remove_target" >&2
        return 1
    fi
    remove_backup=$(mktemp "$BASEDIR/etc/${remove_label}.rollback.XXXXXX") || return 1
    if ! cp -p "$remove_target" "$remove_backup"; then
        rm -f "$remove_backup"
        return 1
    fi
    if ! mntroot rw; then
        rm -f "$remove_backup"
        return 1
    fi
    if ! rm -f "$remove_target"; then
        if mntroot ro; then rm -f "$remove_backup"; fi
        return 1
    fi
    if ! mntroot ro; then
        echo "Cannot restore root filesystem to read-only mode after removing $remove_target; rolling back." >&2
        if restore_installed_file "$remove_target" "$remove_backup" 1; then
            rm -f "$remove_backup"
        fi
        return 1
    fi
    rm -f "$remove_backup"
    return 0
}

install_autostart()
{
    if [ ! -s "$AUTOSTART_SOURCE" ] || [ ! -d "$(dirname "$AUTOSTART_TARGET")" ]; then
        echo "Cannot install Booktrail autostart: Upstart configuration is unavailable." >&2
        return 1
    fi
    if [ -e "$AUTOSTART_TARGET" ] || [ -L "$AUTOSTART_TARGET" ]; then
        if [ ! -f "$AUTOSTART_TARGET" ] || [ -L "$AUTOSTART_TARGET" ] ||
           ! grep -Fqx "# Booktrail collector service." "$AUTOSTART_TARGET"; then
            echo "Cannot install Booktrail autostart: refusing to replace an unrelated Upstart job." >&2
            return 1
        fi
        if cmp -s "$AUTOSTART_SOURCE" "$AUTOSTART_TARGET"; then
            return 0
        fi
    fi
    if ! atomic_install_file "$AUTOSTART_SOURCE" "$AUTOSTART_TARGET" upstart; then
        echo "Cannot install Booktrail autostart configuration." >&2
        return 1
    fi
    [ -z "$INSTALL_BACKUP" ] || rm -f "$INSTALL_BACKUP"
    if command -v initctl >/dev/null 2>&1; then
        initctl reload-configuration >/dev/null 2>&1 || true
    fi
}

install_config()
{
    candidate="$1"
    if ! atomic_install_file "$candidate" "$TARGET" syslog-ng; then
        return 1
    fi
    # framework_ready can precede syslog-ng startup. Save the repaired config
    # without requiring a restart when the daemon is not running; it will load
    # the new file when it starts. If the daemon is live, reload it now.
    if command -v pidof >/dev/null 2>&1 && ! pidof syslog-ng >/dev/null 2>&1; then
        [ -z "$INSTALL_BACKUP" ] || rm -f "$INSTALL_BACKUP"
        INSTALL_BACKUP=""
        return 0
    fi
    if ! restart syslog; then
        echo "Cannot reload syslog-ng after installing Booktrail rules; restoring the previous configuration." >&2
        if restore_installed_file "$TARGET" "$INSTALL_BACKUP" "$INSTALL_HAD_TARGET"; then
            [ -z "$INSTALL_BACKUP" ] || rm -f "$INSTALL_BACKUP"
            INSTALL_BACKUP=""
            restart syslog >/dev/null 2>&1 || true
        fi
        return 1
    fi
    [ -z "$INSTALL_BACKUP" ] || rm -f "$INSTALL_BACKUP"
    INSTALL_BACKUP=""
    return 0
}

managed_rules_current()
{
    [ -r "$TARGET" ] && [ -s "$TARGET" ] &&
        [ -r "$RULES" ] && [ -s "$RULES" ] || return 1
    current_rules=$(mktemp "$BASEDIR/etc/syslog-ng.current.XXXXXX") || return 1
    if ! awk -v begin="$BEGIN_MARKER" -v end="$END_MARKER" '
        $0 == begin { if (managed) bad=1; managed=1; blocks++ }
        managed { print }
        $0 == end { if (!managed) bad=1; managed=0 }
        END { if (managed || bad || blocks != 1) exit 1 }
    ' "$TARGET" > "$current_rules"; then
        rm -f "$current_rules"
        return 1
    fi
    cmp -s "$current_rules" "$RULES"
    result=$?
    rm -f "$current_rules"
    [ "$result" -eq 0 ] || return 1
    validate_config "$TARGET"
}

ensure_metric_config()
{
    if [ ! -r "$TARGET" ] || [ ! -s "$TARGET" ] ||
       [ ! -r "$RULES" ] || [ ! -s "$RULES" ]; then
        echo "Cannot verify Booktrail capture: syslog-ng configuration is unavailable." >&2
        return 1
    fi
    managed_rules_current && return 0

    candidate=$(mktemp "$BASEDIR/etc/syslog-ng.ensure.XXXXXX") || return 1
    source_config="$TARGET"
    if ! grep -Fq "$BEGIN_MARKER" "$TARGET" &&
       grep -q 'destination reader_metrics' "$TARGET" 2>/dev/null &&
       [ -r "$LEGACY_BACKUP" ] && [ -s "$LEGACY_BACKUP" ]; then
        source_config="$LEGACY_BACKUP"
    fi

    if grep -Fq "$BEGIN_MARKER" "$source_config"; then
        awk -v begin="$BEGIN_MARKER" -v end="$END_MARKER" '
            $0 == begin { managed=1; next }
            $0 == end { managed=0; next }
            !managed { print }
        ' "$source_config" > "$candidate" || {
            rm -f "$candidate"
            return 1
        }
    else
        cp -p "$source_config" "$candidate" || return 1
    fi
    printf '\n' >> "$candidate" || {
        rm -f "$candidate"
        return 1
    }
    cat "$RULES" >> "$candidate" || {
        rm -f "$candidate"
        return 1
    }
    if ! validate_config "$candidate" || ! install_config "$candidate"; then
        rm -f "$candidate"
        echo "Cannot repair Booktrail capture: merged syslog-ng configuration failed." >&2
        return 1
    fi
    rm -f "$candidate"
}

metric_disable_config_only()
{
    candidate="$BASEDIR/etc/syslog-ng.disable.$$"
    if grep -Fq "$BEGIN_MARKER" "$TARGET"; then
        awk -v begin="$BEGIN_MARKER" -v end="$END_MARKER" '
            $0 == begin { managed=1; next }
            $0 == end { managed=0; next }
            !managed { print }
        ' "$TARGET" > "$candidate" || return 1
    elif grep -q 'destination reader_metrics' "$TARGET" 2>/dev/null &&
         [ -r "$LEGACY_BACKUP" ] && [ -s "$LEGACY_BACKUP" ]; then
        cp -p "$LEGACY_BACKUP" "$candidate" || return 1
    else
        return 0
    fi
    if ! validate_config "$candidate" || ! install_config "$candidate"; then
        rm -f "$candidate"
        return 1
    fi
    rm -f "$candidate"
}

metric_enable()
{
    if ! prepare_database; then
        echo "Cannot enable Booktrail: database initialization failed." >&2
        return 1
    fi
    if ! ensure_metric_config; then
        echo "Cannot enable Booktrail: syslog-ng capture configuration failed." >&2
        return 1
    fi
    if ! install_autostart; then
        metric_disable_config_only >/dev/null 2>&1 || true
        echo "Cannot enable Booktrail: autostart service installation failed." >&2
        return 1
    fi
    if ! sh "$BASEDIR/bin/booktrail-start.sh"; then
        sh "$BASEDIR/bin/booktrail-stop.sh" >/dev/null 2>&1 || true
        metric_disable_config_only >/dev/null 2>&1 || true
        echo "Cannot enable Booktrail: collector failed to start." >&2
        return 1
    fi
    if ! touch "$BASEDIR/etc/enable"; then
        sh "$BASEDIR/bin/booktrail-stop.sh" >/dev/null 2>&1 || true
        metric_disable_config_only >/dev/null 2>&1 || true
        return 1
    fi
}

remove_autostart()
{
    [ -e "$AUTOSTART_TARGET" ] || [ -L "$AUTOSTART_TARGET" ] || return 0
    if [ ! -f "$AUTOSTART_TARGET" ] || [ -L "$AUTOSTART_TARGET" ] ||
       ! grep -Fqx "# Booktrail collector service." "$AUTOSTART_TARGET"; then
        echo "Cannot remove Booktrail autostart: refusing to remove an unrelated Upstart job." >&2
        return 1
    fi
    if command -v initctl >/dev/null 2>&1; then
        initctl stop booktrail >/dev/null 2>&1 || true
    fi
    if ! atomic_remove_file "$AUTOSTART_TARGET" upstart; then
        return 1
    fi
    if command -v initctl >/dev/null 2>&1; then
        initctl reload-configuration >/dev/null 2>&1 || true
    fi
}

metric_disable()
{
    if ! remove_autostart; then
        echo "Cannot disable Booktrail: autostart removal failed." >&2
        return 1
    fi
    if ! sh "$BASEDIR/bin/booktrail-stop.sh"; then
        echo "Cannot disable Booktrail: collector did not stop." >&2
        return 1
    fi
    if ! metric_disable_config_only; then
        sh "$BASEDIR/bin/booktrail-start.sh" >/dev/null 2>&1 || true
        echo "Cannot disable Booktrail: syslog-ng configuration was not restored." >&2
        return 1
    fi
    if ! remove_autostart; then
        metric_enable >/dev/null 2>&1 || true
        echo "Cannot disable Booktrail: autostart service could not be removed." >&2
        return 1
    fi
    if ! rm -f "$BASEDIR/etc/enable"; then
        # Keep marker and capture state aligned if the marker cannot be removed.
        metric_enable >/dev/null 2>&1 || true
        echo "Cannot disable Booktrail: enable marker could not be removed; attempted rollback." >&2
        return 1
    fi
}

metric_autostart()
{
    if ! ensure_metric_config; then
        echo "Cannot start Booktrail: reader-metrics routing is not ready." >&2
        return 1
    fi
    install_autostart
}

metric_reset()
{
    echo "Booktrail database reset is disabled to protect reading history." >&2
    return 21
}

case "$1" in
    enable) metric_enable ;;
    capture) ensure_metric_config ;;
    autostart) metric_autostart ;;
    disable) metric_disable ;;
    reset) metric_reset ;;
    *) echo "usage: $0 {enable|capture|autostart|disable|reset}" >&2; exit 2 ;;
esac
