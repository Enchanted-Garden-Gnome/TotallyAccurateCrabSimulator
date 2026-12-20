-- Direct scenario (headless): strength.lua gives the game's enemy multipliers for an island and the three
-- stat-changing difficulty modifiers (reference values: the wiki's Enemy Scaling tables, read from the
-- game's code), and names, tags and keys tell every strength apart.
return function(T)
    local ok, strength = pcall(T.require, "strength")
    if not T.check(ok and type(strength) == "table", "strength.lua loads") then return T.done() end
    local function m(island, nm, uc, im)
        return strength.multipliers({ island = island, nightmare = nm or false, ultraChaos = uc or false, impossible = im or false })
    end
    local function near(a, b, tolerance) return a ~= nil and math.abs(a - b) <= math.abs(b) * tolerance end

    for _, case in ipairs({ { 1, 1.24 }, { 6, 1.24 }, { 7, 2.30 }, { 8, 3.92 }, { 14, 8.84 }, { 28, 35.90 }, { 56, 248 } }) do
        local h = m(case[1]).health
        T.check(near(h, case[2], 0.005), string.format("health on island %d is %.2f (got %s)", case[1], case[2], tostring(h)))
    end
    for _, case in ipairs({ { 1, 0.73 }, { 7, 2.00 }, { 28, 7.16 }, { 29, 7.42 } }) do
        local d = m(case[1]).damage
        T.check(near(d, case[2], 0.01), string.format("damage on island %d is %.2f (got %s)", case[1], case[2], tostring(d)))
    end
    T.check(near(m(1).movement, 0.5, 0.001) and near(m(28).movement, 0.5, 0.001), "movement 0.5 on islands 1-28")
    T.check(near(m(29).movement, 0.625, 0.001), "movement 0.625 on island 29")
    T.check(near(m(1).action, 0.75, 0.001), "action speed 0.75")
    T.check(near(m(1, false, true).action, 2.0, 0.001), "Ultra Chaos: action speed 2.0")
    T.check(near(m(1, true).movement, 1.0, 0.001), "Nightmare: movement 1.0")
    T.check(near(m(1, true, true).movement, 1.25, 0.001), "Nightmare + Ultra Chaos: movement 1.25")
    T.check(near(m(1, true).health / m(1).health, 2.0, 0.005), "Nightmare: health x2 on island 1")
    T.check(near(m(28, true).health / m(28).health, 1.66, 0.01), "Nightmare: health x1.66 on island 28")
    T.check(near(m(14, false, false, true).health, 11.52, 0.005), "Impossible Mode I: island-14 health 11.52 (exponent x1.4)")
    T.check(m(14, false, false, true).health > m(14).health, "Impossible Mode I: more health")
    T.check(near(m(29, false, false, true).action, 1.0, 0.001), "Impossible Mode I when looping: action speed +0.25")

    local tags, keys, names = {}, {}, {}
    local distinct = true
    for bits = 0, 7 do
        local s = { island = 14, nightmare = bits & 1 ~= 0, ultraChaos = bits & 2 ~= 0, impossible = bits & 4 ~= 0 }
        local t, k, n = strength.tag(s), strength.key(s), strength.name(s)
        if tags[t] or keys[k] or names[n] then distinct = false end
        tags[t], keys[k], names[n] = true, true, true
    end
    T.check(distinct, "every modifier combination has its own tag, key and name")
    T.check(strength.tag({ island = 14, nightmare = true, ultraChaos = false, impossible = false }) ~= strength.tag({ island = 15, nightmare = true, ultraChaos = false, impossible = false }), "tags tell islands apart")
    T.check(strength.name({ island = 14, nightmare = true, ultraChaos = false, impossible = false }) == "ISLAND 14 · NIGHTMARE", "name reads ISLAND 14 · NIGHTMARE")
    local d = strength.default()
    T.check(d.island == 1 and not d.nightmare and not d.ultraChaos and not d.impossible, "default: island 1, no modifiers")
    T.check(strength.normalize({ island = 0 }).island == 1, "island 0 becomes 1")
    T.check(strength.normalize({ island = 2.7 }).island == 2, "island 2.7 becomes 2")
    T.check(strength.normalize({ island = -5 }).island == 1, "island -5 becomes 1")
    T.check(strength.normalize({ island = 0 / 0 }).island == 1, "island NaN becomes 1")
    T.check(strength.flags({ island = 28, ultraChaos = true }) == 1 and strength.flags({ island = 29 }) == 2 and strength.flags({ island = 40, ultraChaos = true }) == 3,
        "flags: bit 0 Ultra Chaos, bit 1 island 29 or later")
    local big = m(5000, true, true, true)
    local finite = true
    for _, v in pairs(big) do if v ~= v then finite = false end end
    T.check(finite, "island 5000 with all three: no NaN")
    T.done()
end
