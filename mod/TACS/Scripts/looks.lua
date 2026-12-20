--[[
    The island's look: the game's lighting presets (sky, sun, sky light, fog and sea) on the level manager,
    ACrabLM.LightingPresets. Each belongs to a biome. Setting LightingPresetIndex and calling its OnRep applies
    one, and applying the old index again restores the old look exactly (docs/findings/sandbox-building.md).
--]]
local log = require("log")
local looks = {}

-- Readable names, in the game's preset order (build 2470).
local NAMES = {
    [0] = "Tropical sunny", "Tropical sunset", "Tropical night",
    "Arctic sunset", "Arctic night", "Arctic overcast",
    "Desert sunny", "Desert night",
    "Volcanic overcast", "Volcanic night", "Volcanic dusk",
}
-- Each biome's default look: its first (most common) preset.
local DEFAULT = { Tropical = 0, Arctic = 3, Desert = 6, Volcanic = 8 }

local remembered -- the lobby's index, while away from it

local function manager()
    local lm = FindFirstOf("CrabLM")
    if lm and lm:IsValid() then return lm end
end

-- { {index, name, biome}, ... } for every preset the game has.
function looks.list()
    local lm, out = manager(), {}
    if not lm then return out end
    local presets = lm.LightingPresets
    for i = 1, #presets do
        local b = presets[i].BiomeDA
        local biome = b and b:IsValid() and b:GetFName():ToString():gsub("^DA_Biome_", "") or "?"
        out[#out + 1] = { index = i - 1, name = NAMES[i - 1] or ("Look " .. i), biome = biome }
    end
    return out
end

function looks.name(index) return NAMES[index] or ("Look " .. tostring(index)) end

-- Is this a look the game has (a whole number among its presets; without a level, among the known names)?
function looks.valid(index)
    if type(index) ~= "number" or index ~= math.floor(index) or index < 0 then return false end
    local lm = manager()
    if lm then return index < #lm.LightingPresets end
    return NAMES[index] ~= nil
end

function looks.current()
    local lm = manager()
    return lm and lm.LightingPresetIndex or 0
end

function looks.apply(index)
    local lm = manager()
    if not lm or not looks.valid(index) then return false end
    lm.LightingPresetIndex = index
    lm:OnRep_LightingPresetIndex()
    return true
end

-- The default look of an island ("Volcanic_Arena_B" -> Volcanic's); islands of no biome keep the current look.
function looks.default(short)
    local biome = short and short:match("^(%a+)_")
    local index = biome and DEFAULT[biome]
    if index == nil then return looks.current() end
    return index
end

-- Remembers the lobby's look (once per trip) so restore() can put it back.
function looks.remember()
    if remembered == nil then remembered = looks.current() end
end

function looks.restore()
    if remembered ~= nil then
        log.info("look: back to %s", looks.name(remembered))
        looks.apply(remembered)
        remembered = nil
    end
end

return looks
