-- Direct scenario (headless, on an island): TACS_SetBattleModifiers puts a battle's challenge modifiers into the
-- game state and sandbox spawns see them (Thick Skin: half damage taken at first); without them they do not;
-- clearing them gives the game state back exactly what it had. Also the results screen's modifiers line.
return function(T)
    local travel, game, units, strength = T.require("travel"), T.require("game"), T.require("units"), T.require("strength")
    if not T.check(type(TACS_SetBattleModifiers) == "function", "TACS_SetBattleModifiers exists") then return T.done() end
    -- the results screen's line naming them
    local results, modifiers = T.require("results"), T.require("modifiers")
    T.check(results.modifiersLine({}) == nil, "results: no modifiers, no line")
    T.check(results.modifiersLine({ "THICK SKIN", "HEAVY" }) == "MODIFIERS: THICK SKIN · HEAVY", "results: the modifiers in one line")
    local all = {}
    for _, m in ipairs(modifiers.list) do all[#all + 1] = m.name end
    local long = results.modifiersLine(all)
    T.check(long and #long <= 120 and long:find("%+%d+ more$") ~= nil, "results: all 18 fit, cut with +N more (" .. tostring(long) .. ")")
    local THICK_SKIN = 11
    local gs = FindFirstOf("CrabGS")
    local function list()
        local out = {}
        gs.ChallengeModifiers:ForEach(function(_, e) out[#out + 1] = e:get() end)
        return table.concat(out, ",")
    end
    local spawned = {}
    local function spawn(at)
        local m = strength.multipliers({ island = 1 })
        local address = TACS_SpawnEnemy(units.class(units.find("Crab")):GetAddress(), at.X, at.Y, at.Z, 0, 1, 0, m.health, m.movement, m.action, m.damage, 0)
        for _, e in ipairs(FindAllOf("CrabEnemyC") or {}) do
            if e:IsValid() and e:GetAddress() == address then spawned[#spawned + 1] = e return e end
        end
    end

    local arrived
    travel.toIsland(T.island, function(ok) arrived = ok end)
    T.waitFor("arrived", function() return arrived ~= nil end, 30000, function()
        local c = game.pawn():K2_GetActorLocation()
        local before = list()
        local plain = spawn({ X = c.X + 600, Y = c.Y, Z = c.Z })
        T.check(plain and plain.CurrentDamageReduction >= 0.99, "without modifiers a unit takes full damage")
        TACS_SetBattleModifiers(THICK_SKIN)
        T.check(list() == tostring(THICK_SKIN), "the game state holds the battle's modifiers (" .. list() .. ")")
        local thick = spawn({ X = c.X + 600, Y = c.Y + 300, Z = c.Z })
        T.check(thick and thick.CurrentDamageReduction < 0.6, string.format("with Thick Skin a sandbox unit starts at half damage taken (%.2f)",
            thick and thick.CurrentDamageReduction or -1))
        TACS_SetBattleModifiers()
        T.check(list() == before, "cleared: the game state's modifiers are as before (" .. list() .. " / " .. before .. ")")
        local after = spawn({ X = c.X + 600, Y = c.Y - 300, Z = c.Z })
        T.check(after and after.CurrentDamageReduction >= 0.99, "after clearing, units take full damage again")
        TACS_SetBattleModifiers(THICK_SKIN, 23)
        TACS_SetSandbox(false)
        T.check(list() == before, "switching sandbox mode off also gives the game state back")
        TACS_SetSandbox(true)
        for _, o in ipairs(spawned) do if o:IsValid() and o:HasAuthority() then o:K2_DestroyActor() end end
        travel.toLobby(function() T.done() end)
    end)
end
