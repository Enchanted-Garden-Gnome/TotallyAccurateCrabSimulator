-- Direct scenario (headless, on an island): sandbox units split on death and summon as in the game, their
-- children on the parent's team with the parent's strength and no buff. A red Pumpkin (island 20) killed by a
-- strong blue unit can leave Mini Pumpkins (the game's chance is 25 %, so 20 Pumpkins are killed; from death,
-- half of island-20 health); an Elite Pumpkin (blue,
-- island 10) summons lesser Pumpkins with island-10 health. A Pumpkin spawned without a strength (not a
-- sandbox unit) still leaves nothing, and the game's match state is never left changed.
return function(T)
    local travel, game, units, strength = T.require("travel"), T.require("game"), T.require("units"), T.require("strength")
    local spawned, children = {}, {}
    local function find(address)
        for _, e in ipairs(FindAllOf("CrabEnemyC") or {}) do
            if e:IsValid() and e:GetAddress() == address then return e end
        end
    end
    local function spawn(id, at, team, s)
        local class = units.class(units.find(id)):GetAddress()
        local address
        if s then
            local m = strength.multipliers(s)
            address = TACS_SpawnEnemy(class, at.X, at.Y, at.Z, 0, team, 0, m.health, m.movement, m.action, m.damage, strength.flags(s))
        else
            address = TACS_SpawnEnemy(class, at.X, at.Y, at.Z, 0, team, 0)
        end
        local o = address and address ~= 0 and find(address)
        if o then spawned[#spawned + 1] = o end
        return o
    end
    local function S(island) return { island = island, nightmare = false, ultraChaos = false, impossible = false } end
    local function collect()
        if type(TACS_TakeChildren) ~= "function" then return end
        local list = { TACS_TakeChildren() }
        for i = 1, #list, 3 do
            local o = find(list[i])
            if o then children[#children + 1] = { object = o, parent = list[i + 1], fromDeath = list[i + 2] } end
        end
    end
    local kinds = {} -- child address -> reported as a death spawn
    local function childrenOf(parents, classId)
        collect()
        if type(parents) ~= "table" then parents = { [parents] = true } end
        local out = {}
        for _, c in ipairs(children) do
            if parents[c.parent] and c.object:IsValid() and c.object:GetClass():GetFName():ToString() == "BP_Enemy_" .. classId .. "_C" then
                out[#out + 1] = c.object
                kinds[c.object:GetAddress()] = c.fromDeath
            end
        end
        return out
    end
    local function looseOf(classId)
        local n = 0
        for _, e in ipairs(FindAllOf("CrabEnemyC") or {}) do
            if e:IsValid() and e:HasAuthority() and not e.bIsEliminated and e:GetClass():GetFName():ToString() == "BP_Enemy_" .. classId .. "_C" then n = n + 1 end
        end
        return n
    end
    local function health(o) return o.HC.HealthInfo.CurrentMaxHealth end
    local function near(a, b) return math.abs(a - b) <= math.abs(b) * 0.01 end
    local gs = FindFirstOf("CrabGS")
    local stateBefore = gs.MatchState

    local arrived
    travel.toIsland(T.island, function(ok) arrived = ok end)
    T.waitFor("arrived", function() return arrived ~= nil end, 30000, function()
        local c = game.pawn():K2_GetActorLocation()
        local function spot(dx, dy) return { X = c.X + dx, Y = c.Y + dy, Z = c.Z } end

        -- 1. a sandbox Pumpkin dies: Mini Pumpkins on its team with its strength
        local pumpkins, parents = {}, {}
        for i = 1, 20 do
            local angle = i * math.pi * 2 / 20
            local p = spawn("Pumpkin", spot(1300 + math.cos(angle) * 500, math.sin(angle) * 500), 1, S(20))
            if p then pumpkins[#pumpkins + 1] = p parents[p:GetAddress()] = true end
        end
        local rock = spawn("AncientRock", spot(1300, 0), 2, S(300))
        local function allDead()
            for _, p in ipairs(pumpkins) do if p:IsValid() and not p.bIsEliminated then return false end end
            return true
        end
        T.waitFor("Mini Pumpkins appear", function() return #childrenOf(parents, "MiniPumpkin") > 0 end, 60000, function()
            if rock and rock:IsValid() then rock:K2_DestroyActor() end -- (check them before anything hits them)
            T.later(300, function()
                local minis = {}
                for _, m in ipairs(childrenOf(parents, "MiniPumpkin")) do if not m.bIsEliminated then minis[#minis + 1] = m end end
                local red, fromDeath, strong = true, true, true
                for _, m in ipairs(minis) do
                    if TACS_GetTeam(m:GetAddress()) ~= 1 then red = false end
                    if kinds[m:GetAddress()] ~= true or not near(m.HC.HealthInfo.CurrentHealth, health(m) / 2) then fromDeath = false end
                    local base = m.HC.BaseMaxHealth * strength.multipliers(S(20)).health
                    if not near(health(m), base) then strong = false T.log("mini max health %.1f, expected %.1f", health(m), base) end
                end
                T.check(red, string.format("its %d Mini Pumpkins are on red", #minis))
                T.check(strong, "...with island-20 max health")
                T.check(fromDeath, "...reported as death spawns, starting at half of it")
                T.check(gs.MatchState == stateBefore, "the match state is as before")

                for _, o in ipairs(spawned) do if o:IsValid() and o:HasAuthority() then o:K2_DestroyActor() end end
                for _, ch in ipairs(children) do if ch.object:IsValid() and ch.object:HasAuthority() then ch.object:K2_DestroyActor() end end
                -- 2. a sandbox Elite Pumpkin summons lesser Pumpkins on its team with its strength
                local elite = spawn("ElitePumpkin", spot(-1500, 0), 2, S(10))
                local eliteAddress = elite and elite:GetAddress()
                local target = spawn("Crab", spot(-1100, 0), 1, S(1))
                if target then target.bIsInvulnerable = true target.HC.bCanBeEliminated = false end -- (keeps the Elite Pumpkin fighting)
                T.waitFor("the Elite Pumpkin summons", function() return #childrenOf(eliteAddress, "Pumpkin") > 0 end, 150000, function() -- (it summons rarely)
                    local summons = childrenOf(eliteAddress, "Pumpkin")
                    local blue, lesser, strong2 = true, true, true
                    for _, p in ipairs(summons) do
                        if TACS_GetTeam(p:GetAddress()) ~= 2 then blue = false end
                        if not p.bIsLesserEnemy or kinds[p:GetAddress()] ~= false then lesser = false end
                        if not near(health(p), p.HC.BaseMaxHealth * strength.multipliers(S(10)).health) then strong2 = false end
                    end
                    T.check(blue, string.format("its %d summons are on blue", #summons))
                    T.check(lesser, "...lesser enemies, reported as summons")
                    T.check(strong2, "...with island-10 health")
                    T.check(gs.MatchState == stateBefore, "the match state is still as before")
                    for _, o in ipairs(spawned) do if o:IsValid() and o:HasAuthority() then o:K2_DestroyActor() end end
                    for _, ch in ipairs(children) do if ch.object:IsValid() and ch.object:HasAuthority() then ch.object:K2_DestroyActor() end end

                    -- 3. a Pumpkin without a strength (not a sandbox unit) still leaves nothing
                    T.later(1000, function()
                        local before = looseOf("MiniPumpkin")
                        local plain = spawn("Pumpkin", spot(900, 600), 2, nil)
                        spawn("AncientRock", spot(1300, 600), 1, S(300))
                        spawn("Crab", spot(1000, 600), 1, S(300))
                        T.waitFor("the plain Pumpkin dies", function() return not plain:IsValid() or plain.bIsEliminated end, 40000, function()
                            T.later(6000, function()
                                T.check(looseOf("MiniPumpkin") == before, "a Pumpkin without a strength leaves no Mini Pumpkins")
                                for _, o in ipairs(spawned) do if o:IsValid() and o:HasAuthority() then o:K2_DestroyActor() end end
                                travel.toLobby(function() T.done() end)
                            end)
                        end)
                    end)
                end)
            end)
        end)
    end)
end
