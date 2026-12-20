--[[
    The settings panel, opened from the setup screen: camera turn speed and fly speed as bars you click or
    drag along, saved at once (settings.lua) and applied to the camera. Laid out in 1920x1080 units.
--]]
local ui = require("ui")
local game = require("game")
local settings = require("settings")
local camera = require("camera")
local settingsui = {}

local PANEL = { x = 210, y = 96, w = 600, h = 320 }
local ROWS = {
    { key = "turnSpeed", title = "CAMERA TURN SPEED", y = 160, format = "%.2f", round = 0.05 },
    { key = "flySpeed", title = "CAMERA FLY SPEED", y = 260, format = "%.0f", round = 100 },
}
local BAR = { x = 240, w = 540, h = 26, below = 44 } -- bar starts `below` units under the row's title
local CLOSE = { x = 630, y = 350, w = 150, h = 50 }

local screen -- { root, buttons }
local dragging -- the row being dragged, while the left button is held

local function barRect(row) return { x = BAR.x, y = row.y + BAR.below, w = BAR.w, h = BAR.h } end

-- Positions in viewport pixels: each bar's centre line {x, y, w} and the Close button's centre.
function settingsui.layout(width, height)
    local s = height / 1080
    local out = { close = { x = (CLOSE.x + CLOSE.w / 2) * s, y = (CLOSE.y + CLOSE.h / 2) * s } }
    for _, row in ipairs(ROWS) do
        local r = barRect(row)
        out[row.key] = { x = r.x * s, y = (r.y + r.h / 2) * s, w = r.w * s }
    end
    return out
end

function settingsui.isOpen()
    return screen ~= nil and screen.root.widget:IsValid() and screen.root.widget:IsInViewport()
end

local function fraction(key)
    local lo, hi = settings.range(key)
    return (settings.get(key) - lo) / (hi - lo)
end

local function build()
    if screen then ui.hide(screen.root) end
    local root = ui.root("Settings")
    ui.place(root, ui.box(root.tree, ui.PANEL), PANEL.x, PANEL.y, PANEL.w, PANEL.h)
    ui.place(root, ui.label(root.tree, 26, ui.TEXT, "SETTINGS").frame, PANEL.x + 30, PANEL.y + 14, 400, 40)
    for _, row in ipairs(ROWS) do
        ui.place(root, ui.label(root.tree, 18, ui.DIM, row.title, "text").frame, BAR.x, row.y + 6, 400, 30)
        local value = ui.label(root.tree, 18, ui.TEXT, string.format(row.format, settings.get(row.key)), "text")
        ui.place(root, value.frame, BAR.x + BAR.w - 110, row.y + 6, 110, 30)
        local r = barRect(row)
        ui.place(root, ui.box(root.tree, ui.CARD), r.x, r.y, r.w, r.h)
        ui.place(root, ui.box(root.tree, ui.SELECTED), r.x, r.y, math.max(4, r.w * fraction(row.key)), r.h)
    end
    local close = ui.button(root.tree, "CLOSE", ui.BUTTON, ui.HOVER, 18, "close")
    ui.place(root, close.frame, CLOSE.x, CLOSE.y, CLOSE.w, CLOSE.h)
    close.rect = CLOSE
    ui.show(root, 99)
    screen = { root = root, buttons = { close } }
end

function settingsui.open() build() end

function settingsui.close()
    if screen then ui.hide(screen.root) end
    screen, dragging = nil, nil
end

-- The panel's area, so clicks on it never reach the island.
function settingsui.covers(x, y) return settingsui.isOpen() and ui.inside(PANEL, x, y) end

local function setFrom(row, x)
    local lo, hi = settings.range(row.key)
    local f = math.max(0, math.min(1, (x - BAR.x) / BAR.w))
    local v = math.floor((lo + f * (hi - lo)) / row.round + 0.5) * row.round
    if math.abs(v - settings.get(row.key)) < row.round / 2 then return end
    settings.set(row.key, v, true) -- (saved once the dragging settles)
    camera.setSpeeds(settings.get("turnSpeed"), settings.get("flySpeed"))
    build()
end

-- A left click while open: a bar sets its value (and starts a drag), Close closes. Returns true if handled.
function settingsui.click()
    if not settingsui.isOpen() then return false end
    local x, y = ui.mouse()
    if not x then return true end
    if ui.hit(screen.buttons) then settingsui.close() return true end
    for _, row in ipairs(ROWS) do
        local r = barRect(row)
        if ui.inside({ x = r.x - 10, y = r.y - 12, w = r.w + 20, h = r.h + 24 }, x, y) then
            dragging = row
            setFrom(row, x)
            return true
        end
    end
    return ui.inside(PANEL, x, y)
end

-- Called from the hover loop: follows a drag while the left button is held, repaints Close.
function settingsui.hover()
    if not settingsui.isOpen() then return end
    ui.hit(screen.buttons)
    if dragging then
        local pc = game.controller()
        if pc and pc:IsInputKeyDown({ KeyName = FName("LeftMouseButton") }) then
            local x = ui.mouse()
            if x then setFrom(dragging, x) end
        else
            dragging = nil
        end
    end
end

return settingsui
