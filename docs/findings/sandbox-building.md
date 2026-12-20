# What building the sandbox taught us

Facts about Crab Champions (build 2470) and UE4SS 4.0.0 found while building the first playable sandbox
(`mod/TACS/Scripts`). Each one changed how the sandbox works.

## Enemies that cannot act are removed after about 12 s

A spawned enemy that stands without acting - no target, itself as target, or an opponent it cannot reach,
with or without its time frozen (`CustomTimeDilation` 0) - is eliminated about 12 s after it spawned:
health drops to 0, `bIsEliminated` becomes true, and there is no killer and no damage source. It happens in
the lobby and on islands. Units that keep acting (fighting, even missing every attack) are not removed.

The likely mechanism is in `0x140c9cc20`, which the enemy's 0.25 s movement update (`0x140c89140`) calls:
it asks `0x140cd9f10` whether the character's location is acceptable, remembers since when it was not
(`ACrabC + 0x5BC`, from the world time), and acts once that is more than 5 s ago. This was not traced
further.

**Consequence:** units placed before a battle are statues - `SkeletalMeshActor`s with the unit's own mesh,
materials and animation, and no AI - and become real units only when the battle starts.

Making a statue (all from Lua):

- Spawn the real unit once (far below the map), read `Mesh.SkeletalMesh`, `Mesh.AnimClass`, each material's
  `Parent` (the live unit's materials are per-unit copies that start fully dissolved, as part of the spawn
  effect), `Mesh.RelativeLocation/Rotation/Scale3D` and the capsule half height, then destroy it.
  Reading the same values from the class default object crashed the game.
- `SetSkeletalMesh`, `SetMaterial`, `AnimClass` as a property followed by `SetAnimationMode(0)`
  (`SetAnimInstanceClass` cannot be called from UE4SS), `SetRelativeScale3D`.
- The mesh component is the statue's root, so the mesh's offset inside the unit is applied to the statue's
  own location and rotation (setting the root's "relative" location moves the actor to that offset from the
  world origin).

## Remove a level's enemies before unloading it

Unloading the `Lobby` streaming level crashed the game now and then: `EXCEPTION_ACCESS_VIOLATION reading 0x5a0`
at `+0xc9cea4` in `0x140c9cc20`, called from the enemy movement update, which a timer runs every 0.25 s.
`GetWorld()` returned nothing for a character whose level was going away. The characters were the lobby's two
Target Dummies, which are placed actors inside the `Lobby` level itself
(`/Game/Island/Lobby.Lobby:PersistentLevel.BP_Enemy_TargetDummy...`); it happened with no sandbox units at all.

Blocking unload and load (as the game's own island travel does) made it rarer but did not stop it: a test
that travels a few seconds after the game starts crashed 2 times in 3. Destroying the level's enemies
(`K2_DestroyActor`, which also clears their timers) just before unloading stopped it (0 crashes in 5 of
those runs, and none in the later full suites). Loading the lobby again brings both Target Dummies back.

## The free camera and the mouse

- While a mouse button is held the game captures the cursor: its position stops changing, so turning the
  camera has to use the raw movement (`GetInputMouseDelta`, whose out values UE4SS fills into tables as
  `.DeltaX` / `.DeltaY`). Mouse movement injected by a test script does not reach the game while it is
  captured, so right-button turning is not covered by an automated test; the arrow keys turn the camera too.
- With the camera's "game and UI" input mode, UMG's own hover detection (`IsHovered`) never fires on the
  sandbox's widgets, so every click went to the world. Screens shown together with the free camera hit-test
  their buttons against `GetMousePositionOnViewport`, which is in the same 1920x1080 layout units the
  screens use.
- Over open sea the cursor trace hits `S_UnderwaterPlane`, the sea floor far below the island; clicks there
  (and into the sky) place nothing.

## The island's look

The level manager (`ACrabLM`) holds 11 lighting presets (`LightingPresets`: sky material, sun, sky light,
fog, sea material; each with its biome's data asset): 0-2 Tropical (sunny, sunset, night), 3-5 Arctic
(sunset, night, overcast), 6-7 Desert (sunny, night), 8-10 Volcanic (overcast, night, and one with the Desert
night sky). Setting `LightingPresetIndex` and calling `OnRep_LightingPresetIndex()` applies one (the sea turns
to lava with 8); applying the old index restores the old look exactly. The lobby uses 0. Streaming an island
in does not change the preset, which is why islands kept the lobby's look.

## The portal transition

Going through a portal in the game (seen with hooks and a burst of pictures at about 20 a second):
`ACrabPlayerC:ClientPrePortal` (yellow sparks around the crab), 0.35 s later `ACrabPC:ClientOnEnteredPortal`
(a white screen with the game's HUD hidden), the teleport, then `ACrabPlayerC:ClientPostPortal` (a burst
around the crab that breaks up the white; HUD back), all within about 0.6 s.

The sandbox plays the same steps: the crab's `PrePortalFX` and `PrePortalSound` at the crab
(`ClientPrePortal` needs a real portal), then the white (`ACrabPC.PortalTransitionLS`, which goes white at
once and holds white until stopped; played to the end it stays white) with `GameplayUI` and `GameStateUI`
hidden for the whole level swap, then the white taken away with `ClientPostPortal`. Level sequences do not
advance in a headless (`-nullrhi`) game.

The sandbox's swap takes a few seconds (the game's is almost instant), so a small animation of its own
(`loading.lua`, a UMG screen added at Z-order 500) runs on the white; sandbox screens draw above the white.
Pictures at about 25 a second showed it moving through the whole swap, the blocking level load included.

## What of the lobby stays in the world

Unloading the `Lobby` streamed level does not remove everything you see in the lobby. Two kinds of actors
live in the persistent level (`/Game/Island/Persistent`) and can be seen from an island:

- the New Run portal, `BP_Portal_NewRun` (a `CrabPortal`; the Arcade and Holdout portals belong to `Lobby`);
- the win crowns, `BP_PhysicsActor_Crown` (`ACrabGM.LobbyPhysicsCrown`): after the lobby loads, the game
  drops one a second, one per win in the lobby stats, from about (9500, 900, 9250). With the lobby's floor
  gone they fall past the island, and they keep coming for a while.

The sandbox hides both while away (`lobbyprops.lua`: `SetActorHiddenInGame`, collision off, and for crowns
`Mesh:SetSimulatePhysics(false)`, so they stay where they were) and checks for new crowns every 0.2 s. Back
in the lobby they are shown again and the crowns fall to the floor.

## Enemy buffs

`ACrabEnemyC::InitStats` (`0x140c82f70`, called by the spawn function) rolls a random buff (chance from the
difficulty and challenge modifiers), writes `EnemyBuff`, and applies the effects only inside that roll's
branch: the `FCrabEnemyStats` it receives (health, movement speed, action speed, damage multipliers) are
copied to the enemy (`+0x7BC`) and Healthy adds 1 to the health factor, Angered x1.5 damage, Frenzied x2
action speed, Speedy x2.25 movement speed, Jumpy +12.5 jump / +4 dash chance (`AISettings`); Armored is
applied after the branch from `EnemyBuff`; Shielded, Regenerating and Resurrecting are read while the
enemy lives. Action timings are derived from the multipliers later in the same function, so changing them
after spawning does not work. The native part (0.5) hooks `InitStats` (and the chance roll `0x140d1a040`)
for the sandbox's own spawns: it writes the chosen buff first and scales the stats as above, and refuses the
random roll.

The game resurrects a Resurrecting enemy only during a run: the copy spawner (`0x140c87e10`) requires match
state 3 and the elimination code (`0x140c81330`) a level-manager count of more than one living counted enemy
(`LM + 0x524`). The sandbox spawns the copies itself, by the wiki's rule.

## Team colours

Enemy materials have a `Tint` colour (the game uses it for the Fire/Ice/Poison variants), so recolouring a
unit would hide what it is; the sandbox only blends 18 % of team colour into it, on per-unit copies. The
game's ring and decal materials take their colour from particle effects and cannot be tinted from Lua; the
team disc is the engine's `/Engine/BasicShapes/Cylinder` with
`/Engine/EngineDebugMaterials/M_SimpleUnlitTranslucent` (its `Color` parameter's alpha is the opacity).
`BasicShapeMaterial` is not in the game.

## Slow motion

`ACrabPC:ClientStartSlomoRamp()` is the slow motion of a cleared island: global time dilation drops to about
0.1 for half a second and is back to 1 after 1.2 s. While it runs it sets the dilation every frame, so ending
it early means holding 1 until it is over.

## UE4SS traps found this time

- Reading an enum array (`BannedEnemyBuffs`) with `#array` or `array[i]` read past it and crashed the game;
  `array:ForEach(function(_, e) ... e:get() end)` is safe.
- `TextRenderComponent:SetText(FText)` crashed the game; `K2_SetText` works.
- `GetActorBounds` takes four arguments (the last: include child actors).
- A destroyed actor reports itself gone (`HasAuthority()` false) only a frame later.

## Other

- Every island has player spawn points (`CrabSpawnPoint` with `SpawnPointType` 0); landing the crab on one
  works on all 63 maps, while its lobby position is over open sea on 7 of them.
- `tasklist` cuts image names to 25 characters in its table output; the runners use its CSV output.
- The game ignores `-ResX/-ResY`; input tests read the real viewport size from the game.
- Test input is only sent while the game window is in front; the runner prints a NOTE when inputs were
  skipped. Test screenshots are taken a moment after they are asked for, so scenarios hold a state for a few
  seconds after one.
- Placed units (statues) have no collision, so a click on a unit's body reaches the ground behind it; removal
  follows the cursor's ray through the units' bounds instead.
