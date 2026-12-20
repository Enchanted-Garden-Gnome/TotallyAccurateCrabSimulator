-- Manual check (headless or windowed, long): visits every island in islands.all: does it appear, and does the crab stand on it? One PASS/FAIL per map,
-- plus a SWEEP line with the crab's landing spot. Long: run with TIMEOUT=900.
return function(T)
    local travel, islands, game = T.require("travel"), T.require("islands"), T.require("game")
    local function where() local l = game.pawn():K2_GetActorLocation() return { X = l.X, Y = l.Y, Z = l.Z } end
    local i = 0
    local function nextMap()
        i = i + 1
        local island = islands.all[i]
        if not island then return T.done() end
        local res
        travel.toIsland(island.short, function(ok, err) res = { ok = ok, err = err } end)
        T.waitFor("trip to " .. island.short, function() return res ~= nil end, 40000, function()
            if not res.ok then
                T.check(false, island.short .. ": " .. tostring(res.err))
                return T.later(3000, nextMap)
            end
            T.later(2000, function()
                local a = where()
                T.later(1000, function()
                    local b = where()
                    local standing = math.abs(b.Z - a.Z) < 30
                    T.log("SWEEP %s visible %s standing %s at %.0f %.0f %.0f", island.short, tostring(game.levelShown(island.short)),
                        tostring(standing), b.X, b.Y, b.Z)
                    T.check(game.levelShown(island.short) and standing, island.short .. ": shown and the crab stands")
                    local back
                    travel.toLobby(function(ok, err) back = { ok = ok, err = err } end)
                    T.waitFor("back from " .. island.short, function() return back ~= nil end, 40000, function()
                        T.check(back.ok, island.short .. ": back in the lobby")
                        T.later(500, nextMap)
                    end)
                end)
            end)
        end)
    end
    nextMap()
end
