-- Direct scenario (headless): the save files. A setup survives a round trip through its text; broken text is
-- refused with a reason; the label reads as designed; saves in the same second get different files; the list
-- is newest first; delete removes a save; a save whose file has gone is listed as unreadable and can be deleted.
return function(T)
    local saves = T.require("saves")
    local function near(a, b) return math.abs(a - b) < 0.01 end

    local d = {
        version = 1, saved = "2026-12-19 14:20:05", island = "Tropical_Arena_E", look = 0, timeLimit = 120, battleSpeed = 2,
        modifiers = { "modThickSkin", "modHeavy" }, camera = { X = 100.5, Y = -200.25, Z = 3000, pitch = -55, yaw = 12.5 },
        units = {
            { team = "red", id = "Crab", buff = 0, strength = { island = 1, nightmare = false, ultraChaos = false, impossible = false }, x = 10.25, y = 20.5, z = 30.75, yaw = 45 },
            { team = "red", id = "Pumpkin", buff = 3, strength = { island = 14, nightmare = true, ultraChaos = false, impossible = false }, x = -1.5, y = 2.25, z = 3, yaw = -90 },
            { team = "blue", id = "Ant", buff = 0, strength = { island = 2, nightmare = false, ultraChaos = true, impossible = true }, x = 1000, y = 2000, z = 300, yaw = 180 },
        },
    }

    -- 1. round trip
    local back, why = saves.parse(saves.serialize(d))
    local same = back ~= nil and back.island == d.island and back.look == d.look and back.timeLimit == 120 and back.battleSpeed == 2
        and #back.modifiers == 2 and back.modifiers[1] == "modThickSkin" and back.modifiers[2] == "modHeavy"
        and back.camera and near(back.camera.X, 100.5) and near(back.camera.yaw, 12.5) and #back.units == 3
    if same then
        for i, u in ipairs(d.units) do
            local b = back.units[i]
            same = same and b.team == u.team and b.id == u.id and b.buff == u.buff and near(b.x, u.x) and near(b.y, u.y)
                and near(b.z, u.z) and near(b.yaw, u.yaw) and b.strength.island == u.strength.island
                and b.strength.nightmare == u.strength.nightmare and b.strength.ultraChaos == u.strength.ultraChaos
                and b.strength.impossible == u.strength.impossible
        end
    end
    T.check(same, "a setup survives a round trip through its text (" .. tostring(why) .. ")")

    -- 2. broken text
    local a1, r1 = saves.parse("")
    local a2, r2 = saves.parse("version=1\nunit=red,Crab,0,1,0,0,0,1,2,3,0\n")
    local a3, r3 = saves.parse("version=1\nisland=Tropical_Arena_E\nunit=red,Crab,0\n")
    T.check(a1 == nil and r1 ~= nil, "empty text is refused (" .. tostring(r1) .. ")")
    T.check(a2 == nil and r2 ~= nil, "text without an island is refused (" .. tostring(r2) .. ")")
    T.check(a3 == nil and r3 ~= nil, "text whose only unit line is short is refused (" .. tostring(r3) .. ")")
    local a4 = saves.parse("version=1\nisland=Tropical_Arena_E\nsomethingNew=5\nunit=red,Crab,0,1,0,0,0,1,2,3,0\n")
    T.check(a4 ~= nil and #a4.units == 1, "an unknown key is ignored")

    -- 3. the label
    local two = { saved = "2026-12-19 14:20:05", island = "Tropical_Arena_E", look = 0, units = {
        { team = "red" }, { team = "red" }, { team = "blue" } } }
    local label = saves.label(two)
    T.check(label == "Tropical Arena E · Tropical sunny · 2 vs 1 · Dec 19 14:20", "the label: " .. label)

    -- 4. files: two in the same second, newest first, delete
    local before = #saves.list()
    local f1 = saves.write(d)
    local f2 = saves.write(d)
    T.check(f1 and f2 and f1 ~= f2, string.format("two saves in the same second get two files (%s, %s)", tostring(f1), tostring(f2)))
    local list = saves.list()
    T.check(#list == before + 2 and list[1].file == f2 and list[2].file == f1, "the list is newest first")
    T.check(list[1].data ~= nil and list[1].label:find("Tropical Arena E", 1, true) ~= nil, "a listed save reads back (" .. tostring(list[1].label) .. ")")
    T.check(saves.delete(f1) and #saves.list() == before + 1, "delete removes a save")
    T.check(io.open(saves.dir .. "/" .. f1, "r") == nil, "...and its file")

    -- 5. a save whose file has gone
    os.remove(saves.dir .. "/" .. f2)
    local gone
    for _, e in ipairs(saves.list()) do if e.file == f2 then gone = e end end
    T.check(gone ~= nil and gone.data == nil and gone.label == "Unreadable save", "a save whose file has gone is listed as unreadable")
    T.check(saves.delete(f2) and #saves.list() == before, "...and can be deleted")
    -- 6. a hand-edited look that does not exist is left out (the island keeps its look)
    local good = "version=1\nisland=Tropical_Arena_E\nlook=1\nunit=red,Crab,0,1,0,0,0,1,2,3,0\n"
    local bad = "version=1\nisland=Tropical_Arena_E\nlook=99\nunit=red,Crab,0,1,0,0,0,1,2,3,0\n"
    local frac = "version=1\nisland=Tropical_Arena_E\nlook=1.5\nunit=red,Crab,0,1,0,0,0,1,2,3,0\n"
    T.check((saves.parse(good) or {}).look == 1, "a real look is kept")
    local b1, b2 = saves.parse(bad), saves.parse(frac)
    T.check(b1 ~= nil and b1.look == nil and b2 ~= nil and b2.look == nil, "a look that does not exist is left out (99, 1.5)")

    -- 7. the list survives a crash while the index was being rewritten (only index.txt.tmp left)
    local f3 = saves.write(d)
    local count = #saves.list()
    local index = saves.dir .. "/index.txt"
    os.remove(index .. ".tmp")
    T.check(os.rename(index, index .. ".tmp") ~= nil, "(index moved aside, as a crash would leave it)")
    T.check(#saves.list() == count, "the saves are still listed from index.txt.tmp (" .. #saves.list() .. " of " .. count .. ")")
    local f4 = saves.write(d)
    T.check(io.open(index, "r") ~= nil and #saves.list() == count + 1, "the next save writes index.txt again")
    saves.delete(f3) saves.delete(f4)
    T.done()
end
