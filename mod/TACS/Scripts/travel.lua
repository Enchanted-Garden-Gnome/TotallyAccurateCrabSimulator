--[[
    Lobby ⇄ island. Crab Champions swaps islands in and out of one persistent world as streamed levels
    (docs/findings/islands.md). Unloading "Lobby" and loading an island's level with the engine's own
    streaming calls - without the game's travel callback - gives the real island with none of its island
    logic: no waves, timer or run. The crab hovers while the ground is swapped and is put back where it
    stood in the lobby on the way back (its island position can be under the lobby's floor).
--]]
local log = require("log")
local game = require("game")
local looks = require("looks")
local loading = require("loading")
local lobbyprops = require("lobbyprops")
local islands = require("islands")
local gamehud = require("gamehud")
local travel = {}

local TIMEOUT_S = 30
local state = { busy = false, current = nil, home = nil, gravity = 1, protection = nil }
local latent = 0

local statics = game.statics
local function latentInfo()
    latent = latent + 1
    return { Linkage = latent, UUID = 88000 + latent, ExecutionFunction = FName("None"), CallbackTarget = nil }
end
local function later(ms, what, fn) ExecuteInGameThreadWithDelay(ms, log.guarded(what, fn)) end
local function sandbox(on) if type(TACS_SetSandbox) == "function" then TACS_SetSandbox(on) end end

-- Puts the crab at `at` (if there is a crab).
local function placeCrab(at)
    local pawn = game.pawn()
    if pawn then pawn:K2_SetActorLocation(at, false, {}, true) end
end

local function hover()
    local pawn = game.pawn()
    if not pawn then return end
    game.protect()
    pawn.CharacterMovement.GravityScale = 0
    pawn.CharacterMovement:SetMovementMode(5, 0) -- MOVE_Flying
end
-- Where the island's own player spawn point is (BP_SpawnPoint_Player, SpawnPointType 0), or nil.
local function playerSpawn(short)
    for _, p in ipairs(FindAllOf("CrabSpawnPoint") or {}) do
        if p:IsValid() and p.SpawnPointType == 0 and p:GetFullName():find(short, 1, true) then
            local l = p:K2_GetActorLocation()
            return { X = l.X, Y = l.Y, Z = l.Z + 100 }
        end
    end
end

-- The crab is protected (invulnerable, cannot be eliminated) only while away from the lobby; afterwards it
-- gets back exactly what it had, so a real run never starts with a protected crab.
local function restoreProtection()
    local pawn, p = game.pawn(), state.protection
    if pawn and p then
        pawn.bIsInvulnerable = p.invulnerable
        pawn.HC.bCanBeEliminated = p.canBeEliminated
    end
    state.protection = nil
end

local function land()
    local pawn = game.pawn()
    if not pawn then return end
    pawn.CharacterMovement.GravityScale = state.gravity
    pawn.CharacterMovement:SetMovementMode(1, 0) -- MOVE_Walking (falls to the ground if in the air)
end

-- Removes the enemies that belong to a streamed level before it is unloaded (the lobby has two Target
-- Dummies). Otherwise an enemy's 0.25 s movement timer can fire while its level is being removed, with no
-- world, and crash the game. Destroying an actor clears its timers; reloading the level brings them back.
local function removeEnemiesOf(levelName)
    local tag = "/" .. levelName .. "." .. levelName .. ":PersistentLevel."
    for _, e in ipairs(FindAllOf("CrabEnemyC") or {}) do
        if e:IsValid() and e:HasAuthority() and e:GetFullName():find(tag, 1, true) then e:K2_DestroyActor() end
    end
end

-- The game's own portal transition, in its order (seen in the game: docs/findings/sandbox-building.md):
-- the crab's pre-portal sparks (ACrabPlayerC:ClientPrePortal), then a white screen with the game's HUD hidden
-- (the controller's PortalTransitionLS, which goes white at once and holds white until stopped), then on
-- arrival the white goes and the crab's post-portal burst breaks it up (ClientPostPortal), HUD back.
-- The game's swap is almost instant; ours takes a few seconds, all of it under the white, with a loading
-- animation on the white (loading.lua) so it does not look frozen.
local SPARKS_MS = 350 -- from the sparks to the white, as in the game
local FADE_MS = 400   -- the white is up before the levels are swapped
local player          -- the sequence player while the white is on screen
local last = { covered = false, burst = false } -- how the last transition went (for tests)

function travel.transitionPlaying()
    return player ~= nil and player:IsValid() and player:IsPlaying()
end
function travel.lastTransition() return last end

-- The crab's portal effects. The pre-portal sparks need a real portal for ClientPrePortal, so the effect
-- (PrePortalFX) and its sound are played at the crab directly; the arrival burst is ClientPostPortal itself.
local function playerCall(name)
    local pawn = game.pawn()
    local ok, err = pcall(function()
        if name == "post" then return pawn:ClientPostPortal() end
        local at = pawn:K2_GetActorLocation()
        local niagara = StaticFindObject("/Script/Niagara.Default__NiagaraFunctionLibrary")
        niagara:SpawnSystemAtLocation(pawn, pawn.PrePortalFX, at, { Pitch = 0, Yaw = 0, Roll = 0 }, { X = 1, Y = 1, Z = 1 }, true, true, 0, true)
        if pawn.PrePortalSound and pawn.PrePortalSound:IsValid() then
            statics():PlaySoundAtLocation(pawn, pawn.PrePortalSound, at, { Pitch = 0, Yaw = 0, Roll = 0 }, 1, 1, 0, nil, nil, nil)
        end
    end)
    if not ok then log.info("portal effect %s could not play: %s", name, tostring(err)) end
    return ok
end

-- The sparks, then the white (HUD hidden) with the loading animation saying `where`; calls then() once
-- the white is up.
local function transitionIn(where, then_)
    last = { covered = false, burst = false }
    playerCall("pre")
    later(SPARKS_MS, "travel", function()
        local pc = game.controller()
        local ok, err = pcall(function()
            local ls = pc.PortalTransitionLS
            if not (ls and ls:IsValid()) then return end
            player = StaticFindObject("/Script/LevelSequence.Default__LevelSequencePlayer"):CreateLevelSequencePlayer(pc, ls, {}, {})
            player:Play()
        end)
        if not ok then log.info("transition could not play: %s", tostring(err)) player = nil end
        last.covered = gamehud.transitionHide() > 0
        loading.show(where)
        later(FADE_MS, "travel", then_)
    end)
end

-- Takes the white away at once (nothing stays white) and gives the HUD back, e.g. on failure or reset.
local function transitionStop()
    if player and player:IsValid() then pcall(function() player:Stop() end) end
    player = nil
    loading.hide()
    gamehud.transitionShow()
end

-- Arrived: the white goes, the post-portal burst breaks it up, the HUD comes back; then done().
local function transitionOut(done)
    transitionStop()
    last.burst = playerCall("post")
    done()
end

-- Unloads `from`, loads `to`, then calls done(true) once `to` is visible, or done(false, why).
-- Both block, as the game's own island travel does: a non-blocking unload leaves a moment in which the
-- lobby's Target Dummies (enemies) still run their movement update without a world, which crashes the game.
local function swap(from, to, done)
    local pc = game.controller()
    removeEnemiesOf(from)
    statics():UnloadStreamLevel(pc, FName(from), latentInfo(), true)
    later(1500, "travel", function()
        statics():LoadStreamLevel(game.controller(), FName(to), true, true, latentInfo())
        local waited = 0
        local function poll()
            if game.levelShown(to) then return done(true) end
            waited = waited + 1
            if waited > TIMEOUT_S then return done(false, to .. " never became visible") end
            later(1000, "travel", poll)
        end
        later(1000, "travel", poll)
    end)
end

-- The middle of the current island: the average of its spawn points (all kinds), or nil.
function travel.centre()
    if not state.current then return nil end
    local x, y, z, n = 0, 0, 0, 0
    for _, p in ipairs(FindAllOf("CrabSpawnPoint") or {}) do
        if p:IsValid() and p:GetFullName():find(state.current, 1, true) then
            local l = p:K2_GetActorLocation()
            x, y, z, n = x + l.X, y + l.Y, z + l.Z, n + 1
        end
    end
    if n == 0 then return nil end
    return { X = x / n, Y = y / n, Z = z / n }
end

-- How far the current island reaches from its middle: its furthest spawn point from travel.centre(), on the
-- ground plane, at least 3000; nil when not on an island.
function travel.size()
    local centre = travel.centre()
    if not centre then return nil end
    local far = 3000
    for _, p in ipairs(FindAllOf("CrabSpawnPoint") or {}) do
        if p:IsValid() and p:GetFullName():find(state.current, 1, true) then
            local l = p:K2_GetActorLocation()
            far = math.max(far, math.sqrt((l.X - centre.X) ^ 2 + (l.Y - centre.Y) ^ 2))
        end
    end
    return far
end

-- Forgets an island trip after the world was replaced under it (e.g. the game went back to its main menu).
function travel.reset()
    state = { busy = false, current = nil, home = nil, gravity = 1, protection = nil }
    transitionStop()
    lobbyprops.restore()
    looks.restore()
    sandbox(false)
end

function travel.busy() return state.busy end
function travel.current() return state.current end

-- Takes the crab from the lobby to the island `short` (islands.lua). done(ok, err).
function travel.toIsland(short, done)
    if state.busy then return done(false, "busy") end
    if state.current then return done(false, "already on " .. state.current) end
    if not game.pawn() then return done(false, "no player") end
    state.busy = true
    local pawn = game.pawn()
    local at = pawn:K2_GetActorLocation()
    state.home = { X = at.X, Y = at.Y, Z = at.Z + 100 }
    state.gravity = pawn.CharacterMovement.GravityScale
    state.protection = { invulnerable = pawn.bIsInvulnerable, canBeEliminated = pawn.HC.bCanBeEliminated }
    hover()
    log.info("travel: Lobby -> %s", short)
    looks.remember()
    local island = islands.find(short)
    local title = island and islands.title(island) or short
    transitionIn("TRAVELING TO " .. title:upper(), function()
        lobbyprops.stash() -- the lobby's portal and crowns stay in the world: hide them while away
        swap("Lobby", short, function(ok, err)
            if not ok then
                -- put the lobby back rather than leave the crab over nothing
                statics():LoadStreamLevel(game.controller(), FName("Lobby"), true, true, latentInfo())
                later(2000, "travel", function()
                    placeCrab(state.home)
                    land()
                    restoreProtection()
                    lobbyprops.restore()
                    looks.restore()
                    transitionStop()
                    state.busy = false
                    done(false, err)
                end)
                return
            end
            -- stand on the island's own player spawn point (the lobby spot is not over ground on every island)
            local spawn = playerSpawn(short)
            if spawn then placeCrab(spawn)
            else log.info("travel: %s has no player spawn point; the crab keeps its position", short) end
            land()
            state.current = short
            sandbox(true)
            looks.apply(looks.default(short))
            log.info("travel: on %s (look %s)", short, looks.name(looks.current()))
            transitionOut(function()
                state.busy = false
                done(true)
            end)
        end)
    end)
end

-- Takes the crab from the sandbox island back to where it stood in the lobby. done(ok, err).
function travel.toLobby(done)
    if state.busy then return done(false, "busy") end
    if not state.current then return done(false, "not on an island") end
    state.busy = true
    hover()
    local from = state.current
    log.info("travel: %s -> Lobby", from)
    local function finish(ok, err)
        placeCrab(state.home)
        land()
        restoreProtection()
        lobbyprops.restore()
        looks.restore()
        sandbox(false)
        state.current = nil
        transitionOut(function()
            state.busy = false
            done(ok, err)
        end)
    end
    transitionIn("BACK TO THE LOBBY", function()
        swap(from, "Lobby", function(ok, err)
            if ok then return finish(true) end
            -- the lobby did not come back: try again, and keep the crab hovering (protected) until it does
            log.info("travel: %s - loading the lobby again", tostring(err))
            statics():LoadStreamLevel(game.controller(), FName("Lobby"), true, true, latentInfo())
            local tries = 0
            local function poll()
                if game.levelShown("Lobby") then return finish(true) end
                tries = tries + 1
                if tries > TIMEOUT_S then
                    -- the lobby never came back: give back the lobby's look and switch sandbox mode off now; the
                    -- trip stays marked (travel.current) so the sandbox's world-change reset still cleans up
                    transitionStop()
                    lobbyprops.restore()
                    looks.restore()
                    sandbox(false)
                    state.busy = false
                    return done(false, err)
                end
                later(1000, "travel", poll)
            end
            later(1000, "travel", poll)
        end)
    end)
end

return travel
