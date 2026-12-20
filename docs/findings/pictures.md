# Taking pictures in the game

How the sandbox makes its unit and island pictures (pictures.lua, native/TACS/Picture.cpp). Found on game
build 2470 with UE4SS 4.0.0, 2026-12-19.

## Looking like the game

The first version photographed units as bare statues under two added point lights, and islands with a scene
capture. Next to real screenshots both looked wrong: the statues had no effects (fire, glow, smoke) and a hard,
plasticky shine; the island captures were darker and more saturated than the game, because a scene capture has
neither the game camera's settled exposure nor its haze. Version 2 of the pictures (pictures.VERSION):

- **Islands** are real screenshots: the view goes for a moment to a `CameraActor`
  (`PlayerController:SetViewTargetWithBlend`), and `KismetSystemLibrary:ExecuteConsoleCommand(pc,
  'HighResShot 640x360 filename="<path>"', pc)` writes exactly that file a frame or two later. The screenshot
  leaves out the HUD and every UMG screen. Its alpha is solid (255).
- **Units** are live units: spawned with `TACS_SpawnEnemy` on one of the island's spawn points, on a team of
  their own (team 1) with no enemy around, so they stand idle (no attack warning "!", no turning to the crab).
  After 4 s (ants crawl out of the ground first) they are turned to face the camera's side and slowed to
  `CustomTimeDilation = 0.001` (not 0: at 0 a unit stops updating its bounds), their health bar
  (`WidgetComponent`) hidden. No added lights: only the island's sun and sky.

## A picture from Lua

- `SceneCapture2D` (`GameplayStatics:BeginDeferredActorSpawnFromClass` + `FinishSpawningActor`), a render target
  from `KismetRenderingLibrary:CreateRenderTarget2D(world, w, h, 2, ...)` (RGBA8), `CaptureSource = 2` (final
  colour). `KismetRenderingLibrary:ExportRenderTarget(world, rt, folder, "name.png")` writes a PNG;
  `ImportFileAsTexture2D(world, path)` loads one back for UMG (`Image:SetBrushFromTexture`). The engine may
  collect such a texture: check `IsValid()` before using a kept one.
- **Exposure:** a capture with `bCaptureEveryFrame = true` and `bAlwaysPersistRenderingState = true` that renders
  the full scene for ~1.5 s settles its brightness as the game camera does; switching it to the show-only list
  afterwards keeps that brightness for the shot.
- **Reuse, don't recreate:** spawning and destroying 16 such persistent captures per batch crashed the game
  (null pointer in the engine) after about seven batches. One set per pass, re-aimed for every unit, runs clean.
- A reused persistent capture can leave out a primitive in its first frame after being re-aimed (it decides
  visibility partly from its previous frame): shoot twice, a frame apart, and keep the second.
- Do not hide and show the backdrop actors (`SetActorHiddenInGame`); leave them out of a capture with
  `HideActorComponents` while it settles, `ClearHiddenComponents` before the shot.
- Assets (`/Engine/BasicShapes/Cube.Cube`, `M_SimpleUnlitTranslucent`) must be loaded on the island: loaded at
  the start of a script, using them later crashed the game.
- A headless game (`-nullrhi`) renders nothing: `KismetSystemLibrary:GetCommandLine()` tells (no pictures then).

## See-through backgrounds

- The final-colour capture writes alpha 255 everywhere; the HDR capture's alpha is a hard on/off mask.
- What works: the unit shot twice in the same frame (two cameras; a second apart, an animated pose differs), one
  in front of a pure black unlit backdrop and one in front of pure white. Per pixel: `alpha = 1 - mean(white -
  black) / 255`, `colour = black / alpha` (`TACS_ClearPicture`, Windows' WIC for the PNGs).
- A live unit's bounds do not always match where it is drawn (floating skulls, a jumping crab): the units are
  shot with plenty of room and `TACS_ClearPicture(..., 512)` crops to what is visible (alpha >= 40, so faint
  haze does not widen it), centres it with 6% room and scales it to 512x512 (averaged in premultiplied alpha).
- A unit caught hidden in its own cloud gives a picture of haze only: fewer than 1% solid pixels is refused, and
  the unit gets one more try at the end of the pass.

## Islands' framing

The camera looks down 55 degrees along the sun's direction at the island's middle, half way up its scenery, from
1.6 x its size / tan(30 degrees). Its size: how far its static-mesh scenery reaches (each piece's bounds; the
furthest tenth left out; pieces bigger than twice the spawn area or further than 2.5x it are sea, backdrops or
far-off decoration), kept between 1x and 1.8x the spawn points' reach (decoration spread over a desert plain made
an island tiny), and at least its height x 1.5. An island with fewer than 10 pieces (Crab Island) uses 1.4x the
spawn reach, at least 12000. Arctic islands are clearings ringed by tall pines on snow; at 40 degrees the camera
looked through the trees.
