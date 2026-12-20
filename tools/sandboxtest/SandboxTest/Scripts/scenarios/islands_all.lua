-- Direct scenario (headless, long: run with TIMEOUT=3600): a battle on every island in islands.all. On each:
-- 3 red Crabs and 3 blue Ants on the ground by two of the island's spawn points, a battle at 4x speed that
-- must end with a result, then the crab is back where it stood, no unit is left, and the trip home works.
-- A failed island is named in its FAIL line and the next one goes on; a SUMMARY line lists the failures.
return function(T)
    local travel, army, battle, game, islands = T.require("travel"), T.require("army"), T.require("battle"), T.require("game"), T.require("islands")
    local kismet = StaticFindObject("/Script/Engine.Default__KismetSystemLibrary")
    local none = { R = 0, G = 0, B = 0, A = 0 }
    local failed = {}

    local function living()
        local n = 0
        for _, e in ipairs(FindAllOf("CrabEnemyC") or {}) do
            if e:IsValid() and e:HasAuthority() and not e.bIsEliminated and not e:GetFullName():find("TargetDummy", 1, true) then n = n + 1 end
        end
        return n
    end
    -- the island's spawn points (its own, by level name)
    local function spawnPoints(short)
        local out = {}
        for _, p in ipairs(FindAllOf("CrabSpawnPoint") or {}) do
            if p:IsValid() and p:GetFullName():find(short, 1, true) then
                local l = p:K2_GetActorLocation()
                out[#out + 1] = { X = l.X, Y = l.Y, Z = l.Z }
            end
        end
        return out
    end
    local function ground(x, y, z)
        local hit = {}
        if kismet:LineTraceSingle(game.controller(), { X = x, Y = y, Z = z + 1500 }, { X = x, Y = y, Z = z - 20000 }, 0, false, { game.pawn() }, 0, hit, true, none, none, 0) then
            return { X = hit.ImpactPoint.X, Y = hit.ImpactPoint.Y, Z = hit.ImpactPoint.Z }
        end
    end
    local function flat(a, b) return math.sqrt((a.X - b.X) ^ 2 + (a.Y - b.Y) ^ 2) end

    local i = 0
    local nextIsland
    local function fail(island, what)
        failed[#failed + 1] = island.short .. " (" .. what .. ")"
        T.check(false, island.short .. ": " .. what)
    end
    local function home(island)
        army.clear()
        local back
        travel.toLobby(function(ok, err) back = { ok = ok, err = err } end)
        T.waitFor("back from " .. island.short, function() return back ~= nil end, 40000, function()
            if not back.ok then fail(island, "no way back to the lobby: " .. tostring(back.err)) end
            T.later(500, nextIsland)
        end)
    end

    nextIsland = function()
        i = i + 1
        local island = islands.all[i]
        if not island then
            T.log("SUMMARY %d of %d islands passed; failed: %s", #islands.all - #failed, #islands.all,
                #failed > 0 and table.concat(failed, ", ") or "none")
            return T.done()
        end
        local res
        travel.toIsland(island.short, function(ok, err) res = { ok = ok, err = err } end)
        T.waitFor("trip to " .. island.short, function() return res ~= nil end, 40000, function()
            if not res.ok then fail(island, "could not get there: " .. tostring(res.err)) return T.later(2000, nextIsland) end
            T.later(2500, function()
                local crab = game.pawn():K2_GetActorLocation()
                crab = { X = crab.X, Y = crab.Y, Z = crab.Z }
                -- red by the spawn point nearest the middle, blue by the nearest one at least 12 m from it
                local points = spawnPoints(island.short)
                local centre = travel.centre() or crab
                local a, b
                for _, p in ipairs(points) do if not a or flat(p, centre) < flat(a, centre) then a = p end end
                for _, p in ipairs(points) do
                    if a and flat(p, a) >= 1200 and (not b or flat(p, a) < flat(b, a)) then b = p end
                end
                if not (a and b) then -- (no spawn points: beside the crab)
                    a, b = { X = crab.X + 600, Y = crab.Y - 600, Z = crab.Z }, { X = crab.X + 600, Y = crab.Y + 600, Z = crab.Z }
                end
                local dx, dy = b.X - a.X, b.Y - a.Y
                local len = math.max(1, math.sqrt(dx * dx + dy * dy))
                local sx, sy = -dy / len, dx / len -- sideways
                local n = 0
                for k = -1, 1 do
                    if army.place("red", "Crab", ground(a.X + sx * 250 * k, a.Y + sy * 250 * k, a.Z), 0) then n = n + 1 end
                    if army.place("blue", "Ant", ground(b.X + sx * 250 * k, b.Y + sy * 250 * k, b.Z), 180) then n = n + 1 end
                end
                if n < 6 then fail(island, "only " .. n .. " of 6 units placed (no ground by its spawn points)") end
                local result
                local ok, why = battle.start(function(r) result = r end)
                if not ok then fail(island, "the battle did not start: " .. tostring(why)) return home(island) end
                battle.setSpeed(4)
                local waited = 0
                local function ended()
                    if result == nil then
                        waited = waited + 250
                        if waited < 120000 then return T.later(250, ended) end
                        fail(island, "the battle did not end in 2 minutes")
                        battle.stop()
                        return T.later(1500, function() home(island) end)
                    end
                    T.check(true, string.format("%s: the battle ends (%s)", island.short, result.winner and (result.winner .. " wins") or "no winner"))
                    T.later(2000, function()
                        local now = game.pawn():K2_GetActorLocation()
                        if math.abs(now.Z - crab.Z) > 300 or flat(now, crab) > 300 then
                            fail(island, string.format("the crab is not back where it stood (%.0f m away)", T.dist(now, crab) / 100))
                        end
                        army.clear()
                        T.later(1000, function()
                            local left = living()
                            if left > 0 then fail(island, left .. " unit(s) left after the battle") end
                            home(island)
                        end)
                    end)
                end
                T.later(250, ended)
            end)
        end)
    end
    nextIsland()
end
