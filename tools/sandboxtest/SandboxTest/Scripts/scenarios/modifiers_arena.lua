-- Direct scenario (headless): the arena modifiers in battles (Barrel Rain, Landmine Rain, Meteor Shower,
-- Freezing Ground, Burning Ground). For each: hazards appear over the armies, hurt units of both teams and not
-- the player's crab, and none is left after the battle. Meteors at island 40 hurt more than at island 1.
return function(T)
    local travel, army, battle, game = T.require("travel"), T.require("army"), T.require("battle"), T.require("game")
    local modifiers, hazards = T.require("modifiers"), T.require("hazards")
    local kismet = StaticFindObject("/Script/Engine.Default__KismetSystemLibrary")
    local none = { R = 0, G = 0, B = 0, A = 0 }
    local function only(key)
        for _, m in ipairs(modifiers.list) do modifiers.set(m, m.key == key) end
    end
    local function S(island) return { island = island, nightmare = false, ultraChaos = false, impossible = false } end
    -- A unit that never attacks or moves (it keeps its AI: switching that off crashes the game) and cannot be
    -- knocked back (the hazards would throw it off the island).
    local function harmless(o)
        o.CharacterMovement.MaxWalkSpeed = 0
        o.bIsImmuneToKnockbacks = true
        for _, settings in ipairs({ o.AISettings, o.OwningAIC and o.OwningAIC:IsValid() and o.OwningAIC.AISettings or nil }) do
            settings.JumpProbability = 0
            settings.DashProbability = 0
            settings.TimeBetweenActionsMin = 1000
            settings.TimeBetweenActionsMax = 1000
        end
    end
    local function health(o) return o.HC.HealthInfo.CurrentHealth end
    -- Hazard actors (and what they leave) visible within 100 m of `at`.
    local HAZARD_CLASSES = { "BP_Destructible_ExplosiveBarrel_C", "BP_Destructible_Landmine_C", "BP_Strike_MeteorShower_C",
        "BP_DamageArea_FireRock_C", "BP_DamageArea_FreezingGround_C", "BP_DamageArea_BurningGround_C" }
    local function hazardsNear(at)
        local n = 0
        for _, name in ipairs(HAZARD_CLASSES) do
            for _, a in ipairs(FindAllOf(name) or {}) do
                if a:IsValid() and not a.bHidden and not a:GetFullName():find("Default__", 1, true) then
                    local l = a:K2_GetActorLocation()
                    if math.sqrt((l.X - at.X) ^ 2 + (l.Y - at.Y) ^ 2 + (l.Z - at.Z) ^ 2) < 10000 then n = n + 1 end
                end
            end
        end
        return n
    end

    local steps, ground = {}, nil
    local function nextStep()
        local s = table.remove(steps, 1)
        if s then s() else
            only(nil)
            travel.toLobby(function() T.done() end)
        end
    end
    -- A battle of 8 red and 8 blue harmless units at `island`, `seconds` long; `after(report)` gets per team the
    -- health lost and the most Ice / Fire stacks, the most hazards seen at once, and the player crab's health lost.
    local function fight(key, island, seconds, after, fighting)
        only(key)
        math.randomseed(7) -- (the same spots for battles that are compared)
        for i = 0, 7 do
            -- (in a line on either side of the flat area, 20 m apart: their opening attacks cannot reach each
            -- other; landmines only go off with a unit close by. Fighting units: 6 m apart.)
            army.place("red", "Crab", ground(200 + i * 160, fighting and 200 or -500), 90, 0, S(island))
            army.place("blue", "Crab", ground(200 + i * 160, fighting and 800 or 1500), -90, 0, S(island))
        end
        local start, stacks, seen, most = {}, { red = 0, blue = 0 }, {}, 0
        local crab0 = health(game.pawn())
        battle.start(function() end)
        local appeared0 = hazards.appeared()
        local started = os.clock()
        local function poll()
            for _, u in ipairs(army.units()) do
                if u.object:IsValid() then
                    if not seen[u.address] then
                        seen[u.address] = true
                        if fighting then u.object.bIsImmuneToKnockbacks = true else harmless(u.object) end
                        start[u.address] = { team = u.team, object = u.object, first = health(u.object) }
                    end
                    -- (for units that live, health lost counts from 6 s in: before the harmless settings hold, a
                    -- unit's opening attack, a jump, can still land on the other army; it never kills one)
                    if not start[u.address].health and os.clock() - started > 6 and not u.object.bIsEliminated then
                        start[u.address].health = health(u.object)
                    end

                    local d = u.object.DebuffState
                    stacks[u.team] = math.max(stacks[u.team], d.IceStack, d.FireStack)
                end
            end
            -- (UE4SS does not report new meteors to the hazards module: count what is there now as well)
            most = math.max(most, #hazards.alive(), hazards.appeared() - (key and 0 or appeared0), hazardsNear(ground(700, 500)))
            if os.clock() - started < seconds then return T.later(100, poll) end
            local lost = { red = 0, blue = 0 }
            for _, s in pairs(start) do
                -- (a unit that died counts all it had: hazards kill units at this strength in a few blows)
                local alive = s.object:IsValid() and not s.object.bIsEliminated
                if not alive then lost[s.team] = lost[s.team] + s.first
                elseif s.health then lost[s.team] = lost[s.team] + (s.health - health(s.object)) end
            end
            local report = { lost = lost, stacks = stacks, most = most, crab = crab0 - health(game.pawn()) }
            battle.stop()
            T.later(1500, function()
                report.left = #hazards.alive() + hazardsNear(ground(700, 500))
                army.clear()
                after(report)
                T.later(1000, nextStep)
            end)
        end
        T.later(100, poll)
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
            -- (18 m further in, where the test islands (Tropical Arena C and E) are flat and wide)
            ground = function(along, across)
                along = along + 1800
                local x, y = c.X + dx * along - dy * (across or 0), c.Y + dy * along + dx * (across or 0)
                local hit = {}
                if kismet:LineTraceSingle(game.controller(), { X = x, Y = y, Z = c.Z + 3000 }, { X = x, Y = y, Z = c.Z - 20000 }, 0, false, { game.pawn() }, 0, hit, true, none, none, 0) then
                    return { X = hit.ImpactPoint.X, Y = hit.ImpactPoint.Y, Z = hit.ImpactPoint.Z }
                end
            end

            -- without arena modifiers nothing appears
            steps[#steps + 1] = function()
                fight(nil, 30, 18, function(r)
                    T.check(r.most == 0, string.format("without them: no hazards (%d)", r.most))
                    T.check(r.lost.red <= 0 and r.lost.blue <= 0, string.format("without them: nobody is hurt (%.0f, %.0f)", r.lost.red, r.lost.blue))
                end)
            end
            -- Barrel Rain drops explosive barrels that go off when something damages them (as in a run, where the
            -- player shoots them): units that fight among them set them off. (Their blast is the landmines'.)
            steps[#steps + 1] = function()
                local barrels, near, wentOff, watching = {}, {}, 0, true
                pcall(NotifyOnNewObject, "/Game/Blueprint/Destructible/Barrel/BP_Destructible_ExplosiveBarrel.BP_Destructible_ExplosiveBarrel_C",
                    function(b) barrels[#barrels + 1] = b end)
                local centre = ground(700, 500)
                -- (a barrel seen over the armies that then disappears, hides or is parked far away went off)
                local function look()
                    if not watching then return end
                    for _, b in ipairs(barrels) do
                        local key = tostring(b)
                        local ok, here = pcall(function()
                            if not b:IsValid() or b.bHidden then return false end
                            local l = b:K2_GetActorLocation()
                            return math.sqrt((l.X - centre.X) ^ 2 + (l.Y - centre.Y) ^ 2) < 5000
                        end)
                        here = ok and here
                        if here then near[key] = true
                        elseif near[key] then near[key] = nil wentOff = wentOff + 1 end
                    end
                    T.later(100, look)
                end
                T.later(100, look)
                fight("modBarrelRain", 30, 20, function(r)
                    watching = false
                    T.log("modBarrelRain: %d barrels went off during the fight (%d hazards at most); crab %.0f; left %d", wentOff, r.most, r.crab, r.left)
                    T.check(r.most > 0, string.format("modBarrelRain: barrels fall over the armies (%d)", r.most))
                    T.check(wentOff > 0, string.format("modBarrelRain: fighting units set them off (%d)", wentOff))
                    T.check(r.left == 0, string.format("modBarrelRain: nothing is left after the battle (%d)", r.left))
                    T.check(r.crab <= 0, string.format("modBarrelRain: not the player's crab (%.0f)", r.crab))
                end, true)
            end
            for _, key in ipairs({ "modLandmineRain", "modMeteorShower", "modFreezingGround", "modBurningGround" }) do
                steps[#steps + 1] = function()
                    fight(key, 30, 18, function(r)
                        T.log("%s: %d hazards at most; lost red %.0f blue %.0f; stacks red %d blue %d; crab %.0f; left %d", key, r.most,
                            r.lost.red, r.lost.blue, r.stacks.red, r.stacks.blue, r.crab, r.left)
                        T.check(r.most > 0, string.format("%s: hazards appear over the armies (%d)", key, r.most))
                        T.check((r.lost.red > 0 or r.stacks.red > 0) and (r.lost.blue > 0 or r.stacks.blue > 0),
                            string.format("%s: they hurt both teams (red %.0f / %d stacks, blue %.0f / %d stacks)", key, r.lost.red, r.stacks.red, r.lost.blue, r.stacks.blue))
                        T.check(r.crab <= 0, string.format("%s: not the player's crab (%.0f)", key, r.crab))
                        T.check(r.left == 0, string.format("%s: nothing is left after the battle (%d)", key, r.left))
                    end)
                end
            end
            -- strength: the same meteors at island 1 and island 40
            local weak
            for _, island in ipairs({ 1, 40 }) do
                steps[#steps + 1] = function()
                    fight("modMeteorShower", island, 18, function(r)
                        local lost = r.lost.red + r.lost.blue
                        T.log("meteors at island %d: %.0f health lost", island, lost)
                        if island == 1 then weak = lost
                        else T.check(lost > 3 * (weak or 0) and lost > 0, string.format("meteors hurt more in a stronger battle (%.0f at island 40, %.0f at island 1)", lost, weak or 0)) end
                    end)
                end
            end
            nextStep()
        end)
    end)
end
