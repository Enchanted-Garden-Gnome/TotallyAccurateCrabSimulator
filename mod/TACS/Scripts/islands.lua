--[[
    Every island map the sandbox offers. "short" is the map's streaming-level name (what travel.lua loads);
    the maps live in /Game/Island/<Biome>/<Kind>/ (see docs/findings/islands.md).
--]]
local islands = {}

local MAPS = {
    -- Tropical_Parkour_A exists as a file but is not a registered island level (the game never uses it).
    Tropical = { Arena = "ABCDEFGHIJKL", Horde = "ABC", Elite = "A" },
    Arctic = { Arena = "ABCDEFGHIJK", Horde = "AB", Elite = "A" },
    Desert = { Arena = "ABCDEFGHIJKLMNO", Horde = "A" },
    Volcanic = { Arena = "ABCDEFGHIJKL", Horde = "AB" },
}
local KINDS = { "Arena", "Horde", "Elite" }

islands.all = {}
for _, biome in ipairs({ "Tropical", "Arctic", "Desert", "Volcanic" }) do
    for _, kind in ipairs(KINDS) do
        local letters = MAPS[biome][kind] or ""
        for i = 1, #letters do
            local letter = letters:sub(i, i)
            islands.all[#islands.all + 1] = {
                short = biome .. "_" .. kind .. "_" .. letter, biome = biome, kind = kind, letter = letter,
                name = kind .. " " .. letter,
            }
        end
    end
end
for _, special in ipairs({ { "CrabIsland", "Crab Island" }, { "Arcade", "Arcade" }, { "Holdout", "Holdout" } }) do
    islands.all[#islands.all + 1] = { short = special[1], biome = "Special", kind = special[1], letter = "", name = special[2] }
end

function islands.byBiome(biome)
    local list = {}
    for _, island in ipairs(islands.all) do
        if island.biome == biome then list[#list + 1] = island end
    end
    return list
end

-- "Tropical Arena E"; a special island by its own name ("Crab Island").
function islands.title(island)
    return island.biome == "Special" and island.name or (island.biome .. " " .. island.name)
end

function islands.find(short)
    for _, island in ipairs(islands.all) do
        if island.short == short then return island end
    end
end

return islands
