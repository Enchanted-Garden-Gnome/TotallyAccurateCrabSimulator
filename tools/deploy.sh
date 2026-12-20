#!/usr/bin/env bash
# Installs the battle sandbox into the game's UE4SS Mods folder as ue4ss/Mods/TACS:
#   Scripts/   the Lua part, from mod/TACS/Scripts
#   dlls/main.dll   the native part: mod/TACS/dlls/main.dll, the prebuilt copy kept in the repository. If you
#                   build the native part yourself (native/build.bat) and your build is newer, it is copied
#                   over that file first, so committing it puts your build into the next release.
#
#   tools/deploy.sh            install (replaces an installed copy, keeping the player's settings.txt, saves/
#                              and pictures/)
#   tools/deploy.sh --remove   uninstall: deletes the whole folder, the player's settings, saves and pictures
#                              included
#
# CRAB_WIN64: the game's Binaries/Win64 folder (default: Steam's standard install path).
# TACS_BUILD_DIR: where native/build.bat puts its output (default C:/dev/tacs/build).
set -euo pipefail
REPO="$(cd "$(dirname "$0")/.." && pwd)"
MODS="${CRAB_WIN64:-/c/Program Files (x86)/Steam/steamapps/common/Crab Champions/CrabChampions/Binaries/Win64}/ue4ss/Mods"
TARGET="$MODS/TACS"
[ -d "$MODS" ] || { echo "game Mods folder not found: $MODS" >&2; exit 1; }

if [ "${1:-}" = "--remove" ]; then
  rm -rf "$TARGET"
  echo "removed $TARGET (with its settings, saved battles and pictures)"
  exit 0
fi

BUILD="${TACS_BUILD_DIR:-/c/dev/tacs/build}"
SHIPPED="$REPO/mod/TACS/dlls/main.dll"
BUILT="$(find "$BUILD" -name TACS.dll -printf '%T@ %p\n' 2>/dev/null | sort -n | tail -1 | cut -d' ' -f2-)"
if [ -f "$BUILT" ] && { [ ! -f "$SHIPPED" ] || [ "$BUILT" -nt "$SHIPPED" ]; } && ! cmp -s "$BUILT" "$SHIPPED"; then
  mkdir -p "$(dirname "$SHIPPED")"
  cp "$BUILT" "$SHIPPED"
  echo "updated mod/TACS/dlls/main.dll from your build ($BUILT)"
fi
DLL="$SHIPPED"
[ -f "$DLL" ] || { echo "mod/TACS/dlls/main.dll is missing - build the native part with native\\build.bat" >&2; exit 1; }
[ -d "$REPO/mod/TACS/Scripts" ] || { echo "mod/TACS/Scripts not found" >&2; exit 1; }

# The player's settings, saved battles and pictures are kept across installs: set aside first, put back over
# the shipped (empty) folders. If the install fails half way, the message says where they are.
KEEP_DIR="$(mktemp -d)"
trap 'echo "install failed: your settings, saved battles and pictures are kept in $KEEP_DIR" >&2' ERR
for item in settings.txt saves pictures; do
  [ -e "$TARGET/Scripts/$item" ] && cp -a "$TARGET/Scripts/$item" "$KEEP_DIR/"
done
rm -rf "$TARGET"
mkdir -p "$TARGET/dlls"
cp -r "$REPO/mod/TACS/Scripts" "$TARGET/Scripts"
for item in settings.txt saves pictures; do
  if [ -d "$KEEP_DIR/$item" ]; then mkdir -p "$TARGET/Scripts/$item"; cp -a "$KEEP_DIR/$item/." "$TARGET/Scripts/$item/"
  elif [ -f "$KEEP_DIR/$item" ]; then cp -a "$KEEP_DIR/$item" "$TARGET/Scripts/$item"; fi
done
cp "$DLL" "$TARGET/dlls/main.dll"
: > "$TARGET/enabled.txt"
rm -rf "$KEEP_DIR"
trap - ERR
echo "installed to $TARGET"
