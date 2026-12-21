-- Direct scenario (headless or windowed): Start is refused with an empty team; a battle of 4 red Crabs against
-- 2 blue Ants ends with a winner and correct kill credit; a rematch runs it again; End stops a battle with no
-- winner; leaving returns to the lobby. Windowed, it also shows the HUD and results screens for screenshots.
return function(T)
    local travel, army, battle, game = T.require("travel"), T.require("army"), T.require("battle"), T.require("game")
    local hud, results = T.require("hud"), T.require("results")
    local kismet = StaticFindObject("/Script/Engine.Default__KismetSystemLibrary")
    local none = { R = 0, G = 0, B = 0, A = 0 }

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
            local function placeArmies()
                for i = 1, 4 do army.place("red", "Crab", ground(800, (i - 2.5) * 150), 0) end
                for i = 1, 2 do army.place("blue", "Ant", ground(1600, (i - 1.5) * 200), 180) end
            end

            local ok, err = battle.start(function() end)
            T.check(ok == false and err == "Both teams need at least one unit", "Start with no units is refused (" .. tostring(err) .. ")")
            army.place("red", "Crab", ground(800, 0), 0)
            ok, err = battle.start(function() end)
            T.check(ok == false and err == "Both teams need at least one unit", "Start with one empty team is refused")
            army.clear()

            local function checkResult(r, label)
                T.check(r.winner == "red" or r.winner == "blue", label .. ": a winner (" .. tostring(r.winner) .. ")")
                local loser = r.winner == "red" and "blue" or "red"
                local aliveLoser, placedRed, placedBlue = 0, 0, 0
                for _, s in pairs(r.teams[loser] or {}) do aliveLoser = aliveLoser + s.alive end
                for _, s in pairs(r.teams.red or {}) do placedRed = placedRed + s.placed end
                for _, s in pairs(r.teams.blue or {}) do placedBlue = placedBlue + s.placed end
                T.check(aliveLoser == 0, label .. ": the losing team has no survivors")
                T.check(placedRed == 4 and placedBlue == 2, string.format("%s: 4 red and 2 blue units were in the battle (%d, %d)", label, placedRed, placedBlue))
                local own = true
                for _, row in pairs(r.teams.red or {}) do if row.id ~= "Crab" then own = false end end
                for _, row in pairs(r.teams.blue or {}) do if row.id ~= "Ant" then own = false end end
                T.check(own, label .. ": each team's stats only list its own units")
                T.check(r.seconds > 0, string.format("%s: took %.1f s", label, r.seconds))
                T.log("result %s: winner %s in %.1f s, mvp %s", label, tostring(r.winner), r.seconds, r.mvp and (r.mvp.team .. " " .. r.mvp.id .. " " .. r.mvp.kills) or "none")
            end

            placeArmies()
            battle.onTick(function(counts, seconds) if hud.isOpen() then hud.update(counts, seconds) end end)
            ok, err = battle.start(function(r)
                hud.close()
                checkResult(r, "battle 1")
                results.open(r, {})
                T.shot("results")
                T.later(2500, function()
                    results.close()
                    army.clear()
                    T.check(army.spawnLayout(battle.lastLayout()) == 0, "rematch: the same armies are placed again")
                    T.check(army.count("red") == 4 and army.count("blue") == 2, "rematch: 4 red, 2 blue")
                    battle.start(function(r2)
                        checkResult(r2, "rematch")
                        army.clear()
                        army.place("red", "AncientRock", ground(400, 0), 0)
                        army.place("blue", "AncientRock", ground(1900, 0), 180)
                        T.check(army.count("red") == 1 and army.count("blue") == 1, "two Ancient Rocks placed")
                        T.check(army.place("red", "Crab", nil, 0) == nil, "placing without ground is refused")
                        battle.start(function(r3)
                            T.check(r3.winner == nil, "End stops a battle with no winner")
                            army.clear()
                            -- a unit that falls off the island counts as dead, so the battle still ends; a Resurrecting
                            -- one stays dead (no copies), as in the game
                            army.place("red", "Crab", ground(400, 0), 0)
                            army.place("blue", "Crab", ground(1900, 0), 180, 5)
                            local units = nil
                            local fallen = nil
                            battle.start(function(r4)
                                T.check(r4.winner == "red", "a unit pushed off the island counts as dead (winner " .. tostring(r4.winner) .. ")")
                                T.check(r4.seconds < 8, string.format("...and the battle ends quickly (%.1f s)", r4.seconds))
                                local copies = 0
                                for _, row in pairs(r4.teams.blue) do copies = copies + row.placed end
                                T.check(copies == 1, "...and a Resurrecting unit that fell off does not come back as copies (" .. copies .. " blue)")
                                T.later(1000, function()
                                    local gone = fallen ~= nil and (not fallen:IsValid() or fallen.bActorIsBeingDestroyed == true)
                                    -- (a destroyed actor stays valid until the next garbage collection)
                                    T.check(gone, "...and is removed once it counts as dead (no unit left falling)")
                                end)
                                army.clear()
                            -- strength: per unit, through labels, layouts, results and Resurrecting copies
                            local strength = T.require("strength")
                            local s14 = { island = 14, nightmare = true, ultraChaos = false, impossible = false }
                            local function labelTexts()
                                local out = {}
                                for _, c in ipairs(FindAllOf("TextRenderComponent") or {}) do
                                    local owner = c:IsValid() and c:GetOwner()
                                    if owner and owner:IsValid() and owner:HasAuthority() then out[#out + 1] = c.Text:ToString() end
                                end
                                return out
                            end
                            army.place("red", "Crab", ground(700, -150), 0, 0)
                            army.place("red", "Crab", ground(700, 0), 0, 0, s14)
                            army.place("red", "Crab", ground(700, 150), 0, 5, s14) -- Resurrecting
                            army.place("blue", "AncientRock", ground(1000, 0), 180, 0, { island = 300 }) -- (does not move: nothing knocks it off)
                            local texts = table.concat(labelTexts(), "|")
                            T.check(texts:find("I14 NM", 1, true) ~= nil and texts:find("RESURRECTING · I14 NM", 1, true) ~= nil,
                                "labels show the strength tag, next to the buff (" .. texts .. ")")
                            T.check(#labelTexts() == 3, "a unit with no buff and the default strength has no label")
                            local lay = army.layout()
                            local strong = 0
                            for _, u in ipairs(lay.red) do if u.strength and strength.key(u.strength) == strength.key(s14) then strong = strong + 1 end end
                            T.check(strong == 2, "the layout keeps each unit's strength")
                            army.clear()
                            army.spawnLayout(lay)
                            local again = 0
                            for _, u in ipairs(army.layout().red) do if u.strength and strength.key(u.strength) == strength.key(s14) then again = again + 1 end end
                            T.check(again == 2, "placing a layout again keeps the strengths")
                            local copyHealth
                            local function watchCopies()
                                for _, u in ipairs(army.units()) do
                                    if u.copy and u.object:IsValid() and not copyHealth then
                                        copyHealth = TACS_UnitStats(u.object:GetAddress())
                                    end
                                end
                                if battle.running() then T.later(30, watchCopies) end
                            end
                            battle.start(function(r5)
                                local rows = 0
                                for _, row in pairs(r5.teams.red) do if row.id == "Crab" then rows = rows + 1 end end
                                T.check(rows == 3, string.format("results: one red row per buff and strength (%d)", rows))
                                local hasStrength = true
                                for _, row in pairs(r5.teams.red) do if not row.strength then hasStrength = false end end
                                T.check(hasStrength, "every result row carries its strength")
                                T.check(r5.mvp and r5.mvp.strength and r5.mvp.strength.island == 300, "the MVP carries its strength")
                                T.check(copyHealth and math.abs(copyHealth - strength.multipliers(s14).health) < 0.01,
                                    string.format("Resurrecting copies have their original's strength (%s)", tostring(copyHealth)))
                                army.clear()
                            local back
                            travel.toLobby(function(b) back = b end)
                            T.waitFor("back", function() return back ~= nil end, 30000, function()
                                T.check(back and game.levelShown("Lobby"), "back in the lobby")
                                T.check(not TACS_IsSandbox(), "sandbox hooks off")
                                T.done()
                            end)
                            end)
                            watchCopies()
                            end)
                            for _, u in ipairs(army.units()) do
                                if u.team == "blue" then
                                    fallen = u.object
                                    local l = u.object:K2_GetActorLocation()
                                    u.object:K2_SetActorLocation({ X = l.X, Y = l.Y, Z = l.Z - 6000 }, false, {}, true)
                                end
                            end
                        end)
                        T.later(5000, function() battle.stop() end)
                    end)
                end)
            end)
            T.check(ok, "battle 1 starts (" .. tostring(err) .. ")")
            hud.open({ onEnd = function() battle.stop() end, speed = battle.speed, paused = battle.paused })
            T.later(2000, function() T.shot("hud") end)
        end)
    end)
end
