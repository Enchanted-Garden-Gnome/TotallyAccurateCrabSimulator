#!/usr/bin/env bash
# suite.sh - runs every sandbox test scenario with sandboxtest.sh: the headless ones, then the windowed ones.
#
#   tools/sandboxtest/suite.sh                  everything (about three hours; leave the game window alone)
#   tools/sandboxtest/suite.sh headless         only the headless scenarios (no window, about 30 minutes)
#   tools/sandboxtest/suite.sh windowed         only the windowed ones (about 45 minutes)
#   tools/sandboxtest/suite.sh long             only the long headless ones: every unit type fights, and a
#                                               battle on every island (about an hour each)
#   TEST_ISLAND=Tropical_Arena_C tools/sandboxtest/suite.sh    the same on a floating island
#
# Prints one line per scenario and a summary; exit code 0 when every scenario passed. A windowed scenario
# can fail because its input did not reach the game (another window in front, or a slow click): the runner
# says so ("inputs not sent"); run that scenario again on its own.
#
# Not in the suite (manual tools, run them by name): sweep (every island, long), travel_stress (25 trips),
# picker_shots (screenshots of the picker), pictures_all_full (every island's picture, TIMEOUT=1800),
# probe_attack (UNITS=Slug,Starfish: what a unit targets and whether its hits land, second by second).
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
WHICH="${1:-all}"

# headless: the battle logic, rules, saves and data (no rendering needed)
HEADLESS="battle battle_children buffs children cinematic ending extras modifiers_arena modifiers_core
  modifiers_mix modifiers_units ranged rules saves_data saves_load strength_effects strength_game
  strength_math strength_spawn summon_stress"
# windowed: the screens, real input and anything that renders (pictures)
WINDOWED="camera escape extras_window flows marks menus pause_results picker picker_run playthrough
  saves_window saves_pages settings setup skeleton travel ui interrupts pictures_units pictures_island pictures_all"
# long (headless): every unit type and every island
LONG="units_all islands_all"

passed=0; failed=()
run() { # run NAME MODE [VAR=value ...]
  local name="$1" mode="$2"; shift 2
  local result
  result=$(env "$@" "$HERE/sandboxtest.sh" "$name" "$mode" 2>&1 | grep -a "RESULT" | tail -1)
  echo "$name ($mode): ${result:-RESULT: FAIL (no result)}"
  if [ "$result" = "RESULT: PASS" ]; then passed=$((passed + 1)); else failed+=("$name"); fi
}

if [ "$WHICH" = all ] || [ "$WHICH" = headless ]; then
  # (TIMEOUT 450: the longest, modifiers_units, takes about 5 minutes)
  for t in $HEADLESS; do run "$t" headless TIMEOUT=450; done
  run pictures_data headless PICTURES=fresh # (needs an empty pictures folder)
fi
if [ "$WHICH" = all ] || [ "$WHICH" = windowed ]; then
  for t in $WINDOWED; do run "$t" windowed; done
fi
if [ "$WHICH" = all ] || [ "$WHICH" = long ]; then
  for t in $LONG; do run "$t" headless TIMEOUT=3600; done
fi

echo "== $passed passed, ${#failed[@]} failed${failed:+: ${failed[*]}}"
[ ${#failed[@]} -eq 0 ]
