-- Stress (windowed, manual): 25 round trips lobby <-> T.island, to reproduce or rule out a crash during travel.
return function(T)
    local travel = T.require("travel")
    local trips = 0
    local function go()
        trips = trips + 1
        if trips > 25 then T.check(true, "25 round trips without a crash") return T.done() end
        local res
        travel.toIsland(T.island, function(ok) res = ok end)
        T.waitFor("there " .. trips, function() return res ~= nil end, 40000, function()
            local back
            travel.toLobby(function(ok) back = ok end)
            T.waitFor("back " .. trips, function() return back ~= nil end, 40000, function()
                T.log("trip %d ok", trips)
                T.later(300, go)
            end)
        end)
    end
    T.later(1000, go)
end
