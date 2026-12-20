--[[
    A small loading animation for the white screen of the island transition, so a long island swap does not
    look like a frozen game: a row of dots rising and falling in a wave, over a line saying where the crab
    is going. Drawn in dark colours (it sits on white), above everything else.
--]]
local ui = require("ui")
local game = require("game")
local log = require("log")
local loading = {}

local DOTS, DOT, GAP = 5, 22, 18
local ROW_Y = 880
local TEXT_Y = 924
local RISE = 22      -- how high a dot rises (layout units)
local SPEED = 6      -- wave speed (radians a second)
local STAGGER = 0.7  -- wave offset between neighbouring dots
local INK = ui.hex("2b3245")

local screen
local statics = game.statics
local function realNow()
    local pc = game.controller()
    return pc and statics():GetRealTimeSeconds(pc) or 0
end

local function animate(s)
    local t = realNow() - s.start
    for i, dot in ipairs(s.dots) do
        local wave = math.max(0, math.sin(t * SPEED - (i - 1) * STAGGER))
        dot.y = -RISE * wave
        pcall(function()
            dot.widget:SetRenderTranslation({ X = 0, Y = dot.y })
            dot.widget:SetRenderOpacity(0.35 + 0.65 * wave)
        end)
    end
end

local function loop(s)
    if screen ~= s then return end
    animate(s)
    ExecuteInGameThreadWithDelay(1, log.guarded("loading", function() loop(s) end))
end

-- Shows the animation with a line of text (e.g. "TRAVELING TO VOLCANIC ARENA B"); replaces one on screen.
function loading.show(text)
    loading.hide()
    local root = ui.root("Loading")
    local s = { root = root, dots = {}, start = realNow() }
    local width = DOTS * DOT + (DOTS - 1) * GAP
    for i = 1, DOTS do
        local box = ui.box(root.tree, INK)
        ui.place(root, box, (1920 - width) / 2 + (i - 1) * (DOT + GAP), ROW_Y, DOT, DOT)
        s.dots[i] = { widget = box, y = 0 }
    end
    local label = ui.label(root.tree, 26, INK, text or "")
    ui.place(root, label.frame, 0, TEXT_Y, 1920, 44)
    label.text:SetJustification(1) -- centre
    screen = s
    animate(s)
    ui.show(root, 500)
    loop(s)
end

function loading.hide()
    if screen then ui.hide(screen.root) end
    screen = nil
end

-- The first dot's current height offset (for tests: it changes while the animation runs).
function loading.probe() return screen and screen.dots[1].y or 0 end

return loading
