-- Input scenario (windowed): the results that come up while the game's menu is open stay hidden behind it,
-- and show once the menu is closed.
return function(T)
    local ui, picker, setup, game = T.require("ui"), T.require("picker"), T.require("setup"), T.require("game")
    local viewport = T.viewport
    local moveTo = T.moveTo
    local click = T.click
    T.later(1500, function()
        T.pressUntil("F8", "F8 opens the picker", function() return ui.findShown("Picker") end, 5000, function()
            local w, h = viewport()
            click(picker.layout(w, h, T.biome).maps[T.island])
            T.waitFor("the setup screen", function() return ui.findShown("Setup") end, 40000, function()
                T.later(2000, function()
                    local E = setup.layout(w, h, "Easy")
                    click(E.units.Crab) click(E.red) moveTo(w * 0.42, h * 0.60) T.press("CLICK")
                    click(E.blue) moveTo(w * 0.47, h * 0.60) T.press("CLICK")
                    T.later(4000, function()
                        click(E.start)
                        T.waitFor("the winner splash", function() return ui.findShown("Splash") end, 90000, function()
                            T.press("ESC") -- the game's menu opens during the splash; the results come up behind it
                            T.later(5000, function()
                                T.shot("pause-results")
                                T.check(game.pauseMenuOpen(), "the game's menu is open")
                                T.check(not ui.findShown("Results"), "the results came up hidden behind the game's menu")
                                T.later(2000, function()
                                    T.press("ESC")
                                    T.waitFor("the results show", function() return ui.findShown("Results") end, 5000, function()
                                        T.check(true, "closing the menu shows the results")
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
end
