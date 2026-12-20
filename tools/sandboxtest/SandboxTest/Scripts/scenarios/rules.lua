-- Direct scenario (headless): the Rules panel's settings. Battle speed is the game's time speed while a battle
-- runs and normal speed after it (stopped, timed out, after the winner splash, after leaving the island); a
-- time limit stops a battle that would not end on its own after that much battle time, with no winner.
return function(T)
    local travel, army, battle, game, settings, splash = T.require("travel"), T.require("army"), T.require("battle"), T.require("game"),
        T.require("settings"), T.require("splash")
    local GPS = StaticFindObject("/Script/Engine.Default__GameplayStatics")
    local kismet = StaticFindObject("/Script/Engine.Default__KismetSystemLibrary")
    local none = { R = 0, G = 0, B = 0, A = 0 }
    local function dilation() return GPS:GetGlobalTimeDilation(game.controller()) end
    local savedLimit, savedSpeed = settings.get("timeLimit"), settings.get("battleSpeed")
    local function restoreSettings() settings.set("timeLimit", savedLimit) settings.set("battleSpeed", savedSpeed) end

    local arrived
    travel.toIsland(T.island, function(ok) arrived = ok end)
    T.waitFor("arrived", function() return arrived ~= nil end, 30000, function()
        T.later(2000, function()
            local c = game.pawn():K2_GetActorLocation()
            local centre = travel.centre()
            local dx, dy = centre.X - c.X, centre.Y - c.Y
            local len = math.sqrt(dx * dx + dy * dy)
            dx, dy = dx / len, dy / len
            local function ground(along)
                local x, y = c.X + dx * along, c.Y + dy * along
                local hit = {}
                if kismet:LineTraceSingle(game.controller(), { X = x, Y = y, Z = c.Z + 3000 }, { X = x, Y = y, Z = c.Z - 20000 }, 0, false, { game.pawn() }, 0, hit, true, none, none, 0) then
                    return { X = hit.ImpactPoint.X, Y = hit.ImpactPoint.Y, Z = hit.ImpactPoint.Z }
                end
            end
            local function placeTwo()
                army.place("red", "Crab", ground(600), 0)
                army.place("blue", "Crab", ground(1400), 180)
            end

            -- 1. speed 0.5, stopped by End
            settings.set("timeLimit", 0)
            settings.set("battleSpeed", 0.5)
            placeTwo()
            local ended
            T.check(battle.start(function() ended = true end), "a battle at 0.5x starts")
            T.later(800, function()
                T.check(math.abs(dilation() - 0.5) < 0.01, string.format("time runs at 0.5x during the battle (%.2f)", dilation()))
                battle.stop()
                T.check(ended and math.abs(dilation() - 1) < 0.01, string.format("...and at normal speed once it is stopped (%.2f)", dilation()))
                army.clear()

                -- 2. a 1-minute limit at 2x: units that cannot die; the battle stops after 60 s of battle time
                settings.set("timeLimit", 60)
                settings.set("battleSpeed", 2)
                army.place("red", "AncientRock", ground(400), 0) -- (rocks do not move, so nothing is knocked off)
                army.place("blue", "AncientRock", ground(1900), 180)
                local result
                T.check(battle.start(function(r) result = r end), "a battle with a 1-minute limit starts")
                for _, u in ipairs(army.units()) do -- (nobody can die, so nobody can win)
                    u.object.bIsInvulnerable = true
                    u.object.HC.bCanBeEliminated = false
                end
                T.later(500, function()
                    T.check(math.abs(dilation() - 2) < 0.01, string.format("time runs at 2x (%.2f)", dilation()))
                end)
                T.waitFor("the time limit", function() return result ~= nil end, 45000, function()
                    T.check(result.winner == nil, "the time limit ends it with no winner")
                    T.check(math.abs(result.seconds - 60) < 1.5, string.format("...after 60 s of battle time (%.1f)", result.seconds))
                    T.check(math.abs(dilation() - 1) < 0.01, string.format("...and time is back at normal speed (%.2f)", dilation()))
                    army.clear()
                    local splashDone
                    splash.show(nil, function() splashDone = true end)
                    T.waitFor("the splash", function() return splashDone end, 8000, function()
                        T.check(math.abs(dilation() - 1) < 0.01, string.format("normal speed after the splash (%.2f)", dilation()))
                        -- 3. leaving the island during a fast battle puts time back too
                        settings.set("timeLimit", 0)
                        placeTwo()
                        battle.start(function() end)
                        travel.toLobby(function()
                            T.later(1500, function()
                                T.check(math.abs(dilation() - 1) < 0.01, string.format("normal speed after leaving the island (%.2f)", dilation()))
                                army.clear()
                                restoreSettings()
                                T.done()
                            end)
                        end)
                    end)
                end)
            end)
        end)
    end)
end
