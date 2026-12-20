#!/usr/bin/env bash
# teamtest.sh - do Crab Champions enemies fight each other when split into two teams?
#
# A research tool from before the sandbox existed (the results are in docs/findings/enemy-retargeting.md and
# damage-filter.md). The sandbox's own tests are tools/sandboxtest. PATCH=1 patches the game's code at a fixed
# address of game build 2470 (patch_candamage.py); the native mod now does this properly with a hook.
#
#   tools/teamtest/teamtest.sh                 windowed game, enemies retargeted, damage NOT patched
#   PATCH=1 tools/teamtest/teamtest.sh         also patch CanDamage in memory so enemies can hurt enemies
#
# Optional settings (environment variables):
#   DURATION=180   most seconds the fight may last          STALL=20   end after this many seconds with no damage
#   HEADLESS=1     run without a window (-nullrhi -nosound)
#   ARENA=lobby    fight in the lobby instead of on island 1 (only ARMY enemies; needs NATIVE=1)
#   ARENA=/Game/Island/Tropical/Arena/Tropical_Arena_C   open that map directly (no run) and fight there
#   ARMY="Crab*6@1 Ant*6@2"   spawn these enemies on these teams (needs NATIVE=1); see TeamTest/Scripts/main.lua
#   NATIVE=1       also install the TACS native mod (built TACS.dll) with sandbox mode on, and show its log lines
#
# What it does: backs up your saves, settings and Crab Trials records; installs the TeamTest UE4SS mod;
# starts the game; waits until the mod reports a result (or the game exits); then closes the game,
# removes the mod and restores everything, even if the script is interrupted (tools/common.sh).
# Results go to tools/teamtest/out/team.log; exit code 0 when the mod reported a result.
# The game must not be running when you start it.
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
. "$HERE/../common.sh"
MOD="$MODS/TeamTest"; NMOD="$MODS/TACS"
B="$HERE/backup/$(date +%Y%m%d_%H%M%S)"; OUT="$HERE/out"
DURATION="${DURATION:-180}"; STALL="${STALL:-20}"
running && { echo "the game is running - close it first" >&2; exit 2; }
if [ "${NATIVE:-0}" = 1 ] && [ -e "$NMOD" ]; then echo "$NMOD already exists (an installed sandbox) - not touching it" >&2; exit 2; fi

mkdir -p "$B" "$OUT"; rm -f "$OUT/team.log" "$OUT/team_done.txt"
restore() {
  close_game
  [ -f "$LOG" ] && cp "$LOG" "$OUT/UE4SS.log"
  saves_changed "$B" && { echo "NOTE: the save folder changed during the test (restoring the backup now):"; diff -rq "$SAVES" "$B/SaveGames"; }
  rm -rf "$MOD"; [ "${NATIVE:-0}" = 1 ] && rm -rf "$NMOD"
  restore_player_data "$B"
  [ ! -d "$MOD" ] && [ ! -d "$NMOD" -o "${NATIVE:-0}" != 1 ] && ! running && echo "restored saves and settings, mod removed, game closed"
  prune_backups "$HERE/backup"
}
trap restore EXIT
backup_player_data "$B" || { echo "the backup failed - not starting the test" >&2; exit 2; }

mkdir -p "$MOD/Scripts"; cp "$HERE/TeamTest/Scripts/"*.lua "$MOD/Scripts/"
cp "$HERE/../../mod/TACS/Scripts/unitlist.lua" "$MOD/Scripts/enemies.lua"   # the enemy list lives with the sandbox mod
echo "${ARENA:-island}" > "$MOD/Scripts/ARENA"; echo "${ARMY:-}" > "$MOD/Scripts/ARMY"
printf '%s/\n' "$(cygpath -m "$OUT")" > "$MOD/Scripts/OUTDIR"
echo "$DURATION" > "$MOD/Scripts/DURATION"; echo "$STALL" > "$MOD/Scripts/STALL"; : > "$MOD/enabled.txt"
if [ "${NATIVE:-0}" = 1 ]; then
  DLL="$(newest_dll)"
  [ -f "$DLL" ] || { echo "TACS.dll not found in $BUILD_DIR - build it with native/build.bat first"; exit 1; }
  mkdir -p "$NMOD/dlls"; cp "$DLL" "$NMOD/dlls/main.dll"; : > "$NMOD/enabled.txt"; : > "$NMOD/sandbox_on.txt"
fi

ARGS=(-windowed -ResX=1280 -ResY=720); [ "${HEADLESS:-0}" = 1 ] && ARGS=(-nullrhi -nosound -unattended)
launch_game "${ARGS[@]}"

if [ "${PATCH:-0}" = 1 ]; then
  for i in $(seq 1 30); do sleep 1; running && break; done
  sleep 10  # let the module finish loading before writing to it
  python "$(cygpath -w "$HERE/patch_candamage.py")" || { echo "patch failed - stopping"; exit 1; }
fi

# Startup + travel to island 1 takes about a minute; then the mod ends the fight by itself.
r=timeout
for i in $(seq 1 $(( (DURATION + 180) / 2 ))); do
  sleep 2
  [ -f "$OUT/team_done.txt" ] && { r="done: $(cat "$OUT/team_done.txt")"; break; }
  [ $i -gt 10 ] && ! running && { r="game exited early"; break; }
done
echo "== result: $r"
grep -E "^(START|SUMMARY|DONE|ERR)" "$OUT/team.log" 2>/dev/null
[ "${NATIVE:-0}" = 1 ] && grep -a "\[TACS\]" "$LOG" 2>/dev/null
case "$r" in done*) exit 0 ;; *) exit 1 ;; esac
