-- Direct scenario (headless): the unit modifiers in battles, each against the same battle without it.
-- Thick Skin (half damage taken at first), Icy / Fiery / Poisonous (hits add Ice / Fire / Poison stacks),
-- One Hit (one hit kills), the six death effects (a death leaves projectiles or actors), Mirrored Projectiles (hit
-- units fire back). After each battle the game state's challenge modifiers are its own again.
return function(T)
    local travel, army, battle, game = T.require("travel"), T.require("army"), T.require("battle"), T.require("game")
    local modifiers = T.require("modifiers")
    local kismet = StaticFindObject("/Script/Engine.Default__KismetSystemLibrary")
    local none = { R = 0, G = 0, B = 0, A = 0 }
    local gs = FindFirstOf("CrabGS")
    local function gsList()
        local out = {}
        gs.ChallengeModifiers:ForEach(function(_, e) out[#out + 1] = e:get() end)
        return table.concat(out, ",")
    end
    local function only(key)
        for _, m in ipairs(modifiers.list) do modifiers.set(m, m.key == key) end
    end
    local function S(island) return { island = island, nightmare = false, ultraChaos = false, impossible = false } end
    -- A unit that keeps its AI (switching it off leaves the game's AI controller without a unit, which crashes the
    -- game's movement update) but never attacks: it cannot walk, jump or dash, and waits forever between actions.
    local firedBack, mirrorReds = 0, nil -- (Mirrored Projectiles: the game's fire-back events on red Crabs)
    local function harmless(o)
        o.CharacterMovement.MaxWalkSpeed = 0
        o.bIsImmuneToKnockbacks = true -- (dozens of rings and blasts at once throw units off the island)
        -- (the AI controller keeps its own copy of the AI settings)
        for _, settings in ipairs({ o.AISettings, o.OwningAIC and o.OwningAIC:IsValid() and o.OwningAIC.AISettings or nil }) do
            settings.JumpProbability = 0
            settings.DashProbability = 0
            settings.TimeBetweenActionsMin = 1000
            settings.TimeBetweenActionsMax = 1000
        end
    end
    -- visible projectiles of any kind (enemy weapons use subclasses of CrabProjectile)
    local function visibleProjectiles()
        local n = 0
        for _, a in ipairs(FindAllOf("Actor") or {}) do
            if a:IsValid() and not a.bHidden and a:GetClass():GetFName():ToString():find("Projectile", 1, true) then n = n + 1 end
        end
        return n
    end
    -- name -> visible actor (the game keeps pools of hidden projectiles and shows one when it is fired)
    local function actorNames()
        local set = {}
        for _, a in ipairs(FindAllOf("Actor") or {}) do if a:IsValid() and not a.bHidden then set[a:GetFullName()] = a end end
        return set
    end
    -- Classes of actors that appeared or became visible since `before` (not units), added to `found`.
    local function newClasses(before, found)
        for name, a in pairs(actorNames()) do
            if not before[name] and a:IsValid() then
                local cls = a:GetClass():GetFName():ToString()
                if not cls:find("^BP_Enemy_") and not cls:find("TextRender") and not cls:find("StaticMeshActor") then found[cls] = true end
            end
        end
    end
    local function keys(set) local out = {} for k in pairs(set) do out[#out + 1] = k end table.sort(out) return table.concat(out, " ") end
    local function extra(set, base) for k in pairs(set) do if not base[k] then return k end end end

    local steps, ground = {}, nil
    local function nextStep()
        local s = table.remove(steps, 1)
        if s then s() else
            only(nil)
            travel.toLobby(function() T.done() end)
        end
    end
    -- A battle: place(), then watch(units, t) every 100 ms until it returns true or `seconds` pass; then stop.
    local function fight(key, place, watch, seconds, after)
        only(key)
        local before = gsList()
        place()
        local ended, endedAt
        battle.start(function(r) ended = r end)
        local started = os.clock()
        local function poll()
            local units = army.units()
            local done = watch(units, os.clock() - started, ended)
            if ended and not endedAt then endedAt = os.clock() end
            -- (after the end, keep watching for 1.5 s: effects of the last death appear a moment later)
            if done or (endedAt and os.clock() - endedAt > 1.5) or os.clock() - started > seconds then
                if not ended then battle.stop() end
                local r = ended
                T.later(1500, function()
                    T.check(gsList() == before, (key or "none") .. ": afterwards the game state's modifiers are its own (" .. gsList() .. ")")
                    army.clear()
                    after(r)
                    T.later(1000, nextStep)
                end)
                return
            end
            T.later(100, poll)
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
            -- (everything 18 m further in, where the test islands (Tropical Arena C and E) are flat and wide: nothing
            -- is knocked off an edge)
            ground = function(along, across)
                along = along + 1800
                local x, y = c.X + dx * along - dy * (across or 0), c.Y + dy * along + dx * (across or 0)
                local hit = {}
                if kismet:LineTraceSingle(game.controller(), { X = x, Y = y, Z = c.Z + 3000 }, { X = x, Y = y, Z = c.Z - 20000 }, 0, false, { game.pawn() }, 0, hit, true, none, none, 0) then
                    return { X = hit.ImpactPoint.X, Y = hit.ImpactPoint.Y, Z = hit.ImpactPoint.Z }
                end
            end
            local function pair(redIsland, blueIsland, blueId)
                army.place("red", "Crab", ground(800, 0), 0, 0, S(redIsland))
                army.place("blue", blueId or "Crab", ground(1000, 0), 180, 0, S(blueIsland))
            end

            -- Heavy (the sandbox's own): every unit walks at 0.75x and falls at 1.15x, death spawns too
            local light
            for _, key in ipairs({ false, "modHeavy" }) do
                steps[#steps + 1] = function()
                    local seen, got = {}, { unit = {}, child = {} }
                    fight(key or nil, function()
                        -- (a Pumpkin splits on death only by chance: twelve of them)
                        for i = 0, 11 do army.place("red", "Pumpkin", ground(600 + (i % 4) * 150, (i // 4) * 200 - 200), 0, 0, S(1)) end
                        army.place("blue", "Crab", ground(1000, 0), 180, 0, S(100))
                    end, function(units)
                        for _, u in ipairs(units) do
                            if u.team == "red" and u.object:IsValid() and not seen[u.address] then
                                seen[u.address] = true
                                local m = u.object.CharacterMovement
                                local list = u.child and got.child or got.unit
                                list[#list + 1] = { speed = m.MaxWalkSpeed, gravity = m.GravityScale }
                            end
                        end
                        return #got.child >= 2 and #got.unit >= 12
                    end, 30, function()
                        local function first(list) return list[1] or { speed = 0, gravity = 0 } end
                        local u, c = first(got.unit), first(got.child)
                        if not key then light = { unit = u, child = c } return end
                        local function near(a, b) return math.abs(a - b) <= 0.02 * math.max(math.abs(b), 1) end
                        T.check(near(u.speed, light.unit.speed * 0.75) and near(u.gravity, light.unit.gravity * 1.15),
                            string.format("Heavy: units walk at 0.75x and fall at 1.15x (speed %.0f vs %.0f, gravity %.2f vs %.2f)", u.speed, light.unit.speed, u.gravity, light.unit.gravity))
                        T.check(#got.child > 0 and near(c.speed, light.child.speed * 0.75) and near(c.gravity, light.child.gravity * 1.15),
                            string.format("Heavy: death spawns too (%d seen; speed %.0f vs %.0f, gravity %.2f vs %.2f)", #got.child, c.speed, light.child.speed, c.gravity, light.child.gravity))
                    end)
                end
            end
            -- Thick Skin
            for _, key in ipairs({ false, "modThickSkin" }) do
                steps[#steps + 1] = function()
                    local reduction
                    fight(key or nil, function() pair(1, 1) end, function(units)
                        for _, u in ipairs(units) do if u.object:IsValid() then reduction = u.object.CurrentDamageReduction return true end end
                    end, 3, function()
                        if key then T.check(reduction and reduction < 0.6, string.format("Thick Skin: units start at half damage taken (%s)", tostring(reduction)))
                        else T.check(reduction and reduction >= 0.99, "without it: full damage taken") end
                    end)
                end
            end
            -- Icy / Fiery / Poisonous: two units that cannot kill each other quickly (island 1000: 10^12 health)
            for _, case in ipairs({ { false }, { "modIcy", "IceStack" }, { "modFiery", "FireStack" }, { "modPoisonous", "PoisonStack" } }) do
                steps[#steps + 1] = function()
                    local most = { IceStack = 0, FireStack = 0, PoisonStack = 0 }
                    fight(case[1] or nil, function() pair(1000, 1000) end, function(units)
                        for _, u in ipairs(units) do
                            if u.object:IsValid() then
                                local d = u.object.DebuffState
                                for k in pairs(most) do most[k] = math.max(most[k], d[k]) end
                            end
                        end
                        return case[2] and most[case[2]] > 0
                    end, 15, function()
                        if case[1] then T.check(most[case[2]] > 0, string.format("%s: hits add %s (%d)", case[1], case[2], most[case[2]]))
                        else T.check(most.IceStack + most.FireStack + most.PoisonStack == 0, "without them: no Ice, Fire or Poison stacks") end
                    end)
                end
            end
            -- One Hit: two island-200 Crabs (millions of health); with it the battle ends after a hit or two, without
            -- it many hits land first (or nobody dies)
            local function hits()
                local none0, red, blue, spared, redBlasts, blueBlasts = TACS_HitStats()
                return { none = none0, red = red, blue = blue, spared = spared, other = redBlasts, blasts = redBlasts + blueBlasts }
            end
            for _, key in ipairs({ false, "modOneHit" }) do
                steps[#steps + 1] = function()
                    local start, last
                    fight(key or nil, function() pair(200, 200) end, function() start = start or hits() last = hits() end, 20, function(r)
                        -- (blasts, such as a Crab's jump slam, are counted apart: they reach their targets without CanDamage)
                        local n = start and last and (last.red + last.blue + last.blasts - start.red - start.blue - start.blasts) or 0
                        if key then T.check(r and r.winner ~= nil and n <= 3, string.format("One Hit: one hit kills (%s after %d hits)", tostring(r and r.winner), n))
                        else T.check(not (r and r.winner) or n > 3, string.format("without it: no quick kill (%s after %d hits)", tostring(r and r.winner), n)) end
                    end)
                end
            end
            -- One Hit with units that split on death: a Pumpkin killed in one hit splits once, as without it (the
            -- run the game must see for the hit is not a run for the death)
            local mostChildren
            for _, key in ipairs({ false, "modOneHit" }) do
                steps[#steps + 1] = function()
                    local perParent, deaths = {}, 0
                    fight(key or nil, function()
                        -- (with One Hit the Pumpkins would kill the Crabs in one hit too, and the battle would end
                        -- before many of them die: the Pumpkins are calmed and the Crabs cannot die)
                        for i = 0, 11 do army.place("red", "Pumpkin", ground(600 + (i % 4) * 150, (i // 4) * 200 - 200), 0, 0, S(20)) end
                        for _, across in ipairs({ -200, 0, 200 }) do army.place("blue", "Crab", ground(1000, across), 180, 0, S(100)) end
                    end, function(units)
                        for _, u in ipairs(units) do
                            if u.team == "red" and not u.child and not u.calm and u.object:IsValid() then u.calm = true harmless(u.object) end
                            -- (and the Crabs cannot die: a Pumpkin's opening attack, before it is calmed, would kill one)
                            if u.team == "blue" and u.object:IsValid() then u.object.bIsInvulnerable = true end
                            if u.child and u.parent and not u.counted then
                                u.counted = true
                                perParent[u.parent] = (perParent[u.parent] or 0) + 1
                            end
                        end
                    end, 25, function()
                        local most, parents = 0, 0
                        for _, n in pairs(perParent) do most = math.max(most, n) parents = parents + 1 end
                        T.log("one hit %s: %d Pumpkins split, at most %d children each", tostring(key), parents, most)
                        if not key then mostChildren = most
                        else
                            -- (a Pumpkin that splits leaves 2 Mini Pumpkins; twice would be 4)
                            T.check(most > 0 and most <= 2,
                                string.format("One Hit: Pumpkins split, once each (at most %d children; %d without One Hit)", most, mostChildren or 0))
                        end
                    end)
                end
            end
            -- Death effects (a huge battle, so random effects show many times): 100 small red Crabs
            -- that cannot walk, jump or dash against four strong blue Crabs; a far red Crab (invulnerable) keeps the
            -- battle going. The battle without a modifier gives the victims' own share of the hits. Nobody can be
            -- knocked back: hits on 100 units raise so many rings and blasts at once that
            -- they throw the blue Crabs off the island. Hits on blue by red or by no team from the first death to 4 s after the 60th: the deaths'
            -- leftovers, plus the few first attacks of victims (the same in the battle without a modifier).
            -- Energy Rings and Spike Strikes leave too few hits to stand out from those: their check is that they appear.
            local SHOWS = { modEnergyRings = "EnergyRing", modSpikeStrikes = "Strike" }
            local baseHits, baseLost, baseOther
            -- (Homing Barrels twice: the game reuses its barrels, and the second battle must get them too)
            for _, key in ipairs({ false, "modEnergyRings", "modSpikeStrikes", "modShrapnel", "modHomingThorns", "modHomingBarrels", "modHomingBarrels",
                "modElementalExplosions" }) do
                steps[#steps + 1] = function()
                    local VICTIMS, ENOUGH = 100, 60
                    local victims, at, atDeath, last, enoughAt, shown, before = {}, nil, nil, nil, nil, nil, nil
                    local shrapnel = 0
                    local blues, hp0, hpLast = {}, nil, nil
                    local function blueHealth()
                        local sum = 0
                        for _, o in ipairs(blues) do if o:IsValid() and not o.bIsEliminated then sum = sum + o.HC.HealthInfo.CurrentHealth end end
                        return sum
                    end
                    fight(key or nil, function()
                        -- (all well inside the flat part: strong units that dash can go over an edge)
                        for k = 0, VICTIMS - 1 do army.place("red", "Crab", ground(200 + (k // 10) * 80, (k % 10 - 4.5) * 115), 0, 0, S(1)) end
                        for _, across in ipairs({ -300, -100, 100, 300 }) do army.place("blue", "Crab", ground(1100, across), 180, 0, S(50)) end
                        army.place("red", "Crab", ground(-700, 0), 0, 0, S(1))
                    end, function(units)
                        for _, u in ipairs(units) do
                            if u.team == "blue" and not u.child and not u.seen then
                                u.seen = true
                                u.object.bIsImmuneToKnockbacks = true
                                blues[#blues + 1] = u.object
                            end
                            if u.team == "red" and not u.child and u.object:IsValid() and not u.seen then
                                u.seen = true
                                harmless(u.object)
                                if #victims < VICTIMS then victims[#victims + 1] = u
                                else u.object.bIsInvulnerable = true u.object.HC.bCanBeEliminated = false end
                            end
                        end
                        local dead = 0
                        for _, v in ipairs(victims) do if not v.object:IsValid() or v.object.bIsEliminated then dead = dead + 1 end end
                        if dead == 0 and SHOWS[key] then before = before or actorNames() end
                        -- (blasts and health are counted from the start: when one blow kills a whole row, what the
                        -- deaths leave can go off within the same frame; hits from the first death, after the
                        -- victims' own opening attacks)
                        if not at then at = hits() hp0 = blueHealth() end
                        if dead > 0 and not atDeath then atDeath = hits() end
                        if at then
                            last = hits()
                            hpLast = blueHealth()
                            if SHOWS[key] and not shown then
                                local found = {}
                                newClasses(before or {}, found)
                                for cls in pairs(found) do if cls:find(SHOWS[key], 1, true) then shown = cls end end
                            end
                            if key == "modShrapnel" or key == "modHomingThorns" then
                                local n = 0
                                local mine = {}
                                for _, v in ipairs(victims) do mine[v.address] = true end
                                for _, p in ipairs(FindAllOf("CrabProjectile") or {}) do
                                    local ok, owner = pcall(function() return p.ProjectileInfo.OwningC end)
                                    if ok and owner and owner:IsValid() and not p.bHidden and mine[owner:GetAddress()] then n = n + 1 end
                                end
                                shrapnel = math.max(shrapnel, n)
                            end
                        end
                        if dead >= ENOUGH then
                            enoughAt = enoughAt or os.clock()
                            return os.clock() - enoughAt > 4
                        end
                    end, 150, function()
                        local n = atDeath and last and (last.red - atDeath.red + last.none - atDeath.none) or 0
                        T.log("death effect %s: %d hits on blue, %.0f health lost", tostring(key), n, (hp0 or 0) - (hpLast or 0))
                        local lost = (hp0 or 0) - (hpLast or 0)
                        local other = at and last and last.other - at.other or 0
                        if not key then baseHits, baseLost, baseOther = n, lost, other
                        elseif SHOWS[key] then
                            T.check(shown ~= nil, string.format("%s: the deaths leave it (%s; %d hits, %d without)", key, tostring(shown), n, baseHits or 0))
                        elseif key == "modHomingThorns" then
                            -- (the victims never attack: projectiles of theirs are the thorns)
                            T.check(shrapnel > 0 and n > (baseHits or 0), string.format("Homing Thorns: dead units fire thorns that hit the other team (%d in the air; %d hits, %d without)",
                                shrapnel, n, baseHits or 0))
                        elseif key == "modShrapnel" then
                            T.check(shrapnel > 0, string.format("Shrapnel: dead units fire their shrapnel, as in the game (%d projectiles; %d hits)", shrapnel, n))
                        elseif key == "modHomingBarrels" then
                            -- (each blast is the game's 25 damage, little against these blue units, and the health they
                            -- lose swings a lot: count the blasts that reach them)
                            T.check(other >= (baseOther or 0) + 10, string.format("Homing Barrels: red barrels go off on blue units (%d red blast hits, %d without; %.0f health)",
                                other, baseOther or 0, lost))
                        else
                            -- (either sign is enough: some leave few hits that hurt, thorns many that barely do)
                            T.check(n >= 2 * (baseHits or 0) + 5 or lost >= 3 * (baseLost or 0) + 250,
                                string.format("%s: what the deaths leave hurts the other team (%d hits and %.0f health; %d and %.0f without)",
                                    key, n, lost, baseHits or 0, baseLost or 0))
                        end
                        if key == "modHomingBarrels" then
                            -- (the barrels go off next to blue units with red ones around: the game would hurt both)
                            local spared = at and last and last.spared - at.spared or 0
                            T.check(spared > 0, string.format("Homing Barrels: a red barrel's blast leaves red units alone (%d hits on red taken out)", spared))
                        end
                    end)
                end
            end
            -- Mirrored Projectiles: 20 strong red Crabs that do not fight back by themselves, shot by four blue Fire
            -- Crabs (the game fires back only at blast, ability and damage-over-time hits: burning is one); counts the
            -- game's own fire-back event on red Crabs, and ends at the first
            pcall(RegisterHook, "/Script/CrabChampions.CrabEnemyC:MulticastSpawnMirroredProjectile", function(self)
                local ok, address = pcall(function() return self:get():GetAddress() end)
                if ok and mirrorReds and mirrorReds[address] then firedBack = firedBack + 1 end
            end)
            for _, key in ipairs({ false, "modMirrored" }) do
                steps[#steps + 1] = function()
                    local reds = {}
                    firedBack = 0
                    mirrorReds = reds
                    fight(key or nil, function()
                        for k = 0, 19 do army.place("red", "Crab", ground(200 + (k // 5) * 120, (k % 5 - 2) * 200), 0, 0, S(200)) end
                        -- (the game fires back now and then: six Fire Crabs, up to 45 s)
                        for _, across in ipairs({ -350, -210, -70, 70, 210, 350 }) do army.place("blue", "FireCrab", ground(850, across), 180, 0, S(50)) end
                    end, function(units)
                        for _, u in ipairs(units) do
                            if u.object:IsValid() and not u.seen then
                                u.seen = true
                                u.object.bIsImmuneToKnockbacks = true
                                if u.team == "red" then reds[u.address] = true harmless(u.object) end
                            end
                        end
                        return firedBack > 0
                    end, 45, function()
                        local fired = firedBack
                        mirrorReds = nil
                        if key then T.check(fired > 0, string.format("Mirrored Projectiles: hit red Crabs fire back (%d times)", fired))
                        else T.check(fired == 0, string.format("without it: red Crabs fire nothing (%d)", fired)) end
                    end)
                end
            end
            nextStep()
        end)
    end)
end
