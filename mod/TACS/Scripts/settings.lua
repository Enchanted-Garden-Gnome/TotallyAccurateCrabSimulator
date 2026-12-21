--[[
    The player's sandbox settings, saved in settings.txt next to these scripts (one key=value per line).
    A missing or unreadable file, or a bad line, gives the defaults; values are kept within their range,
    whole numbers stay whole, and settings with a fixed set of choices snap to the nearest one.
--]]
local log = require("log")
local settings = {}

local SPEC = {
    turnSpeed = { default = 0.6, min = 0.1, max = 2 },     -- degrees per unit of mouse movement
    flySpeed = { default = 3000, min = 1000, max = 8000 }, -- units per second
    -- the Strength menu's last choice (strength.lua): island number and the three modifier switches (0 / 1)
    strengthIsland = { default = 1, min = 1, max = 1e9, whole = true },
    strengthNightmare = { default = 0, min = 0, max = 1, whole = true },
    strengthUltraChaos = { default = 0, min = 0, max = 1, whole = true },
    strengthImpossible = { default = 0, min = 0, max = 1, whole = true },
    -- the Rules panel: time limit in seconds (0 = off) and battle speed
    timeLimit = { default = 0, choices = { 0, 60, 120, 180, 300, 600 } },
    battleSpeed = { default = 1, choices = { 0.25, 0.5, 1, 2, 4 } },
}
local FILE = require("game").scriptsDir .. "/settings.txt"

local values = {}
local raw = {} -- every key=number line of the file as read (for keys other modules define, see settings.define)

local function clamp(key, v)
    local s = SPEC[key]
    if v ~= v then return s.default end -- NaN
    if s.choices then
        local best = s.choices[1]
        for _, c in ipairs(s.choices) do if math.abs(c - v) < math.abs(best - v) then best = c end end
        return best
    end
    v = math.max(s.min, math.min(s.max, v))
    if s.whole then v = math.floor(v) end
    return v
end

local function load()
    for key, s in pairs(SPEC) do values[key] = s.default end
    local ok, err = pcall(function()
        local f = io.open(FILE, "r")
        if not f then return end
        for line in f:lines() do
            local key, value = line:match("^%s*([%w_]+)%s*=%s*([-%d%.]+)%s*$")
            local v = tonumber(value)
            if key and v then raw[key] = v end
            if key and SPEC[key] and v then values[key] = clamp(key, v) end
        end
        f:close()
    end)
    if not ok then log.info("settings: could not read %s (%s); using defaults", FILE, tostring(err)) end
end

local function save()
    local ok, err = pcall(function()
        local f = assert(io.open(FILE, "w"))
        local keys = {}
        for key in pairs(SPEC) do keys[#keys + 1] = key end
        table.sort(keys)
        for _, key in ipairs(keys) do f:write(string.format("%s=%s\n", key, tostring(values[key]))) end
        f:close()
    end)
    if not ok then log.info("settings: could not save (%s)", tostring(err)) end
end

function settings.get(key) return values[key] end

-- Another module's setting (e.g. one switch per challenge modifier): spec = { default, min, max[, whole] } or
-- { default, choices }. Its saved value, if any, is read from the file as loaded.
function settings.define(key, spec)
    if SPEC[key] then return end
    SPEC[key] = spec
    values[key] = raw[key] ~= nil and clamp(key, raw[key]) or spec.default
end
function settings.range(key) local s = SPEC[key] return s.min, s.max end
-- The values a choice setting can take, in order (e.g. the battle speeds); the one list the screens use.
function settings.choices(key) return SPEC[key] and SPEC[key].choices end

-- Sets a value and saves the file; soon = true saves it half a second later instead, once for a run of
-- changes (a slider being dragged).
local saving = false
function settings.set(key, value, soon)
    if not SPEC[key] or type(value) ~= "number" then return end
    values[key] = clamp(key, value)
    if not soon then return save() end
    if saving then return end
    saving = true
    ExecuteInGameThreadWithDelay(500, function()
        saving = false
        save()
    end)
end

-- Puts these keys back at their defaults and saves the file once.
function settings.reset(keys)
    for _, key in ipairs(keys) do
        if SPEC[key] then values[key] = SPEC[key].default end
    end
    save()
end

-- Sets several values ({ key = value }) and saves the file once.
function settings.setMany(list)
    for key, value in pairs(list) do
        if SPEC[key] and type(value) == "number" then values[key] = clamp(key, value) end
    end
    save()
end

load()
log.info("settings: %s (turn %s, fly %s)", FILE, tostring(values.turnSpeed), tostring(values.flySpeed))
return settings
