-- Settings (windowed): a broken settings file gives the defaults, a saved value survives a reload, and the
-- installed mod's settings panel (gear button on the setup screen) changes and saves the fly speed (a click, then a drag along the bar).
return function(T)
    local ui, picker, setup, game = T.require("ui"), T.require("picker"), T.require("setup"), T.require("game")
    local here = (debug.getinfo(1, "S").source or ""):gsub("^@", ""):gsub("\\", "/"):match("^(.*)/SandboxTest/")
    local file = here .. "/TACS/Scripts/settings.txt"
    local function fresh()
        package.loaded.settings = nil
        return require("settings")
    end
    -- a modifier's saved switch (its key exists once modifiers.lua defines it)
    local function modOn(key)
        fresh()
        package.loaded.modifiers = nil
        local mods = require("modifiers")
        for _, m in ipairs(mods.list) do if m.key == key then return mods.isOn(m) end end
    end

    local f = io.open(file, "w") f:write("this is not = a settings file\n\0\0garbage") f:close()
    local settings = fresh()
    T.check(settings.get("turnSpeed") == 0.6, "a broken file gives the default turn speed (" .. tostring(settings.get("turnSpeed")) .. ")")
    T.check(settings.get("flySpeed") == 3000, "a broken file gives the default fly speed")
    os.remove(file)
    settings = fresh()
    T.check(settings.get("flySpeed") == 3000, "a missing file gives the default fly speed")
    settings.set("flySpeed", 5000)
    T.check(fresh().get("flySpeed") == 5000, "a saved fly speed survives a reload")
    os.remove(file)
    -- strength (Strength menu) and rules (Rules panel)
    f = io.open(file, "w") f:write("turnSpeed=0.6\nflySpeed=3000\n") f:close()
    settings = fresh()
    T.check(settings.get("strengthIsland") == 1 and settings.get("strengthNightmare") == 0 and settings.get("strengthUltraChaos") == 0
        and settings.get("strengthImpossible") == 0, "a file from before the Strength menu gives island 1, no modifiers")
    T.check(settings.get("timeLimit") == 0 and settings.get("battleSpeed") == 1, "...and time limit Off, battle speed 1x")
    local function freshModifiers()
        package.loaded.modifiers = nil
        return require("modifiers")
    end
    local mods = freshModifiers()
    local anyOn = false
    for _, m in ipairs(mods.list) do if mods.isOn(m) then anyOn = true end end
    T.check(#mods.list == 18 and not anyOn, "...and all 18 challenge modifiers off")
    mods.set(mods.list[1], true)
    settings = fresh()
    mods = freshModifiers()
    T.check(mods.isOn(mods.list[1]) and #mods.active() == 1, "a switched-on modifier survives a reload")
    for _, bad in ipairs({ "-5", "abc", "0", "2.7" }) do
        f = io.open(file, "w") f:write("strengthIsland=" .. bad .. "\n") f:close()
        local v = fresh().get("strengthIsland")
        T.check(v == math.floor(v) and v >= 1 and (bad ~= "2.7" or v == 2), string.format("strengthIsland=%s gives island %s", bad, tostring(v)))
    end
    settings = fresh()
    settings.set("strengthIsland", 140)
    settings.set("strengthNightmare", 1)
    settings.set("timeLimit", 120)
    settings.set("battleSpeed", 0.5)
    settings = fresh()
    T.check(settings.get("strengthIsland") == 140 and settings.get("strengthNightmare") == 1, "a saved strength survives a reload")
    T.check(settings.get("timeLimit") == 120 and settings.get("battleSpeed") == 0.5, "saved rules survive a reload")
    settings.set("timeLimit", 45)
    settings.set("battleSpeed", 3)
    T.check(fresh().get("timeLimit") == 60 and fresh().get("battleSpeed") == 2, "rules snap to their choices (45 s -> 1 min, 3x -> 2x)")
    os.remove(file)

    local viewport = T.viewport
    local moveTo = T.moveTo
    local click = T.click
    -- clicks each { spot, done() } in turn, clicking a spot again (up to 3 times) until done() holds: the
    -- runner's input arrives a second or two late, and a click can land before a panel is ready
    local function clickSteps(steps, next_)
        local i, tries = 1, 0
        local function step()
            local s0 = steps[i]
            if not s0 then return next_() end
            click(s0[1])
            tries = tries + 1
            local waited = 0
            local function poll()
                if s0[2]() then i, tries = i + 1, 0 return step() end
                waited = waited + 250
                if waited < 3000 then return T.later(250, poll) end
                if tries < 3 then return step() end
                i, tries = i + 1, 0 -- (give up on it; the check after says what was not saved)
                step()
            end
            T.later(250, poll)
        end
        step()
    end
    T.later(1500, function()
        T.pressUntil("F8", "F8 opens the picker", function() return ui.findShown("Picker") end, 5000, function()
            local w, h = viewport()
            click(picker.layout(w, h, T.biome).maps[T.island])
            T.waitFor("the setup screen", function() return ui.findShown("Setup") end, 40000, function()
                T.later(2000, function()
                    local L = setup.layout(w, h, "Easy")
                    click(L.gear)
                    T.waitFor("the settings panel", function() return ui.findShown("Settings") end, 5000, function()
                        T.check(true, "the gear opens the settings panel")
                        local bar = L.flyBar
                        click({ x = bar.x + bar.w * 0.95, y = bar.y })
                        T.waitFor("a high fly speed saved", function() return fresh().get("flySpeed") > 6000 end, 8000, function()
                            T.check(true, "clicking near the right end of the fly speed bar saves a high speed (" .. tostring(fresh().get("flySpeed")) .. ")")
                            T.shot("settings")
                            -- dragging along the bar (button held from the right end to the left end) saves a low speed
                            moveTo(bar.x + bar.w * 0.95, bar.y)
                            T.press(string.format("DRAG %d %d", math.floor(bar.x + bar.w * 0.05), math.floor(bar.y)))
                            T.waitFor("a low fly speed saved by dragging", function() return fresh().get("flySpeed") < 2000 end, 8000, function()
                            T.check(true, "dragging the fly speed bar to its left end saves a low speed (" .. tostring(fresh().get("flySpeed")) .. ")")
                            T.later(2000, function()
                                click(L.settingsClose)
                                T.waitFor("panel closed", function() return not ui.findShown("Settings") end, 5000, function()
                                    T.check(true, "Close hides the settings panel")
                                    T.check(ui.findShown("Setup"), "the setup screen is still up")
                                    -- the Rules panel: 2 minutes and 0.5x, saved at once
                                    click(L.rules)
                                    T.waitFor("the Rules panel", function() return L.rulesItems and true end, 1000, function()
                                        T.later(1200, function()
                                            clickSteps({ { L.rulesItems["time:120"], function() return fresh().get("timeLimit") == 120 end },
                                                { L.rulesItems["speed:0.5"], function() return fresh().get("battleSpeed") == 0.5 end } }, function()
                                                T.waitFor("rules saved", function() return fresh().get("timeLimit") == 120 and fresh().get("battleSpeed") == 0.5 end, 8000, function()
                                                    T.check(true, "the Rules panel saves a 2-minute limit and 0.5x speed")
                                                    -- its MODIFIERS switches: saved at once, the panel stays open
                                                    click(L.rulesItems["mod:modThickSkin"])
                                                    T.later(900, function()
                                                        click(L.rulesItems["mod:modHeavy"])
                                                        T.waitFor("modifiers saved", function() return modOn("modThickSkin") and modOn("modHeavy") end, 8000, function()
                                                            T.check(true, "the MODIFIERS switches are saved at once")
                                                            T.shot("rules")
                                                            click(L.rulesItems["mod:modThickSkin"])
                                                            T.later(900, function()
                                                                click(L.rulesItems["mod:modHeavy"])
                                                                T.waitFor("modifiers off", function() return not modOn("modThickSkin") and not modOn("modHeavy") end, 8000, function()
                                                                    T.check(true, "clicked again, they switch off (so the panel stayed open: a click outside it would close it)")
                                                                    click(L.rules)
                                                    T.later(1500, function()
                                                        click(L.leave)
                                                        T.waitFor("lobby", function() return game.levelShown("Lobby") and not ui.findShown("Setup") end, 40000, function()
                                                            os.remove(file)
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
                        end)
                    end)
                end)
            end)
        end)
    end)
end
