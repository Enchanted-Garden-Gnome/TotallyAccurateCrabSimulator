# Findings

What was learned about Crab Champions' code while building the sandbox, one page per question. Each page
says how it was found and tested. Code addresses are for build 2470 at the default image base `0x140000000`;
the native part finds the functions by byte pattern, so it doesn't depend on them.

| Page | The question | The short answer |
|---|---|---|
| [Damage filter](damage-filter.md) | Why don't enemy attacks hurt other enemies? | One native check, `CanDamage`, refuses every enemy-on-enemy hit. The native part hooks it so hits land between teams only. Also: proximity explosions (slugs, Pufferfish) only look for players. |
| [AI targeting](ai-targeting.md) | How does an enemy choose whom to attack? | A timer-driven picker in its AI controller that only considers players. The native part hooks it so a unit picks the nearest opponent. Ranged units find firing spots with the game's own queries. |
| [Enemy retargeting](enemy-retargeting.md) | Can enemies be told to attack other enemies? | Yes, through the AI's target, but the game keeps switching it back; the first experiment, before the native hooks. |
| [Spawning and the arena](spawning-and-arena.md) | How can any enemy be spawned, and where? | With the game's own spawn function, for every enemy type, without counting toward the island. |
| [Battles on real islands](islands.md) | Can an island be loaded without starting a run? | Yes: islands are streamed levels in one persistent world, and can be swapped in and out. |
| [What building the sandbox taught us](sandbox-building.md) | What surprises came up? | Idle enemies vanish after about 12 s, a level's enemies must be removed before it unloads, the free camera keeps the mouse, and more. |
| [Unit strength](strength.md) | How does the game scale enemies by island and difficulty? | The formulas, read from the game's code, that the Strength menu uses. |
| [Challenge modifiers](challenge-modifiers.md) | Where does the game read the challenge modifiers? | Every place, and what the sandbox does so they work in a battle. |
| [Taking pictures in the game](pictures.md) | How are the unit and island pictures made? | Live units in front of two backdrops, combined into a see-through picture; islands as real screenshots. |
| [Headless speed](headless-speed.md) | Can the game run headless and faster than real time? | Yes, 10x per copy, six copies in parallel (useful for bots). |

`logs/` holds the raw logs some pages are based on.
