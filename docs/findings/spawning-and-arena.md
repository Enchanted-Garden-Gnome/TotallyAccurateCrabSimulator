# Spawning and the arena

**Questions:** how can the mod spawn any enemy, and where should battles happen?

**Answers:** the native mod calls the game's own enemy spawn function, which works for all 62 enemy types.
Battles happen in the **lobby**: enemies can walk around there, and nothing a battle does there touches your
run statistics.

> **Later:** the sandbox moved its battles to the real islands, loaded without a run (see
> [Battles on real islands](islands.md)). The lobby stays useful for tests. The playable enemy types are 61:
> the 62 below without the lobby's Target Dummy.

Found and tested 2026-12-17 (game build 2470) with `tools/teamtest/teamtest.sh` (`ARENA=lobby`, `ARMY=...`).
Addresses are at the default image base `0x140000000`.

## The game's spawn function: `ACrabLM::SpawnEnemy` (`0x140cde290`)

`SpawnEnemy(LM* this, UClass* enemy_class, FVector* location, FRotator* rotation, bool count)`; `ACrabLM` is the
level manager, which exists in the lobby as well as on islands.

1. Traces down from the location to the ground (`0x140d0ef10`, max 50 000 units) and writes the hit back into
   `location`, then adds 250 to its height.
2. Checks that the class is a child of `ACrabEnemyC`, and spawns it (`UWorld::SpawnActor`, `0x142335a20`). The
   enemy's AI controller is created by the engine as usual.
3. Sets the rotation (yaw only) and applies the level's enemy stats (`0x140c82f70` with `LM + 0x500`: health,
   movement, action and damage multipliers, and the chance of random buffs).
4. Only if `count`: binds the enemy's elimination to `LM::OnEnemyEliminated` (`0x140cd8ae0`) and increases the
   alive counter (`LM + 0x524`). The mod passes `false`, so sandbox enemies never affect waves or clearing an
   island.

The native mod exposes it to Lua as `TACS_SpawnEnemy(class_address, x, y, z, yaw, team)`. Lua loads the enemy
class first (UE4SS `LoadAsset`, then `StaticFindObject("/Game/<path>.<id>_C")`); the class paths of all 62
types are in `mod/TACS/Scripts/unitlist.lua` (teamtest.sh copies it into its test mod as `enemies.lua`).

## Results

| Test | Result |
|---|---|
| One of each of the 62 types, one team, lobby | all 62 spawned; none died; none targeted the player |
| 6 Crabs vs 6 Crabs, lobby | real fight within 3 s (melee at 94-186 units); every death credited to the other team |
| Movement in the lobby | enemies walked 450-6 200 units on average per fight: the lobby has enemy navigation |

### Things to know

- **Lobby stats are lower than island stats.** A Crab spawns with 15 health in the lobby and 37 on island 1,
  because the spawn function applies the current level's enemy multipliers. Unit strength in the sandbox
  needs its own decision (phase 4).
- **The lobby has two Target Dummies**, which are enemies (`ACrabTargetDummyC`) with about 10^11 health. They
  must not be put on a team, or the other team attacks them forever.
- **Spawned enemies have no buff.** Random buffs (Shielded, Armored, ...) are rolled for island enemies. The
  test can set one afterwards (`EnemyBuff`, then `OnRep_EnemyBuff`), e.g. `ARMY="Crab*1@1+Shielded"`.
- Some matchups end without a winner: attacks keep missing moving targets, and shots are absorbed by teammates
  standing in the way (the mod blocks the damage, but the projectile is still used up). Seen with Skulls vs
  Fire Skulls and Hammer Crabs vs Ancient Rocks. A time limit or sudden death will be needed (phase 4).

## Phase 1 checks done with spawning

Fights in the lobby, two teams, native teams on (logs in `logs/phase1/`):

| Attack kind | Fight | Result |
|---|---|---|
| Projectiles | 5 Skulls vs 5 Fire Skulls | Fire Skulls killed 4 Skulls; Fire Skulls lost 60-120 health to Skull projectiles |
| Enemy weapons | 4 Shotgun Crabs vs 4 Minigun Crabs | Minigun Crabs won 4-0 in 13 s |
| Strikes / area attacks | 4 Hammer Crabs vs 2 Ancient Rocks | Ancient Rocks killed 3 Hammer Crabs |
| Elites | Elite Fire Crab vs Elite Lightning Crab | Elite Fire Crab won |
| Shields | 1 Shielded Grub vs 4 Armored Crabs | see below |

No fight had an own-team kill, and no enemy targeted the player.

**Shields needed a fix.** A Shielded enemy ignores all damage except a Melee hit from a *hostile* character,
which breaks the shield (`ACrabEnemyC` take-damage `0x140c850a0`: buff at `enemy + 0x7E8` is 1, damage type at
`DamageInfo + 0xC` is 3 = Melee, then `IsHostile(enemy, attacker)`). The game's `IsHostile` (`0x140c989f0`)
says two enemies are never hostile, so a shielded unit was invulnerable to the other team. The native mod now
also hooks `IsHostile`: in sandbox mode, characters on different teams are hostile.

| Shielded Grub vs 4 Armored Crabs | Grub's shield | Grub's health |
|---|---|---|
| without the `IsHostile` hook | never broke | 75 of 75 for the whole fight |
| with the hook | broke | dropped to 18 |

## Not yet checked

- Player turrets and abilities inside a battle (they belong to the player, who has no team).
- Very large battles (performance) and bosses fighting.
