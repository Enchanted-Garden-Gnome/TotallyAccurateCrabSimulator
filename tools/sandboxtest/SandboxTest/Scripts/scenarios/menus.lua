-- Input scenario (windowed): the setup screen makes the team obvious, the Buff menu gives placed units a buff
-- (and refuses a banned one), the Look menu changes the island's look, and leaving restores the lobby's.
return function(T)
    local ui, picker, setup, game = T.require("ui"), T.require("picker"), T.require("setup"), T.require("game")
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
    -- buff labels standing over placed units
    local function labels(word)
        local n = 0
        for _, c in ipairs(FindAllOf("TextRenderComponent") or {}) do
            if c:IsValid() and c:GetOwner():HasAuthority() and c.Text:ToString():upper():find(word, 1, true) then n = n + 1 end
        end
        return n
    end
    local lobbyLook = FindFirstOf("CrabLM").LightingPresetIndex

    -- Strength menu: +10, +1 and Nightmare give island 12 with Nightmare; two units placed in a row get it; the
    -- choice is still there after leaving the island and coming back.
    local function strengthSteps(L, w, h)
        T.check(shownText("Setup", "^STRENGTH: ISLAND 1$") ~= nil, "Strength starts at island 1")
        click(L.strength)
        T.waitFor("the Strength panel", function() return shownText("Setup", "^NIGHTMARE$") end, 5000, function()
            T.check(true, "the Strength button opens its panel")
            click(L.strengthItems.plus10)
            T.later(800, function()
                click(L.strengthItems.plus1)
                T.later(800, function()
                    click(L.strengthItems.nightmare)
                    T.waitFor("island 12 nightmare", function() return shownText("Setup", "^STRENGTH: ISLAND 12 · NIGHTMARE$") end, 5000, function()
                        T.check(shownText("Setup", "^ULTRA CHAOS$") ~= nil, "...and the panel stays open while you change it")
                        T.shot("menus-strength")
                        click(L.strength)
                        T.later(1000, function()
                            moveTo(w * 0.53, h * 0.58) T.press("CLICK")
                            T.later(1200, function()
                                moveTo(w * 0.58, h * 0.62) T.press("CLICK")
                                T.waitFor("two strong crabs", function() return labels("I12 NM") == 2 end, 8000, function()
                                    T.check(true, "two units placed in a row both get the strength (labels I12 NM)")
                                    click(L.leave)
                                    T.waitFor("lobby", function() return game.levelShown("Lobby") and not ui.findShown("Setup") end, 40000, function()
                                        T.later(2000, function()
                                            T.check(FindFirstOf("CrabLM").LightingPresetIndex == lobbyLook, "back in the lobby, its own look is back")
                                            T.check(labels("ANGERED") == 0 and labels("I12") == 0, "no labels are left behind")
                                            T.pressUntil("F8", "F8 opens the picker again", function() return ui.findShown("Picker") end, 5000, function()
                                                click(picker.layout(w, h, T.biome).maps[T.island])
                                                T.waitFor("the setup screen again", function() return ui.findShown("Setup") end, 40000, function()
                                                    T.later(2000, function()
                                                        T.check(shownText("Setup", "^STRENGTH: ISLAND 12 · NIGHTMARE$") ~= nil, "back on an island, Strength keeps the last choice")
                                                        click(L.leave)
                                                        T.waitFor("lobby again", function() return game.levelShown("Lobby") and not ui.findShown("Setup") end, 40000, function()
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
    end

    T.later(1500, function()
        T.pressUntil("F8", "F8 opens the picker", function() return ui.findShown("Picker") end, 5000, function()
            local w, h = viewport()
            click(picker.layout(w, h, T.biome).maps[T.island])
            T.waitFor("the setup screen", function() return ui.findShown("Setup") end, 40000, function()
                T.later(2000, function()
                    local L = setup.layout(w, h, "Easy")
                    T.check(shownText("Setup", "^BUFF: NONE$") ~= nil, "the Buff menu starts at None")
                    click(L.blue)
                    T.later(1500, function()
                        T.check(shownText("Setup", "^PLACING") == nil, "there is no 'Placing for' strip")
                        T.shot("menus-blue")
                        click(L.red)
                        T.later(1500, function()
                            click(L.buff)
                            T.later(1000, function()
                                click(L.buffItems[6])
                                T.waitFor("angered", function() return shownText("Setup", "^BUFF: ANGERED$") end, 5000, function()
                                    T.check(true, "picking Angered shows on the button")
                                    click(L.units.Crab)
                                    moveTo(w * 0.40, h * 0.60) T.press("CLICK")
                                    T.waitFor("an angered crab", function() return labels("ANGERED") == 1 end, 8000, function()
                                        T.check(true, "a Crab placed with Angered shows the buff over it")
                                        T.shot("menus-buff")
                                        T.later(2000, function()
                                        click(L.buff)
                                        T.later(1000, function()
                                            click(L.buffItems[1])
                                            T.later(1000, function()
                                                moveTo(w * 0.47, h * 0.64) T.press("CLICK")
                                                T.waitFor("second red", function() return shownText("Setup", "RED%s+2") end, 8000, function()
                                                    T.check(labels("SHIELDED") == 0, "a Crab (which can't be Shielded) is placed without the buff")
                                                    click(L.look)
                                                    T.later(1000, function()
                                                        T.shot("menus-look")
                                                        T.later(1500, function()
                                                        click(L.lookItems[9])
                                                        T.waitFor("volcanic night", function() return FindFirstOf("CrabLM").LightingPresetIndex == 9 end, 5000, function()
                                                            T.check(shownText("Setup", "^LOOK: VOLCANIC NIGHT$") ~= nil, "picking Volcanic night changes the look and the button")
                                                            T.shot("menus-volcanic-night")
                                                            T.later(2500, function() strengthSteps(L, w, h) end)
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
