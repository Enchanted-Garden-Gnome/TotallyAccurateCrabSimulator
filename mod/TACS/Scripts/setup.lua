--[[
    Screen 2: building both armies on the island with the free camera.
    Unit bar along the bottom (category tabs, one tile per unit: its picture (pictures.lua) over its name, or
    the name alone while it has no picture), Red/Blue switch,
    Buff, Look and Strength menus on the left, counts + Start along the top, Leave, Settings and Rules (time
    limit, battle speed; saved in settings.txt) in the top-left corner, Swap sides right of Start (the two
    armies trade teams: every red unit becomes blue and every blue one red, where they stand), then SAVE (keeps
    the whole setup: saves.lua) and LOAD (the saved battles, savelist.lua; loading is main.lua's, through
    setup.onLoad).
    Left click on the island places the selected unit for the selected team with the selected buff and
    strength; right click removes the placed unit under the cursor. The Buff menu starts at None every time
    the screen opens. Strength and the Rules keep their last choice (saved in settings.txt) when the screen
    comes back after a battle (Edit armies); a new island starts them back at their defaults
    (setup.resetChoices). Laid out on a 1920x1080 reference; setup.layout gives positions in pixels.
--]]
local ui = require("ui")
local game = require("game")
local units = require("units")
local army = require("army")
local camera = require("camera")
local settingsui = require("settingsui")
local buffs = require("buffs")
local looks = require("looks")
local pictures = require("pictures")
local strength = require("strength")
local settings = require("settings")
local modifiers = require("modifiers")
local saves = require("saves")
local savelist = require("savelist")
local log = require("log")
local setup = {}

local TAB = { x = 20, y = 832, w = 160, h = 40, gap = 8 }
local UNIT = { x = 20, y = 880, w = 112, h = 96, gap = 6, columns = 16 }
local UNIT_PICTURE = 56 -- (56 + two 11-point lines of name fit the tile)
local RED = { x = 20, y = 420, w = 170, h = 70 }
local BLUE = { x = 20, y = 500, w = 170, h = 70 }
local START = { x = 1160, y = 24, w = 200, h = 56 }
local LEAVE = { x = 20, y = 24, w = 170, h = 56 }
local GEAR = { x = 200, y = 24, w = 190, h = 56 }
local RULES = { x = 400, y = 24, w = 150, h = 56 }
local SWAP = { x = 1392, y = 24, w = 190, h = 56 }
local SAVE = { x = 1592, y = 24, w = 140, h = 56 }
local LOAD = { x = 1742, y = 24, w = 158, h = 56 }
-- the open LOAD menu: a panel under the SAVE / LOAD buttons with the saved battles (savelist.lua)
local LOAD_PANEL = { x = 940, y = 92, w = 960, h = 640 }
local LOAD_LIST = { x = 960, y = 150, w = 920, h = 570 }
-- the open Rules menu: a panel under the top-left buttons with a row of time limits, a row of speeds and the
-- challenge modifiers' switches (6 columns of 3)
local RULES_PANEL = { x = 20, y = 92, w = 1210, h = 270 }
-- the Rules menu's rows: the time limits and speeds settings.lua allows, with their labels ("OFF", "2 MIN", "0.5X")
local RULE_TIMES, RULE_SPEEDS = {}, {}
for _, t in ipairs(settings.choices("timeLimit")) do RULE_TIMES[#RULE_TIMES + 1] = { t, t == 0 and "OFF" or string.format("%d MIN", t // 60) } end
for _, v in ipairs(settings.choices("battleSpeed")) do RULE_SPEEDS[#RULE_SPEEDS + 1] = { v, (string.format("%g", v)) .. "X" } end
local RULE_ITEM = { x = 176, w = 70, h = 40, gap = 4, timeY = 100, speedY = 152 }
local RULE_MOD = { x = 34, y = 236, w = 194, h = 38, gap = 4, rows = 3, labelY = 200 }
local BUFF = { x = 20, y = 600, w = 300, h = 50 }
local LOOK = { x = 20, y = 660, w = 300, h = 50 }
local STRENGTH = { x = 20, y = 720, w = 300, h = 50 }
-- the open Strength menu: island -10 / -1 / +1 / +10 in a row, then the three modifier switches
local STRENGTH_ITEMS = {
    minus10 = { x = 330, y = 560, w = 110, h = 40 }, minus1 = { x = 444, y = 560, w = 110, h = 40 },
    plus1 = { x = 558, y = 560, w = 110, h = 40 }, plus10 = { x = 672, y = 560, w = 110, h = 40 },
    nightmare = { x = 330, y = 604, w = 230, h = 40 }, ultraChaos = { x = 330, y = 648, w = 230, h = 40 },
    impossible = { x = 330, y = 692, w = 230, h = 40 },
}
local STEPS = { minus10 = -10, minus1 = -1, plus1 = 1, plus10 = 10 }
local SWITCHES = { { "nightmare", "NIGHTMARE" }, { "ultraChaos", "ULTRA CHAOS" }, { "impossible", "IMPOSSIBLE I" } }
local ITEM = { x = 330, y = 560, w = 230, h = 40, gap = 4, rows = 4, columns = 3 } -- an open menu's entries
local DIM_RED, DIM_BLUE = ui.hex("5a1f22"), ui.hex("1d2f57")

local function itemRect(i)
    local col, row = (i - 1) // ITEM.rows, (i - 1) % ITEM.rows
    return { x = ITEM.x + col * (ITEM.w + ITEM.gap), y = ITEM.y + row * (ITEM.h + ITEM.gap), w = ITEM.w, h = ITEM.h }
end

local function rects(category)
    local r = { tabs = {}, units = {}, red = RED, blue = BLUE, start = START, leave = LEAVE, gear = GEAR, swap = SWAP, save = SAVE, load = LOAD,
        buff = BUFF, look = LOOK, strength = STRENGTH, rules = RULES, buffItems = {}, lookItems = {}, strengthItems = STRENGTH_ITEMS,
        rulesItems = {} }
    for i, t in ipairs(RULE_TIMES) do
        r.rulesItems["time:" .. t[1]] = { x = RULE_ITEM.x + (i - 1) * (RULE_ITEM.w + RULE_ITEM.gap), y = RULE_ITEM.timeY, w = RULE_ITEM.w, h = RULE_ITEM.h }
    end
    for i, v in ipairs(RULE_SPEEDS) do
        r.rulesItems["speed:" .. v[1]] = { x = RULE_ITEM.x + (i - 1) * (RULE_ITEM.w + RULE_ITEM.gap), y = RULE_ITEM.speedY, w = RULE_ITEM.w, h = RULE_ITEM.h }
    end
    for i, m in ipairs(modifiers.list) do
        local col, row = (i - 1) // RULE_MOD.rows, (i - 1) % RULE_MOD.rows
        r.rulesItems["mod:" .. m.key] = { x = RULE_MOD.x + col * (RULE_MOD.w + RULE_MOD.gap), y = RULE_MOD.y + row * (RULE_MOD.h + RULE_MOD.gap),
            w = RULE_MOD.w, h = RULE_MOD.h }
    end
    for i, b in ipairs(buffs.list()) do r.buffItems[b.value] = itemRect(i) end
    for i, l in ipairs(looks.list()) do r.lookItems[l.index] = itemRect(i) end
    for i, c in ipairs(units.categories) do
        r.tabs[c] = { x = TAB.x + (i - 1) * (TAB.w + TAB.gap), y = TAB.y, w = TAB.w, h = TAB.h }
    end
    for i, u in ipairs(units.byCategory(category)) do
        local col, row = (i - 1) % UNIT.columns, (i - 1) // UNIT.columns
        r.units[u.id] = { x = UNIT.x + col * (UNIT.w + UNIT.gap), y = UNIT.y + row * (UNIT.h + UNIT.gap), w = UNIT.w, h = UNIT.h }
    end
    return r
end

-- Centre of every button in viewport pixels for a viewport of width x height showing this category's tab.
function setup.layout(width, height, category)
    local s = height / 1080
    local function centre(r) return { x = (r.x + r.w / 2) * s, y = (r.y + r.h / 2) * s } end
    local r = rects(category)
    local out = { tabs = {}, units = {}, red = centre(r.red), blue = centre(r.blue), start = centre(r.start), leave = centre(r.leave),
        gear = centre(r.gear), swap = centre(r.swap), save = centre(r.save), load = centre(r.load), buff = centre(r.buff), look = centre(r.look), strength = centre(r.strength), rules = centre(r.rules),
        buffItems = {}, lookItems = {}, strengthItems = {}, rulesItems = {} }
    for k, v in pairs(r.rulesItems) do out.rulesItems[k] = centre(v) end
    for k, v in pairs(r.strengthItems) do out.strengthItems[k] = centre(v) end
    for k, v in pairs(r.buffItems) do out.buffItems[k] = centre(v) end
    for k, v in pairs(r.lookItems) do out.lookItems[k] = centre(v) end
    local panel = settingsui.layout(width, height)
    out.turnBar, out.flyBar, out.settingsClose = panel.turnSpeed, panel.flySpeed, panel.close
    for k, v in pairs(r.tabs) do out.tabs[k] = centre(v) end
    for k, v in pairs(r.units) do out.units[k] = centre(v) end
    out.savesRows = {}
    for i, row in ipairs(savelist.rowRects(LOAD_LIST, savelist.ROWS)) do out.savesRows[i] = { load = centre(row.load), delete = centre(row.delete) } end
    local pager = savelist.pageRects(LOAD_LIST)
    out.savesPrev, out.savesNext = centre(pager.prev), centre(pager.next)
    return out
end

local screen -- { root, buttons, category, team, unit, buff, strength, menu ("buff" | "look" | "strength" | nil), counts }

-- The Strength menu's last choice, kept in settings.txt.
local function savedStrength()
    return strength.normalize({ island = settings.get("strengthIsland"), nightmare = settings.get("strengthNightmare") == 1,
        ultraChaos = settings.get("strengthUltraChaos") == 1, impossible = settings.get("strengthImpossible") == 1 })
end
local function saveStrength(s)
    settings.setMany({ strengthIsland = s.island, strengthNightmare = s.nightmare and 1 or 0,
        strengthUltraChaos = s.ultraChaos and 1 or 0, strengthImpossible = s.impossible and 1 or 0 })
end
-- "STRENGTH: ISLAND 14 · NIGHTMARE"; when that does not fit the button, the short form ("STRENGTH: I14 NM UC").
local LABEL_FITS = 31 -- characters that fit the button at its font size
local function strengthLabel(s)
    local long = "STRENGTH: " .. strength.name(s)
    if utf8.len(long) <= LABEL_FITS then return long end
    return "STRENGTH: " .. strength.tag(s)
end
local callbacks = {}

function setup.onStart(cb) callbacks.start = cb end
-- fn(file) is called when a saved battle's LOAD is clicked (main.lua loads it).
function setup.onLoad(cb) callbacks.load = cb end
function setup.onLeave(cb) callbacks.leave = cb end

local function refreshCounts()
    if screen then ui.set(screen.counts, string.format("RED  %d    ·    BLUE  %d", army.count("red"), army.count("blue"))) end
end

local function build()
    local keep = screen
    if keep and keep.root then ui.hide(keep.root) end
    local root = ui.root("Setup")
    local r = rects(keep.category)
    local buttons = {}
    local function add(b, rect)
        ui.place(root, b.frame, rect.x, rect.y, rect.w, rect.h)
        b.rect = rect
        buttons[#buttons + 1] = b
        return b
    end
    -- top bar
    ui.place(root, ui.box(root.tree, ui.PANEL), 560, 16, 820, 72)
    local counts = ui.label(root.tree, 26, ui.TEXT, "")
    ui.place(root, counts.frame, 600, 30, 540, 44)
    add(ui.button(root.tree, "START", ui.GO, ui.GO_HOVER, 24, "start"), START)
    add(ui.button(root.tree, "LEAVE", ui.BUTTON, ui.HOVER, 20, "leave"), LEAVE)
    add(ui.button(root.tree, "SETTINGS", ui.BUTTON, ui.HOVER, 20, "gear"), GEAR)
    add(ui.button(root.tree, "SWAP SIDES", ui.BUTTON, ui.HOVER, 20, "swap"), SWAP)
    add(ui.button(root.tree, "SAVE", ui.BUTTON, ui.HOVER, 20, "save"), SAVE)
    add(ui.button(root.tree, "LOAD", keep.menu == "load" and ui.HOVER or ui.BUTTON, ui.HOVER, 20, "menu:load"), LOAD)
    if keep.menu == "load" then
        ui.place(root, ui.box(root.tree, ui.PANEL), LOAD_PANEL.x, LOAD_PANEL.y, LOAD_PANEL.w, LOAD_PANEL.h)
        ui.place(root, ui.label(root.tree, 18, ui.DIM, "SAVED BATTLES").frame, LOAD_PANEL.x + 20, LOAD_PANEL.y + 14, 600, 30)
        keep.saveState = keep.saveState or { page = 1 }
        for _, b in ipairs(savelist.draw(root, LOAD_LIST, keep.saveState)) do buttons[#buttons + 1] = b end
    end
    add(ui.button(root.tree, "RULES", keep.menu == "rules" and ui.HOVER or ui.BUTTON, ui.HOVER, 20, "menu:rules"), RULES)
    -- team switch: the chosen team bright with a marker, the other dimmed
    local isRed = keep.team == "red"
    add(ui.button(root.tree, "RED", isRed and ui.RED or DIM_RED, ui.RED_HOVER, isRed and 28 or 22, "team:red"), RED)
    add(ui.button(root.tree, "BLUE", isRed and DIM_BLUE or ui.BLUE, ui.BLUE_HOVER, isRed and 22 or 28, "team:blue"), BLUE)
    local marker = ui.label(root.tree, 30, ui.TEXT, "▶")
    ui.place(root, marker.frame, 196, isRed and RED.y + 14 or BLUE.y + 14, 40, 44)
    local teamColor = isRed and ui.RED or ui.BLUE
    -- Buff and Look menus
    add(ui.button(root.tree, "BUFF: " .. buffs.name(keep.buff):upper(), keep.menu == "buff" and ui.HOVER or ui.BUTTON, ui.HOVER, 18, "menu:buff"), BUFF)
    add(ui.button(root.tree, "LOOK: " .. looks.name(keep.look):upper(), keep.menu == "look" and ui.HOVER or ui.BUTTON, ui.HOVER, 18, "menu:look"), LOOK)
    add(ui.button(root.tree, strengthLabel(keep.strength), keep.menu == "strength" and ui.HOVER or ui.BUTTON, ui.HOVER, 14, "menu:strength"), STRENGTH)
    if keep.menu == "buff" then
        for _, b in ipairs(buffs.list()) do
            local item = add(ui.button(root.tree, b.name:upper(), ui.CARD, ui.HOVER, 16, "buff:" .. b.value), r.buffItems[b.value])
            item.selected = b.value == keep.buff
            ui.paint(item)
        end
    elseif keep.menu == "strength" then
        for _, key in ipairs({ "minus10", "minus1", "plus1", "plus10" }) do
            local step = STEPS[key]
            add(ui.button(root.tree, (step > 0 and "+" or "") .. step, ui.CARD, ui.HOVER, 18, "str:" .. key), STRENGTH_ITEMS[key])
        end
        for _, sw in ipairs(SWITCHES) do
            local item = add(ui.button(root.tree, sw[2], ui.CARD, ui.HOVER, 16, "str:" .. sw[1]), STRENGTH_ITEMS[sw[1]])
            item.selected = keep.strength[sw[1]]
            ui.paint(item)
        end
    elseif keep.menu == "rules" then
        ui.place(root, ui.box(root.tree, ui.PANEL), RULES_PANEL.x, RULES_PANEL.y, RULES_PANEL.w, RULES_PANEL.h)
        ui.place(root, ui.label(root.tree, 18, ui.DIM, "TIME LIMIT").frame, RULES_PANEL.x + 14, RULE_ITEM.timeY + 8, 150, 30)
        ui.place(root, ui.label(root.tree, 18, ui.DIM, "SPEED").frame, RULES_PANEL.x + 14, RULE_ITEM.speedY + 8, 150, 30)
        local limit, speed = settings.get("timeLimit"), settings.get("battleSpeed")
        for _, t in ipairs(RULE_TIMES) do
            local item = add(ui.button(root.tree, t[2], ui.CARD, ui.HOVER, 15, "rule:time:" .. t[1]), r.rulesItems["time:" .. t[1]])
            item.selected = limit == t[1]
            ui.paint(item)
        end
        for _, v in ipairs(RULE_SPEEDS) do
            local item = add(ui.button(root.tree, v[2], ui.CARD, ui.HOVER, 15, "rule:speed:" .. v[1]), r.rulesItems["speed:" .. v[1]])
            item.selected = speed == v[1]
            ui.paint(item)
        end
        ui.place(root, ui.label(root.tree, 18, ui.DIM, "CHALLENGE MODIFIERS (BOTH ARMIES)").frame, RULES_PANEL.x + 14, RULE_MOD.labelY, 600, 30)
        for _, m in ipairs(modifiers.list) do
            local item = add(ui.button(root.tree, m.name, ui.CARD, ui.HOVER, 13, "mod:" .. m.key), r.rulesItems["mod:" .. m.key])
            item.selected = modifiers.isOn(m)
            ui.paint(item)
        end
    elseif keep.menu == "look" then
        for _, l in ipairs(looks.list()) do
            local item = add(ui.button(root.tree, l.name:upper(), ui.CARD, ui.HOVER, 16, "look:" .. l.index), r.lookItems[l.index])
            item.selected = l.index == keep.look
            ui.paint(item)
        end
    end
    -- unit bar
    ui.place(root, ui.box(root.tree, ui.PANEL), 0, 820, 1920, 260)
    ui.place(root, ui.label(root.tree, 16, ui.DIM,
        "Left click: place   ·   Right click: remove   ·   WASD / Q E: fly   ·   Shift: faster   ·   arrows or hold right mouse: turn", "text").frame,
        20, 784, 1400, 30)
    for _, c in ipairs(units.categories) do
        local tab = add(ui.button(root.tree, c:upper(), ui.BUTTON, ui.HOVER, 18, "tab:" .. c), r.tabs[c])
        tab.selected = c == keep.category
        ui.paint(tab)
    end
    for _, u in ipairs(units.byCategory(keep.category)) do
        -- the selected unit takes the team's colour
        local chosen = u.id == keep.unit
        add(ui.tile(root.tree, pictures.texture("units", u.id), u.name:upper(), chosen and teamColor or ui.CARD, chosen and teamColor or ui.HOVER,
            11, "unit:" .. u.id, UNIT_PICTURE, UNIT_PICTURE), r.units[u.id])
    end
    ui.show(root, 90)
    keep.root, keep.buttons, keep.counts = root, buttons, counts
    refreshCounts()
end

function setup.isOpen() return screen ~= nil and screen.root ~= nil and screen.root.widget:IsValid() and screen.root.widget:IsInViewport() end

-- Strength, time limit, battle speed and every challenge modifier back to their defaults (a new island).
function setup.resetChoices()
    local keys = { "strengthIsland", "strengthNightmare", "strengthUltraChaos", "strengthImpossible", "timeLimit", "battleSpeed" }
    for _, m in ipairs(modifiers.list) do keys[#keys + 1] = m.key end
    settings.reset(keys)
end

function setup.open()
    local first = units.byCategory("Easy")[1]
    screen = { category = "Easy", team = "red", unit = first and first.id, buff = 0, strength = savedStrength(), menu = nil, look = looks.current() }
    build()
end

function setup.close()
    settingsui.close()
    if screen and screen.root then ui.hide(screen.root) end
    screen = nil
end

-- Areas covered by the screen's own panels: clicks there never place units.
local PANELS = { { x = 560, y = 16, w = 820, h = 72 }, { x = 0, y = 820, w = 1920, h = 260 }, LEAVE, GEAR, RULES, SWAP, SAVE, LOAD, RED, BLUE, BUFF, LOOK, STRENGTH }
local MENU_AREA = { x = ITEM.x, y = ITEM.y, w = ITEM.columns * (ITEM.w + ITEM.gap), h = ITEM.rows * (ITEM.h + ITEM.gap) }
local function overPanel()
    local x, y = ui.mouse()
    if not x then return true end
    if settingsui.covers(x, y) then return true end
    if screen and screen.menu and ui.inside(MENU_AREA, x, y) then return true end
    if screen and screen.menu == "rules" and ui.inside(RULES_PANEL, x, y) then return true end
    if screen and screen.menu == "load" and ui.inside(LOAD_PANEL, x, y) then return true end
    for _, r in ipairs(PANELS) do if ui.inside(r, x, y) then return true end end
    return false
end

function setup.hover()
    if setup.isOpen() then ui.hit(screen.buttons) end
    settingsui.hover()
end

-- Left click: a button, or the island (place the selected unit for the selected team).
function setup.click()
    if not setup.isOpen() then log.info("click ignored: setup screen not shown") return end
    if settingsui.click() then return end
    local b = ui.hit(screen.buttons)
    if b and b.id == "save" then return setup.save() end
    -- the LOAD menu: its list's buttons
    if screen.menu == "load" and b then
        local action = savelist.click(b.id, screen.saveState)
        if action and action.load then
            screen.menu = nil
            build()
            if callbacks.load then callbacks.load(action.load) end
            return
        end
        if action and action.redraw then return build() end
    end
    -- an open menu: an entry picks, anything else just closes it
    if screen.menu then
        -- the Rules menu stays open while it is changed (each choice is saved at once)
        local key = b and b.id:match("^mod:(.+)$")
        if key then
            for _, m in ipairs(modifiers.list) do
                if m.key == key then
                    modifiers.set(m, not modifiers.isOn(m))
                    log.info("rules: %s %s", m.name, modifiers.isOn(m) and "on" or "off")
                end
            end
            return build()
        end
        local rule, value = nil, nil
        if b then rule, value = b.id:match("^rule:(%a+):([%d%.]+)$") end
        if rule then
            settings.set(rule == "time" and "timeLimit" or "battleSpeed", tonumber(value))
            log.info("rules: %s -> time limit %s s, speed %sx", b.id, tostring(settings.get("timeLimit")), tostring(settings.get("battleSpeed")))
            return build()
        end
        -- the Strength menu stays open while it is changed
        local change = b and b.id:match("^str:(.+)$")
        if change then
            local s = screen.strength
            if STEPS[change] then s.island = math.max(1, s.island + STEPS[change])
            else s[change] = not s[change] end
            screen.strength = strength.normalize(s)
            saveStrength(screen.strength)
            log.info("strength: %s", strength.name(screen.strength))
            return build()
        end
        local buff = b and b.id:match("^buff:(%d+)$")
        local index = b and b.id:match("^look:(%d+)$")
        if buff then screen.buff = tonumber(buff) end
        if index then
            screen.look = tonumber(index)
            looks.apply(screen.look)
            log.info("look: %s", looks.name(screen.look))
        end
        local toggled = b and b.id == "menu:" .. screen.menu
        screen.menu = nil
        if b and b.id:match("^menu:") and not toggled then screen.menu = b.id:match("^menu:(.+)$") end
        return build()
    end
    if b then
        local menu = b.id:match("^menu:(.+)$")
        if menu then screen.menu = menu return build() end
        if b.id == "gear" then if settingsui.isOpen() then settingsui.close() else settingsui.open() end return end
        if b.id == "start" then if callbacks.start then callbacks.start() end return end
        if b.id == "leave" then if callbacks.leave then callbacks.leave() end return end
        if b.id == "swap" then return setup.swapSides() end
        local team = b.id:match("^team:(.+)$")
        if team then screen.team = team return build() end
        local tab = b.id:match("^tab:(.+)$")
        if tab then
            screen.category = tab
            local first = units.byCategory(tab)[1]
            screen.unit = first and first.id
            return build()
        end
        local unit = b.id:match("^unit:(.+)$")
        if unit then screen.unit = unit return build() end
        return
    end
    if overPanel() then return end
    local at = camera.cursorHit()
    if not at or not screen.unit then return end
    local yaw = camera.rotation().Yaw + 180 -- units face the camera
    local placed, note = army.place(screen.team, screen.unit, at, yaw, screen.buff, screen.strength)
    if not placed then log.info("could not place %s: %s", tostring(screen.unit), tostring(note))
    else
        log.info("placed %s for %s (%s, %s)", screen.unit, screen.team, buffs.name(placed.buff), strength.tag(placed.strength))
        if note then game.notify(note) end
    end
    refreshCounts()
end

-- SAVE: the whole setup into a new save (saves.lua); nothing when no unit is placed.
function setup.save()
    if army.count("red") + army.count("blue") == 0 then
        game.notify("Place some units first")
        return nil
    end
    local d = saves.capture()
    local file, why = saves.write(d)
    if not file then
        log.info("could not save: %s", tostring(why))
        game.notify("Could not save the battle")
        return nil
    end
    log.info("saved %s: %s", file, saves.label(d))
    game.notify("Saved: " .. saves.label(d))
    if screen and screen.menu == "load" then build() end
    return file
end

-- The counts and the screen again, after units were placed from outside (a loaded save).
function setup.refresh()
    if not setup.isOpen() then return end
    screen.look = looks.current() -- (a save brings its own look)
    build()
end

-- The armies trade teams where they stand (a red unit becomes the same unit for blue, and back).
function setup.swapSides()
    local l = army.layout()
    army.clear()
    local failed = army.spawnLayout({ red = l.blue, blue = l.red })
    log.info("swapped sides: red %d, blue %d%s", army.count("red"), army.count("blue"), failed > 0 and (", " .. failed .. " not placed") or "")
    refreshCounts()
end

-- Esc while a menu or the Settings panel is open closes it; returns true if it did.
function setup.escape()
    if setup.isOpen() and settingsui.isOpen() then settingsui.close() return true end
    if setup.isOpen() and screen.menu then screen.menu = nil build() return true end
    return false
end

-- Right click: remove the placed unit under the cursor (its body, or nearest its feet).
function setup.rclick()
    if not setup.isOpen() or overPanel() then return end
    local origin, direction = camera.cursorRay()
    if origin and army.removeAt(origin, direction, camera.cursorHit()) then refreshCounts() end
end

return setup
