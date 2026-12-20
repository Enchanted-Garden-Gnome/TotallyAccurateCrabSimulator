-- Direct scenario (headless): placed buffs reach the real units in battle with their effects (Healthy doubles
-- max health, Speedy moves 2.25x as fast), survive a rematch, give their own results row, and a Resurrecting
-- unit's copies fight for its team without ending the battle early.
return function(T)
    local travel, army, battle, game = T.require("travel"), T.require("army"), T.require("battle"), T.require("game")
    local kismet = StaticFindObject("/Script/Engine.Default__KismetSystemLibrary")
    local none = { R = 0, G = 0, B = 0, A = 0 }
    local HEALTHY, RESURRECTING, SPEEDY = 3, 5, 8

    local arrived
    travel.toIsland(T.island, function(ok) arrived = ok end)
    T.waitFor("arrived", function() return arrived ~= nil end, 30000, function()
        T.check(arrived, "on " .. T.island)
        T.later(2500, function()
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
            local function unit(team, buff)
                for _, u in ipairs(army.units()) do
                    if u.team == team and (u.buff or 0) == buff then return u.object end
                end
            end

            -- 1: Healthy and Speedy against plain Crabs, read straight after Start
            army.place("red", "Crab", ground(800, -150), 0, HEALTHY)
            army.place("red", "Crab", ground(800, 150), 0, SPEEDY)
            army.place("blue", "Crab", ground(1700, 0), 180, 0)
            T.check(battle.start(function() end), "battle 1 starts")
            T.later(500, function()
                local healthy, speedy, plain = unit("red", HEALTHY), unit("red", SPEEDY), unit("blue", 0)
                T.check(healthy and healthy.EnemyBuff == HEALTHY and speedy and speedy.EnemyBuff == SPEEDY, "the live units carry their buffs")
                local hh, ph = healthy.HC.HealthInfo.CurrentMaxHealth, plain.HC.HealthInfo.CurrentMaxHealth
                T.check(math.abs(hh / ph - 2) < 0.05, string.format("Healthy doubles max health (%.0f vs %.0f)", hh, ph))
                local hs, ps = speedy.CharacterMovement.MaxWalkSpeed, plain.CharacterMovement.MaxWalkSpeed
                T.check(math.abs(hs / ps - 2.25) < 0.05, string.format("Speedy moves 2.25x as fast (%.0f vs %.0f)", hs, ps))
                local layout = battle.lastLayout()
                local buffsInLayout = {}
                for _, u in ipairs(layout.red) do buffsInLayout[u.buff or 0] = true end
                T.check(buffsInLayout[HEALTHY] and buffsInLayout[SPEEDY], "the saved layout keeps each unit's buff")
                battle.stop()
                T.later(1000, function()
                    -- 2: a rematch from the layout keeps the buffs; Healthy and plain Crabs are separate result rows
                    army.clear()
                    army.spawnLayout(layout)
                    army.place("red", "Crab", ground(700, 0), 0, 0)
                    local result
                    T.check(battle.start(function(r) result = r end), "battle 2 (rematch) starts")
                    T.later(500, function()
                        T.check(unit("red", HEALTHY) and unit("red", HEALTHY).EnemyBuff == HEALTHY, "after a rematch the unit is Healthy again")
                        battle.stop()
                        T.waitFor("battle 2 result", function() return result ~= nil end, 5000, function()
                            local rows = 0
                            for key, s in pairs(result.teams.red) do
                                if s.id == "Crab" then rows = rows + 1 end
                            end
                            T.check(rows == 3, "plain, Healthy and Speedy Crabs are three result rows (" .. rows .. ")")
                            army.clear()
                            T.later(1000, function()
                                -- 3: Resurrecting: copies join the team; the battle does not end at the first death
                                army.place("red", "Crab", ground(1100, 0), 0, RESURRECTING)
                                -- four Ants, so the Crab dies first and its copies are needed
                                for i = 1, 4 do army.place("blue", "Ant", ground(1400, (i - 2.5) * 120), 180, 0) end
                                local ended, firstDeath = nil, nil
                                T.check(battle.start(function(r) ended = r end), "battle 3 starts")
                                T.waitFor("the Resurrecting Crab dies", function()
                                    local o = unit("red", RESURRECTING)
                                    return ended ~= nil or o == nil or not o:IsValid() or o.bIsEliminated
                                end, 60000, function()
                                    T.check(ended == nil, "the Resurrecting Crab died before the battle ended")
                                    T.later(400, function() -- (four Ants soon finish the half-health copies too)
                                        T.check(ended == nil, "the battle goes on after the first red death (copies)")
                                        local copies, onTeam = 0, 0
                                        for _, u in ipairs(army.units()) do
                                            if u.copy then
                                                copies = copies + 1
                                                if TACS_GetTeam(u.address) == 1 then onTeam = onTeam + 1 end
                                            end
                                        end
                                        T.check(copies == 3 and onTeam == copies, string.format("its copies are tracked on the red team (%d copies, %d on red)", copies, onTeam))
                                        T.check(army.count("red") >= 1, "copies count as red units (" .. army.count("red") .. ")")
                                        for _, u in ipairs(army.units()) do
                                            if u.copy and u.object:IsValid() then
                                                local m = u.object.HC.HealthInfo.CurrentMaxHealth
                                                local half = u.object.HC.BaseMaxHealth * T.require("strength").multipliers({ island = 1 }).health / 2
                                                T.check(math.abs(m - half) < 0.6, string.format("a copy has half an island-1 Crab's health (%.1f of %.1f)", m, half))
                                                break
                                            end
                                        end
                                        T.waitFor("battle 3 ends", function() return ended ~= nil end, 90000, function()
                                            T.check(true, "battle 3 ended: " .. tostring(ended.winner))
                                            army.clear()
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
    end)
end
