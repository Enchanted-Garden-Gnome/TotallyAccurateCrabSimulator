--[[
    The challenge modifiers a battle can have (the Rules panel's switches): 17 of the game's (ECrabChallengeModifier
    numbers in `id`; what each does: the wiki's Challenge Modifiers page) and the sandbox's own HEAVY (every unit
    moves 25 % slower and falls 15 % faster; the game's Heavy Crab only slows the player). Each switch is saved in
    settings.txt as mod<Name>=0/1. A battle applies the ones that are on (battle.lua); where the game reads them:
    docs/findings/challenge-modifiers.md.
--]]
local settings = require("settings")
local modifiers = {}

modifiers.list = {
    { key = "modThickSkin", name = "THICK SKIN", id = 11 },
    { key = "modIcy", name = "ICY ENEMIES", id = 15 },
    { key = "modFiery", name = "FIERY ENEMIES", id = 16 },
    { key = "modPoisonous", name = "POISONOUS ENEMIES", id = 17 },
    { key = "modOneHit", name = "ONE HIT", id = 1 },
    { key = "modShrapnel", name = "SHRAPNEL", id = 4 },
    { key = "modHomingThorns", name = "HOMING THORNS", id = 5 },
    { key = "modHomingBarrels", name = "HOMING BARRELS", id = 6 },
    { key = "modElementalExplosions", name = "ELEMENTAL EXPLOSIONS", id = 7 },
    { key = "modEnergyRings", name = "ENERGY RINGS", id = 8 },
    { key = "modSpikeStrikes", name = "SPIKE STRIKES", id = 9 },
    { key = "modMirrored", name = "MIRRORED PROJECTILES", id = 3 },
    { key = "modMeteorShower", name = "METEOR SHOWER", id = 23, arena = true },
    { key = "modBarrelRain", name = "BARREL RAIN", id = 21, arena = true },
    { key = "modLandmineRain", name = "LANDMINE RAIN", id = 22, arena = true },
    { key = "modFreezingGround", name = "FREEZING GROUND", id = 24, arena = true },
    { key = "modBurningGround", name = "BURNING GROUND", id = 25, arena = true },
    { key = "modHeavy", name = "HEAVY" }, -- (the sandbox's own; no game id)
}

for _, m in ipairs(modifiers.list) do settings.define(m.key, { default = 0, min = 0, max = 1, whole = true }) end

function modifiers.isOn(m) return settings.get(m.key) == 1 end
function modifiers.set(m, on) settings.set(m.key, on and 1 or 0) end

-- The switches that are on, in list order.
function modifiers.active()
    local out = {}
    for _, m in ipairs(modifiers.list) do if modifiers.isOn(m) then out[#out + 1] = m end end
    return out
end

-- The game's numbers of these (HEAVY has none).
function modifiers.gameIds(list)
    local ids = {}
    for _, m in ipairs(list) do if m.id then ids[#ids + 1] = m.id end end
    return ids
end

function modifiers.has(list, key)
    for _, m in ipairs(list) do if m.key == key then return true end end
    return false
end

return modifiers
