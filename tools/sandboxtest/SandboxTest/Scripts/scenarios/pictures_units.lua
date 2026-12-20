-- Input scenario (windowed; PICTURES=fresh for the full pass): arriving on an island without unit pictures
-- takes them behind a "taking unit pictures" screen that ignores clicks and F8, then opens the setup screen.
-- Every unit ends with a 512x512 picture (or, for at most 3, in failed.txt), the pass leaves no statue
-- behind, and a unit that cannot be made is marked failed and the pass still ends.
return function(T)
    local ui, picker, game, setup = T.require("ui"), T.require("picker"), T.require("game"), T.require("setup")
    local pictures, units = T.require("pictures"), T.require("units")
    local viewport = T.viewport
    local click = T.click
    local function liveUnits()
        local n = 0
        for _, e in ipairs(FindAllOf("CrabEnemyC") or {}) do if e:IsValid() and e:HasAuthority() then n = n + 1 end end
        return n
    end
    local sawLive = 0
    local function statues()
        local n = 0
        for _, a in ipairs(FindAllOf("SkeletalMeshActor") or {}) do if a:IsValid() and a:HasAuthority() then n = n + 1 end end
        return n
    end
    -- width and height from a PNG's header (bytes 17-24, big-endian)
    local function pngSize(path)
        local f = io.open(path, "rb")
        if not f then return nil end
        local head = f:read(24)
        f:close()
        if not head or #head < 24 then return nil end
        local function be(i) return ((head:byte(i) * 256 + head:byte(i + 1)) * 256 + head:byte(i + 2)) * 256 + head:byte(i + 3) end
        return be(17), be(21)
    end
    -- pictures shown on a sandbox screen (an Image's outer chain runs through its screen's UserWidget)
    local function images(screen)
        local n = 0
        for _, i in ipairs(FindAllOf("Image") or {}) do
            if i:IsValid() and i:GetFullName():find("TACS_" .. screen .. "_", 1, true) then n = n + 1 end
        end
        return n
    end
    local fresh = #pictures.missingUnits() > 0
    local started

    local function afterSetup()
        T.check(statues() == 0, "the pass left no statue behind (" .. statues() .. ")")
        if fresh then T.check(sawLive > 0, "units are photographed live, with their effects (" .. sawLive .. " seen at once)") end
        T.check(liveUnits() == 0, "the pass left no live unit behind (" .. liveUnits() .. ")")
        local made, failed, wrong = 0, pictures.failed(), {}
        for _, u in ipairs(units.all) do
            if pictures.has("units", u.id) then
                made = made + 1
                local w, h = pngSize(pictures.path("units", u.id))
                if w ~= 512 or h ~= 512 then wrong[#wrong + 1] = u.id end
            end
        end
        local nFailed = 0
        for _ in pairs(failed) do nFailed = nFailed + 1 end
        T.check(made + nFailed == #units.all and nFailed <= 3, string.format("every unit has a picture: %d made, %d failed", made, nFailed))
        T.check(#wrong == 0, "every picture is 512x512 " .. table.concat(wrong, ","))
        -- the unit bar shows the pictures, also after the engine collected its garbage (textures loaded again)
        local easy = #units.byCategory("Easy")
        T.check(images("Setup") >= easy, string.format("the unit bar shows pictures (%d, Easy has %d units)", images("Setup"), easy))
        T.shot("unitbar-easy")
        StaticFindObject("/Script/Engine.Default__KismetSystemLibrary"):CollectGarbage()
        local w, h = viewport()
        local function tab(c) local p = setup.layout(w, h, c).tabs[c] T.press(string.format("MOVE %d %d", math.floor(p.x), math.floor(p.y))) T.press("CLICK") end
        T.later(1000, function()
            tab("Hard")
            T.later(2500, function()
                T.shot("unitbar-hard")
                T.check(images("Setup") >= #units.byCategory("Hard"), "the Hard tab shows its pictures (" .. images("Setup") .. ")")
                tab("Easy")
                T.later(2500, function()
                    T.check(images("Setup") >= easy, "after the engine's garbage collection the pictures still show (" .. images("Setup") .. ")")
                    -- a unit that cannot be made
                    pictures.takeUnits({ "NotAUnit" }, nil, function(_, failedCount)
                        T.check(failedCount == 1 and pictures.failed().NotAUnit == true, "a unit that cannot be made is marked failed and the pass ends")
                        T.done()
                    end)
                end)
            end)
        end)
    end

    T.later(1500, function()
        T.pressUntil("F8", "F8 opens the picker", function() return ui.findShown("Picker") end, 5000, function()
            local w, h = viewport()
            click(picker.layout(w, h, T.biome).maps[T.island])
            if not fresh then
                -- every picture is there already: no overlay, straight to the setup screen
                T.waitFor("the setup screen", function() return ui.findShown("Setup") or ui.findShown("Photos") end, 40000, function()
                    T.check(not ui.findShown("Photos"), "with every picture made, arriving shows no pictures screen")
                    T.waitFor("the setup screen", function() return ui.findShown("Setup") end, 10000, afterSetup)
                end)
                return
            end
            T.waitFor("the pictures screen", function() return ui.findShown("Photos") end, 40000, function()
                started = os.time()
                T.shot("overlay")
                T.press("CLICK")
                T.press("F8")
                local function watchLive()
                    if not ui.findShown("Photos") then return end
                    sawLive = math.max(sawLive, liveUnits())
                    T.later(250, watchLive)
                end
                watchLive()
                T.later(2500, function()
                    T.check(ui.findShown("Photos") and not ui.findShown("Setup") and not ui.findShown("Picker"),
                        "clicks and F8 do nothing while pictures are taken")
                    T.waitFor("the setup screen after the pictures", function() return ui.findShown("Setup") end, 120000, function()
                        local took = os.time() - started
                        T.check(took < 90, "the unit pictures took " .. took .. " s")
                        T.check(not ui.findShown("Photos"), "the pictures screen is gone")
                        T.later(1000, afterSetup)
                    end)
                end)
            end)
        end)
    end)
end
