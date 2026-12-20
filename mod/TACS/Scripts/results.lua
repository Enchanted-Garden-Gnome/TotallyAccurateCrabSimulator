--[[
    Screen 4: the result of a battle, after the winner splash. One line with the winner and the time, and under it
    the challenge modifiers the battle had (when it had any); two
    team columns under a team-coloured rule, one row per unit type, buff and strength ("CRAB · ANGERED · I14",
    survivors /
    placed and kills; most kills first, at most 8 rows, then "+N more"); the MVP in a bar; and the buttons
    Rematch, Edit armies, Change island, Leave in one row.
    Buttons are hit-tested by mouse position (the free camera keeps the mouse; see ui.hit).
--]]
local ui = require("ui")
local units = require("units")
local buffs = require("buffs")
local strength = require("strength")
local results = {}

local PANEL = { x = 400, y = 130, w = 1120, h = 820 }
local COLUMN = { y = 250, w = 500, rows = 8, rowH = 40, x = { red = 440, blue = 980 } }
local MVP = { x = 440, y = 680, w = 1040, h = 64 }
local BUTTONS = {
    { id = "rematch", text = "REMATCH", x = 440, y = 790, w = 245, color = ui.GO, hover = ui.GO_HOVER },
    { id = "edit", text = "EDIT ARMIES", x = 705, y = 790, w = 245 },
    { id = "changeIsland", text = "CHANGE ISLAND", x = 970, y = 790, w = 245 },
    { id = "leave", text = "LEAVE", x = 1235, y = 790, w = 245 },
}
local TEAM = { red = { ui.RED, ui.RED_HOVER }, blue = { ui.BLUE, ui.BLUE_HOVER } }

local screen -- { root, buttons, actions }

-- Centre of every button in viewport pixels (for tests), like picker.layout.
function results.layout(width, height)
    local s = height / 1080
    local out = {}
    for _, b in ipairs(BUTTONS) do out[b.id] = { x = (b.x + b.w / 2) * s, y = (b.y + 28) * s } end
    return out
end

function results.isOpen() return screen ~= nil and screen.root.widget:IsValid() and screen.root.widget:IsInViewport() end

-- "CRAB · ANGERED · I14 NM" (the strength's tag only when it is not the default).
local function name(id, buff, s)
    local u = units.find(id)
    local n = (u and u.name or id):upper()
    if buff and buff ~= 0 then n = n .. " · " .. buffs.name(buff):upper() end
    if s and not strength.isDefault(s) then n = n .. " · " .. strength.tag(s) end
    return n
end
local function rowName(row) return name(row.id, row.buff, row.strength) .. (row.summoned and " · SUMMONED" or "") end

-- The team's rows, most kills first (then by name).
local function sortedRows(team)
    local rows = {}
    for _, s in pairs(team or {}) do rows[#rows + 1] = s end
    table.sort(rows, function(a, b)
        if a.kills ~= b.kills then return a.kills > b.kills end
        return rowName(a) < rowName(b)
    end)
    return rows
end

-- The line naming a battle's challenge modifiers ("MODIFIERS: THICK SKIN · HEAVY"), cut to fit with "+N more";
-- nil when it had none.
local LINE_CHARS = 120
function results.modifiersLine(names)
    if not names or #names == 0 then return nil end
    local line = "MODIFIERS: " .. names[1]
    for i = 2, #names do
        local more = string.format("  +%d more", #names - i + 1)
        local next = line .. " · " .. names[i]
        if #next + (i < #names and #more or 0) > LINE_CHARS then return line .. more end
        line = next
    end
    return line
end

-- actions = { rematch = fn, edit = fn, changeIsland = fn, leave = fn }
function results.open(result, actions)
    results.close()
    local root = ui.root("Results")
    ui.place(root, ui.box(root.tree, ui.PANEL), PANEL.x, PANEL.y, PANEL.w, PANEL.h)
    -- winner and time
    local title = result.winner and (result.winner:upper() .. " WINS") or "NO WINNER"
    local color = result.winner and TEAM[result.winner][2] or ui.TEXT
    ui.place(root, ui.label(root.tree, 54, color, title).frame, 440, 150, 800, 76)
    local time = string.format("%d:%02d", math.floor(result.seconds / 60), math.floor(result.seconds % 60))
    local clock = ui.label(root.tree, 30, ui.DIM, time, "text")
    ui.place(root, clock.frame, 1280, 166, 200, 50)
    clock.text:SetJustification(2) -- right
    local line = results.modifiersLine(result.modifiers)
    if line then ui.place(root, ui.label(root.tree, 15, ui.DIM, line, "text").frame, 440, 218, 1040, 28) end
    -- the two teams
    for _, team in ipairs({ "red", "blue" }) do
        local x = COLUMN.x[team]
        ui.place(root, ui.box(root.tree, TEAM[team][1]), x, COLUMN.y, COLUMN.w, 6)
        ui.place(root, ui.label(root.tree, 22, TEAM[team][2], team:upper()).frame, x, COLUMN.y + 14, 200, 34)
        ui.place(root, ui.label(root.tree, 15, ui.DIM, "LEFT · KILLS", "text").frame, x + COLUMN.w - 160, COLUMN.y + 20, 160, 26)
        local rows = sortedRows(result.teams[team])
        local y = COLUMN.y + 58
        for i, s in ipairs(rows) do
            if i > COLUMN.rows then
                ui.place(root, ui.label(root.tree, 18, ui.DIM, string.format("+%d more", #rows - COLUMN.rows), "text").frame, x, y, 300, 30)
                break
            end
            local dim = s.alive == 0
            ui.place(root, ui.label(root.tree, 19, dim and ui.DIM or ui.TEXT, rowName(s), "text").frame, x, y, COLUMN.w - 170, 32)
            local stats = ui.label(root.tree, 19, dim and ui.DIM or ui.TEXT, string.format("%d/%d  ·  %d", s.alive, s.placed, s.kills), "text")
            ui.place(root, stats.frame, x + COLUMN.w - 160, y, 160, 32)
            y = y + COLUMN.rowH
        end
    end
    -- MVP
    ui.place(root, ui.box(root.tree, ui.CARD), MVP.x, MVP.y, MVP.w, MVP.h)
    local mvp = "NO MVP"
    if result.mvp then
        mvp = string.format("MVP   %s %s  ·  %d KILL%s", result.mvp.team:upper(), name(result.mvp.id, result.mvp.buff, result.mvp.strength), result.mvp.kills,
            result.mvp.kills == 1 and "" or "S")
    end
    ui.place(root, ui.label(root.tree, 24, result.mvp and TEAM[result.mvp.team][2] or ui.DIM, mvp).frame, MVP.x + 20, MVP.y + 12, MVP.w - 40, 44)
    -- buttons
    local buttons = {}
    for _, b in ipairs(BUTTONS) do
        local button = ui.button(root.tree, b.text, b.color or ui.BUTTON, b.hover or ui.HOVER, 20, b.id)
        ui.place(root, button.frame, b.x, b.y, b.w, 56)
        button.rect = { x = b.x, y = b.y, w = b.w, h = 56 }
        buttons[#buttons + 1] = button
    end
    ui.show(root, 95)
    screen = { root = root, buttons = buttons, actions = actions or {} }
end

function results.hover() if results.isOpen() then ui.hit(screen.buttons) end end

function results.click()
    if not results.isOpen() then return end
    local b = ui.hit(screen.buttons)
    local action = b and screen.actions[b.id]
    if action then action() end
end

function results.close()
    if screen then ui.hide(screen.root) end
    screen = nil
end

return results
