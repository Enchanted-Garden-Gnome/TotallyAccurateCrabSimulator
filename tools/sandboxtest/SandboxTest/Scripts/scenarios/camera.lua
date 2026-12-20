-- Direct scenario with real key presses (windowed): the free camera flies with W, hides the crab without
-- moving it, finds the ground under the cursor (and nothing in the sky), and gives the view back.
return function(T)
    local travel, camera, game = T.require("travel"), T.require("camera"), T.require("game")
    local viewport = T.viewport
    local dist = T.dist
    local function copy(v) return { X = v.X, Y = v.Y, Z = v.Z } end

    local arrived
    travel.toIsland(T.island, function(ok) arrived = ok end)
    T.waitFor("arrived", function() return arrived ~= nil end, 30000, function()
        T.check(arrived, "on " .. T.island)
        T.later(3000, function() -- let the crab finish landing first
        local crab = copy(game.pawn():K2_GetActorLocation())
        camera.start(crab)
        -- face the island's middle, as the sandbox does (the crab's own facing can point out to sea)
        local centre = travel.centre()
        if centre then camera.look(-55, math.deg(math.atan(centre.Y - crab.Y, centre.X - crab.X))) end
        T.later(1500, function()
            local start = copy(camera.location())
            T.check(start.Z > crab.Z + 2000, "the camera starts above the crab")
            T.check(game.pawn().bHidden, "the crab is hidden")
            local yaw = math.rad(camera.rotation().Yaw)
            T.press("HOLD W 1000")
            T.later(3000, function()
                local now = camera.location()
                local forward = (now.X - start.X) * math.cos(yaw) + (now.Y - start.Y) * math.sin(yaw)
                T.check(forward > 2800, string.format("W flies the camera forward fast enough (%.0f units in 1 s)", forward))
                local c = game.pawn():K2_GetActorLocation()
                T.check(dist(copy(c), crab) < 50, string.format("the crab did not move (moved %.0f %.0f %.0f; mode %s)",
                    c.X - crab.X, c.Y - crab.Y, c.Z - crab.Z, tostring(game.pawn().CharacterMovement.MovementMode)))
                local yaw0 = camera.rotation().Yaw
                T.press("HOLD RIGHT 1000")
                T.later(2500, function()
                local turned = camera.rotation().Yaw - yaw0
                T.check(turned >= 90, string.format("the right arrow turns the camera fast enough (%.0f degrees in 1 s)", turned))
                local w, h = viewport()
                T.press(string.format("MOVE %d %d", math.floor(w / 2), math.floor(h * 0.6)))
                T.later(1500, function()
                    T.check(camera.cursorHit() ~= nil, "the cursor finds the ground")
                    T.shot("camera")
                    camera.look(30, camera.rotation().Yaw) -- tilted up: the island can fill the horizon
                    T.press(string.format("MOVE %d %d", math.floor(w / 2), 3))
                    T.later(1500, function()
                        T.shot("camera-sky")
                        T.check(camera.cursorHit() == nil, "the cursor in the sky finds nothing")
                        camera.stop()
                        T.later(1000, function()
                            T.check(not game.pawn().bHidden, "the crab is visible again")
                            T.check(game.controller():GetViewTarget():GetAddress() == game.pawn():GetAddress(), "the view is back on the crab")
                            local back
                            travel.toLobby(function(ok) back = ok end)
                            T.waitFor("back", function() return back ~= nil end, 30000, function()
                                T.check(back, "back in the lobby")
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
end
