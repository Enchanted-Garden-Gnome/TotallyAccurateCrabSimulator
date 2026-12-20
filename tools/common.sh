# common.sh - what the test runners (sandboxtest, nativetest, teamtest, speedtest) share. Source it:
#   . "$(dirname "$0")/../common.sh"
#
# Settings (environment variables):
#   CRAB_WIN64      the game's Binaries/Win64 folder (default: Steam's standard install path)
#   TACS_BUILD_DIR  where native/build.bat puts its output (default C:/dev/tacs/build)
#
# The runners start the game with test mods installed. Before that they back up your saves, settings and,
# if installed, the Crab Trials mod's records (another mod whose records a test run could change), and put
# them back afterwards. A backup is checked before anything is restored from it: if it is not complete, your
# files are left as they are.

WIN64="${CRAB_WIN64:-/c/Program Files (x86)/Steam/steamapps/common/Crab Champions/CrabChampions/Binaries/Win64}"
EXE=CrabChampions-Win64-Shipping.exe
MODS="$WIN64/ue4ss/Mods"; LOG="$WIN64/ue4ss/UE4SS.log"; CT="$MODS/CrabTrials/data"
SAVED="$LOCALAPPDATA/CrabChampions/Saved"; SAVES="$SAVED/SaveGames"; INI="$SAVED/Config/WindowsNoEditor"
BUILD_DIR="${TACS_BUILD_DIR:-/c/dev/tacs/build}"

[ -d "$MODS" ] || { echo "the game's UE4SS Mods folder was not found: $MODS (set CRAB_WIN64)" >&2; exit 2; }

# Is the game running? (CSV output, because the normal table cuts image names to 25 characters.)
running() { tasklist //FI "IMAGENAME eq $EXE" //FO CSV //NH 2>/dev/null | grep -qi "$EXE"; }

# The newest TACS.dll the native build made, or else the prebuilt copy in the repository (mod/TACS/dlls/main.dll).
newest_dll() {
  local built
  built="$(find "$BUILD_DIR" -name TACS.dll -printf '%T@ %p\n' 2>/dev/null | sort -n | tail -1 | cut -d' ' -f2-)"
  if [ -n "$built" ]; then echo "$built"; else echo "$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)/mod/TACS/dlls/main.dll"; fi
}

# backup_player_data DIR - copies the saves, settings and Crab Trials records into DIR and checks the copies.
# Returns 1 (and says why) if the backup is not complete; restore_player_data then leaves everything alone.
backup_player_data() {
  local b="$1"
  mkdir -p "$b" || return 1
  if [ -d "$SAVES" ]; then
    cp -a "$SAVES" "$b/SaveGames" && diff -rq "$SAVES" "$b/SaveGames" >/dev/null || { echo "could not back up $SAVES" >&2; return 1; }
  else
    : > "$b/no_SaveGames" # (a new player: the test's own saves are removed afterwards)
  fi
  if [ -d "$INI" ]; then
    cp -a "$INI" "$b/ini" && diff -rq "$INI" "$b/ini" >/dev/null || { echo "could not back up $INI" >&2; return 1; }
  fi
  if [ -d "$CT" ]; then
    cp -a "$CT" "$b/ct" && diff -rq "$CT" "$b/ct" >/dev/null || { echo "could not back up $CT" >&2; return 1; }
  fi
  : > "$b/complete"
}

# restore_player_data DIR - puts back what backup_player_data saved in DIR (only from a complete backup).
restore_player_data() {
  local b="$1"
  if [ ! -f "$b/complete" ]; then
    echo "NOTE: no complete backup in $b - your saves and settings were left as they are" >&2
    return 1
  fi
  if [ -d "$b/SaveGames" ]; then rm -rf "$SAVES"; cp -a "$b/SaveGames" "$SAVES"
  elif [ -f "$b/no_SaveGames" ]; then rm -rf "$SAVES"; fi
  [ -d "$b/ini" ] && cp -a "$b/ini/." "$INI/"
  [ -d "$b/ct" ] && { rm -rf "$CT"; cp -a "$b/ct" "$CT"; }
  local bad=0
  [ -d "$b/SaveGames" ] && { diff -rq "$SAVES" "$b/SaveGames" || bad=1; }
  [ -d "$b/ini" ] && { diff -rq "$INI" "$b/ini" || bad=1; }
  [ -d "$b/ct" ] && { diff -rq "$CT" "$b/ct" || bad=1; }
  return $bad
}

# Did the saves change during the test? (checked before restoring)
saves_changed() { [ -d "$1/SaveGames" ] && ! diff -rq "$SAVES" "$1/SaveGames" >/dev/null 2>&1; }

# Closes the game (and its crash reporter).
close_game() { taskkill //IM "$EXE" //F >/dev/null 2>&1; taskkill //IM CrashReportClient.exe //F >/dev/null 2>&1; sleep 4; }

# launch_game ARGS... - starts the game in the background. SteamAppId stops it from relaunching itself
# through Steam (which shows a popup).
launch_game() { ( cd "$WIN64" && SteamAppId=774801 SteamGameId=774801 "./$EXE" "$@" >/dev/null 2>&1 & ); }

# prune_backups DIR - keeps the 10 newest backups in DIR (each run makes one). A backup that still holds a
# set-aside installed mod (installed_TACS: a run that could not put it back) is never removed.
prune_backups() {
  ls -1d "$1"/[0-9]* 2>/dev/null | sort | head -n -10 | while read -r old; do
    [ -e "$old/installed_TACS" ] || rm -rf "$old"
  done
}
