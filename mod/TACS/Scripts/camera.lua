--[[
    The free-flying camera for building armies and watching battles (TABS style).
    W/S forward/back, A/D sideways, E/Q up/down, Shift for 3x speed; hold the right mouse button and move
    the mouse to turn, or use the arrow keys (left/right turn, up/down tilt). Turning eases toward where you
    aim, so it does not jump. Speeds come from settings.lua. The crab is hidden and ignores input meanwhile;
    the mouse cursor is shown so screens stay clickable. camera.cursorHit() finds the ground under the cursor.
    It can also track a point instead of flying freely (camera.track): it then circles that point at a
    distance, still turned with the mouse or arrows, and glides after it; the cinematic kind also turns slowly
    by itself. Any fly key (WASD, Q, E) goes back to the free camera where the view is.
--]]
local log = require("log")
local game = require("game")
local settings = require("settings")
local camera = {}

local SPEED = settings.get("flySpeed")  -- units per second
local FAST = 3                          -- Shift multiplier
local TURN = settings.get("turnSpeed")  -- degrees per unit of raw mouse movement while the right mouse button is held
local KEY_TURN = 200                    -- degrees per second with the arrow keys, at turn speed 1
local EASE = 18                         -- how quickly the view catches up with where you aim (per second)
local STEP_MS = 1                       -- run every frame (the game thread runs a delayed loop at most once a frame)
local IGNORE = { "Underwater", "Water" } -- the sea: never a place to stand
local HEIGHT = 2500         -- start height above the given point
local TRACE = 100000        -- how far cursorHit looks

local cam, pitch, yaw = nil, -55, 0   -- where you aim
local shownPitch, shownYaw = -55, 0   -- where the view is now (eases toward pitch, yaw)
-- The right button both turns (held, with mouse movement) and clicks (short, without): told apart here, where
-- every frame's raw movement is seen. onRightClick is called for a click only.
local CLICK_S, CLICK_MOVE = 0.4, 6
local right = nil -- { since, moved } while the right button is held
local onRightClick = nil
function camera.onRightClick(fn) onRightClick = fn end
local lastTime = nil
local looping = false
-- tracking: { kind, target = fn() -> {X,Y,Z}, distance, spin (degrees per second), snap } or { kind, pose } or nil
local track = nil
local onTrackEnd = nil
local FOV = 90 -- the camera's own field of view
local fovNow = FOV
local GLIDE = 5          -- how quickly the camera catches up with a tracked point (per second)
function camera.onTrackEnd(fn) onTrackEnd = fn end

local statics = game.statics
local function widgets() return StaticFindObject("/Script/UMG.Default__WidgetBlueprintLibrary") end
local valid = game.valid

local keyCache = {}
local function down(pc, name)
    keyCache[name] = keyCache[name] or { KeyName = FName(name) }
    return pc:IsInputKeyDown(keyCache[name])
end

local function apply(location)
    if location then cam:K2_SetActorLocation(location, false, {}, false) end
    cam:K2_SetActorRotation({ Pitch = shownPitch, Yaw = shownYaw, Roll = 0 }, false)
end

local function step()
    if not valid(cam) then lastTime = nil return end
    local pc = game.controller()
    if not pc then return end
    local now = statics():GetRealTimeSeconds(pc)
    local dt = lastTime and math.min(now - lastTime, 0.1) or 0
    lastTime = now

    -- turning: right mouse button + raw mouse movement (the game locks the cursor while a button is held),
    -- or the arrow keys
    if down(pc, "RightMouseButton") then
        local dx, dy = {}, {}
        pc:GetInputMouseDelta(dx, dy)
        yaw = yaw + (dx.DeltaX or 0) * TURN
        pitch = pitch + (dy.DeltaY or 0) * TURN
        right = right or { since = now, moved = 0 }
        right.moved = right.moved + math.abs(dx.DeltaX or 0) + math.abs(dy.DeltaY or 0)
    elseif right then
        local click = now - right.since <= CLICK_S and right.moved < CLICK_MOVE
        right = nil
        if click and onRightClick then onRightClick() end
    end
    local keyTurn = KEY_TURN * TURN * dt
    if down(pc, "Left") then yaw = yaw - keyTurn end
    if down(pc, "Right") then yaw = yaw + keyTurn end
    if down(pc, "Up") then pitch = pitch + keyTurn end
    if down(pc, "Down") then pitch = pitch - keyTurn end
    pitch = math.max(-89, math.min(-5, pitch))
    -- the view eases toward the aim: smooth even when steps or mouse deltas come unevenly
    local k = math.min(1, EASE * dt)
    shownYaw = shownYaw + (yaw - shownYaw) * k
    shownPitch = shownPitch + (pitch - shownPitch) * k

    local forward, side, up = 0, 0, 0
    if down(pc, "W") then forward = forward + 1 end
    if down(pc, "S") then forward = forward - 1 end
    if down(pc, "D") then side = side + 1 end
    if down(pc, "A") then side = side - 1 end
    if down(pc, "E") then up = up + 1 end
    if down(pc, "Q") then up = up - 1 end
    if track and (forward ~= 0 or side ~= 0 or up ~= 0) then camera.untrack("keys") end
    if track and track.pose then
        local location, rotation, fov = track.pose(dt, now)
        if not location then
            camera.untrack("target gone")
        else
            shownPitch, shownYaw = rotation.Pitch, rotation.Yaw
            pitch, yaw = math.max(-89, math.min(-5, rotation.Pitch)), rotation.Yaw
            cam:K2_SetActorLocation(location, false, {}, false)
            cam:K2_SetActorRotation({ Pitch = rotation.Pitch, Yaw = rotation.Yaw, Roll = rotation.Roll or 0 }, false)
            if fov then camera.setFov(fov) end
            return
        end
    end
    if track then
        local centre, distance = track.target()
        if not centre then
            camera.untrack("target gone")
        else
            if distance then track.distance = track.distance + (distance - track.distance) * math.min(1, dt) end
            if track.spin ~= 0 then yaw = yaw + track.spin * dt shownYaw = shownYaw + track.spin * dt end
            local pr, yr = math.rad(shownPitch), math.rad(shownYaw)
            local d = track.distance
            local want = { X = centre.X - math.cos(pr) * math.cos(yr) * d, Y = centre.Y - math.cos(pr) * math.sin(yr) * d,
                Z = centre.Z - math.sin(pr) * d }
            local p = cam:K2_GetActorLocation()
            local g = track.snap and 1 or math.min(1, GLIDE * dt)
            track.snap = false
            apply({ X = p.X + (want.X - p.X) * g, Y = p.Y + (want.Y - p.Y) * g, Z = p.Z + (want.Z - p.Z) * g })
            return
        end
    end
    local speed = SPEED * (down(pc, "LeftShift") and FAST or 1) * dt
    local r = math.rad(yaw)
    local p = cam:K2_GetActorLocation()
    local location = {
        X = p.X + (math.cos(r) * forward - math.sin(r) * side) * speed,
        Y = p.Y + (math.sin(r) * forward + math.cos(r) * side) * speed,
        Z = p.Z + up * speed,
    }
    apply(location)
end

-- Starts the camera above `at` ({X, Y, Z}), looking down at 55 degrees in the crab's direction.
function camera.start(at)
    if valid(cam) then camera.stop() end
    local pc, pawn = game.controller(), game.pawn()
    if not (pc and pawn) then error("no player to start the camera for") end -- (the caller's guard reports it)
    yaw = pc:GetControlRotation().Yaw
    pitch = -55
    shownYaw, shownPitch = yaw, pitch
    local transform = {
        Rotation = { X = 0, Y = 0, Z = 0, W = 1 },
        Translation = { X = at.X, Y = at.Y, Z = at.Z + HEIGHT },
        Scale3D = { X = 1, Y = 1, Z = 1 },
    }
    local class = StaticFindObject("/Script/Engine.CameraActor")
    cam = statics():BeginDeferredActorSpawnFromClass(pc, class, transform, 1, nil)
    statics():FinishSpawningActor(cam, transform)
    apply(nil)
    pc:SetViewTargetWithBlend(cam, 0.4, 0, 0, false)
    pawn:SetActorHiddenInGame(true)
    camera.reassert()
    if not looping then
        looping = true
        LoopInGameThreadWithDelay(STEP_MS, log.guarded("camera", step))
    end
end

-- The camera's mouse and input setup: cursor shown (screens stay clickable), crab ignores input. Something
-- else can undo it - the game's pause menu (Esc), another mod's window closing - so callers re-apply it.
function camera.reassert()
    local pc = game.controller()
    if not pc then return end
    pc:SetIgnoreMoveInput(true)
    pc:SetIgnoreLookInput(true)
    pc:ClientSetIsCharacterInputEnabled(false)
    widgets():SetInputMode_GameAndUIEx(pc, nil, 0, false)
    pc.bShowMouseCursor = true
end

-- Re-applies the input setup if the camera is active, no game menu is open, and the cursor got hidden.
function camera.keepInput()
    if not valid(cam) then return end
    local pc = game.controller()
    if not pc or pc.bShowMouseCursor then return end
    if pc.ActiveFocusMenuUI and pc.ActiveFocusMenuUI:IsValid() then return end
    camera.reassert()
end

-- Gives the view back to the crab and removes the camera.
function camera.stop()
    local pc, pawn = game.controller(), game.pawn()
    if pc and pawn then
        pc:SetViewTargetWithBlend(pawn, 0.3, 0, 0, false)
        pawn:SetActorHiddenInGame(false)
        pc:ResetIgnoreMoveInput()
        pc:ResetIgnoreLookInput()
        pc:ClientSetIsCharacterInputEnabled(true)
        widgets():SetInputMode_GameOnly(pc)
        pc.bShowMouseCursor = false
    end
    if valid(cam) then cam:K2_DestroyActor() end
    cam = nil
    track = nil
    fovNow = FOV
end


function camera.location()
    if not valid(cam) then return nil end
    local l = cam:K2_GetActorLocation()
    return { X = l.X, Y = l.Y, Z = l.Z }
end

function camera.rotation() return { Pitch = pitch, Yaw = yaw } end
-- Where the view actually points now (scripted shots can look up, which camera.rotation() does not show).
function camera.view() return { Pitch = shownPitch, Yaw = shownYaw } end

-- New speeds from the settings panel: turn in degrees per mouse unit, fly in units per second.
function camera.setSpeeds(turn, fly)
    if turn then TURN = turn end
    if fly then SPEED = fly end
end

-- Tracks a point: target() returns {X,Y,Z} (and optionally a wanted distance) each frame, or nil when it is
-- gone (back to the free camera). kind is "follow" or "cinematic"; options = { distance, pitch, spin }.
function camera.track(kind, target, options)
    options = options or {}
    track = { kind = kind, target = target, distance = options.distance or 1500, spin = options.spin or 0, snap = options.snap }
    if options.pitch then pitch = math.max(-89, math.min(-5, options.pitch)) end
    log.info("camera: %s", kind)
end

-- Scripted shots: pose(dt, now) returns the camera's location {X,Y,Z}, rotation {Pitch,Yaw,Roll} and field of
-- view (degrees, or nil to keep it) every frame, or nil to end (back to the free camera). The mouse and arrow
-- keys do not turn it meanwhile; a fly key still ends it.
function camera.direct(kind, pose)
    track = { kind = kind, pose = pose }
    log.info("camera: %s", kind)
end

function camera.setFov(f)
    if not valid(cam) or math.abs(f - fovNow) < 0.01 then return end
    fovNow = f
    pcall(function() cam.CameraComponent:SetFieldOfView(f) end)
end
function camera.fov() return fovNow end

-- Back to the free camera (the view stays where it is, at the normal field of view). why is passed to onTrackEnd.
function camera.untrack(why)
    if not track then return end
    local kind = track.kind
    track = nil
    shownPitch = math.max(-89, math.min(-5, shownPitch))
    pitch = shownPitch
    camera.setFov(FOV)
    log.info("camera: free (%s)", tostring(why))
    if onTrackEnd then pcall(onTrackEnd, kind, why) end
end

-- "free", "follow" or "cinematic".
function camera.mode() return track and track.kind or "free" end

-- Puts the camera at a place ({X,Y,Z}) at once (it keeps its direction; see camera.look).
function camera.moveTo(location)
    if valid(cam) then apply({ X = location.X, Y = location.Y, Z = location.Z }) end
end

-- Points the camera (pitch is kept between -89 and -5).
function camera.look(newPitch, newYaw)
    pitch = math.max(-89, math.min(-5, newPitch))
    yaw = newYaw
    shownPitch, shownYaw = pitch, yaw -- an explicit look jumps there at once
    if valid(cam) then apply(nil) end
end

-- The world ray under the mouse. The game's own (DeprojectMousePositionToWorld) can fail while the mouse is
-- shown over the viewport (it then has no mouse position of its own); the UI's mouse position (layout units,
-- times the viewport's scale for pixels) still works, as it does for the buttons.
local function mouseRay(pc)
    local origin, direction = {}, {}
    if pc:DeprojectMousePositionToWorld(origin, direction) then return origin, direction end
    local layout = StaticFindObject("/Script/UMG.Default__WidgetLayoutLibrary")
    local m = layout:GetMousePositionOnViewport(pc)
    local scale = layout:GetViewportScale(pc)
    if not m or not scale or scale <= 0 then return nil end
    origin, direction = {}, {}
    if pc:DeprojectScreenPositionToWorld(m.X * scale, m.Y * scale, origin, direction) then return origin, direction end
end

-- The mouse cursor's ray in the world: origin {X,Y,Z} and unit direction {X,Y,Z}, or nil.
function camera.cursorRay()
    local pc = game.controller()
    if not pc then return nil end
    local origin, direction = mouseRay(pc)
    if not origin then return nil end
    return { X = origin.X, Y = origin.Y, Z = origin.Z }, { X = direction.X, Y = direction.Y, Z = direction.Z }
end

-- The point on the ground (or anything solid) under the mouse cursor, or nil (sky, the sea, nothing in range).
function camera.cursorHit()
    local pc = game.controller()
    if not pc then return nil end
    local origin, direction = mouseRay(pc)
    if not origin then return nil end
    local finish = { X = origin.X + direction.X * TRACE, Y = origin.Y + direction.Y * TRACE, Z = origin.Z + direction.Z * TRACE }
    local hit = {}
    local none = { R = 0, G = 0, B = 0, A = 0 }
    local ignore = {}
    if game.pawn() then ignore[1] = game.pawn() end
    local kismet = game.kismet()
    local found = kismet:LineTraceSingle(pc, { X = origin.X, Y = origin.Y, Z = origin.Z }, finish, 0, false, ignore, 0, hit, true, none, none, 0)
    if not found then return nil end
    local actor = hit.Actor and hit.Actor:Get()
    if actor and actor:IsValid() then
        local name = actor:GetFName():ToString()
        for _, word in ipairs(IGNORE) do if name:find(word, 1, true) then return nil end end
    end
    local p = hit.ImpactPoint or hit.Location
    return { X = p.X, Y = p.Y, Z = p.Z }
end

return camera
