-- Direct scenario (headless): a battle setup is captured, written, and applied again after everything was
-- changed: the units come back where they stood with their team, type, buff and strength (and units placed
-- since are gone), the look, the rules, the modifiers and the camera are as saved. A unit type that no longer
-- exists is counted as not placed.
return function(T)
    local travel, army, game, saves, settings, modifiers, looks, camera = T.require("travel"), T.require("army"), T.require("game"),
        T.require("saves"), T.require("settings"), T.require("modifiers"), T.require("looks"), T.require("camera")
    local kismet = StaticFindObject("/Script/Engine.Default__KismetSystemLibrary")
    local none = { R = 0, G = 0, B = 0, A = 0 }
    local savedSettings = { timeLimit = settings.get("timeLimit"), battleSpeed = settings.get("battleSpeed"), mods = {} }
    for _, m in ipairs(modifiers.list) do savedSettings.mods[m.key] = modifiers.isOn(m) end
    local function restore()
        settings.set("timeLimit", savedSettings.timeLimit)
        settings.set("battleSpeed", savedSettings.battleSpeed)
        for _, m in ipairs(modifiers.list) do modifiers.set(m, savedSettings.mods[m.key]) end
    end
    local function setMods(on)
        for _, m in ipairs(modifiers.list) do modifiers.set(m, on[m.key] == true) end
    end
    local dist = T.dist

    local arrived
    travel.toIsland(T.island, function(ok) arrived = ok end)
    T.waitFor("arrived", function() return arrived ~= nil end, 40000, function()
        T.later(2000, function()
            local c = game.pawn():K2_GetActorLocation()
            local centre = travel.centre()
            local dx, dy = centre.X - c.X, centre.Y - c.Y
            local len = math.sqrt(dx * dx + dy * dy)
            dx, dy = dx / len, dy / len
            local function ground(along, across)
                local x, y = c.X + dx * along - dy * across, c.Y + dy * along + dx * across
                local hit = {}
                if kismet:LineTraceSingle(game.controller(), { X = x, Y = y, Z = c.Z + 3000 }, { X = x, Y = y, Z = c.Z - 20000 }, 0, false, { game.pawn() }, 0, hit, true, none, none, 0) then
                    return { X = hit.ImpactPoint.X, Y = hit.ImpactPoint.Y, Z = hit.ImpactPoint.Z }
                end
            end
            camera.start({ X = c.X, Y = c.Y, Z = c.Z })
            -- the setup
            local strong = { island = 14, nightmare = true, ultraChaos = false, impossible = false }
            army.place("red", "Crab", ground(500, 0), 10)
            army.place("red", "Crab", ground(500, 300), 20)
            army.place("red", "Pumpkin", ground(600, 600), 30, 3, strong)
            army.place("blue", "Ant", ground(1500, 0), 190)
            army.place("blue", "Ant", ground(1500, 300), 200)
            looks.apply(1)
            settings.set("timeLimit", 120)
            settings.set("battleSpeed", 2)
            setMods({ modThickSkin = true, modHeavy = true })
            local camAt = ground(800, 150)
            camAt.Z = camAt.Z + 2500
            camera.moveTo(camAt)
            camera.look(-40, 33)
            T.later(500, function()
                local before = army.layout()
                local camBefore = camera.location()
                local data = saves.capture()
                local file = saves.write(data)
                T.check(file ~= nil, "the setup is written (" .. tostring(file) .. ")")
                T.check(#data.units == 5 and data.island == T.island and data.look == 1, string.format("captured: %d units on %s, look %s",
                    #data.units, tostring(data.island), tostring(data.look)))

                -- change everything
                army.clear()
                army.place("blue", "Crab", ground(1000, 0), 0)
                looks.apply(0)
                settings.set("timeLimit", 0)
                settings.set("battleSpeed", 1)
                setMods({})
                local away = ground(300, -500)
                away.Z = away.Z + 4000
                camera.moveTo(away)
                camera.look(-70, 120)

                T.later(500, function()
                    local back = saves.read(file)
                    local placed, failed = saves.apply(back)
                    T.check(placed == 5 and failed == 0, string.format("all units placed back (%d placed, %d not)", placed or -1, failed or -1))
                    local now = army.layout()
                    local ok = #now.red == 3 and #now.blue == 2
                    for _, team in ipairs({ "red", "blue" }) do
                        for i, u in ipairs(before[team]) do
                            local v = now[team][i]
                            ok = ok and v and v.id == u.id and v.buff == u.buff and dist({ X = v.x, Y = v.y, Z = v.z }, { X = u.x, Y = u.y, Z = u.z }) < 1
                                and math.abs(v.yaw - u.yaw) < 0.5 and v.strength.island == u.strength.island
                                and v.strength.nightmare == u.strength.nightmare
                        end
                    end
                    T.check(ok, "the units are back where they stood, with team, type, buff and strength (and the other unit is gone)")
                    T.check(looks.current() == 1, "the look is back (" .. tostring(looks.current()) .. ")")
                    T.check(settings.get("timeLimit") == 120 and settings.get("battleSpeed") == 2, "the rules are back")
                    local mods = {}
                    for _, m in ipairs(modifiers.list) do if modifiers.isOn(m) then mods[#mods + 1] = m.key end end
                    table.sort(mods)
                    T.check(table.concat(mods, ",") == "modHeavy,modThickSkin", "exactly the saved modifiers are on (" .. table.concat(mods, ",") .. ")")
                    T.check(dist(camera.location(), camBefore) < 5 and math.abs(camera.view().Pitch + 40) < 1 and math.abs(camera.view().Yaw - 33) < 1,
                        string.format("the camera is back (%.0f away)", dist(camera.location(), camBefore)))

                    -- a bad value in a save (hand-edited) never stops the load half way
                    local broken = { look = 0, timeLimit = 60, battleSpeed = 1, modifiers = 5, units = back.units }
                    local okApply, p3 = pcall(saves.apply, broken)
                    T.check(okApply and p3 == 5, "a save with a broken modifiers line still loads its units (" .. tostring(okApply) .. ", " .. tostring(p3) .. ")")

                    -- a unit type that no longer exists
                    back.units[#back.units + 1] = { team = "red", id = "NoSuchUnit", buff = 0, strength = { island = 1 }, x = 0, y = 0, z = 0, yaw = 0 }
                    local p2, f2 = saves.apply(back)
                    T.check(p2 == 5 and f2 == 1, string.format("an unknown unit type is counted as not placed (%d placed, %d not)", p2 or -1, f2 or -1))

                    saves.delete(file)
                    army.clear()
                    looks.apply(0)
                    camera.stop()
                    restore()
                    T.done()
                end)
            end)
        end)
    end)
end
