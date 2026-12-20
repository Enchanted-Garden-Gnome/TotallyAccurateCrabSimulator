--[[
    The units placed on the island, for both teams.

    While you build the armies, every placed unit is a statue: a SkeletalMeshActor with the unit's own mesh,
    materials and animation, and no AI. (Live enemies that cannot act are removed by the game about 12 s after
    spawning, so they cannot simply wait for the battle.) army.start() replaces the statues with real units
    at the same spots, on their teams, spawned with the native mod (the game's own spawn function, not
    counted toward any island).

    army.layout() is the armies as plain data (unit types and positions); army.spawnLayout() places it again
    (rematch, edit).
--]]
local units = require("units")
local game = require("game")
local buffs = require("buffs")
local marks = require("marks")
local strength = require("strength")
local army = {}

local TEAM = { red = 1, blue = 2 }
local placed = {} -- statues: { statue, label, team, id, buff, strength, at = {X,Y,Z ground}, yaw }
local live = {}   -- after army.start(): { object, address, team, id }
local looks = {}  -- per unit id: what a statue needs, read once from a live unit

local alive, statics, findByAddress = game.alive, game.statics, game.findUnit

local JUMPY = 9

-- Spawns a real unit on `team` with `buff` and strength `s` (strength.lua; nil keeps the level's stats). The
-- native part applies the strength's multipliers and the buff's effects as the game does; Jumpy's extra jump
-- and dash chances are added here, as the game adds them.
local function spawnLive(unit, at, yaw, team, buff, s)
    local class = units.class(unit)
    if not class then return nil, "could not load " .. unit.name end
    local address, err
    if s then
        local m = strength.multipliers(s)
        address, err = TACS_SpawnEnemy(class:GetAddress(), at.X, at.Y, at.Z, yaw or 0, team, buff or 0, m.health, m.movement, m.action, m.damage, strength.flags(s))
    else
        address, err = TACS_SpawnEnemy(class:GetAddress(), at.X, at.Y, at.Z, yaw or 0, team, buff or 0)
    end
    if not address or address == 0 then return nil, tostring(err) end
    local object = findByAddress(address)
    if not object then return nil, "spawned unit not found" end
    if buff and buff ~= 0 then
        if buff == JUMPY then
            object.AISettings.JumpProbability = object.AISettings.JumpProbability + 12.5
            object.AISettings.DashProbability = object.AISettings.DashProbability + 4
        end
        pcall(function() object:OnRep_EnemyBuff() end) -- shows the buff over its health bar
    end
    return object, address
end

-- How a unit type looks: read once from a unit spawned far below the map and removed straight away.
local function look(unit)
    if looks[unit.id] then return looks[unit.id] end
    local pawn = game.pawn():K2_GetActorLocation()
    local object, err = spawnLive(unit, { X = pawn.X, Y = pawn.Y, Z = pawn.Z - 20000 }, 0, 0)
    if not object then return nil, err end
    local mesh = object.Mesh
    local l = { mesh = mesh.SkeletalMesh, anim = mesh.AnimClass, materials = {} }
    for i = 0, mesh:GetNumMaterials() - 1 do
        local m = mesh:GetMaterial(i)
        -- the live unit's materials are per-unit copies that start dissolved (spawn effect); use their parents
        local parent = m and m:IsValid() and m.Parent
        l.materials[i] = parent and parent:IsValid() and parent or m
    end
    local off, rot, scale = mesh.RelativeLocation, mesh.RelativeRotation, mesh.RelativeScale3D
    local s = object:GetActorScale3D()
    l.offset = { X = off.X, Y = off.Y, Z = off.Z }
    l.rotation = { Pitch = rot.Pitch, Yaw = rot.Yaw, Roll = rot.Roll }
    l.scale = { X = scale.X * s.X, Y = scale.Y * s.Y, Z = scale.Z * s.Z }
    l.half = object.CapsuleComponent:GetScaledCapsuleHalfHeight()
    l.radius = object.CapsuleComponent:GetScaledCapsuleRadius()
    l.banned = {}
    -- (an enum array: read it with ForEach; indexing it from Lua reads past it and crashes the game)
    object.BannedEnemyBuffs:ForEach(function(_, element) l.banned[element:get()] = true end)
    object:K2_DestroyActor()
    looks[unit.id] = l
    return l
end

local function makeStatue(l, at, yaw)
    local tf = { Rotation = { X = 0, Y = 0, Z = 0, W = 1 }, Translation = { X = at.X, Y = at.Y, Z = at.Z }, Scale3D = { X = 1, Y = 1, Z = 1 } }
    local actor = statics():BeginDeferredActorSpawnFromClass(game.controller(), StaticFindObject("/Script/Engine.SkeletalMeshActor"), tf, 1, nil)
    statics():FinishSpawningActor(actor, tf)
    local comp = actor.SkeletalMeshComponent
    comp:SetSkeletalMesh(l.mesh, true)
    for i, m in pairs(l.materials) do comp:SetMaterial(i, m) end
    if l.anim and l.anim:IsValid() then
        comp.AnimClass = l.anim
        comp:SetAnimationMode(0) -- animation blueprint (SetAnimInstanceClass is not callable from UE4SS)
    end
    comp:SetRelativeScale3D(l.scale)
    comp:SetCollisionEnabled(0) -- statues never block clicks or each other
    -- the mesh is the statue's root, so its offset inside the unit becomes the statue's own placement
    actor:K2_SetActorLocationAndRotation(
        { X = at.X + l.offset.X, Y = at.Y + l.offset.Y, Z = at.Z + l.half + l.offset.Z },
        { Pitch = l.rotation.Pitch, Yaw = (yaw or 0) + l.rotation.Yaw, Roll = l.rotation.Roll }, false, {}, true)
    return actor
end

-- What floats over a statue: its buff's name and its strength's tag ("ANGERED · I14 NM"), or nil when it has
-- neither (no buff, default strength).
local function labelText(buff, s)
    local parts = {}
    if buff and buff ~= 0 then parts[#parts + 1] = buffs.name(buff):upper() end
    if not strength.isDefault(s) then parts[#parts + 1] = strength.tag(s) end
    if #parts == 0 then return nil end
    return table.concat(parts, " · ")
end

-- The label floating over a statue, turned toward the camera (which looks down at the island).
local function makeLabel(l, at, yaw, label)
    local tf = { Rotation = { X = 0, Y = 0, Z = 0, W = 1 }, Translation = { X = at.X, Y = at.Y, Z = at.Z }, Scale3D = { X = 1, Y = 1, Z = 1 } }
    local actor = statics():BeginDeferredActorSpawnFromClass(game.controller(), StaticFindObject("/Script/Engine.TextRenderActor"), tf, 1, nil)
    statics():FinishSpawningActor(actor, tf)
    local text = actor.TextRender
    text:K2_SetText(FText(label)) -- (SetText takes a string the Lua bridge cannot pass)
    text:SetTextRenderColor({ R = 255, G = 214, B = 90, A = 255 })
    text:SetWorldSize(90)
    text:SetHorizontalAlignment(1)
    actor:K2_SetActorLocationAndRotation({ X = at.X, Y = at.Y, Z = at.Z + l.half * 2 + 70 },
        { Pitch = 45, Yaw = yaw or 0, Roll = 0 }, false, {}, true)
    return actor
end

local function destroy(p)
    if alive(p.statue) then p.statue:K2_DestroyActor() end
    if alive(p.label) then p.label:K2_DestroyActor() end
    marks.remove(p.mark)
end

-- A live unit's team look: its ring and the tint (its materials are per-unit copies already; if one is not,
-- marks.tint makes one).
local function markLive(entry, at, radius)
    entry.mark = marks.add(entry.team, at, radius)
    local ok = pcall(function()
        local mesh = entry.object.Mesh
        local dynamic = true
        for i = 0, mesh:GetNumMaterials() - 1 do
            local m = mesh:GetMaterial(i)
            if not (m and m:IsValid() and m:GetClass():GetFName():ToString() == "MaterialInstanceDynamic") then dynamic = false end
        end
        marks.tint(mesh, entry.team, dynamic)
    end)
    if not ok then entry.tinted = false end
end

-- Places a unit of type unitId for team "red" or "blue" standing at `at` ({X, Y, Z} on the ground), facing
-- yaw, with a buff (buffs.lua value; 0 or nil = none) and a strength (strength.lua; nil = the default). A buff
-- the unit type can never have is dropped; then the second result is a note for the player ("Crab can't be
-- Shielded").
function army.place(team, unitId, at, yaw, buff, s)
    local unit = units.find(unitId)
    if not unit then return nil, "unknown unit " .. tostring(unitId) end
    if not TEAM[team] then return nil, "unknown team " .. tostring(team) end
    if not at then return nil, "no ground there" end
    local l, err = look(unit)
    if not l then return nil, err end
    local note
    buff = buff or 0
    if not buffs.allowed(l.banned, buff) then
        note = string.format("%s can't be %s", unit.name, buffs.name(buff))
        buff = 0
    end
    s = strength.normalize(s or strength.default())
    local entry = { statue = makeStatue(l, at, yaw), team = team, id = unitId, buff = buff, strength = s, at = { X = at.X, Y = at.Y, Z = at.Z }, yaw = yaw or 0 }
    local label = labelText(buff, s)
    if label then entry.label = makeLabel(l, at, yaw, label) end
    entry.mark = marks.add(team, entry.at, l.radius)
    marks.tint(entry.statue.SkeletalMeshComponent, team, false)
    placed[#placed + 1] = entry
    return entry, note
end

-- Removes the placed unit nearest to `at` within radius (default 150). Returns true if one was removed.
function army.removeNear(at, radius)
    radius = radius or 150
    local best, bestD
    for i, p in ipairs(placed) do
        local d = math.sqrt((p.at.X - at.X) ^ 2 + (p.at.Y - at.Y) ^ 2)
        if d <= radius and (not bestD or d < bestD) then best, bestD = i, d end
    end
    if not best then return false end
    destroy(table.remove(placed, best))
    return true
end

-- Removes the placed unit whose body the ray (from origin along direction, e.g. the mouse cursor's) passes
-- through, nearest to the camera; falls back to the unit nearest `ground` (the cursor's ground point) within
-- 150 units. Statues have no collision, so a click on a body reaches the ground behind it. Returns true if
-- one was removed.
function army.removeAt(origin, direction, ground)
    local best, bestAlong
    for i, p in ipairs(placed) do
        if alive(p.statue) then
            local o, e = {}, {}
            p.statue:GetActorBounds(false, o, e, false)
            local radius = math.max(e.X, e.Y, e.Z, 40)
            local vx, vy, vz = o.X - origin.X, o.Y - origin.Y, o.Z - origin.Z
            local along = vx * direction.X + vy * direction.Y + vz * direction.Z
            if along > 0 then
                local px, py, pz = vx - direction.X * along, vy - direction.Y * along, vz - direction.Z * along
                if math.sqrt(px * px + py * py + pz * pz) <= radius and (not bestAlong or along < bestAlong) then
                    best, bestAlong = i, along
                end
            end
        end
    end
    if best then
        destroy(table.remove(placed, best))
        return true
    end
    return ground ~= nil and army.removeNear(ground, 150)
end

-- How many units the team has: statues while building, living units during a battle.
function army.count(team)
    local n = 0
    if #live > 0 then
        for _, u in ipairs(live) do if u.team == team and alive(u.object) and not u.object.bIsEliminated then n = n + 1 end end
    else
        for _, p in ipairs(placed) do if p.team == team then n = n + 1 end end
    end
    return n
end

-- The armies as plain data: { red = { {id, buff, strength, x, y, z, yaw}, ... }, blue = { ... } } (z = ground).
function army.layout()
    local out = { red = {}, blue = {} }
    for _, p in ipairs(placed) do
        table.insert(out[p.team], { id = p.id, buff = p.buff, strength = p.strength, x = p.at.X, y = p.at.Y, z = p.at.Z, yaw = p.yaw })
    end
    return out
end

-- Places every unit of a layout as statues. Returns how many could not be placed.
function army.spawnLayout(layout)
    local failed = 0
    for _, team in ipairs({ "red", "blue" }) do
        for _, u in ipairs(layout[team] or {}) do
            if not army.place(team, u.id, { X = u.x, Y = u.y, Z = u.z }, u.yaw, u.buff, u.strength) then failed = failed + 1 end
        end
    end
    return failed
end

-- Replaces every statue with a real unit on its team. Returns the living units:
-- list of { object, address, team, id, start = {X,Y,Z} }.
function army.start()
    live = {}
    for _, p in ipairs(placed) do
        destroy(p)
        local object, address = spawnLive(units.find(p.id), p.at, p.yaw, TEAM[p.team], p.buff, p.strength)
        if object then
            -- the game drops spawned enemies from 250 units up; stand it on its spot instead
            local l = looks[p.id]
            object:K2_SetActorLocation({ X = p.at.X, Y = p.at.Y, Z = p.at.Z + (l and l.half or 0) + 2 }, false, {}, true)
            local entry = { object = object, address = address, team = p.team, id = p.id, buff = p.buff, strength = p.strength, start = p.at }
            markLive(entry, p.at, l and l.radius)
            live[#live + 1] = entry
        end
    end
    placed = {}
    return live
end

-- A Resurrecting unit's copy (the game only resurrects during a run, so the sandbox does it the same way):
-- a unit of the same type on the same team at `at`, with half health and no buff, listed under its
-- original's row (`buff`) and with its strength `s`. Returns the live entry, or nil and why.
function army.spawnCopy(team, id, buff, at, yaw, start, s)
    local object, address = spawnLive(units.find(id), at, yaw, TEAM[team], 0, s)
    if not object then return nil, address end
    local info = object.HC.HealthInfo
    info.CurrentMaxHealth = info.CurrentMaxHealth / 2
    info.CurrentHealth = info.CurrentMaxHealth
    pcall(function() object.HC:OnRep_HealthInfo() end)
    local entry = { object = object, address = address, team = team, id = id, buff = buff, strength = s, start = start, copy = true }
    local l = looks[id]
    markLive(entry, at, l and l.radius)
    live[#live + 1] = entry
    return entry
end

-- A unit another unit spawned during a battle (a death spawn, or a summon when `lesser`): tracked like a
-- live unit (team disc and tint; removed by army.clear). The native part already gave it the team and the
-- parent's strength. Returns the live entry.
function army.adopt(object, address, team, id, s, lesser)
    local l = object:K2_GetActorLocation()
    local at = { X = l.X, Y = l.Y, Z = l.Z }
    local entry = { object = object, address = address, team = team, id = id, buff = 0, strength = s, start = at, child = true, lesser = lesser }
    local look = looks[id]
    local ok, half = pcall(function() return object.CapsuleComponent:GetScaledCapsuleHalfHeight() end)
    entry.half = look and look.half or (ok and half) or 0
    markLive(entry, { X = at.X, Y = at.Y, Z = at.Z - entry.half }, look and look.radius)
    live[#live + 1] = entry
    return entry
end

-- Keeps each live unit's ring under its feet; a dead unit's ring goes away.
function army.followMarks()
    for _, u in ipairs(live) do
        if u.mark then
            if alive(u.object) and not u.object.bIsEliminated then
                local l = u.object:K2_GetActorLocation()
                local half = u.half or (looks[u.id] and looks[u.id].half) or 0
                marks.move(u.mark, { X = l.X, Y = l.Y, Z = l.Z - half })
            else
                marks.remove(u.mark)
                u.mark = nil
            end
        end
    end
end

-- Placed statues (while building) or living units (after army.start).
function army.units()
    if #live > 0 then return live end
    return placed
end

-- Removes every statue and unit (also units spawned by units that the battle has not taken in yet), and every
-- team.
function army.clear()
    for _, p in ipairs(placed) do destroy(p) end
    for _, u in ipairs(live) do if alive(u.object) then u.object:K2_DestroyActor() end end
    if package.loaded.hazards then pcall(package.loaded.hazards.stop) end -- (rain and ground left behind)
    local battle = package.loaded.battle -- (Homing Barrels left behind; battle.lua finds them)
    if battle and battle.homingBarrels then for _, b in ipairs(battle.homingBarrels()) do b:K2_DestroyActor() end end
    if type(TACS_TakeChildren) == "function" then
        local list = { TACS_TakeChildren() }
        for i = 1, #list, 3 do
            local o = findByAddress(list[i])
            if alive(o) then o:K2_DestroyActor() end
        end
    end
    placed, live = {}, {}
    marks.clear()
    if type(TACS_ClearTeams) == "function" then TACS_ClearTeams() end
end

return army
