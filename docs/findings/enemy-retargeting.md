# Enemy retargeting

**Question:** can enemies be told to attack other enemies instead of the player?

**Answer:** yes. Setting the enemy AI controller's `BestEnemyC` to another enemy makes it walk to that enemy
and use its attacks on it. The game's own AI keeps switching targets back to the player, so the target must
be set again continuously (every 0.1 s works).

Tested 2026-12-17 with `tools/teamtest/`, game build 2470, island 1.

## How it works

- Every enemy is an `ACrabEnemyC`, controlled by an `ACrabEnemyAIC`.
- `ACrabEnemyAIC` has a property `BestEnemyC` of type `ACrabC*`. `ACrabC` is the base class of **both**
  `ACrabPlayerC` (players) and `ACrabEnemyC` (enemies), so pointing it at an enemy is type-valid.
- The test mod splits the enemies into two teams (alternating as they spawn) and, every 0.1 s, sets each
  enemy's `BestEnemyC` to the nearest living enemy of the other team. It also calls `K2_SetFocus` on it.
- The player's crab is made invulnerable (`bIsInvulnerable`, `HC.bCanBeEliminated = false`) and never fires.

## Results

- Enemies walked up to their new targets (70-200 units away within 3 s) and attacked them: crabs used their
  melee attacks (`Crab_Melee_L`, `Crab_Melee_R`) on their targets for the whole test.
- The native AI picks a new target (the player) about 20-40 times per second across ~20 enemies. Re-setting
  the target every 0.1 s keeps them on the enemy target in practice.
- **Without further changes the attacks do no damage**: in 150 s no enemy lost health to another enemy.
  The only deaths were slugs using their proximity explosion, which kills the slug itself.
  The reason is a native damage check, see [Damage filter](damage-filter.md).

The log of the unpatched 150-second run was not kept (the patched run overwrote it). The runs used to verify
the test's exit conditions reproduced it: "stalemate: no damage for 20 s", with only self-kills.

## For a real mod

- Re-setting the target from Lua every 0.1 s works but fights the native AI. A native (C++) hook on the AI's
  target selection would be cleaner and cheaper.
- `ACrabEnemyC` has `bShouldBeIgnoredByPlayerTargeting`, and targeting helpers at `0x140d14360` and
  `0x140d00a10` use the hostility check described in [Damage filter](damage-filter.md); these are the places
  to look for how targets are chosen.
