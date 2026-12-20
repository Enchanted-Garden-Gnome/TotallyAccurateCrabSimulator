--[[
    The saved-battles list, drawn inside another screen (the setup screen's LOAD panel, the island picker's
    SAVED tab): one row per save, newest first, with its label and LOAD and DELETE buttons, ROWS a page with
    PREV / NEXT. DELETE asks once more: it turns into "SURE?", and a second click deletes.

    savelist.draw(root, area, state) adds the rows to a screen and returns their buttons (ids saves:load:<file>,
    saves:delete:<file>, saves:prev, saves:next); state = { page, confirm } is kept by the screen.
    savelist.click(id, state) handles one of those ids: returns { load = file }, { redraw = true } or nil.
--]]
local ui = require("ui")
local saves = require("saves")
local savelist = {}

savelist.ROWS = 8
local ROW_H, GAP, BUTTON_W = 60, 6, 130

local function pages(n) return math.max(1, math.ceil(n / savelist.ROWS)) end

-- area = { x, y, w, h } in reference units; returns the buttons (each with its rect).
function savelist.draw(root, area, state)
    local list = saves.list()
    state.page = math.max(1, math.min(state.page or 1, pages(#list)))
    local buttons = {}
    local function add(b, x, y, w, h)
        ui.place(root, b.frame, x, y, w, h)
        b.rect = { x = x, y = y, w = w, h = h }
        buttons[#buttons + 1] = b
        return b
    end
    if #list == 0 then
        ui.place(root, ui.label(root.tree, 22, ui.DIM, "No saved battles yet", "text").frame, area.x + 10, area.y + 10, area.w - 20, 40)
        return buttons
    end
    local first = (state.page - 1) * savelist.ROWS + 1
    for i = first, math.min(#list, first + savelist.ROWS - 1) do
        local e = list[i]
        local y = area.y + (i - first) * (ROW_H + GAP)
        local labelW = area.w - 2 * (BUTTON_W + GAP)
        ui.place(root, ui.box(root.tree, ui.CARD), area.x, y, labelW, ROW_H)
        -- (the label's size fits the row: a narrow list, like the setup screen's panel, gets smaller text)
        local size = labelW >= 820 and 20 or 16
        ui.place(root, ui.label(root.tree, size, e.data and ui.TEXT or ui.WARN, e.label, "text").frame, area.x + 14, y + (ROW_H - size * 1.5) / 2,
            labelW - 20, ROW_H - 10)
        local load = add(ui.button(root.tree, "LOAD", ui.GO, ui.GO_HOVER, 18, "saves:load:" .. e.file), area.x + labelW + GAP, y, BUTTON_W, ROW_H)
        load.on = e.data ~= nil
        ui.paint(load)
        local sure = state.confirm == e.file
        add(ui.button(root.tree, sure and "SURE?" or "DELETE", sure and ui.RED or ui.BUTTON, sure and ui.RED_HOVER or ui.HOVER, 18,
            "saves:delete:" .. e.file), area.x + labelW + 2 * GAP + BUTTON_W, y, BUTTON_W, ROW_H)
    end
    if pages(#list) > 1 then
        local r = savelist.pageRects(area)
        local prev = add(ui.button(root.tree, "PREV", ui.BUTTON, ui.HOVER, 18, "saves:prev"), r.prev.x, r.prev.y, r.prev.w, r.prev.h)
        prev.on = state.page > 1
        ui.paint(prev)
        ui.place(root, ui.label(root.tree, 18, ui.DIM, string.format("PAGE %d / %d", state.page, pages(#list)), "text").frame,
            area.x + 160, r.prev.y + 10, 200, 30)
        local nxt = add(ui.button(root.tree, "NEXT", ui.BUTTON, ui.HOVER, 18, "saves:next"), r.next.x, r.next.y, r.next.w, r.next.h)
        nxt.on = state.page < pages(#list)
        ui.paint(nxt)
    end
    return buttons
end

function savelist.click(id, state)
    if type(id) ~= "string" or not id:match("^saves:") then return nil end
    local file = id:match("^saves:load:(.+)$")
    if file then state.confirm = nil return { load = file } end
    file = id:match("^saves:delete:(.+)$")
    if file then
        if state.confirm == file then
            saves.delete(file)
            state.confirm = nil
        else
            state.confirm = file
        end
        return { redraw = true }
    end
    state.confirm = nil
    if id == "saves:prev" then state.page = (state.page or 1) - 1 end
    if id == "saves:next" then state.page = (state.page or 1) + 1 end
    return { redraw = true }
end

-- Where PREV and NEXT are (reference units), under the rows; shown only when there is more than one page.
function savelist.pageRects(area)
    local y = area.y + savelist.ROWS * (ROW_H + GAP) + 4
    return { prev = { x = area.x, y = y, w = 140, h = 44 }, next = { x = area.x + 370, y = y, w = 140, h = 44 } }
end

-- Where each row's LOAD and DELETE buttons are (reference units), for tests: { { load, delete } } per visible row.
function savelist.rowRects(area, count)
    local out = {}
    local labelW = area.w - 2 * (BUTTON_W + GAP)
    for i = 1, math.min(count, savelist.ROWS) do
        local y = area.y + (i - 1) * (ROW_H + GAP)
        out[i] = { load = { x = area.x + labelW + GAP, y = y, w = BUTTON_W, h = ROW_H },
            delete = { x = area.x + labelW + 2 * GAP + BUTTON_W, y = y, w = BUTTON_W, h = ROW_H } }
    end
    return out
end

return savelist
