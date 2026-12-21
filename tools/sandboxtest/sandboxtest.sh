#!/usr/bin/env bash
# sandboxtest.sh - runs one in-game test scenario of the battle sandbox.
#
#   tools/sandboxtest/sandboxtest.sh <scenario> [headless]
#
# <scenario> is a file in SandboxTest/Scripts/scenarios/ (without .lua); tools/sandboxtest/suite.sh runs them
# all. Without "headless" the game runs in a 1280x720 window, and the runner does what the scenario asks: PRESS <command> (keys and mouse, see
# press_key.ps1; only while the game window is in front) and SHOT <name> (a screenshot to
# tools/sandboxtest/out/<scenario>/<name>.png).
#
# What it does: backs up your saves, settings and Crab Trials records; installs the sandbox
# (tools/deploy.sh) and the SandboxTest mod; starts the game; stops as soon as the scenario prints DONE,
# the game exits, or TIMEOUT seconds pass (default 240); then closes the game, removes both mods and
# restores everything, even if interrupted (tools/common.sh: a backup is checked before it is restored).
# An installed copy of the sandbox (your own) is set aside for the test and put back afterwards. It says
# whether the save folder changed during the test (checked before restoring).
# Passes (exit 0) when DONE was printed and no FAIL. The game must not be running when you start it.
#
# Settings (environment variables), besides CRAB_WIN64 and TACS_BUILD_DIR (tools/common.sh):
#   TIMEOUT=240               most seconds the scenario may take
#   TEST_ISLAND=Tropical_Arena_E   the island the scenarios play on (a grounded one; Tropical_Arena_C floats)
#   GAME_RES=1280x720         a windowed run's resolution; "native" uses the player's own settings
#   PICTURES=keep|fresh       see below
# PICTURES=keep (default) puts the unit and island pictures earlier windowed runs made (out/pictures_cache/)
# into the test's install, so a scenario does not wait for the pictures to be taken again; a windowed run
# adds the pictures it made to that cache (never failed.txt). PICTURES=fresh starts with no pictures.
set -uo pipefail
NAME="${1:?scenario name}"; MODE="${2:-windowed}"; TIMEOUT="${TIMEOUT:-240}"
HERE="$(cd "$(dirname "$0")" && pwd)"; REPO="$(cd "$HERE/../.." && pwd)"
. "$HERE/../common.sh"
TEST="$MODS/SandboxTest"
B="$HERE/backup/$(date +%Y%m%d_%H%M%S)"; OUT="$HERE/out/$NAME"; CACHE="$HERE/out/pictures_cache"
[ -f "$HERE/SandboxTest/Scripts/scenarios/$NAME.lua" ] || { echo "no scenario $NAME" >&2; exit 2; }
running && { echo "the game is running - close it first" >&2; exit 2; }
mkdir -p "$B" "$OUT"; rm -f "$OUT"/*.png "$OUT/UE4SS.log" "$OUT/skipped.txt"; bursts=0
deployed=0
restore() {
  close_game
  [ -f "$LOG" ] && cp "$LOG" "$OUT/UE4SS.log"
  if saves_changed "$B"; then echo "NOTE: the save folder changed during the test (restoring the backup now):"; diff -rq "$SAVES" "$B/SaveGames"
  else echo "save folder unchanged"; fi
  if [ "$deployed" = 1 ] && [ "$MODE" != headless ] && [ -d "$MODS/TACS/Scripts/pictures" ]; then
    for kind in units islands; do mkdir -p "$CACHE/$kind"; cp "$MODS/TACS/Scripts/pictures/$kind/"*.png "$CACHE/$kind/" 2>/dev/null; done
    cp "$MODS/TACS/Scripts/pictures/version.txt" "$CACHE/" 2>/dev/null
  fi
  rm -rf "$TEST"
  # (only the test's own install is removed: never the player's, which may still be set aside)
  [ "$deployed" = 1 ] && "$REPO/tools/deploy.sh" --remove >/dev/null
  restore_player_data "$B"
  [ -e "$B/installed_TACS" ] && { [ ! -e "$MODS/TACS" ] && mv "$B/installed_TACS" "$MODS/TACS" && echo "put the installed TACS back" \
    || echo "NOTE: your installed TACS is still in $B/installed_TACS"; }
  [ ! -e "$TEST" ] && [ ! -e "$B/installed_TACS" ] && ! running && echo "restored saves and settings, test mods removed, game closed"
  prune_backups "$HERE/backup"
}
trap restore EXIT

backup_player_data "$B" || { echo "the backup failed - not starting the test" >&2; exit 2; }
# An installed copy of the sandbox (the player's own) is set aside for the test and put back afterwards.
if [ -e "$MODS/TACS" ]; then
  mv "$MODS/TACS" "$B/installed_TACS" || { echo "could not set aside $MODS/TACS" >&2; exit 2; }
  echo "set aside the installed TACS"
fi
deployed=1
"$REPO/tools/deploy.sh" >/dev/null || { echo "deploy failed"; exit 1; }
if [ "${PICTURES:-keep}" != fresh ] && [ -d "$CACHE" ]; then cp -a "$CACHE/." "$MODS/TACS/Scripts/pictures/"; fi
rm -rf "$TEST"; cp -r "$HERE/SandboxTest" "$TEST"; echo "$NAME" > "$TEST/Scripts/scenario.txt"; echo "$MODE" > "$TEST/Scripts/mode.txt"; : > "$TEST/enabled.txt"
: > "$LOG"
RES="${GAME_RES:-1280x720}"
ARGS=(-windowed -ResX="${RES%x*}" -ResY="${RES#*x}"); [ "$RES" = native ] && ARGS=()
[ "$MODE" = headless ] && ARGS=(-nullrhi -nosound -unattended)
start=$(date +%s)
launch_game "${ARGS[@]}"

lines() { grep -a "\[TACSTest\] $1" "$LOG" 2>/dev/null | tr -d '\r'; }
shots=0; presses=0; result=timeout
while [ $(( $(date +%s) - start )) -lt "$TIMEOUT" ]; do
  sleep 0.3
  n=$(lines SHOT | wc -l)
  if [ "$n" -gt "$shots" ]; then
    for shot in $(lines SHOT | tail -n $((n - shots)) | awk '{print $NF}'); do
      [ "$MODE" != headless ] && powershell.exe -NoProfile -ExecutionPolicy Bypass -File "$(cygpath -w "$HERE/capture_window.ps1")" -Out "$(cygpath -w "$OUT/$shot.png")" >/dev/null
    done
    shots=$n
  fi
  n=$(lines BURST | wc -l)
  if [ "$n" -gt "${bursts:-0}" ]; then
    lines BURST | tail -n $((n - ${bursts:-0})) | sed 's/.*\] BURST //' | while read -r bname bsecs; do
      [ "$MODE" != headless ] && powershell.exe -NoProfile -ExecutionPolicy Bypass -File "$(cygpath -w "$HERE/capture_burst.ps1")" -Out "$(cygpath -w "$OUT")" -Name "$bname" -Seconds "${bsecs:-3}" >/dev/null &
    done
    bursts=$n
  fi
  n=$(lines PRESS | wc -l)
  if [ "$n" -gt "$presses" ]; then
    lines PRESS | tail -n $((n - presses)) | sed 's/.*\] PRESS //' | while read -r cmd a1 a2 a3; do
      if [ "$MODE" = headless ]; then echo "(headless: PRESS $cmd not sent)"
      else powershell.exe -NoProfile -ExecutionPolicy Bypass -File "$(cygpath -w "$HERE/press_key.ps1")" "$cmd" "${a1:-}" "${a2:-}" "${a3:-}" | tee -a "$OUT/skipped.txt"; fi
    done
    presses=$n
  fi
  [ -n "$(lines DONE)" ] && { result=done; break; }
  [ $(( $(date +%s) - start )) -gt 20 ] && ! running && { result="game exited"; break; }
done
echo "== $NAME: $result after $(( $(date +%s) - start )) s"
skipped=$(grep -c "not sent" "$OUT/skipped.txt" 2>/dev/null || true)
[ "${skipped:-0}" -gt 0 ] && echo "NOTE: $skipped input(s) not sent because another window was in front of the game - rerun with the game window left alone"
lines "PASS\|FAIL" | sed 's/.*\[TACSTest\] //'
grep -a "\[TACS\] error\|\[TACS\].*failed" "$LOG" 2>/dev/null | tail -5
[ "$result" = done ] && [ -z "$(lines FAIL)" ] && { echo "RESULT: PASS"; exit 0; }
echo "RESULT: FAIL"; exit 1
