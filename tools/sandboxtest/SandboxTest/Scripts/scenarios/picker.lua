-- Input scenario (windowed): F8 opens the island picker, a tab click switches biome, Esc closes it, and
-- clicking a map takes the crab to that island. Drives the installed mod only with real input.
return function(T)
    local ui, picker, game = T.require("ui"), T.require("picker"), T.require("game")
    local viewport = T.viewport
    local function moveTo(p) T.press(string.format("MOVE %d %d", math.floor(p.x), math.floor(p.y))) end
    local function cursor() return game.controller().bShowMouseCursor end
    local function shown() return ui.findShown("Picker") end

    T.later(1500, function()
        T.pressUntil("F8", "F8 opens the picker", shown, 5000, function()
            T.check(cursor(), "the mouse cursor is shown")
            T.shot("picker")
            local w, h = viewport()
            moveTo(picker.layout(w, h, "Arctic").tabs.Arctic)
            T.press("CLICK")
            T.later(2500, function()
                T.shot("picker-arctic")
                T.later(1500, function()
                    T.pressUntil("ESC", "Esc closes the picker", function() return not shown() end, 5000, function()
                        T.check(not cursor(), "the mouse cursor is hidden again")
                        T.pressUntil("F8", "F8 opens it again", shown, 5000, function()
                            local w2, h2 = viewport()
                            moveTo(picker.layout(w2, h2, T.biome).maps[T.island])
                            T.press("CLICK")
                            T.waitFor(T.island .. " visible after clicking it", function() return game.levelShown(T.island) end, 30000, function()
                                T.check(true, "clicking the test island takes the crab to " .. T.island)
                                T.check(not shown(), "the picker closed")
                                T.done()
                            end)
                        end)
                    end)
                end)
            end)
        end)
    end)
end
