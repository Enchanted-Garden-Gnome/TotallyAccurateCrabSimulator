-- Input scenario (windowed): Esc on the setup screen (the game's own pause menu) and Esc again must leave the
-- sandbox usable: cursor shown, setup screen up, and a click still places a unit.
return function(T)
    local ui, picker, setup, game = T.require("ui"), T.require("picker"), T.require("setup"), T.require("game")
    local viewport = T.viewport
    local moveTo = T.moveTo
    local click = T.click
    local function placed()
        local n = 0
        for _, a in ipairs(FindAllOf("SkeletalMeshActor") or {}) do if a:IsValid() and a:HasAuthority() then n = n + 1 end end
        return n
    end
    T.later(1500, function()
        T.pressUntil("F8", "F8 opens the picker", function() return ui.findShown("Picker") end, 5000, function()
            local w, h = viewport()
            click(picker.layout(w, h, T.biome).maps[T.island])
            T.waitFor("the setup screen", function() return ui.findShown("Setup") end, 40000, function()
                T.later(2000, function()
                    -- with the Buff menu open, the same Esc closes it (the screen is rebuilt) and opens the game's menu
                    click(setup.layout(w, h, "Easy").buff)
                    T.later(1500, function()
                    T.press("ESC")
                    T.later(2500, function()
                        T.check(not ui.findShown("Setup"), "with the game's menu open the setup screen is hidden")
                        T.shot("escape-menu")
                        T.press("ESC")
                        T.later(2500, function()
                            T.shot("escape-after")
                            T.check(game.controller().bShowMouseCursor, "after Esc, Esc the mouse cursor is shown")
                            T.check(ui.findShown("Setup"), "the setup screen is still up")
                            local before = placed()
                            moveTo(w * 0.40, h * 0.60) T.press("CLICK")
                            T.waitFor("a click still places a unit", function() return placed() == before + 1 end, 8000, function()
                                T.check(true, "a click still places a unit")
                                click(setup.layout(w, h, "Easy").leave)
                                T.waitFor("back in the lobby", function() return game.levelShown("Lobby") and not ui.findShown("Setup") end, 40000, function()
                                    T.later(2000, function()
                                        local pawn = game.pawn()
                                        T.check(not pawn.bIsInvulnerable and pawn.HC.bCanBeEliminated, "the crab can be hurt again in the lobby")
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
