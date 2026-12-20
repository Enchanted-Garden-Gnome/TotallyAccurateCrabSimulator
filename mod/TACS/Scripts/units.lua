--[[
    The units you can place: the game's enemy types (from unitlist.lua), without the lobby's Target Dummy.
    id is the blueprint name without "BP_Enemy_", e.g. "Crab", "FireAnt", "EliteFireCrab".
--]]
local units = {}

units.categories = { "Easy", "Medium", "Hard", "Elite", "Boss" }
local ORDER = {}
for i, c in ipairs(units.categories) do ORDER[c] = i end

units.all = {}
for _, e in ipairs(require("unitlist")) do
    if e.id ~= "BP_Enemy_TargetDummy" then
        units.all[#units.all + 1] = { id = e.id:gsub("^BP_Enemy_", ""), name = e.name, category = e.category, path = e.path }
    end
end
table.sort(units.all, function(a, b)
    local ca, cb = ORDER[a.category] or 99, ORDER[b.category] or 99
    if ca ~= cb then return ca < cb end
    return a.name < b.name
end)

function units.byCategory(category)
    local list = {}
    for _, u in ipairs(units.all) do
        if u.category == category then list[#list + 1] = u end
    end
    return list
end

function units.find(id)
    for _, u in ipairs(units.all) do
        if u.id == id then return u end
    end
end

-- The unit's class (loads its blueprint the first time), or nil.
function units.class(unit)
    local short = unit.path:match("[^/]+$")
    local full = "/Game/" .. unit.path .. "." .. short .. "_C"
    local c = StaticFindObject(full)
    if not (c and c:IsValid()) then
        pcall(LoadAsset, "/Game/" .. unit.path)
        c = StaticFindObject(full)
    end
    if c and c:IsValid() then return c end
end

return units
