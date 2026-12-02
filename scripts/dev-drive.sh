#!/usr/bin/env bash
# Sends one step to the live dev window (scripts/dev-run.sh DEV_DRIVE, scripts/media/LiveDriver.qml) and prints
# its result; with a second argument, also saves a screenshot of the window there (XWayland window, see
# dev-send.sh DEV_INTERACTIVE).
# Usage: scripts/dev-drive.sh '<javascript>' [shot.png] [seconds-to-wait-before-the-shot]
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
CMDS="${DEV_DRIVE:-$ROOT/build/dev-run/drive.txt}"
LOG="$ROOT/build/dev-run/qml.log"
touch "$CMDS"
n=$(( $(wc -l < "$CMDS") + 1 ))
printf '%s %s\n' "$n" "$1" >> "$CMDS"
for _ in $(seq 1 100); do
    line=$(grep -a -m1 -E "DRIVE_(OK|ERR) $n( |$)" "$LOG" 2>/dev/null || true)
    [ -n "$line" ] && break
    sleep 0.2
done
echo "${line:-DRIVE_TIMEOUT $n}" | sed 's/^.*DRIVE_/DRIVE_/'
if [ -n "${2:-}" ]; then
    sleep "${3:-0.5}"
    w=$(xdotool search --classname plasmawindowed | tail -1)
    import -window "$w" "$2"
fi
