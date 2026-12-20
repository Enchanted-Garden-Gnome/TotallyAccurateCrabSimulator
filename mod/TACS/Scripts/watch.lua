--[[
    Watching a battle: the follow and cinematic cameras.
      - Click a unit during a battle: the camera follows it (circling it at a fixed distance; turn with the
        right mouse button or the arrows). When it dies the camera goes on to the nearest living unit of its
        team, or back to the free camera if there is none.
      - C: the cinematic camera (director.lua), which films the battle in changing shots; V skips to the next
        shot. C again (or any fly key, or Esc) goes back to the free camera.
    watch.status() is the line the battle HUD shows ("FOLLOWING RED CRAB", "CINEMATIC CAMERA · DUEL" or nil).
--]]
local log = require("log")
local camera = require("camera")
local battle = require("battle")
local units = require("units")
local director = require("director")
local watch = {}

local PICK = 350           -- a click picks the unit whose middle is nearest the cursor's ray, if this near
local FOLLOW = { distance = 2200, pitch = -25 }

local followed = nil -- the battle unit being followed

local valid = require("game").valid
local function middle(u)
    local l = u.object:K2_GetActorLocation()
    return { X = l.X, Y = l.Y, Z = l.Z + 60 }
end
local function name(u)
    local unit = units.find(u.id)
    return (u.team .. " " .. (unit and unit.name or u.id)):upper()
end

-- The living battle unit nearest to `at` (only of `team` when given), or nil.
local function nearest(at, team)
    local best, bestD
    for _, u in ipairs(battle.units()) do
        if u.alive and valid(u.object) and (not team or u.team == team) then
            local m = middle(u)
            local d = (m.X - at.X) ^ 2 + (m.Y - at.Y) ^ 2 + (m.Z - at.Z) ^ 2
            if not bestD or d < bestD then best, bestD = u, d end
        end
    end
    return best
end

local function followTarget()
    if not followed then return nil end
    if not followed.alive or not valid(followed.object) then
        local last = followed.lastAt
        local next = last and nearest(last, followed.team)
        if not next then followed = nil return nil end
        followed = next
    end
    local m = middle(followed)
    followed.lastAt = m
    return m
end

-- Follows this battle unit.
function watch.follow(u)
    followed = u
    camera.track("follow", followTarget, FOLLOW)
end

-- A click during a battle: follows the unit under the cursor; returns true if there was one.
function watch.click()
    local origin, dir = camera.cursorRay()
    if not origin then log.info("click: no cursor ray") return false end
    local best, bestD
    for _, u in ipairs(battle.units()) do
        if u.alive and valid(u.object) then
            local m = middle(u)
            local vx, vy, vz = m.X - origin.X, m.Y - origin.Y, m.Z - origin.Z
            local along = vx * dir.X + vy * dir.Y + vz * dir.Z
            if along > 0 then
                local px, py, pz = vx - dir.X * along, vy - dir.Y * along, vz - dir.Z * along
                local d = math.sqrt(px * px + py * py + pz * pz)
                if d < PICK and (not bestD or d < bestD) then best, bestD = u, d end
            end
        end
    end
    if not best then
        log.info("click: no unit near the cursor (%d units)", #battle.units())
        return false
    end
    log.info("click: following %s %s (%.0f from the cursor's ray)", best.team, best.id, bestD)
    watch.follow(best)
    return true
end

-- C: the cinematic camera on, or (when it is on) back to the free camera.
function watch.toggleCinematic()
    if camera.mode() == "cinematic" then return watch.free() end
    followed = nil
    director.start()
end

-- V: the next cinematic shot.
function watch.nextShot() if camera.mode() == "cinematic" then director.next() end end

-- The camera left a mode by itself (a fly key, the target gone): the director's bars go too.
function watch.trackEnded() director.stop() end

-- Back to the free camera (Esc, the battle ending).
function watch.free()
    followed = nil
    camera.untrack("free")
    director.stop()
end

function watch.followed() return followed end

function watch.status()
    local mode = camera.mode()
    if mode == "follow" and followed then return "FOLLOWING " .. name(followed) end
    if mode == "cinematic" then return "CINEMATIC CAMERA · " .. (director.shot() or "") .. "   (V: NEXT SHOT)" end
    return nil
end

return watch
