--[[
    Saved battles: a whole setup (both armies, the island, its look, the rules, the modifiers, the camera) as a
    text file in the saves folder next to these scripts, one file per save:

        version=1
        saved=2026-12-19 14:20:05
        island=Tropical_Arena_E
        look=0
        timeLimit=0
        battleSpeed=1
        modifiers=modBarrelRain,modThickSkin
        camera=X,Y,Z,pitch,yaw
        unit=team,id,buff,island,nightmare,ultraChaos,impossible,X,Y,Z,yaw     (one line per unit; switches 0/1)

    Unknown keys are ignored (later versions can add some); a file without version, island or a readable unit
    line cannot be read. Lua cannot list a folder's files, so saves/index.txt lists them (oldest first).
    Files are written to a temporary name and then renamed over, so a save is never half-written.
--]]
local islands = require("islands")
local looks = require("looks")
local saves = {}

saves.dir = require("game").scriptsDir .. "/saves"
local INDEX = saves.dir .. "/index.txt"
local MONTHS = { "Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec" }

local function num(v)
    if math.type and math.type(v) == "integer" then return tostring(v) end
    if v == math.floor(v) and math.abs(v) < 1e15 then return string.format("%d", v) end
    return string.format("%.2f", v)
end
local function bit(b) return b and "1" or "0" end

function saves.serialize(d)
    local out = {
        "version=" .. (d.version or 1),
        "saved=" .. (d.saved or ""),
        "island=" .. d.island,
        "look=" .. num(d.look or 0),
        "timeLimit=" .. num(d.timeLimit or 0),
        "battleSpeed=" .. num(d.battleSpeed or 1),
        "modifiers=" .. table.concat(d.modifiers or {}, ","),
    }
    if d.camera then
        local c = d.camera
        out[#out + 1] = "camera=" .. table.concat({ num(c.X), num(c.Y), num(c.Z), num(c.pitch), num(c.yaw) }, ",")
    end
    for _, u in ipairs(d.units or {}) do
        local s = u.strength or {}
        out[#out + 1] = "unit=" .. table.concat({ u.team, u.id, num(u.buff or 0), num(s.island or 1), bit(s.nightmare),
            bit(s.ultraChaos), bit(s.impossible), num(u.x), num(u.y), num(u.z), num(u.yaw or 0) }, ",")
    end
    return table.concat(out, "\n") .. "\n"
end

local function split(s)
    local t = {}
    for part in (s .. ","):gmatch("([^,]*),") do t[#t + 1] = part end
    return t
end

function saves.parse(text)
    if type(text) ~= "string" then return nil, "no text" end
    local d = { modifiers = {}, units = {} }
    for line in text:gmatch("[^\r\n]+") do
        local k, v = line:match("^(%w+)=(.*)$")
        if k == "version" then d.version = tonumber(v)
        elseif k == "saved" then d.saved = v
        elseif k == "island" then d.island = v ~= "" and v or nil
        elseif k == "look" then
            local n = tonumber(v)
            if n and looks.valid(n) then d.look = math.floor(n) end -- (a look the game does not have is left out)
        elseif k == "timeLimit" then d.timeLimit = tonumber(v)
        elseif k == "battleSpeed" then d.battleSpeed = tonumber(v)
        elseif k == "modifiers" then
            for _, m in ipairs(split(v)) do if m ~= "" then d.modifiers[#d.modifiers + 1] = m end end
        elseif k == "camera" then
            local c = split(v)
            local n = {}
            for i = 1, 5 do n[i] = tonumber(c[i]) end
            if n[1] and n[2] and n[3] and n[4] and n[5] then d.camera = { X = n[1], Y = n[2], Z = n[3], pitch = n[4], yaw = n[5] } end
        elseif k == "unit" then
            local f = split(v)
            local x, y, z, yaw = tonumber(f[8]), tonumber(f[9]), tonumber(f[10]), tonumber(f[11])
            if #f >= 11 and (f[1] == "red" or f[1] == "blue") and f[2] ~= "" and x and y and z and yaw then
                d.units[#d.units + 1] = { team = f[1], id = f[2], buff = tonumber(f[3]) or 0,
                    strength = { island = tonumber(f[4]) or 1, nightmare = f[5] == "1", ultraChaos = f[6] == "1", impossible = f[7] == "1" },
                    x = x, y = y, z = z, yaw = yaw }
            end
        end
    end
    if not d.version then return nil, "no version" end
    if not d.island then return nil, "no island" end
    if #d.units == 0 then return nil, "no units" end
    return d
end

-- "Tropical Arena E · Tropical sunny · 48 vs 48 · Dec 19 14:20"
function saves.label(d)
    local island = islands.find(d.island)
    local name = island and islands.title(island) or d.island
    local red, blue = 0, 0
    for _, u in ipairs(d.units or {}) do if u.team == "red" then red = red + 1 else blue = blue + 1 end end
    local when = ""
    local _, mo, da, hh, mi = (d.saved or ""):match("^(%d+)-(%d+)-(%d+) (%d+):(%d+)")
    if mo then when = string.format("%s %d %s:%s", MONTHS[tonumber(mo)] or "?", tonumber(da), hh, mi) end
    return string.format("%s · %s · %d vs %d · %s", name, looks.name(d.look or 0), red, blue, when)
end

local function readFile(path)
    local f = io.open(path, "r")
    if not f then return nil end
    local text = f:read("a")
    f:close()
    return text
end

local function writeFile(path, text)
    local tmp = path .. ".tmp"
    local f = io.open(tmp, "w")
    if not f then return false end
    f:write(text)
    f:close()
    os.remove(path) -- (Windows: rename does not replace)
    return os.rename(tmp, path) ~= nil
end

-- (if the game stopped between removing index.txt and renaming its new copy, the copy is index.txt.tmp)
local function readIndex()
    local out = {}
    for line in (readFile(INDEX) or readFile(INDEX .. ".tmp") or ""):gmatch("[^\r\n]+") do
        if line:match("^[%w%-]+%.txt$") then out[#out + 1] = line end
    end
    return out
end

local function writeIndex(list) return writeFile(INDEX, table.concat(list, "\n") .. (#list > 0 and "\n" or "")) end

function saves.read(file)
    local text = readFile(saves.dir .. "/" .. file)
    if not text then return nil, "file missing" end
    return saves.parse(text)
end

-- Writes a save (its `saved` time is set now). Returns the file name, or nil and a reason.
function saves.write(d)
    d.version = 1
    d.saved = os.date("%Y-%m-%d %H:%M:%S")
    local base = os.date("%Y%m%d-%H%M%S")
    local index = readIndex()
    local taken = {}
    for _, f in ipairs(index) do taken[f] = true end
    local file, n = base .. ".txt", 1
    while taken[file] or readFile(saves.dir .. "/" .. file) do
        n = n + 1
        file = string.format("%s-%d.txt", base, n)
    end
    if not writeFile(saves.dir .. "/" .. file, saves.serialize(d)) then return nil, "could not write " .. file end
    index[#index + 1] = file
    if not writeIndex(index) then return nil, "could not update the index" end
    return file
end

-- Every save, newest first: { file, data (nil when unreadable), label }.
function saves.list()
    local index = readIndex()
    local out = {}
    for i = #index, 1, -1 do
        local d = saves.read(index[i])
        out[#out + 1] = { file = index[i], data = d, label = d and saves.label(d) or "Unreadable save" }
    end
    return out
end

function saves.delete(file)
    local index, kept, found = readIndex(), {}, false
    for _, f in ipairs(index) do
        if f == file then found = true else kept[#kept + 1] = f end
    end
    os.remove(saves.dir .. "/" .. file)
    if found then writeIndex(kept) end
    return found
end

-- The current setup as a save (not yet written): the island, its look, the rules, the modifiers that are on,
-- the camera and every placed unit.
function saves.capture()
    local army, travel, settings, modifiers, camera = require("army"), require("travel"), require("settings"),
        require("modifiers"), require("camera")
    local d = { version = 1, island = travel.current(), look = looks.current(), timeLimit = settings.get("timeLimit"),
        battleSpeed = settings.get("battleSpeed"), modifiers = {}, units = {} }
    for _, m in ipairs(modifiers.list) do if modifiers.isOn(m) then d.modifiers[#d.modifiers + 1] = m.key end end
    local at, view = camera.location(), camera.view()
    if at then d.camera = { X = at.X, Y = at.Y, Z = at.Z, pitch = view.Pitch, yaw = view.Yaw } end
    local layout = army.layout()
    for _, team in ipairs({ "red", "blue" }) do
        for _, u in ipairs(layout[team]) do
            d.units[#d.units + 1] = { team = team, id = u.id, buff = u.buff, strength = u.strength, x = u.x, y = u.y, z = u.z, yaw = u.yaw }
        end
    end
    return d
end

-- Puts a save back on its island (the caller travels there first): the placed units are replaced by the
-- save's, and its look, rules, modifiers and camera become the current ones. Returns how many units were
-- placed and how many could not be (an unknown type, for one).
-- A bad value in one part (a hand-edited save) is logged and skipped; the rest still loads.
function saves.apply(d)
    local army, settings, modifiers, camera = require("army"), require("settings"), require("modifiers"), require("camera")
    local log = require("log")
    local function part(what, fn)
        local ok, err = pcall(fn)
        if not ok then log.info("saves: the save's %s could not be applied: %s", what, tostring(err)) end
    end
    army.clear()
    part("look", function() if d.look then looks.apply(d.look) end end)
    part("rules", function()
        if d.timeLimit then settings.set("timeLimit", d.timeLimit) end
        if d.battleSpeed then settings.set("battleSpeed", d.battleSpeed) end
    end)
    part("modifiers", function()
        local on = {}
        for _, key in ipairs(d.modifiers or {}) do on[key] = true end
        for _, m in ipairs(modifiers.list) do modifiers.set(m, on[m.key] == true) end
    end)
    part("camera", function()
        if d.camera then
            camera.moveTo(d.camera)
            camera.look(d.camera.pitch, d.camera.yaw)
        end
    end)
    local placed, failed = 0, 0
    for _, u in ipairs(d.units or {}) do
        local ok, entry = pcall(army.place, u.team, u.id, { X = u.x, Y = u.y, Z = u.z }, u.yaw, u.buff, u.strength)
        if ok and entry then placed = placed + 1 else failed = failed + 1 end
    end
    return placed, failed
end

return saves
