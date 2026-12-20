--[[
    The lobby's things that do not go away with the lobby. Most of the lobby is its own streamed level and is
    unloaded on the way to an island, but two things live in the persistent world and would be seen from the
    island: the New Run portal (BP_Portal_NewRun, a CrabPortal) and the win crowns (BP_PhysicsActor_Crown,
    physics props the game drops into the lobby one a second, one per win, for a while after the lobby loads;
    with the lobby's floor gone they fall past the island).
    lobbyprops.stash() hides them, turns off their collision and freezes the crowns where they are; until
    lobbyprops.restore() it also does that to crowns the game drops meanwhile. restore() gives everything
    back (the crowns fall to the lobby's floor again).
--]]
local log = require("log")
local lobbyprops = {}

local PERSISTENT = "/Game/Island/Persistent.Persistent:PersistentLevel."
local WATCH_MS = 200

local stashed = {} -- [actor full name] = { actor, crown }
local active = false
local serial = 0

local function persistent(actor) return actor:IsValid() and actor:GetFullName():find(PERSISTENT, 1, true) ~= nil end

local function stashOne(actor, crown)
    local name = actor:GetFullName()
    if stashed[name] then return end
    local ok, err = pcall(function()
        if crown then actor.Mesh:SetSimulatePhysics(false) end
        actor:SetActorHiddenInGame(true)
        actor:SetActorEnableCollision(false)
    end)
    if not ok then log.info("lobby prop %s could not be hidden: %s", name, tostring(err)) return end
    stashed[name] = { actor = actor, crown = crown }
end

local function sweep()
    for _, p in ipairs(FindAllOf("CrabPortal") or {}) do
        if persistent(p) then stashOne(p, false) end
    end
    for _, c in ipairs(FindAllOf("BP_PhysicsActor_Crown_C") or {}) do
        if persistent(c) and c:HasAuthority() then stashOne(c, true) end
    end
end

function lobbyprops.stash()
    serial = serial + 1
    local id = serial
    active = true
    sweep()
    local function watch()
        if not active or id ~= serial then return end
        sweep()
        ExecuteInGameThreadWithDelay(WATCH_MS, log.guarded("lobbyprops", watch))
    end
    ExecuteInGameThreadWithDelay(WATCH_MS, log.guarded("lobbyprops", watch))
end

function lobbyprops.restore()
    serial = serial + 1
    active = false
    for _, s in pairs(stashed) do
        pcall(function()
            if s.actor:IsValid() and s.actor:HasAuthority() then
                s.actor:SetActorHiddenInGame(false)
                s.actor:SetActorEnableCollision(true)
                if s.crown then s.actor.Mesh:SetSimulatePhysics(true) end
            end
        end)
    end
    stashed = {}
end

return lobbyprops
