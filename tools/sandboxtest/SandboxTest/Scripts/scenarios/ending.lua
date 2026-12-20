-- Direct scenario (headless): the battle reports its end as soon as the last unit of a team is gone (no
-- waiting), the winner splash shows and then hands over (time back to normal speed), and stopping the
-- splash early (a world change) leaves no splash and normal speed.
return function(T)
    local travel, army, battle, game, ui = T.require("travel"), T.require("army"), T.require("battle"), T.require("game"), T.require("ui")
    local splash = T.require("splash")
    local GPS = StaticFindObject("/Script/Engine.Default__GameplayStatics")
    local kismet = StaticFindObject("/Script/Engine.Default__KismetSystemLibrary")
    local none = { R = 0, G = 0, B = 0, A = 0 }
    local function realNow() return GPS:GetRealTimeSeconds(game.controller()) end
    local function dilation() return GPS:GetGlobalTimeDilation(game.controller()) end

    local arrived
    travel.toIsland(T.island, function(ok) arrived = ok end)
    T.waitFor("arrived", function() return arrived ~= nil end, 30000, function()
        if not T.headless() then T.burst("ending", 8) end -- (windowed: pictures of the splash)
        T.later(2500, function()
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
            army.place("red", "Crab", ground(600), 0, 0)
            army.place("blue", "Crab", ground(2200), 180, 0)
            local endedAt, gone
            T.check(battle.start(function(r) endedAt = realNow() end), "the battle starts")
            T.later(1000, function()
                for _, u in ipairs(army.units()) do
                    if u.team == "blue" then u.object:K2_DestroyActor() end
                end
                gone = realNow()
                T.waitFor("the battle ends", function() return endedAt ~= nil end, 5000, function()
                    T.check(endedAt - gone < 0.6, string.format("the end comes right after the last blue unit is gone (%.2f s)", endedAt - gone))
                    army.clear()
                    local done = false
                    splash.show("red", function() done = true end)
                    T.check(ui.findShown("Splash"), "the winner splash is shown")
                    local look = splash.probe()
                    T.check(look.top < 300 and look.height <= 200, string.format("it is text at the top (top %d, height %d)", look.top, look.height))
                    T.check(splash.probe().scale > 1.5, string.format("it pops in: it starts large (scale %.2f)", splash.probe().scale))
                    T.later(1500, function()
                        T.check(math.abs(splash.probe().scale - 1) < 0.05, string.format("...and settles (scale %.2f at 1.5 s)", splash.probe().scale))
                        T.check(not done, "the splash is still up after 1.5 s")
                        T.waitFor("the splash hands over", function() return done end, 6000, function()
                            T.check(not ui.findShown("Splash"), "the splash is gone when it hands over")
                            T.check(math.abs(dilation() - 1) < 0.01, string.format("time is at normal speed after the splash (%.2f)", dilation()))
                            local done2 = false
                            splash.show(nil, function() done2 = true end)
                            T.later(300, function()
                                splash.stop()
                                T.later(500, function()
                                    T.check(not ui.findShown("Splash") and not done2, "stopping the splash removes it without handing over")
                                    T.check(math.abs(dilation() - 1) < 0.01, string.format("...and time is at normal speed (%.2f)", dilation()))
                                    T.later(2000, function()
                                        T.check(math.abs(dilation() - 1) < 0.01, string.format("...and stays there (%.2f)", dilation()))
                                        travel.toLobby(function() T.done() end)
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
