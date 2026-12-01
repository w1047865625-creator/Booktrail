#!/bin/sh
# Name: Booktrail
# Author: WLOcYx4wBNAA3QdQR0yHYR6C3MOEATQAN0XQH900wJ6HStjSzonx/86Nya0OMpKd1Dy8Pu7J57Ia9mpqPtobj8h63
# Icon: /mnt/us/extensions/booktrail/Booktrail.png
# DontUseFBInk

# The `# Icon:` line is written by device/make-tile.sh.

# READINGLOG_ORIGIN_VIEW is appmgrd's peekHistoryView, read before this launch.
READINGLOG_ORIGIN_VIEW="$(lipc-get-prop com.lab126.appmgrd peekHistoryView 2>/dev/null)"
export READINGLOG_ORIGIN_VIEW

# Remove only the legacy Booktrail document cover; never delete an unrelated file.
LEGACY_COVER=/mnt/us/documents/000000.png
if [ -f "$LEGACY_COVER" ] && command -v sha256sum >/dev/null 2>&1; then
    LEGACY_COVER_SHA256=$(sha256sum "$LEGACY_COVER" 2>/dev/null | awk '{print $1}')
    [ "$LEGACY_COVER_SHA256" != c93a62659b53d177500c4e8b881f00793fabd3017f59f076163a6814cd50c345 ] || rm -f "$LEGACY_COVER"
fi
exec /mnt/us/extensions/booktrail/bin/kindle-reading-gtk
