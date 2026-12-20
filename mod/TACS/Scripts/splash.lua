--[[
    The end of a battle: the game's own slow-motion ramp (ACrabPC:ClientStartSlomoRamp, the one it plays when
    an island is cleared: about 0.1x for half a second, back to normal by 1.2 s) under a "RED WINS" /
    "BLUE WINS" / "NO WINNER" title at the top middle of the screen for about 3 s. The title pops in (it
    shrinks from large with a little overshoot, its underline grows) and fades out; then it hands over (the
    results). splash.stop() ends it at once without handing over, and puts time back to normal speed.
--]]
local ui = require("ui")
local game = require("game")
local log = require("log")
local splash = {}

local SHOW_MS = 3000
local TITLE = { y = 104, h = 120, size = 84 } -- the title's text box, full width, centred
local LINE = { w = 360, h = 6 }               -- the underline below it
local POP_S, FADE_IN_S, FADE_OUT_S = 0.4, 0.12, 0.3
local FROM_SCALE = 2.0

local screen
local serial = 0

local statics = game.statics
local function realNow()
    local pc = game.controller()
    return pc and statics():GetRealTimeSeconds(pc) or 0
end
local function normalSpeed()
    local pc = game.controller()
    if pc then statics():SetGlobalTimeDilation(pc, 1) end
end


-- Where the title is and how large it is drawn right now (for tests).
function splash.probe()
    return { top = TITLE.y, height = TITLE.h, scale = screen and screen.scale or 1 }
end

local function hide()
    if screen then ui.hide(screen.root) end
    screen = nil
end

-- 0 -> 1 with a small overshoot past 1 before settling (an "ease out back" curve).
local function easeOutBack(p)
    local c1 = 1.70158
    local c3 = c1 + 1
    return 1 + c3 * (p - 1) ^ 3 + c1 * (p - 1) ^ 2
end

-- One frame of the pop-in / fade-out, by real time (the battle's slow motion does not slow it down).
local function animate(s)
    local t = realNow() - s.start
    local e = easeOutBack(math.min(t / POP_S, 1))
    s.scale = FROM_SCALE + (1 - FROM_SCALE) * e
    local opacity = math.min(t / FADE_IN_S, 1)
    local left = SHOW_MS / 1000 - t
    if left < FADE_OUT_S then opacity = math.max(left / FADE_OUT_S, 0) end
    pcall(function()
        s.label.frame:SetRenderScale({ X = s.scale, Y = s.scale })
        s.label.frame:SetRenderOpacity(opacity)
        s.line:SetRenderScale({ X = math.max(e, 0), Y = 1 })
        s.line:SetRenderOpacity(opacity)
    end)
end

local function loop(s)
    if screen ~= s then return end
    animate(s)
    ExecuteInGameThreadWithDelay(1, log.guarded("splash", function() loop(s) end))
end

-- winner: "red", "blue" or nil (no winner). done() is called after the splash, unless it is stopped.
function splash.show(winner, done)
    hide()
    serial = serial + 1
    local id = serial
    local root = ui.root("Splash")
    local color = winner == "red" and ui.RED_HOVER or winner == "blue" and ui.BLUE_HOVER or ui.TEXT
    local text = winner and (winner:upper() .. " WINS") or "NO WINNER"
    local label = ui.label(root.tree, TITLE.size, color, text)
    ui.place(root, label.frame, 0, TITLE.y, 1920, TITLE.h)
    label.text:SetJustification(1) -- centre
    pcall(function()
        label.text:SetShadowOffset({ X = 3, Y = 3 })
        label.text:SetShadowColorAndOpacity({ R = 0, G = 0, B = 0, A = 0.75 })
    end)
    local line = ui.box(root.tree, color)
    ui.place(root, line, (1920 - LINE.w) / 2, TITLE.y + TITLE.h, LINE.w, LINE.h)
    screen = { root = root, label = label, line = line, start = realNow(), scale = FROM_SCALE }
    animate(screen)
    ui.show(root, 98)
    loop(screen)
    local pc = game.controller()
    if pc then
        local ok, err = pcall(function() pc:ClientStartSlomoRamp() end)
        if not ok then log.info("slow motion could not start: %s", tostring(err)) end
    end
    ExecuteInGameThreadWithDelay(SHOW_MS, log.guarded("splash", function()
        if id ~= serial then return end
        hide()
        normalSpeed()
        if done then done() end
    end))
end

-- Ends the splash at once (no hand-over), with time back to normal speed.
function splash.stop()
    serial = serial + 1
    hide()
    normalSpeed()
    -- the game's ramp keeps setting the speed each frame for up to ~1.2 s: hold normal speed until it is over
    local pc = game.controller()
    if not pc then return end
    local untilT = statics():GetRealTimeSeconds(pc) + 1.3
    local function hold()
        local p = game.controller()
        if not p then return end
        normalSpeed()
        if statics():GetRealTimeSeconds(p) < untilT then ExecuteInGameThreadWithDelay(1, log.guarded("splash", hold)) end
    end
    hold()
end

return splash
