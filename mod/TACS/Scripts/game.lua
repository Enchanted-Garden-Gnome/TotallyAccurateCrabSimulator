-- Small helpers around the game's player and level, shared by the sandbox's modules.
local game = {}

-- The folder these scripts are in (forward slashes): settings, saves and pictures live next to them.
game.scriptsDir = (debug.getinfo(1, "S").source or ""):gsub("^@", ""):gsub("\\", "/"):match("^(.*)/") or "."

-- The engine's function libraries.
function game.statics() return StaticFindObject("/Script/Engine.Default__GameplayStatics") end
function game.kismet() return StaticFindObject("/Script/Engine.Default__KismetSystemLibrary") end

-- Is this object there? (For actors that may have been destroyed, use game.alive.)
function game.valid(o) return o ~= nil and o:IsValid() end
-- Is this actor there and not destroyed? UE4SS keeps IsValid() true for a destroyed actor; HasAuthority() turns
-- false (single player), so this checks both.
function game.alive(o) return o ~= nil and o:IsValid() and o:HasAuthority() end
local valid = game.valid

-- The enemy (CrabEnemyC) at this address (as the native part passes them), or nil.
function game.findUnit(address)
    for _, e in ipairs(FindAllOf("CrabEnemyC") or {}) do
        if e:IsValid() and e:GetAddress() == address then return e end
    end
end

-- The world's clock (slowed with the game) and the real clock, in seconds.
function game.time()
    local pc = game.controller()
    return pc and game.statics():GetTimeSeconds(pc) or 0
end
function game.realTime()
    local pc = game.controller()
    return pc and game.statics():GetRealTimeSeconds(pc) or 0
end

-- The local player's controller (CrabPC), or nil. Cached: searching all objects is too slow for the camera's
-- and hover loops, so it is only searched again when the cached one is gone.
local cached
function game.controller()
    if cached and cached:IsValid() and cached:HasAuthority() then return cached end
    cached = nil
    for _, pc in ipairs(FindAllOf("CrabPC") or {}) do
        if valid(pc) and not pc:GetFullName():find("Default__", 1, true) and pc:IsLocalController() then cached = pc return pc end
    end
end

-- The local player's crab, or nil.
function game.pawn()
    local pc = game.controller()
    if pc and valid(pc.Pawn) then return pc.Pawn end
end

-- Makes the crab invulnerable and impossible to eliminate (it never takes part in a battle).
function game.protect()
    local pawn = game.pawn()
    if not pawn then return end
    pawn.bIsInvulnerable = true
    pawn.HC.bCanBeEliminated = false
end

local statics = game.statics

-- Is this streaming level (by short name, e.g. "Lobby") loaded and visible?
function game.levelShown(name)
    local pc = game.controller()
    if not pc then return false end
    local lv = statics():GetStreamingLevel(pc, FName(name))
    return valid(lv) and lv:IsLevelLoaded() and lv:IsLevelVisible()
end

-- In the lobby (not on an island of a run, and not on a sandbox island)?
function game.inLobby()
    local gs = FindFirstOf("CrabGS")
    return valid(gs) and gs.CurrentIsland == 0 and game.levelShown("Lobby")
end

local function widgetLibrary() return StaticFindObject("/Script/UMG.Default__WidgetBlueprintLibrary") end

-- Gives the mouse to a widget (cursor shown, crab stops) or back to the game (widget = nil).
function game.mouseTo(widget)
    local pc = game.controller()
    if not pc then return end
    pc:ClientSetIsCharacterInputEnabled(widget == nil)
    if widget then widgetLibrary():SetInputMode_UIOnlyEx(pc, widget, 0) else widgetLibrary():SetInputMode_GameOnly(pc) end
    pc.bShowMouseCursor = widget ~= nil
end

-- Does another menu (the game's own, or another mod's window with a cursor) have the mouse?
function game.menuOpen()
    local pc = game.controller()
    return pc == nil or valid(pc.ActiveFocusMenuUI) or pc.bShowMouseCursor == true
end

-- Is the game's own menu (the pause menu) open?
function game.pauseMenuOpen()
    local pc = game.controller()
    return pc ~= nil and valid(pc.ActiveFocusMenuUI)
end

-- Shows a short message with the game's own pop-up text.
function game.notify(text)
    local pc = game.controller()
    if pc then pc:ClientInventoryEvent(text) end
end

return game
