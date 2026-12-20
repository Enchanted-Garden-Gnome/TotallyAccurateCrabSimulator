# Headless speed

**Question:** can Crab Champions run headless faster than real time, for example to train or test bots?

**Answer:** yes. Removing the frame cap (`t.MaxFPS 0`) and setting time dilation to 10 gives **10.0x real
time** with about 0.012 s of game time per frame, finer than normal 60 fps play. Six copies in parallel each
held 10x (60x combined) on an Intel i7-10700 (8 cores / 16 threads). 20x is not usable yet.

Measured 2026-12-17 with `tools/speedtest/`, game build 2470.

## Setup

Each copy starts headless (`-nullrhi -nosound`), starts a run, goes to island 1, makes the crab invulnerable
and leaves it standing while about 20 enemies attack. Game time (`GameplayStatics::GetTimeSeconds`) is
compared with wall-clock time over 30-60 s. The crab never fires, so this is a light load; a fight with
many projectiles will run somewhat slower.

## Results

| Setup | Speed | Game time per frame | Log |
|---|---|---|---|
| Headless, default | 1.01x | (not logged) | `speed_baseline.log` |
| `-benchmark -fps=60` (fixed timestep) | 1.01x | ignored by the shipping build | `speed_fixed60.log` |
| `-benchmark -fps=60` + `t.MaxFPS 0` | 1.00x | 0.0013 s (~750 fps, variable) | `speed_fixed60b.log` |
| Dilation 10, frame cap on | 10.11x | 0.069 s (144 fps cap) | `speed_dil10.log` |
| Dilation 20, frame cap on | 20.13x | 0.139 s | `speed_dil20.log` |
| **Dilation 10 + `t.MaxFPS 0`** | **10.01x** | **0.011-0.015 s** | `speed_unc10.log` |
| Dilation 20 + `t.MaxFPS 0` | 1.33x (broke, see below) | 0.0005 s after reset | `speed_unc20.log`, `speed_unc20b.log`, `speed_diag20.log` |
| 3 copies, each dilation 10 + `t.MaxFPS 0` | 10.03-10.10x each | 0.011-0.021 s | `speed_par3_copy*.log` |
| 6 copies, each dilation 10 + `t.MaxFPS 0` | 10.02-10.10x each | 0.015-0.031 s | `speed_par6_copy*.log` |

## What this means

- **The shipping build ignores fixed-timestep flags** (`-benchmark`, `-fps=`). Game time always follows real
  time unless time dilation is set.
- **Headless is capped at 144 fps by default.** `t.MaxFPS 0` (run through
  `KismetSystemLibrary::ExecuteConsoleCommand`) removes the cap; the game then runs at roughly 700+ fps.
- **Time dilation** (`GameplayStatics::SetGlobalTimeDilation`) makes game time run faster. Each frame then
  covers `dilation / fps` seconds of game time. With the cap at 144 fps, 10x means 0.07 s frames, too coarse
  for reliable physics and hit detection. With the cap removed, 10x stays near 0.012 s.
- **The game resets dilation to 1 when an island is cleared.** Anything that relies on dilation must set it
  again after each island.
- **At 20x the run broke:** enemies died without the player attacking (20 -> 15 in the first 1.5 s, then all
  of them), the island counted as cleared, and the game reset dilation to 1. It is not known whether this is
  a game rule reached sooner at 20x or the simulation breaking down. 10x ran 400+ game seconds without it.
- **Parallel copies work** when started with the environment variables `SteamAppId=774801 SteamGameId=774801`
  (without them the game relaunches through Steam). At 6 copies some frames reach 0.03 s, coarser than 60 fps,
  so 4-5 copies is probably the practical limit on this CPU.
- Copies share one save folder. Short runs like these are fine because the runner restores it afterwards;
  long-running bots would need their own save folders.

## Open questions

- Why enemies die at 20x.
- How much a real fight (projectiles, effects, a firing crab) lowers the frame rate, and therefore how far
  dilation can go before frames get too coarse.
