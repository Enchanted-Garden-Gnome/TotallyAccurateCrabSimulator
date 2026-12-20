--[[
    Unit strength: how strong a sandbox unit is, as "the same enemy on island N of a real run", optionally with
    the three difficulty modifiers that change enemy stats (Nightmare, Ultra Chaos, Impossible Mode I).
    A strength is { island = integer >= 1, nightmare = bool, ultraChaos = bool, impossible = bool }.

    strength.multipliers(s) gives the game's four enemy multipliers for it (health, movement speed, action
    speed, damage), as the game computes them for a normal island in a solo run (0x140cd0130 and 0x140cdc7e0;
    the formulas are written out in docs/findings/strength.md). The native part applies them when it spawns
    the unit.
--]]
local strength = {}

function strength.default() return { island = 1, nightmare = false, ultraChaos = false, impossible = false } end

-- A valid strength from anything: island a whole number >= 1, switches true/false.
function strength.normalize(s)
    s = s or {}
    local island = tonumber(s.island)
    if not island or island ~= island or island < 1 then island = 1 end
    if island == math.huge then island = 1 end
    island = math.floor(island)
    return { island = island, nightmare = s.nightmare == true, ultraChaos = s.ultraChaos == true, impossible = s.impossible == true }
end

-- Completed loops: the game computes floor((I - 1) * 0.0357143) in single precision; 1/28 is the same for
-- every island the menu can reach in practice.
local function loops(i) return math.floor((i - 1) / 28) end

function strength.multipliers(s)
    s = strength.normalize(s)
    local i, L = s.island, loops(s.island)
    local k = math.floor(i / 7)
    local looping = i > 28

    -- health (0x140cd0130)
    local A, E, B = 1.3, 1.33 + 0.1 * L, 0.5
    if s.nightmare then A, E, B = 2.6, 1.5 + 0.225 * L, 0.65 end
    if s.impossible then
        E = E * 1.4
        if looping then B = B * 1.4 end
    end
    local P = L >= 2 and E * 1.25 or E
    A = A + 1.1 * k ^ P
    local third = (i - 1) // 7
    if third == 0 then A = A * 0.66 elseif third == 1 then A = A * 0.75 elseif third == 2 then A = A * 0.9 end
    if i ~= 7 then A = A * (1 + k * B) end
    A = A * (1 + 0.5 * L)
    A = A * 1.45 -- (solo: the player factor is 1)

    -- movement, action, damage (0x140cdc7e0)
    local c15, c9, c10, c7, c8 = 0.25, 0.75, 0.5, 1.1, 0.75
    if s.nightmare then c10, c8, c7 = 1.0, 1.75, 1.25 + 0.1 * L end
    if s.ultraChaos then c9, c10 = 2.0, c10 + 0.25 end
    if s.impossible and looping then c15, c9, c7, c8 = 0.5, c9 + 0.25, c7 + 0.1, c8 + 0.25 end
    local m = L >= 2 and 1.1 or 1
    return {
        health = A,
        movement = (1 + L * c15) * c10,
        action = c9,
        damage = 0.75 * (0.225 * i ^ (c7 * m) + c8),
    }
end

local function mods(s)
    local list = {}
    if s.nightmare then list[#list + 1] = { "NM", "NIGHTMARE" } end
    if s.ultraChaos then list[#list + 1] = { "UC", "ULTRA CHAOS" } end
    if s.impossible then list[#list + 1] = { "IM", "IMPOSSIBLE I" } end
    return list
end

-- Short form for labels over units: "I14", "I14 NM UC".
function strength.tag(s)
    s = strength.normalize(s)
    local out = "I" .. s.island
    for _, m in ipairs(mods(s)) do out = out .. " " .. m[1] end
    return out
end

-- Long form for buttons and results: "ISLAND 14 · NIGHTMARE".
function strength.name(s)
    s = strength.normalize(s)
    local out = "ISLAND " .. s.island
    for _, m in ipairs(mods(s)) do out = out .. " · " .. m[2] end
    return out
end

-- A stable key (result rows).
function strength.key(s)
    s = strength.normalize(s)
    return string.format("%d:%d%d%d", s.island, s.nightmare and 1 or 0, s.ultraChaos and 1 or 0, s.impossible and 1 or 0)
end

-- The flags the native spawn takes besides the four numbers: bit 0 Ultra Chaos (the first attack's wait),
-- bit 1 looping, island 29 or later (elites and bosses start out taking half damage).
function strength.flags(s)
    s = strength.normalize(s)
    return (s.ultraChaos and 1 or 0) | (s.island > 28 and 2 or 0)
end

function strength.isDefault(s) return strength.key(s) == strength.key(strength.default()) end

return strength
