-- Manual probe (headless, not in the suite): for each of UNITS (unit ids, e.g. UNITS=Slug,Starfish), one red unit
-- against one blue Crab that cannot die, nothing unhurtable; every second for 20 s: the red unit's target and its
-- distance, its health, the Crab's health and TACS_HitStats(). Reads a unit only while it is alive (reading a dead
-- one crashes the game). Options: RED_ISLAND=60 (the red unit's strength), SECONDS=30, CRAB_HARMLESS=1 (the
-- Crab cannot hurt anything: it is unhurtable and nearly frozen).
return function(T)
    local travel, army, battle, game, units = T.require("travel"), T.require("army"), T.require("battle"), T.require("game"), T.require("units")
    local kismet = StaticFindObject("/Script/Engine.Default__KismetSystemLibrary")
    local none = { R = 0, G = 0, B = 0, A = 0 }
    local ids = {}
    for id in (os.getenv("UNITS") or "Slug"):gmatch("[^,%s]+") do ids[#ids + 1] = id end
    local function f(fn) local ok, v = pcall(fn) return ok and v or nil end
    local arrived
    travel.toIsland(T.island, function(ok) arrived = ok end)
    T.waitFor("arrived", function() return arrived ~= nil end, 30000, function()
        T.later(2500, function()
            local c = game.pawn():K2_GetActorLocation()
            local centre = travel.centre() or c
            local function ground(x, y)
                local hit = {}
                if kismet:LineTraceSingle(game.controller(), { X = x, Y = y, Z = c.Z + 5000 }, { X = x, Y = y, Z = c.Z - 20000 }, 0, false, { game.pawn() }, 0, hit, true, none, none, 0) then
                    return { X = hit.ImpactPoint.X, Y = hit.ImpactPoint.Y, Z = hit.ImpactPoint.Z }
                end
            end
            local pawnAddr = game.pawn():GetAddress()
            local i = 0
            local function nextOne()
                i = i + 1
                local id = ids[i]
                if not id then return travel.toLobby(function() T.done() end) end
                army.place("red", id, ground(centre.X - 700, centre.Y), 0, 0, { island = tonumber(os.getenv("RED_ISLAND") or "1"), nightmare = false, ultraChaos = false, impossible = false })
                army.place("blue", "Crab", ground(centre.X + 700, centre.Y), 180)
                battle.start(function() end)
                local red, crab
                for _, e in ipairs(army.units()) do if e.team == "red" then red = e.object else crab = e.object end end
                crab.HC.bCanBeEliminated = false
                if os.getenv("CRAB_HARMLESS") == "1" then crab.bIsInvulnerable = true crab.CustomTimeDilation = 0.0001 end
                local t = 0
                local function sample()
                    t = t + 1
                    if not battle.running() or not red:IsValid() or red.bIsEliminated then
                        T.log("PROBE %s t=%d red gone (battle running %s) | crab hp %s | hits %s", id, t, tostring(battle.running()),
                            tostring(crab:IsValid() and f(function() return math.floor(crab.HC.HealthInfo.CurrentHealth) end)), table.concat({ TACS_HitStats() }, ","))
                        if battle.running() then battle.stop() end
                        return T.later(1500, function() army.clear() T.later(1000, nextOne) end)
                    end
                    local ctl = red.Controller
                    local hasCtl = ctl ~= nil and ctl:IsValid()
                    local tgt = hasCtl and ctl.BestEnemyC or nil
                    if tgt and not tgt:IsValid() then tgt = nil end
                    local tname = not tgt and "none" or (tgt:GetAddress() == pawnAddr and "CRAB(player)" or tgt:GetFName():ToString())
                    local d = tgt and T.dist(red:K2_GetActorLocation(), tgt:K2_GetActorLocation()) / 100
                    local act, mv = hasCtl and ctl:GetFName():ToString() or "NO CONTROLLER", nil
                    T.log("PROBE %s t=%d target %s dist %s action %s move %s | red hp %s | crab hp %s | hits %s",
                        id, t, tname, d and string.format("%.0f m", d) or "-", tostring(act), tostring(mv),
                        tostring(red:IsValid() and f(function() return math.floor(red.HC.HealthInfo.CurrentHealth) end)),
                        tostring(crab:IsValid() and f(function() return math.floor(crab.HC.HealthInfo.CurrentHealth) end)),
                        table.concat({ TACS_HitStats() }, ","))
                    if t < tonumber(os.getenv("SECONDS") or "20") and battle.running() then return T.later(1000, sample) end
                    if battle.running() then battle.stop() end
                    T.later(1500, function() army.clear() T.later(1000, nextOne) end)
                end
                T.later(1000, sample)
            end
            nextOne()
        end)
    end)
end
