-- Input scenario (windowed): the sandbox flows through the installed mod's own state machine: Start with an
-- empty team is refused, Rematch, End, Edit armies, Change island, Leave. Strength and the rules stay as they
-- were after Edit armies and go back to their defaults on a new island.
return function(T)
    local ui, picker, setup, results, game = T.require("ui"), T.require("picker"), T.require("setup"), T.require("results"), T.require("game")
    local viewport = T.viewport
    local moveTo = T.moveTo
    local click = T.click
    local function shownText(screen, pattern)
        for _, t in ipairs(FindAllOf("TextBlock") or {}) do
            if t:IsValid() then
                local o = t
                for _ = 1, 4 do
                    o = o:GetOuter()
                    if not (o and o:IsValid()) then break end
                    if o:GetFName():ToString():find("^TACS_" .. screen .. "_") then
                        if o:IsInViewport() then
                            local text = t:GetText():ToString()
                            if text:find(pattern) then return text end
                        end
                        break
                    end
                end
            end
        end
    end
    local w, h
    local E, M, R
    local function fresh()
        package.loaded.settings = nil
        return require("settings")
    end

    local function pickArenaC(next_)
        click(picker.layout(w, h, T.biome).maps[T.island])
        T.waitFor("the setup screen", function() return ui.findShown("Setup") end, 40000, function() T.later(2000, next_) end)
    end
    local splashChecked = false
    local function waitResults(next_)
        if not splashChecked then
            splashChecked = true
            -- the first time: the winner splash comes first, then the results, at normal speed again
            T.waitFor("the winner splash", function() return ui.findShown("Splash") or ui.findShown("Results") end, 120000, function()
                T.check(ui.findShown("Splash") and not ui.findShown("Results"), "the battle ends with the winner splash, before the results")
                T.waitFor("the results", function() return ui.findShown("Results") end, 10000, function()
                    local d = StaticFindObject("/Script/Engine.Default__GameplayStatics"):GetGlobalTimeDilation(game.controller())
                    T.check(not ui.findShown("Splash") and math.abs(d - 1) < 0.01, string.format("then the results, at normal speed (%.2f)", d))
                    T.later(1500, next_)
                end)
            end)
            return
        end
        T.waitFor("the results", function() return ui.findShown("Results") end, 120000, function() T.later(1500, next_) end)
    end

    T.later(1500, function()
        T.pressUntil("F8", "F8 opens the picker", function() return ui.findShown("Picker") end, 5000, function()
            w, h = viewport()
            E, M, R = setup.layout(w, h, "Easy"), setup.layout(w, h, "Medium"), results.layout(w, h)
            pickArenaC(function()
                -- a strength and a time limit that Edit armies keeps and a new island resets
                click(E.strength)
                T.later(1000, function() click(E.strengthItems.plus10) end)
                T.later(2000, function() click(E.strength) end)
                T.later(3000, function() click(E.rules) end)
                T.later(4200, function() click(E.rulesItems["time:600"]) end)
                T.later(5200, function() click(E.rules) end)
                T.waitFor("strength and rules set", function()
                    return shownText("Setup", "^STRENGTH: ISLAND 11$") ~= nil and fresh().get("timeLimit") == 600 end, 15000, function()
                click(E.tabs.Easy) click(E.units.Crab) click(E.red)
                for _, p in ipairs({ { 0.38, 0.58 }, { 0.43, 0.63 } }) do moveTo(w * p[1], h * p[2]) T.press("CLICK") end
                T.waitFor("2 red placed", function() return shownText("Setup", "RED%s+2.-BLUE%s+0") ~= nil end, 20000, function()
                    click(E.start)
                    T.later(3000, function()
                        T.check(ui.findShown("Setup") and not ui.findShown("HUD"), "Start with an empty team is refused (setup stays)")
                        click(M.tabs.Medium) click(M.units.Ant) click(M.blue)
                        for _, p in ipairs({ { 0.60, 0.60 }, { 0.65, 0.57 } }) do moveTo(w * p[1], h * p[2]) T.press("CLICK") end
                        T.waitFor("2 blue placed", function() return shownText("Setup", "RED%s+2.-BLUE%s+2") ~= nil end, 20000, function()
                            click(E.start)
                            waitResults(function()
                                T.check(true, "battle 1 reached the results")
                                click(R.rematch)
                                T.waitFor("rematch HUD", function() return ui.findShown("HUD") end, 15000, function()
                                    T.check(true, "Rematch starts the same battle again")
                                    T.later(1000, function()
                                        click({ x = (1400 + 75) * h / 1080, y = (22 + 25) * h / 1080 }) -- End
                                        waitResults(function()
                                            T.check(shownText("Results", "WINS") or shownText("Results", "NO WINNER"), "End (or the battle) shows results again")
                                            click(R.edit)
                                            T.waitFor("edit: setup", function() return ui.findShown("Setup") end, 15000, function()
                                                T.later(1500, function()
                                                    T.check(shownText("Setup", "RED%s+2.-BLUE%s+2") ~= nil, "Edit armies brings back both armies as placed")
                                                    T.check(shownText("Setup", "^BUFF: NONE$") ~= nil, "after Edit armies the Buff menu is back at None")
                                                    T.check(shownText("Setup", "^STRENGTH: ISLAND 11$") ~= nil and fresh().get("timeLimit") == 600,
                                                        "after Edit armies, Strength and the time limit are as they were")
                                                    moveTo(w * 0.38, h * 0.58)
                                                    T.pressUntil("RCLICK", "after Edit armies, a right click removes a unit brought back", function()
                                                        return shownText("Setup", "RED%s+1.-BLUE%s+2") ~= nil end, 6000, function()
                                                    click(E.start)
                                                    waitResults(function()
                                                        click(R.changeIsland)
                                                        T.waitFor("change island: picker", function() return ui.findShown("Picker") end, 40000, function()
                                                            T.check(game.levelShown("Lobby"), "Change island returns to the lobby's island picker")
                                                            T.later(1500, function()
                                                                pickArenaC(function()
                                                                    T.check(shownText("Setup", "RED%s+0.-BLUE%s+0") ~= nil, "the new island starts with no units")
                                                                    T.check(shownText("Setup", "^STRENGTH: ISLAND 1$") ~= nil, "the new island starts Strength back at island 1")
                                                                    T.check(fresh().get("timeLimit") == 0 and fresh().get("battleSpeed") == 1,
                                                                        "...and the rules back at their defaults (time limit Off, 1x)")
                                                                    click(E.leave)
                                                                    T.waitFor("lobby", function() return game.levelShown("Lobby") and not ui.findShown("Setup") end, 40000, function()
                                                                        T.later(2000, function()
                                                                            local pawn = game.pawn()
                                                                            T.check(not pawn.bHidden and not pawn.bIsInvulnerable, "back in the lobby, crab visible and normal")
                                                                            T.done()
                                                                        end)
                                                                    end)
                                                                end)
                                                            end)
                                                        end)
                                                    end)
                                                    end)
                                                end)
                                            end)
                                        end)
                                    end)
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
