-- Input scenario (windowed): leaving in the middle of things with the game's own menu (Esc, QUIT TO LOBBY, YES).
--   1. In a battle: F8 does nothing; QUIT TO LOBBY ends it all - no unit left, no sandbox screen, the crab back
--      to normal - and the sandbox works again (F8, a trip, the setup screen).
--   2. During a trip to an island: F8 does nothing; if the game's menu opens, QUIT TO LOBBY leaves the sandbox
--      usable; if it does not open (the trip has the input), the trip ends on the setup screen.
--   3. During MAKE ALL PICTURES: Esc and QUIT TO LOBBY (or, if the menu does not open, Esc alone) ends the run;
--      no half-made picture is left, and F8 opens the picker again.
return function(T)
    local ui, picker, setup, game = T.require("ui"), T.require("picker"), T.require("setup"), T.require("game")
    local pictures, islands = T.require("pictures"), T.require("islands")
    local GPS = StaticFindObject("/Script/Engine.Default__GameplayStatics")
    local viewport = T.viewport
    local moveTo = T.moveTo
    local click = T.click
    local w, h
    local SCREENS = { "Setup", "HUD", "Results", "Splash", "Picker", "Photos", "Settings", "Loading", "Letterbox" }
    local function shownScreens()
        local out = {}
        for _, s in ipairs(SCREENS) do if ui.findShown(s) then out[#out + 1] = s end end
        return out
    end
    local function living()
        local n = 0
        for _, e in ipairs(FindAllOf("CrabEnemyC") or {}) do
            if e:IsValid() and e:HasAuthority() and not e.bIsEliminated and not e:GetFullName():find("TargetDummy", 1, true) then n = n + 1 end
        end
        return n
    end
    -- QUIT TO LOBBY, the 4th of the pause menu's 5 items (RESUME ... QUIT TO DESKTOP), centred at 56 % height
    local function quitButton() return { x = w * 0.5, y = h * 0.562 } end
    -- then the game asks "Are you sure?": YES at 45 % across, 52 % down
    local function yesButton() return { x = w * 0.4505, y = h * 0.523 } end

    -- after a quit: back in the lobby, nothing of the sandbox left, F8 opens the picker (the sandbox reset itself)
    local function checkClean(what, next_)
        T.waitFor(what .. ": back in the lobby", function()
            return game.levelShown("Lobby") and not game.pauseMenuOpen() and #shownScreens() == 0
        end, 60000, function()
            T.later(3000, function()
                local left = shownScreens()
                T.check(#left == 0, what .. ": no sandbox screen is left (" .. table.concat(left, ", ") .. ")")
                T.check(living() == 0, what .. ": no unit is left (" .. living() .. ")")
                local pawn = game.pawn()
                T.check(not pawn.bHidden and not pawn.bIsInvulnerable and pawn.HC.bCanBeEliminated, what .. ": the crab is visible and can be hurt")
                T.check(math.abs(GPS:GetGlobalTimeDilation(game.controller()) - 1) < 0.01, what .. ": time runs at normal speed")
                T.check(not game.controller().bShowMouseCursor, what .. ": the mouse is back with the game")
                T.pressUntil("F8", what .. ": F8 opens the picker again", function() return ui.findShown("Picker") end, 6000, next_)
            end)
        end)
    end
    -- Esc, and QUIT TO LOBBY once the game's menu is open; then(opened) - false if the menu never opened
    local function quit(what, then_)
        T.press("ESC")
        local waited = 0
        local function poll()
            if game.pauseMenuOpen() then
                -- QUIT TO LOBBY, then YES in the game's "Are you sure?" (the mouse rests on each button first)
                T.later(1000, function()
                    T.shot(what .. "-menu")
                    T.moveTo(quitButton().x, quitButton().y)
                    T.later(800, function()
                        T.press("CLICK")
                        T.later(2000, function()
                            T.shot(what .. "-sure")
                            T.moveTo(yesButton().x, yesButton().y)
                            T.later(800, function()
                                T.press("CLICK")
                                then_(true)
                            end)
                        end)
                    end)
                end)
                return
            end
            waited = waited + 250
            if waited >= 5000 then return then_(false) end
            T.later(250, poll)
        end
        T.later(250, poll)
    end

    local function part3()
        -- 3. MAKE ALL PICTURES: the first two islands without a picture are taken again
        for k = 1, 2 do os.remove(pictures.path("islands", islands.all[k].short)) end
        local first = islands.all[1].short
        local P = picker.layout(w, h, "Tropical")
        T.check(P.makeAll ~= nil, "the picker has MAKE ALL PICTURES")
        -- (the open picker was drawn with every picture there: closed and opened again, it has the button)
        T.press("F8")
        T.later(2000, function()
        T.pressUntil("F8", "the picker opens again", function() return ui.findShown("Picker") end, 6000, function()
        T.later(1500, function() click(P.makeAll) end)
        T.waitFor("the run reaches its first island", function() return ui.findShown("Photos") and game.levelShown(first) end, 60000, function()
            T.later(1000, function()
                quit("make-all", function(opened)
                    local function after()
                        local has = pictures.has("islands", first)
                        T.check(not has or pictures.texture("islands", first) ~= nil, "no half-made picture: " .. first .. " is "
                            .. (has and "a whole picture" or "not there"))
                        T.check(not ui.findShown("Photos"), "the pictures bar is gone")
                        T.later(1500, function()
                            if ui.findShown("Picker") then T.press("F8") end
                            T.later(2000, T.done)
                        end)
                    end
                    if opened then return checkClean("quit during MAKE ALL", after) end
                    T.log("the game's menu did not open during MAKE ALL: Esc only stops the run")
                    T.waitFor("Esc ends the run in the lobby", function() return game.inLobby() and ui.findShown("Picker") and not ui.findShown("Photos") end, 90000, function()
                        T.check(true, "Esc ends the MAKE ALL run in the lobby with the picker open")
                        after()
                    end)
                end)
            end)
        end)
        end)
        end)
    end

    local function part2()
        -- 2. during a trip
        click(picker.layout(w, h, T.biome).maps[T.island])
        T.waitFor("the trip starts", function() return not ui.findShown("Picker") end, 10000, function()
            T.press("F8")
            T.later(1500, function()
                T.check(not ui.findShown("Picker"), "F8 during a trip does nothing")
                quit("trip", function(opened)
                    if opened then
                        return checkClean("quit during a trip", part3)
                    end
                    T.log("the game's menu did not open during the trip")
                    T.waitFor("the trip ends on the setup screen", function() return ui.findShown("Setup") end, 40000, function()
                        T.check(true, "Esc during a trip: the trip still ends on the setup screen")
                        T.later(2000, function()
                            if game.pauseMenuOpen() then T.press("ESC") end
                            T.later(1500, function()
                                click(setup.layout(w, h, "Easy").leave)
                                T.waitFor("the lobby", function() return game.levelShown("Lobby") and not ui.findShown("Setup") end, 40000, function()
                                    T.later(2000, function()
                                        T.pressUntil("F8", "F8 opens the picker after the trip", function() return ui.findShown("Picker") end, 6000, part3)
                                    end)
                                end)
                            end)
                        end)
                    end)
                end)
            end)
        end)
    end

    T.later(1500, function()
        T.pressUntil("F8", "F8 opens the picker", function() return ui.findShown("Picker") end, 5000, function()
            w, h = viewport()
            click(picker.layout(w, h, T.biome).maps[T.island])
            T.waitFor("the setup screen", function() return ui.findShown("Setup") end, 40000, function()
                T.later(2000, function()
                    -- 1. in a battle
                    local E, M = setup.layout(w, h, "Easy"), setup.layout(w, h, "Medium")
                    click(E.tabs.Easy) click(E.units.Crab) click(E.red)
                    for _, p in ipairs({ { 0.38, 0.58 }, { 0.43, 0.63 }, { 0.35, 0.65 } }) do moveTo(w * p[1], h * p[2]) T.press("CLICK") end
                    click(M.tabs.Medium) click(M.units.Ant) click(M.blue)
                    for _, p in ipairs({ { 0.60, 0.60 }, { 0.65, 0.57 }, { 0.62, 0.65 } }) do moveTo(w * p[1], h * p[2]) T.press("CLICK") end
                    T.later(6000, function()
                        click(E.start)
                        T.waitFor("the battle HUD", function() return ui.findShown("HUD") end, 10000, function()
                            T.later(3000, function()
                                T.check(living() > 0, "the battle is on (" .. living() .. " units)")
                                T.press("F8")
                                T.later(2000, function()
                                    T.check(not ui.findShown("Picker") and ui.findShown("HUD"), "F8 in a battle does nothing")
                                    quit("battle", function(opened)
                                        T.check(opened, "Esc in a battle opens the game's menu")
                                        if not opened then return T.done() end
                                        checkClean("quit in a battle", part2)
                                    end)
                                end)
                            end)
                        end)
                    end)
                end)
            end)
        end)
    end)
end
