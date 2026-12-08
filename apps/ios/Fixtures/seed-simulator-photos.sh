#!/usr/bin/env bash
# Seed a simulator's Photos library with synthetic images only. Never reads personal media.
# Usage: seed-simulator-photos.sh SIMULATOR_UDID [COUNT] [--grant]
#   --grant also grants Photos access to org.swipeswipe.SwipeSwipe (CI integration tests).
set -eu
udid="${1:?Simulator UDID required}"
count="${2:-60}"
here="$(cd "$(dirname "$0")" && pwd)"
out="${TMPDIR:-/tmp}/swipeswipe-synthetic-photos"
rm -rf "$out"
python3 -I "$here/make_synthetic_photos.py" "$out" "$count"
xcrun simctl boot "$udid" 2>/dev/null || true
xcrun simctl bootstatus "$udid" -b >/dev/null
# Add oldest first so the newest-first grid shows the highest number at the top.
xcrun simctl addmedia "$udid" "$out"/synthetic-*.png
if [[ "${3:-}" == "--grant" ]]; then
  xcrun simctl privacy "$udid" grant photos org.swipeswipe.SwipeSwipe
fi
echo "Seeded $count synthetic photos into $udid"
