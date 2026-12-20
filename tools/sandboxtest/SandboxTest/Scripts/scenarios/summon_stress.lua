-- Direct scenario (headless): stress for units that spawn others. Eight times: three blue Elite Pumpkins and six
-- blue Pumpkins against a strong red Crab (so summoners die mid-summon and Pumpkins split); after 12 s
-- everything is cleared mid-battle, as Rematch and Edit armies do, while spot searches may still be pending.
-- Then back to the lobby. Passes if the game survives it all and no unit is left behind.
return function(T)
    local travel, army, battle, game = T.require("travel"), T.require("army"), T.require("battle"), T.require("game")
    local kismet = StaticFindObject("/Script/Engine.Default__KismetSystemLibrary")
    local none = { R = 0, G = 0, B = 0, A = 0 }
    local function S(island) return { island = island, nightmare = false, ultraChaos = false, impossible = false } end
    local function enemiesAlive()
        local n = 0
        for _, e in ipairs(FindAllOf("CrabEnemyC") or {}) do
            if e:IsValid() and e:HasAuthority() and not e.bIsEliminated and not e:GetFullName():find("Default__", 1, true)
                and not e:GetFullName():find("Lobby.Lobby", 1, true) then n = n + 1 end
        end
        return n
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
                local x, y = c.X + dx * along - dy * across, c.Y + dy * along + dx * across
                local hit = {}
                if kismet:LineTraceSingle(game.controller(), { X = x, Y = y, Z = c.Z + 3000 }, { X = x, Y = y, Z = c.Z - 20000 }, 0, false, { game.pawn() }, 0, hit, true, none, none, 0) then
                    return { X = hit.ImpactPoint.X, Y = hit.ImpactPoint.Y, Z = hit.ImpactPoint.Z }
                end
            end
            local children = 0
            local function cycle(n)
                if n > 8 then
                    T.check(true, string.format("8 cycles of summoning, splitting and clearing mid-battle survived (%d units spawned by units)", children))
                    T.later(2000, function()
                        T.check(enemiesAlive() == 0, string.format("no unit is left on the island (%d)", enemiesAlive()))
                        travel.toLobby(function(ok)
                            T.check(ok, "back in the lobby")
                            T.later(3000, function() T.done() end)
                        end)
                    end)
                    return
                end
                for i = 1, 3 do army.place("blue", "ElitePumpkin", ground(900, (i - 2) * 400), 180, 0, S(10)) end
                for i = 1, 6 do army.place("blue", "Pumpkin", ground(1100, (i - 3.5) * 180), 180, 0, S(10)) end
                army.place("red", "Crab", ground(600, 0), 0, 0, S(200))
                battle.start(function() end)
                T.later(12000, function()
                    for _, u in ipairs(army.units()) do if u.child then children = children + 1 end end
                    army.clear()
                    T.later(1500, function() cycle(n + 1) end)
                end)
            end
            cycle(1)
        end)
    end)
end
