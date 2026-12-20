-- Input scenario (windowed): an island without a picture gets one on arrival, before the setup screen opens:
-- 640x360 and not a flat colour. Back in the lobby the picker shows island pictures as tiles; a picture file
-- that cannot be loaded leaves that island a text button.
return function(T)
    local ui, picker, game, setup = T.require("ui"), T.require("picker"), T.require("game"), T.require("setup")
    local pictures, islands = T.require("pictures"), T.require("islands")
    local function images(screen)
        local n = 0
        for _, i in ipairs(FindAllOf("Image") or {}) do
            if i:IsValid() and i:GetFullName():find("TACS_" .. screen .. "_", 1, true) then
                -- (only on a screen that is showing: an earlier tab's tiles linger until collected)
                local ok, shown = pcall(function() return i:GetOuter():GetOuter():IsInViewport() end)
                if ok and shown then n = n + 1 end
            end
        end
        return n
    end
    local viewport = T.viewport
    local click = T.click
    local function pngSize(path)
        local f = io.open(path, "rb")
        if not f then return nil end
        local head = f:read(24)
        local bytes = f:seek("end")
        f:close()
        if not head or #head < 24 then return nil end
        local function be(i) return ((head:byte(i) * 256 + head:byte(i + 1)) * 256 + head:byte(i + 2)) * 256 + head:byte(i + 3) end
        return be(17), be(21), bytes
    end
    local path = pictures.path("islands", T.island)
    os.remove(path)

    T.later(1500, function()
        T.pressUntil("F8", "F8 opens the picker", function() return ui.findShown("Picker") end, 5000, function()
            local w, h = viewport()
            -- (the picker opens on the Tropical tab)
            if T.biome ~= "Tropical" then click(picker.layout(w, h, T.biome).tabs[T.biome]) end
            T.later(2500, function() click(picker.layout(w, h, T.biome).maps[T.island]) end)
            -- the picture is a real game screenshot: the view goes to a camera over the island, then back
            local islandView
            local function watchView()
                if ui.findShown("Setup") then return end
                local ok, vt = pcall(function() return game.controller():GetViewTarget() end)
                if ok and vt and vt:IsValid() and vt:GetClass():GetFName():ToString() == "CameraActor" then islandView = vt:GetAddress() end
                T.later(100, watchView)
            end
            watchView()
            T.waitFor("the setup screen", function() return ui.findShown("Setup") end, 60000, function()
                T.check(islandView ~= nil, "the island picture is taken through a game camera over the island")
                local vt = game.controller():GetViewTarget()
                T.check(vt and vt:GetAddress() ~= islandView, "...and the view comes back afterwards")
                T.check(pictures.has("islands", T.island), "the island has a picture once the setup screen opens")
                local pw, ph, bytes = pngSize(path)
                T.check(pw == 640 and ph == 360, string.format("the island picture is 640x360 (%s x %s)", tostring(pw), tostring(ph)))
                T.check((bytes or 0) > 50000, "the island picture is not a flat colour (" .. tostring(bytes) .. " bytes)")
                T.shot("setup")
                -- an island whose picture file cannot be loaded (another island of this biome)
                local broken
                for _, i in ipairs(islands.byBiome(T.biome)) do if i.short ~= T.island then broken = i.short break end end
                local f = io.open(pictures.path("islands", broken), "wb")
                f:write("not a picture")
                f:close()
                click(setup.layout(w, h, "Easy").leave)
                T.waitFor("back in the lobby", function() return game.inLobby() and not ui.findShown("Setup") end, 40000, function()
                    T.later(3000, function()
                        T.pressUntil("F8", "F8 opens the picker again", function() return ui.findShown("Picker") end, 5000, function()
                            if T.biome ~= "Tropical" then click(picker.layout(w, h, T.biome).tabs[T.biome]) end
                            T.later(2500, function()
                                -- (the tab shown first left its tiles behind until the engine collects them)
                                StaticFindObject("/Script/Engine.Default__KismetSystemLibrary"):CollectGarbage()
                                local expected = 0
                                for _, i in ipairs(islands.byBiome(T.biome)) do
                                    if i.short ~= broken and pictures.has("islands", i.short) then expected = expected + 1 end
                                end
                                T.check(expected >= 1 and images("Picker") == expected,
                                    string.format("the picker shows the islands with pictures as tiles (%d of %d), the broken one as text", images("Picker"), expected))
                                T.shot("picker")
                                -- a picture that cannot be loaded is tried once, not on every redraw
                                pictures.texture("islands", broken)
                                local n1 = pictures.imports
                                pictures.texture("islands", broken)
                                T.check(n1 ~= nil and pictures.imports == n1, "a picture that cannot be loaded is not tried again (" .. tostring(n1) .. ", " .. tostring(pictures.imports) .. ")")
                                os.remove(pictures.path("islands", broken))
                                T.done()
                            end)
                        end)
                    end)
                end)
            end)
        end)
    end)
end
