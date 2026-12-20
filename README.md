# ⚠️ WARNING: THIS PROJECT WAS VIBE CODED ⚠️

> **This mod was built almost entirely by an AI coding assistant, directed and play-tested by a
> human.** It has a large set of automated tests that run in the real game, but nobody has reviewed
> every line by hand. Expect rough edges, back up your save before you use it, and report what breaks
> on the [issues page](https://github.com/Enchanted-Garden-Gnome/TotallyAccurateCrabSimulator/issues).

---

# Totally Accurate Crab Simulator

A battle sandbox for **Crab Champions**, in the spirit of *Totally Accurate Battle Simulator*. Pick any of
the game's islands, place two armies of its enemies with a free-flying camera, press **Start** and watch
them fight with their real attacks.

- **Every enemy, every island.** All 61 enemy types, from Crabs to bosses, on all 63 islands, with
  each island's own look. Nothing counts as a run, so your stats and progress are untouched.
- **Real fights.** Units use the game's own AI, attacks, buffs and death effects. Pumpkins split,
  elites summon, slugs blow themselves up, and shields break.
- **Make it fair, or don't.** Give units any of the game's nine buffs, and make them as strong as
  the same enemy on any island of a run (Nightmare, Ultra Chaos and Impossible Mode I included).
- **Challenge modifiers.** 17 of the game's challenge modifiers for both armies, from Thick Skin
  to Meteor Shower, plus a time limit and battle speeds from 0.25× to 4×.
- **Watch it your way.** A free camera, a follow camera, and a cinematic camera that films the
  battle like a broadcast, with slow-motion kill cams.
- **Save your battles** and load them again later, armies, island, rules and camera included.

**Single-player only.** The sandbox works in your own lobby. It is not made for multiplayer.

---

## Requirements

- **Crab Champions** on Steam, on Windows. Tested on early access build 2470.
- **UE4SS 4.0.0** ([UE4SS releases](https://github.com/UE4SS-RE/RE-UE4SS/releases)). Other versions
  are not supported: the mod's native part is built against 4.0.0, and 3.0.1 crashes this game at startup.

## Installing

1. Install UE4SS 4.0.0 into the game's `steamapps/common/Crab Champions/CrabChampions/Binaries/Win64`
   folder. This puts `dwmapi.dll` and a `ue4ss` folder there.
2. Download `TACS.zip` from the
   [latest release](https://github.com/Enchanted-Garden-Gnome/TotallyAccurateCrabSimulator/releases/latest)
   and unzip it into `Binaries/Win64/ue4ss/Mods/`, so you get `.../ue4ss/Mods/TACS/Scripts/main.lua`
   and `.../ue4ss/Mods/TACS/dlls/main.dll`. The `enabled.txt` file inside switches the mod on.
3. Start the game. In the lobby, press **F8**.

**Updating:** replace the `Scripts` and `dlls` folders inside `ue4ss/Mods/TACS` with the new ones. Your
settings, saved battles and pictures live in `Scripts/settings.txt`, `Scripts/saves` and `Scripts/pictures`:
keep those, or copy them back after unzipping.

**Uninstalling:** delete `ue4ss/Mods/TACS`. This also deletes your saved battles and pictures.

## Quick start

1. In the lobby, press **F8** and pick an island.
2. Pick a unit in the bar at the bottom and a team on the left (**Red** or **Blue**). **Left click** on
   the ground places it; **right click** removes it.
3. Fly with **W A S D**, **Q / E** for down and up, and **Shift** to go faster. Turn with the **arrow keys**
   or by holding the **right mouse button**.
4. Press **Start**. During the battle: **Space** pauses, **1**-**5** change the speed, **click a unit** to
   follow it, and **C** switches to the cinematic camera (**V** skips to the next shot).
5. When one team is gone, the results show who survived, who got the most kills, and the MVP. Then pick
   **Rematch**, **Edit armies**, **Change island** or **Leave**.

The [player guide](docs/playing.md) explains every screen, button and option.

## Good to know

- **The first visit to an island takes a minute longer.** The sandbox takes a picture of every unit
  for the unit bar, and a picture of the island for the island picker. It's a one-time wait: the pictures
  are made by your own game and kept in the mod folder. See [Pictures](docs/playing.md#pictures).
- **Your crab sits out the battle.** On a sandbox island it is hidden and can't be hurt. Back in the
  lobby it stands where you left it.
- **After a game update**, the mod may not find the game code it needs. It then logs which part it
  couldn't find (in `ue4ss/UE4SS.log`, lines starting with `[TACS]`) and leaves the sandbox off instead of
  crashing. Check the releases page for an update.
- **Something went wrong?** The game's own menu (**Esc**, then **QUIT TO LOBBY**) always brings you back
  to a clean lobby. If it keeps happening, open an issue and attach `ue4ss/UE4SS.log`.

## For developers

The mod has two parts: a **Lua** part (screens, camera, battle flow) and a **native C++** part (teams,
damage and targeting between units, spawning), both running on UE4SS. Everything is tested in the real
game by scripted scenarios.

- [Developer guide](docs/developing.md): how the code is organised, installing from source, running the
  tests, making a release.
- [Native part](native/README.md): building the C++ mod and what it hooks.
- [Findings](docs/findings/README.md): what was learned about the game's code, and how the sandbox
  works around it.
- [Roadmap](docs/roadmap.md): what's done and what may come next.

Contributions are welcome. Please open an issue first for anything big.

## Credits and license

- Released under the [MIT License](LICENSE).
- Built on [UE4SS](https://github.com/UE4SS-RE/RE-UE4SS) (MIT) and
  [PolyHook 2](https://github.com/stevemk14ebr/PolyHook_2_0) (MIT), which comes with UE4SS.
- Not affiliated with or endorsed by Noxfall or the makers of Crab Champions. No game files are included:
  every picture the mod shows is made by your own copy of the game.
