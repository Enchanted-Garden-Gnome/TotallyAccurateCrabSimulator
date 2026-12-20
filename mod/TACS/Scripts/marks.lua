--[[
    Team marks: a translucent disc of the team's colour on the ground under each unit, wider than the unit so
    the colour shows around it (the engine's cylinder with its unlit translucent debug material), and a subtle
    wash of team colour over the unit itself (each material's "Tint", blended about 18 % toward
    the team colour on a per-unit copy, so the game's assets are untouched). The marks follow live units.
--]]
local game = require("game")
local marks = {}

local COLORS = {
    red = { R = 0.95, G = 0.08, B = 0.08, A = 0.6 },
    blue = { R = 0.1, G = 0.35, B = 1, A = 0.6 },
}
local WASH = 0.18
local PATHS = {
    cylinder = "/Engine/BasicShapes/Cylinder.Cylinder",
    flat = "/Engine/EngineDebugMaterials/M_SimpleUnlitTranslucent.M_SimpleUnlitTranslucent",
}
local assets = {}
local all = {} -- every mark made, for count() and clear()

local statics, alive = game.statics, game.alive

local function asset(key)
    local a = assets[key]
    if a and a:IsValid() then return a end
    a = StaticFindObject(PATHS[key])
    if not (a and a:IsValid()) then a = LoadAsset(PATHS[key]) end
    assets[key] = a
    return a
end

local function piece(mesh, material, at, scale, color)
    local tf = { Rotation = { X = 0, Y = 0, Z = 0, W = 1 }, Translation = at, Scale3D = scale }
    local actor = statics():BeginDeferredActorSpawnFromClass(game.controller(), StaticFindObject("/Script/Engine.StaticMeshActor"), tf, 1, nil)
    statics():FinishSpawningActor(actor, tf)
    local comp = actor.StaticMeshComponent
    comp:SetMobility(2) -- movable
    comp:SetStaticMesh(mesh)
    comp:SetCollisionEnabled(0)
    comp:SetCastShadow(false)
    local mid = comp:CreateDynamicMaterialInstance(0, material, FName("TACSMark"))
    if color then mid:SetVectorParameterValue(FName("Color"), color) end
    actor:SetActorScale3D(scale)
    return actor
end

-- A mark for `team` ("red"/"blue") on the ground at `at` ({X,Y,Z}) for a unit of about `radius` units.
-- Returns { disc, team, color, radius }.
function marks.add(team, at, radius)
    local color = COLORS[team]
    if not color or not at then return nil end
    local r = math.max(radius or 50, 35) * 2.1
    local mark = {
        disc = piece(asset("cylinder"), asset("flat"), { X = at.X, Y = at.Y, Z = at.Z + 2 }, { X = r / 50, Y = r / 50, Z = 0.04 }, color),
        team = team, color = color, radius = r,
    }
    all[#all + 1] = mark
    return mark
end

-- Moves a mark to new ground `at`.
function marks.move(mark, at)
    if not mark then return end
    if alive(mark.disc) then mark.disc:K2_SetActorLocation({ X = at.X, Y = at.Y, Z = at.Z + 2 }, false, {}, true) end
end

function marks.remove(mark)
    if not mark then return end
    if alive(mark.disc) then mark.disc:K2_DestroyActor() end
end

function marks.clear()
    for _, m in ipairs(all) do marks.remove(m) end
    all = {}
end

-- How many mark actors are still in the world.
function marks.count()
    local n = 0
    for _, m in ipairs(all) do
        if alive(m.disc) then n = n + 1 end
    end
    return n
end

-- Washes a skeletal mesh component's materials slightly toward the team colour. `dynamic` = its materials are
-- already per-unit copies (a live unit's); otherwise per-unit copies are made from the current materials.
function marks.tint(component, team, dynamic)
    local color = COLORS[team]
    if not color or not component then return end
    for i = 0, component:GetNumMaterials() - 1 do
        local m = component:GetMaterial(i)
        if m and m:IsValid() then
            local mid = m
            if not dynamic then mid = component:CreateDynamicMaterialInstance(i, m, FName("TACSTint" .. i)) end
            if mid and mid:IsValid() then
                local t = mid:K2_GetVectorParameterValue(FName("Tint"))
                mid:SetVectorParameterValue(FName("Tint"), {
                    R = t.R + (color.R - t.R) * WASH, G = t.G + (color.G - t.G) * WASH,
                    B = t.B + (color.B - t.B) * WASH, A = t.A,
                })
            end
        end
    end
end

return marks
