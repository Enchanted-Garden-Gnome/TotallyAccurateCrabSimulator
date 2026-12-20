-- Direct scenario (headless, on an island): the two strength effects outside the four multipliers.
-- Ultra Chaos: a unit's AI waits 1 s instead of 2 s before its first attack (the AI's start timer).
-- Looping (island 29 and up): elites and bosses start out taking half damage and recover to full; an island-28
-- elite and a looping ordinary unit take full damage from the start.
return function(T)
    local travel, game, units, strength = T.require("travel"), T.require("game"), T.require("units"), T.require("strength")
    local spawned = {}
    local function find(address)
        for _, e in ipairs(FindAllOf("CrabEnemyC") or {}) do
            if e:IsValid() and e:GetAddress() == address then return e end
        end
    end
    local function spawn(id, at, team, s)
        local m = strength.multipliers(s)
        local flags = (s.ultraChaos and 1 or 0) | (s.island > 28 and 2 or 0)
        local address = TACS_SpawnEnemy(units.class(units.find(id)):GetAddress(), at.X, at.Y, at.Z, 0, team, 0, m.health, m.movement, m.action, m.damage, flags)
        local o = address and address ~= 0 and find(address)
        if o then spawned[#spawned + 1] = o end
        return o
    end
    local function S(island, uc) return { island = island, nightmare = false, ultraChaos = uc or false, impossible = false } end

    local arrived
    travel.toIsland(T.island, function(ok) arrived = ok end)
    T.waitFor("arrived", function() return arrived ~= nil end, 30000, function()
        local c = game.pawn():K2_GetActorLocation()
        local function spot(dx, dy) return { X = c.X + dx, Y = c.Y + dy, Z = c.Z } end

        -- damage reduction right after spawning
        local elite40 = spawn("EliteFireCrab", spot(-1500, 1500), 0, S(40))
        local elite28 = spawn("EliteFireCrab", spot(-1500, 2200), 0, S(28))
        local crab40 = spawn("Crab", spot(-1500, 2900), 0, S(40))
        T.later(500, function()
            T.check(elite40 and elite40.CurrentDamageReduction < 0.6, string.format("an island-40 elite takes half damage at first (%.2f)", elite40 and elite40.CurrentDamageReduction or -1))
            T.check(elite28 and elite28.CurrentDamageReduction >= 0.99, string.format("an island-28 elite takes full damage (%.2f)", elite28 and elite28.CurrentDamageReduction or -1))
            T.check(crab40 and crab40.CurrentDamageReduction >= 0.99, string.format("an island-40 Crab takes full damage (%.2f)", crab40 and crab40.CurrentDamageReduction or -1))

            -- the first attack's wait (the AI's start timer, 2 s, or 1 s with Ultra Chaos): read from the engine
            local KSL = StaticFindObject("/Script/Engine.Default__KismetSystemLibrary")
            local function startWait(o)
                local h = TACS_AIStartTimer(o:GetAddress())
                if not h or h == 0 then return nil end
                local left = KSL:K2_GetTimerRemainingTimeHandle(game.controller(), { Handle = h })
                return left and left > 0 and left or nil
            end
            local watch = {}
            for i, uc in ipairs({ true, false, true, false }) do
                watch[#watch + 1] = { unit = spawn("Crab", spot(900, 500 * i), 1, S(1, uc)), uc = uc }
            end
            local function allSeen()
                local all = true
                for _, w in ipairs(watch) do
                    if not w.wait and w.unit and w.unit:IsValid() then w.wait = startWait(w.unit) end
                    if not w.wait then all = false end
                end
                return all
            end
            T.waitFor("every unit's AI starts", allSeen, 20000, function()
                for _, w in ipairs(watch) do
                    local want = w.uc and 1.0 or 2.0
                    T.check(w.wait > want - 0.25 and w.wait <= want + 0.01,
                        string.format("%s Ultra Chaos the first attack waits %.1f s (%.2f)", w.uc and "with" or "without", want, w.wait))
                end
                T.waitFor("the island-40 elite recovers to full", function()
                    return elite40 and elite40:IsValid() and elite40.CurrentDamageReduction >= 0.95
                end, 40000, function()
                    T.check(true, "the island-40 elite recovers to full damage taken")
                    for _, o in ipairs(spawned) do if o:IsValid() and o:HasAuthority() then o:K2_DestroyActor() end end
                    travel.toLobby(function() T.done() end)
                end)
            end)
        end)
    end)
end
