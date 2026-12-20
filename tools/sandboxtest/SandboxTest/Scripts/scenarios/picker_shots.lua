-- Input scenario (windowed): screenshots of the island picker, one per biome tab (to look at the picture tiles).
return function(T)
    local ui, picker, game = T.require("ui"), T.require("picker"), T.require("game")
    local viewport = T.viewport
    local click = T.click
    local tabs = { "Tropical", "Arctic", "Desert", "Volcanic", "Special" }
    T.later(1500, function()
        T.pressUntil("F8", "F8 opens the picker", function() return ui.findShown("Picker") end, 5000, function()
            local w, h = viewport()
            local i = 0
            local function nextTab()
                i = i + 1
                if i > #tabs then return T.done() end
                click(picker.layout(w, h, tabs[i]).tabs[tabs[i]])
                T.later(3000, function()
                    T.shot("picker-" .. tabs[i]:lower())
                    T.later(1500, nextTab)
                end)
            end
            nextTab()
        end)
    end)
end
