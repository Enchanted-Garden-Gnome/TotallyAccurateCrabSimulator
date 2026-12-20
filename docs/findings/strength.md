# Unit strength: how the game scales its enemies

The sandbox can make a unit as strong as the same enemy on any island of a real run (the Strength menu).
This page is what that is built on: how Crab Champions works out an enemy's stats, read from the game's code
(build 2470, default image base `0x140000000`). The wiki's [Enemy Scaling](https://github.com/Enchanted-Garden-Gnome/CrabChampionsWiki/blob/main/docs/Enemy_Scaling.md)
page has the same formulas in words.

## The four multipliers

At the start of each island the level manager (`ACrabLM`) computes `FCrabEnemyStats` at `LM+0x500`
(`0x140cdc7e0`): **health** (`+0x500`), **movement speed** (`+0x504`), **action speed** (`+0x508`) and
**damage** (`+0x50C`). Every enemy the game spawns gets them in `ACrabEnemyC::InitStats` (`0x140c82f70`).

Words used: `I` = island number (`GS+0x2D4`), `L` = completed loops, `k` = `floor(I / 7)`.
`L` is computed in single-precision floats: `floor((I − 1) × 0.0357143)` (0.0357143 ≈ 1/28).

Difficulty modifiers are read from the game state's `DifficultyModifiers` array (`GS+0x2A8`); none of them
count on Arcade and Holdout islands (island types 15 and 16).

### Health (`0x140cd0130`)

```
A = 1.3, E = 1.33 + 0.1 L, B = 0.5
Nightmare:          A = 2.6, E = 1.5 + 0.225 L, B = 0.65
Impossible Mode I:  E × 1.4; and when I > 28: B × 1.4
P = E × 1.25 when L ≥ 2, else E
A = A + 1.1 × k^P
A × 0.66 when (I − 1) / 7 = 0, × 0.75 when 1, × 0.9 when 2   (islands 1-7, 8-14, 15-21 only)
A × 0.5 on Horde islands (type 5)
A × (1 + k × B), except on island 7
A × (1 + 0.5 L)
players: A × (1 + (N − 1) × X), X = 0.5 (elite and boss islands 0.75 + 0.33 L), Impossible Mode I: X × 1.4
A × 1.45
```

### Movement speed, action speed, damage (`0x140cdc7e0`)

```
c15 = 0.25, c9 = 0.75, c10 = 0.5, c7 = 1.1, c8 = 0.75
Nightmare:                     c10 = 1.0, c8 = 1.75, c7 = 1.25 + 0.1 L
Ultra Chaos:                   c9 = 2.0, c10 + 0.25
Impossible Mode I, I > 28:     c15 = 0.5, c9 + 0.25, c7 + 0.1, c8 + 0.25
solo on an elite island of the first biome:  c8 × 0.66
movement = (1 + L × c15) × c10
action   = c9
damage   = 0.75 × (0.225 × I^(c7 × m) + c8),  m = 1.1 when L ≥ 2, else 1   (m from 0x140cd1640)
```

The modifier checks run in that order, so with Nightmare and Ultra Chaos movement is 1.0 + 0.25 = 1.25.

## What the sandbox uses

A sandbox unit counts as on a **normal island in a solo run** (`N = 1`, no Horde or elite-island variants),
on whatever map the battle is on. `strength.lua` computes the four numbers in Lua (double precision; the game
uses single precision, a difference far below 0.1%).

## What InitStats adds (`ACrabEnemyC::InitStats`, `0x140c82f70`)

It copies the four multipliers into the enemy (`+0x7BC`), then:

- **Double Trouble:** max health is multiplied by `1 + the sum of every player's Double Trouble value`
  (perk `0x73`, read from the game state's player array). The Healthy buff adds +1 to the same sum.
- **Random buff:** a chance from the difficulty modifiers Buffed Enemies (25 %) and Impossible Mode III, or the
  challenge modifier Buffed Enemies (100 %), rolled with `0x140d1a040`.
- **Elites and bosses off their own islands:** health × 0.75 (category 4, elite) or × 0.5 (category 5, boss)
  unless the island type is Elite (10) or Boss (11).
- **Max health** = the health component's `BaseMaxHealth` × health multiplier × the sum above, at least 1;
  the setter (`0x140c78770`) caps it at **10¹²**, so health never becomes infinite.
- Challenge modifiers Speedy Enemies (×2.25 movement) and the jump one (+20 / +10 jump and dash chance), the
  Immortal Snail in Holdout, and the action-timing divide (at least 0.1 s / 0.25 s).

For a unit spawned with a strength the native part hides, for that one call, the player array, the difficulty
and challenge modifiers, and sets the island type to Elite (so nothing is reduced); afterwards everything is
put back. So a sandbox unit is the same on every map and with any of the player's items.

## Two effects outside the four multipliers

- **First attack (Ultra Chaos).** `ACrabEnemyAIC::StartAI` (`0x140c7ca40`) runs after the spawn animation
  (× 0.75; 0.375 s without one) and after a thaw. It sets the timer of the first action (handle at
  `AIC+0x3D8`) to **2 s**, or **1 s** when the run has Ultra Chaos (`0x140c7ce37`). The native part hooks it:
  for a sandbox unit the game state's difficulty modifiers are, for that call, just Ultra Chaos (if the
  unit's strength has it) or nothing.
- **Reduced damage taken when looping.** `ACrabEnemyC::BeginPlay` (`0x140c80550`) sets
  `CurrentDamageReduction` (`+0x7D0`) to 0.5 for elites and bosses (categories 4 and 5) when the island is
  after 28 (`0x140cd0720`), and for every enemy with the Thick Skin challenge modifier. Hits and status
  stacks are multiplied by it (`0x140c85488`) and it climbs back to 1 (`0x140c892d3`, +0.00625 per movement
  update, about 20 s). BeginPlay runs inside the spawn call, so while the native part spawns a unit with a
  strength the game state's island is 29 (looping) or 1, its difficulty modifiers the unit's, and its
  challenge modifiers none.

Your own lobby settings do reach the sandbox otherwise: with Ultra Chaos selected in the lobby, every enemy
the game spawns waits only 1 s. Units placed in the sandbox follow their own strength instead.

## Units that spawn other units

On-death spawns (a Pumpkin's two Mini Pumpkins, with a **25 %** chance, `+0x978`; classes in `+0x980`),
summon attacks (`0x140c863a0`) and boss phases (`0x140c7bc20`) all queue lesser enemies with `0x140c87e10`,
which starts a location query; when it finishes, `0x140c843e0` spawns them with `LM::SpawnEnemy`. The queue,
the spawn and the elimination (`0x140c81330`, which queues the death spawns) all check that a run is in
progress (game state match state `+0x278` == 3), so outside a run no unit spawns others. A child spawned while
its parent lives is a summon (`bIsLesserEnemy`, `+0x931`; the parent's summon count `+0x8A0` goes up and the
child's death lowers it); a child of a dead parent is counted toward the island, has `+0x932` ("from death",
cannot resurrect) and starts at half health. Mini Pumpkins are lesser by their blueprint default anyway.

What the sandbox does (native part):

- **Summons:** for a sandbox unit the queue and the spawn see match state 3 for the length of the call; each
  child itself is spawned with the real match state (so nothing of its own setup believes a run is on), gets
  the parent's team and strength and no buff, is not counted toward the island, and becomes a sandbox unit.
  A unit that is destroyed (or being destroyed) gets nothing faked.
- **Death spawns:** spawned by the native part itself right after a sandbox unit's elimination, with the
  unit's own list and chance and the game's spawn function, `+0x932` set and half health, in a small ring at
  the parent's position (the game uses queried spots). Queuing the game's location query from there for a
  dying unit corrupted memory (crashes in level streaming and the allocator a while later).
- `TACS_TakeChildren()` reports each child, its parent and whether it is a death spawn.
