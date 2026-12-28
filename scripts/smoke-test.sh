#!/bin/bash
# Launch smoke test: exercises the lifecycle paths that previously crashed
# (launch-time dedup over restored photos, screen-parameter rebuilds,
# single-instance guard, graceful quit) and asserts the process stays
# alive with no new crash reports. Complements the unit tests, which are
# pure-logic only and cannot cover NSWindow/AppKit lifecycles.
#
# Usage: bash scripts/smoke-test.sh [wait-seconds]
set -uo pipefail
cd "$(dirname "$0")/.."
WAIT="${1:-8}"

fail() { echo "SMOKE FAIL: $1" >&2; exit 1; }

bash scripts/build.sh >/dev/null 2>&1 || fail "build failed"
APP="$PWD/build.noindex/PhotoMotion.app"
REPORTS="$HOME/Library/Logs/DiagnosticReports"
BEFORE=$(ls "$REPORTS"/PhotoMotion-*.ips 2>/dev/null | wc -l | tr -d ' ')

open "$APP"
sleep "$WAIT"
pgrep -x PhotoMotion >/dev/null || fail "app died within ${WAIT}s of launch"
echo "ok: alive after ${WAIT}s (launch dedup + wallpaper rebuild paths)"

# Single-instance: a second open must not spawn a second process.
open "$APP"
sleep 2
COUNT=$(pgrep -x PhotoMotion | wc -l | tr -d ' ')
[[ "$COUNT" == "1" ]] || fail "expected 1 process after double-open, got $COUNT"
echo "ok: single instance after double-open"

osascript -e 'tell application id "com.photomotion.app" to quit' >/dev/null 2>&1
sleep 2
pgrep -x PhotoMotion >/dev/null && fail "app did not quit gracefully"
echo "ok: graceful quit"

sleep 1
AFTER=$(ls "$REPORTS"/PhotoMotion-*.ips 2>/dev/null | wc -l | tr -d ' ')
[[ "$AFTER" == "$BEFORE" ]] || fail "new crash reports appeared ($BEFORE -> $AFTER)"
echo "ok: no new crash reports"
echo "SMOKE OK"
