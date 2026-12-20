--[[
    SandboxTest - test mod used by tools/sandboxtest/sandboxtest.sh; never installed for play.

    It runs one scenario from scenarios/<name>.lua (the name is in scenario.txt next to this file). A
    scenario returns function(T). UE4SS gives every Lua mod its own Lua state, so modules loaded with
    T.require are this mod's own copies of the sandbox's code (from the installed ue4ss/Mods/TACS/Scripts);
    to test the installed mod itself, use real input (T.press) and look at the game from outside.

    Lines it prints (the runner reacts to them): PASS <what>, FAIL <what>, PRESS <command>, SHOT <name>,
    BURST <name> <seconds> (about 10 screenshots a second), DONE.
--]]
local here = (debug.getinfo(1, "S").source or ""):gsub("^@", ""):gsub("\\", "/"):match("^(.*)/")
local mods = here:match("^(.*)/SandboxTest/Scripts$")
package.path = here .. "/?.lua;" .. mods .. "/TACS/Scripts/?.lua;" .. package.path

local T = {}
local finished = false

-- Is the game running headless (no rendering: level sequences, for one, do not advance)?
local headless = false
do
    local f = io.open(here .. "/mode.txt", "r")
    if f then headless = (f:read("l") or ""):find("headless", 1, true) ~= nil f:close() end
end
function T.headless() return headless end

-- The island the tests play on: a grounded one (Tropical_Arena_E: open grass at sea level, nothing to fall
-- off), or whichever TEST_ISLAND names (TEST_ISLAND=Tropical_Arena_C for a pass on a floating island).
T.island = os.getenv("TEST_ISLAND") or "Tropical_Arena_E"
T.biome = T.island:match("^(%a+)_") or "Tropical"

function T.log(fmt, ...) print("[TACSTest] " .. string.format(fmt, ...) .. "\n") end
function T.check(ok, what) T.log("%s %s", ok and "PASS" or "FAIL", what) return ok end
function T.press(command) T.log("PRESS %s", command) end       -- e.g. "F8", "CLICK", "MOVE 640 360", "HOLD W 1000"
function T.shot(name) T.log("SHOT %s", name) end
function T.burst(name, seconds) T.log("BURST %s %s", name, tostring(seconds or 3)) end -- ~10 pictures a second
function T.require(name) return require(name) end

-- Input and geometry helpers shared by the scenarios.
-- The game's viewport size in pixels (what press_key.ps1's MOVE coordinates are in).
function T.viewport()
    local v = StaticFindObject("/Script/UMG.Default__WidgetLayoutLibrary"):GetViewportSize(require("game").controller())
    return v.X, v.Y
end
function T.moveTo(x, y) T.press(string.format("MOVE %d %d", math.floor(x), math.floor(y))) end
-- p = { x, y } in viewport pixels, as the screens' layout() functions give them.
function T.click(p) T.moveTo(p.x, p.y) T.press("CLICK") end
function T.dist(a, b) return math.sqrt((a.X - b.X) ^ 2 + (a.Y - b.Y) ^ 2 + (a.Z - b.Z) ^ 2) end
function T.done()
    if finished then return end
    finished = true
    T.log("DONE")
end

-- Runs fn on the game thread after ms; a script error fails the scenario and ends it.
function T.later(ms, fn)
    ExecuteInGameThreadWithDelay(ms, function()
        if finished then return end
        local ok, err = pcall(fn)
        if not ok then T.log("FAIL script error: %s", tostring(err)) T.done() end
    end)
end

-- Runs the steps one after another, 1.8 s apart (time for key presses and screenshots). The scenario ends
-- itself with T.done() (its last step may still be waiting for something).
function T.run(steps, i)
    i = i or 1
    if not steps[i] then return end
    T.later(1800, function() steps[i]() T.run(steps, i + 1) end)
end

-- Sends a key press (the runner takes about a second), then waits until cond holds (max timeoutMs) and
-- records `what` as PASS, or FAIL on timeout; then calls next_.
function T.pressUntil(command, what, cond, timeoutMs, next_)
    T.press(command)
    local waited = 0
    local function poll()
        local ok, yes = pcall(cond)
        if ok and yes then T.check(true, what) return next_() end
        waited = waited + 250
        if waited >= timeoutMs then T.check(false, what) return next_() end
        T.later(250, poll)
    end
    T.later(250, poll)
end

-- Polls cond every 250 ms; calls then() when it is true, or fails with what after timeoutMs.
function T.waitFor(what, cond, timeoutMs, then_)
    local waited = 0
    local function poll()
        local ok, yes = pcall(cond)
        if ok and yes then return then_() end
        waited = waited + 250
        if waited >= timeoutMs then T.check(false, what .. " (timed out)") return T.done() end
        T.later(250, poll)
    end
    T.later(250, poll)
end

local function readScenario()
    local f = io.open(here .. "/scenario.txt", "r")
    local name = f and f:read("*l")
    if f then f:close() end
    return name
end

local started = false
RegisterHook("/Script/Engine.PlayerController:ClientRestart", function()
    if started then return end
    started = true
    local name = readScenario()
    if not name then T.log("FAIL no scenario.txt") return T.done() end
    T.log("scenario %s", name)
    T.later(3000, function()
        local scenario = dofile(here .. "/scenarios/" .. name .. ".lua")
        scenario(T)
    end)
end)
