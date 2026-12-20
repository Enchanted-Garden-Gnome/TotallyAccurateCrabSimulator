-- Input scenario (windowed): saving and loading through the installed mod's own screens. SAVE with no units
-- is refused; SAVE writes a save; LOAD lists it; DELETE asks "SURE?" and deletes; from the lobby the picker's
-- SAVED tab loads a save (travelling to its island, armies back); LOAD on the same island replaces the units.
return function(T)
    local ui, picker, setup, game, saves = T.require("ui"), T.require("picker"), T.require("setup"), T.require("game"), T.require("saves")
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
    local start = #saves.list()
    local w, h, E

    T.later(1500, function()
        T.pressUntil("F8", "F8 opens the picker", function() return ui.findShown("Picker") end, 5000, function()
            w, h = viewport()
            E = setup.layout(w, h, "Easy")
            click(picker.layout(w, h, T.biome).maps[T.island])
            T.waitFor("the setup screen", function() return ui.findShown("Setup") end, 40000, function() T.later(2500, function()
                -- 1. nothing placed: SAVE writes nothing
                click(E.save)
                T.later(3000, function()
                    T.check(#saves.list() == start, "SAVE with no units placed writes nothing")
                    click(E.tabs.Easy) click(E.units.Crab) click(E.red)
                    for _, p in ipairs({ { 0.40, 0.58 }, { 0.44, 0.62 } }) do moveTo(w * p[1], h * p[2]) T.press("CLICK") end
                    click(E.blue)
                    for _, p in ipairs({ { 0.58, 0.58 }, { 0.62, 0.62 } }) do moveTo(w * p[1], h * p[2]) T.press("CLICK") end
                    T.waitFor("2 red and 2 blue", function() return shownText("Setup", "RED%s+2.-BLUE%s+2") ~= nil end, 20000, function()
                        -- 2. SAVE, LOAD lists it, DELETE asks and deletes
                        click(E.save)
                        T.waitFor("a save", function() return #saves.list() == start + 1 end, 8000, function()
                            T.check(true, "SAVE writes a save (" .. saves.list()[1].label .. ")")
                            click(E.load)
                            T.waitFor("the list", function() return shownText("Setup", "vs 2") ~= nil end, 8000, function()
                                T.check(true, "LOAD lists it")
                                click(E.savesRows[1].delete)
                                T.waitFor("SURE?", function() return shownText("Setup", "^SURE%?$") ~= nil end, 8000, function()
                                    T.check(#saves.list() == start + 1, "DELETE asks first (nothing deleted yet)")
                                    click(E.savesRows[1].delete)
                                    T.waitFor("deleted", function() return #saves.list() == start end, 8000, function()
                                        T.check(true, "a second click deletes it")
                                        -- 3. with the Tropical sunset look, save again; from the lobby, the picker's SAVED tab loads it
                                        click(E.look)
                                        click(E.lookItems[1])
                                        T.waitFor("the sunset look", function() return shownText("Setup", "^LOOK: TROPICAL SUNSET$") ~= nil end, 8000, function()
                                        click(E.save)
                                        T.waitFor("saved again", function() return #saves.list() == start + 1 end, 8000, function()
                                            local file = saves.list()[1].file
                                            -- (no panel is open here: choosing the look closed the LOAD panel)
                                            click(E.leave)
                                            T.waitFor("the lobby", function() return game.levelShown("Lobby") and not ui.findShown("Setup") end, 40000, function() T.later(2500, function()
                                                T.pressUntil("F8", "F8 opens the picker again", function() return ui.findShown("Picker") end, 5000, function()
                                                    local P = picker.layout(w, h, "SAVED")
                                                    click(P.tabs.SAVED)
                                                    T.waitFor("the SAVED tab", function() return shownText("Picker", "vs 2") ~= nil end, 8000, function()
                                                        T.check(true, "the picker's SAVED tab lists the save")
                                                        click(P.savesRows[1].load)
                                                        T.waitFor("loaded from the lobby", function() return ui.findShown("Setup") and shownText("Setup", "RED%s+2.-BLUE%s+2") ~= nil end, 50000, function()
                                                            T.check(game.levelShown(T.island), "loading from the lobby travels to the save's island and puts both armies back")
                                                            T.check(shownText("Setup", "^LOOK: TROPICAL SUNSET$") ~= nil, "...and the Look button names the save's look (" ..
                                                                tostring(shownText("Setup", "^LOOK: ")) .. ")")
                                                            -- 4. LOAD on the same island replaces the units
                                                            T.later(2000, function()
                                                                click(E.load)
                                                                T.waitFor("the list again", function() return shownText("Setup", "vs 2") ~= nil end, 8000, function()
                                                                    click(E.savesRows[1].load)
                                                                    T.later(4000, function()
                                                                        T.check(shownText("Setup", "RED%s+2.-BLUE%s+2") ~= nil, "loading on the same island replaces the units (still 2 and 2)")
                                                                        saves.delete(file)
                                                                        click(E.leave)
                                                                        T.waitFor("back in the lobby", function() return game.levelShown("Lobby") and not ui.findShown("Setup") end, 40000, function()
                                                                            -- 5. a save that cannot be loaded (its island is unknown): the
                                                                            -- notice, and one F8 opens the picker again
                                                                            local bad = saves.write({ island = "No_Such_Island", look = 0, units = {
                                                                                { team = "red", id = "Crab", buff = 0, strength = { island = 1 }, x = 0, y = 0, z = 0, yaw = 0 } } })
                                                                            T.later(2500, function()
                                                                            T.pressUntil("F8", "F8 opens the picker for the bad save", function() return ui.findShown("Picker") end, 5000, function()
                                                                                click(picker.layout(w, h, "SAVED").tabs.SAVED)
                                                                                T.waitFor("the bad save listed", function() return shownText("Picker", "No_Such_Island") ~= nil end, 8000, function()
                                                                                    click(picker.layout(w, h, "SAVED").savesRows[1].load)
                                                                                    T.waitFor("the picker closed", function() return not ui.findShown("Picker") end, 8000, function()
                                                                                        T.later(1500, function()
                                                                                            T.press("F8")
                                                                                            T.later(3000, function()
                                                                                                T.check(ui.findShown("Picker"), "after a save that cannot be loaded, one F8 opens the picker again")
                                                                                                saves.delete(bad)
                                                                                                if ui.findShown("Picker") then T.press("F8") end
                                                                                                T.later(2000, T.done)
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
                                            end) end)
                                        end)
                                        end)
                                    end)
                                end)
                            end)
                        end)
                    end)
                end)
            end) end)
        end)
    end)
end
