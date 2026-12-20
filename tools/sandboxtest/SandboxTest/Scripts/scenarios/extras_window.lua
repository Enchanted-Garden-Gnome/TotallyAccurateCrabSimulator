-- Input scenario (windowed): battle extras through the installed mod's own screens and keys.
--   The game's HUD is hidden on the island and back in the lobby; Swap sides trades the armies; in a battle the
--   Pause button and Space pause, 1-5 set the speed, C the cinematic camera, V its next shot, a click on a unit follows it; the
--   health bars take their team's colour; the kill feed shows deaths.
return function(T)
    local ui, picker, setup, results, game, gamehud = T.require("ui"), T.require("picker"), T.require("setup"),
        T.require("results"), T.require("game"), T.require("gamehud")
    local GPS = StaticFindObject("/Script/Engine.Default__GameplayStatics")
    local function dilation() return GPS:GetGlobalTimeDilation(game.controller()) end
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
    -- the colours of the live units' health bars: { red = n, blue = n, other = n }
    local function barColours()
        local out = { red = 0, blue = 0, other = 0 }
        for _, e in ipairs(FindAllOf("CrabEnemyC") or {}) do
            if e:IsValid() and not e.bIsEliminated and e:HasAuthority() then
                pcall(function()
                    local w = e.HealthBarWC:GetUserWidgetObject()
                    local c = w.HealthBar.FillColorAndOpacity
                    if c.R > 0.8 and c.B < 0.2 then out.red = out.red + 1
                    elseif c.B > 0.8 and c.R < 0.2 then out.blue = out.blue + 1
                    else out.other = out.other + 1 end
                end)
            end
        end
        return out
    end
    local w, h, E, R
    local function guard(on)
        for _, e in ipairs(FindAllOf("CrabEnemyC") or {}) do
            if e:IsValid() and e:HasAuthority() and not e.bIsEliminated then e.bIsInvulnerable = on end
        end
    end
    local function hudButton(x, y, bw, bh) return { x = (x + bw / 2) * h / 1080, y = (y + bh / 2) * h / 1080 } end

    T.later(1500, function()
        T.check(gamehud.anyShown(), "the game's HUD shows in the lobby")
        T.pressUntil("F8", "F8 opens the picker", function() return ui.findShown("Picker") end, 5000, function()
            w, h = viewport()
            E, R = setup.layout(w, h, "Easy"), results.layout(w, h)
            click(picker.layout(w, h, T.biome).maps[T.island])
            T.waitFor("the setup screen", function() return ui.findShown("Setup") end, 40000, function() T.later(2500, function()
                T.check(not gamehud.anyShown(), "the game's HUD is hidden on the island")
                click(E.tabs.Easy) click(E.units.Crab) click(E.red)
                for _, p in ipairs({ { 0.36, 0.58 }, { 0.40, 0.62 }, { 0.44, 0.58 } }) do moveTo(w * p[1], h * p[2]) T.press("CLICK") end
                click(E.blue)
                for _, p in ipairs({ { 0.58, 0.58 }, { 0.62, 0.62 } }) do moveTo(w * p[1], h * p[2]) T.press("CLICK") end
                T.waitFor("3 red and 2 blue", function() return shownText("Setup", "RED%s+3.-BLUE%s+2") ~= nil end, 20000, function()
                    click(E.swap)
                    T.waitFor("swapped", function() return shownText("Setup", "RED%s+2.-BLUE%s+3") ~= nil end, 8000, function()
                        T.check(true, "Swap sides: red 2, blue 3")
                        click(E.start)
                        T.waitFor("the battle HUD", function() return ui.findShown("HUD") end, 15000, function() T.later(1500, function()
                            local bars = barColours()
                            T.check(bars.red >= 1 and bars.blue >= 1 and bars.other == 0,
                                string.format("health bars in team colours (red %d, blue %d, other %d)", bars.red, bars.blue, bars.other))
                            T.check(shownText("HUD", "CLICK A UNIT") ~= nil, "the HUD shows how to watch")
                            guard(true) -- (nobody dies before the kill feed's turn)
                            -- (the runner's input arrives a second or two late: each step waits for its effect)
                            local function expect(what, cond, next_)
                                T.waitFor(what, cond, 10000, function() T.check(true, what) next_() end)
                            end
                            local function near(v) return function() return math.abs(dilation() - v) < 0.01 end end
                            click(hudButton(700, 90, 110, 44)) -- Pause
                            expect("the Pause button pauses", function() return dilation() < 0.001 and shownText("HUD", "^PAUSED$") ~= nil end, function()
                            T.press("SPACE")
                            expect("Space resumes", near(1), function()
                            T.press("4")
                            expect("key 4: 2x", near(2), function()
                            T.press("1")
                            expect("key 1: 0.25x", near(0.25), function()
                            T.press("2")
                            expect("key 2: 0.5x", near(0.5), function()
                            T.press("3")
                            expect("key 3: 1x", near(1), function()
                            T.press("4")
                            expect("key 4 again: 2x", near(2), function()
                            click(hudButton(700 + 110 + 6 + 2 * 82, 90, 76, 44)) -- 1X
                            expect("the 1X button: normal speed", near(1), function()
                            T.press("C")
                            expect("C: the cinematic camera", function() return shownText("HUD", "CINEMATIC CAMERA") ~= nil end, function()
                            T.later(1500, function()
                            T.shot("cinematic")
                            local shot = shownText("HUD", "CINEMATIC CAMERA")
                            T.press("V")
                            expect("V: the next shot (was " .. tostring(shot) .. ")", function()
                                local now = shownText("HUD", "CINEMATIC CAMERA")
                                return now ~= nil and now ~= shot
                            end, function()
                            T.press("C")
                            expect("C again: the free camera", function() return shownText("HUD", "CLICK A UNIT") ~= nil end, function()
                            -- click on a living unit (where it is on screen)
                            local target
                            for _, e in ipairs(FindAllOf("CrabEnemyC") or {}) do
                                if e:IsValid() and e:HasAuthority() and not e.bIsEliminated then target = e break end
                            end
                            local l = target:K2_GetActorLocation()
                            local screen = {}
                            game.controller():ProjectWorldLocationToScreen({ X = l.X, Y = l.Y, Z = l.Z + 60 }, screen, false)
                            click({ x = screen.X, y = screen.Y })
                            expect("a click on a unit follows it", function() return shownText("HUD", "^FOLLOWING ") ~= nil end, function()
                            T.later(1500, function()
                            T.shot("follow")
                            -- one blue unit can die (the rest stay invulnerable): its death shows in the kill feed
                            -- while the battle goes on (when all could die at once, one blast ended the battle,
                            -- and the HUD with it, in the same moment)
                            for _, e in ipairs(FindAllOf("CrabEnemyC") or {}) do
                                if e:IsValid() and e:HasAuthority() and not e.bIsEliminated and e.bIsInvulnerable then
                                    local team = type(TACS_GetTeam) == "function" and TACS_GetTeam(e:GetAddress()) or nil
                                    if team == 2 or team == nil then e.bIsInvulnerable = false break end
                                end
                            end
                            T.press("5") -- 4x, to finish sooner
                            T.waitFor("a kill in the feed", function() return shownText("HUD", "▶") ~= nil end, 60000, function()
                                T.check(true, "the kill feed shows a death")
                                T.shot("killfeed")
                                click(hudButton(1400, 22, 150, 50)) -- End
                                T.waitFor("the results", function() return ui.findShown("Results") end, 30000, function() T.later(1500, function()
                                    T.check(not gamehud.anyShown(), "the game's HUD stays hidden on the results")
                                    click(R.leave)
                                    T.waitFor("lobby", function() return game.levelShown("Lobby") and not ui.findShown("Results") end, 40000, function()
                                        T.later(2500, function()
                                            T.check(gamehud.anyShown(), "the game's HUD is back in the lobby")
                                            T.done()
                                        end)
                                    end)
                                end) end)
                            end)
                            end) end) end) end) end) end) end) end) end) end) end) end) end) end)
                        end) end)
                    end)
                end)
            end) end)
        end)
    end)
end
