#!/usr/bin/env bash
# speedtest.sh - how fast can headless Crab Champions run?
#
# A research tool (results in docs/findings/headless-speed.md), not part of the sandbox's tests.
#
#   tools/speedtest/speedtest.sh LABEL COPIES DILATION DURATION [extra game arguments...]
#   e.g.  CONSOLE="t.MaxFPS 0" tools/speedtest/speedtest.sh unc10 1 10 40
#
# Starts COPIES headless games (-nullrhi -nosound) with the SpeedTest UE4SS mod. Each one starts a run,
# goes to island 1, applies the time DILATION and any CONSOLE commands (separate several with ";"), then
# measures game seconds per real second for DURATION seconds. Results: tools/speedtest/out/LABEL/.
# Your saves, settings and Crab Trials records are backed up first and restored afterwards, and the mod
# is removed, even if the script is interrupted (tools/common.sh). Exit code 0 when every copy finished.
# The game must not be running when you start it.
set -uo pipefail
[ $# -ge 4 ] || { echo "usage: tools/speedtest/speedtest.sh LABEL COPIES DILATION DURATION [game arguments...]" >&2; exit 2; }
LABEL="$1"; N="$2"; DIL="$3"; DUR="$4"; shift 4
HERE="$(cd "$(dirname "$0")" && pwd)"
. "$HERE/../common.sh"
MOD="$MODS/SpeedTest"
B="$HERE/backup/$(date +%Y%m%d_%H%M%S)"; OUT="$HERE/out/$LABEL"
running && { echo "the game is running - close it first" >&2; exit 2; }
mkdir -p "$B" "$OUT"; rm -f "$OUT"/*
restore() {
  close_game
  [ -f "$LOG" ] && cp "$LOG" "$OUT/UE4SS.log"
  rm -rf "$MOD"
  restore_player_data "$B"
  [ ! -d "$MOD" ] && ! running && echo "restored, mod removed, no game running"
  prune_backups "$HERE/backup"
}
trap restore EXIT
backup_player_data "$B" || { echo "the backup failed - not starting" >&2; exit 2; }
mkdir -p "$MOD/Scripts"; cp "$HERE/SpeedTest/Scripts/main.lua" "$MOD/Scripts/"
printf '%s/\n' "$(cygpath -m "$OUT")" > "$MOD/Scripts/OUTDIR"; echo "$DIL" > "$MOD/Scripts/DILATION"; echo "$DUR" > "$MOD/Scripts/DURATION"; : > "$MOD/enabled.txt"; printf '%s\n' "${CONSOLE:-}" | tr ';' '\n' > "$MOD/Scripts/CONSOLE"
for i in $(seq 1 "$N"); do
  launch_game -nullrhi -nosound -unattended "$@"
  sleep 2
done
T=$((DUR + 200)); r=timeout
for i in $(seq 1 $((T / 2))); do
  sleep 2
  d=$(ls "$OUT"/speed_done_* 2>/dev/null | wc -l); [ "$d" -ge "$N" ] && { r=ok; break; }
  [ $i -gt 10 ] && ! running && { r="game exited early"; break; }
done
echo "== $LABEL: copies=$N dilation=$DIL args=[$*] result=$r"
grep -h "RESULT\|DONE\|ERR\|never\|island" "$OUT"/speed_*.log 2>/dev/null
[ "$r" = ok ]
