-- Input scenario (windowed, long: run with TIMEOUT=1800): MAKE ALL PICTURES runs to the end. Every island in
-- islands.lua ends with a picture (or the run says which could not be taken), back in the lobby with the
-- picker open. Used to make the whole set at once (e.g. to look at them all).
return function(T)
    local ui, picker, game = T.require("ui"), T.require("picker"), T.require("game")
    local pictures, islands = T.require("pictures"), T.require("islands")
    local viewport = T.viewport
    local click = T.click
    local function missing()
        local list = {}
        for _, i in ipairs(islands.all) do if not pictures.has("islands", i.short) then list[#list + 1] = i.short end end
        return list
    end
    T.later(1500, function()
        T.pressUntil("F8", "F8 opens the picker", function() return ui.findShown("Picker") end, 5000, function()
            local w, h = viewport()
            local p = picker.layout(w, h, "Tropical").makeAll
            if not p then
                T.check(#missing() == 0, "every island already has a picture")
                return T.done()
            end
            click(p)
            T.waitFor("the pictures bar", function() return ui.findShown("Photos") end, 10000, function()
                T.waitFor("the run to end", function()
                    return not ui.findShown("Photos") and ui.findShown("Picker") and game.inLobby()
                end, 1700000, function()
                    local left = missing()
                    T.check(#left == 0, string.format("every island has a picture (%d without: %s)", #left, table.concat(left, ", ")))
                    T.done()
                end)
            end)
        end)
    end)
end
