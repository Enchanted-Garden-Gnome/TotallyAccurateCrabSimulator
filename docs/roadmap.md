# Roadmap

## Battle sandbox (main goal)

Two armies of Crab Champions enemies, placed by you, fighting with their real attacks.
Each phase ends with something you can run and see working.

### Phase 0 - Foundations (done)
1. **Native (C++) UE4SS mod.** `native/` builds `TACS.dll` against the UE4SS v4.0.0 source. Chosen over
   writing machine code into memory from an external patcher, because phases 1-4 all need native changes
   and players then only need UE4SS plus the mod folder.
2. **Code found by byte patterns, not fixed addresses.** `CanDamage` and `IsHostile` are located at startup
   with patterns from `tools/re/make_signature.py` (exactly one match each), so a game update that only
   moves code does not break the mod.
3. **Sandbox switch.** The Lua part switches sandbox mode on when you arrive on an island and off when you
   leave (`TACS_SetSandbox`). Until it is first switched on, the game's code is not touched at all; after that,
   the hooks return the game's own answer whenever sandbox mode is off.

### Phase 1 - Teams that fight
1. **Done.** Lua mods put characters on teams (`TACS_SetTeam`); in sandbox mode hits between team members land
   only across teams (`CanDamage` hook). Verified: 0 own-team kills.
2. **Done.** Enemies with a team target the nearest living opponent by themselves (hook on the AI's target
   picker, see [AI targeting](findings/ai-targeting.md)); no Lua steering. Verified: 0 player targets.
3. **Done.** Projectiles, enemy weapons, strikes / area attacks and elites all damage the other team (no
   collision changes needed). See [Spawning and the arena](findings/spawning-and-arena.md). Proximity
   explosions (slugs, Pufferfish) needed one more hook: the game only sets them off next to a player
   ([Damage filter](findings/damage-filter.md)). Every unit type is checked by the `units_all` test.
4. **Done.** Shields: a third hook on `IsHostile` makes characters on different teams hostile, so melee hits
   break the other team's shields (before the fix a shielded unit was invulnerable to enemies).
   Not checked: the player's turrets and abilities during a battle.

### Phase 2 - Arena and spawning
1. **Done, then superseded.** The lobby works as an arena, but battles now happen on real islands (see
   [Islands](findings/islands.md)); the lobby stays useful for tests.
2. **Not needed.** The lobby has no waves or island timer; spawned enemies are not counted toward an island.
3. **Done (by position).** `TACS_SpawnEnemy` spawns any of the 62 types (verified: all 62) with the game's own
   spawn function. Choosing the position by aiming comes with the controls in phase 3.
4. **Done in phase 3 (rules round 1):** unit strength, "as the same enemy on island N".

### Phase 3 - The battle sandbox
Built in steps, each one tested in the game:

1. **Done: first playable version**. F8 island
   picker, travel to any of 63 islands and back, free camera, unit bar, placing and removing units as statues,
   Start, HUD with units left and time, End, results with MVP, rematch / edit / change island / leave.
   Not covered by an automated test: turning the camera with the right mouse button (arrow keys are tested).
2. **Done: second pass**. Team discs and tint, a clear
   team choice, Buff menu (the game's buff effects, native 0.5), Look menu (the game's 11 lighting presets),
   the game's portal transition, faster smooth camera with saved settings, slow-motion winner splash and a
   cleaner results screen, screens hidden behind the game's menu.
3. **Rules and modifiers**, in rounds:
   - **Done: round 1**. Strength per unit "as on
     island N" with Nightmare, Ultra Chaos and Impossible Mode I (checked against the game's own numbers);
     Rules panel with time limit and battle speed.
   - **Done: round 2**. 17 of the game's challenge
     modifiers and the sandbox's own Heavy, switched on in the Rules panel, for both armies: unit effects, the
     six death effects and Mirrored Projectiles, and the arena hazards (rain and ground, aimed at the armies,
     scaled by the battle's strength, hurting both armies and never the crab). Homing barrels fly at the other
     army. Enemy blasts now hurt the other army in any battle (the game only lets them hit players), never
     their own. Team buffs were dropped.
   - Round 3 (set aside for now): deployment zones; ghost unit, rotate, place a group.
   - **Done: death spawns and summons**.
     Units split on death and summon as in the game (the game only allows it during a run), with their
     parent's team and strength; death spawns count in a battle, summons do not.
4. **Done: battle extras.** Pause (Space) and speeds 0.25x-4x during a battle (keys 1-5), a follow camera
   (click a unit; it moves on to a teammate when the unit dies) and a cinematic camera (C), a kill feed,
   team-coloured health bars, Swap sides on the setup screen, and the game's own HUD hidden on the island.
   The cinematic camera is a director (`director.lua`): eight kinds of shot with cuts and blends, lenses,
   handheld sway, letterbox, kill cams in slow motion, and a camera kept clear of terrain and big units.
   The hazard rain and homing barrels now run on battle time (they hold while paused).
5. **Done: saving**. SAVE and LOAD on the setup screen and a SAVED
   tab in the island picker: a save keeps both armies, the island, its look, the rules, the modifiers and the
   camera; loading travels to the save's island when needed. One text file per save in `Scripts/saves/`.
6. **Later: Favourites tab, budget and unit costs** (set aside for now). Favourites: right-click a unit's
   button to mark it, a FAVOURITES tab, saved with the settings. Every enemy type has a fixed spawn cost in the game
   (Crab 30, Pumpkin 400, Hard about 850, elites 1,750, bosses 2,150); open question: whether a unit's cost
   should scale with its strength and buff.
7. **Decided later:** what happens when the time limit runs out (sudden death, draws). Some matchups never
   finish on their own (attacks miss moving targets, teammates absorb shots).
8. **Done: pictures**. Every unit and island has a picture,
   made by the player's own game (nothing shipped): the 61 units in about a minute on the first arrival (live,
   with their effects, in the island's light, on a see-through background), each island on its first visit (a
   real screenshot) or all at once with MAKE ALL PICTURES. Shown as tiles
   in the unit bar and the island picker. How: [findings/pictures.md](findings/pictures.md).

### Later ideas
Giving units perks or relics, very large battles (performance), random armies; in the long run, a roguelike
in which an army you build plays the normal game.

### Phase 4 - Release
**Done.** MIT license, a README and [player guide](playing.md), a [developer guide](developing.md), and
releases built by GitHub Actions on every change to the mod (`.github/workflows/release.yml`).

## Bots (ideas, not started)

These came up while measuring headless speed and are kept for later.

- **Scripted bot in the real game.** A UE4SS mod that reads the game state (enemies, incoming projectiles and
  area attacks, terrain by line traces, the game's own navigation mesh) and plays: dodge first, pick targets,
  lead shots, keep range, use abilities; simple rules for items, portals and the shop. Its numbers could be
  tuned automatically with many headless runs at 10x.
- **Reinforcement learning in the real game.** About 900 steps per second with 6 copies at 10x. Needs a
  lockstep bridge (a native mod that holds each frame until the trainer answers) and per-copy save folders.
- **Combat simulator.** A separate, simplified C++ simulator (generated terrain with rocks, ledges and launch
  pads; player movement; weapons and projectiles from game data; enemies driven by their data-defined
  actions) for much faster training, checked against the real game.

## Test tooling

- Every test must stop by itself as soon as its result is clear, not after a fixed wait.
- Tests play on a grounded island (Tropical_Arena_E) by default. The whole suite also passes on a floating
  island, where units can fall off the edge (`TEST_ISLAND=Tropical_Arena_C`, 39 of 39 on 2026-12-19).
- Runners must restore saves, settings and other mods' data and remove their test mod, even when interrupted.
