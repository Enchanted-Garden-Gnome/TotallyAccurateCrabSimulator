--[[
    The progress screen while pictures are taken (pictures.lua), in two styles:
      "cover" - the unit pictures on arrival: the whole screen covered, a title and a progress bar in the
                middle (the statues being photographed are not something to watch);
      "bar"   - MAKE ALL PICTURES: nothing covers the game (the player watches every island arrive), only a
                panel at the top with the text, a progress bar and, given opts.onStop, a STOP button.
--]]
local ui = require("ui")
local game = require("game")
local photos = {}

local COVER_BAR = { x = 560, y = 560, w = 800, h = 16 }
local TOP = { x = 560, y = 16, w = 800, h = 96 }
local TOP_BAR = { x = 580, y = 82, w = 760, h = 14 }
local STOP = { x = 1220, y = 36, w = 120, h = 40 }

local screen -- { root, style, text, fraction, onStop, stop }

local function build()
    if screen.root then ui.hide(screen.root) end
    local root = ui.root("Photos")
    local bar
    if screen.style == "cover" then
        ui.place(root, ui.box(root.tree, ui.PANEL), 0, 0, 1920, 1080)
        local title = ui.label(root.tree, 40, ui.TEXT, screen.text)
        pcall(function() title.text:SetJustification(1) end) -- centred
        ui.place(root, title.frame, 0, 470, 1920, 60)
        screen.label = title
        bar = COVER_BAR
    else
        ui.place(root, ui.box(root.tree, ui.PANEL), TOP.x, TOP.y, TOP.w, TOP.h)
        local title = ui.label(root.tree, 22, ui.TEXT, screen.text)
        ui.place(root, title.frame, TOP.x + 20, TOP.y + 14, 620, 40)
        screen.label = title
        bar = TOP_BAR
        if screen.onStop then
            local stop = ui.button(root.tree, "STOP", ui.BUTTON, ui.HOVER, 18, "stop")
            ui.place(root, stop.frame, STOP.x, STOP.y, STOP.w, STOP.h)
            stop.rect = STOP
            screen.stop = stop
        end
    end
    ui.place(root, ui.box(root.tree, ui.CARD), bar.x, bar.y, bar.w, bar.h)
    screen.fill = ui.place(root, ui.box(root.tree, ui.GO), bar.x, bar.y, 0, bar.h)
    screen.bar = bar
    ui.show(root, 200)
    if screen.onStop then game.mouseTo(root.widget) end
    screen.root = root
end

-- The progress bar's green part, as wide as the fraction done.
local function setFill()
    local w = math.floor(screen.bar.w * math.max(0, math.min(1, screen.fraction or 0)) + 0.5)
    screen.fill.Slot:SetSize({ X = w, Y = screen.bar.h })
end

-- opts: { style = "cover" | "bar", onStop = function or nil }
function photos.show(text, opts)
    photos.hide()
    opts = opts or {}
    screen = { style = opts.style or "cover", text = text, fraction = 0, onStop = opts.onStop }
    build()
    pcall(setFill)
end

function photos.set(text, fraction)
    if not screen then return end
    screen.text, screen.fraction = text or screen.text, fraction or screen.fraction
    -- (in place; if the screen is gone or cannot be changed, built again)
    local ok = pcall(function()
        ui.set(screen.label, screen.text)
        setFill()
    end)
    if not ok then
        build()
        pcall(setFill)
    end
end

function photos.hide()
    if screen and screen.root then
        ui.hide(screen.root)
        if screen.onStop then game.mouseTo(nil) end
    end
    screen = nil
end


function photos.hover()
    if screen and screen.stop then ui.hit({ screen.stop }) end
end

-- Centre of the STOP button in viewport pixels for a viewport of width x height (for tests).
function photos.layout(width, height)
    local s = height / 1080
    return { stop = { x = (STOP.x + STOP.w / 2) * s, y = (STOP.y + STOP.h / 2) * s } }
end

-- Esc: the same as STOP. Returns true if there was a STOP to press.
function photos.stop()
    if not (screen and screen.onStop) then return false end
    screen.onStop()
    return true
end

-- A left click: STOP calls onStop. Returns true if the click was the STOP button's.
function photos.click()
    if not (screen and screen.stop and screen.onStop) then return false end
    if ui.hit({ screen.stop }) then
        screen.onStop()
        return true
    end
    return false
end

return photos
