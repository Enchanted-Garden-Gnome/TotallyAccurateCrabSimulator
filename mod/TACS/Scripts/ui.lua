--[[
    Building the sandbox's screens with the game's UI system (UMG) from Lua, in the game's own fonts.
    Ported from the Key Totem Menu mod. UE4SS notes:
      - struct fields (fonts, layout data) are written one by one;
      - text gets its colour from a Border around it (SetContentColorAndOpacity);
      - a Border ignores content alignment set from Lua, so centred content sits in an Overlay.
    Screens are laid out in UMG units on a 1920x1080 reference; the game scales them to the window.
--]]
local game = require("game")
local ui = {}

local VISIBLE, COLLAPSED, SELF_HIT_TEST_INVISIBLE = 0, 1, 4
local CENTER = 2

-- UMG takes linear colours; these are sRGB hex like "ef4444".
function ui.hex(code, alpha)
    local function channel(i)
        local c = tonumber(code:sub(i, i + 1), 16) / 255
        return c <= 0.04045 and c / 12.92 or ((c + 0.055) / 1.055) ^ 2.4
    end
    return { R = channel(1), G = channel(3), B = channel(5), A = alpha or 1 }
end

ui.CLEAR = { R = 0, G = 0, B = 0, A = 0 }
ui.PANEL, ui.CARD = ui.hex("12151c", 0.97), ui.hex("1b202b")
ui.BUTTON, ui.HOVER, ui.SELECTED = ui.hex("34405c"), ui.hex("465680"), ui.hex("c99a2e")
ui.RED, ui.RED_HOVER = ui.hex("ef4444"), ui.hex("f87171")
ui.BLUE, ui.BLUE_HOVER = ui.hex("3b82f6"), ui.hex("60a5fa")
ui.GO, ui.GO_HOVER = ui.hex("2f8f55"), ui.hex("3fb36c")
ui.TEXT, ui.DIM, ui.WARN = ui.hex("e8e8e8"), ui.hex("9aa3b5"), ui.hex("ff8c8c")

local FONTS = { title = "/Game/UI/Font/Chunky_Font.Chunky_Font", text = "/Game/UI/Font/Bold_Font.Bold_Font" }
local counter = 0

local function new(class, outer, name)
    counter = counter + 1
    return StaticConstructObject(StaticFindObject("/Script/UMG." .. class), outer, FName((name or ("TACS_" .. class)) .. "_" .. counter))
end

local function margin(left, top, right, bottom)
    top = top or left
    return { Left = left, Top = top, Right = right or left, Bottom = bottom or top }
end

-- A screen: a UserWidget named TACS_<name>_<n> with a full-screen canvas, not yet on screen.
function ui.root(name)
    local widget = new("UserWidget", game.controller(), "TACS_" .. name)
    local tree = new("WidgetTree", widget)
    widget.WidgetTree = tree
    local canvas = new("CanvasPanel", tree)
    tree.RootWidget = canvas
    return { widget = widget, tree = tree, canvas = canvas, name = name }
end

local paused = false -- while the game's menu is open, screens are collapsed (see ui.setAllVisible)

function ui.show(root, zorder)
    root.widget:SetVisibility(paused and COLLAPSED or SELF_HIT_TEST_INVISIBLE)
    root.widget:AddToViewport(zorder or 100)
end

function ui.hide(root)
    if root and root.widget:IsValid() then root.widget:RemoveFromParent() end
end

-- Is a sandbox screen with this name on screen? Works from any Lua state (tests use it from outside).
function ui.findShown(name)
    local prefix = "TACS_" .. name .. "_"
    for _, w in ipairs(FindAllOf("UserWidget") or {}) do
        if w:IsValid() and w:GetFName():ToString():sub(1, #prefix) == prefix and w:IsInViewport()
            and w:GetVisibility() ~= COLLAPSED then return true end
    end
    return false
end

-- Hides (collapses) or shows again every sandbox screen on display, e.g. while the game's pause menu is open;
-- screens shown while hidden start collapsed too.
function ui.setAllVisible(visible)
    paused = not visible
    for _, w in ipairs(FindAllOf("UserWidget") or {}) do
        if w:IsValid() and w:GetFName():ToString():sub(1, 5) == "TACS_" and w:IsInViewport() then
            w:SetVisibility(visible and SELF_HIT_TEST_INVISIBLE or COLLAPSED)
        end
    end
end

-- Places a widget at x, y (top-left, UMG units) with size w x h on the screen's canvas.
function ui.place(root, widget, x, y, w, h)
    local data = root.canvas:AddChildToCanvas(widget).LayoutData
    data.Anchors.Minimum.X, data.Anchors.Minimum.Y = 0, 0
    data.Anchors.Maximum.X, data.Anchors.Maximum.Y = 0, 0
    data.Alignment.X, data.Alignment.Y = 0, 0
    data.Offsets.Left, data.Offsets.Top = x, y
    data.Offsets.Right, data.Offsets.Bottom = w, h
    return widget
end

function ui.box(tree, color, padding, content)
    local border = new("Border", tree)
    border:SetBrushColor(color)
    border:SetPadding(padding or margin(0))
    if content then border:SetContent(content) end
    return border
end

function ui.sized(tree, width, height, content)
    local size = new("SizeBox", tree)
    if width then size:SetWidthOverride(width) end
    if height then size:SetHeightOverride(height) end
    size:SetContent(content)
    return size
end

-- label = { frame = the widget to place, text = the TextBlock }; font "title" (default) or "text".
function ui.label(tree, size, color, text, font)
    local block = new("TextBlock", tree)
    local f = StaticFindObject(FONTS[font or "title"] or FONTS.title)
    if f:IsValid() then block.Font.FontObject = f end
    block.Font.Size = size
    block:SetText(FText(text or ""))
    local frame = ui.box(tree, ui.CLEAR, margin(0), block)
    frame:SetContentColorAndOpacity(color)
    return { frame = frame, text = block }
end

function ui.set(label, text, color)
    label.text:SetText(FText(text))
    if color then label.frame:SetContentColorAndOpacity(color) end
end

local function centred(tree, content)
    local middle = new("Overlay", tree)
    local slot = middle:AddChildToOverlay(content)
    slot:SetHorizontalAlignment(CENTER)
    slot:SetVerticalAlignment(CENTER)
    return middle
end

-- button = { frame, label, color, hover, on, id }; it reacts to the mouse (see ui.hovered / ui.paint).
function ui.button(tree, text, color, hover, size, id)
    local l = ui.label(tree, size or 20, ui.TEXT, text)
    local frame = ui.box(tree, color or ui.BUTTON, margin(6, 4), centred(tree, l.frame))
    frame:SetVisibility(VISIBLE) -- so it notices the mouse
    return { frame = frame, label = l, color = color or ui.BUTTON, hover = hover or ui.HOVER, on = true, id = id or text }
end

-- A picture tile: a button (same fields as ui.button, so ui.paint / ui.hit / ui.hovered work) showing a
-- picture (a Texture2D, pictureW x pictureH, centred) above its name, which wraps onto a second line when long.
-- Without a texture it is the name alone, wrapped and centred.
function ui.tile(tree, texture, text, color, hover, textSize, id, pictureW, pictureH)
    local column = new("VerticalBox", tree)
    if texture then
        local image = new("Image", tree)
        image:SetBrushFromTexture(texture, false)
        local slot = column:AddChildToVerticalBox(ui.sized(tree, pictureW, pictureH, image))
        slot:SetHorizontalAlignment(CENTER)
    end
    local l = ui.label(tree, textSize or 14, ui.TEXT, text)
    l.text.AutoWrapText = true
    pcall(function() l.text:SetJustification(1) end) -- centred lines
    local slot = column:AddChildToVerticalBox(l.frame)
    slot:SetHorizontalAlignment(CENTER)
    local frame = ui.box(tree, color or ui.BUTTON, margin(6, 4), centred(tree, column))
    frame:SetVisibility(VISIBLE)
    return { frame = frame, label = l, color = color or ui.BUTTON, hover = hover or ui.HOVER, on = true, id = id or text }
end

-- Repaints a button for its state: off (greyed), hovered, selected, or normal.
function ui.paint(b)
    b.frame:SetBrushColor(not b.on and ui.CARD or b.hovered and b.hover or b.selected and ui.SELECTED or b.color)
end

-- The mouse position in layout units (1920x1080 reference), or nil.
function ui.mouse()
    local pc = game.controller()
    if not pc then return nil end
    local m = StaticFindObject("/Script/UMG.Default__WidgetLayoutLibrary"):GetMousePositionOnViewport(pc)
    if not m then return nil end
    return m.X, m.Y
end

local function inside(r, x, y) return r and x >= r.x and x <= r.x + r.w and y >= r.y and y <= r.y + r.h end
ui.inside = inside

-- Like ui.hovered, but by position: for screens shown while the game keeps the mouse (free camera), where
-- the UI's own hover detection does not fire. Each button needs b.rect = {x, y, w, h} in layout units.
function ui.hit(buttons)
    local x, y = ui.mouse()
    if not x then return nil end
    local found
    for _, b in ipairs(buttons) do
        local h = inside(b.rect, x, y)
        if h ~= b.hovered then b.hovered = h ui.paint(b) end
        if h and b.on then found = b end
    end
    return found
end

-- The working button under the mouse, or nil. Also repaints buttons whose hover state changed.
function ui.hovered(buttons)
    local found
    for _, b in ipairs(buttons) do
        local h = b.frame:IsHovered()
        if h ~= b.hovered then b.hovered = h ui.paint(b) end
        if h and b.on then found = b end
    end
    return found
end

return ui
