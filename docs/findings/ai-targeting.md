# AI targeting

**Question:** how does an enemy choose whom to attack, and how can it be made to choose an enemy?

**Answer:** each enemy's AI controller runs a target picker on a timer (about every 2 s). It keeps the current
target while the enemy is mid-attack, and otherwise picks among the **players only**. The native mod hooks
this picker: after the game's own choice, an enemy that has a team gets the nearest living character of
another team instead.

Found 2026-12-17 by disassembling the game (build 2470); confirmed in-game with
`NATIVE=1 tools/teamtest/teamtest.sh`. Addresses are at the default image base `0x140000000`.

## The picker: `0x140c7d5c0` (`ACrabEnemyAIC`, called `PickTarget` in the mod)

Found as one of the three functions that write `ACrabEnemyAIC::BestEnemyC` (offset `0x368`); the other two are
the constructor (`0x140c7c5f0`, also sets the timer interval at `+0x370` to 2.0) and a function that clears the
target (`0x140c7d1d0`).

1. Gets the world's game state and checks it is an `ACrabGS`; returns if the AI has no enemy (`OwnedC`, `+0x358`).
2. If there is a current target, it is alive (`0x140c98860`) and the enemy is busy (`0x140c82660`), it keeps it.
3. Otherwise it walks the game state's `PlayerArray`, takes each player state's pawn (`+0x280`) that is an
   `ACrabC`, and picks one relative to the enemy's location with `0x140d12b00`.
4. Writes the choice to `BestEnemyC` (`+0x368`) and to the enemy itself (`0x140c87bb0` stores it at
   `ACrabEnemyC + 0x820`), then calls `0x140c7ecf0`, which points the controller's focus at it
   (`AAIController::SetFocus`, virtual slot `0x800`).
5. Re-arms its timer (interval `+0x370` plus `+0x350`) with itself as the callback.

Helpers:

| Address | What it does |
|---|---|
| `0x140c98860` | "is alive": not about to be eliminated (`+0x658`) and not eliminated (`bIsEliminated`, `+0x680`) |
| `0x140c82660` | "is busy": the enemy is in the middle of an action, so the picker keeps its target |
| `0x140c87bb0` | `enemy + 0x820 = target` |
| `0x140c7ecf0` | point the AI controller's focus at `BestEnemyC` (or clear it when the current action clears focus) |

## How the mod uses it

The hook calls the game's picker first (so its timer keeps running), then, for an enemy with a team and only
while sandbox mode is on:

- keeps the current target if it is a living character of another team and the enemy is busy (as the game does);
- otherwise writes the nearest living character of another team to `BestEnemyC` and `enemy + 0x820` and calls
  `0x140c7ecf0`. With no opponents left the target is cleared.

## Result

With the Lua test only assigning teams (no Lua steering), on island 1:

- 25 of 27 enemies died in 13 s; 24 kills by the other team, 0 by their own team, 1 slug self-kill.
- 0 of 21 sampled enemy targets were the player (4 had no target for a moment).
- Native log: 45 hits between teams allowed, 11 same-team hits blocked, 41 retargets.

Log: `logs/team_native.log`.

## Not yet checked

- Ranged enemies (projectiles) and enemies with shields or elite buffs. Island 1 has almost none; this needs
  spawning (phase 2) or tests on later islands.
- Whether actions use other target sources than `+0x820` / the focus (for example area strikes placed at
  "current location" of a target).

## Ranged units: where they stand (checked 2026-12-19)

How an enemy moves is set per type (`FCrabAISettings.MovementType`): `MoveDirectlyToEnemy` (20 types, e.g. melee
crabs), `MoveToPredictedEnemyLoc` (7) or `MoveToRangedActionLoc` (34: skulls, hornets, pumpkins, limpets, gun
crabs, ants...). The last ones pick a firing spot with the game's environment queries (`EQS_FindCloseAttackLoc`
12.5-30 m, `EQS_FindRangedAttackLoc` 25-60 m, `EQS_FindFarAttackLoc` 50-75 m; only spots with a clear line to
the target; a random one of the best 25%; again every 0.4-6 s; ring rules from the Crab Champions Wiki). Their
contexts are the game's `BP_EQC_BestEnemyC` / `BP_EQC_BestEnemyCoreLoc`, which read the AI's `BestEnemyC` - the
field the mod's PickTarget hook writes. So in the sandbox, ranged units place themselves around their sandbox
target exactly as they would around the player; the mod changes only who the target is.

Measured on Tropical_Arena_E (`ranged` scenario): six ranged types against standing targets targeted enemy units
only (never the crab); median distances to their target, sandbox vs the same units against the crab in the
game's own mode: Sniper 15 / 10 m, Skull 12 / 15, Hornet 10 / 25, Launcher 25 / 22, Laser 53 / 39, Minigun 36 /
23. Spots are random, so one run differs from the next (the Laser Crab gave 22-53 m over four runs).
