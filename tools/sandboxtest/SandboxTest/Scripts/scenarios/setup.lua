-- Input scenario (windowed): on an island, place 3 red Crabs and 2 blue Ants by clicking, remove one with a
-- right click, check the statues stand there, check clicks on the sea and into the sky place nothing, then Leave.
return function(T)
    local ui, picker, setup, game = T.require("ui"), T.require("picker"), T.require("setup"), T.require("game")
    local viewport = T.viewport
    local moveTo = T.moveTo
    local click = T.click
    -- what the player sees: the "RED n · BLUE n" counter on the setup screen
    -- (only text on the setup screen that is on display: the screen is rebuilt on clicks, old copies linger)
    local function onShownSetup(widget)
        local o = widget
        for _ = 1, 4 do
            o = o:GetOuter()
            if not (o and o:IsValid()) then return false end
            if o:GetFName():ToString():find("^TACS_Setup_") then return o:IsInViewport() end
        end
        return false
    end
    local function counter()
        for _, t in ipairs(FindAllOf("TextBlock") or {}) do
            if t:IsValid() and onShownSetup(t) then
                local r, b = t:GetText():ToString():match("RED%s+(%d+).-BLUE%s+(%d+)")
                if r then return tonumber(r), tonumber(b) end
            end
        end
    end
    local function count(n) local r, b = counter() if not r then return -1 end return n == 1 and r or b end
    -- placed units are statues (SkeletalMeshActors with no AI) until the battle starts
    local function statues()
        local n = 0
        for _, a in ipairs(FindAllOf("SkeletalMeshActor") or {}) do if a:IsValid() and a:HasAuthority() then n = n + 1 end end
        return n
    end
    local baseline

    T.later(1500, function()
        T.pressUntil("F8", "F8 opens the picker", function() return ui.findShown("Picker") end, 5000, function()
            local w, h = viewport()
            click(picker.layout(w, h, T.biome).maps[T.island])
            T.waitFor("the setup screen", function() return ui.findShown("Setup") end, 40000, function()
                T.check(true, "choosing an island opens the setup screen there")
                T.later(2000, function()
                    baseline = statues()
                    local L = setup.layout(w, h, "Easy")
                    click(L.tabs.Easy) click(L.units.Crab) click(L.red)
                    local before
                    local reds = { { 0.38, 0.58 }, { 0.43, 0.63 }, { 0.35, 0.65 } }
                    for _, p in ipairs(reds) do moveTo(w * p[1], h * p[2]) T.press("CLICK") end
                    T.waitFor("3 red units", function() return count(1) == 3 end, 15000, function()
                        T.check(true, "three clicks place three red Crabs")
                        T.shot("setup-reds")
                        local M = setup.layout(w, h, "Medium")
                        click(M.tabs.Medium) click(M.units.Ant) click(M.blue)
                        for _, p in ipairs({ { 0.60, 0.60 }, { 0.65, 0.57 } }) do moveTo(w * p[1], h * p[2]) T.press("CLICK") end
                        T.later(6000, function() T.shot("setup-blues") end)
                        T.waitFor("2 blue units", function() return count(2) == 2 end, 15000, function()
                            T.check(count(1) == 3, "two clicks place two blue Ants (reds untouched)")
                            moveTo(w * reds[1][1], h * reds[1][2])
                            T.pressUntil("RCLICK", "a right click removes the red unit under the cursor", function() return count(1) == 2 end, 6000, function()
                                T.later(1000, function()
                                    T.check(statues() - baseline == 4, string.format("4 statues stand on the island (%d)", statues() - baseline))
                                    T.shot("setup")
                                    -- a right click near the top of a unit's body (not its feet) removes it: aim at the tallest
                                    T.later(500, function()
                                    local pc, target, tallest = game.controller(), nil, 0
                                    for _, a in ipairs(FindAllOf("SkeletalMeshActor") or {}) do
                                        if a:IsValid() and a:HasAuthority() then
                                            local o, e = {}, {}
                                            a:GetActorBounds(false, o, e, false)
                                            local scr = {}
                                            if e.Z > tallest and pc:ProjectWorldLocationToScreen({ X = o.X, Y = o.Y, Z = o.Z + e.Z * 0.9 }, scr, false)
                                                and scr.X > w * 0.12 and scr.X < w - 50 and scr.Y > h * 0.12 and scr.Y < h * 0.74 then
                                                target, tallest = { X = scr.X, Y = scr.Y }, e.Z
                                            end
                                        end
                                    end
                                    T.check(target ~= nil, "a placed unit is on screen")
                                    before = count(1) + count(2)
                                    moveTo(target.X, target.Y)
                                    T.pressUntil("RCLICK", "a right click on a unit's body removes it", function() return count(1) + count(2) == before - 1 end, 6000, function()
                                    -- holding the right button to turn the camera over a unit does not remove it
                                    local other
                                    for _, a in ipairs(FindAllOf("SkeletalMeshActor") or {}) do
                                        if a:IsValid() and a:HasAuthority() then
                                            local o, e, scr = {}, {}, {}
                                            a:GetActorBounds(false, o, e, false)
                                            if pc:ProjectWorldLocationToScreen({ X = o.X, Y = o.Y, Z = o.Z }, scr, false)
                                                and scr.X > w * 0.12 and scr.X < w - 50 and scr.Y > h * 0.12 and scr.Y < h * 0.74 then other = scr break end
                                        end
                                    end
                                    T.check(other ~= nil, "another unit is on screen")
                                    moveTo(other.X, other.Y)
                                    T.press("DRAGR 300 0")
                                    T.later(2500, function()
                                    T.check(count(1) + count(2) == before - 1, string.format("turning the camera with the right button over a unit keeps it (%d)", count(1) + count(2)))
                                    T.press("DRAGR -300 0")
                                    T.press("HOLD UP 1500") -- tilt the camera up: the horizon, the sea and the sky in view
                                    T.later(4500, function()
                                    moveTo(w * 0.15, h * 0.3) T.press("CLICK") -- open sea (the camera now looks out over it)
                                    T.later(2500, function()
                                    T.check(count(1) + count(2) == before - 1, string.format("a click on the sea places nothing (red %d, blue %d)", count(1), count(2)))
                                    T.later(500, function()
                                        moveTo(w * 0.5, 4) T.press("CLICK")
                                        T.later(2500, function()
                                            T.shot("setup-sky")
                                            T.check(count(1) + count(2) == before - 1, string.format("a click into the sky places nothing (red %d, blue %d)", count(1), count(2)))
                                            click(setup.layout(w, h, "Easy").leave)
                                            T.waitFor("back in the lobby", function() return game.levelShown("Lobby") end, 40000, function()
                                                T.later(2000, function()
                                                    T.check(statues() == baseline, "Leave removes the statues and returns to the lobby")
                                                    T.check(not ui.findShown("Setup"), "the setup screen is gone")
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
end
