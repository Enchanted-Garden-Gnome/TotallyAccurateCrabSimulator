--[[
    Totally Accurate Crab Simulator - the battle sandbox's Lua part.
    The native part (dlls/main.dll in the same folder) provides teams, damage and targeting between teams,
    and spawning; this part provides the screens, the camera and the battle flow.

    F8 in the lobby opens the island picker; choosing an island takes you there. States:
      lobby -> picker -> traveling -> (photos: missing pictures taken on arrival) -> setup -> battle -> ending
      (winner splash) -> results
--]]
local log = require("log")
local game = require("game")
local ui = require("ui")
local travel = require("travel")
local picker = require("picker")
local camera = require("camera")
local setup = require("setup")
local army = require("army")
local battle = require("battle")
local hud = require("hud")
local results = require("results")
local splash = require("splash")
local gamehud = require("gamehud")
local watch = require("watch")
local director = require("director")
local saves = require("saves")
local islands = require("islands")
local pictures = require("pictures")
local photos = require("photos")

local state = "lobby"
-- Bumped by teardown and by each new arrival / MAKE ALL run: a delayed step of an older one sees it changed and
-- stops (the state alone cannot tell: a new run may be in the same state).
local runId = 0
local function setState(s) state = s log.info("state: %s", s) end

-- On arrival on an island: the free camera above the crab, facing the island's middle, and the setup screen
-- with Strength and the Rules back at their defaults (Edit armies, which keeps them, opens it directly).
local function enterSetup()
    local crab = game.pawn():K2_GetActorLocation()
    camera.start({ X = crab.X, Y = crab.Y, Z = crab.Z })
    local centre = travel.centre()
    if centre then camera.look(-55, math.deg(math.atan(centre.Y - crab.Y, centre.X - crab.X))) end
    gamehud.hide()
    setup.resetChoices()
    setup.open()
    setState("setup")
end

local function leaveIsland()
    setup.close()
    army.clear()
    camera.stop()
    gamehud.show()
    setState("traveling")
    travel.toLobby(function(ok, err)
        if not ok then log.info("could not return to the lobby: %s", tostring(err)) end
        setState("lobby")
    end)
end

local showResults -- defined below (results and battles refer to each other)

local function startBattle()
    -- when the battle is over: the winner splash over the last deaths in slow motion, then the results
    local ok, err = battle.start(function(result)
        hud.close()
        setState("ending")
        splash.show(result.winner, function() showResults(result) end)
    end)
    if not ok then
        game.notify(err)
        return false
    end
    setup.close()
    hud.open({
        onEnd = function() battle.stop() end,
        onPause = battle.togglePause,
        onSpeed = battle.setSpeed,
        speed = battle.speed,
        paused = battle.paused,
        status = watch.status,
    })
    setState("battle")
    return true
end

battle.onTick(function(counts, seconds) hud.update(counts, seconds) end)
battle.onKill(function(death)
    hud.kill(death)
    if camera.mode() == "cinematic" then director.onDeath(death) end
end)
camera.onTrackEnd(function() watch.trackEnded() hud.refresh() end)

local function backToSetup()
    results.close()
    army.clear()
    army.spawnLayout(battle.lastLayout())
    setup.open()
    setState("setup")
end

local pickIsland -- defined below
local loadSave -- defined below
local makeAll -- defined below

showResults = function(result)
    hud.close()
    watch.free()
    results.open(result, {
        rematch = function()
            results.close()
            army.clear()
            army.spawnLayout(battle.lastLayout())
            if not startBattle() then setup.open() setState("setup") end
        end,
        edit = backToSetup,
        changeIsland = function()
            results.close()
            army.clear()
            camera.stop()
            gamehud.show()
            setState("traveling")
            travel.toLobby(function(ok)
                if not ok then
                    game.notify("Could not return to the lobby")
                    return setState("lobby")
                end
                picker.open(pickIsland, loadSave, makeAll)
                setState("picker")
            end)
        end,
        leave = function()
            results.close()
            leaveIsland()
        end,
    })
    setState("results")
end

setup.onLeave(leaveIsland)
setup.onStart(startBattle)

-- after() (optional) runs once the setup screen is open on the island (a loaded save goes there).
pickIsland = function(short, after)
    setState("traveling")
    travel.toIsland(short, function(ok, err)
        if ok then
            -- give the crab a moment to land, so the camera starts from where it stands; if the setup cannot
            -- open, go back to the lobby rather than leave the crab on the island without a screen
            local function openSetup()
                local okSetup, why = pcall(enterSetup)
                if not okSetup then
                    log.info("error in enter setup: %s", tostring(why))
                    game.notify("The sandbox could not open on " .. short)
                    leaveIsland()
                elseif after then
                    after()
                end
            end
            -- pictures still missing are taken first: the island's (on its first visit), then the units'
            -- behind the pictures screen. Every step ends on its own and any error goes straight on, so the
            -- setup screen always opens (unless the world was replaced meanwhile: then state is no longer photos).
            runId = runId + 1
            local mine = runId
            local function current() return runId == mine and state == "photos" end
            local function proceed()
                if not current() then return end
                pcall(photos.hide)
                openSetup()
            end
            local function guarded(what, fn)
                return function(...)
                    local ok, err = pcall(fn, ...)
                    if not ok then
                        log.info("error in %s: %s", what, tostring(err))
                        -- (also before the pictures started: the setup screen still opens)
                        if runId == mine and (state == "photos" or state == "traveling") then
                            pcall(photos.hide)
                            openSetup()
                        end
                    end
                end
            end
            ExecuteInGameThreadWithDelay(1500, guarded("arrival pictures", function()
                if runId ~= mine or state ~= "traveling" then return end -- (the world was replaced meanwhile)
                if not pictures.canRender() then return openSetup() end
                setState("photos")
                pictures.takeIsland(short, guarded("unit pictures", function()
                    if not current() then return end
                    local missing = pictures.missingUnits()
                    if #missing == 0 then return proceed() end
                    local text = "TAKING UNIT PICTURES  %d / %d"
                    photos.show(string.format(text, 0, #missing), { style = "cover" })
                    pictures.takeUnits(missing, function(done, total)
                        if current() then photos.set(string.format(text, done, total), done / total) end
                    end, proceed)
                end))
            end))
        else
            log.info("could not reach %s: %s", short, tostring(err))
            game.notify("Could not reach " .. short)
            setState("lobby")
        end
    end)
end

-- A saved battle (saves.lua): on its island the setup is replaced by the save's; from another island or the
-- lobby the sandbox travels there first (through the lobby, as Change island does). A save that cannot be
-- read, or whose island is unknown, changes nothing.
loadSave = function(file)
    local data = saves.read(file)
    if not data then return game.notify("This save cannot be read") end
    if not islands.find(data.island) then return game.notify("Could not reach " .. tostring(data.island)) end
    if travel.busy() then return end
    local function put()
        local ok, placed, failed = pcall(saves.apply, data)
        if not ok then
            log.info("error while loading %s: %s", file, tostring(placed))
            placed, failed = 0, #(data.units or {})
        end
        pcall(setup.refresh) -- (whatever happened, the screen shows what is placed now)
        log.info("loaded %s: %d units placed, %d not", file, placed, failed)
        game.notify("Loaded: " .. saves.label(data) .. (failed > 0 and string.format(" (%d units could not be placed)", failed) or ""))
    end
    if state == "setup" and travel.current() == data.island then return put() end
    if state == "setup" then
        setup.close()
        army.clear()
        camera.stop()
        gamehud.show()
        setState("traveling")
        travel.toLobby(function(ok)
            if not ok then
                game.notify("Could not return to the lobby")
                return setState("lobby")
            end
            pickIsland(data.island, put)
        end)
    elseif state == "lobby" or state == "picker" then
        pickIsland(data.island, put)
    end
end
setup.onLoad(loadSave)

-- MAKE ALL PICTURES (the picker): visits every island without a picture in islands.lua's order, from the lobby
-- and back each time, and takes its picture. Nothing covers the game: the player watches every trip, with a bar
-- at the top (photos.lua "bar") saying which island and how far along the run is. STOP (or Esc) ends the run
-- after the current island; it always ends in the lobby with the picker open.
makeAll = function()
    local list = {}
    for _, island in ipairs(islands.all) do
        if not pictures.has("islands", island.short) then list[#list + 1] = island end
    end
    if #list == 0 or travel.busy() then return end
    runId = runId + 1
    local mine = runId
    local stopping, k, over = false, 0, false
    local function current() return runId == mine and state == "photos" end
    local function finish()
        if over or runId ~= mine then return end
        over = true
        photos.hide()
        if state ~= "photos" then return end -- (the world was replaced: teardown has reset everything)
        setState("lobby")
        if game.inLobby() and not travel.current() then
            picker.open(pickIsland, loadSave, makeAll)
            setState("picker")
        end
    end
    -- any error: back to the lobby if on an island, then the end of the run
    local function guarded(what, fn)
        return function(...)
            local ok, err = pcall(fn, ...)
            if ok then return end
            log.info("error in %s: %s", what, tostring(err))
            -- (a trip still under way is waited for: ending the run now would leave the crab on the island)
            local waited = 0
            local function back()
                if runId ~= mine then return end
                if travel.busy() and waited < 60000 then
                    waited = waited + 500
                    return ExecuteInGameThreadWithDelay(500, log.guarded("make all pictures: wait", back))
                end
                if travel.current() and not travel.busy() then travel.toLobby(function() finish() end) else finish() end
            end
            back()
        end
    end
    local nextIsland
    nextIsland = guarded("make all pictures", function()
        if not current() then return end
        if stopping or k >= #list then return finish() end
        k = k + 1
        local island = list[k]
        local title = islands.title(island)
        photos.set(string.format("ISLAND PICTURES  %d / %d  ·  %s", k, #list, title:upper()), (k - 1) / #list)
        travel.toIsland(island.short, guarded("make all pictures: arrival", function(ok, err)
            if not current() then return end
            if not ok then
                log.info("make all pictures: could not reach %s: %s", island.short, tostring(err))
                return ExecuteInGameThreadWithDelay(500, nextIsland)
            end
            ExecuteInGameThreadWithDelay(1500, guarded("make all pictures: picture", function()
                if not current() then return end
                pictures.takeIsland(island.short, guarded("make all pictures: return", function()
                    if not current() then return end
                    photos.set(nil, k / #list)
                    travel.toLobby(guarded("make all pictures: lobby", function(back)
                        if not current() then return end
                        if not back then
                            log.info("make all pictures: could not return to the lobby")
                            return finish()
                        end
                        ExecuteInGameThreadWithDelay(500, nextIsland)
                    end))
                end))
            end))
        end))
    end)
    setState("photos")
    photos.show("ISLAND PICTURES", { style = "bar", onStop = function()
        if stopping then return end
        stopping = true
        photos.set("STOPPING AFTER THIS ISLAND…")
    end })
    nextIsland()
end

local function onF8()
    if state == "picker" then
        picker.close()
        return setState("lobby")
    end
    -- only in the lobby, and not while another menu (the game's or another mod's) has the mouse
    if state ~= "lobby" or not game.inLobby() or game.menuOpen() or travel.busy() then
        log.info("F8 ignored (state %s, in lobby %s, menu open %s, travelling %s)", state, tostring(game.inLobby()),
            tostring(game.menuOpen()), tostring(travel.busy()))
        return
    end
    picker.open(pickIsland, loadSave, makeAll)
    setState("picker")
end

local function onEscape()
    if state == "photos" then
        photos.stop()
    elseif state == "picker" then
        picker.close()
        setState("lobby")
    elseif state == "setup" then
        setup.escape()
    elseif state == "battle" then
        watch.free()
        hud.refresh()
    end
end

-- Watching a battle: Space pauses, 1-5 pick a speed, C switches the cinematic camera.
local function inBattle() return state == "battle" and not game.pauseMenuOpen() end
local function onSpace()
    if inBattle() then battle.togglePause() hud.refresh() end
end
local function onSpeedKey(i)
    return function()
        if inBattle() then battle.setSpeed(battle.SPEEDS[i]) hud.refresh() end
    end
end
local function onC()
    if inBattle() then watch.toggleCinematic() hud.refresh() end
end
local function onV()
    if inBattle() then watch.nextShot() hud.refresh() end
end

local function onClick()
    if state ~= "lobby" and game.pauseMenuOpen() then return end -- the click is the game menu's
    if state == "photos" then
        photos.click()
    elseif state == "picker" then
        picker.click()
        if not picker.isOpen() and state == "picker" then setState("lobby") end
    elseif state == "setup" then
        setup.click()
    elseif state == "battle" then
        if not hud.click() and watch.click() then hud.refresh() end
    elseif state == "results" then
        results.click()
    end
end

-- Right click removes a unit; holding the right button turns the camera. The camera tells the two apart
-- (it sees every frame's mouse movement) and reports only clicks.
camera.onRightClick(log.guarded("right click", function()
    if state == "setup" and not game.pauseMenuOpen() then setup.rclick() end
end))

local function bind(key, what, fn)
    RegisterKeyBind(key, function() ExecuteInGameThread(log.guarded(what, fn)) end)
end
bind(Key.F8, "F8", onF8)
bind(Key.ESCAPE, "Esc", onEscape)
bind(Key.LEFT_MOUSE_BUTTON, "click", onClick)
bind(Key.SPACE, "Space", onSpace)
bind(Key.C, "C", onC)
bind(Key.V, "V", onV)
for i, key in ipairs({ Key.ONE, Key.TWO, Key.THREE, Key.FOUR, Key.FIVE }) do bind(key, "speed key " .. i, onSpeedKey(i)) end

-- While the game's own menu is open the sandbox's screens step aside (and clicks are not ours).
local pausedScreens = false
local function hover()
    local paused = state ~= "lobby" and game.pauseMenuOpen()
    if paused ~= pausedScreens then
        pausedScreens = paused
        ui.setAllVisible(not paused)
    end
    if state == "setup" or state == "battle" or state == "ending" or state == "results" then gamehud.keep() end
    if paused then return end
    camera.keepInput()
    if state == "photos" then photos.hover()
    elseif state == "picker" then picker.hover()
    elseif state == "setup" then setup.hover()
    elseif state == "battle" then hud.hover()
    elseif state == "results" then results.hover() end
end

-- Start once a player exists. Game-thread loops only: UE4SS's background loops share the Lua state
-- without a lock and crash the game.
-- If the world is replaced while the sandbox is in use (e.g. the game's own quit-to-menu), nothing of the
-- sandbox survives: forget it all so F8 works again in the next lobby.
local function teardown()
    log.info("world changed while in state %s - resetting the sandbox", state)
    pcall(battle.stop)
    pcall(splash.stop)
    pcall(hud.close) pcall(results.close) pcall(setup.close) pcall(picker.close)
    pcall(army.clear)
    pcall(director.stop)
    pcall(camera.stop)
    pcall(gamehud.show)
    travel.reset()
    pausedScreens = false
    ui.setAllVisible(true)
    setState("lobby")
    runId = runId + 1 -- (pending arrival and MAKE ALL steps stop)
    pcall(pictures.cancel) pcall(photos.hide) -- (after the state: a stopped pass must not open the setup screen)
end

local started = false
RegisterHook("/Script/Engine.PlayerController:ClientRestart", function()
    if started then
        -- also after a failed return to the lobby (state "lobby", but travel still on or between islands)
        if (state ~= "lobby" and state ~= "picker") or travel.current() or travel.busy() then
            ExecuteInGameThread(log.guarded("teardown", teardown))
        end
        return
    end
    started = true
    LoopInGameThreadWithDelay(50, log.guarded("hover", hover))
end)

log.info("TACS sandbox %s loaded - press F8 in the lobby", tostring(require("version")))
