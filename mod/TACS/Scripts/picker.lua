--[[
    Screen 1: the island picker that F8 opens in the lobby. Biome tabs, one tile per island map (its picture,
    pictures.lua, over its name; the name alone while it has none), Random, MAKE ALL PICTURES (while any island
    has no picture: main.lua visits them all, onMakeAll),
    and Close; a SAVED tab lists the saved battles (savelist.lua). Choosing a map calls onPick(short), LOAD on a
    saved battle onLoad(file). Laid out on a 1920x1080 reference (see ui.lua);
    picker.layout gives the same positions in real pixels for tests.
--]]
local ui = require("ui")
local game = require("game")
local islands = require("islands")
local savelist = require("savelist")
local pictures = require("pictures")
local picker = {}

local PANEL = { x = 360, y = 140, w = 1200, h = 840 }
local TAB = { x = 400, y = 240, w = 178, h = 56, gap = 12 }
local TABS = { "Tropical", "Arctic", "Desert", "Volcanic", "Special", "SAVED" } -- (the biomes, then the saved battles)
local SAVED_LIST = { x = 400, y = 320, w = 1120, h = 520 }
local MAP = { x = 400, y = 332, w = 172, h = 150, gap = 12, columns = 6 }
local MAP_PICTURE = { w = 160, h = 90 }
local RANDOM = { x = 400, y = 856, w = 300, h = 56 }
local CLOSE = { x = 1400, y = 166, w = 120, h = 50 }
local MAKE_ALL = { x = 1180, y = 856, w = 340, h = 56 }

-- How many islands still have no picture.
local function missingPictures()
    local n = 0
    for _, island in ipairs(islands.all) do if not pictures.has("islands", island.short) then n = n + 1 end end
    return n
end

-- Rectangles of every button for this biome tab, in reference units.
local function rects(biome)
    local r = { tabs = {}, maps = {}, random = RANDOM, close = CLOSE }
    for i, b in ipairs(TABS) do
        r.tabs[b] = { x = TAB.x + (i - 1) * (TAB.w + TAB.gap), y = TAB.y, w = TAB.w, h = TAB.h }
    end
    for i, island in ipairs(islands.byBiome(biome)) do
        local col, row = (i - 1) % MAP.columns, (i - 1) // MAP.columns
        r.maps[island.short] = { x = MAP.x + col * (MAP.w + MAP.gap), y = MAP.y + row * (MAP.h + MAP.gap), w = MAP.w, h = MAP.h }
    end
    return r
end

-- Centre of every button in viewport pixels, for a viewport of width x height showing this biome's tab.
function picker.layout(width, height, biome)
    local s = height / 1080
    local function centre(r) return { x = (r.x + r.w / 2) * s, y = (r.y + r.h / 2) * s } end
    local r = rects(biome)
    local out = { tabs = {}, maps = {}, random = centre(r.random), close = centre(r.close),
        makeAll = missingPictures() > 0 and centre(MAKE_ALL) or nil }
    for k, v in pairs(r.tabs) do out.tabs[k] = centre(v) end
    for k, v in pairs(r.maps) do out.maps[k] = centre(v) end
    out.savesRows = {}
    for i, row in ipairs(savelist.rowRects(SAVED_LIST, savelist.ROWS)) do out.savesRows[i] = { load = centre(row.load), delete = centre(row.delete) } end
    local pager = savelist.pageRects(SAVED_LIST)
    out.savesPrev, out.savesNext = centre(pager.prev), centre(pager.next)
    return out
end

local screen -- { root, buttons, biome, onPick, onLoad, saveState }

local function build(biome)
    if screen then ui.hide(screen.root) end
    local root = ui.root("Picker")
    local r = rects(biome)
    local buttons = {}
    ui.place(root, ui.box(root.tree, ui.PANEL), PANEL.x, PANEL.y, PANEL.w, PANEL.h)
    ui.place(root, ui.label(root.tree, 40, ui.TEXT, "CHOOSE AN ISLAND").frame, 400, 160, 900, 60)
    local close = ui.button(root.tree, "CLOSE", ui.BUTTON, ui.HOVER, 18, "close")
    ui.place(root, close.frame, CLOSE.x, CLOSE.y, CLOSE.w, CLOSE.h)
    buttons[#buttons + 1] = close
    for _, b in ipairs(TABS) do
        local tab = ui.button(root.tree, b:upper(), ui.BUTTON, ui.HOVER, 20, "tab:" .. b)
        tab.selected = b == biome
        ui.paint(tab)
        local t = r.tabs[b]
        ui.place(root, tab.frame, t.x, t.y, t.w, t.h)
        buttons[#buttons + 1] = tab
    end
    local saveState = screen and screen.saveState or { page = 1 }
    if biome == "SAVED" then
        for _, b in ipairs(savelist.draw(root, SAVED_LIST, saveState)) do buttons[#buttons + 1] = b end
    else
        for _, island in ipairs(islands.byBiome(biome)) do
            local m = r.maps[island.short]
            local texture = pictures.texture("islands", island.short)
            local b = texture and ui.tile(root.tree, texture, island.name:upper(), ui.CARD, ui.HOVER, 16, "map:" .. island.short, MAP_PICTURE.w, MAP_PICTURE.h)
                or ui.button(root.tree, island.name:upper(), ui.CARD, ui.HOVER, 18, "map:" .. island.short)
            ui.place(root, b.frame, m.x, m.y, m.w, m.h)
            buttons[#buttons + 1] = b
        end
        local random = ui.button(root.tree, "RANDOM ISLAND", ui.GO, ui.GO_HOVER, 20, "random")
        ui.place(root, random.frame, RANDOM.x, RANDOM.y, RANDOM.w, RANDOM.h)
        buttons[#buttons + 1] = random
        local left = missingPictures()
        if left > 0 then
            local all = ui.button(root.tree, string.format("MAKE ALL PICTURES (%d LEFT)", left), ui.BUTTON, ui.HOVER, 16, "makeall")
            ui.place(root, all.frame, MAKE_ALL.x, MAKE_ALL.y, MAKE_ALL.w, MAKE_ALL.h)
            buttons[#buttons + 1] = all
        end
    end
    if biome ~= "SAVED" then -- (the saved list's PREV / NEXT row sits there)
        ui.place(root, ui.label(root.tree, 16, ui.DIM, "F8 or Esc closes this. The island's own enemies and timer stay off.", "text").frame,
            400, 928, 1120, 30)
    end
    ui.show(root, 100)
    game.mouseTo(root.widget)
    screen = { root = root, buttons = buttons, biome = biome, onPick = screen and screen.onPick, onLoad = screen and screen.onLoad,
        onMakeAll = screen and screen.onMakeAll, saveState = saveState }
end

function picker.isOpen() return screen ~= nil and screen.root.widget:IsValid() and screen.root.widget:IsInViewport() end

-- Opens on the Tropical tab. onPick(short) is called when a map is chosen, onLoad(file) when a saved battle's
-- LOAD is clicked, onMakeAll() when MAKE ALL PICTURES is (the picker closes first).
function picker.open(onPick, onLoad, onMakeAll)
    screen = { onPick = onPick, onLoad = onLoad, onMakeAll = onMakeAll }
    build("Tropical")
end

function picker.close()
    if screen and screen.root then ui.hide(screen.root) end
    screen = nil
    game.mouseTo(nil)
end

function picker.hover()
    if picker.isOpen() then ui.hovered(screen.buttons) end
end

-- A left click: switch tab, pick a map, pick a random map, or close.
function picker.click()
    if not picker.isOpen() then return end
    local b = ui.hovered(screen.buttons)
    if not b then return end
    if b.id == "close" then return picker.close() end
    if b.id == "makeall" then
        local onMakeAll = screen.onMakeAll
        picker.close()
        if onMakeAll then onMakeAll() end
        return
    end
    local action = savelist.click(b.id, screen.saveState)
    if action and action.load then
        local onLoad = screen.onLoad
        picker.close()
        if onLoad then onLoad(action.load) end
        return
    end
    if action and action.redraw then return build("SAVED") end
    local tab = b.id:match("^tab:(.+)$")
    if tab then return build(tab) end
    local short = b.id:match("^map:(.+)$")
    if b.id == "random" then
        local list = islands.byBiome(screen.biome)
        short = list[math.random(#list)].short
    end
    if short then
        local onPick = screen.onPick
        picker.close()
        if onPick then onPick(short) end
    end
end

return picker
