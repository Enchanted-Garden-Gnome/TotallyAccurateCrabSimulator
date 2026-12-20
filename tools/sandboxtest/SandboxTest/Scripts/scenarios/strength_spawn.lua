-- Direct scenario (headless, on an island): TACS_SpawnEnemy with a strength gives the unit the game's
-- multipliers for that island (buff on top), elites are not reduced for being off their own islands, the old
-- call without a strength keeps the level's stats, and units "as on island 5000" stay finite and can be killed.
return function(T)
    local travel, game, units, strength = T.require("travel"), T.require("game"), T.require("units"), T.require("strength")
    local spawned = {}
    local function find(address)
        for _, e in ipairs(FindAllOf("CrabEnemyC") or {}) do
            if e:IsValid() and e:GetAddress() == address then return e end
        end
    end
    local function spawn(id, at, team, buff, s)
        local class = units.class(units.find(id))
        local address
        if s then
            local m = strength.multipliers(s)
            address = TACS_SpawnEnemy(class:GetAddress(), at.X, at.Y, at.Z, 0, team, buff, m.health, m.movement, m.action, m.damage, 0)
        else
            address = TACS_SpawnEnemy(class:GetAddress(), at.X, at.Y, at.Z, 0, team, buff)
        end
        local o = address and address ~= 0 and find(address)
        if o then spawned[#spawned + 1] = o end
        return o, address
    end
    local function maxHealth(o) return o.HC.HealthInfo.CurrentMaxHealth end
    local function near(a, b, tolerance) return math.abs(a - b) <= math.abs(b) * tolerance end
    local function S(island, all) return { island = island, nightmare = all or false, ultraChaos = all or false, impossible = all or false } end

    local arrived
    travel.toIsland(T.island, function(ok) arrived = ok end)
    T.waitFor("arrived", function() return arrived ~= nil end, 30000, function()
        local c = game.pawn():K2_GetActorLocation()
        local function spot(dx, dy) return { X = c.X + dx, Y = c.Y + dy, Z = c.Z } end

        local crab = spawn("Crab", spot(600, 0), 0, 0, S(28))
        local h28 = strength.multipliers(S(28)).health
        T.check(crab and near(maxHealth(crab), crab.HC.BaseMaxHealth * h28, 0.01),
            string.format("an island-28 Crab has %.0f health (base %.0f x %.2f)", crab and maxHealth(crab) or -1, crab and crab.HC.BaseMaxHealth or -1, h28))
        if crab and type(TACS_UnitStats) == "function" then
            local _, _, _, damage = TACS_UnitStats(crab:GetAddress())
            T.check(damage and near(damage, strength.multipliers(S(28)).damage, 0.001), "...and the island-28 damage multiplier")
        else
            T.check(false, "TACS_UnitStats exists")
        end
        local healthy = spawn("Crab", spot(600, 300), 0, 3, S(28))
        T.check(healthy and near(maxHealth(healthy), healthy.HC.BaseMaxHealth * h28 * 2, 0.01), "Healthy on top doubles it")
        local elite = spawn("EliteFireCrab", spot(900, 0), 0, 0, S(5))
        local h5 = strength.multipliers(S(5)).health
        T.check(elite and near(maxHealth(elite), elite.HC.BaseMaxHealth * h5, 0.01),
            string.format("an island-5 elite is not reduced (%.0f, expected %.0f)", elite and maxHealth(elite) or -1, elite and elite.HC.BaseMaxHealth * h5 or -1))
        local level = { TACS_LevelEnemyStats() }
        local old = spawn("Crab", spot(600, -300), 0, 0, nil)
        T.check(old and near(maxHealth(old), old.HC.BaseMaxHealth * level[1], 0.01), "the old call without a strength keeps the level's stats")

        -- island 5000 with all three: finite, and two of them on opposite teams kill one another
        local a = spawn("Crab", spot(1500, 0), 1, 0, S(5000, true))
        local b = spawn("Crab", spot(1500, 250), 2, 0, S(5000, true))
        local finite = a and b and maxHealth(a) < math.huge and maxHealth(a) == maxHealth(a) and maxHealth(a) >= 1
        T.check(finite, string.format("island 5000: finite health (%s)", a and tostring(maxHealth(a)) or "?"))
        T.waitFor("one island-5000 crab kills the other", function()
            return (a and (not a:IsValid() or a.bIsEliminated)) or (b and (not b:IsValid() or b.bIsEliminated))
        end, 60000, function()
            T.check(true, "island-5000 units can be killed")
            for _, o in ipairs(spawned) do if o:IsValid() and o:HasAuthority() then o:K2_DestroyActor() end end
            travel.toLobby(function() T.done() end)
        end)
    end)
end
