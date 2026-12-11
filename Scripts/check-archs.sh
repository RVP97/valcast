#!/bin/bash
# Fail unless every Mach-O in <app> has exactly <arch>... Usage: check-archs.sh <app> <arch>...
set -euo pipefail

APP="${1:?usage: check-archs.sh <app> <arch>...}"
shift
[ $# -gt 0 ] || { echo "usage: check-archs.sh <app> <arch>..." >&2; exit 1; }
WANT="$(printf '%s\n' "$@" | sort | xargs)"
MAIN="$APP/Contents/MacOS/$(basename "$APP" .app)"
[ -f "$MAIN" ] || { echo "✗ no main executable at $MAIN" >&2; exit 1; }
FLOOR="$(/usr/libexec/PlistBuddy -c 'Print :LSMinimumSystemVersion' "$APP/Contents/Info.plist")"
STATUS=0
COUNT=0

# A dropped ARCHS override on one helper ships a thin binary inside an app that otherwise boots.
while IFS= read -r -d '' BIN; do
    file -b "$BIN" | grep -q 'Mach-O' || continue
    COUNT=$((COUNT + 1))
    NAME="${BIN#"$APP"/}"
    GOT="$(lipo -archs "$BIN" | tr ' ' '\n' | sort | xargs)"
    echo "${NAME}: ${GOT}"
    if [ "$GOT" != "$WANT" ]; then
        echo "✗ ${NAME}: expected '${WANT}', got '${GOT}'" >&2
        STATUS=1
        continue
    fi
    for ARCH in "$@"; do
        MINOS="$(xcrun vtool -arch "$ARCH" -show-build-version "$BIN" | awk '/minos/ {print $2}')"
        if [ "$MINOS" != "$FLOOR" ]; then
            echo "✗ ${NAME} ${ARCH}: minos ${MINOS}, but LSMinimumSystemVersion is ${FLOOR}" >&2
            STATUS=1
        fi
    done
done < <(find "$APP" -type f -perm +111 -print0)

[ "$STATUS" -eq 0 ] && echo "✓ ${COUNT} Mach-O binaries carry '${WANT}' with a macOS ${FLOOR} floor"
exit "$STATUS"
