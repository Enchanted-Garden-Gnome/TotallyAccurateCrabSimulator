-- Direct scenario (headless; windowed adds a screenshot of every kind of shot): the cinematic camera's director.
--   C starts it with a wide shot and letterbox bars; every kind of shot can be filmed and keeps a living unit in
--   view, above the ground, with its own lens; on its own it cuts between several kinds; a notable death gets
--   the kill cam in slow motion (a plain one does not); paused, the picture holds; after the battle it holds
--   its last picture; leaving it removes the bars and restores the lens.
return function(T)
    local travel, army, battle, game, settings, camera, watch, director, ui =
        T.require("travel"), T.require("army"), T.require("battle"), T.require("game"), T.require("settings"),
        T.require("camera"), T.require("watch"), T.require("director"), T.require("ui")
    local GPS = StaticFindObject("/Script/Engine.Default__GameplayStatics")
    local kismet = StaticFindObject("/Script/Engine.Default__KismetSystemLibrary")
    local none = { R = 0, G = 0, B = 0, A = 0 }
    local function dilation() return GPS:GetGlobalTimeDilation(game.controller()) end
    local dist = T.dist
    local saved = { timeLimit = settings.get("timeLimit"), battleSpeed = settings.get("battleSpeed") }

    -- the ground under the camera, looking from just above it (trees over it and units are not ground)
    local crabClass = StaticFindObject("/Script/CrabChampions.CrabC")
    local function groundBelow(p)
        local ignore = { game.pawn() }
        for _ = 1, 4 do
            local hit = {}
            if not kismet:LineTraceSingle(game.controller(), { X = p.X, Y = p.Y, Z = p.Z + 100 }, { X = p.X, Y = p.Y, Z = p.Z - 20000 }, 0, false, ignore, 0, hit, true, none, none, 0) then return nil end
            local a = hit.Actor and hit.Actor:Get()
            if not (a and a:IsValid() and a:IsA(crabClass)) then return hit.ImpactPoint.Z end
            ignore[#ignore + 1] = a
        end
    end
    -- is the line from the camera to this unit free of the island (rocks, ground)?
    local function clearTo(u)
        local c, l = camera.location(), u.object:K2_GetActorLocation()
        local hit = {}
        if not kismet:LineTraceSingle(game.controller(), c, { X = l.X, Y = l.Y, Z = l.Z + 40 }, 0, false, { game.pawn() }, 0, hit, true, none, none, 0) then return true end
        local a = hit.Actor and hit.Actor:Get()
        return a ~= nil and a:IsValid() and a:IsA(crabClass)
    end
    -- the smallest angle between the view and a living unit (degrees)
    local function unitInView()
        local c, r = camera.location(), camera.view()
        local p, y = math.rad(r.Pitch), math.rad(r.Yaw)
        local fx, fy, fz = math.cos(p) * math.cos(y), math.cos(p) * math.sin(y), math.sin(p)
        local best, unit = 180, nil
        for _, u in ipairs(battle.units()) do
            if u.alive and u.object:IsValid() then
                local l = u.object:K2_GetActorLocation()
                local dx, dy, dz = l.X - c.X, l.Y - c.Y, l.Z + 40 - c.Z
                local d = math.sqrt(dx * dx + dy * dy + dz * dz)
                local a = d > 1 and math.deg(math.acos(math.max(-1, math.min(1, (dx * fx + dy * fy + dz * fz) / d)))) or 180
                if a < best then best, unit = a, u end
            end
        end
        return best, unit
    end

    local arrived
    travel.toIsland(T.island, function(ok) arrived = ok end)
    T.waitFor("arrived", function() return arrived ~= nil end, 30000, function()
        T.later(2000, function()
            local c = game.pawn():K2_GetActorLocation()
            local centre = travel.centre()
            local dx, dy = centre.X - c.X, centre.Y - c.Y
            local len = math.sqrt(dx * dx + dy * dy)
            dx, dy = dx / len, dy / len
            local function ground(along, across)
                along, across = along + 1800, across or 0
                local x, y = c.X + dx * along - dy * across, c.Y + dy * along + dx * across
                local hit = {}
                if kismet:LineTraceSingle(game.controller(), { X = x, Y = y, Z = c.Z + 3000 }, { X = x, Y = y, Z = c.Z - 20000 }, 0, false, { game.pawn() }, 0, hit, true, none, none, 0) then
                    return { X = hit.ImpactPoint.X, Y = hit.ImpactPoint.Y, Z = hit.ImpactPoint.Z }
                end
            end
            settings.set("timeLimit", 0)
            settings.set("battleSpeed", 1)
            for i = 0, 4 do
                army.place("red", "Crab", ground(450, -500 + i * 250), 0)
                army.place("blue", "Crab", ground(1150, -500 + i * 250), 180)
            end
            army.place("red", "EliteFireCrab", ground(250, 0), 0)
            army.place("blue", "EliteFireCrab", ground(1350, 0), 180)
            local result
            T.check(battle.start(function(r) result = r end), "a battle starts (5 Crabs and an Elite Fire Crab a side)")
            local function guard(on)
                for _, u in ipairs(battle.units()) do
                    if u.object:IsValid() then
                        u.object.bIsInvulnerable = on
                        u.object.bIsImmuneToKnockbacks = true
                    end
                end
            end
            guard(true)
            camera.start(ground(800, 0))
            T.require("gamehud").hide() -- (the sandbox hides it on its setup screen, which this test skips)
            T.later(1000, function()
                watch.toggleCinematic()
                T.check(camera.mode() == "cinematic" and director.kind() == "wide", "C: the director opens on a wide shot (" .. tostring(director.shot()) .. ")")
                T.check(ui.findShown("Letterbox"), "...with letterbox bars")

                -- every kind of shot
                local kinds = { "wide", "overhead", "flyover", "ground", "chase", "closeup", "duel" }
                local fovs = {}
                local function shot(i)
                    if i > #kinds then
                        T.check(fovs.closeup and fovs.ground and fovs.ground - fovs.closeup > 20,
                            string.format("shots have their own lens (close-up %.0f, ground %.0f degrees)", fovs.closeup or 0, fovs.ground or 0))
                        -- 5. on its own: several kinds of shot
                        local seen, n = {}, 0
                        local polls = 0
                        local function poll()
                            local k = director.kind()
                            if k and not seen[k] then seen[k] = true n = n + 1 end
                            polls = polls + 1
                            if polls < 40 then return T.later(500, poll) end
                            T.check(n >= 3, string.format("on its own the director cuts between kinds of shot (%d kinds in 20 s)", n))
                            -- 6. kill cams
                            T.check(not director.onDeath({ team = "red", id = "Crab", how = "eliminated", at = ground(500, 0), kills = 0 }),
                                "a plain death gets no kill cam")
                            T.check(director.onDeath({ team = "blue", id = "EliteFireCrab", how = "eliminated", at = ground(1000, 0), kills = 0 }),
                                "an elite's death gets the kill cam")
                            T.later(300, function()
                                T.check(director.kind() == "killcam" and math.abs(dilation() - 0.3) < 0.02,
                                    string.format("...in slow motion (%s, %.2f)", tostring(director.shot()), dilation()))
                                T.later(3500, function()
                                    T.check(math.abs(dilation() - 1) < 0.01 and director.kind() ~= "killcam",
                                        string.format("...then normal speed and another shot (%.2f, %s)", dilation(), tostring(director.shot())))
                                    -- 7. paused, the picture holds
                                    battle.togglePause()
                                    local at = camera.location()
                                    T.later(1500, function()
                                        T.check(dist(at, camera.location()) < 1, string.format("paused, the picture holds (moved %.1f)", dist(at, camera.location())))
                                        battle.togglePause()
                                        -- 8. to the end of the battle
                                        guard(false)
                                        battle.setSpeed(4)
                                        T.waitFor("the battle's end", function() return result ~= nil end, 120000, function()
                                            local last = camera.location()
                                            T.later(1000, function()
                                                T.check(camera.mode() == "cinematic" and dist(last, camera.location()) < 1,
                                                    "after the battle the director holds its last picture")
                                                watch.free()
                                                T.later(300, function()
                                                    T.check(camera.mode() == "free" and not ui.findShown("Letterbox") and math.abs(camera.fov() - 90) < 0.1,
                                                        "back to the free camera: no bars, normal lens")
                                                    army.clear()
                                                    camera.stop()
                                                    T.require("gamehud").show()
                                                    settings.set("timeLimit", saved.timeLimit)
                                                    settings.set("battleSpeed", saved.battleSpeed)
                                                    T.done()
                                                end)
                                            end)
                                        end)
                                    end)
                                end)
                            end)
                        end
                        return poll()
                    end
                    local k = kinds[i]
                    T.check(director.play(k), "the " .. k .. " shot can be filmed")
                    -- (windowed: the picture is taken a second or so after it is asked for)
                    if not T.headless() then T.later(200, function() T.shot("shot_" .. i .. "_" .. k) end) end
                    T.later(1800, function()
                        local loc = camera.location()
                        local g = groundBelow(loc)
                        local angle, seen = unitInView()
                        fovs[k] = camera.fov()
                        T.check(director.kind() == k, string.format("...it is still on (%s)", tostring(director.shot())))
                        T.check(not g or loc.Z > g + 30, string.format("...above the ground (%s)", g and string.format("%.0f over it", loc.Z - g) or "over the sea"))
                        T.check(seen and clearTo(seen), "...with nothing solid between it and the unit in view")
                        T.check(angle < 30, string.format("...with a unit in view (%.0f degrees off the middle)", angle))
                        shot(i + 1)
                    end)
                end
                T.later(1500, function() shot(1) end)
            end)
        end)
    end)
end
