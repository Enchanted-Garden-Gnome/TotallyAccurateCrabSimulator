-- Direct scenario (headless): battles with units that spawn others, as in the game.
-- 1. 24 red Pumpkins (island 20) against a strong, invulnerable blue Crab: some split into Mini Pumpkins (25 % each);
--    the battle waits until they are dead too, and the results have a red Mini Pumpkin row.
-- 2. A blue Elite Pumpkin against an invulnerable red Crab: once it has summoned, it can die; then blue has lost
--    (summons do not keep a team alive), the results have a summoned row, and no summon is left afterwards.
return function(T)
    local travel, army, battle, game = T.require("travel"), T.require("army"), T.require("battle"), T.require("game")
    local kismet = StaticFindObject("/Script/Engine.Default__KismetSystemLibrary")
    local none = { R = 0, G = 0, B = 0, A = 0 }
    local function S(island) return { island = island, nightmare = false, ultraChaos = false, impossible = false } end
    local function lesserAlive()
        local n = 0
        for _, e in ipairs(FindAllOf("CrabEnemyC") or {}) do
            if e:IsValid() and e:HasAuthority() and e.bIsLesserEnemy and not e.bIsEliminated then n = n + 1 end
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
                local x, y = c.X + dx * along - dy * (across or 0), c.Y + dy * along + dx * (across or 0)
                local hit = {}
                if kismet:LineTraceSingle(game.controller(), { X = x, Y = y, Z = c.Z + 3000 }, { X = x, Y = y, Z = c.Z - 20000 }, 0, false, { game.pawn() }, 0, hit, true, none, none, 0) then
                    return { X = hit.ImpactPoint.X, Y = hit.ImpactPoint.Y, Z = hit.ImpactPoint.Z }
                end
            end

            -- 1. death spawns count
            -- (24, a little inland: a Pumpkin knocked off the island dies without splitting)
            for i = 1, 24 do army.place("red", "Pumpkin", ground(700 + (i % 4) * 120, (i // 4 - 3) * 160), 0, 0, S(20)) end
            army.place("blue", "Crab", ground(1300, 0), 180, 0, S(300)) -- (a unit that acts: the game removes idle ones)
            local r1
            T.check(battle.start(function(r) r1 = r end), "battle 1 starts")
            for _, u in ipairs(army.units()) do -- (blue cannot lose, so it wins only once every death spawn is dead)
                if u.team == "blue" then u.object.bIsInvulnerable = true u.object.HC.bCanBeEliminated = false end
            end
            T.waitFor("battle 1 ends", function() return r1 ~= nil end, 120000, function()
                T.check(r1.winner == "blue", "blue wins battle 1 (" .. tostring(r1.winner) .. ")")
                local minis
                for _, row in pairs(r1.teams.red) do if row.id == "MiniPumpkin" then minis = row end end
                T.check(minis and minis.placed >= 1, string.format("the results have a red Mini Pumpkin row (%s appeared)", minis and minis.placed or "none"))
                T.check(minis and minis.alive == 0 and not minis.summoned, "...none alive at the end: the battle waited for the death spawns")
                T.check(minis and minis.strength and minis.strength.island == 20, "...with the Pumpkins' strength")
                army.clear()

                -- 2. summons do not keep a team alive
                army.place("blue", "ElitePumpkin", ground(900, 0), 180, 0, S(10))
                army.place("red", "Crab", ground(500, 0), 0, 0, S(60))
                local r2
                T.check(battle.start(function(r) r2 = r end), "battle 2 starts")
                local elite
                for _, u in ipairs(army.units()) do if u.id == "ElitePumpkin" then elite = u.object end end
                if elite then elite.bIsInvulnerable = true elite.HC.bCanBeEliminated = false end -- (until it has summoned)
                for _, u in ipairs(army.units()) do -- (red cannot lose: the battle ends when the Elite Pumpkin dies)
                    if u.team == "red" then u.object.bIsInvulnerable = true u.object.HC.bCanBeEliminated = false end
                end
                T.check(math.abs(game.pawn():K2_GetActorLocation().Z - c.Z) > 10000, "during a battle the hidden crab is out of the way")
                T.waitFor("a summon", function()
                    for _, u in ipairs(army.units()) do if u.lesser then return true end end
                    return false
                end, 150000, function() -- (it summons rarely: one weighted choice among its attacks)
                    T.check(true, "the Elite Pumpkin summons during the battle")
                    if elite and elite:IsValid() then elite.bIsInvulnerable = false elite.HC.bCanBeEliminated = true end
                    T.waitFor("battle 2 ends", function() return r2 ~= nil end, 90000, function()
                        T.check(r2.winner == "red", "once the Elite Pumpkin is dead blue has lost, summons or not (" .. tostring(r2.winner) .. ")")
                        local summoned
                        for _, row in pairs(r2.teams.blue) do if row.summoned then summoned = row end end
                        T.check(summoned ~= nil, "the results have a summoned row")
                        T.later(2000, function()
                            T.check(math.abs(game.pawn():K2_GetActorLocation().Z - c.Z) < 300, "after the battle the crab is back")
                            T.check(lesserAlive() == 0, string.format("no summon is left after the battle (%d)", lesserAlive()))
                            army.clear()
                            travel.toLobby(function() T.done() end)
                        end)
                    end)
                end)
            end)
        end)
    end)
end
