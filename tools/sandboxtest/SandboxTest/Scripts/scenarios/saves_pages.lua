-- Input scenario (windowed): the saved-battles list over several pages (8 rows a page). 20 test saves, save k
-- with k red Crabs ("k vs 1"), the newest first:
--   - the picker's SAVED tab shows page 1 of N; NEXT shows the next 8, NEXT on the last page stays there, PREV
--     goes back;
--   - LOAD on page 2 loads that save (its island, its units);
--   - the setup screen's LOAD panel pages the same way;
--   - deleting the last row of the last page shows the page before it (when all saves are the test's own).
-- The test saves are deleted at the end.
return function(T)
    local ui, picker, setup, game, saves = T.require("ui"), T.require("picker"), T.require("setup"), T.require("game"), T.require("saves")
    local viewport = T.viewport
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
    local existing = #saves.list()
    local mine = {}
    for k = 1, 20 do
        local units = { { team = "blue", id = "Crab", buff = 0, strength = { island = 1 }, x = 300, y = 0, z = 0, yaw = 180 } }
        for r = 1, k do units[#units + 1] = { team = "red", id = "Crab", buff = 0, strength = { island = 1 }, x = -300, y = r * 120, z = 0, yaw = 0 } end
        mine[#mine + 1] = saves.write({ island = T.island, look = 0, units = units })
    end
    local total = #saves.list()
    local N = math.ceil(total / 8)
    T.check(total == existing + 20 and N >= 3, string.format("20 test saves written (%d saves, %d pages)", total, N))
    local function vs(k) return " " .. k .. " vs 1 " end -- (a row's label: "... · 12 vs 1 · ...")
    local function page(screen, p) return shownText(screen, "^PAGE " .. p .. " / " .. N .. "$") ~= nil end
    local function cleanup()
        for _, f in ipairs(mine) do saves.delete(f) end
    end
    local w, h
    -- LEAVE from the setup screen: the LOAD panel is closed first (with it open, a click elsewhere only closes it)
    local function leave(next_)
        local E = setup.layout(w, h, "Easy")
        click(E.load)
        T.later(1500, function()
            click(E.leave)
            T.waitFor("the lobby", function() return game.levelShown("Lobby") and not ui.findShown("Setup") end, 40000, function() T.later(1500, next_) end)
        end)
    end

    -- clicks spot, then waits for cond (clicking once more if it does not come: input can arrive late)
    local function clickUntil(spot, what, cond, next_)
        click(spot)
        local waited, again = 0, false
        local function poll()
            if cond() then T.check(true, what) return next_() end
            waited = waited + 250
            if waited == 4000 and not again then again = true click(spot) end
            if waited >= 9000 then T.check(false, what) cleanup() return T.done() end
            T.later(250, poll)
        end
        T.later(250, poll)
    end

    local function setupPart()
        local E = setup.layout(w, h, "Easy")
        clickUntil(E.load, "the setup screen's LOAD panel shows page 1", function() return page("Setup", 1) end, function()
            T.check(shownText("Setup", vs(20)) ~= nil, "...with the newest save first")
            clickUntil(E.savesNext, "its NEXT shows page 2", function() return page("Setup", 2) and shownText("Setup", vs(12)) ~= nil end, function()
                T.shot("setup-page2")
                -- deleting the last row of the last page (only when every save on it is a test save)
                local list = saves.list()
                local lastFirst = (N - 1) * 8 + 1
                local own = existing == 0
                if not own then
                    T.log("skipped the delete check: the last page holds saves that are not the test's")
                    cleanup()
                    return leave(T.done)
                end
                for k = lastFirst + 1, #list do saves.delete(list[k].file) end -- (all but one, directly)
                local function toLast(p, next_)
                    if p >= N then return next_() end
                    clickUntil(E.savesNext, "NEXT to page " .. (p + 1), function() return page("Setup", p + 1) end, function() toLast(p + 1, next_) end)
                end
                toLast(2, function()
                    local rows = setup.layout(w, h, "Easy").savesRows
                    clickUntil(rows[1].delete, "DELETE asks first", function() return shownText("Setup", "^SURE%?$") ~= nil end, function()
                        click(rows[1].delete)
                        local p = N - 1
                        T.waitFor("the page before", function() return shownText("Setup", "^PAGE " .. p .. " / " .. p .. "$") ~= nil end, 9000, function()
                            T.check(true, string.format("deleting the last page's only save shows page %d of %d", p, p))
                            T.shot("setup-after-delete")
                            cleanup()
                            leave(T.done)
                        end)
                    end)
                end)
            end)
        end)
    end

    T.later(1500, function()
        T.pressUntil("F8", "F8 opens the picker", function() return ui.findShown("Picker") end, 5000, function()
            w, h = viewport()
            local P = picker.layout(w, h, "SAVED")
            clickUntil(P.tabs.SAVED, "the SAVED tab shows page 1 of " .. N, function() return page("Picker", 1) end, function()
                T.check(shownText("Picker", vs(20)) ~= nil and shownText("Picker", vs(13)) ~= nil and shownText("Picker", vs(12)) == nil,
                    "page 1 has the 8 newest saves (20 to 13)")
                T.shot("picker-page1")
                clickUntil(P.savesNext, "NEXT shows page 2", function() return page("Picker", 2) end, function()
                    T.check(shownText("Picker", vs(12)) ~= nil and shownText("Picker", vs(5)) ~= nil and shownText("Picker", vs(13)) == nil,
                        "page 2 has the next 8 (12 to 5)")
                    local function toLast(p, next_)
                        if p >= N then return next_() end
                        clickUntil(P.savesNext, "NEXT to page " .. (p + 1), function() return page("Picker", p + 1) end, function() toLast(p + 1, next_) end)
                    end
                    toLast(2, function()
                        T.shot("picker-last")
                        click(P.savesNext)
                        T.later(3000, function()
                            T.check(page("Picker", N), "NEXT on the last page stays there")
                            clickUntil(P.savesPrev, "PREV goes back a page", function() return page("Picker", N - 1) end, function()
                                local function toPage2(p, next_)
                                    if p <= 2 then return next_() end
                                    clickUntil(P.savesPrev, "PREV to page " .. (p - 1), function() return page("Picker", p - 1) end, function() toPage2(p - 1, next_) end)
                                end
                                toPage2(N - 1, function()
                                    -- LOAD the first row of page 2: save 12
                                    click(P.savesRows[1].load)
                                    T.waitFor("save 12 loaded", function() return ui.findShown("Setup") and shownText("Setup", "RED%s+12.-BLUE%s+1") ~= nil end, 50000, function()
                                        T.check(game.levelShown(T.island), "LOAD on page 2 loads that save (12 red, 1 blue, on " .. T.island .. ")")
                                        T.later(2000, setupPart)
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
