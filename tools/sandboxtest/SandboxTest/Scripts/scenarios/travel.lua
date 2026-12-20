-- Direct scenario (headless or windowed): from the lobby to Volcanic Arena B and back: a second trip during the first is refused, the island has no
-- life of its own and its biome's look, the crab stands on it, the portal transition is over, and back in the
-- lobby everything is as before (its look too).
return function(T)
    local travel, game, ui = T.require("travel"), T.require("game"), T.require("ui")
    local GPS = StaticFindObject("/Script/Engine.Default__GameplayStatics")
    local function level(name)
        local lv = GPS:GetStreamingLevel(game.controller(), FName(name))
        return lv:IsValid() and lv:IsLevelLoaded() and lv:IsLevelVisible()
    end
    local function where() local l = game.pawn():K2_GetActorLocation() return { X = l.X, Y = l.Y, Z = l.Z } end
    local dist = T.dist
    local function livingEnemies()
        local n = 0
        for _, e in ipairs(FindAllOf("CrabEnemyC") or {}) do
            if e:IsValid() and not e:GetFullName():find("Default__", 1, true) and not e.bIsEliminated then n = n + 1 end
        end
        return n
    end

    if not T.headless() then T.burst("travel-out", 7) end
    T.later(T.headless() and 0 or 1500, function() -- (the picture burst needs a moment to start)
    T.check(game.inLobby(), "starts in the lobby")
    local home = where()
    local function dummies()
        local n = 0
        for _, e in ipairs(FindAllOf("CrabEnemyC") or {}) do
            if e:IsValid() and e:HasAuthority() and e:GetFullName():find("Lobby.Lobby:PersistentLevel", 1, true) then n = n + 1 end
        end
        return n
    end
    local dummiesBefore = dummies()
    local lobbyLook = FindFirstOf("CrabLM").LightingPresetIndex
    local function transitionOff() return type(travel.transitionPlaying) == "function" and not travel.transitionPlaying() end
    local wasInvulnerable, couldBeEliminated = game.pawn().bIsInvulnerable, game.pawn().HC.bCanBeEliminated
    -- the lobby's own things that live in the persistent world: the New Run portal and the win crowns
    local function persistentPortals()
        local shown, all = 0, 0
        for _, p in ipairs(FindAllOf("CrabPortal") or {}) do
            if p:IsValid() and p:GetFullName():find("Persistent.Persistent:PersistentLevel", 1, true) then
                all = all + 1
                if not p.bHidden then shown = shown + 1 end
            end
        end
        return shown, all
    end
    local function crowns()
        local list = {}
        for _, c in ipairs(FindAllOf("BP_PhysicsActor_Crown_C") or {}) do
            if c:IsValid() and c:HasAuthority() then local l = c:K2_GetActorLocation() list[#list + 1] = { a = c, z = l.Z } end
        end
        return list
    end
    local function crownsShown() local n = 0 for _, c in ipairs(crowns()) do if not c.a.bHidden then n = n + 1 end end return n end
    T.check(persistentPortals() > 0, "the lobby's New Run portal is shown in the lobby")
    -- under the white, a moving loading animation
    local hasLoading, loading = pcall(T.require, "loading")
    local loadSeen, loadFirst, loadMoved = false, nil, false
    local arrived, second
    local function watchLoading()
        if arrived then return end
        if hasLoading and ui.findShown("Loading") then
            loadSeen = true
            local v = loading.probe()
            if loadFirst == nil then loadFirst = v elseif math.abs(v - loadFirst) > 1 then loadMoved = true end
        end
        T.later(50, watchLoading)
    end
    T.later(0, watchLoading)
    travel.toIsland("Volcanic_Arena_B", function(ok, err) arrived = { ok = ok, err = err } end)
    travel.toIsland(T.island, function(ok, err) second = { ok = ok, err = err } end)
    T.check(second ~= nil and second.ok == false and second.err == "busy", "a second trip during the first is refused")

    T.waitFor("arrived on Volcanic_Arena_B", function() return arrived ~= nil end, 30000, function()
        T.check(arrived.ok, "trip reported success (" .. tostring(arrived.err) .. ")")
        T.check(travel.current() == "Volcanic_Arena_B", "travel.current() is the island")
        T.check(level("Volcanic_Arena_B") and not level("Lobby"), "island visible, lobby gone")
        T.check(not game.inLobby(), "game.inLobby() is false on the island")
        T.check(TACS_IsSandbox(), "sandbox hooks on")
        T.check(FindFirstOf("CrabGS").CurrentIsland == 0, "no run started (island 0)")
        T.check(FindFirstOf("CrabLM").LightingPresetIndex == 8, "the volcanic island has the volcanic look (preset " .. FindFirstOf("CrabLM").LightingPresetIndex .. ")")
        T.check(transitionOff(), "the transition is stopped on the island")
        local out = travel.lastTransition and travel.lastTransition() or {}
        T.check(out.covered, "under the white, the game's HUD was hidden")
        T.check(out.burst, "arriving, the crab's post-portal burst played")
        local hudShown = FindFirstOf("CrabPC").GameplayUI:GetVisibility() ~= 2
        T.check(hudShown, "the game's HUD is back on the island")
        T.check(loadSeen, "a loading animation was shown under the white")
        T.check(loadMoved, "...and it moved")
        T.check(not ui.findShown("Loading"), "the loading animation is gone on the island")
        T.later(5000, function()
            T.check(persistentPortals() == 0, "the lobby's New Run portal is hidden on the island")
            local before = crowns()
            T.check(crownsShown() == 0, string.format("no lobby crown is shown on the island (%d of %d)", crownsShown(), #before))
            T.check(livingEnemies() == 0, "no enemies of the island's own")
            local a = where()
            T.later(2000, function()
                T.check(math.abs(where().Z - a.Z) < 50, "the crab stands on the island")
                local fell = 0
                for _, c in ipairs(before) do
                    if c.a:IsValid() and math.abs(c.a:K2_GetActorLocation().Z - c.z) > 5 then fell = fell + 1 end
                end
                T.check(fell == 0, string.format("the hidden crowns stay where they were (%d moved)", fell))
                T.check(crownsShown() == 0, "...and crowns dropped meanwhile are hidden too")
                local back
                travel.toLobby(function(ok, err) back = { ok = ok, err = err } end)
                T.waitFor("back in the lobby", function() return back ~= nil end, 30000, function()
                    T.check(back.ok, "return reported success (" .. tostring(back.err) .. ")")
                    T.check(level("Lobby") and not level("Volcanic_Arena_B"), "lobby visible, island gone")
                    T.check(travel.current() == nil and game.inLobby(), "travel.current() nil, game.inLobby() true")
                    T.check(not TACS_IsSandbox(), "sandbox hooks off")
                    T.check(FindFirstOf("CrabLM").LightingPresetIndex == lobbyLook, "the lobby's look is back")
                    T.check(transitionOff(), "the transition is stopped in the lobby")
                    T.later(3000, function()
                        T.check(dist(where(), home) < 300, "the crab is back where it stood")
                        T.check(dummiesBefore > 0 and dummies() == dummiesBefore, string.format("the lobby's Target Dummies are back (%d of %d)", dummies(), dummiesBefore))
                        T.check(game.pawn().bIsInvulnerable == wasInvulnerable and game.pawn().HC.bCanBeEliminated == couldBeEliminated,
                            string.format("the crab can be hurt again as before (invulnerable %s, can be eliminated %s)",
                                tostring(game.pawn().bIsInvulnerable), tostring(game.pawn().HC.bCanBeEliminated)))
                        local portals = {}
                        for _, p in ipairs(FindAllOf("CrabPortal") or {}) do
                            local n = p:GetFullName()
                            for _, kind in ipairs({ "NewRun", "Arcade", "Holdout" }) do if n:find(kind, 1, true) then portals[kind] = true end end
                        end
                        T.check(portals.NewRun and portals.Arcade and portals.Holdout, "the lobby's portals are back")
                        local shown, all = persistentPortals()
                        T.check(all > 0 and shown == all, "the New Run portal is shown again")
                        T.check(#crowns() > 0 and crownsShown() == #crowns(), string.format("the crowns are shown again (%d of %d)", crownsShown(), #crowns()))
                        T.done()
                    end)
                end)
            end)
        end)
    end)
    end)
end
