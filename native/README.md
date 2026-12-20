# Native (C++) mod

`TACS/` is a UE4SS C++ mod. It is needed for changes Lua mods cannot make, such as replacing the game's
native damage and targeting checks. Players do not need any of the tools below: they install UE4SS and the
release zip (see the [README](../README.md#installing)).

The repository keeps a prebuilt copy of the mod at `mod/TACS/dlls/main.dll`, so working on the Lua part needs no
C++ setup. The build makes `TACS.dll`; `tools/deploy.sh` copies a newer build over `mod/TACS/dlls/main.dll` and
installs it. Commit that file together with your source change: releases ship it as it is in the repository
(GitHub Actions does not compile the C++ part, since that needs Epic's private Unreal source).

The mod must be built against the **same UE4SS version players have installed**. Crab Champions currently
uses UE4SS **v4.0.0** (commit `30afe5ff`).

## What the mod does

Teams for enemies, so two armies of the game's own enemies fight each other.

- At startup it finds the game functions it needs by byte pattern (`Game.cpp`; patterns come from
  `tools/re/make_signature.py`) and logs where it found them. If a required one is missing, sandbox mode stays
  off; a missing optional one turns off only what needs it (the log says what).
- Lua mods put characters on teams (functions below). Characters without a team, such as your crab, follow
  the game's normal rules.
- **Sandbox mode** is switched by the Lua part (`TACS_SetSandbox`): on when you arrive on an island, off when
  you leave. (F8 belongs to the Lua part: it opens the sandbox menu.) Until sandbox mode is first switched on,
  the mod does not change the game's code at all. The first time it goes on, the game functions below are
  hooked (with PolyHook, which UE4SS already includes); while sandbox mode is off they do exactly what the game
  does.
  - `CanDamage`: a hit between two characters that both have a team lands only if the teams differ.
  - `IsHostile`: characters on different teams count as hostile (so melee hits break the other team's shields).
  - the AI's target picker: an enemy with a team targets the nearest living character of another team
    (docs/findings/ai-targeting.md).
  - the enemy stat set-up, the random buff roll and the AI start: a spawned unit gets the chosen buff and
    strength, no random buff, and the game's first-attack delay.
  - `TakeDamage`: the One Hit challenge modifier in battles.
  - the blast target search: enemy blasts (bombs, barrels) hurt the other army, never their own.
  - the enemy action moment: slugs and Pufferfish blow themselves up next to the other army, as they do next to
    a player (the game only looks for players; docs/findings/damage-filter.md).
  - the lesser-enemy queue and spawn, the enemy spawn and elimination: death spawns and summons of sandbox
    units, with their parent's team and strength.
- Arena hazards (meteors, barrel and landmine rain, freezing and burning ground) are spawned with the game's
  own functions (`TACS_SpawnHazard`), and unit and island pictures are combined into see-through PNGs
  (`Picture.cpp`, `TACS_ClearPicture`).
- A file named `sandbox_on.txt` in the mod folder (`ue4ss/Mods/TACS/`) makes sandbox mode start switched on.
  Tests use it because they run the game headless and cannot press keys.
- Everything it does is logged to `ue4ss/UE4SS.log` with the prefix `[TACS]`, including a summary every
  10 s while sandbox mode is on (hits allowed and blocked, retargets).

### Lua functions

Available in every Lua mod once the native mod is loaded. Call them from the game thread only (the mod's own
code, or inside `ExecuteInGameThread`). Characters are passed as addresses (`obj:GetAddress()`); the native side
checks that an address is a live character before using it.

| Function | Does |
|---|---|
| `TACS_SetTeam(address, team)` | Puts a character on a team (`0` removes it). Returns `false` if the address is not a live character. |
| `TACS_GetTeam(address)` | The character's team, `0` for none. |
| `TACS_ClearTeams()` | Removes all teams. |
| `TACS_SetSandbox(on)` | Switches sandbox mode; returns `false` if it could not be switched on. |
| `TACS_IsSandbox()` | Whether sandbox mode is on. |
| `TACS_SpawnEnemy(class_address, x, y, z, yaw, team[, buff[, health, movement, action, damage[, flags]]])` | Spawns an enemy with the game's own spawn function (snapped to the ground, not counted toward the island) and puts it on `team`. `buff` is an `ECrabEnemyBuff` applied as the game applies buffs (no random buff is rolled). The four numbers are a strength's multipliers (`strength.lua`): they replace the level's, and nothing of the run or the players changes the unit (see `docs/findings/strength.md`). `flags`: bit 0 Ultra Chaos (the first attack waits 1 s instead of 2 s), bit 1 looping (elites and bosses start out taking half damage). Returns its address, or `0` and an error message. `class_address` is a loaded enemy class (`/Game/<path>.<id>_C`). Call it from the game thread, e.g. inside `ExecuteInGameThread`. |
| `TACS_UnitStats(address)` | An enemy's own four multipliers (health, movement, action speed, damage), or nothing. |
| `TACS_TakeChildren()` | The units sandbox units spawned since the last call (death spawns and summons, which the sandbox enables for its own units): `child, parent, fromDeath` for each (addresses and a boolean). Children have their parent's team and strength. |
| `TACS_SetBattleModifiers(m1, m2, ...)` | Puts a battle's challenge modifiers (`ECrabChallengeModifier` numbers 1-26) into the game state until called again; no arguments, or sandbox mode going off, gives the game state its own back. Sandbox spawns see them, and while any are set, damage that belongs to no team (meteors, rain, burning or freezing ground) hurts units of either team. |
| `TACS_SpawnHazard(kind, x, y, z, damage[, owner])` | Spawns one hazard of an arena challenge modifier (`kind` 21-25: barrel rain, landmine rain, meteor shower, freezing ground, burning ground) at (x, y) near height z with this damage multiplier, as the game spawns it; `owner` (a character's address) makes it hurt that character's enemies. Sandbox mode only. Returns `true`, or `false` and why. |
| `TACS_ClearPicture(black, white, out[, size])` | Combines a capture in front of a pure black backdrop and the same capture in front of pure white into a see-through PNG at `out` (making its folder); with `size`, cropped to what is visible, centred and scaled to size x size. Paths are UTF-8. Returns `true`, or `false` and why. |
| `TACS_MakeFolder(path)` | Makes a folder and its missing parents (Lua cannot). |
| `TACS_HitStats()` | **Tests only.** Hit counters since the game started: hits on team units by attackers with no team, by red, by blue; blast hits taken out (they would have hit the owner's own team); blast hits on the other team by red and by blue blasts. |
| `TACS_AIStartTimer(address)` | **Tests only.** The `FTimerHandle` value of an enemy's first-action timer (pass it to `KismetSystemLibrary:K2_GetTimerRemainingTimeHandle`), or `0`. |
| `TACS_GameEnemyStats(island, nightmare, ultraChaos, impossible)` | **Tests only.** The game's own four enemy multipliers (health, movement, action speed, damage) for that island and those difficulty modifiers: the game's stats function runs once with them set, then the game state and the level's stats are put back. Returns nothing if the function was not found. |
| `TACS_LevelEnemyStats()` | **Tests only.** The level's current four enemy multipliers. |

Check `type(TACS_SetTeam) == "function"` before calling them, in case the native mod is not installed.

Code layout: `dllmain.cpp` (the mod: hooks, sandbox switch, Lua functions), `Game.cpp` (game functions,
patterns and offsets), `Teams.cpp` (who is on which team), `Scan.cpp` (pattern search), `Picture.cpp`
(see-through pictures, plain C++ with Windows' WIC), `tests/picture_test.cpp` (its tests).

## One-time setup

1. **Build tools.** Install *Build Tools for Visual Studio* (2022 or newer) from
   <https://visualstudio.microsoft.com/downloads/> ("Tools for Visual Studio"). You only need these
   individual components:
   - MSVC v143 - VS 2022 C++ x64/x86 build tools (version 14.43 or newer; the script uses 14.44 by default)
   - a Windows 11 SDK (also works on Windows 10)
   - C++ CMake tools for Windows (CMake and Ninja)
2. **Rust**, 1.73 or newer (<https://rustup.rs>). UE4SS builds one of its parts (patternsleuth) with it.
3. **Unreal source access.** UE4SS needs Unreal Engine headers from a private Epic repository:
   - link your GitHub account to an Epic Games account at <https://www.epicgames.com/account/connections>
   - accept the invitation at <https://github.com/orgs/EpicGames/invitation>
   - check access: <https://github.com/EpicGames/UnrealEngine> should open while you are signed in.
4. **UE4SS source**, outside OneDrive/Dropbox folders (thousands of files), at a short path:

   ```bash
   git clone --branch v4.0.0 --depth 1 https://github.com/UE4SS-RE/RE-UE4SS.git C:/dev/tacs/RE-UE4SS
   cd C:/dev/tacs/RE-UE4SS
   # the submodules use SSH URLs; this fetches them over HTTPS with your GitHub login instead
   git -c url."https://github.com/".insteadOf="git@github.com:" submodule update --init --recursive --depth 1
   ```

   For HTTPS, git needs your GitHub credentials (for example through Git Credential Manager or
   `gh auth setup-git`). With SSH keys set up on GitHub you can leave out the `-c url...` part.

   **Never commit or publish this checkout**: `deps/first/Unreal` contains Epic's code.

## Building

```bat
native\build.bat
```

The first build compiles UE4SS too and takes a while; later builds only rebuild the mod. After updating Rust or
MSVC, run `native\build.bat fresh`. When a `CMakeLists.txt` changes, CMake's automatic re-run fails inside
UE4SS's setup; the script notices this and configures from scratch by itself. Output goes to
`C:\dev\tacs\build` (change with `TACS_BUILD_DIR`); the mod is `TACS.dll` inside it. Other settings are
described at the top of `build.bat`. `UE4SS_SOURCE_DIR` is remembered from the first configure: after changing
it, run `native\build.bat fresh`.

## Testing

```bat
native\build.bat test
```

Builds and runs `tests/picture_test.cpp` (the picture combining, no game needed). Exit code 0 means it passed.

```bash
tools/nativetest/nativetest.sh
```

Installs the built DLL, starts the game headless and passes as soon as the mod has found all its required game
functions
(and, with `SANDBOX=1 tools/nativetest/nativetest.sh`, hooked `CanDamage`). It then removes the mod and
restores your saves and settings.

`NATIVE=1 HEADLESS=1 tools/teamtest/teamtest.sh` runs the two-team fight test with the native mod in sandbox
mode and prints its `[TACS]` lines, including how many `CanDamage` calls the hook saw.
