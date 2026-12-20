-- Direct scenario (headless, long: run with TIMEOUT=3600): every unit type you can place fights. One battle per
-- type, on the test island: one red unit of that type (tough: island-60 strength) against one blue Crab that
-- cannot die and stands still on its spot, at 4x speed.
--   1. it attacks: the Crab is hit by red within 30 s (a slug's or Pufferfish's attack is blowing itself up, so
--      hits at its death count; a Starfish lands where it predicts its target will be, so the target stands);
--   2. it can be hurt: it loses health or dies (the Crab is free to chase it now, and the unit is slowed down so
--      that a Crab it keeps frozen gets to hit back);
--   3. ending the battle early leaves nothing behind (no living unit, summon or death spawn).
-- A type that fails one step is named in its FAIL line; the others go on. A SUMMARY line lists the failures.
-- UNITS=Slug,FireSlug (unit ids) runs only those.
return function(T)
    local travel, army, battle, game, units = T.require("travel"), T.require("army"), T.require("battle"), T.require("game"), T.require("units")
    local kismet = StaticFindObject("/Script/Engine.Default__KismetSystemLibrary")
    local none = { R = 0, G = 0, B = 0, A = 0 }
    local STEP = 30000 -- each step's limit (real time; at 4x speed that is 2 minutes of battle)
    local failed = {}
    local list = units.all
    if os.getenv("UNITS") then
        list = {}
        for id in os.getenv("UNITS"):gmatch("[^,%s]+") do
            local u = units.find(id)
            if u then list[#list + 1] = u else T.check(false, "no unit type " .. id) end
        end
    end

    local function hits() -- hits landed on team units by red, by blue (all since the game started; with blasts,
        -- e.g. a slug's explosion, which the native part counts apart)
        local _, red, blue, _, redBlasts, blueBlasts = TACS_HitStats()
        return red + redBlasts, blue + blueBlasts
    end
    local function health(o)
        local ok, h = pcall(function() return o.HC.HealthInfo.CurrentHealth end)
        return ok and type(h) == "number" and h or nil
    end
    local function living() -- living sandbox units on the island (anything with a team)
        local n = 0
        for _, e in ipairs(FindAllOf("CrabEnemyC") or {}) do
            if e:IsValid() and e:HasAuthority() and not e.bIsEliminated and not e:GetFullName():find("TargetDummy", 1, true) then n = n + 1 end
        end
        return n
    end
    -- the unit is tough (an island-60 unit) so that it lives long enough to attack; it can still be hurt and die
    local TOUGH = { island = tonumber(os.getenv("TOUGH_ISLAND") or "60"), nightmare = false, ultraChaos = false, impossible = false }

    local arrived
    travel.toIsland(T.island, function(ok) arrived = ok end)
    T.waitFor("arrived", function() return arrived ~= nil end, 30000, function()
        T.later(2500, function()
            local c = game.pawn():K2_GetActorLocation()
            local centre = travel.centre() or c
            local function ground(x, y)
                local hit = {}
                if kismet:LineTraceSingle(game.controller(), { X = x, Y = y, Z = c.Z + 5000 }, { X = x, Y = y, Z = c.Z - 20000 }, 0, false, { game.pawn() }, 0, hit, true, none, none, 0) then
                    return { X = hit.ImpactPoint.X, Y = hit.ImpactPoint.Y, Z = hit.ImpactPoint.Z }
                end
            end
            local redAt, blueAt = ground(centre.X - 700, centre.Y), ground(centre.X + 700, centre.Y)
            T.check(redAt and blueAt, "ground for both sides on " .. T.island)

            local i = 0
            local nextUnit
            local function fail(u, what)
                failed[#failed + 1] = u.id .. " (" .. what .. ")"
                return T.check(false, u.name .. ": " .. what)
            end
            -- ends the battle and checks that nothing is left, then the next type
            local function finish(u)
                if battle.running() then battle.stop() end
                T.later(1500, function()
                    army.clear()
                    T.later(1500, function()
                        local left = living()
                        if left > 0 then fail(u, left .. " unit(s) left after the battle ended")
                        else T.check(true, u.name .. ": nothing left after the battle") end
                        nextUnit()
                    end)
                end)
            end
            nextUnit = function()
                i = i + 1
                local u = list[i]
                if not u then
                    T.log("SUMMARY %d of %d unit types passed; failed: %s", #list - #failed, #list,
                        #failed > 0 and table.concat(failed, ", ") or "none")
                    return travel.toLobby(function() T.done() end)
                end
                local placed, err = army.place("red", u.id, redAt, 0, 0, TOUGH)
                army.place("blue", "Crab", blueAt, 180)
                if not placed then fail(u, "could not be placed: " .. tostring(err)) army.clear() return T.later(500, nextUnit) end
                local result
                local ok, why = battle.start(function(r) result = r end)
                if not ok then fail(u, "the battle did not start: " .. tostring(why)) army.clear() return T.later(500, nextUnit) end
                battle.setSpeed(4)
                local red, crab
                for _, e in ipairs(army.units()) do
                    if e.team == "red" and not e.lesser then red = e.object else crab = crab or e.object end
                end
                if not (red and red:IsValid()) then fail(u, "no unit after the battle started") return finish(u) end
                local function alive(o) return o and o:IsValid() and not o.bIsEliminated end -- (never read a dead unit: it can crash)
                -- the Crab cannot die and stands still on its spot (aimed and predicted attacks can land)
                local home = crab and crab:K2_GetActorLocation()
                if crab then crab.HC.bCanBeEliminated = false end
                local pinned = os.getenv("PIN") ~= "0"
                local function pin()
                    if not pinned then return end
                    if result or not battle.running() or not alive(crab) then return end
                    crab:K2_SetActorLocation(home, false, {}, true)
                    T.later(250, pin)
                end
                pin()

                local hitsBefore, blueBefore = hits()
                local crabBefore = crab and health(crab)
                local redStart = health(red)
                local hurt = false -- red lost health or died
                local waited = 0
                local function attacked()
                    local r = select(1, hits())
                    local h = alive(crab) and health(crab)
                    return r > hitsBefore or (crabBefore and h and h < crabBefore)
                end
                local function watchHurt()
                    if not alive(red) then hurt = true return end
                    local h = health(red)
                    if (redStart and h and h < redStart) or select(2, hits()) > blueBefore then hurt = true end
                end
                -- 2. it can be hurt (often already seen while it attacked)
                local function hurtStep()
                    pinned = false -- (now it may chase: a unit that keeps its distance is reached too)
                    -- the unit slowed down, so a Crab it keeps frozen or knocked about gets to hit back
                    if alive(red) then red.CustomTimeDilation = 0.2 end
                    local waited2 = 0
                    local function poll2()
                        watchHurt()
                        if hurt then T.check(true, u.name .. " can be hurt") return finish(u) end
                        if result then fail(u, "the battle ended and it was never hurt") return finish(u) end
                        waited2 = waited2 + 250
                        if waited2 >= STEP then fail(u, "never hurt in " .. STEP / 1000 .. " s") return finish(u) end
                        T.later(250, poll2)
                    end
                    poll2()
                end
                -- 1. it attacks (a slug's attack is blowing itself up: hits at its death count)
                local function poll1()
                    watchHurt()
                    if attacked() then
                        local h = alive(crab) and health(crab)
                        T.check(true, string.format("%s attacks an enemy unit (%.1f s: %d hits, Crab health %s -> %s)", u.name, waited / 1000,
                            select(1, hits()) - hitsBefore, tostring(crabBefore and math.floor(crabBefore)), tostring(h and math.floor(h))))
                        return hurtStep()
                    end
                    if not alive(red) or result then
                        fail(u, "died or the battle ended before it attacked (winner " .. tostring(result and result.winner) .. ")")
                        return finish(u)
                    end
                    waited = waited + 250
                    if waited >= STEP then fail(u, "never hurt the Crab in " .. STEP / 1000 .. " s") return hurtStep() end
                    T.later(250, poll1)
                end
                T.later(250, poll1)
            end
            nextUnit()
        end)
    end)
end
