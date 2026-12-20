-- Input scenario (windowed): a whole battle with real input only. F8, the test island (T.island), place 3 red Crabs
-- and 3 blue Ants, Start, wait for the results, Leave; the crab is back in the lobby and stands.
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

    T.later(1500, function()
        T.pressUntil("F8", "F8 opens the picker", function() return ui.findShown("Picker") end, 5000, function()
            local w, h = viewport()
            local P = picker.layout(w, h, T.biome)
            click(P.tabs.Tropical) click(P.maps[T.island])
            T.waitFor("the setup screen", function() return ui.findShown("Setup") end, 40000, function()
                T.later(2000, function()
                    local E, M = setup.layout(w, h, "Easy"), setup.layout(w, h, "Medium")
                    click(E.tabs.Easy) click(E.units.Crab) click(E.red)
                    for _, p in ipairs({ { 0.38, 0.58 }, { 0.43, 0.63 }, { 0.35, 0.65 } }) do moveTo(w * p[1], h * p[2]) T.press("CLICK") end
                    click(M.tabs.Medium) click(M.units.Ant) click(M.blue)
                    for _, p in ipairs({ { 0.60, 0.60 }, { 0.65, 0.57 }, { 0.62, 0.65 } }) do moveTo(w * p[1], h * p[2]) T.press("CLICK") end
                    T.waitFor("3 red and 3 blue placed", function() return shownText("Setup", "RED%s+3.-BLUE%s+3") ~= nil end, 30000, function()
                        T.check(true, "3 red Crabs and 3 blue Ants placed by clicking")
                        T.shot("playthrough-setup")
                        click(E.start)
                        T.waitFor("the battle HUD", function() return ui.findShown("HUD") end, 10000, function()
                            T.check(true, "Start begins the battle (HUD shown)")
                            T.later(2000, function() T.shot("playthrough-battle") end)
                            T.waitFor("the results", function() return ui.findShown("Results") end, 120000, function()
                                local title = shownText("Results", "WINS") or shownText("Results", "NO WINNER")
                                T.check(title ~= nil, "the results screen names the outcome (" .. tostring(title) .. ")")
                                T.shot("playthrough-results")
                                click(results.layout(w, h).leave)
                                T.waitFor("back in the lobby", function() return game.levelShown("Lobby") and not ui.findShown("Results") end, 40000, function()
                                    T.later(2500, function()
                                        local a = game.pawn():K2_GetActorLocation()
                                        T.later(2000, function()
                                            local b = game.pawn():K2_GetActorLocation()
                                            T.check(math.abs(a.Z - b.Z) < 30 and not game.pawn().bHidden, "the crab stands in the lobby, visible")
                                            T.check(not game.controller().bShowMouseCursor, "the mouse is back with the game")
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
end
