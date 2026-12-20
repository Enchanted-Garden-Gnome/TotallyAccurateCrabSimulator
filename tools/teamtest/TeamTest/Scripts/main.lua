--[[ TeamTest - test UE4SS mod: starts a run, makes your crab invulnerable and splits island 1's enemies into
     two teams.
       - With the TACS native mod loaded (its TACS_SetTeam function exists), it only tells the native mod each
         enemy's team; targeting and damage between teams are up to the native mod.
       - Without it, it keeps pointing each enemy's AI at the nearest enemy of the other team itself.
     It logs targets, actions, distances, health and who eliminated whom, so you can see whether the
     enemies fight and hurt each other.

     The test ends as soon as the answer is clear:
       - one team has no enemies left for 5 s in a row (a team won),
       - no enemies at all for 5 s,
       - no enemy lost health and none died for STALL seconds (stalemate: attacks do no damage),
       - or after DURATION seconds at most.

     Where: ARENA "island" (default) starts a run and fights on island 1 with its own enemies (plus any ARMY);
     ARENA "lobby" stays in the lobby, where only the ARMY fights (needs the native mod);
     ARENA "/Game/Island/..." swaps the lobby's streamed level for that island's (engine level streaming, no run,
     no game callback), logs the island's own state (ISLAND / STREAM lines), then the ARMY fights there.
     ARMY spawns enemies with the native mod, e.g. "Crab*6@1 Ant*6@2" = 6 Crabs on team 1, 6 Ants on team 2.
     "ALL*1@1" spawns one of every type. A buff can be added: "Crab*4@1+Shielded" (names from ECrabEnemyBuff:
     Shielded, Armored, Healthy, Regenerating, Resurrecting, Angered, Frenzied, Speedy, Jumpy).
     Names are enemy blueprint ids without "BP_Enemy_" (see enemies.lua: mod/TACS/Scripts/unitlist.lua, copied in by teamtest.sh), or full display names with spaces
     removed. Team 1 spawns 15 m to one side of your crab, team 2 to the other.

     Installed and removed by teamtest.sh, which also backs up and restores your saves.
     Settings come from small files next to this script, written by teamtest.sh:
       OUTDIR (where team.log goes), DURATION (max seconds), STALL (seconds without damage), ARENA, ARMY. ]]
local dir = ((debug.getinfo(1, "S").source or ""):gsub("^@", ""):gsub("\\", "/")):match("^(.*/)")
local function readLine(n) local f = io.open(dir .. n, "r") local s = f and f:read("*l") if f then f:close() end return s end
local OUT = readLine("OUTDIR")
local DUR = tonumber(readLine("DURATION") or "") or 180
local STALL = tonumber(readLine("STALL") or "") or 20
local ARENA = readLine("ARENA") or "island"
local ARMY = readLine("ARMY") or ""
local MAP = ARENA:match("^/Game/") and ARENA or nil
local ONLY_SPAWNED = ARENA ~= "island"   -- lobby / map: only the enemies we spawn take part
local ENEMIES = dofile(dir .. "enemies.lua")
local out = io.open(OUT .. "team.log", "w")
local function log(...) out:write(string.format(...), "\n") out:flush() end
local function valid(o) if o == nil then return false end local ok, v = pcall(function() return o:IsValid() end) return ok and v end
local function later(ms, fn) ExecuteInGameThreadWithDelay(ms, function() local ok, e = pcall(fn) if not ok then log("ERR %s", tostring(e)) end end) end
local function each(name, fn) for _, o in ipairs(FindAllOf(name) or {}) do if valid(o) and not o:GetFullName():find("Default__", 1, true) then fn(o) end end end
local function PC() local r each("CrabPC", function(p) if p:IsLocalController() then r = p end end) return r end
local function GS() return FindFirstOf("CrabGS") end

-- Per-enemy bookkeeping, keyed by object address. Dead enemies keep their team and label (their kills
-- can still be credited), but an address can be reused by a later spawn: a living enemy at the address
-- of a counted-dead one is treated as a new enemy.
local team, label, lastHP, counted = {}, {}, {}, {}
local startPos, lastPos = {}, {}   -- to see whether enemies can move around (navigation)
local pendingTeam = {}             -- team of enemies we spawned, by address, until they join
local spawnedName = {}             -- enemy type we spawned, by address
local pendingBuff = {}             -- buff to give enemies we spawned, by address
local islandState                  -- defined further down (logs the island's own state)
local BUFFS = { Shielded = 1, Armored = 2, Healthy = 3, Regenerating = 4, Resurrecting = 5, Angered = 6, Frenzied = 7, Speedy = 8, Jumpy = 9 }
local nextTeam, serial = 1, 0
local stats = { cross = 0, same = 0, self = 0, unknown = 0, dead = { 0, 0 } }
local done = false
local t0 = os.time()
local function elapsed() return os.time() - t0 end
local function native() return type(TACS_SetTeam) == "function" end
-- report samples of enemies whose AI target is the player / nothing (after a 3 s grace period)
local targets = { samples = 0, player = 0, none = 0 }

local swapBack   -- set when an island was streamed in (ARENA = map): puts the lobby back before finishing
local function finish(msg)
    if done then return end
    done = true
    if swapBack then local sb = swapBack swapBack = nil return sb(function() done = false finish(msg) end) end
    log("SUMMARY after %d s: deaths T1 %d, T2 %d | kills by other team %d, by own team %d, self %d, unknown %d",
        elapsed(), stats.dead[1], stats.dead[2], stats.cross, stats.same, stats.self, stats.unknown)
    log("SUMMARY targets: %d enemy samples, targeting the player %d, no target %d (%s)",
        targets.samples, targets.player, targets.none, native() and "native mod" or "Lua steering")
    local moved, n = 0, 0
    for a, p in pairs(startPos) do local q = lastPos[a] if q then
        moved = moved + math.sqrt((q[1] - p[1]) ^ 2 + (q[2] - p[2]) ^ 2) n = n + 1 end end
    log("SUMMARY movement: %d enemies moved %.0f units on average (horizontal) in arena %s", n, n > 0 and moved / n or 0, ARENA)
    log("DONE %s", msg)
    local f = io.open(OUT .. "team_done.txt", "w") f:write(msg) f:close()
end

local function loc(a) local l = a:K2_GetActorLocation() return l.X, l.Y, l.Z end
local function dist(a, b) local ax, ay, az = loc(a) local bx, by, bz = loc(b) return math.sqrt((ax - bx) ^ 2 + (ay - by) ^ 2 + (az - bz) ^ 2) end
local function hp(e) return e.HC.HealthInfo.CurrentHealth end

local function enemies()
    local t = {}
    each("CrabEnemyC", function(e) if not e.bIsEliminated then
        local a = e:GetAddress()
        -- in the lobby only the enemies we spawned fight (the lobby's Target Dummies are enemies too)
        if ONLY_SPAWNED and (not team[a] or counted[a]) and not pendingTeam[a] then return end
        if not team[a] or counted[a] then
            counted[a] = nil
            serial = serial + 1
            if pendingBuff[a] then
                e.EnemyBuff = pendingBuff[a] pcall(function() e:OnRep_EnemyBuff() end)
                log("BUFF %s -> %d (now %d)", e.EnemyName:ToString(), pendingBuff[a], e.EnemyBuff) pendingBuff[a] = nil
            end
            if pendingTeam[a] then team[a] = pendingTeam[a] pendingTeam[a] = nil
            else team[a] = nextTeam nextTeam = 3 - nextTeam end
            label[a], lastHP[a] = string.format("%s#%d", e.EnemyName:ToString(), serial), hp(e)
            local x, y, z = loc(e) startPos[a] = { x, y } lastPos[a] = { x, y }
            log("JOIN team %d %s hp %.0f", team[a], label[a], hp(e))
            if native() and not TACS_SetTeam(a, team[a]) then log("ERR TACS_SetTeam refused %s", label[a]) end
        end
        t[#t + 1] = e
    end end)
    return t
end

-- Every 0.1 s: point each enemy at the nearest living enemy of the other team.
local overwrites = 0
local function steer()
    local list = enemies()
    for _, e in ipairs(list) do
        local a, best, bd = e:GetAddress(), nil, nil
        for _, o in ipairs(list) do
            if team[o:GetAddress()] ~= team[a] then local d = dist(e, o) if not bd or d < bd then best, bd = o, d end end
        end
        local aic = e.OwningAIC
        if valid(aic) and best then
            local cur = aic.BestEnemyC
            if valid(cur) and cur:GetAddress() ~= best:GetAddress() then overwrites = overwrites + 1 end
            aic.BestEnemyC = best
            pcall(function() aic:K2_SetFocus(best) end)
        end
    end
end

-- Every 0.5 s: record deaths (and who caused them) and watch for damage, for the exit conditions.
local lastActivity, oneSided, empty = os.time(), 0, 0
local function watch()
    each("CrabEnemyC", function(e)
        local a = e:GetAddress()
        if not team[a] or counted[a] then return end
        if e.bIsEliminated then
            counted[a] = true
            local by = e.EliminatingC
            local ka = valid(by) and by:GetAddress()
            local who = ka and (label[ka] or by:GetFullName()) or "unknown"
            if ka == a then stats.self = stats.self + 1
            elseif ka and team[ka] == team[a] then stats.same = stats.same + 1
            elseif ka and team[ka] then stats.cross = stats.cross + 1
            else stats.unknown = stats.unknown + 1 end
            stats.dead[team[a]] = stats.dead[team[a]] + 1
            log("DEAD T%d %s eliminated by %s", team[a], label[a], who)
            -- self-kills (slugs exploding) say nothing about enemies hurting each other
            if ka ~= a then lastActivity = os.time() end
        else
            local h = hp(e)
            if h < (lastHP[a] or h) then lastActivity = os.time() end
            lastHP[a] = h
            local x, y = loc(e) lastPos[a] = { x, y }
        end
    end)
end

local function report()
    local list, pawn = enemies(), PC().Pawn
    local alive = { 0, 0 }
    log("REPORT t=%ds alive %d native-retargets %d player hp %.0f", elapsed(), #list, overwrites, pawn.HC.HealthInfo.CurrentHealth)
    for _, e in ipairs(list) do
        local a = e:GetAddress()
        alive[team[a]] = alive[team[a]] + 1
        local aic = e.OwningAIC local tgt = valid(aic) and aic.BestEnemyC
        local tn = valid(tgt) and (label[tgt:GetAddress()] or (tgt:GetAddress() == pawn:GetAddress() and "PLAYER") or "?") or "none"
        local act = valid(e.CurrentActionDA) and e.CurrentActionDA:GetFName():ToString():gsub("DA_Action_", "") or "-"
        if elapsed() >= 3 then
            targets.samples = targets.samples + 1
            if tn == "PLAYER" then targets.player = targets.player + 1 elseif tn == "none" then targets.none = targets.none + 1 end
        end
        log("  T%d %-24s hp %6.0f buff %d tgt %-24s d %5.0f act %s", team[a], label[a], hp(e), e.EnemyBuff, tn, valid(tgt) and dist(e, tgt) or -1, act)
    end
    overwrites = 0
    return alive
end

-- Every second: decide whether the test is over.
local function judge()
    if done then return end
    local alive = { 0, 0 }
    for _, e in ipairs(enemies()) do local t = team[e:GetAddress()] alive[t] = alive[t] + 1 end
    if alive[1] + alive[2] == 0 then empty = empty + 1 else empty = 0 end
    if (alive[1] == 0) ~= (alive[2] == 0) then oneSided = oneSided + 1 else oneSided = 0 end
    if empty >= 5 then report() return finish("no enemies left") end
    if oneSided >= 5 then report() return finish(string.format("team %d won (%d left)", alive[1] > 0 and 1 or 2, alive[1] + alive[2])) end
    if os.time() - lastActivity >= STALL then report() return finish(string.format("stalemate: no damage for %d s", STALL)) end
    if elapsed() >= DUR then report() return finish("time limit") end
    later(1000, judge)
end

local function loop() if done then return end if not native() then steer() end later(100, loop) end
local function watcher() if done then return end watch() later(500, watcher) end
local function reporter() if done then return end report() if MAP then islandState("during") end later(3000, reporter) end

-- ARMY: spawn the listed enemies with the native mod.
local function findEnemy(name)
    local key = name:lower()
    for _, e in ipairs(ENEMIES) do
        if e.id:lower() == "bp_enemy_" .. key or e.name:gsub(" ", ""):lower() == key then return e end
    end
end
local function loadClass(e)
    local short = e.path:match("[^/]+$")
    local full = "/Game/" .. e.path .. "." .. short .. "_C"
    local c = StaticFindObject(full)
    if not valid(c) then pcall(LoadAsset, "/Game/" .. e.path) c = StaticFindObject(full) end
    return valid(c) and c or nil
end
local function spawnArmy()
    if ARMY == "" then return 0 end
    if not native() then log("ERR ARMY needs the native mod") return 0 end
    local px, py, pz = loc(PC().Pawn)
    local spawned, row = 0, { 0, 0 }
    local specs = {}
    for name, count, t, buff in ARMY:gmatch("([%w_]+)%*(%d+)@(%d)%+?(%a*)") do
        if buff ~= "" and not BUFFS[buff] then log("ERR unknown buff %s", buff) end
        if name == "ALL" then
            for _, e in ipairs(ENEMIES) do specs[#specs + 1] = { e.id:gsub("^BP_Enemy_", ""), tonumber(count), tonumber(t), BUFFS[buff] } end
        else specs[#specs + 1] = { name, tonumber(count), tonumber(t), BUFFS[buff] } end
    end
    for _, spec in ipairs(specs) do
        local name, count, t, buff = spec[1], spec[2], spec[3], spec[4]
        local e = findEnemy(name)
        local cls = e and loadClass(e)
        if not cls then log("ERR unknown or unloadable enemy %s", name) else
            for i = 1, count do
                local side = t == 1 and -1 or 1
                local x, y = px + side * (1500 + math.floor(row[t] / 12) * 400), py + (row[t] % 12 - 6) * 250
                row[t] = row[t] + 1
                local addr, err = TACS_SpawnEnemy(cls:GetAddress(), x, y, pz + 200, side == 1 and 180 or 0, t)
                if addr and addr ~= 0 then pendingTeam[addr] = t spawned = spawned + 1 spawnedName[addr] = e.id pendingBuff[addr] = buff
                else log("ERR spawning %s: %s", e.id, tostring(err)) end
            end
        end
    end
    log("ARMY spawned %d enemies", spawned)
    return spawned
end

local KSL = StaticFindObject("/Script/Engine.Default__KismetSystemLibrary")
islandState = function(tag)
    local g = GS()
    local natural = 0
    each("CrabEnemyC", function(e) local a = e:GetAddress()
        if not e.bIsEliminated and not team[a] and not pendingTeam[a] then natural = natural + 1 end end)
    local lm = FindFirstOf("CrabLM")
    log("ISLAND %s map %s | island %s type %s biome %s match %s timeLeft %s wave %s | natural enemies %d | LM %s | pawn %s",
        tag, g:GetFullName():match("/Game/[^%.]+") or "?", tostring(g.CurrentIsland), tostring(g.CurrentIslandType), tostring(g.Biome),
        tostring(g.MatchState), tostring(g.CurrentIslandTimeRemaining), tostring(g.GauntletCurrentWave), natural, tostring(valid(lm)), tostring(valid(PC().Pawn)))
end

local function begin()
    local pc = PC()
    pc.Pawn.bIsInvulnerable = true pc.Pawn.HC.bCanBeEliminated = false
    t0, lastActivity = os.time(), os.time()
    log("START %s in %s (max %d s, stalemate after %d s without damage)", native() and "native teams" or "Lua steering", ARENA, DUR, STALL)
    loop() watcher() reporter() later(1000, judge)
end

local n = 0
local function waitIsland()
    n = n + 1
    local g, pc = GS(), PC()
    if n > 120 then return finish("never reached island 1") end
    if g.CurrentIsland >= 1 and valid(pc.Pawn) then
        pc.Pawn.bIsInvulnerable = true pc.Pawn.HC.bCanBeEliminated = false
        log("island %d - waiting 6 s for spawns", g.CurrentIsland)
        return later(6000, function() spawnArmy() later(2000, begin) end)
    end
    later(1000, waitIsland)
end
local tries = 0
local function wait()
    tries = tries + 1
    local ok, ready = pcall(function() return valid(PC()) and valid(PC().Pawn) and valid(GS()) end)
    if ok and ready then
        log("ready after %d tries", tries)
        if MAP then
            return later(4000, function()
                if not native() then return finish("map arena needs the native mod") end
                islandState("lobby-before")
                local short = MAP:match("[^/]+$")
                local GPS = StaticFindObject("/Script/Engine.Default__GameplayStatics")
                local pc = PC()
                local pawn = pc.Pawn
                pawn.bIsInvulnerable = true pawn.HC.bCanBeEliminated = false
                -- hover while the ground is swapped, so the crab can never fall out of the world
                local mv = pawn.CharacterMovement
                local gravity = mv.GravityScale
                local home = pawn:K2_GetActorLocation()   -- where the crab stood in the lobby
                home = { X = home.X, Y = home.Y, Z = home.Z + 100 }
                mv.GravityScale = 0 mv:SetMovementMode(5, 0) -- MOVE_Flying
                local latent = 0
                local function info() latent = latent + 1 return { Linkage = latent, UUID = 7700 + latent, ExecutionFunction = FName("None"), CallbackTarget = nil } end
                log("TRAVEL unload Lobby, load %s (engine level streaming, no game callback)", short)
                GPS:UnloadStreamLevel(pc, FName("Lobby"), info(), false)
                later(1500, function()
                    GPS:LoadStreamLevel(PC(), FName(short), true, false, info())
                    local polls = 0
                    local function arrived()
                        polls = polls + 1
                        if polls > 60 then return finish("island level never became visible: " .. short) end
                        local ok, lv = pcall(function() return GPS:GetStreamingLevel(PC(), FName(short)) end)
                        local lobby = GPS:GetStreamingLevel(PC(), FName("Lobby"))
                        local loaded = ok and valid(lv) and lv:IsLevelLoaded() and lv:IsLevelVisible()
                        if polls == 1 or polls % 5 == 0 then
                            log("STREAM t=%ds island level %s loaded %s visible %s | lobby level %s loaded %s", polls,
                                tostring(ok and valid(lv)), tostring(ok and valid(lv) and lv:IsLevelLoaded()), tostring(ok and valid(lv) and lv:IsLevelVisible()),
                                tostring(valid(lobby)), tostring(valid(lobby) and lobby:IsLevelLoaded()))
                        end
                        if not loaded then return later(1000, arrived) end
                        log("ARRIVED: %s visible after %d s", short, polls)
                        swapBack = function(after)
                            local p = PC().Pawn
                            p.CharacterMovement.GravityScale = 0 p.CharacterMovement:SetMovementMode(5, 0)
                            log("RETURN unload %s, load Lobby", short)
                            GPS:UnloadStreamLevel(PC(), FName(short), info(), false)
                            later(1500, function()
                                GPS:LoadStreamLevel(PC(), FName("Lobby"), true, false, info())
                                local n2 = 0
                                local function back()
                                    n2 = n2 + 1
                                    local lv = GPS:GetStreamingLevel(PC(), FName("Lobby"))
                                    if not (valid(lv) and lv:IsLevelLoaded() and lv:IsLevelVisible()) and n2 < 30 then return later(1000, back) end
                                    local q = PC().Pawn
                                    -- put the crab back where it stood, so it lands on the lobby's floor
                                    q:K2_SetActorLocation(home, false, {}, true)
                                    q.CharacterMovement.GravityScale = gravity q.CharacterMovement:SetMovementMode(1, 0)
                                    later(3000, function()
                                        local portals = {} each("CrabPortal", function(pt) portals[#portals + 1] = pt:GetFullName():match("([%w_]+)$") or "?" end)
                                        local isl = GPS:GetStreamingLevel(PC(), FName(short))
                                        local x, y, z = loc(PC().Pawn)
                                        log("RETURNED lobby visible %s after %d s | island still loaded %s | portals: %s | pawn at %.0f %.0f %.0f",
                                            tostring(valid(lv) and lv:IsLevelVisible()), n2, tostring(valid(isl) and isl:IsLevelLoaded()), table.concat(portals, ", "), x, y, z)
                                        islandState("back in lobby")
                                        after()
                                    end)
                                end
                                later(1000, back)
                            end)
                        end
                        local p = PC().Pawn
                        p.bIsInvulnerable = true p.HC.bCanBeEliminated = false
                        p.CharacterMovement.GravityScale = gravity p.CharacterMovement:SetMovementMode(1, 0) -- MOVE_Walking (falls if in the air)
                        islandState("arrived")
                        later(5000, function() local x, y, z = loc(PC().Pawn) log("PAWN at %.0f %.0f %.0f (5 s)", x, y, z) islandState("after 5 s") end)
                        later(9000, function() local x, y, z = loc(PC().Pawn) log("PAWN at %.0f %.0f %.0f (9 s)", x, y, z) end)
                        later(10000, function()
                            islandState("after 10 s")
                            PC().Pawn.bIsInvulnerable = true PC().Pawn.HC.bCanBeEliminated = false
                            if not TACS_IsSandbox() then TACS_SetSandbox(true) end
                            if spawnArmy() == 0 then return finish("nothing spawned on the island") end
                            later(3000, begin)
                        end)
                    end
                    later(1000, arrived)
                end)
            end)
        end
        if ARENA == "lobby" then
            return later(4000, function()
                local pc = PC()
                pc.Pawn.bIsInvulnerable = true pc.Pawn.HC.bCanBeEliminated = false
                if not native() then return finish("lobby arena needs the native mod") end
                if not TACS_IsSandbox() then TACS_SetSandbox(true) end
                if spawnArmy() == 0 then return finish("nothing spawned") end
                later(3000, begin)
            end)
        end
        return later(4000, function()
            local np each("CrabPortal", function(p) if p:GetFullName():find("NewRun", 1, true) then np = p end end)
            if not np then return finish("no NewRun portal") end
            PC().Pawn:ServerInteract(np) later(1000, waitIsland)
        end)
    end
    if tries > 120 then return finish("never got a player") end
    later(1000, wait)
end
later(3000, wait)
