#!/usr/bin/env bash
# The scripted hands-on pass (hands-on audit suggestion 4): five real sends through the widget's own
# send path (scripts/dev-send.sh), each screenshotted, so the real texts of a real provider can be
# looked at side by side:
#   1-normal       a normal send
#   2-incognito    the same in an incognito chat (and nothing of it on disk)
#   3-unknown      an unknown model name
#   4-wrong-key    a made-up key (DEV_WRONG_KEY)
#   5-unreachable  an address nothing answers on (DEV_BASE_URL)
# The pictures go to build/handson/ (and, with ImageMagick, build/handson/side-by-side.png); the
# conversation of each run to build/handson/<name>.txt. Your key is copied to the dev wallet folder
# only for the runs that need it and removed after each (dev-send.sh); it is never printed.
# Windows open on the small monitor as usual (DEV_OUTPUT, scripts/dev-run.sh).
#
# Usage: scripts/dev-handson.sh [provider-id] [model] [seconds-per-run]
#   e.g. scripts/dev-handson.sh nvidia nvidia/nemotron-3.5-bolt-e4b
set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
PROVIDER="${1:-nvidia}"
MODEL="${2:-nvidia/nemotron-3.5-bolt-e4b}"
SECONDS_PER_RUN="${3:-40}"
OUT="$ROOT/build/handson"
MESSAGE="This is an automated test of a KDE desktop widget. Reply with one short sentence confirming you received it."
mkdir -p "$OUT"
rm -f "$OUT"/*.png "$OUT"/*.txt

# name, then the environment and model for that run.
run() {
    local name="$1" model="$2"
    shift 2
    echo "== $name"
    rm -f "$ROOT/build/dev-run/screenshot.png"
    env "$@" "$ROOT/scripts/dev-send.sh" "$PROVIDER" "$model" "$MESSAGE" "$SECONDS_PER_RUN" > "$OUT/$name.txt" 2>&1
    echo "   exit $? · $(grep -m1 -E '^\[(assistant|error)\]' "$OUT/$name.txt" | cut -c1-160)"
    if [ -f "$ROOT/build/dev-run/screenshot.png" ]; then
        cp "$ROOT/build/dev-run/screenshot.png" "$OUT/$name.png"
    else
        echo "   (no screenshot: see scripts/dev-run.sh DEV_SCREENSHOT)"
    fi
}

run 1-normal "$MODEL"
run 2-incognito "$MODEL" DEV_INCOGNITO=1
run 3-unknown "kdeaichat-no-such-model"
run 4-wrong-key "$MODEL" DEV_WRONG_KEY=1
run 5-unreachable "$MODEL" DEV_BASE_URL=http://127.0.0.1:9/v1

shots=("$OUT"/[1-5]-*.png)
if [ -e "${shots[0]}" ] && command -v montage >/dev/null; then
    montage "${shots[@]}" -label '%t' -tile "${#shots[@]}x1" -geometry +8+8 -pointsize 14 "$OUT/side-by-side.png" \
        && echo "side by side: $OUT/side-by-side.png"
elif [ -e "${shots[0]}" ]; then
    echo "ImageMagick's montage is not installed: the five pictures are in $OUT"
fi
