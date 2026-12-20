-- Input scenario (windowed): during a real run, F8 does nothing (no picker, the run is not disturbed).
return function(T)
    local ui, game = T.require("ui"), T.require("game")
    local island
    T.run({
        function()
            game.protect()
            for _, p in ipairs(FindAllOf("CrabPortal") or {}) do
                if p:IsValid() and p:GetFullName():find("NewRun", 1, true) then game.pawn():ServerInteract(p) end
            end
        end,
        function()
            T.waitFor("a run starts (island 1)", function() return FindFirstOf("CrabGS").CurrentIsland >= 1 and game.pawn() ~= nil end, 40000, function()
                game.protect()
                island = FindFirstOf("CrabGS").CurrentIsland
                T.later(3000, function()
                    game.protect()
                    T.press("F8")
                    T.later(2500, function()
                        T.check(not ui.findShown("Picker"), "F8 during a run opens nothing")
                        T.check(FindFirstOf("CrabGS").CurrentIsland == island, "the run is undisturbed")
                        T.check(not game.controller().bShowMouseCursor, "no mouse cursor appeared")
                        T.done()
                    end)
                end)
            end)
        end,
    })
end
