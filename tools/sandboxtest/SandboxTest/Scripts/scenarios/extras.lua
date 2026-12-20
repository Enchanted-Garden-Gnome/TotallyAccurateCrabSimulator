-- Direct scenario (headless): battle extras.
--   - Pause holds the battle: its clock, the units and the hazard rain all stop; the speeds 0.25x-4x change the
--     game's time speed mid-battle, and the rain keeps pace with battle time.
--   - The follow camera circles its unit at its distance and goes on to a teammate when the unit dies; the
--     cinematic camera turns by itself; both go back to the free camera.
--   - Every death is reported for the kill feed, with its killer when a unit of the other team killed it.
--   - Swap sides: the armies trade teams where they stand.
return function(T)
    local travel, army, battle, game, settings, camera, watch, setup, modifiers, hazards =
        T.require("travel"), T.require("army"), T.require("battle"), T.require("game"), T.require("settings"),
        T.require("camera"), T.require("watch"), T.require("setup"), T.require("modifiers"), T.require("hazards")
    local GPS = StaticFindObject("/Script/Engine.Default__GameplayStatics")
    local kismet = StaticFindObject("/Script/Engine.Default__KismetSystemLibrary")
    local none = { R = 0, G = 0, B = 0, A = 0 }
    local function dilation() return GPS:GetGlobalTimeDilation(game.controller()) end
    local function gameTime() return GPS:GetTimeSeconds(game.controller()) end
    local function copy(v) return { X = v.X, Y = v.Y, Z = v.Z } end
    local dist = T.dist
    local rain
    for _, m in ipairs(modifiers.list) do if m.key == "modBarrelRain" then rain = m end end
    local saved = { timeLimit = settings.get("timeLimit"), battleSpeed = settings.get("battleSpeed"), rain = modifiers.isOn(rain) }
    local function restoreSettings()
        settings.set("timeLimit", saved.timeLimit)
        settings.set("battleSpeed", saved.battleSpeed)
        modifiers.set(rain, saved.rain)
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
            -- (chosen on Tropical_Arena_C, where tests first ran: flat from 200 to 1400 along, -800 to 1600 across,
            -- with `along` shifted by 1800; also flat on Tropical_Arena_E, the default T.island)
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
            modifiers.set(rain, true)
            for i = 0, 2 do
                army.place("red", "Crab", ground(400, -300 + i * 300), 0)
                army.place("blue", "Crab", ground(1200, -300 + i * 300), 180)
            end
            local deaths, result = {}, nil
            battle.onKill(function(d) deaths[#deaths + 1] = d end)
            T.check(battle.start(function(r) result = r end), "a battle starts (3 red and 3 blue Crabs, Barrel Rain)")
            local function units(team)
                local out = {}
                for _, u in ipairs(battle.units()) do if u.team == team and u.alive then out[#out + 1] = u end end
                return out
            end
            -- nobody dies before the kill check
            local function guard(on)
                for _, u in ipairs(battle.units()) do
                    if u.object:IsValid() then
                        u.object.bIsInvulnerable = on
                        u.object.bIsImmuneToKnockbacks = true -- (barrel blasts would throw them off the island)
                    end
                end
            end
            guard(true)
            camera.start(ground(800, 0))

            T.later(1500, function()
                -- 1. pause
                battle.togglePause()
                local t0, drops0 = gameTime(), hazards.appeared()
                local at0 = {}
                for i, u in ipairs(battle.units()) do at0[i] = copy(u.object:K2_GetActorLocation()) end
                T.later(2000, function()
                    T.check(battle.paused() and dilation() < 0.001, string.format("paused: time all but stops (%.5f)", dilation()))
                    T.check(gameTime() - t0 < 0.01, string.format("...the battle clock holds (%.4f s in 2 s)", gameTime() - t0))
                    T.check(hazards.appeared() == drops0, string.format("...and no rain falls (%d drops in 2 s)", hazards.appeared() - drops0))
                    local moved = 0
                    for i, u in ipairs(battle.units()) do
                        if at0[i] and u.object:IsValid() then moved = math.max(moved, dist(at0[i], u.object:K2_GetActorLocation())) end
                    end
                    T.check(moved < 5, string.format("...and the units hold still (most moved %.1f)", moved))

                    -- 2. speed 4x (also unpauses)
                    battle.setSpeed(4)
                    local t1, drops1 = gameTime(), hazards.appeared()
                    T.check(not battle.paused() and math.abs(dilation() - 4) < 0.01, string.format("4x: time runs at 4x (%.2f)", dilation()))
                    T.later(1500, function()
                        local passed, drops = gameTime() - t1, hazards.appeared() - drops1
                        T.check(passed > 4.5, string.format("...the battle clock runs 4x (%.1f s in 1.5 s)", passed))
                        T.check(drops >= passed / 0.5 - 3, string.format("...and the rain keeps pace with battle time (%d drops in %.1f s)", drops, passed))
                        battle.setSpeed(0.25)
                        T.check(math.abs(dilation() - 0.25) < 0.01, string.format("0.25x: time runs at 0.25x (%.2f)", dilation()))
                        battle.setSpeed(1)

                        -- 3. follow camera
                        local red = units("red")
                        watch.follow(red[1])
                        T.later(2500, function()
                            local target = watch.followed()
                            local m = target.object:K2_GetActorLocation()
                            local d = dist(camera.location(), { X = m.X, Y = m.Y, Z = m.Z + 60 })
                            T.check(camera.mode() == "follow" and math.abs(d - 2200) < 400, string.format("the follow camera circles its unit (%.0f away)", d))
                            T.check((watch.status() or ""):find("FOLLOWING RED CRAB") ~= nil, "...and the HUD line names it (" .. tostring(watch.status()) .. ")")
                            target.object:K2_DestroyActor()
                            T.later(2000, function()
                                local now = watch.followed()
                                T.check(camera.mode() == "follow" and now and now ~= target and now.team == "red",
                                    "when it dies the camera follows a living teammate")

                                -- 4. cinematic camera
                                watch.toggleCinematic()
                                local yaw0 = camera.rotation().Yaw
                                T.later(2500, function()
                                    local turned = camera.rotation().Yaw - yaw0
                                    T.check(camera.mode() == "cinematic" and turned > 8, string.format("the cinematic camera turns by itself (%.0f degrees in 2.5 s)", turned))
                                    T.check((watch.status() or ""):find("^CINEMATIC CAMERA · ") ~= nil, "...and the HUD line says so (" .. tostring(watch.status()) .. ")")
                                    watch.toggleCinematic()
                                    T.check(camera.mode() == "free" and watch.status() == nil, "C again: the free camera")

                                    -- 5. kills: let them fight
                                    guard(false)
                                    battle.setSpeed(2)
                                    T.waitFor("the battle's end", function() return result ~= nil end, 90000, function()
                                        local gone, killed = false, 0
                                        for _, d in ipairs(deaths) do
                                            if d.how == "gone" and d.team == "red" then gone = true end
                                            if d.killer and d.killer.team ~= d.team and d.killer.id == "Crab" then killed = killed + 1 end
                                        end
                                        T.check(gone, "the removed unit is reported as gone, with no killer")
                                        T.check(killed >= 1, string.format("deaths are reported with their killer (%d of %d)", killed, #deaths))
                                        T.check(math.abs(dilation() - 1) < 0.01, string.format("normal speed after the battle (%.2f)", dilation()))
                                        T.check(battle.speed() == nil and not battle.paused(), "no battle speed once it is over")
                                        army.clear()

                                        -- 6. swap sides
                                        local a, b, z = ground(500, 0), ground(500, 400), ground(1300, 0)
                                        army.place("red", "Crab", a, 0)
                                        army.place("red", "Crab", b, 0)
                                        army.place("blue", "Ant", z, 180)
                                        setup.swapSides()
                                        local l = army.layout()
                                        local antRed = l.red[1] and l.red[1].id == "Ant" and dist({ X = l.red[1].x, Y = l.red[1].y, Z = l.red[1].z }, z) < 50
                                        T.check(#l.red == 1 and #l.blue == 2 and antRed, string.format("swap sides: the armies trade teams where they stand (red %d, blue %d)", #l.red, #l.blue))
                                        army.clear()
                                        camera.stop()
                                        restoreSettings()
                                        T.done()
                                    end)
                                end)
                            end)
                        end)
                    end)
                end)
            end)
        end)
    end)
end
