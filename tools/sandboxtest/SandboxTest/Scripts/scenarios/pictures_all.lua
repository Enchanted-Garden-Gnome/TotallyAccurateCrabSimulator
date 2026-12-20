-- Input scenario (windowed): MAKE ALL PICTURES in the picker visits the islands without a picture one by one,
-- with only a bar at the top (the game stays in view); STOP ends the run after the current island, back in
-- the lobby with the picker open, and no further island is visited.
return function(T)
    local ui, picker, game, photos = T.require("ui"), T.require("picker"), T.require("game"), T.require("photos")
    local pictures, islands = T.require("pictures"), T.require("islands")
    local viewport = T.viewport
    local click = T.click
    -- (the test cache may hold every island's picture: the first four are taken again)
    for k = 1, 4 do os.remove(pictures.path("islands", islands.all[k].short)) end
    -- the first islands MAKE ALL will visit: the first four without a picture, in islands.all order
    local first = {}
    for _, i in ipairs(islands.all) do
        if not pictures.has("islands", i.short) then first[#first + 1] = i.short end
        if #first == 4 then break end
    end
    local function made(n)
        local c = 0
        for k = 1, n do if pictures.has("islands", first[k]) then c = c + 1 end end
        return c
    end

    T.later(1500, function()
        T.pressUntil("F8", "F8 opens the picker", function() return ui.findShown("Picker") end, 5000, function()
            local w, h = viewport()
            T.check(picker.layout(w, h, "Tropical").makeAll ~= nil, "the picker has a MAKE ALL PICTURES button")
            click(picker.layout(w, h, "Tropical").makeAll)
            T.waitFor("the pictures bar", function() return ui.findShown("Photos") end, 10000, function()
                T.check(not ui.findShown("Picker"), "the picker closes for the run")
                T.later(4000, function() T.shot("progress") end)
                T.waitFor("an island picture", function() return made(1) >= 1 end, 60000, function()
                    T.shot("on-island")
                    T.waitFor("a second island picture", function() return made(3) >= 2 end, 60000, function()
                        click(photos.layout(w, h).stop)
                        T.waitFor("back in the lobby with the picker open", function()
                            return game.inLobby() and ui.findShown("Picker") and not ui.findShown("Photos")
                        end, 60000, function()
                            T.check(true, "STOP ends the run in the lobby with the picker open")
                            T.check(not pictures.has("islands", first[4]), "no island after the current one was visited (" .. first[4] .. ")")
                            T.later(2000, function()
                                T.check(game.inLobby() and ui.findShown("Picker"), "...and it stays there")
                                T.shot("after-stop")
                                T.done()
                            end)
                        end)
                    end)
                end)
            end)
        end)
    end)
end
