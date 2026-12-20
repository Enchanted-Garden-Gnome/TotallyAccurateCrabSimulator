-- Direct scenario (headless): an arena modifier together with a unit modifier. Barrel Rain with Homing
-- Barrels crashed the game as the battle started (the hazards looked up a hazard class for every modifier,
-- and Homing Barrels has none). Here: two Crabs a side with Barrel Rain + Homing Barrels + Thick Skin; the
-- battle starts, the rain falls, and the game is still running a few seconds later.
return function(T)
    local travel, army, battle, game, modifiers, hazards = T.require("travel"), T.require("army"), T.require("battle"),
        T.require("game"), T.require("modifiers"), T.require("hazards")
    local kismet = StaticFindObject("/Script/Engine.Default__KismetSystemLibrary")
    local none = { R = 0, G = 0, B = 0, A = 0 }
    local saved = {}
    local ON = { modBarrelRain = true, modHomingBarrels = true, modThickSkin = true }
    for _, m in ipairs(modifiers.list) do saved[m.key] = modifiers.isOn(m) modifiers.set(m, ON[m.key] == true) end
    local function restore() for _, m in ipairs(modifiers.list) do modifiers.set(m, saved[m.key]) end end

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
            for i = 0, 1 do
                army.place("red", "Crab", ground(600, i * 300), 0)
                army.place("blue", "Crab", ground(1600, i * 300), 180)
            end
            T.check(battle.start(function() end), "a battle with Barrel Rain, Homing Barrels and Thick Skin starts")
            T.later(4000, function()
                T.check(hazards.appeared() > 0, string.format("...the rain falls (%d barrels)", hazards.appeared()))
                T.check(true, "...and the game is still running")
                battle.stop()
                army.clear()
                restore()
                T.done()
            end)
        end)
    end)
end
