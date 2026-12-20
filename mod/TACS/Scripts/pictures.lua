--[[
    Pictures of every unit and island, made by the player's own game (nothing is shipped) and kept next to
    these scripts:
      pictures/units/<unit id>.png      512x512, the live unit with its effects, see-through around it (units.lua
                                        ids: "Crab", "EliteFireCrab")
      pictures/units/failed.txt         units whose picture could not be made (one id a line; never retried)
      pictures/islands/<short>.png      640x360, a real screenshot of the whole island from above at an angle
      pictures/work/                    the two raw shots of a unit while it is combined (deleted after)
      pictures/version.txt              how the pictures were taken (pictures.VERSION): older ones are retaken
    Deleting a picture (or the folder) makes the game take it again. See docs/findings/pictures.md for how the
    pictures are taken.
--]]
local units = require("units")
local islands = require("islands")
local game = require("game")
local travel = require("travel")
local log = require("log")
local pictures = {}

pictures.dir = game.scriptsDir .. "/pictures"
local FAILED = pictures.dir .. "/units/failed.txt"

function pictures.path(kind, key) return pictures.dir .. "/" .. kind .. "/" .. key .. ".png" end

-- How the pictures are taken: 1 = statues in studio light and captured islands; 2 = live units in the game's
-- light and real screenshots of the islands. Pictures of an older version are cleared (and so taken again).
pictures.VERSION = 2
local VERSION_FILE = pictures.dir .. "/version.txt"
function pictures.upgrade()
    local f = io.open(VERSION_FILE, "r")
    local v = f and tonumber(f:read("*l") or "")
    if f then f:close() end
    if v == pictures.VERSION then return end
    local cleared = 0
    for _, u in ipairs(units.all) do if os.remove(pictures.path("units", u.id)) then cleared = cleared + 1 end end
    for _, i in ipairs(islands.all) do if os.remove(pictures.path("islands", i.short)) then cleared = cleared + 1 end end
    os.remove(FAILED)
    local w = io.open(VERSION_FILE, "w")
    if w then w:write(pictures.VERSION, "\n") w:close() end
    log.info("pictures: %d pictures of version %s cleared (now version %d)", cleared, tostring(v), pictures.VERSION)
end

-- Makes the picture folders if they are missing (the player may have deleted them to retake the pictures).
-- True when they all exist.
function pictures.ensureFolders()
    if type(TACS_MakeFolder) ~= "function" then return false end
    local ok = true
    for _, sub in ipairs({ "units", "islands", "work" }) do
        ok = TACS_MakeFolder(pictures.dir .. "/" .. sub) and ok
    end
    return ok
end

-- Is there a picture (a file with something in it)?
function pictures.has(kind, key)
    local f = io.open(pictures.path(kind, key), "rb")
    if not f then return false end
    local size = f:seek("end")
    f:close()
    return size ~= nil and size > 0
end

-- The units whose picture could not be made: a set of ids.
function pictures.failed()
    local set = {}
    local f = io.open(FAILED, "r")
    if not f then return set end
    for line in f:lines() do
        local id = line:match("^%s*(.-)%s*$")
        if id ~= "" then set[id] = true end
    end
    f:close()
    return set
end

function pictures.markFailed(id)
    if pictures.failed()[id] then return end
    pictures.ensureFolders()
    local f = io.open(FAILED, "a")
    if not f then return log.info("pictures: cannot write %s", FAILED) end
    f:write(id, "\n")
    f:close()
end

-- The units still without a picture (and not failed), in units.all order.
function pictures.missingUnits()
    local failed, list = pictures.failed(), {}
    for _, u in ipairs(units.all) do
        if not failed[u.id] and not pictures.has("units", u.id) then list[#list + 1] = u.id end
    end
    return list
end

-- Can this game take pictures? Not without the native part, and not headless (-nullrhi: nothing renders).
function pictures.canRender()
    if type(TACS_ClearPicture) ~= "function" then return false end
    local ok, line = pcall(function()
        return game.kismet():GetCommandLine():ToString()
    end)
    if not ok or type(line) ~= "string" then return true end
    return not line:lower():find("nullrhi", 1, true)
end

-- Where the camera stands for a unit whose bounds box is centred on `origin` with half-size `extent`: on the
-- sun's side (looking along sunYaw), 25 degrees above, as close as it can be with all eight corners of the box
-- inside a 30-degree view with generous room (nothing is cut off; the picture is cropped to the unit later).
-- d = distance to the box's middle; r = the largest extent (sizes the lights).
local FOV, PITCH, ROOM = 30, -25, 1.4 -- (generous: a live unit's bounds can be off; the picture is cropped to the
-- unit afterwards, TACS_ClearPicture's size)
pictures.FOV, pictures.ROOM = FOV, ROOM
function pictures.axes(sunYaw)
    local yaw, pitch = math.rad(sunYaw), math.rad(PITCH)
    local f = { math.cos(yaw) * math.cos(pitch), math.sin(yaw) * math.cos(pitch), math.sin(pitch) }
    local u = { -math.sin(yaw), math.cos(yaw), 0 } -- right
    local v = { f[2] * u[3] - f[3] * u[2], f[3] * u[1] - f[1] * u[3], f[1] * u[2] - f[2] * u[1] } -- up = f x u
    return f, u, v
end
function pictures.unitCamera(origin, extent, sunYaw)
    local f, u, v = pictures.axes(sunYaw)
    local t = math.tan(math.rad(FOV / 2)) / ROOM
    local d = 0
    for _, sx in ipairs({ -1, 1 }) do
        for _, sy in ipairs({ -1, 1 }) do
            for _, sz in ipairs({ -1, 1 }) do
                local c = { sx * extent.X, sy * extent.Y, sz * extent.Z }
                local x = c[1] * u[1] + c[2] * u[2] + c[3] * u[3]
                local y = c[1] * v[1] + c[2] * v[2] + c[3] * v[3]
                local z = c[1] * f[1] + c[2] * f[2] + c[3] * f[3]
                d = math.max(d, math.abs(x) / t - z, math.abs(y) / t - z)
            end
        end
    end
    return {
        at = { X = origin.X - f[1] * d, Y = origin.Y - f[2] * d, Z = origin.Z - f[3] * d },
        rotation = { Pitch = PITCH, Yaw = sunYaw, Roll = 0 },
        d = d, r = math.max(extent.X, extent.Y, extent.Z), fov = FOV,
    }
end

-- A picture as a texture for the menus, or nil (no file, or it cannot be loaded). Kept, and loaded again if
-- the engine has thrown the kept one away. A file that could not be loaded is not tried again until it changes
-- (a new picture of a different size), so a broken file costs one try, not one per redraw.
local textures, unloadable = {}, {}
pictures.imports = 0 -- (how many times a file was loaded: for tests)
local function fileSize(path)
    local f = io.open(path, "rb")
    if not f then return nil end
    local size = f:seek("end")
    f:close()
    return size
end
function pictures.texture(kind, key)
    local name = kind .. "/" .. key
    local t = textures[name]
    -- (still a texture: the engine may have reused a collected one's memory for another object)
    if t and t:IsValid() and t:IsA(StaticFindObject("/Script/Engine.Texture2D")) then return t end
    textures[name] = nil
    if not pictures.has(kind, key) then return nil end
    local path = pictures.path(kind, key)
    local size = fileSize(path)
    if unloadable[name] and unloadable[name] == size then return nil end
    local pc = game.controller()
    if not pc then return nil end
    pictures.imports = pictures.imports + 1
    local ok, tex = pcall(function()
        return StaticFindObject("/Script/Engine.Default__KismetRenderingLibrary"):ImportFileAsTexture2D(pc, path)
    end)
    if not ok or not tex or not tex:IsValid() then
        log.info("pictures: cannot load %s (%s)", name, tostring(ok and "no texture" or tex))
        unloadable[name] = size
        return nil
    end
    unloadable[name] = nil
    textures[name] = tex
    return tex
end

-- ----- Taking the unit pictures -----
-- Each unit is photographed live, as it looks in a battle: spawned on one of the island's enemy spawn points
-- with its effects (fire, glow, smoke), almost frozen after it has appeared, and lit only by the island's own
-- sun and sky. Each of the BATCH places has two capture cameras: they first render the full scene for a moment,
-- so their brightness settles as the game camera's does; then each shows only the unit and its own backdrop
-- (pure black / pure white, unlit) and both shoot in the same frame (twice, a frame apart: the first shot of a
-- reused camera can miss the backdrop). TACS_ClearPicture combines the two shots into a see-through picture,
-- cropped to the unit. The cameras, render targets and backdrops are made once per
-- pass and reused: making and destroying them for every batch crashed the game after a few batches.
local BATCH = 8
local SHOT, SIZE = 512, 512 -- the raw shots; the picture, cropped to the unit (TACS_ClearPicture)
local APPEAR, TURN, SETTLE = 4000, 200, 1500 -- ms: a unit's spawn (ants crawl out of the ground); its bounds after
-- it is turned; the cameras' brightness
local BLACK, WHITE = { R = 0, G = 0, B = 0, A = 1 }, { R = 1, G = 1, B = 1, A = 1 }
local IDLE_TEAM = 1
local run = 0 -- bumped by pictures.cancel: delayed steps of an older run stop

local gps = game.statics
local function rendering() return StaticFindObject("/Script/Engine.Default__KismetRenderingLibrary") end
local kismet = game.kismet
local valid = game.valid

local function spawn(class, at, rot)
    local tf = { Rotation = { X = 0, Y = 0, Z = 0, W = 1 }, Translation = at, Scale3D = { X = 1, Y = 1, Z = 1 } }
    local actor = gps():BeginDeferredActorSpawnFromClass(game.controller(), StaticFindObject(class), tf, 1, nil)
    gps():FinishSpawningActor(actor, tf)
    if rot then actor:K2_SetActorRotation(rot, false) end
    return actor
end

-- Found if already loaded, else loaded (as marks.lua does). Only on the island: loaded earlier, they crashed
-- the game when used.
local function asset(path)
    local a = StaticFindObject(path)
    if not valid(a) then a = LoadAsset(path) end
    return valid(a) and a or nil
end

-- The yaw the sunlight travels along on this island (0 if there is no sun).
local function sunYaw()
    local ok, yaw = pcall(function()
        local sun = FindFirstOf("DirectionalLight")
        return valid(sun) and sun:K2_GetActorRotation().Yaw or 0
    end)
    return ok and yaw or 0
end

local function later(ms, token, what, fn)
    ExecuteInGameThreadWithDelay(ms, log.guarded(what, function()
        if token == run then fn() end
    end))
end

-- Up to n places on the current island's ground, far apart: its enemy spawn points (those nearest the crab
-- when the island's name is not known here).
local function spots(n)
    local all, island, pawn = {}, travel.current(), game.pawn()
    local c = valid(pawn) and pawn:K2_GetActorLocation()
    for _, p in ipairs(FindAllOf("CrabSpawnPoint") or {}) do
        if p:IsValid() and (not island or p:GetFullName():find(island, 1, true)) then
            local l = p:K2_GetActorLocation()
            local d = c and ((l.X - c.X) ^ 2 + (l.Y - c.Y) ^ 2) or 0
            if island or d < 20000 ^ 2 then all[#all + 1] = { X = l.X, Y = l.Y, Z = l.Z, d = d } end
        end
    end
    table.sort(all, function(a, b) return a.d < b.d end)
    local chosen = {}
    for _, s in ipairs(all) do
        local far = true
        for _, c2 in ipairs(chosen) do
            if (s.X - c2.X) ^ 2 + (s.Y - c2.Y) ^ 2 < 800 ^ 2 then far = false break end
        end
        if far then chosen[#chosen + 1] = s end
        if #chosen == n then break end
    end
    return chosen
end

local findUnit = game.findUnit

-- One place's camera kit, made once per pass: two cameras (black / white) and their backdrops.
-- kit = { black, white (CaptureComponent2D), blackRT, whiteRT, blackBack, whiteBack }; what it spawned goes into
-- holder.captures / holder.actors / holder.targets (cleanup removes them).
local function makeKit(holder, cube, flat, at)
    local kit = {}
    local function backdrop(colour)
        local back = spawn("/Script/Engine.StaticMeshActor", at)
        holder.actors[#holder.actors + 1] = back
        local comp = back.StaticMeshComponent
        comp:SetMobility(2)
        comp:SetStaticMesh(cube)
        comp:SetCollisionEnabled(0)
        comp:SetCastShadow(false)
        comp:CreateDynamicMaterialInstance(0, flat, FName("TACSPictureBack")):SetVectorParameterValue(FName("Color"), colour)
        return back
    end
    local function camera()
        local rt = rendering():CreateRenderTarget2D(game.controller(), SHOT, SHOT, 2, { R = 0, G = 0, B = 0, A = 0 }, false)
        holder.targets[#holder.targets + 1] = rt
        local actor = spawn("/Script/Engine.SceneCapture2D", at)
        holder.captures[#holder.captures + 1] = actor
        local c = actor.CaptureComponent2D
        c.TextureTarget = rt
        c.CaptureSource = 2 -- final colour, as the game shows it
        c.bCaptureOnMovement = false
        c.bCaptureEveryFrame = false
        c.bAlwaysPersistRenderingState = true -- (keeps the brightness it settled on)
        return c, rt
    end
    kit.blackBack, kit.whiteBack = backdrop(BLACK), backdrop(WHITE)
    kit.black, kit.blackRT = camera()
    kit.white, kit.whiteRT = camera()
    return kit
end

-- What a kit's cameras leave out while they settle on the full scene: the crab and both backdrops (the
-- backdrop actors themselves are never hidden: hiding and showing them again lost them from later shots).
local function hideExtras(kit)
    local pawn = game.pawn()
    for _, c in ipairs({ kit.black, kit.white }) do
        c:ClearHiddenComponents()
        if valid(pawn) then c:HideActorComponents(pawn, false) end
        c:HideActorComponents(kit.blackBack, false)
        c:HideActorComponents(kit.whiteBack, false)
    end
end

-- Where the unit is now, and the camera for it (floating units drift a little even when almost frozen).
local function measure(job, yaw)
    local origin, extent, sphere = {}, {}, {}
    kismet():GetComponentBounds(job.unit.Mesh, origin, extent, sphere)
    job.origin = { X = origin.X, Y = origin.Y, Z = origin.Z }
    if math.max(extent.X, extent.Y, extent.Z) <= 0 then error("the unit has no size") end
    return pictures.unitCamera(job.origin, { X = extent.X, Y = extent.Y, Z = extent.Z }, yaw)
end

-- Puts a kit's cameras at the camera pose `cam` and its backdrops behind the unit.
local function aim(kit, job, cam)
    local yaw, pitch = math.rad(cam.rotation.Yaw), math.rad(cam.rotation.Pitch)
    local fx, fy, fz = math.cos(yaw) * math.cos(pitch), math.sin(yaw) * math.cos(pitch), math.sin(pitch)
    for _, c in ipairs({ kit.black, kit.white }) do
        c:GetOwner():K2_SetActorLocationAndRotation(cam.at, cam.rotation, false, {}, true)
        c.FOVAngle = cam.fov
    end
    local o, r = job.origin, cam.r
    for _, b in ipairs({ kit.blackBack, kit.whiteBack }) do
        b:K2_SetActorLocationAndRotation({ X = o.X + fx * r * 2.5, Y = o.Y + fy * r * 2.5, Z = o.Z + fz * r * 2.5 }, cam.rotation, false, {}, true)
        b:SetActorScale3D({ X = 0.05, Y = r * 0.2, Z = r * 0.2 }) -- (the cube is 100 units: a thin 20r square)
    end
end

-- A kit back to rest between units: not rendering, the whole scene but the crab and the backdrops.
local function rest(kit)
    for _, c in ipairs({ kit.black, kit.white }) do
        c.bCaptureEveryFrame = false
        c.PrimitiveRenderMode = 1 -- the whole scene
        c:ClearShowOnlyComponents()
    end
    hideExtras(kit)
end

-- Removes the units of finished jobs and the enemies they summoned meanwhile.
local function removeUnits(jobs)
    for _, job in ipairs(jobs) do
        if valid(job.unit) then
            pcall(function()
                if type(TACS_SetTeam) == "function" then TACS_SetTeam(job.unit:GetAddress(), 0) end
                job.unit:K2_DestroyActor()
            end)
        end
        job.unit = nil
    end
    if type(TACS_TakeChildren) == "function" then
        local list = { TACS_TakeChildren() }
        for i = 1, #list, 3 do
            local o = findUnit(list[i])
            if valid(o) then pcall(function() o:K2_DestroyActor() end) end
        end
    end
end

-- Removes everything a holder put in the world (units, cameras, backdrops, render targets), and undoes what it
-- changed.
local function cleanup(holders)
    for _, h in ipairs(holders) do
        if h.undo then pcall(h.undo) h.undo = nil end
        removeUnits(h.jobs or {})
        for _, a in ipairs(h.captures or {}) do
            if valid(a) then
                pcall(function()
                    a.CaptureComponent2D.bCaptureEveryFrame = false
                    a.CaptureComponent2D.bAlwaysPersistRenderingState = false
                    a:K2_DestroyActor()
                end)
            end
        end
        for _, a in ipairs(h.actors or {}) do if valid(a) then pcall(function() a:K2_DestroyActor() end) end end
        for _, rt in ipairs(h.targets or {}) do
            if valid(rt) then pcall(function() rendering():ReleaseRenderTarget2D(rt) end) end
        end
        h.captures, h.actors, h.targets, h.jobs = {}, {}, {}, {}
    end
end

local current -- the running pass: { holders = what it has in the world, finish = function }

-- Stops a running pass at its next step (it still calls its done) and removes what it put on the island.
function pictures.cancel()
    run = run + 1
    if current then
        local c = current
        current = nil
        cleanup(c.holders)
        c.finish()
    end
end

-- Takes the pictures of these unit ids, BATCH at a time. onProgress(done, total) after each batch (optional);
-- done(made, failedCount) once at the end, also when stopped or timed out (#ids * 2.5 s + 15 s; a batch of 8
-- takes about 7 s).
function pictures.takeUnits(ids, onProgress, done)
    pictures.cancel()
    local token = run
    ids = { table.unpack(ids) } -- (our own list: retries are added to it)
    local total, made, failedCount, finished = #ids, 0, 0, false
    local function finish()
        if finished then return end
        finished = true
        log.info("pictures: %d unit pictures made, %d failed", made, failedCount)
        if done then done(made, failedCount) end
    end
    local holder = { captures = {}, actors = {}, targets = {}, jobs = {} }
    local pass = { holders = { holder }, finish = finish }
    current = pass
    local tried = {}
    -- again: a live unit can be caught at a bad moment (hidden, mid-effect), so it gets one more try at the end
    local function fail(job, why, again)
        job.failed = true
        if again and not tried[job.id] then
            tried[job.id] = true
            ids[#ids + 1] = job.id
            total = #ids
            log.info("pictures: %s again later: %s", job.id, tostring(why))
            return
        end
        log.info("pictures: no picture of %s: %s", job.id, tostring(why))
        pictures.markFailed(job.id)
        failedCount = failedCount + 1
    end
    local function stop()
        if current == pass then current = nil end
        cleanup(pass.holders)
        finish()
    end
    ExecuteInGameThreadWithDelay(total * 2500 + 15000, log.guarded("pictures timeout", function()
        if token == run and not finished then
            log.info("pictures: the unit pass took too long, stopping it")
            pictures.cancel()
        end
    end))

    local cube = asset("/Engine/BasicShapes/Cube.Cube")
    local flat = asset("/Engine/EngineDebugMaterials/M_SimpleUnlitTranslucent.M_SimpleUnlitTranslucent")
    local pc = game.controller()
    local places = spots(BATCH)
    -- (a problem of the whole pass, not of any unit: nothing is marked failed, so the next arrival tries again)
    if not (cube and flat and pc and #places > 0 and type(TACS_SpawnEnemy) == "function" and pictures.ensureFolders()) then
        log.info("pictures: cannot take unit pictures now (assets, player, spawn points or folders missing)")
        return stop()
    end
    local kits = {}
    local okKits, whyKits = pcall(function()
        for k = 1, #places do kits[k] = makeKit(holder, cube, flat, places[k]) end
    end)
    if not okKits then
        log.info("pictures: cannot take unit pictures now: %s", tostring(whyKits))
        return stop()
    end
    local yaw = sunYaw()
    local work = pictures.dir .. "/work"

    local index = 0
    local function nextBatch()
        removeUnits(holder.jobs)
        for _, kit in ipairs(kits) do pcall(rest, kit) end
        if index >= total then return stop() end
        local jobs = {}
        for k = 1, #places do
            if index >= total then break end
            index = index + 1
            local job = { id = ids[index], kit = kits[k] }
            jobs[#jobs + 1] = job
            local ok, why = pcall(function()
                local unit = units.find(job.id)
                local class = unit and units.class(unit)
                if not class then error("unknown unit " .. tostring(job.id)) end
                local at = places[k]
                -- (on a team of its own with no enemy around, it stands idle: no attack, no "!" warning, no turning)
                local address, err = TACS_SpawnEnemy(class:GetAddress(), at.X, at.Y, at.Z, yaw + 215, IDLE_TEAM, 0)
                if not address or address == 0 then error(tostring(err)) end
                job.unit = findUnit(address)
                if not job.unit then error("spawned unit not found") end
            end)
            if not ok then fail(job, why, units.find(job.id) ~= nil) end
        end
        holder.jobs = jobs
        local function each(fn)
            for _, job in ipairs(jobs) do
                if not job.failed then
                    local ok, why = pcall(function()
                        if not valid(job.unit) then error("the unit is gone") end
                        fn(job)
                    end)
                    if not ok then fail(job, why, true) end
                end
            end
        end
        -- the units appear (their spawn effect), then almost freeze, turned to face the camera's side
        later(APPEAR, token, "pictures freeze", function()
            each(function(job)
                local address = job.unit:GetAddress()
                for _, w in ipairs(FindAllOf("WidgetComponent") or {}) do -- (its health bar)
                    if w:IsValid() and w:GetOwner():GetAddress() == address then w:SetVisibility(false, true) end
                end
                -- (almost frozen, not quite: a unit at time 0 no longer updates its bounds after the turn)
                job.unit.CustomTimeDilation = 0.001
                local r = job.unit:K2_GetActorRotation()
                job.unit:K2_SetActorRotation({ Pitch = r.Pitch, Yaw = yaw + 215, Roll = r.Roll }, false)
            end)
            -- the cameras go to their units and render the full scene while their brightness settles
            later(TURN, token, "pictures aim", function()
                each(function(job)
                    aim(job.kit, job, measure(job, yaw))
                    job.kit.black.bCaptureEveryFrame = true
                    job.kit.white.bCaptureEveryFrame = true
                end)
                -- both shots of every unit, in one frame, showing only the unit and the backdrop
                later(SETTLE, token, "pictures capture", function()
                    each(function(job)
                        local kit = job.kit
                        aim(kit, job, measure(job, yaw))
                        for _, p in ipairs({ { kit.black, kit.blackBack }, { kit.white, kit.whiteBack } }) do
                            p[1].bCaptureEveryFrame = false
                            p[1]:ClearHiddenComponents()
                            p[1].PrimitiveRenderMode = 2 -- only the listed actors
                            p[1]:ShowOnlyActorComponents(job.unit, false)
                            p[1]:ShowOnlyActorComponents(p[2], false)
                        end
                        kit.black:CaptureScene()
                        kit.white:CaptureScene()
                    end)
                    -- and again a moment later: what a camera draws is decided partly from its previous frame
                    -- (it kept its state to keep its brightness), so the first shot can miss the backdrop
                    later(100, token, "pictures capture again", function()
                        each(function(job)
                            job.kit.black:CaptureScene()
                            job.kit.white:CaptureScene()
                        end)
                        later(1000, token, "pictures export", function()
                            for _, job in ipairs(jobs) do
                                if not job.failed then
                                    local b, w = job.id .. "_black.png", job.id .. "_white.png"
                                    local ok, why = pcall(function()
                                        rendering():ExportRenderTarget(pc, job.kit.blackRT, work, b)
                                        rendering():ExportRenderTarget(pc, job.kit.whiteRT, work, w)
                                    end)
                                    if ok then
                                        local called, made_, err = pcall(TACS_ClearPicture, work .. "/" .. b, work .. "/" .. w, pictures.path("units", job.id), SIZE)
                                        if called and made_ then made = made + 1 else fail(job, called and err or made_, true) end
                                    else
                                        fail(job, why, true)
                                    end
                                    os.remove(work .. "/" .. b)
                                    os.remove(work .. "/" .. w)
                                end
                            end
                            if onProgress then pcall(onProgress, math.min(index, total), total) end
                            later(100, token, "pictures next", nextBatch)
                        end)
                    end)
                end)
            end)
        end)
    end
    nextBatch()
end

-- ----- The island picture -----
-- A real screenshot through the game's own camera (HighResShot), so it looks exactly as the game does: the view
-- goes for a moment to a camera looking down ISLAND_PITCH degrees at the island along the sun's direction, far
-- enough that the whole island fits (FOV 60); the crab is hidden for the shot. The screenshot leaves out the HUD
-- and the sandbox's screens.
local ISLAND_W, ISLAND_H, ISLAND_FOV, ISLAND_PITCH, ISLAND_ROOM = 640, 360, 60, -55, 1.6
local VIEW_SETTLE = 1500 -- ms: the game camera's brightness after the cut

-- How far the island reaches and how high it stands, from its scenery pieces (static meshes): each piece's
-- outer edge (its bounds), the furthest tenth left out; between 1x and 1.8x as far as its spawn points
-- (travel.size).
-- Left out: pieces bigger than the island could be (the sea, a backdrop) and pieces further than 2.5x the spawn
-- points (far-off decoration such as icebergs and other rocks).
local function islandShape(short, centre)
    local edges, tops = {}, {}
    local spawnReach = travel.size() or 3000
    for _, a in ipairs(FindAllOf("StaticMeshActor") or {}) do
        if a:IsValid() and a:GetFullName():find(short, 1, true) then
            local origin, extent = {}, {}
            local ok = pcall(function() a:GetActorBounds(false, origin, extent, false) end)
            if ok and origin.X then
                local d = math.sqrt((origin.X - centre.X) ^ 2 + (origin.Y - centre.Y) ^ 2)
                local size = math.max(extent.X, extent.Y)
                if d <= spawnReach * 2.5 and size <= spawnReach * 2 then
                    edges[#edges + 1] = d + size
                    tops[#tops + 1] = origin.Z + extent.Z
                end
            end
        end
    end
    -- too few pieces to tell (an island made of one big mesh): the spawn points' reach with room
    local radius, top = math.max(spawnReach * 1.4, 12000), centre.Z
    if #edges >= 10 then
        table.sort(edges)
        table.sort(tops)
        -- (no more than 1.8x the spawn points: decoration spread over a desert plain made islands tiny)
        radius = math.min(math.max(spawnReach, edges[math.ceil(#edges * 0.9)]), spawnReach * 1.8)
        top = math.max(top, tops[math.ceil(#tops * 0.9)])
    end
    log.info("pictures: island %s: %d scenery pieces, reaches %.0f (spawn points %.0f), top %.0f above its middle", short, #edges, radius, spawnReach, top - centre.Z)
    return radius, top
end

-- Takes the picture of the island the crab is on, if it has none yet. done(made) once, within 10 s.
function pictures.takeIsland(short, done)
    if pictures.has("islands", short) or not pictures.canRender() or not pictures.ensureFolders() then return done(false) end
    pictures.cancel()
    local token = run
    local finished = false
    local job = { captures = {}, actors = {}, targets = {}, jobs = {} }
    local function finish(made)
        if finished then return end
        finished = true
        if current and current.holders[1] == job then current = nil end
        cleanup({ job })
        log.info("pictures: island %s %s", short, made and "pictured" or "not pictured")
        done(made)
    end
    current = { holders = { job }, finish = function() finish(false) end }
    ExecuteInGameThreadWithDelay(10000, log.guarded("island picture timeout", function()
        if token == run and not finished then pictures.cancel() end -- (also stops its pending steps)
    end))
    local path = pictures.path("islands", short)
    local ok, why = pcall(function()
        local centre, pc, pawn = travel.centre(), game.controller(), game.pawn()
        if not (centre and pc) then error("not on an island") end
        local radius, top = islandShape(short, centre)
        -- aimed at the island's middle, half way up; the island (2 x radius across) fills the picture's width
        local target = { X = centre.X, Y = centre.Y, Z = (centre.Z + top) / 2 }
        -- (a tall island needs as much room as a wide one: its peak comes toward the camera)
        local d = math.max(radius, (top - centre.Z) * 1.5) * ISLAND_ROOM / math.tan(math.rad(ISLAND_FOV / 2))
        local yaw, pitch = math.rad(sunYaw()), math.rad(ISLAND_PITCH)
        local at = { X = target.X - math.cos(yaw) * math.cos(pitch) * d, Y = target.Y - math.sin(yaw) * math.cos(pitch) * d, Z = target.Z - math.sin(pitch) * d }
        local rot = { Pitch = ISLAND_PITCH, Yaw = math.deg(yaw), Roll = 0 }
        local cam = spawn("/Script/Engine.CameraActor", at, rot)
        job.actors[1] = cam
        cam.CameraComponent.FieldOfView = ISLAND_FOV
        cam.CameraComponent.bConstrainAspectRatio = false
        local before = pc:GetViewTarget()
        local hidden = valid(pawn) and pawn.bHidden
        job.undo = function()
            if valid(pc) then
                local back = valid(before) and before or game.pawn()
                if valid(back) then pc:SetViewTargetWithBlend(back, 0, 0, 0, false) end
            end
            if valid(pawn) then pawn:SetActorHiddenInGame(hidden and true or false) end
        end
        if valid(pawn) then pawn:SetActorHiddenInGame(true) end
        pc:SetViewTargetWithBlend(cam, 0, 0, 0, false)
    end)
    if not ok then
        log.info("pictures: island %s: %s", short, tostring(why))
        return finish(false)
    end
    later(VIEW_SETTLE, token, "island picture", function()
        local pc = game.controller()
        kismet():ExecuteConsoleCommand(pc, string.format('HighResShot %dx%d filename="%s"', ISLAND_W, ISLAND_H, path), pc)
        local waited = 0
        local function poll()
            if pictures.has("islands", short) then return later(200, token, "island picture written", function() finish(true) end) end
            waited = waited + 250
            if waited >= 6000 then return finish(false) end
            later(250, token, "island picture wait", poll)
        end
        later(250, token, "island picture wait", poll)
    end)
end

pcall(pictures.upgrade)

return pictures
