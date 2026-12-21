--[[
    Runs a battle: turns the placed statues into real units (army.start), watches who dies and who killed
    them, and ends as soon as one team has no living units (the winner splash then shows the last deaths in
    slow motion), when the Rules panel's time limit runs out or battle.stop() is called (no winner). While it
    runs, time goes at the Rules panel's battle speed, which can be changed or paused during the battle
    (battle.setSpeed, battle.togglePause; back to normal when it ends). A unit counts as dead when it is
    eliminated, gone, or has fallen more than 5000 units below
    where it started (off the island); a unit that fell off is removed once it counts as dead. When a Resurrecting unit dies while another unit still lives, it comes
    back as copies (not after falling off), as in the game (3 for Easy, 2 for Medium, 1 for stronger units; half health; they cannot
    resurrect again). The game only does this during a run, so the sandbox spawns them; they are on the same
    team and tracked like any unit (the battle waits for them).
    Units that units spawn (the native part enables this for sandbox units, as in a run) join the battle on
    their parent's team with its strength: death spawns (a Pumpkin's Mini Pumpkins) count like any unit, so the
    battle waits for them; summons ("lesser", as in the game) fight, but a team whose only living units are
    summons has lost, and summons left at the end are removed. Each child type has its own result row
    (summons marked `summoned`).

    result = { winner = "red" | "blue" | nil, seconds,
               teams = { red = { ["<unitId>|<buff>|<strength key>"] = { id, buff, strength, placed, alive, kills }
               }, blue = { ... } },
               mvp = { team, id, buff, strength, kills } | nil }   (the unit with the most kills; ties: who got
               there first)
    seconds is battle time (the game's clock, which the battle speed scales), as the HUD shows it.
--]]
local log = require("log")
local game = require("game")
local army = require("army")
local units = require("units")
local strength = require("strength")
local settings = require("settings")
local modifiers = require("modifiers")
local hazards = require("hazards")
local battle = {}

local TICK_MS = 250
local MARKS_MS = 30
local FALLEN = 5000
local RESURRECTING = 5
local COPIES = { Easy = 3, Medium = 2 } -- copies per Resurrecting death; 1 for every other category

local running = nil   -- { units, started, onEnd, serial, limit (seconds, 0 = none) }
local tickFn = nil
local killFn = nil
local layout = { red = {}, blue = {} }
local serial = 0

local now, alive = game.time, game.alive

-- The armies as they were placed for the last battle (for a rematch or editing).
function battle.lastLayout() return layout end
function battle.running() return running ~= nil end
-- fn(counts = { red, blue }, seconds) is called on every tick of a running battle.
function battle.onTick(fn) tickFn = fn end
-- fn(death) is called for every unit that dies in a running battle (the kill feed):
-- death = { team, id, how ("eliminated" | "gone" | "fell off"), killer = { team, id, kills } | nil,
--           at = {X,Y,Z} | nil (where it died, when known), kills (the dead unit's own) }
function battle.onKill(fn) killFn = fn end
-- The running battle's units (each { object, team, id, alive, ... }), or an empty list.
function battle.units() return running and running.units or {} end

-- Living units per team that keep it in the battle (summons do not).
local function counts()
    local c = { red = 0, blue = 0 }
    for _, u in ipairs(running.units) do if u.alive and not u.lesser then c[u.team] = c[u.team] + 1 end end
    return c
end

-- Each unit's health bar takes its team's colour (the game's bar, recoloured; the game does not repaint it).
local BAR_COLORS = {
    red = { R = 0.9, G = 0.08, B = 0.08, A = 1 },
    blue = { R = 0.1, G = 0.35, B = 1, A = 1 },
}
local function tintBar(u)
    if not u.alive or not alive(u.object) then return end
    pcall(function()
        local wc = u.object.HealthBarWC
        local w = wc and wc:IsValid() and wc:GetUserWidgetObject()
        local bar = w and w:IsValid() and w.HealthBar
        if bar and bar:IsValid() then bar:SetFillColorAndOpacity(BAR_COLORS[u.team]) end
    end)
end
battle.tintBar = tintBar

-- HEAVY (the sandbox's own modifier): a unit walks at 0.75x and falls at 1.15x for the battle.
local HEAVY_WALK, HEAVY_GRAVITY = 0.75, 1.15
local function makeHeavy(o)
    local m = o.CharacterMovement
    if not m or not m:IsValid() then return end
    m.MaxWalkSpeed = m.MaxWalkSpeed * HEAVY_WALK
    m.GravityScale = m.GravityScale * HEAVY_GRAVITY
end

-- Takes in the units that battle units spawned since the last tick (TACS_TakeChildren).
local function adoptChildren(byAddress)
    if type(TACS_TakeChildren) ~= "function" then return end
    local list = { TACS_TakeChildren() }
    for i = 1, #list, 3 do
        local address, parentAddress, fromDeath = list[i], list[i + 1], list[i + 2]
        local parent = byAddress[parentAddress]
        local object = game.findUnit(address)
        if parent and object and alive(object) then
            local id = object:GetClass():GetFName():ToString():gsub("^BP_Enemy_", ""):gsub("_C$", "")
            local entry = army.adopt(object, address, parent.team, id, parent.strength, not fromDeath)
            entry.parent = parentAddress
            local u = { object = object, address = address, team = parent.team, id = id, buff = 0, strength = parent.strength,
                start = entry.start, alive = true, kills = 0, reached = math.huge, child = true, lesser = not fromDeath }
            running.units[#running.units + 1] = u
            byAddress[address] = u
            if running.heavy then pcall(makeHeavy, object) end
            tintBar(u)
        elseif object and alive(object) then
            object:K2_DestroyActor() -- (a unit's child from before this battle)
        end
    end
end

-- The hidden crab is moved 200 m up while a battle runs and put back afterwards: the game only places
-- summons at least 20 m from every player, and the crab stays where the camera starts, often among the armies.
local AWAY = 20000
local crabAway = nil -- { pawn, at, gravity, mode } while moved
local function moveCrabAway()
    local pawn = game.pawn()
    if not pawn then return end
    local l = pawn:K2_GetActorLocation()
    crabAway = { pawn = pawn, at = { X = l.X, Y = l.Y, Z = l.Z }, gravity = pawn.CharacterMovement.GravityScale,
        mode = pawn.CharacterMovement.MovementMode }
    pawn.CharacterMovement.GravityScale = 0
    pawn.CharacterMovement:SetMovementMode(5, 0) -- MOVE_Flying
    pawn:K2_SetActorLocation({ X = l.X, Y = l.Y, Z = l.Z + AWAY }, false, {}, true)
end
-- Only the crab that was moved is put back: after a world change (e.g. quit to the menu mid-battle) the
-- player has a new crab in another level, which must stay where it is.
local function bringCrabBack()
    local pawn, a = game.pawn(), crabAway
    crabAway = nil
    if not pawn or not a or not a.pawn:IsValid() or pawn:GetAddress() ~= a.pawn:GetAddress() then return end
    pawn:K2_SetActorLocation(a.at, false, {}, true)
    pawn.CharacterMovement.GravityScale = a.gravity
    pawn.CharacterMovement:SetMovementMode(a.mode or 1, 0)
end

-- The game's time speed (battle speed while a battle runs, 1 otherwise).
local function setSpeed(v)
    local pc = game.controller()
    if pc then game.statics():SetGlobalTimeDilation(pc, v) end
end

-- Pause and speed during a battle. Paused, time all but stops (the engine's smallest time speed: a second of
-- battle takes hours), so units, attacks and the battle clock hold while the camera still flies.
battle.SPEEDS = settings.choices("battleSpeed") -- (0.25x to 4x, keys 1-5)
local PAUSED = 0.0001
local function applySpeed()
    if running then setSpeed(running.paused and PAUSED or running.speed * (running.slow and running.slow.factor or 1)) end
end
-- A moment of slow motion (the cinematic camera's kill cam): the battle runs at `factor` times its speed for
-- `seconds` of real time. Not while paused; changing the speed or pausing ends it. Returns true if it started.
local slowSerial = 0
function battle.slowMo(factor, seconds)
    if not running or running.paused then return false end
    slowSerial = slowSerial + 1
    local id, r = slowSerial, running
    r.slow = { factor = factor, id = id }
    applySpeed()
    ExecuteInGameThreadWithDelay(math.floor(seconds * 1000), log.guarded("slow motion", function()
        if r.slow and r.slow.id == id then
            r.slow = nil
            if running == r then applySpeed() end
        end
    end))
    return true
end
-- The current battle speed (also while paused), or nil when no battle runs.
function battle.speed() return running and running.speed end
function battle.paused() return running ~= nil and running.paused end
function battle.setSpeed(v)
    if not running then return end
    running.speed = v
    running.paused = false
    running.slow = nil
    applySpeed()
    log.info("battle speed %sx", tostring(v))
end
function battle.togglePause()
    if not running then return end
    running.paused = not running.paused
    running.slow = nil
    applySpeed()
    log.info("battle %s", running.paused and "paused" or "resumed")
end
-- How fast battle time goes now compared with real time (0 while paused or with no battle).
-- How fast battle time runs: the chosen speed, slowed during a kill cam's slow motion, 0 while paused.
local function timeScale() return running and (running.paused and 0 or running.speed * (running.slow and running.slow.factor or 1)) or 0 end

-- Homing Barrels (a challenge modifier): the game drops a barrel over a dead enemy that hovers until it can
-- home in on a player. In a battle each barrel is pointed at the nearest living unit of the other team (the
-- team of the unit it came from), and barrels left at the end are removed.
local BARREL_CLASS = "/Game/Blueprint/Destructible/Barrel/BP_Destructible_EnemyHomingBarrel.BP_Destructible_EnemyHomingBarrel_C"
local barrels = {} -- every homing barrel created since the mod started (UE4SS tells us; searching is unreliable)
pcall(NotifyOnNewObject, BARREL_CLASS, function(b) barrels[#barrels + 1] = b end)
local function homingBarrels()
    local out, keep = {}, {}
    for _, b in ipairs(barrels) do
        if b:IsValid() then
            keep[#keep + 1] = b
            -- (barrels never have authority, and bIsExploded is not one of their fields: IsValid is the test)
            if not b:GetFullName():find("Default__", 1, true) then out[#out + 1] = b end
        end
    end
    barrels = keep
    return out
end
battle.homingBarrels = homingBarrels

-- The game's own homing (a physics push every 0.1 s, made for a big moving player) overshoots small units and
-- drifts off the island, so the sandbox flies each barrel straight at its target instead (no physics while it
-- homes, passing over units on the way); on arrival it is told it touched its target, the game's own
-- explode-on-touch path. A barrel that has reached its target is spent until the game parks it far away (it
-- reuses barrels) and drops it again.
local BARREL_SPEED = 1500 -- units per second
local NEAR = 5000         -- farther than this from every unit: parked by the game
local ABOVE = 250         -- it goes off this high above its target's middle
local barrelState = {}    -- barrel address -> "spent"
local barrelCounts = { flown = 0, arrived = 0, parked = 0 } -- (this battle's, logged at its end)
local function steerBarrels(r, dt)
    local barrels = homingBarrels()
    if #barrels == 0 then return end
    local teamOf = {}
    for _, u in ipairs(r.units) do teamOf[u.address] = u.team end
    for _, b in ipairs(barrels) do
        local key = b:GetAddress()
        local at = b:K2_GetActorLocation()
        local from
        for _, who in ipairs({ b.DamagingC, b:GetOwner() }) do
            if not from and who and who:IsValid() then from = teamOf[who:GetAddress()] end
        end
        local best, bestD, nearest = nil, nil, nil
        for _, u in ipairs(r.units) do
            if u.alive and alive(u.object) then
                local l = u.object:K2_GetActorLocation()
                local d = math.sqrt((l.X - at.X) ^ 2 + (l.Y - at.Y) ^ 2 + (l.Z - at.Z) ^ 2)
                if not nearest or d < nearest then nearest = d end
                if from and u.team ~= from and (not bestD or d < bestD) then best, bestD = u.object, d end
            end
        end
        if b.bHidden then
            -- (gone off and hidden by the game until it parks it: leave it alone)
        elseif not nearest or nearest > NEAR then
            if barrelState[key] == "spent" then barrelCounts.parked = barrelCounts.parked + 1 end
            barrelState[key] = nil -- (parked: free for its next drop)
        elseif barrelState[key] ~= "spent" and best then
            if barrelState[key] ~= "flying" then
                barrelState[key] = "flying"
                barrelCounts.flown = barrelCounts.flown + 1
                log.info("homing barrel from %s flies at a %s unit %.0f away", from, from == "red" and "blue" or "red", bestD)
            end
            b.HomingTarget = best
            pcall(function() if b.RootComponent:IsSimulatingPhysics() then b.RootComponent:SetSimulatePhysics(false) end end)
            -- (it comes down on its target from just above, so it does not go off inside the crowd)
            local tl = best:K2_GetActorLocation()
            tl.Z = tl.Z + ABOVE
            local dA = math.sqrt((tl.X - at.X) ^ 2 + (tl.Y - at.Y) ^ 2 + (tl.Z - at.Z) ^ 2)
            local step = math.min(dA, BARREL_SPEED * dt)
            if dA > 1 then
                b:K2_SetActorLocation({ X = at.X + (tl.X - at.X) / dA * step, Y = at.Y + (tl.Y - at.Y) / dA * step,
                    Z = at.Z + (tl.Z - at.Z) / dA * step }, false, {}, true) -- (no sweep: it flies over units on its way)
            end
            if dA < 60 then
                barrelState[key] = "spent"
                barrelCounts.arrived = barrelCounts.arrived + 1
                -- (moving it does not raise the collision the game waits for: tell it that it touched its target,
                -- the game's own explode-on-touch path)
                pcall(function() b:OnComponentHit(b.RootComponent, best, best.CapsuleComponent, { X = 0, Y = 0, Z = 0 }, {}) end)
            end
        end
    end
end

local function removeBarrels()
    if barrelCounts.flown > 0 then
        log.info("homing barrels: %d flown, %d reached their target, %d went off", barrelCounts.flown, barrelCounts.arrived, barrelCounts.parked)
    end
    barrelCounts = { flown = 0, arrived = 0, parked = 0 }
    for _, b in ipairs(homingBarrels()) do b:K2_DestroyActor() end
end

-- The game state's challenge modifiers: the battle's while it runs (native), the game's own again after.
local function setBattleModifiers(list)
    if type(TACS_SetBattleModifiers) ~= "function" then return end
    TACS_SetBattleModifiers(table.unpack(modifiers.gameIds(list or {})))
end

local function finish(winner)
    local r = running
    running = nil
    setSpeed(1)
    pcall(setBattleModifiers, nil)
    pcall(hazards.stop)
    pcall(removeBarrels)
    pcall(bringCrabBack)
    -- summons left at the end are removed (in the game they are not needed to clear an island either), and so
    -- are units spawned too late to take part (a summon whose spot search finished after the end)
    if type(TACS_TakeChildren) == "function" then
        local list = { TACS_TakeChildren() }
        for i = 1, #list, 3 do
            local e = game.findUnit(list[i])
            if alive(e) then e:K2_DestroyActor() end
        end
    end
    for _, u in ipairs(r.units) do
        if u.lesser and u.alive and alive(u.object) then
            u.alive = false
            u.object:K2_DestroyActor()
        end
    end
    local result = { winner = winner, seconds = now() - r.started, teams = { red = {}, blue = {} }, modifiers = {} }
    for _, m in ipairs(r.modifiers or {}) do result.modifiers[#result.modifiers + 1] = m.name end
    local best
    for _, u in ipairs(r.units) do
        local key = u.id .. "|" .. tostring(u.buff or 0) .. "|" .. strength.key(u.strength) .. (u.lesser and "|summoned" or "")
        local s = result.teams[u.team][key] or { id = u.id, buff = u.buff or 0, strength = strength.normalize(u.strength), summoned = u.lesser or nil,
            placed = 0, alive = 0, kills = 0 }
        s.placed, s.kills = s.placed + 1, s.kills + u.kills
        if u.alive then s.alive = s.alive + 1 end
        result.teams[u.team][key] = s
        if u.kills > 0 and (not best or u.kills > best.kills or (u.kills == best.kills and u.reached < best.reached)) then best = u end
    end
    if best then result.mvp = { team = best.team, id = best.id, buff = best.buff or 0, strength = strength.normalize(best.strength), kills = best.kills } end
    log.info("battle over: %s in %.1f s", tostring(winner), result.seconds)
    r.onEnd(result)
end

-- A Resurrecting unit came back: its copies around where it died (only while another unit still lives).
local function resurrect(u, at)
    local others = false
    for _, v in ipairs(running.units) do if v ~= u and v.alive then others = true break end end
    if not others then return end
    local unit = units.find(u.id)
    local n = (unit and COPIES[unit.category]) or 1
    for i = 1, n do
        local angle = (i - 1) * (2 * math.pi / n)
        local spot = { X = at.X + math.cos(angle) * 120, Y = at.Y + math.sin(angle) * 120, Z = at.Z }
        local entry, err = army.spawnCopy(u.team, u.id, u.buff, spot, 0, u.start, u.strength)
        if entry then
            local c = { object = entry.object, address = entry.address, team = u.team, id = u.id,
                buff = u.buff, strength = u.strength, start = u.start, alive = true, kills = 0, reached = math.huge, copy = true }
            running.units[#running.units + 1] = c
            tintBar(c)
        else
            log.info("a %s copy could not spawn: %s", u.id, tostring(err))
        end
    end
    log.info("%s %s came back as %d copies", u.team, u.id, n)
end

local function tick(id)
    if not running or running.serial ~= id then return end
    local byAddress = {}
    for _, u in ipairs(running.units) do byAddress[u.address] = u end
    adoptChildren(byAddress)
    local t = now()
    for _, u in ipairs(running.units) do
        if u.alive then
            local o = u.object
            local how = not alive(o) and "gone" or o.bIsEliminated and "eliminated" or nil
            if not how then
                local l = o:K2_GetActorLocation()
                if l.Z < u.start.Z - FALLEN then how = "fell off" end
            end
            local dead = how ~= nil
            if dead then
                log.info("%s %s %s", u.team, u.id, how)
                u.alive = false
                -- (one that fell off stays dead: its copies would only fall after it)
                if u.buff == RESURRECTING and not u.copy and how ~= "fell off" and alive(o) then
                    local l = o:K2_GetActorLocation()
                    resurrect(u, { X = l.X, Y = l.Y, Z = l.Z })
                end
                local killer = alive(o) and o.EliminatingC
                local k = killer and killer:IsValid() and byAddress[killer:GetAddress()]
                if k and k ~= u then
                    k.kills = k.kills + 1
                    k.reached = now()
                end
                if killFn then
                    local at
                    if alive(o) then local l = o:K2_GetActorLocation() at = { X = l.X, Y = l.Y, Z = l.Z } end
                    pcall(killFn, { team = u.team, id = u.id, how = how, at = at, kills = u.kills,
                        killer = (k and k ~= u) and { team = k.team, id = k.id, kills = k.kills } or nil })
                end
                -- (it would keep falling forever: the game only removes what it eliminated)
                if how == "fell off" and alive(o) then
                    o:K2_DestroyActor()
                    log.info("%s %s removed (fell off)", u.team, u.id)
                end
            end
        end
    end
    running.ticks = (running.ticks or 0) + 1
    if running.ticks % 4 == 0 then for _, u in ipairs(running.units) do tintBar(u) end end
    local c = counts()
    if tickFn then pcall(tickFn, c, t - running.started) end
    local redGone, blueGone = c.red == 0, c.blue == 0
    if redGone or blueGone then
        return finish((redGone and blueGone) and nil or (redGone and "blue" or "red"))
    end
    if running.limit > 0 and t - running.started >= running.limit then
        log.info("battle: time limit (%d s)", running.limit)
        return finish(nil)
    end
    ExecuteInGameThreadWithDelay(TICK_MS, log.guarded("battle", function() tick(id) end))
end

-- Starts a battle with the placed armies. onEnd(result) is called once it is over.
-- Returns false and a reason if it cannot start.
function battle.start(onEnd)
    if running then return false, "A battle is already running" end
    if army.count("red") == 0 or army.count("blue") == 0 then return false, "Both teams need at least one unit" end
    layout = army.layout()
    local active = modifiers.active()
    setBattleModifiers(active) -- (before the units spawn: some modifiers are read when a unit spawns)
    local list = {}
    for _, u in ipairs(army.start()) do
        list[#list + 1] = { object = u.object, address = u.address, team = u.team, id = u.id, buff = u.buff, strength = u.strength, start = u.start,
            alive = true, kills = 0, reached = math.huge }
    end
    serial = serial + 1
    running = { units = list, started = now(), onEnd = onEnd, serial = serial, limit = settings.get("timeLimit") or 0, modifiers = active,
        heavy = modifiers.has(active, "modHeavy"), speed = settings.get("battleSpeed") or 1, paused = false }
    if running.heavy then for _, u in ipairs(list) do pcall(makeHeavy, u.object) end end
    for _, u in ipairs(list) do tintBar(u) end
    local speed = running.speed
    applySpeed()
    pcall(moveCrabAway)
    local ok, err = pcall(hazards.start, modifiers.gameIds(active), list)
    if not ok then log.info("hazards did not start: %s", tostring(err)) end
    log.info("battle started: %d units, speed %sx, time limit %s", #list, tostring(speed), running.limit > 0 and (running.limit .. " s") or "off")
    ExecuteInGameThreadWithDelay(TICK_MS, log.guarded("battle", function() tick(serial) end))
    -- team rings follow their units smoothly, more often than the battle's own tick
    local id = serial
    local function follow()
        if not running or running.serial ~= id then return end
        army.followMarks()
        pcall(steerBarrels, running, MARKS_MS / 1000 * timeScale())
        ExecuteInGameThreadWithDelay(MARKS_MS, log.guarded("marks", follow))
    end
    follow()
    return true
end

-- Ends the running battle now, with no winner.
function battle.stop()
    if running then finish(nil) end
end

return battle
