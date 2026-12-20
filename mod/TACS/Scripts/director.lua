--[[
    The cinematic camera's director: it films a running battle like a broadcast, cutting between shots.

    Shots (each a few seconds; the director never shows the same kind twice in a row):
      WIDE      orbits the whole fight from high up, far enough out to see every unit
      OVERHEAD  looks straight down on the fight, turning slowly
      FLYOVER   flies across the battlefield in a straight line, looking at the fight
      GROUND    a low wide shot from the edge of the fight, slowly pushing in
      CHASE     rides behind a unit as it moves, a little shaky, like a handheld camera
      CLOSE-UP  a low angle on the strongest unit (most kills, or an elite or boss), circling it
      DUEL      frames the two closest enemies side-on
      KILL CAM  when a notable unit dies (an elite or boss, a unit with 2+ kills, or one killed by a unit with
                3+ kills): circles the spot in slow motion
    Between wide shots it sometimes blends smoothly; otherwise it cuts. Each shot has its own lens (field of
    view). The camera never goes into the ground or behind a rock: it is pulled in toward what it films.
    Black letterbox bars frame the picture while the director runs.

    director.start() / director.stop(); director.next() skips to another shot; director.onDeath(death) is
    told of every death (see battle.onKill); director.shot() is the current shot's name.
--]]
local log = require("log")
local game = require("game")
local ui = require("ui")
local camera = require("camera")
local battle = require("battle")
local units = require("units")
local director = {}

local KINDS = {
    wide = { name = "WIDE", weight = 2, duration = 7, wideShot = true },
    overhead = { name = "OVERHEAD", weight = 1, duration = 5, wideShot = true },
    flyover = { name = "FLYOVER", weight = 1.5, duration = 6, wideShot = true },
    ground = { name = "GROUND", weight = 1.5, duration = 6, wideShot = true },
    chase = { name = "CHASE", weight = 2.5, duration = 6 },
    closeup = { name = "CLOSE-UP", weight = 2, duration = 5 },
    duel = { name = "DUEL", weight = 2.5, duration = 5 },
    killcam = { name = "KILL CAM", weight = 0, duration = 2.8 },
}
local ORDER = { "wide", "overhead", "flyover", "ground", "chase", "closeup", "duel" }
local BLEND = 1.4            -- seconds a blend takes
local KILLCAM_GAP = 6        -- at least this many seconds between kill cams
local SLOW = { factor = 0.3, seconds = 2.2 }
local DUEL_RANGE = 2500      -- the two units are at most this far apart
local CLEARANCE = 80         -- the camera stays this far above the ground
local LETTERBOX = 96         -- bar height (layout units)

local state = nil -- { shot, t, last, cam = {loc, focus}, blend, lastKillcam, clock, bars }
local kismet = game.kismet
local NONE = { R = 0, G = 0, B = 0, A = 0 }

local valid = game.valid
local function v(x, y, z) return { X = x, Y = y, Z = z } end
local function add(a, b, k) k = k or 1 return v(a.X + b.X * k, a.Y + b.Y * k, a.Z + b.Z * k) end
local function sub(a, b) return v(a.X - b.X, a.Y - b.Y, a.Z - b.Z) end
local function len(a) return math.sqrt(a.X * a.X + a.Y * a.Y + a.Z * a.Z) end
local function lerp(a, b, k) return v(a.X + (b.X - a.X) * k, a.Y + (b.Y - a.Y) * k, a.Z + (b.Z - a.Z) * k) end
local function flat(deg, r) local a = math.rad(deg) return v(math.cos(a) * r, math.sin(a) * r, 0) end
local function rnd(a, b) return a + math.random() * (b - a) end
local function ease(k) return k * k * (3 - 2 * k) end

local function lookAt(from, to)
    local d = sub(to, from)
    return { Pitch = math.deg(math.atan(d.Z, math.sqrt(d.X * d.X + d.Y * d.Y))), Yaw = math.deg(math.atan(d.Y, d.X)), Roll = 0 }
end

-- A unit's real size: { radius, half height } of its body as drawn (the mesh's bounds). Capsules say little:
-- an Elite Fire Crab's capsule is 150 wide, its body about 1200. Measured once per unit type.
local sizes = {}
local function size(o)
    local key = o:GetClass():GetFName():ToString()
    local s = sizes[key]
    if not s then
        local ok, r, h = pcall(function()
            local origin, extent, sphere = {}, {}, {}
            kismet():GetComponentBounds(o.Mesh, origin, extent, sphere)
            return math.max(extent.X, extent.Y), extent.Z -- (its reach, legs included)
        end)
        if not ok or not r or r <= 0 then
            ok, r, h = pcall(function()
                local c = o.CapsuleComponent
                return c:GetScaledCapsuleRadius(), c:GetScaledCapsuleHalfHeight()
            end)
            if not ok or not r then r, h = 100, 80 end
        end
        s = { r = r, h = h or r }
        sizes[key] = s
    end
    return s.r, s.h
end

local function category(u)
    local unit = units.find(u.id)
    return unit and unit.category or ""
end

-- The fight now: living units with their positions, their middle and how far they spread.
local function fight()
    local list, sx, sy, sz = {}, 0, 0, 0
    for _, u in ipairs(battle.units()) do
        if u.alive and valid(u.object) then
            local l = u.object:K2_GetActorLocation()
            list[#list + 1] = { u = u, at = v(l.X, l.Y, l.Z) }
            sx, sy, sz = sx + l.X, sy + l.Y, sz + l.Z
        end
    end
    if #list == 0 then return nil end
    local c = v(sx / #list, sy / #list, sz / #list)
    -- how far the fight reaches from its middle, bodies included
    local spread = 0
    for _, e in ipairs(list) do spread = math.max(spread, math.sqrt((e.at.X - c.X) ^ 2 + (e.at.Y - c.Y) ^ 2) + size(e.u.object)) end
    return { list = list, centre = c, spread = spread }
end

local function alive(u) return u and u.alive and valid(u.object) end
local function where(u) local l = u.object:K2_GetActorLocation() return v(l.X, l.Y, l.Z) end

local crabClass = nil
local function isUnit(a)
    crabClass = crabClass or StaticFindObject("/Script/CrabChampions.CrabC")
    return a ~= nil and a:IsValid() and a:IsA(crabClass)
end
local BIG = 250 -- units bigger than this (most elites, bosses) block the view like rocks; smaller ones are seen through

-- Ground height under a point (or nil over the sea / nothing). It looks from just above the point, so trees and
-- overhangs above the camera do not count as ground, and units are passed through (the camera is kept out of
-- the ground by safe()'s first check, the line from what it films).
local function groundZ(p)
    local pawn = game.pawn()
    local ignore = pawn and { pawn } or {}
    local from = v(p.X, p.Y, p.Z + 150)
    for _ = 1, 4 do
        local hit = {}
        if not kismet():LineTraceSingle(game.controller(), from, v(p.X, p.Y, p.Z - 20000), 0, false, ignore, 0, hit, true, NONE, NONE, 0) then return nil end
        local a = hit.Actor and hit.Actor:Get()
        if not isUnit(a) then return hit.ImpactPoint.Z end
        ignore[#ignore + 1] = a
    end
end

-- The camera spot, kept out of the ground, rocks and big units: pulled in toward focus if something solid is
-- between them, lifted out of any big unit it would be inside, and kept above the ground. `subjects` (the units
-- being filmed) never block.
local function safe(focus, want, subjects)
    local pawn = game.pawn()
    local ignore = { pawn }
    for _, o in ipairs(subjects or {}) do ignore[#ignore + 1] = o end
    local out = want
    for _ = 1, 6 do
        local hit = {}
        if not kismet():LineTraceSingle(game.controller(), focus, want, 0, false, ignore, 0, hit, true, NONE, NONE, 0) then break end
        local a = hit.Actor and hit.Actor:Get()
        local r = isUnit(a) and select(1, size(a)) or nil
        if r and r <= BIG then
            ignore[#ignore + 1] = a -- (a small unit: see through it)
        else
            local p = v(hit.ImpactPoint.X, hit.ImpactPoint.Y, hit.ImpactPoint.Z)
            local back = sub(focus, p)
            local d = len(back)
            out = d > 1 and add(p, back, math.min(60, d * 0.5) / d) or p
            break
        end
    end
    -- big units (not the ones filmed) have no solid body for the line above (only a small capsule): seen as
    -- balls their size, none may stand between the camera and what it films; the camera rises over them
    local big = {}
    for _, u in ipairs(battle.units()) do
        local o = u.object
        if u.alive and valid(o) then
            local filmed = false
            for _, x in ipairs(subjects or {}) do if x == o then filmed = true end end
            local r, h = size(o)
            if not filmed and r > BIG then
                local l = o:K2_GetActorLocation()
                big[#big + 1] = { c = v(l.X, l.Y, l.Z + h * 0.3), r = r * 0.8 }
            end
        end
    end
    local function blocked(p)
        local d = sub(p, focus)
        local dd = d.X * d.X + d.Y * d.Y + d.Z * d.Z
        for _, b in ipairs(big) do
            local w = sub(b.c, focus)
            local t = dd > 0 and math.max(0, math.min(1, (w.X * d.X + w.Y * d.Y + w.Z * d.Z) / dd)) or 0
            if len(sub(b.c, add(focus, d, t))) < b.r then return true end
        end
        return false
    end
    if blocked(out) then
        -- first swing around what it films (keeping the shot's height and distance), then rise
        local rel = sub(out, focus)
        local found = nil
        for _, deg in ipairs({ 25, -25, 50, -50, 80, -80 }) do
            local a = math.rad(deg)
            local p = v(focus.X + rel.X * math.cos(a) - rel.Y * math.sin(a), focus.Y + rel.X * math.sin(a) + rel.Y * math.cos(a), out.Z)
            if not blocked(p) then found = p break end
        end
        if found then out = found
        else
            for _ = 1, 10 do
                out = v(out.X, out.Y, out.Z + 350)
                if not blocked(out) then break end
            end
        end
    end
    local g = groundZ(out)
    if g and out.Z < g + CLEARANCE then out = v(out.X, out.Y, g + CLEARANCE) end
    return out
end

---------------------------------------------------------------------------------------------------------------
-- Shots: setup(f) returns the shot's data (or nil when it cannot be filmed now); frame(s, t, f) returns
-- loc, focus, fov, [rotation], [shake], [rate], [subjects (the units it films)] for shot time t, or nil when
-- its subject is gone.

local SHOTS = {}

SHOTS.wide = {
    setup = function(f) return { a0 = rnd(0, 360), dir = math.random() < 0.5 and -1 or 1 } end,
    frame = function(s, t, f)
        local r = math.max(3500, f.spread * 2 + 2000)
        return add(add(f.centre, flat(s.a0 + s.dir * 6 * t, r)), v(0, 0, r * 0.6)), f.centre, 65, nil, 0, 2.5
    end,
}

SHOTS.overhead = {
    setup = function(f) return { yaw = rnd(0, 360), dir = math.random() < 0.5 and -1 or 1 } end,
    frame = function(s, t, f)
        local h = math.max(5000, f.spread * 3 + 3000)
        local loc = add(f.centre, v(0, 0, h))
        return loc, f.centre, 60, { Pitch = -88, Yaw = s.yaw + s.dir * 5 * t, Roll = 0 }, 0, 2.5
    end,
}

SHOTS.flyover = {
    setup = function(f) return { dir = rnd(0, 360), side = rnd(-0.6, 0.6) } end,
    frame = function(s, t, f)
        local L = math.max(2500, f.spread * 1.5)
        local along = -L + 2 * L * math.min(1, t / KINDS.flyover.duration)
        local loc = add(add(f.centre, flat(s.dir, along)), flat(s.dir + 90, s.side * L))
        loc = add(loc, v(0, 0, math.max(2000, f.spread)))
        return loc, f.centre, 75, nil, 0, 4
    end,
}

SHOTS.ground = {
    setup = function(f) return { a = rnd(0, 360) } end,
    frame = function(s, t, f)
        local d = (f.spread * 1.3 + 2500) * (1 - 0.15 * math.min(1, t / KINDS.ground.duration))
        local loc = add(add(f.centre, flat(s.a, d)), v(0, 0, 300))
        return loc, add(f.centre, v(0, 0, 120)), 85, nil, 0.15, 2
    end,
}

-- a unit for a close shot: near an enemy if possible (where something happens)
local function busyUnit(f)
    local best, bestD
    for i = 1, math.min(#f.list, 40) do
        local e = f.list[math.random(#f.list)]
        for _, o in ipairs(f.list) do
            if o.u.team ~= e.u.team then
                local d = len(sub(o.at, e.at))
                if not bestD or d < bestD then best, bestD = e.u, d end
            end
        end
        if i >= 6 and best then break end
    end
    return best or f.list[math.random(#f.list)].u
end

SHOTS.chase = {
    setup = function(f) return { u = busyUnit(f) } end,
    frame = function(s, t, f)
        if not alive(s.u) then return nil end
        local p = where(s.u)
        local r, h = size(s.u.object)
        local yaw = s.u.object:K2_GetActorRotation().Yaw
        local back = 900 + r * 4
        local loc = add(add(p, flat(yaw, -back)), v(0, 0, h + 500))
        return loc, add(add(p, flat(yaw, 300)), v(0, 0, h * 0.6)), 78, nil, 0.7, 3, { s.u.object }
    end,
}

SHOTS.closeup = {
    setup = function(f)
        local best, score
        for _, e in ipairs(f.list) do
            local c = category(e.u)
            local sc = e.u.kills * 10 + (c == "Boss" and 25 or c == "Elite" and 15 or 0) + math.random() * 5
            if not score or sc > score then best, score = e.u, sc end
        end
        return { u = best, a0 = rnd(0, 360), dir = math.random() < 0.5 and -1 or 1 }
    end,
    frame = function(s, t, f)
        if not alive(s.u) then return nil end
        local p = where(s.u)
        local r, h = size(s.u.object)
        local d = r * 4 + 900
        local loc = add(add(p, flat(s.a0 + s.dir * 12 * t, d)), v(0, 0, -h * 0.4))
        return loc, add(p, v(0, 0, h * 0.5)), 50, nil, 0.4, 6, { s.u.object }
    end,
}

SHOTS.duel = {
    setup = function(f)
        local a, b, bestD
        for _, x in ipairs(f.list) do
            if x.u.team == "red" then
                for _, y in ipairs(f.list) do
                    if y.u.team == "blue" then
                        local d = len(sub(x.at, y.at))
                        if not bestD or d < bestD then a, b, bestD = x.u, y.u, d end
                    end
                end
            end
        end
        if not a or bestD > DUEL_RANGE then return nil end
        return { a = a, b = b, side = math.random() < 0.5 and -1 or 1 }
    end,
    frame = function(s, t, f)
        if not alive(s.a) or not alive(s.b) then return nil end
        local pa, pb = where(s.a), where(s.b)
        local mid = lerp(pa, pb, 0.5)
        local d = sub(pb, pa)
        local sep = math.sqrt(d.X * d.X + d.Y * d.Y)
        local yaw = math.deg(math.atan(d.Y, d.X))
        local ra, ha = size(s.a.object)
        local rb, hb = size(s.b.object)
        local loc = add(add(mid, flat(yaw + 90 * s.side, math.max(1500, sep * 1.5 + 800 + ra + rb))), v(0, 0, 500 + math.max(ha, hb)))
        return loc, add(mid, v(0, 0, math.max(ha, hb) * 0.6)), 60, nil, 0.3, 4, { s.a.object, s.b.object }
    end,
}

SHOTS.killcam = {
    frame = function(s, t, f)
        local loc = add(add(s.at, flat(s.a0 + 18 * t, s.dist)), v(0, 0, 450))
        return loc, add(s.at, v(0, 0, 60)), 55, nil, 0.25, 8
    end,
}

---------------------------------------------------------------------------------------------------------------

local function begin(kind, data, blend)
    state.shot = { kind = kind, data = data, t = 0 }
    state.last = kind
    state.blend = blend and state.cam and { t = 0 } or nil
    if not state.blend then state.cam = nil end -- a cut: the next frame jumps there
    log.info("director: %s (%s)", KINDS[kind].name, blend and "blend" or "cut")
end

-- Picks and starts the next shot (`want` forces a kind when it can be filmed).
local function pick(want)
    local f = fight()
    if not f then return false end
    local prev = state.shot and state.shot.kind
    local order = {}
    if want then order[1] = want
    else
        local pool, total = {}, 0
        for _, k in ipairs(ORDER) do
            if k ~= prev then pool[#pool + 1] = k total = total + KINDS[k].weight end
        end
        while #pool > 0 do
            local r, i = math.random() * total, 1
            while i < #pool and r > KINDS[pool[i]].weight do r = r - KINDS[pool[i]].weight i = i + 1 end
            order[#order + 1] = pool[i]
            total = total - KINDS[pool[i]].weight
            table.remove(pool, i)
        end
    end
    for _, k in ipairs(order) do
        local data = SHOTS[k].setup and SHOTS[k].setup(f)
        if data then
            local blend = prev and KINDS[prev].wideShot and KINDS[k].wideShot and math.random() < 0.6
            begin(k, data, blend)
            return true
        end
    end
    return false
end

local function shake(rot, amount, t)
    if amount <= 0 then return rot end
    return { Pitch = rot.Pitch + amount * (math.sin(t * 1.3) + 0.5 * math.sin(t * 2.9 + 1)),
        Yaw = rot.Yaw + amount * (math.sin(t * 1.7 + 2) + 0.5 * math.sin(t * 3.3)),
        Roll = (rot.Roll or 0) + amount * 0.5 * math.sin(t * 1.1 + 0.5) }
end

local held = nil -- the last pose (shown while nothing can be filmed, e.g. after the battle)
local function pose(dt, now)
    if not state then return nil end
    local paused = battle.paused()
    local step = paused and 0 or dt
    state.clock = state.clock + step
    local shot = state.shot
    local f = fight()
    if not f then
        if held then return held.loc, held.rot, held.fov end
        return nil
    end
    if not shot then pick() shot = state.shot end
    if not shot then return nil end
    shot.t = shot.t + step
    local loc, focus, fov, rot, amount, rate, subjects = SHOTS[shot.kind].frame(shot.data, shot.t, f)
    if not loc or shot.t >= KINDS[shot.kind].duration then
        if pick() then return pose(0, now) end
        if not loc then
            if held then return held.loc, held.rot, held.fov end
            return nil
        end
    end
    loc = safe(focus, loc, subjects)
    -- smoothing: a cut jumps, a running shot follows at its rate, a blend glides over BLEND seconds
    if not state.cam then
        state.cam = { loc = loc, focus = focus, fov = fov }
    else
        local k = 1 - math.exp(-(rate or 4) * step)
        if state.blend then
            state.blend.t = state.blend.t + step
            local b = math.min(1, state.blend.t / BLEND)
            k = math.max(k, ease(b) * 0.25)
            if b >= 1 then state.blend = nil end
        end
        state.cam.loc = lerp(state.cam.loc, loc, k)
        state.cam.focus = lerp(state.cam.focus, focus, k)
        state.cam.fov = state.cam.fov + (fov - state.cam.fov) * k
    end
    local r = rot or lookAt(state.cam.loc, state.cam.focus)
    if rot and state.blend then r = lookAt(state.cam.loc, state.cam.focus) end
    r = shake(r, amount or 0, state.clock)
    held = { loc = state.cam.loc, rot = r, fov = state.cam.fov }
    return state.cam.loc, r, state.cam.fov
end

local function showBars()
    local root = ui.root("Letterbox")
    ui.place(root, ui.box(root.tree, ui.hex("000000")), 0, 0, 1920, LETTERBOX)
    ui.place(root, ui.box(root.tree, ui.hex("000000")), 0, 1080 - LETTERBOX, 1920, LETTERBOX)
    ui.show(root, 80)
    return root
end

-- Starts the director on the running battle. options.bars = false leaves out the letterbox (recordings).
function director.start(options)
    director.stop()
    state = { clock = 0, lastKillcam = -math.huge }
    held = nil
    if not (options and options.bars == false) then state.bars = showBars() end
    pick("wide")
    camera.direct("cinematic", pose)
end

function director.stop()
    if state and state.bars then ui.hide(state.bars) end
    state = nil
    held = nil
end


-- Another shot now (V).
function director.next()
    if state then pick() end
end

-- A specific shot now, if it can be filmed (tests). Returns true if it started.
function director.play(kind)
    if not state then return false end
    return pick(kind)
end

function director.shot()
    return state and state.shot and KINDS[state.shot.kind].name or nil
end
function director.kind() return state and state.shot and state.shot.kind end

-- A unit died (battle.onKill): a notable death gets the kill cam, in slow motion.
-- force = true films any death that has a place (tests).
function director.onDeath(death, force)
    if not state or not death.at or death.how ~= "eliminated" then return false end
    local c = units.find(death.id)
    local cat = c and c.category or ""
    local notable = cat == "Elite" or cat == "Boss" or (death.kills or 0) >= 2 or (death.killer and (death.killer.kills or 0) >= 3)
    if not force and (not notable or state.clock - state.lastKillcam < KILLCAM_GAP) then return false end
    state.lastKillcam = state.clock
    begin("killcam", { at = death.at, a0 = rnd(0, 360), dist = 1200 }, false)
    battle.slowMo(SLOW.factor, SLOW.seconds)
    return true
end

return director
