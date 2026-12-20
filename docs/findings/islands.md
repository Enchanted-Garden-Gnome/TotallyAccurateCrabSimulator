# Battles on real islands

**Question:** can a chosen island be loaded for a battle without starting a run (which would count as an
attempt in the run statistics and pick a random map)?

**Answer:** yes. Crab Champions keeps one persistent world (`/Game/Island/Persistent`) and swaps islands in
and out of it as **streamed levels**. Unloading the `Lobby` level and loading an island's level with the
engine's own streaming calls (and no game callback) gives the real island - ground, props, enemy navigation -
while the game's island logic never starts: no waves, no timer, no island enemies, no run bookkeeping.

Tested 2026-12-17 (game build 2470) with `ARENA=/Game/Island/... NATIVE=1 tools/teamtest/teamtest.sh`.

## How the game travels

From the wiki research (`GM TravelToIsland` `0x140cdacf0`): the game instance

1. remembers the next level name (`UCrabGI + 0x4E8`, an `FName`) and unloads the current one (`+0x4F0`) with
   `UGameplayStatics::UnloadStreamLevel`, callback `OnStreamLevelUnloaded` (`0x140cba4a0`);
2. then loads the next one with `LoadStreamLevel` (visible, blocking), callback `OnStreamLevelLoaded`
   (`0x140cba410`), which starts the island (waves, timer, run bookkeeping).

All island maps are registered streaming levels of the persistent world, named by their short map name, for
example `Tropical_Arena_C`, `Volcanic_Arena_B`, `Arctic_Elite_A`, `Lobby`. Map files are under
`/Game/Island/<Biome>/<Arena|Horde|Elite>/` (Tropical Arena A-L, Horde A-C, Elite A, Parkour A; Arctic Arena
A-K, Horde A-B, Elite A; Desert Arena A-O, Horde A; Volcanic Arena A-L, Horde A-B), plus `CrabIsland`,
`Minigame/Arcade`, `Minigame/Holdout`.

The console command `open <map>` is **not** the way: it leaves the persistent world; the test never saw the
island arrive.

## What the sandbox does

1. Make the crab hover (gravity 0, flying movement) so it cannot fall out of the world while the ground is
   swapped, and remember where it stands in the lobby.
2. `UnloadStreamLevel("Lobby")`, then `LoadStreamLevel("<map>", visible, not blocking)`; poll
   `GetStreamingLevel(...):IsLevelLoaded()/IsLevelVisible()`. It takes about 1 s.
3. Let the crab walk again (it lands on the island).
4. To go back: hover, unload the island, load `Lobby`, **put the crab back where it stood in the lobby**, walk.
   Without that last step the crab keeps its island position, which on some maps is under the lobby's floor,
   and falls.

## Results

| Map | Island visible | Island's own enemies / waves / timer in 10 s | Battle | Back in the lobby |
|---|---|---|---|---|
| Tropical Arena C | after 1 s | none | 5 Crabs vs 3 Fire Ants: finished, all kills across teams | lobby visible, portals (New Run, Arcade, Holdout) back |
| Volcanic Arena B | after 1 s | none | finished, all kills across teams | same |
| Arctic Elite A | after 1 s | none | finished, all kills across teams | same |

- The game state stays as in the lobby the whole time (island 0, same match state, no timer).
- The level manager stays available, so `TACS_SpawnEnemy` works on the island (units get lobby-level stats).
- The save folder did not change in any of these runs (the runner compares it with its backup before
  restoring).
- Units never targeted the crab; the crab stood still on the island the whole time.

## All maps (sweep)

`tools/sandboxtest/sandboxtest.sh sweep headless` (with `TIMEOUT=900`) visits every map in
`mod/TACS/Scripts/islands.lua`. A first sweep that kept the crab at its lobby x/y found 7 maps where that spot
is not over ground (Arctic Arena D, F, H, J; Desert Arena J; Desert Horde A; Volcanic Horde B): the crab fell.
Every island has the game's own player spawn points (`BP_SpawnPoint_Player`, `CrabSpawnPoint` with
`SpawnPointType` 0), so `travel.lua` now puts the crab on one; that spot is also where the camera starts.
`Tropical_Parkour_A` exists as a file but is not a registered island level (it never appears) and is left out.

Second sweep, 2026-12-17: all 63 maps appear and the crab stands on its spawn point; the save did not change.

| Map | Appears | Crab stands | Landing spot (x, y, z) |
|---|---|---|---|
| Arcade | yes | yes | 8531, -7340, 142 |
| Arctic_Arena_A | yes | yes | 8225, -6406, 563 |
| Arctic_Arena_B | yes | yes | 6929, -8170, 2162 |
| Arctic_Arena_C | yes | yes | 8323, 6737, 6694 |
| Arctic_Arena_D | yes | yes | -7696, 12289, 1244 |
| Arctic_Arena_E | yes | yes | 12489, -6401, 567 |
| Arctic_Arena_F | yes | yes | 7761, 0, 352 |
| Arctic_Arena_G | yes | yes | 4675, 9758, 1103 |
| Arctic_Arena_H | yes | yes | -242, -12472, 1639 |
| Arctic_Arena_I | yes | yes | 10569, 3352, 457 |
| Arctic_Arena_J | yes | yes | 10482, 11922, 419 |
| Arctic_Arena_K | yes | yes | -13729, 9258, 334 |
| Arctic_Elite_A | yes | yes | 1833, 12047, 148 |
| Arctic_Horde_A | yes | yes | 11319, -49, 128 |
| Arctic_Horde_B | yes | yes | 11055, 13439, 434 |
| CrabIsland | yes | yes | -102593, -1058, 490 |
| Desert_Arena_A | yes | yes | 11289, -657, 666 |
| Desert_Arena_B | yes | yes | -7824, -7082, 54 |
| Desert_Arena_C | yes | yes | 203, 12945, 787 |
| Desert_Arena_D | yes | yes | 3313, 9614, 339 |
| Desert_Arena_E | yes | yes | 13269, -11934, -333 |
| Desert_Arena_F | yes | yes | 0, -10548, 215 |
| Desert_Arena_G | yes | yes | 11548, -0, 245 |
| Desert_Arena_H | yes | yes | 4675, 10377, 799 |
| Desert_Arena_I | yes | yes | 3631, 10453, 63 |
| Desert_Arena_J | yes | yes | -4749, -14706, 2756 |
| Desert_Arena_K | yes | yes | -10256, -13822, 418 |
| Desert_Arena_L | yes | yes | 7999, -6788, 484 |
| Desert_Arena_M | yes | yes | 16289, -4157, 489 |
| Desert_Arena_N | yes | yes | 10516, -5166, 537 |
| Desert_Arena_O | yes | yes | 15000, 0, 52 |
| Desert_Horde_A | yes | yes | 13000, 0, 884 |
| Holdout | yes | yes | 8898, 790, 1497 |
| Tropical_Arena_A | yes | yes | 1415, -9976, 311 |
| Tropical_Arena_B | yes | yes | 1340, 11049, 1589 |
| Tropical_Arena_C | yes | yes | 5568, -14326, 21515 |
| Tropical_Arena_D | yes | yes | 8500, 1000, 519 |
| Tropical_Arena_E | yes | yes | 9277, -9768, 697 |
| Tropical_Arena_F | yes | yes | 1490, -15080, 336 |
| Tropical_Arena_G | yes | yes | 7890, 8181, 1076 |
| Tropical_Arena_H | yes | yes | 13010, -3595, 794 |
| Tropical_Arena_I | yes | yes | 12472, 6753, 2 |
| Tropical_Arena_J | yes | yes | -11429, -6235, 206 |
| Tropical_Arena_K | yes | yes | -9416, -11905, 209 |
| Tropical_Arena_L | yes | yes | -4035, -13507, 204 |
| Tropical_Elite_A | yes | yes | 1206, 13035, 1812 |
| Tropical_Horde_A | yes | yes | 12000, -0, 25053 |
| Tropical_Horde_B | yes | yes | 7551, 3453, 145 |
| Tropical_Horde_C | yes | yes | -13603, 286, 318 |
| Volcanic_Arena_A | yes | yes | 6413, 6940, 360 |
| Volcanic_Arena_B | yes | yes | -8848, -11479, 1155 |
| Volcanic_Arena_C | yes | yes | -1601, -9540, 830 |
| Volcanic_Arena_D | yes | yes | 2905, 11724, 1375 |
| Volcanic_Arena_E | yes | yes | -14540, 346, 230 |
| Volcanic_Arena_F | yes | yes | -12977, -1655, 355 |
| Volcanic_Arena_G | yes | yes | 13653, -8586, 183 |
| Volcanic_Arena_H | yes | yes | 0, 13000, 104 |
| Volcanic_Arena_I | yes | yes | 3943, -8479, 624 |
| Volcanic_Arena_J | yes | yes | -5229, -11080, 1550 |
| Volcanic_Arena_K | yes | yes | -12718, -63, 232 |
| Volcanic_Arena_L | yes | yes | 12016, -298, 1104 |
| Volcanic_Horde_A | yes | yes | 14268, 10815, 104 |
| Volcanic_Horde_B | yes | yes | 14133, 2285, 4423 |

## Still to check
- Biome effects on units (for example Volcanic water's fire stacks).
- Whether the game's other mods that react to the lobby (Crab Trials, Key Totem Menu) notice the swap.
