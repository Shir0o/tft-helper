#!/usr/bin/env bash
# Checks automatic recording from start to finish with a stand-in for TFT.
# For CI: it writes to ~/Library/Logs/TFT and ~/Movies/TFTHelper, so don't run
# it on a Mac where you play. Needs dist/TFTHelper.app and permission to record
# the screen.
set -euo pipefail

cd "$(dirname "$0")/.."

LOG="$HOME/Library/Logs/TFT/TFT.log"
MOVIES="$HOME/Movies/TFTHelper"
if [ -e "$LOG" ] || [ -n "$(find "$MOVIES" -type f 2>/dev/null)" ]; then
  echo "error: TFT logs or recordings already exist here; this check is for CI" >&2
  exit 1
fi

WORK="$(mktemp -d)"
GAME="$WORK/Teamfight Tactics.app"
mkdir -p "$GAME/Contents/MacOS" "$(dirname "$LOG")"
swiftc -O scripts/stand_in_game/main.swift -o "$GAME/Contents/MacOS/TFT"
cat > "$GAME/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleIdentifier</key>
  <string>com.riotgames.league.teamfighttactics</string>
  <key>CFBundleName</key>
  <string>Teamfight Tactics</string>
  <key>CFBundleExecutable</key>
  <string>TFT</string>
  <key>CFBundlePackageType</key>
  <string>APPL</string>
</dict>
</plist>
PLIST

# A log left behind by a run that ended during a match.
browse() { printf '[2026.01.01-00.00.00:000][  0]LogGlobalStatus: UEngine::Browse Started Browse: "%s"\n' "$1" >> "$LOG"; }
browse "203.0.113.5:7000/Mode_Bootstrap/Bootstrap"
sleep 3

pids=()
trap 'kill "${pids[@]}" 2>/dev/null || true; rm -rf "$WORK"' EXIT
dist/TFTHelper.app/Contents/MacOS/TFTHelperApp > "$WORK/helper.log" 2>&1 &
pids+=($!)
sleep 5
# Started as a child process, the way the Riot Client starts TFT.
"$GAME/Contents/MacOS/TFT" &
pids+=($!)

videos() { find "$MOVIES" -name '*.mp4' -size +0 2>/dev/null | wc -l | tr -d ' '; }
fail() {
  echo "error: $1" >&2
  cat "$WORK/helper.log" >&2
  ls -la "$MOVIES" >&2 || true
  mkdir -p shots
  screencapture -x shots/auto-record-failure.png || true
  exit 1
}

sleep 8
[ "$(videos)" = 0 ] || fail "recorded because of an old log"
mv "$LOG" "$LOG.old"
browse "/Game/Maps/Empty?GameModeName=Frontend19"
sleep 8
[ "$(videos)" = 0 ] || fail "recorded the lobby"

browse "203.0.113.5:7000/Mode_Bootstrap/Bootstrap"
for _ in $(seq 30); do
  [ "$(videos)" = 0 ] || break
  sleep 1
done
[ "$(videos)" = 1 ] || fail "did not start with the match"
mkdir -p shots
screencapture -x shots/auto-record.png || true
sleep 5

browse "/Mode_Bootstrap/Bootstrap?closed"
sidecar="$(find "$MOVIES" -name '*.json' | head -1)"
for _ in $(seq 20); do
  if grep -q '"endedAt"' "$sidecar"; then break; fi
  sleep 1
done
grep -q '"endedAt"' "$sidecar" || fail "did not stop after the match"
[ "$(videos)" = 1 ] || fail "made more than one video"
echo "Recorded one match:"
cat "$sidecar"
