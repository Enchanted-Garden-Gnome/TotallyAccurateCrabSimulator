--[[
    The game's enemy buffs (ECrabEnemyBuff, at most one per enemy; see the wiki's Enemy Buffs page).
    A unit type may never get some of them (its BannedEnemyBuffs list, read by army.lua from a live unit).
--]]
local buffs = {}

local LIST = {
    { value = 0, name = "None" },
    { value = 1, name = "Shielded" },
    { value = 2, name = "Armored" },
    { value = 3, name = "Healthy" },
    { value = 4, name = "Regenerating" },
    { value = 5, name = "Resurrecting" },
    { value = 6, name = "Angered" },
    { value = 7, name = "Frenzied" },
    { value = 8, name = "Speedy" },
    { value = 9, name = "Jumpy" },
}
local NAMES = {}
for _, b in ipairs(LIST) do NAMES[b.value] = b.name end

function buffs.list() return LIST end
function buffs.name(value) return NAMES[value or 0] or "None" end

-- banned: a set { [value] = true } of the unit type's banned buffs (nil = none known).
function buffs.allowed(banned, value)
    if not value or value == 0 then return true end
    return not (banned and banned[value])
end

return buffs
