--[[
    The arena challenge modifiers in a battle: Barrel Rain, Landmine Rain, Meteor Shower, Freezing Ground and
    Burning Ground. In a run the game drops the rain near the players every 0.5 s and lays the ground when an
    island starts; in a battle there is no run and the player is far away, so the sandbox does both itself with
    the game's own spawn functions (TACS_SpawnHazard), aimed at the armies:

      - each active rain drops one of its hazards every 0.5 s of battle time somewhere over the armies' area (the
        box around
        every unit's start, plus a margin);
      - each active ground modifier lays 10 patches in that area when the battle starts.

    Their strength follows the battle's: rain and meteors use the mean damage multiplier of every unit (at its
    strength), ground patches the game's 1 + 0.25 x island with the mean island. They belong to the player's crab
    (high above the island during a battle): the game only lets a hazard hurt its owner's enemies, and both
    armies are the crab's enemies, so they hurt units of both teams and never the crab. Everything they leave
    is removed when the battle ends.
]]
local log = require("log")
local strength = require("strength")
local game = require("game")

local hazards = {}

local RAIN_MS = 500       -- the game's rain timer
local GROUND_PATCHES = 10 -- per ground modifier, as the game lays them
local MARGIN = 500        -- around the armies' starting area
local RAIN = { [21] = true, [22] = true, [23] = true }
local GROUND = { [24] = true, [25] = true }
-- the spawnables asset's field for each hazard's class (ECrabChallengeModifier -> UCrabSpawnablesDA field)
local CLASS_FIELD = { [21] = "BarrelRainBarrel", [22] = "LandmineRainLandmine", [23] = "MeteorShowerStrike",
    [24] = "FreezingGroundDamageArea", [25] = "BurningGroundDamageArea" }

local current = nil -- the running battle's hazards: { serial, rains, box, z, damage }
local serial = 0
local spawned = {}  -- every hazard actor that appeared while a battle had hazards
local appeared = 0 -- (TEST ONLY count: hazards that appeared since the battle started)
local watched = {}  -- class path -> true (UE4SS tells us about every new actor of the class)

local function pathOf(cls)
    return cls:GetFullName():match("^%S+%s+(.+)$") -- ("BlueprintGeneratedClass /Game/...")
end

local function watchClass(cls, counts)
    local path = pathOf(cls)
    if not path or watched[path] then return path end
    watched[path] = true
    pcall(NotifyOnNewObject, path, function(actor)
        if current then
            spawned[#spawned + 1] = actor
            if counts then appeared = appeared + 1 end
        end
    end)
    return path
end

local function watch(kinds)
    local lm = FindFirstOf("CrabLM")
    local asset = lm and lm:IsValid() and lm.SpawnablesDA
    if not asset or not asset:IsValid() then return end
    for _, kind in ipairs(kinds) do
        -- only the arena modifiers have a hazard class (indexing a game object with nil, for any other modifier,
        -- is an error inside UE4SS that pcall cannot catch: it crashed the game)
        local field = CLASS_FIELD[kind]
        local ok, cls = false, nil
        if field then ok, cls = pcall(function() return asset[field] end) end
        if ok and cls and cls:IsValid() then
            local path = watchClass(cls, true)
            -- (what it leaves behind, such as a meteor's burning rock, is removed at the end too)
            local defaults = path and StaticFindObject((path:gsub("%.([^.]+)$", ".Default__%1")))
            local left = defaults and defaults:IsValid() and select(2, pcall(function() return
            defaults.DamageAreaToSpawn end))
            if left and type(left) == "userdata" and left:IsValid() then watchClass(left, false) end
        end
    end
end

local function randomSpot(h)
    local b = h.box
    return b.minX + math.random() * (b.maxX - b.minX), b.minY + math.random() * (b.maxY - b.minY), h.z
end

local function spawn(h, kind, damage)
    local x, y, z = randomSpot(h)
    local ok, why = TACS_SpawnHazard(kind, x, y, z, damage, h.owner)
    if not ok and not h.failed then
        h.failed = true
        log.info("hazard %d could not be spawned: %s", kind, tostring(why))
    end
end

-- The rain runs on battle time (the game's clock), so it keeps pace with the battle speed and holds while the
-- battle is paused: it looks often and drops whenever 0.5 s of battle time has passed.
local POLL_MS = 50
local gameTime = game.time
local function rain(id)
    local h = current
    if not h or h.serial ~= id then return end
    local t = gameTime()
    h.nextDrop = h.nextDrop or t + RAIN_MS / 1000
    if t >= h.nextDrop then
        h.nextDrop = h.nextDrop + RAIN_MS / 1000
        if h.nextDrop < t then h.nextDrop = t + RAIN_MS / 1000 end -- (never a burst of catch-up drops)
        for _, kind in ipairs(h.rains) do spawn(h, kind, h.damage) end
    end
    ExecuteInGameThreadWithDelay(POLL_MS, log.guarded("hazards", function() rain(id) end))
end

-- Starts the arena modifiers `kinds` (ECrabChallengeModifier ids; others are ignored) for a battle with these
-- units ({ start = {X, Y, Z}, strength }).
function hazards.start(kinds, units)
    hazards.stop()
    local rains, grounds = {}, {}
    for _, kind in ipairs(kinds or {}) do
        if RAIN[kind] then rains[#rains + 1] = kind elseif GROUND[kind] then grounds[#grounds + 1] = kind end
    end
    if (#rains == 0 and #grounds == 0) or #units == 0 or type(TACS_SpawnHazard) ~= "function" then return end

    local box = { minX = math.huge, maxX = -math.huge, minY = math.huge, maxY = -math.huge }
    local z, damage, island = 0, 0, 0
    for _, u in ipairs(units) do
        box.minX, box.maxX = math.min(box.minX, u.start.X), math.max(box.maxX, u.start.X)
        box.minY, box.maxY = math.min(box.minY, u.start.Y), math.max(box.maxY, u.start.Y)
        z = z + u.start.Z
        local s = strength.normalize(u.strength or strength.default())
        damage = damage + strength.multipliers(s).damage
        island = island + s.island
    end
    box.minX, box.maxX, box.minY, box.maxY = box.minX - MARGIN, box.maxX + MARGIN, box.minY - MARGIN, box.maxY +
    MARGIN
    serial = serial + 1
    local pawn = game.pawn()
    current = { serial = serial, rains = rains, box = box, z = z / #units, damage = damage / #units,
        owner = pawn and pawn:IsValid() and pawn:GetAddress() or nil }
    appeared = 0
    watch(kinds)

    local groundDamage = 1 + 0.25 * (island / #units)
    for _, kind in ipairs(grounds) do
        for _ = 1, GROUND_PATCHES do spawn(current, kind, groundDamage) end
    end
    log.info("hazards: %d rain(s), %d ground(s), damage x%.2f, ground x%.2f, owner %s", #rains, #grounds,
    current.damage, groundDamage,
        tostring(current.owner))
    if #rains > 0 then
        local id = serial
        rain(id)
    end
end

-- Stops the rain and removes every hazard the battle left (barrels, landmines, meteors, ground).
function hazards.stop()
    current = nil
    local n = 0
    for _, actor in ipairs(spawned) do
        if actor:IsValid() and not actor:GetFullName():find("Default__", 1, true) then
            pcall(function() actor:K2_DestroyActor() end)
            n = n + 1
        end
    end
    spawned = {}
    if n > 0 then log.info("hazards: removed %d", n) end
end

-- TEST ONLY: how many hazards appeared since the last battle with hazards started.
function hazards.appeared() return appeared end

-- TEST ONLY: the hazard actors of the running battle that are still there.
function hazards.alive()
    local out = {}
    for _, actor in ipairs(spawned) do
        if actor:IsValid() and not actor:GetFullName():find("Default__", 1, true) then out[#out + 1] = actor end
    end
    return out
end

return hazards
