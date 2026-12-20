--[[
    Screen 3: the battle HUD.
      - Top: units left per team (with a bar), the battle time, and an End button.
      - Under it: Pause and the battle speeds (0.25x to 4x); Space and the keys 1-5 do the same.
      - Under that, one line: what the camera does ("FOLLOWING RED CRAB", "CINEMATIC CAMERA") or, with the free
        camera, how to watch (click a unit to follow it, C for the cinematic camera).
      - Top right: the kill feed, the last deaths (killer ▶ victim, in team colours), each for a few seconds.
    Buttons are hit-tested by mouse position (the free camera keeps the mouse; see ui.hit).
--]]
local ui = require("ui")
local game = require("game")
local units = require("units")
local hud = {}

local BAR = { x = 730, y = 34, w = 340, h = 18 }
local END = { x = 1400, y = 22, w = 150, h = 50 }
local SPEED_ROW = { x = 700, y = 90, h = 44, pause = 110, w = 76, gap = 6 }
local SPEED_PANEL = { x = 690, y = 84, w = 540, h = 56 }
local TOP_PANEL = { x = 500, y = 14, w = 1080, h = 66 }
local STATUS = { x = 560, y = 144, w = 800, h = 32 }
local FEED = { x = 1360, y = 100, rowH = 36, rows = 6, name = 230, arrow = 40, keep = 7 }
local HINT = "CLICK A UNIT: FOLLOW IT   ·   C: CINEMATIC CAMERA   ·   SPACE: PAUSE   ·   1-5: SPEED"
-- (while the cinematic camera runs the line names the shot: "CINEMATIC CAMERA · DUEL   (V: NEXT SHOT)")
local SPEEDS = require("settings").choices("battleSpeed")

local screen -- { root, red, blue, time, redBar, blueBar, buttons, handlers, status, feed = { rows, entries } }

function hud.isOpen() return screen ~= nil and screen.root.widget:IsValid() and screen.root.widget:IsInViewport() end

local realNow = game.realTime
local function speedLabel(v) return (v == 0.25 and "0.25" or v == 0.5 and "0.5" or tostring(math.floor(v))) .. "X" end

-- handlers = { onEnd(), onPause(), onSpeed(v), speed() -> current, paused() -> bool, status() -> text | nil }
function hud.open(handlers)
    hud.close()
    local root = ui.root("HUD")
    ui.place(root, ui.box(root.tree, ui.PANEL), TOP_PANEL.x, TOP_PANEL.y, TOP_PANEL.w, TOP_PANEL.h)
    local red = ui.label(root.tree, 30, ui.RED_HOVER, "RED 0")
    local blue = ui.label(root.tree, 30, ui.BLUE_HOVER, "0 BLUE")
    local time = ui.label(root.tree, 26, ui.TEXT, "0:00")
    ui.place(root, red.frame, 540, 22, 175, 50)
    ui.place(root, blue.frame, 1085, 22, 175, 50)
    ui.place(root, time.frame, 1280, 26, 100, 44)
    ui.place(root, ui.box(root.tree, ui.CARD), BAR.x, BAR.y, BAR.w, BAR.h)
    local redBar, blueBar = ui.box(root.tree, ui.RED), ui.box(root.tree, ui.BLUE)
    ui.place(root, redBar, BAR.x, BAR.y, BAR.w / 2, BAR.h)
    ui.place(root, blueBar, BAR.x + BAR.w / 2, BAR.y, BAR.w / 2, BAR.h)
    local buttons = {}
    local function add(b, rect)
        ui.place(root, b.frame, rect.x, rect.y, rect.w, rect.h)
        b.rect = rect
        buttons[#buttons + 1] = b
        return b
    end
    add(ui.button(root.tree, "END", ui.BUTTON, ui.HOVER, 22, "end"), END)
    -- pause and speeds
    ui.place(root, ui.box(root.tree, ui.PANEL), SPEED_PANEL.x, SPEED_PANEL.y, SPEED_PANEL.w, SPEED_PANEL.h)
    add(ui.button(root.tree, "PAUSE", ui.BUTTON, ui.HOVER, 18, "pause"), { x = SPEED_ROW.x, y = SPEED_ROW.y, w = SPEED_ROW.pause, h = SPEED_ROW.h })
    for i, v in ipairs(SPEEDS) do
        local x = SPEED_ROW.x + SPEED_ROW.pause + SPEED_ROW.gap + (i - 1) * (SPEED_ROW.w + SPEED_ROW.gap)
        add(ui.button(root.tree, speedLabel(v), ui.BUTTON, ui.HOVER, 18, "speed:" .. v), { x = x, y = SPEED_ROW.y, w = SPEED_ROW.w, h = SPEED_ROW.h })
    end
    local status = ui.label(root.tree, 18, ui.DIM, HINT, "text")
    status.text:SetJustification(1) -- centre
    ui.place(root, status.frame, STATUS.x, STATUS.y, STATUS.w, STATUS.h)
    -- kill feed rows (filled from the newest down)
    local rows = {}
    for i = 1, FEED.rows do
        local y = FEED.y + (i - 1) * FEED.rowH
        local back = ui.box(root.tree, ui.hex("12151c", 0.75))
        ui.place(root, back, FEED.x, y, FEED.name * 2 + FEED.arrow + 20, FEED.rowH - 4)
        local killer = ui.label(root.tree, 18, ui.TEXT, "", "text")
        killer.text:SetJustification(2) -- right
        local arrow = ui.label(root.tree, 16, ui.DIM, "") -- (the title font: the text font has no ▶)
        arrow.text:SetJustification(1)
        local victim = ui.label(root.tree, 18, ui.TEXT, "", "text")
        ui.place(root, killer.frame, FEED.x + 6, y + 3, FEED.name, FEED.rowH - 8)
        ui.place(root, arrow.frame, FEED.x + 6 + FEED.name, y + 4, FEED.arrow, FEED.rowH - 8)
        ui.place(root, victim.frame, FEED.x + 10 + FEED.name + FEED.arrow, y + 3, FEED.name, FEED.rowH - 8)
        back:SetVisibility(1)
        rows[i] = { back = back, killer = killer, arrow = arrow, victim = victim }
    end
    ui.show(root, 90)
    screen = { root = root, red = red, blue = blue, time = time, redBar = redBar, blueBar = blueBar, buttons = buttons,
        handlers = handlers or {}, status = status, feed = { rows = rows, entries = {} } }
    hud.refresh()
end

local function teamColor(team) return team == "red" and ui.RED_HOVER or ui.BLUE_HOVER end
local function unitName(id)
    local u = units.find(id)
    return (u and u.name or id):upper()
end

local function paintFeed()
    local f = screen.feed
    for i, row in ipairs(f.rows) do
        local e = f.entries[i]
        if e then
            row.back:SetVisibility(4)
            if e.killer then
                ui.set(row.killer, unitName(e.killer.id), teamColor(e.killer.team))
            else
                ui.set(row.killer, e.how == "fell off" and "FELL OFF" or "DIED", ui.DIM)
            end
            ui.set(row.arrow, "▶")
            ui.set(row.victim, unitName(e.id), teamColor(e.team))
        else
            row.back:SetVisibility(1)
            ui.set(row.killer, "") ui.set(row.arrow, "") ui.set(row.victim, "")
        end
    end
end

-- A death for the kill feed: { team, id, how, killer = { team, id } | nil } (see battle.onKill).
function hud.kill(death)
    if not hud.isOpen() then return end
    local e = { team = death.team, id = death.id, how = death.how, killer = death.killer, shown = 0 }
    table.insert(screen.feed.entries, 1, e)
    while #screen.feed.entries > FEED.rows do table.remove(screen.feed.entries) end
    paintFeed()
end


-- The pause and speed buttons and the camera line, from the handlers' current state.
function hud.refresh()
    if not hud.isOpen() then return end
    local h = screen.handlers
    local paused = h.paused and h.paused()
    local speed = h.speed and h.speed()
    for _, b in ipairs(screen.buttons) do
        if b.id == "pause" then
            b.selected = paused
            ui.set(b.label, paused and "PAUSED" or "PAUSE")
            ui.paint(b)
        else
            local v = tonumber(b.id:match("^speed:(.+)$") or "")
            if v then b.selected = not paused and speed == v ui.paint(b) end
        end
    end
    local status = h.status and h.status()
    ui.set(screen.status, status or HINT, status and ui.TEXT or ui.DIM)
end

-- counts = { red, blue } units left; seconds since the start. Also ages the kill feed (real time, not while paused).
function hud.update(counts, seconds)
    if not hud.isOpen() then return end
    ui.set(screen.red, "RED " .. counts.red)
    ui.set(screen.blue, counts.blue .. " BLUE")
    ui.set(screen.time, string.format("%d:%02d", math.floor(seconds / 60), math.floor(seconds % 60)))
    local total = counts.red + counts.blue
    local share = total > 0 and counts.red / total or 0.5
    pcall(function()
        local d = screen.redBar.Slot.LayoutData
        d.Offsets.Right = BAR.w * share
        screen.redBar.Slot:SetLayout(d)
        d = screen.blueBar.Slot.LayoutData
        d.Offsets.Left, d.Offsets.Right = BAR.x + BAR.w * share, BAR.w * (1 - share)
        screen.blueBar.Slot:SetLayout(d)
    end)
    local t = realNow()
    local dt = screen.lastUpdate and t - screen.lastUpdate or 0
    screen.lastUpdate = t
    local h = screen.handlers
    if not (h.paused and h.paused()) then
        local f, changed = screen.feed, false
        for i = #f.entries, 1, -1 do
            f.entries[i].shown = f.entries[i].shown + dt
            if f.entries[i].shown > FEED.keep then table.remove(f.entries, i) changed = true end
        end
        if changed then paintFeed() end
    end
    hud.refresh()
end

function hud.hover() if hud.isOpen() then ui.hit(screen.buttons) end end

-- Is (x, y) (layout units) on one of the HUD's panels? Clicks there do not pick units.
function hud.covers(x, y)
    if not hud.isOpen() or not x then return false end
    return ui.inside(TOP_PANEL, x, y) or ui.inside(SPEED_PANEL, x, y)
end

-- A left click: a HUD button (returns true), or nothing of the HUD's (false).
function hud.click()
    if not hud.isOpen() then return false end
    local b = ui.hit(screen.buttons)
    local h = screen.handlers
    if not b then return hud.covers(ui.mouse()) end
    if b.id == "end" and h.onEnd then h.onEnd()
    elseif b.id == "pause" and h.onPause then h.onPause()
    else
        local v = tonumber(b.id:match("^speed:(.+)$") or "")
        if v and h.onSpeed then h.onSpeed(v) end
    end
    hud.refresh()
    return true
end

-- Centre of every HUD button in viewport pixels for a viewport this high (for windowed tests).
function hud.layout(height)
    local s = height / 1080
    local out = {}
    if not screen then return out end
    for _, b in ipairs(screen.buttons) do out[b.id] = { x = (b.rect.x + b.rect.w / 2) * s, y = (b.rect.y + b.rect.h / 2) * s } end
    return out
end

function hud.close()
    if screen then ui.hide(screen.root) end
    screen = nil
end

return hud
