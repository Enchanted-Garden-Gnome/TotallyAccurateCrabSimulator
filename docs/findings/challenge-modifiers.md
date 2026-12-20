# Challenge modifiers: where the game reads them

Challenge modifiers (`ECrabChallengeModifier`, 1-26; list and numbers in the wiki's
[Challenge Modifiers](https://github.com/Enchanted-Garden-Gnome/CrabChampionsWiki/blob/main/docs/Challenge_Modifiers.md) page) are kept for the
current island in the game state's `ChallengeModifiers` array (`GS+0x2F0`, one byte per modifier). The game
asks `HasChallengeModifier(GS, mod)` (`0x140cd0510`) wherever one matters. Read from the game's code (build
2470, image base `0x140000000`); the sandbox uses this to put chosen modifiers into its battles.

| Modifier | Read where | When | Needs a run (match state 3)? |
|---|---|---|---|
| One Hit (1) | `UCrabHC::TakeDamage` `0x140c77df0` (3 checks: 1e8 damage, safety nets off) | every hit, but only in a run (match state 3): the sandbox fakes it for the hit and gives the real state back for a death inside it | yes |
| Mirrored Projectiles (3) | enemy on-damaged `0x140c85540` (`0x140c858f3`) | a hit with an attacker (`DamageInfo+0x40`), certain hit types; at most every 0.1 s per enemy | no |
| Shrapnel, Homing Thorns, Homing Barrels, Elemental Explosions, Energy Rings, Spike Strikes (4-9) | enemy on-damaged `0x140c85540` | the hit that eliminates (hit type 5) | no |
| Thick Skin (11) | enemy BeginPlay `0x140c80550` (`0x140c8070d`) | spawn | no |
| Icy, Fiery, Poisonous Enemies (15-17) | enemy BeginPlay `0x140c80550` | spawn (the enemy's attacks get the debuff) | no |
| Barrel Rain, Landmine Rain, Meteor Shower (21-23) | level manager rain tick `0x140cdc420` | a 0.5 s timer the game starts with the waves (`0x140cdbf33`) | no (but the timer only runs in a run) |
| Freezing Ground, Burning Ground (24, 25) | level manager island setup `0x140ce5a30` | island start | island setup only runs in a run |
| Heavy Crab (26) | player walk speed `0x140cf48b0` | player only | (not used: the sandbox has its own Heavy) |

None of the enemy checks ask whether the attacker or the target is a player, so with the battle's modifiers in
the game state they apply to enemy-against-enemy fights, as long as the damage they cause can hit the other
team (the sandbox's team rule for unit-made damage; a new rule for damage with no team owner).

Details:

- **Death effects and Mirrored Projectiles** (`0x140c85540`) run only when the game state's challenge array is
  not empty and the enemy has a weapon spawner (`0x140d15320`). Mirrored Projectiles fires back at
  `DamageInfo+0x40` (the attacker) with `0x140d599c0`, which calls the Blueprint event
  `ACrabEnemyC::MulticastSpawnMirroredProjectile(DamagingC)`. It answers only hits of type Radial (1), Ability
  (2) or DOT (6) (`ECrabDamageType`): a Sniper Crab's plain shot never sets it off, a Fire Crab's burning does.
- **Enemy blasts never reach enemies.** A blast (homing barrel, bomb, explosion) collects its targets with
  `0x140d0fc30`; its 7th argument, "the blast belongs to an enemy" (`ACrabEnemyC`), adds a trace to each
  target's feet that an enemy's own body blocks, so only players get hit. The hits found are then applied
  without CanDamage. The sandbox clears that argument and takes the blast owner's own team out of the result
  (each 0x48-byte entry owns two heap blocks, at `+0x10` and `+0x20`, which it frees).
- **Homing barrels** (`BP_Destructible_EnemyHomingBarrel`, spawned 10 m above the dead enemy): `HomingTarget`
  `+0x318`, `DamagingC` (the dead enemy) `+0x340`, blast radius 1250 and 25 damage, not scaled by island. The
  game pushes them with physics toward a hostile character within 100 m, made for a big moving player: against
  small units they overshoot and drift off the island. They explode in `OnComponentHit` (`0x140ca2af0`) when
  the actor touched is their `HomingTarget` and they have authority; the game then parks used barrels about
  15 km away and reuses them. The sandbox flies each one straight at the nearest unit of the other team and
  calls `OnComponentHit` with that unit when it arrives.
- **Arena hazards hurt only their owner's enemies.** Spawned with no owner (as the game's rain and ground are),
  they hurt players and nothing else; the sandbox makes the player's crab their owner, so they hurt units of
  both teams and never the crab. Spawn functions: `SpawnDestructible` `0x140d1abc0` (rain barrels and
  landmines; its 7th argument becomes the damage multiplier at `+0x348`), `SpawnStrike` `0x140d1b6b0` (meteor;
  its 3rd argument is a direction, straight down in the game, along which it checks for ground and without
  which it spawns nothing), `SpawnDamageArea` `0x140d1a310` (ground; 5th argument `1 + 0.25 x island`),
  `GroundBelow` `0x140d14160`. A meteor goes off after 3 s (40 damage, 15 m) and leaves a burning rock
  (`BP_DamageArea_FireRock`, the strike's `DamageAreaToSpawn`). Rain barrels are ordinary explosive barrels
  (25 health, no proximity trigger) that go off when something damages them; rain landmines go off 0.75 s
  after a character comes within 12.5 m.
- **Knockback** from rings, strikes and blasts is applied as the game applies it to a player; dozens of them at
  once (a hundred small units dying together) throw even strong units off the island.
- **Rain tick** (`0x140cdc420`, `this` = level manager): needs the level manager's spawnables asset
  (`LM+0x388`); for each active rain it drops one of its class (barrel `+0x278`, landmine `+0x280`, meteor)
  at random spawn points within 50 m (`0x140cddb40`, radius 5000). Hazard damage uses the level manager's enemy
  damage multiplier.
- **Ground** (in `0x140ce5a30`): 10 patches per modifier, each at a random level-manager spawn point
  (`LM+0x4C0`, count `+0x4C8`) moved up to ±15 m (1500) on X and Y, spawned with `0x140d1a310` (class from
  the spawnables asset, `+0x4D8` for Freezing Ground), stack factor `1 + 0.25 × island number`.

What the sandbox therefore does: put
the battle's set into the game state for the battle; let sandbox spawns see it; call the rain tick every 0.5 s
itself and spawn the ground patches itself with the game's functions, aimed at the armies and scaled by the
battle's average strength; let damage with no team owner hurt team units.

## A crash found and fixed: indexing a game object with nil

Starting a battle with an arena modifier together with any other modifier crashed the game: the hazards looked
up a hazard class for every active modifier, and for one without a hazard that was `asset[nil]`. In UE4SS,
indexing a game object with nil is an error raised inside UE4SS itself, which a Lua `pcall` does not catch, so
it takes the game down. Look up only keys that exist. Test: `modifiers_mix`.
