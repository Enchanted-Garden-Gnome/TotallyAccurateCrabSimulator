-- Direct scenario (headless, in the lobby): strength.lua's four multipliers equal the game's own for the same
-- island and difficulty modifiers. TACS_GameEnemyStats (test-only, native) lets the game compute them for a
-- moment and puts everything back; afterwards the game state and the level's stats are as before.
return function(T)
    local strength = T.require("strength")
    if not T.check(type(TACS_GameEnemyStats) == "function", "TACS_GameEnemyStats exists") then return T.done() end
    local gs = FindFirstOf("CrabGS")
    local function modifierCount()
        local n = 0
        gs.DifficultyModifiers:ForEach(function() n = n + 1 end)
        return n
    end
    local islandBefore, modsBefore = gs.CurrentIsland, modifierCount()
    local levelBefore = { TACS_LevelEnemyStats() }

    local combos = {
        { "none", false, false, false }, { "NM", true, false, false }, { "UC", false, true, false },
        { "IM", false, false, true }, { "NM+UC+IM", true, true, true },
    }
    local names = { "health", "movement", "action", "damage" }
    local bad, total = 0, 0
    for _, island in ipairs({ 1, 6, 7, 8, 13, 14, 21, 27, 28, 29, 35, 56, 57, 100 }) do
        for _, c in ipairs(combos) do
            local game = { TACS_GameEnemyStats(island, c[2], c[3], c[4]) }
            local ours = strength.multipliers({ island = island, nightmare = c[2], ultraChaos = c[3], impossible = c[4] })
            for i, name in ipairs(names) do
                total = total + 1
                local g, o = game[i], ours[name]
                if not g or math.abs(g - o) > math.abs(g) * 0.001 then
                    bad = bad + 1
                    T.log("MISMATCH island %d %s %s: game %s, ours %s", island, c[1], name, tostring(g), tostring(o))
                end
            end
        end
    end
    T.check(total > 0 and bad == 0, string.format("all %d numbers match the game's within 0.1%% (%d differ)", total, bad))
    T.check(gs.CurrentIsland == islandBefore, "the game state's island is back")
    T.check(modifierCount() == modsBefore, "the game state's difficulty modifiers are back")
    local levelAfter = { TACS_LevelEnemyStats() }
    local same = #levelAfter == 4
    for i = 1, 4 do if levelAfter[i] ~= levelBefore[i] then same = false end end
    T.check(same, "the level's enemy stats are back")
    T.done()
end
