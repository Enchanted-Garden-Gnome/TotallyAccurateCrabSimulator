-- Direct scenario (headless): ranged units fight as in the game. Their firing spots come from the game's own
-- queries, measured from the AI's target (docs/findings/ai-targeting.md), so they must target enemy units
-- (never the crab) and keep their distance: the far-ring units (Laser, Minigun Crab) stand back (their spot is random: one run gave a median of 24 m, another 53 m).
-- Red: ranged units; blue: Crabs that cannot die, put back on their spots 4 times a second (standing targets).
-- Every 0.5 s for 30 s: each red unit's target (BestEnemyC) and its distance to it. Measured 2026-12-19, the same
-- units against the crab in the game's own mode stood at medians of 10-39 m (Laser Crab 39, Minigun Crab 23).
return function(T)
    local travel, army, battle, game = T.require("travel"), T.require("army"), T.require("battle"), T.require("game")
    local kismet = StaticFindObject("/Script/Engine.Default__KismetSystemLibrary")
    local none = { R = 0, G = 0, B = 0, A = 0 }
    local RED = { "SniperCrab", "Skull", "Hornet", "LauncherCrab", "LaserCrab", "MinigunCrab" }
    local arrived
    travel.toIsland(T.island, function(ok) arrived = ok end)
    T.waitFor("arrived", function() return arrived ~= nil end, 30000, function()
        T.later(2500, function()
            local c = game.pawn():K2_GetActorLocation()
            local centre = travel.centre()
            local function ground(x, y)
                local hit = {}
                if kismet:LineTraceSingle(game.controller(), { X = x, Y = y, Z = c.Z + 5000 }, { X = x, Y = y, Z = c.Z - 20000 }, 0, false, { game.pawn() }, 0, hit, true, none, none, 0) then
                    return { X = hit.ImpactPoint.X, Y = hit.ImpactPoint.Y, Z = hit.ImpactPoint.Z }
                end
            end
            for i, id in ipairs(RED) do army.place("red", id, ground(centre.X - 1500, centre.Y + (i - 3.5) * 400), 0) end
            local tough = { island = 2000, nightmare = false, ultraChaos = false, impossible = false }
            for i = 1, 3 do army.place("blue", "Crab", ground(centre.X + 1500, centre.Y + (i - 2) * 500), 180, 0, tough) end
            local pawnAddr = game.pawn():GetAddress()
            local samples = {} -- id -> list of distances (m)
            local targets = {} -- id -> { blue = n, crab = n, none = n, other = n }
            local ok, err = battle.start(function() end)
            T.check(ok, "battle starts (" .. tostring(err) .. ")")
            local n = 0
            local blueAddr = {}
            for _, u in ipairs(army.units()) do
                if u.team == "blue" then
                    blueAddr[u.object:GetAddress()] = true
                    -- (a standing target: put back on its spot 4 times a second; frozen ones the game removes)
                    local home = u.object:K2_GetActorLocation()
                    local obj = u.object
                    local function pin()
                        if n >= 60 then return end
                        if obj:IsValid() and obj:HasAuthority() then obj:K2_SetActorLocation(home, false, {}, true) end
                        T.later(250, pin)
                    end
                    pin()
                end
            end
            local function sample()
                n = n + 1
                if n % 4 == 1 then
                    local alive, hp = 0, {}
                    for _, u in ipairs(army.units()) do
                        if u.team == "blue" and u.object:IsValid() and u.object:HasAuthority() and not u.object.bIsEliminated then
                            alive = alive + 1
                            local okH, h = pcall(function() return u.object.HC.HealthInfo.CurrentHealth end)
                            hp[#hp + 1] = okH and tostring(type(h) == "number" and math.floor(h) or h) or "?"
                        end
                    end
                    T.log("ranged: t=%.1f s blue alive %d (health %s), battle running %s", n * 0.5, alive, table.concat(hp, ","), tostring(battle.isRunning and battle.isRunning()))
                end
                for _, u in ipairs(army.units()) do
                    if u.team == "red" and u.object:IsValid() and u.object:HasAuthority() and not u.object.bIsEliminated then
                        local t = targets[u.id] or { blue = 0, crab = 0, none = 0, other = 0 }
                        targets[u.id] = t
                        local okT, tgt = pcall(function() return u.object.Controller.BestEnemyC end)
                        if not okT or not tgt or not tgt:IsValid() then t.none = t.none + 1
                        else
                            local a = tgt:GetAddress()
                            if a == pawnAddr then t.crab = t.crab + 1
                            elseif blueAddr[a] then t.blue = t.blue + 1 else t.other = t.other + 1 end
                            local p, q = u.object:K2_GetActorLocation(), tgt:K2_GetActorLocation()
                            local d = math.sqrt((p.X - q.X) ^ 2 + (p.Y - q.Y) ^ 2) / 100
                            samples[u.id] = samples[u.id] or {}
                            table.insert(samples[u.id], d)
                        end
                    end
                end
                if n < 60 then return T.later(500, sample) end
                battle.stop()
                for _, id in ipairs(RED) do
                    local s = samples[id] or {}
                    table.sort(s)
                    local t = targets[id] or {}
                    local function q(f) return #s > 0 and s[math.max(1, math.ceil(#s * f))] or -1 end
                    T.log("ranged: %-13s targets blue %d, crab %d, none %d, other %d | distance m: min %.0f  25%% %.0f  median %.0f  75%% %.0f  max %.0f (%d samples)",
                        id, t.blue or 0, t.crab or 0, t.none or 0, t.other or 0, q(0.001), q(0.25), q(0.5), q(0.75), q(1), #s)
                    T.check((t.crab or 0) == 0 and (t.other or 0) == 0 and (t.blue or 0) > 0, id .. " targets enemy units only, never the crab")
                    if id == "LaserCrab" or id == "MinigunCrab" then
                        T.check(q(0.5) >= 15, string.format("%s keeps back (median %.0f m; a melee unit stands at 3-5 m)", id, q(0.5)))
                    end
                end
                T.done()
            end
            T.later(3000, sample)
        end)
    end)
end
