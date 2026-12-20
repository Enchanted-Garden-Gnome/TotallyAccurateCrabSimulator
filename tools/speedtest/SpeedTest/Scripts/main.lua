--[[ SpeedTest - test UE4SS mod: starts a run, sits on island 1 with an invulnerable crab while enemies
     attack, and logs how much game time passes per wall-clock second (optionally with time dilation and
     console commands such as "t.MaxFPS 0"). It never lets the run reach game over.

     The measurement runs for DURATION seconds, but stops early if the game changes the time dilation
     back by itself (it does this when an island is cleared), since the numbers would be meaningless.

     Installed and removed by speedtest.sh, which also backs up and restores your saves. Settings come
     from small files next to this script: OUTDIR, DILATION, DURATION, CONSOLE (one command per line). ]]
local dir = ((debug.getinfo(1, "S").source or ""):gsub("^@", ""):gsub("\\", "/")):match("^(.*/)")
local function readLine(n) local f = io.open(dir .. n, "r") local s = f and f:read("*l") if f then f:close() end return s end
local OUT, DIL, DUR = readLine("OUTDIR"), tonumber(readLine("DILATION") or "1"), tonumber(readLine("DURATION") or "60")
math.randomseed(math.floor(os.clock() * 1e6) + (tonumber(tostring({}):match("(%x+)$"), 16) or 0) % 1000003)
local ID = string.format("%d_%04d", os.time(), math.random(0, 9999))
local out = io.open(OUT .. "speed_" .. ID .. ".log", "w")
local function log(...) out:write(string.format(...), "\n") out:flush() end
local function valid(o) if o == nil then return false end local ok, v = pcall(function() return o:IsValid() end) return ok and v end
local function later(ms, fn) ExecuteInGameThreadWithDelay(ms, function() local ok, e = pcall(fn) if not ok then log("ERR %s", tostring(e)) end end) end
local function each(name, fn) for _, o in ipairs(FindAllOf(name) or {}) do if valid(o) and not o:GetFullName():find("Default__", 1, true) then fn(o) end end end
local function PC() local r each("CrabPC", function(p) if p:IsLocalController() then r = p end end) return r end
local function GS() return FindFirstOf("CrabGS") end
local GPS = StaticFindObject("/Script/Engine.Default__GameplayStatics")
local function finish(msg) log("DONE %s", msg or "") local f = io.open(OUT .. "speed_done_" .. ID .. ".txt", "w") f:write(msg or "x") f:close() end
local function alive() local n = 0 each("CrabEnemyC", function(e) if not e.bIsEliminated then n = n + 1 end end) return n end

local t0
local function sample()
    local pc = PC()
    local w, g, r = os.time(), GPS:GetTimeSeconds(pc), GPS:GetRealTimeSeconds(pc)
    local h = pc.Pawn.HC.HealthInfo
    local dts = {} for i = 1, 1 do dts[#dts + 1] = string.format("%.4f", GPS:GetWorldDeltaSeconds(pc)) end
    log("SAMPLE wall %d game %.2f real %.2f dt %s enemies %d hp %.0f island %d dil %.2f match %s timeLeft %s", w - t0.w, g - t0.g, r - t0.r, table.concat(dts, ","), alive(), h.CurrentHealth, GS().CurrentIsland, GPS:GetGlobalTimeDilation(pc), tostring(GS().MatchState), tostring(GS().CurrentIslandTimeRemaining))
    if DIL ~= 1 and math.abs(GPS:GetGlobalTimeDilation(pc) - DIL) > 0.01 then
        log("RESULT dilation was reset to %.2f by the game after %d s (match state %s); speed so far %.2fx", GPS:GetGlobalTimeDilation(pc),
            w - t0.w, tostring(GS().MatchState), (g - t0.g) / math.max(1, w - t0.w))
        return finish("dilation reset by the game")
    end
    if w - t0.w >= DUR then
        local dw, dg, dr = w - t0.w, g - t0.g, r - t0.r
        log("RESULT dilation %s wall %d s game %.1f s engine-real %.1f s speed %.2fx real-per-wall %.2f", tostring(DIL), dw, dg, dr, dg / dw, dr / dw)
        return finish(string.format("%.2f", dg / dw))
    end
    later(5000, sample)
end
local function start()
    -- line up with a fresh wall-clock second so the 1 s resolution of os.time costs < 1 s in total
    local s = os.time() while os.time() == s do end
    local pc = PC()
    t0 = { w = os.time(), g = GPS:GetTimeSeconds(pc), r = GPS:GetRealTimeSeconds(pc) }
    log("START dilation %s", tostring(DIL))
    later(5000, sample)
end
local n = 0
local function waitIsland()
    n = n + 1 local g, pc = GS(), PC()
    if n > 120 then return finish("never reached island 1") end
    if g.CurrentIsland >= 1 and valid(pc.Pawn) then
        pc.Pawn.bIsInvulnerable = true pc.Pawn.HC.bCanBeEliminated = false
        local cf = io.open(dir .. "CONSOLE", "r")
        if cf then for line in cf:lines() do if #line > 0 then
            StaticFindObject("/Script/Engine.Default__KismetSystemLibrary"):ExecuteConsoleCommand(pc, line, pc) log("console: %s", line) end end cf:close() end
        if DIL ~= 1 then GPS:SetGlobalTimeDilation(pc, DIL) end
        log("island %d, dilation now %.2f, enemies %d", g.CurrentIsland, GPS:GetGlobalTimeDilation(pc), alive())
        return later(8000, function() pc.Pawn.bIsInvulnerable = true pc.Pawn.HC.bCanBeEliminated = false start() end)
    end
    later(1000, waitIsland)
end
local tries = 0
local function wait()
    tries = tries + 1
    local ok, ready = pcall(function() return valid(PC()) and valid(PC().Pawn) and valid(GS()) end)
    if ok and ready then
        log("ready after %d tries", tries)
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
