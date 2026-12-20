-- Direct scenario (windowed, for the screenshot): every placed unit stands on a ring of its team's colour and
-- has a subtle team tint; removing a unit removes its ring; in battle the rings follow the units; nothing
-- is left behind.
return function(T)
    local travel, army, battle, game, camera = T.require("travel"), T.require("army"), T.require("battle"), T.require("game"), T.require("camera")
    local kismet = StaticFindObject("/Script/Engine.Default__KismetSystemLibrary")
    local none = { R = 0, G = 0, B = 0, A = 0 }
    local function dist2(a, b) return math.sqrt((a.X - b.X) ^ 2 + (a.Y - b.Y) ^ 2) end
    local marks = T.require("marks")
    local function markActors() return marks.count() end -- ring actors still in the world

    local arrived
    travel.toIsland(T.island, function(ok) arrived = ok end)
    T.waitFor("arrived", function() return arrived ~= nil end, 30000, function()
        T.later(2500, function()
            local c = game.pawn():K2_GetActorLocation()
            local centre = travel.centre()
            local dx, dy = centre.X - c.X, centre.Y - c.Y
            local len = math.sqrt(dx * dx + dy * dy)
            dx, dy = dx / len, dy / len
            local function ground(along, across)
                local x, y = c.X + dx * along - dy * across, c.Y + dy * along + dx * across
                local hit = {}
                if kismet:LineTraceSingle(game.controller(), { X = x, Y = y, Z = c.Z + 3000 }, { X = x, Y = y, Z = c.Z - 20000 }, 0, false, { game.pawn() }, 0, hit, true, none, none, 0) then
                    return { X = hit.ImpactPoint.X, Y = hit.ImpactPoint.Y, Z = hit.ImpactPoint.Z }
                end
            end
            camera.start({ X = c.X, Y = c.Y, Z = c.Z - 1000 })
            camera.look(-60, math.deg(math.atan(dy, dx)))
            local red = army.place("red", "Crab", ground(700, -150), 0, 0)
            local red2 = army.place("red", "Crab", ground(700, 50), 0, 0)
            local blue = army.place("blue", "Ant", ground(1900, 0), 180, 0)
            T.check(red.mark and blue.mark, "placed units have a team mark")
            local disc = red.mark and red.mark.disc
            T.check(disc and disc:IsValid() and dist2(disc:K2_GetActorLocation(), red.at) < 50, "the red unit's ring is at its feet")
            local col = red.mark and red.mark.color
            T.check(col and col.R > col.B, "the red ring is red")
            T.check(blue.mark and blue.mark.color.B > blue.mark.color.R, "the blue ring is blue")
            local tint = red.statue.SkeletalMeshComponent:GetMaterial(0):K2_GetVectorParameterValue(FName("Tint"))
            local base = red.statue.SkeletalMeshComponent:GetMaterial(0).Parent:K2_GetVectorParameterValue(FName("Tint"))
            local diff = math.max(math.abs(tint.R - base.R), math.abs(tint.G - base.G), math.abs(tint.B - base.B))
            T.check(diff > 0.01 and diff < 0.3, string.format("the statue has a subtle team tint (largest change %.2f)", diff))
            T.later(2000, function()
                T.shot("marks-placed")
                T.later(2500, function()
                    local before = markActors()
                    army.removeNear(red2.at, 50)
                    T.later(500, function()
                    T.check(markActors() == before - 1, string.format("removing a unit removes its ring (%d -> %d)", before, markActors()))
                    local result
                    T.check(battle.start(function(r) result = r end), "the battle starts")
                    T.later(1500, function()
                        local ok, n = true, 0
                        for _, u in ipairs(army.units()) do
                            if u.object:IsValid() and not u.object.bIsEliminated and u.mark then
                                n = n + 1
                                local l = u.object:K2_GetActorLocation()
                                if dist2(u.mark.disc:K2_GetActorLocation(), l) > 150 then ok = false end
                            end
                        end
                        T.check(n >= 1 and ok, string.format("in battle the rings follow the units (%d checked)", n))
                        T.shot("marks-battle")
                        T.later(2500, function()
                            battle.stop()
                            army.clear()
                            T.later(500, function()
                                T.check(markActors() == 0, "no ring is left after clearing (" .. markActors() .. ")")
                                camera.stop()
                                travel.toLobby(function() T.done() end)
                            end)
                        end)
                    end)
                    end)
                end)
            end)
        end)
    end)
end
