--[[
    The game's own HUD (the crab's health, items, the island's info) is hidden while you are on a sandbox
    island: from the setup screen until you leave. The game can show it again by itself (its pause menu
    closing, a transition), so gamehud.keep() re-hides it from the sandbox's regular loop.
    The two widgets are the controller's GameplayUI and GameStateUI, the same ones the game hides during a
    portal transition.
--]]
local game = require("game")
local gamehud = {}

local HIDDEN = 2 -- ESlateVisibility::Hidden
local KEYS = { "GameplayUI", "GameStateUI" }
local saved = nil -- { { widget, visibility } } while hidden

local function each(fn)
    local pc = game.controller()
    if not pc then return end
    for _, key in ipairs(KEYS) do
        pcall(function()
            local w = pc[key]
            if w and w:IsValid() then fn(w) end
        end)
    end
end

function gamehud.hide()
    if saved then return gamehud.keep() end
    saved = {}
    each(function(w)
        saved[#saved + 1] = { widget = w, visibility = w:GetVisibility() }
        w:SetVisibility(HIDDEN)
    end)
end

-- Hides it again if the game showed it (only while the sandbox has it hidden).
function gamehud.keep()
    if not saved then return end
    each(function(w) if w:GetVisibility() ~= HIDDEN then w:SetVisibility(HIDDEN) end end)
end

function gamehud.show()
    if not saved then return end
    for _, s in ipairs(saved) do
        pcall(function() if s.widget:IsValid() then s.widget:SetVisibility(s.visibility == HIDDEN and 4 or s.visibility) end end)
    end
    saved = nil
end

-- During an island transition (travel.lua) the HUD is hidden as the game hides it for a portal, kept apart
-- from the sandbox's own hiding above: transitionShow puts back exactly what transitionHide found.
local inTransition = nil
function gamehud.transitionHide()
    inTransition = {}
    each(function(w)
        inTransition[#inTransition + 1] = { widget = w, visibility = w:GetVisibility() }
        w:SetVisibility(HIDDEN)
    end)
    return #inTransition -- (how many widgets it hid)
end
function gamehud.transitionShow()
    for _, s in ipairs(inTransition or {}) do pcall(function() if s.widget:IsValid() then s.widget:SetVisibility(s.visibility) end end) end
    inTransition = nil
end

-- Is the game's HUD on screen? (for tests; any Lua state)
function gamehud.anyShown()
    local shown = false
    each(function(w) if w:GetVisibility() ~= HIDDEN and w:GetVisibility() ~= 1 and w:IsInViewport() then shown = true end end)
    return shown
end

return gamehud
