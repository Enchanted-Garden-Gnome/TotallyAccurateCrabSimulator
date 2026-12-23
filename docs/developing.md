# Developer guide

How the sandbox is put together, how to work on it, and how a release is made. For playing, see the
[player guide](playing.md).

- [Overview](#overview)
- [Repository layout](#repository-layout)
- [Setting up](#setting-up)
- [The Lua part](#the-lua-part)
- [The native part](#the-native-part)
- [Testing](#testing)
- [Releasing](#releasing)
- [After a game update](#after-a-game-update)
- [Things that will bite you](#things-that-will-bite-you)

## Overview

Crab Champions is an Unreal Engine 4.27 game. The sandbox is a [UE4SS](https://github.com/UE4SS-RE/RE-UE4SS)
mod, installed as `ue4ss/Mods/TACS/`, with two parts:

| Part | Where | What it does |
|---|---|---|
| **Lua** | `mod/TACS/Scripts/` | Everything you see and use: the island picker, setup screen, camera, battle flow, HUD, results, saving, pictures. Written against UE4SS's Lua API. |
| **Native (C++)** | `native/TACS/` → `mod/TACS/dlls/main.dll` | What Lua can't change: the game's own damage, hostility and targeting checks, so enemies on different teams fight each other; spawning units with a chosen buff and strength; death spawns and summons outside a run; challenge-modifier hazards; combining pictures. It exposes a few `TACS_*` functions to Lua. |

The game has no idea of teams. "Hostile" means "exactly one side is a player", and a native check refuses
every enemy-on-enemy hit. The native part hooks those checks and, while the sandbox is on, decides by team
instead. Characters without a team, like your own crab, keep the game's normal rules. The
[findings](findings/README.md) explain each piece of the game this relies on.

Islands are streamed levels inside the lobby's world, so the sandbox swaps the lobby's level for any
island's and back. There are no waves, no timer and no run bookkeeping: nothing counts as a run.

## Repository layout

| Path | What it is |
|---|---|
| `mod/TACS/` | The mod folder as it is installed: `Scripts/` (Lua), `dlls/main.dll` (the prebuilt native part) |
| `native/` | The native mod's source and build script; see [native/README.md](../native/README.md) |
| `tools/deploy.sh` | Installs the mod from this repository into your game (and `--remove` uninstalls it) |
| `tools/common.sh` | Shared by the runners: game paths, backups of your saves and settings, starting and closing the game |
| `tools/sandboxtest/` | The in-game test runner, its test mod `SandboxTest/` with the scenarios, and `suite.sh` (everything) |
| `tools/nativetest/` | Checks that the native part loads and finds every game function it needs |
| `tools/re/make_signature.py` | Makes the byte patterns the native part uses to find game functions |
| `tools/teamtest/`, `tools/speedtest/` | Research tools from before the sandbox existed: a two-team fight in the lobby, and running the game headless faster than real time |
| `docs/` | The player guide, this guide, the roadmap and the findings |
| `.github/workflows/release.yml` | Checks every push and publishes releases |

## Setting up

You need:

- Windows, Crab Champions on Steam, and [UE4SS 4.0.0](https://github.com/UE4SS-RE/RE-UE4SS/releases) installed
  in the game (see the [README](../README.md#installing)).
- **Git Bash**, to run the scripts in `tools/`.
- **Python 3** on `PATH`, for a few tools.

The scripts find the game at Steam's standard path. If yours is elsewhere, set `CRAB_WIN64` to the game's
`CrabChampions/Binaries/Win64` folder.

**To work on the Lua part, you don't need to build anything.** The repository includes a prebuilt native
part (`mod/TACS/dlls/main.dll`). Edit the scripts, then install your copy:

```bash
tools/deploy.sh            # installs mod/TACS into the game (keeps your settings, saves and pictures)
tools/deploy.sh --remove   # uninstalls it
```

**To work on the native part**, you need Visual Studio's C++ build tools, Rust, and access to Epic's private
Unreal source on GitHub. [native/README.md](../native/README.md) walks through it. After `native\build.bat`,
`tools/deploy.sh` sees that your build is newer than `mod/TACS/dlls/main.dll`, copies it there, and installs
it. Commit that file with your source change so the release ships it.

## The Lua part

`main.lua` is the entry point and owns the sandbox's state machine:

```
lobby → picker → traveling → (photos: pictures still missing) → setup → battle → ending → results
```

F8, Esc, the mouse and the battle keys are bound there and passed to whichever screen is active. If the
game replaces the world while the sandbox is in use (for example the game's own QUIT TO LOBBY), `main.lua`
resets everything so F8 works again in the next lobby.

The other modules, roughly in the order a player meets them:

| Module | What it does |
|---|---|
| `picker.lua` | Screen 1: the island picker (biome tabs, island tiles, Random, MAKE ALL PICTURES, the SAVED tab) |
| `travel.lua` | Lobby ⇄ island: swaps the streamed levels, plays the game's portal transition, protects and parks the crab |
| `islands.lua`, `looks.lua` | The 63 islands, and the game's 11 lighting looks |
| `loading.lua`, `lobbyprops.lua` | The loading animation during a trip; hiding the lobby's portal and crowns |
| `setup.lua` | Screen 2: building the armies (unit bar, teams, Buff, Strength, Look, Rules, Save/Load, Swap sides) |
| `camera.lua` | The free-flying camera, the follow camera and their input |
| `army.lua`, `marks.lua` | The placed units (statues until Start), their team discs and tint |
| `units.lua`, `unitlist.lua`, `buffs.lua`, `strength.lua` | The unit types, buffs, and strength multipliers (as the game computes them) |
| `battle.lua` | Runs a battle: spawns the real units, watches deaths and kills, ends the battle, applies speed and pause |
| `modifiers.lua`, `hazards.lua` | The challenge modifiers, and the arena hazards (rain, meteors, ground) |
| `hud.lua` | Screen 3: the battle HUD (units left, time, speed, kill feed) |
| `watch.lua`, `director.lua` | Watching a battle: follow camera, and the cinematic camera's director |
| `splash.lua`, `results.lua` | The winner splash in slow motion, and screen 4: the results |
| `saves.lua`, `savelist.lua` | Saved battles as text files, and the list that shows them |
| `pictures.lua`, `photos.lua` | Taking unit and island pictures, and the progress screen while they're taken |
| `settings.lua`, `settingsui.lua` | The player's settings file, and the Settings panel |
| `ui.lua`, `gamehud.lua`, `game.lua`, `log.lua` | Shared helpers: building screens with the game's UI, hiding the game's HUD, the player and level, logging |
| `version.lua` | The mod's version; the release workflow fills in the full number |

Every module starts with a comment saying what it does and which game objects it touches.

## The native part

`native/TACS/` is a UE4SS C++ mod. At startup it finds the game functions it needs by byte pattern
(`Game.cpp`), so an update that only moves code doesn't break it. The first time Lua switches sandbox mode on,
it hooks them with PolyHook. While sandbox mode is off, every hook does exactly what the game does.

What it hooks, the `TACS_*` functions it gives Lua, and how to build it are in
[native/README.md](../native/README.md).

## Testing

There are no unit tests: the sandbox is tested in the real game. A test scenario is a small Lua script that
drives the sandbox (directly through its modules, or with real key presses and clicks) and prints `PASS` and
`FAIL` lines. The runner installs the mod and the test mod, starts the game, runs one scenario, and cleans up.

```bash
tools/sandboxtest/sandboxtest.sh battle headless   # one scenario, no window
tools/sandboxtest/sandboxtest.sh setup             # one scenario in a window, with real input
tools/sandboxtest/suite.sh                         # everything: headless, windowed, then the long ones (about 3 hours)
tools/sandboxtest/suite.sh headless                # only the headless scenarios (about 30 minutes)
tools/sandboxtest/suite.sh long                    # every unit type fights; a battle on every island
```

- **Headless** scenarios start the game without a window (`-nullrhi`): battle logic, rules, saves, data.
- **Windowed** scenarios need the game's window: screens, real input, pictures. Leave the window alone while
  they run; input is only sent while the game is in front, and a lost click shows up as a failure that passes
  on a rerun.
- Settings: `TIMEOUT` (seconds, default 240), `TEST_ISLAND` (default `Tropical_Arena_E`, a grounded island;
  `Tropical_Arena_C` floats), `GAME_RES`, `PICTURES=keep|fresh`. See the top of `sandboxtest.sh`.
- Output, screenshots and the game log of each run go to `tools/sandboxtest/out/<scenario>/`.

**Your data is safe.** Every runner first backs up your save games, settings and Crab Trials records, sets
your own installed copy of the sandbox aside, and afterwards closes the game, removes the test mods and
restores everything, even if you interrupt it. The game must be closed before you start a runner. No test
ever reaches a game over, so your stats, challenges and Steam achievements are untouched.

**Writing a scenario.** Add `tools/sandboxtest/SandboxTest/Scripts/scenarios/<name>.lua`, returning
`function(T)`. Start its comment with "Direct scenario (headless)" or "Input scenario (windowed)" and what it
checks. The helpers are in `SandboxTest/Scripts/main.lua`: `T.require` (the sandbox's modules), `T.check`,
`T.later`, `T.waitFor`, `T.press` / `T.click` (real input), `T.shot` (a screenshot), `T.done`. A scenario stops
itself as soon as its result is clear. Add it to the right list in `suite.sh`.

Manual tools, not in the suite: `sweep` (visit every island), `travel_stress` (25 round trips),
`picker_shots`, `pictures_all_full` and `probe_attack` (what a unit targets and whether its hits land).

## Releasing

Releases are automatic. `.github/workflows/release.yml` runs on every push and pull request:

1. **Check:** every Lua file must compile (Lua 5.4, as in UE4SS), and `mod/TACS/dlls/main.dll` must be there.
2. **Release:** on a push to `main` that changes `mod/` or `native/`, it builds `TACS.zip` (the `TACS` folder,
   ready to unzip into `ue4ss/Mods`) and publishes it as release `v<version>.<n>`. `<version>` comes from
   `mod/TACS/Scripts/version.lua`; `<n>` is the number of commits on `main`. The release notes are the
   commit message.
3. **Nexus:** after a new release, it uploads the same `TACS.zip` to the
   [Nexus Mods page](https://www.nexusmods.com/crabchampions/mods/56) as a new version, archives the previous
   one, and adds the commit message as the changelog, so write it for players. This uses the repository secret
   `NEXUSMODS_API_KEY`. If it fails, the GitHub release is still there: check that the version is not already on
   the Nexus page, then use "Re-run failed jobs" on the workflow run. The page's description and pictures are
   not touched.

So a release is just: make the change, run the tests that cover it, and push to `main`. For a new minor
version, change the number in `version.lua`. If you changed the native part, make sure the rebuilt
`mod/TACS/dlls/main.dll` is in the commit: the workflow does not compile C++, because that needs Epic's private
source.

## After a game update

1. Start the game with the mod installed and look for `[TACS]` lines in `ue4ss/UE4SS.log`. Each game
   function is listed with where it was found, or "not found" with what stays off without it.
2. For a function that is no longer found, find it again in the new build (the [findings](findings/README.md)
   describe each one), make a new pattern with `tools/re/make_signature.py`, and update `Game.cpp`.
3. Field offsets (in `Game.hpp`) can move too. The headless scenarios catch most of that.
4. `unitlist.lua` lists the enemy types; regenerate it if the game adds enemies.

Addresses in the docs and comments are for build 2470 at the default image base `0x140000000`.

## Things that will bite you

- **Game thread only.** UE4SS's `LoopAsync` and `ExecuteWithDelay` run on another thread that shares the Lua
  state without a lock, and corrupt memory. Use `LoopInGameThreadWithDelay` and
  `ExecuteInGameThreadWithDelay`. The native `TACS_*` functions are game-thread only too.
- **Don't touch dead objects.** Reading a property of a unit after it died can crash the game, and so can
  indexing a `nil` game object. Check `IsValid()` (and `bIsEliminated`) first, every time.
- **Idle enemies vanish.** The game removes enemies that stand around for about 12 seconds, so placed units
  are statues until Start.
- **The game only thinks about players.** Targeting, hostility, blasts, summons and proximity attacks all
  assume one side is a player. The native part's hooks exist because of this; when an attack seems to do
  nothing to the other army, check the findings first.
