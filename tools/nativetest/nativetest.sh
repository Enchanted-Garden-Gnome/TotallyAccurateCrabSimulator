#!/usr/bin/env bash
# nativetest.sh - does the TACS native mod load in the game?
#
#   tools/nativetest/nativetest.sh [path/to/TACS.dll]     (default: the newest TACS.dll in TACS_BUILD_DIR)
#   SANDBOX=1 tools/nativetest/nativetest.sh              start with sandbox mode on (hooks CanDamage)
#   WINDOWED=1 tools/nativetest/nativetest.sh             show the game window instead of running headless
#
# Installs the DLL as ue4ss/Mods/TACS/dlls/main.dll (enabled with an enabled.txt), starts the game and
# watches UE4SS.log. It stops as soon as the result is clear:
#   pass - the mod loaded, found all its game functions by pattern (exactly one match each), and
#          sandbox off: did NOT hook anything / SANDBOX=1: hooked them and switched sandbox mode on
#   fail - a pattern was not found, hooking failed, the game exited or crashed, or 120 s passed
# Then it closes the game, removes the mod and restores your saves, settings and Crab Trials records,
# even if interrupted (tools/common.sh). An installed copy of the sandbox is set aside and put back.
# Exit code: 0 pass, 1 fail, 2 could not start. The game must not be running when you start it.
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
. "$HERE/../common.sh"
DLL="${1:-$(newest_dll)}"
[ -f "$DLL" ] || { echo "TACS.dll not found in $BUILD_DIR - build it with native\\build.bat first" >&2; exit 2; }
MOD="$MODS/TACS"
B="$HERE/backup/$(date +%Y%m%d_%H%M%S)"; OUT="$HERE/out"
running && { echo "the game is running - close it first" >&2; exit 2; }

mkdir -p "$B" "$OUT"
installed=0
restore() {
  close_game
  [ -f "$LOG" ] && cp "$LOG" "$OUT/UE4SS.log"
  [ "$installed" = 1 ] && rm -rf "$MOD"
  restore_player_data "$B"
  [ -e "$B/installed_TACS" ] && { [ ! -e "$MOD" ] && mv "$B/installed_TACS" "$MOD" && echo "put the installed TACS back" \
    || echo "NOTE: your installed TACS is still in $B/installed_TACS"; }
  [ ! -e "$B/installed_TACS" ] && ! running && echo "restored saves and settings, test mod removed, game closed"
  prune_backups "$HERE/backup"
}
trap restore EXIT
backup_player_data "$B" || { echo "the backup failed - not starting the test" >&2; exit 2; }
if [ -e "$MOD" ]; then mv "$MOD" "$B/installed_TACS" || { echo "could not set aside $MOD" >&2; exit 2; }; echo "set aside the installed TACS"; fi

installed=1
mkdir -p "$MOD/dlls"; cp "$DLL" "$MOD/dlls/main.dll"; : > "$MOD/enabled.txt"
[ "${SANDBOX:-0}" = 1 ] && : > "$MOD/sandbox_on.txt"
echo "installed $DLL"
ARGS=(-nullrhi -nosound -unattended); [ "${WINDOWED:-0}" = 1 ] && ARGS=(-windowed -ResX=1280 -ResY=720)
start=$(date +%s)
launch_game "${ARGS[@]}"

fresh() { [ -f "$LOG" ] && [ "$(stat -c %Y "$LOG")" -ge "$start" ]; }
has() { grep -qa "\[TACS\] $1" "$LOG"; }
r="fail: timeout"
for i in $(seq 1 120); do
  sleep 1
  if fresh; then
    if has "cannot" || has "failed" || has "not found (" || has "some game functions are missing"; then r="fail: see the [TACS] lines below"; break; fi
    if has "all game functions found"; then
      if [ "${SANDBOX:-0}" = 1 ]; then
        has "sandbox mode ON" && has "hooked CanDamage" && has "hooked PickTarget" && { r="pass (sandbox on, CanDamage and PickTarget hooked)"; break; }
      else
        sleep 3  # give a wrongly enabled sandbox a moment to show up
        has "hooked" && { r="fail: hooked without sandbox mode"; break; }
        r="pass (sandbox off, nothing hooked)"; break
      fi
    fi
  fi
  [ $i -gt 10 ] && ! running && { r="fail: game exited"; break; }
done
echo "== result: $r after $(( $(date +%s) - start )) s"
grep -a "TACS" "$LOG" 2>/dev/null | head -10
case "$r" in pass*) exit 0 ;; *) exit 1 ;; esac
