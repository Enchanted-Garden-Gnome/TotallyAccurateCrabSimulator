-- Direct scenario (headless, run with PICTURES=fresh): the picture files. Paths, "is there a picture" (an
-- empty file is not one), the failed list, which units are still missing, the unit camera's distance, and
-- that a headless game takes no pictures. Removes every file it writes.
return function(T)
    local pictures = T.require("pictures")
    local units = T.require("units")
    local function near(a, b, eps) return math.abs(a - b) < (eps or 0.5) end
    local function write(path, bytes)
        local f = io.open(path, "wb")
        if not f then return false end
        f:write(bytes)
        f:close()
        return true
    end

    local crab = pictures.path("units", "Crab")
    T.check(crab:sub(-#"/pictures/units/Crab.png") == "/pictures/units/Crab.png", "a unit's picture path (" .. crab .. ")")
    T.check(pictures.path("islands", "Tropical_Arena_E"):sub(-#"/pictures/islands/Tropical_Arena_E.png") == "/pictures/islands/Tropical_Arena_E.png",
        "an island's picture path")

    -- 1. is there a picture
    os.remove(crab)
    T.check(not pictures.has("units", "Crab"), "no file: no picture")
    T.check(write(crab, ""), "the units folder exists (an empty file can be written)")
    T.check(not pictures.has("units", "Crab"), "an empty file is not a picture")
    write(crab, "\137PNG not really")
    T.check(pictures.has("units", "Crab"), "a file with something in it is a picture")
    os.remove(crab)

    -- 2. missing and failed units
    local missing = pictures.missingUnits()
    T.check(#missing == #units.all and #missing == 61, "with no pictures, all 61 units are missing (" .. #missing .. ")")
    T.check(missing[1] == units.all[1].id, "missing units come in units.all order")
    pictures.markFailed("Crab")
    T.check(pictures.failed().Crab == true, "a failed unit is remembered")
    local again = pictures.missingUnits()
    local hasCrab = false
    for _, id in ipairs(again) do if id == "Crab" then hasCrab = true end end
    T.check(#again == 60 and not hasCrab, "a failed unit is no longer missing (" .. #again .. ")")
    pictures.markFailed("Crab")
    local lines = 0
    for _ in io.lines(pictures.dir .. "/units/failed.txt") do lines = lines + 1 end
    T.check(lines == 1, "marking it twice writes it once")
    os.remove(pictures.dir .. "/units/failed.txt")
    T.check(pictures.failed().Crab == nil, "without failed.txt nothing has failed")

    -- 3. the unit camera: every corner of the bounds box inside the 30-degree view with 5% room, one touching
    local function fits(origin, extent, yaw)
        local cam = pictures.unitCamera(origin, extent, yaw)
        local f, u, v = pictures.axes(yaw)
        local t = math.tan(math.rad(pictures.FOV / 2)) / pictures.ROOM
        local inside, tight = true, false
        for _, sx in ipairs({ -1, 1 }) do for _, sy in ipairs({ -1, 1 }) do for _, sz in ipairs({ -1, 1 }) do
            local p = { origin.X + sx * extent.X - cam.at.X, origin.Y + sy * extent.Y - cam.at.Y, origin.Z + sz * extent.Z - cam.at.Z }
            local depth = p[1] * f[1] + p[2] * f[2] + p[3] * f[3]
            local x = math.abs(p[1] * u[1] + p[2] * u[2] + p[3] * u[3]) / depth
            local y = math.abs(p[1] * v[1] + p[2] * v[2] + p[3] * v[3]) / depth
            if depth <= 0 or x > t + 1e-6 or y > t + 1e-6 then inside = false end
            if math.abs(math.max(x, y) - t) < 1e-4 then tight = true end
        end end end
        return inside, tight, cam
    end
    local inside, tight, cam = fits({ X = 0, Y = 0, Z = 0 }, { X = 50, Y = 60, Z = 100 }, 0)
    T.check(inside and tight, "a tall unit's box fits the view exactly (camera " .. string.format("%.0f", cam.d) .. " away)")
    local inside2, tight2 = fits({ X = 1000, Y = -500, Z = 300 }, { X = 300, Y = 120, Z = 40 }, 137)
    T.check(inside2 and tight2, "so does a long flat one, seen from another side")
    T.check(cam.at.X < 0 and cam.at.Z > 0 and near(cam.rotation.Pitch, -25, 0.01) and near(cam.rotation.Yaw, 0, 0.01),
        "the camera is on the sun's side, above, looking down 25 degrees")
    T.check(cam.r == 100, "the lights' size is the largest extent")

    -- 4. the folders can be made again (a player may delete the whole pictures folder)
    T.check(type(pictures.ensureFolders) == "function" and pictures.ensureFolders(), "the picture folders are made when missing")
    local probe = pictures.dir .. "/units/folders_test.txt"
    T.check(write(probe, "x"), "...and can be written to")
    os.remove(probe)

    -- 5. pictures made by an older version of the mod are cleared once, so they are taken again
    local vf = io.open(pictures.dir .. "/version.txt", "w") vf:write("1\n") vf:close()
    write(pictures.path("units", "Crab"), "old picture")
    write(pictures.path("islands", "Tropical_Arena_E"), "old picture")
    T.check(type(pictures.upgrade) == "function", "pictures.upgrade exists")
    if pictures.upgrade then pictures.upgrade() end
    T.check(not pictures.has("units", "Crab") and not pictures.has("islands", "Tropical_Arena_E"), "older pictures are cleared")
    local vr = io.open(pictures.dir .. "/version.txt", "r")
    local v = vr and vr:read("*l")
    if vr then vr:close() end
    T.check(v == tostring(pictures.VERSION), "the version is written (" .. tostring(v) .. ")")
    write(pictures.path("units", "Crab"), "new picture")
    if pictures.upgrade then pictures.upgrade() end
    T.check(pictures.has("units", "Crab"), "current pictures are kept")
    os.remove(pictures.path("units", "Crab"))

    -- 6. headless: no pictures at all
    T.check(not pictures.canRender(), "a headless game takes no pictures")
    T.done()
end
