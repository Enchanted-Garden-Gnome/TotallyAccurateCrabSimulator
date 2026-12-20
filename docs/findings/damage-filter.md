# Damage filter

**Question:** why do enemy attacks not hurt other enemies, and can that be changed?

**Answer:** one native function, `CanDamage`, refuses any hit where neither the attacker nor the target is a
player. Skipping that one refusal (a 2-byte patch in memory) makes enemies damage and kill each other with
their real attacks, and the kills are credited to the right enemy. The patch has no notion of teams, so
teammates hurt each other too; real teams need a proper hook.

Found 2026-12-17 by disassembling the game (build 2470) and confirmed in-game with `tools/teamtest/`.
Addresses are at the default image base `0x140000000`.

## The game's idea of teams

There is no team number. "Hostile" means "exactly one side is a player", and "is a player" means "the
character has a player state" (`APawn::PlayerState`, offset `0x240` on the pawn).

### `0x140c989f0` - are two characters hostile?

Called as `IsHostile(a, b)`. Returns false if `b` is null or `a == b`. Otherwise it checks whether each
side's player state is an `ACrabPS`, and returns true only if **exactly one** of them is. So:

| a | b | hostile |
|---|---|---|
| player | enemy | yes |
| enemy | player | yes |
| player | player | no (why there is no friendly fire in multiplayer) |
| enemy | enemy | no |

Other users of this check: `ACrabEnemyC::TakeDamage` `0x140c850a0` (only a hostile melee hit breaks a
Shielded enemy's shield), `ACrabPlayerC::TakeDamage` `0x140cf93b0`, the targeting helpers `0x140d14360`
and `0x140d00a10`, and `0x140c9f4c0`, `0x140ca3c90`, `0x140cf6e70` (not yet identified).

### `0x140d11870` - `CanDamage(DamageInfo*, Target)`

`DamageInfo + 0x40` is the attacking character.

```
140d11880  target == null                      -> false
140d11885  attacker == target                  -> true only if the hit has damage tag 5 (Endangering)
140d118ba  attacker == null                    -> true
140d118bf  attacker and target both players    -> IsHostile(target, attacker), i.e. false
140d118df  attacker is a player                -> true
140d118ed  target is a player                  -> true   (enemy hitting player)
140d118f5  je 0x140d118ad                      -> false  (enemy hitting enemy)   <- 74 B6
```

It is called from the generic damage entry points: `ACrabC::TakeDamage` `0x140c99fd0` (via the enemy's
`TakeDamage`), `ACrabPlayerC::TakeDamage` `0x140cf93b0`, and `0x140d1e5a0` (probably damage areas). So the
refusal happens when damage is applied, not in collision. With the patch, enemy melee hits and slug
explosions killed other enemies, so those attacks already reach enemies and only this check stopped them.
Projectile attacks have not been tested yet (island 1 has almost no ranged enemies); their collision might
still ignore enemies.

## The patch

`tools/teamtest/patch_candamage.py` finds the running game, checks that the two bytes at
`0x140d118f5` are `74 B6`, and replaces them with `90 90` (no-ops), so enemy-on-enemy hits return true.
`--undo` puts the original bytes back. Nothing on disk changes.

## Results with the patch (windowed run, 150 s, island 1)

- 26 of 27 enemies died, 13 per team, most within the first 10 s.
- Kills were credited to the attacking enemy (`EliminatingC`), for example "Crab eliminated by Blocker Crab",
  and crab melee hits took 22 health per hit.
- About a third of the kills were on teammates (roughly 17 by the other team, 8 by their own team, 1 self),
  because the patch lets every enemy hurt every enemy. Steering makes most hits land on the other team.
- The player's crab took no damage.

Later verification runs (headless, with exit conditions): "team 1 won (1 left)" after 15 s,
15 kills by the other team, 7 by their own team. Log: `logs/team_patched.log` (the 150 s windowed run).

## For a real mod

Replace the byte patch with a native (C++) UE4SS mod that detours `CanDamage` and, for enemy-vs-enemy hits,
allows the hit only when attacker and target are on different teams. The same mod can decide what
`IsHostile` returns, which would also make shields, turrets and targeting helpers respect the teams.

## Proximity explosions only look for players

Found 2026-12-20 (`units_all` test: tough slugs never hurt the other army; `probe_attack` showed why).
Slugs (all five) and the Pufferfish attack with a `UCrabProximityExplodeActionDA`. When the action's animation
reaches its moment (`AnimNotify_Action` -> `ACrabEnemyC` vfunc `+0x988` = `0x140c863a0`), the game:

1. collects the characters overlapping a sphere of 1.5x the explosion's radius (`ExplosionAOEDA +0x68`,
   `Radius +0x38`) around the enemy + 200 units up (`0x140d1c010`);
2. keeps only an `ACrabPlayerC` that is alive (`0x140c98860`);
3. if there is one, hits the enemy itself with `FLT_MAX` damage, damage tag 12 (`0x140d10930`, the
   apply-damage function, with the enemy as both target and attacker); the explosion is its death.

So next to other enemies a slug never goes off by itself: it only explodes when something kills it. Weak slugs
still seemed to work in battles (the other army killed them at once), tough ones never exploded. The sandbox
hooks `0x140c863a0`: after the game's own check, a living unit of the other team within the same reach fires
the explosion the same way (`Game::explode_self`).

Two attacks that look like they miss but are the game's own behaviour: **Starfish** launches 35 m up and lands
where it predicts its target will be about 7 s later, so a moving target is usually missed; **Laser Skull**
fires at a telegraphed spot. Both hurt a target that stands still.
