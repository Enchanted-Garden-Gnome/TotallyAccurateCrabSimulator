// TACS - native (C++) UE4SS mod for Totally Accurate Crab Simulator.
//
// Teams for enemies, so two armies of the game's own enemies fight each other:
//   - Lua mods put characters on teams with TACS_SetTeam (see "Lua functions" below).
//   - In sandbox mode, a hit between two characters that both have a team lands only if the teams differ
//     (the game normally refuses every enemy-on-enemy hit), characters on different teams count as hostile
//     (so, for example, an enemy's melee hit can break another team's shield), and an enemy with a team
//     targets the nearest living character of another team instead of a player.
//   - Characters without a team (team 0), such as the player, follow the game's normal rules.
//
// Sandbox mode: TACS_SetSandbox from Lua (the Lua part switches it on when you arrive on an island and off when
// you leave), or a file named sandbox_on.txt in the mod folder at startup (used by tests).
// Until sandbox mode is switched on the first time, the mod does not change the game's code at all; after
// that the hooks stay installed but do exactly what the game does whenever sandbox mode is off.
#include <atomic>
#include <unordered_map>
#include <unordered_set>
#include <algorithm>
#include <cmath>
#include <vector>
#include <chrono>
#include <cstdint>
#include <cstring>
#include <filesystem>
#include <format>
#include <memory>
#include <string>

#include <DynamicOutput/DynamicOutput.hpp>
#include <LuaMadeSimple/LuaMadeSimple.hpp>
#include <Mod/CppUserModBase.hpp>
#include <Unreal/UClass.hpp>
#include <Unreal/UObject.hpp>
#include <Unreal/UObjectGlobals.hpp>
#include <polyhook2/Detour/x64Detour.hpp>

#define WIN32_LEAN_AND_MEAN
#include <Windows.h>

#include "Game.hpp"
#include "Picture.hpp"
#include "Teams.hpp"

using namespace RC;
using namespace RC::Unreal;
namespace Game = TACS::Game;
namespace Teams = TACS::Teams;

namespace
{
    bool g_found{}; // all game functions were found
    std::atomic<bool> g_sandbox{false};

    std::uint64_t g_can_damage_original{};
    std::uint64_t g_pick_target_original{};
    std::uint64_t g_is_hostile_original{};
    std::uint64_t g_init_stats_original{};
    std::uint64_t g_roll_chance_original{};
    std::uint64_t g_start_ai_original{};
    std::unique_ptr<PLH::x64Detour> g_start_ai_hook;
    std::uint64_t g_eliminated_original{};
    std::uint64_t g_queue_lesser_original{};
    std::uint64_t g_spawn_lesser_original{};
    std::uint64_t g_spawn_enemy_original{};
    std::uint64_t g_take_damage_original{};
    std::unique_ptr<PLH::x64Detour> g_take_damage_hook;
    bool g_one_hit{}; // the battle's challenge modifiers include One Hit
    std::uint64_t g_gather_blast_original{};
    std::unique_ptr<PLH::x64Detour> g_gather_blast_hook;
    std::uint64_t g_enemy_action_original{};
    std::unique_ptr<PLH::x64Detour> g_enemy_action_hook;
    std::unique_ptr<PLH::x64Detour> g_eliminated_hook;
    std::unique_ptr<PLH::x64Detour> g_queue_lesser_hook;
    std::unique_ptr<PLH::x64Detour> g_spawn_lesser_hook;
    std::unique_ptr<PLH::x64Detour> g_spawn_enemy_hook;
    std::unique_ptr<PLH::x64Detour> g_can_damage_hook;
    std::unique_ptr<PLH::x64Detour> g_pick_target_hook;
    std::unique_ptr<PLH::x64Detour> g_is_hostile_hook;
    std::unique_ptr<PLH::x64Detour> g_init_stats_hook;
    std::unique_ptr<PLH::x64Detour> g_roll_chance_hook;

    // While TACS_SpawnEnemy runs (game thread): the buff the new unit gets (-1 = not our spawn), and whether
    // its InitStats is running (so the random buff roll inside it says "no").
    int g_spawn_buff{-1};
    bool g_in_our_init{};
    // ...and the strength's four multipliers, when TACS_SpawnEnemy was given them (else the level's are kept).
    bool g_spawn_has_stats{};
    Game::EnemyStats g_spawn_stats{};

    // Every unit the sandbox spawned with a strength (game thread only): its team, multipliers and flags
    // (bit 0 Ultra Chaos, bit 1 looping: island 29 or later). Cleared by TACS_ClearTeams and when sandbox
    // mode goes off.
    constexpr int FLAG_ULTRA_CHAOS = 1;
    constexpr int FLAG_LOOPING = 2;
    constexpr std::uint8_t MODIFIER_ULTRA_CHAOS = 1; // ECrabDifficultyModifier::UltraChaos
    struct UnitInfo
    {
        int team{};
        Game::EnemyStats stats{};
        int flags{};
    };
    std::unordered_map<void*, UnitInfo> g_units;

    // A character's team; a sandbox unit that has died is gone from the team list but keeps its team here, so
    // what it left behind (death effects, shots still in the air) still counts as its team's.
    auto team_of(void* character) -> int
    {
        if (const int t = Teams::get(character)) return t;
        auto it = g_units.find(character);
        return it == g_units.end() ? 0 : it->second.team;
    }

    // Death spawns and summons of sandbox units (game thread only). While the game spawns a sandbox unit's
    // lesser enemies, g_lesser_parent is that unit; every child it spawns inherits its team and strength and
    // is listed in g_children until Lua takes the list (TACS_TakeChildren). from_death: the parent was dead when
    // the child spawned (a death spawn, which counts in a battle), else it is a summon.
    void* g_lesser_parent{};
    UnitInfo g_lesser_parent_info{};
    struct Child
    {
        void* child{};
        void* parent{};
        bool from_death{};
    };
    std::vector<Child> g_children;
    // While SpawnLesser runs with the faked run: the game state and its real match state. Each child itself is
    // spawned with the real one, so nothing of the child's own setup believes a run is in progress.
    struct LesserState
    {
        std::uint8_t* gs{};
        std::uint8_t real{};
    };
    LesserState g_lesser_state{};
    // While One Hit's TakeDamage sees a run (hooked_take_damage): the game state and its real match state. A
    // lethal hit eliminates the unit inside that call; the death must see the real state (death spawns are the
    // sandbox's own, not the run's).
    LesserState g_hit_state{};
    bool g_lesser_from_death{}; // the children being spawned are death spawns (set while hooked_eliminated spawns them)

    // The parent context above, saved on entry to a hook that sets it and put back on exit, so a nested call
    // (a child eliminated while its siblings are still being spawned) cannot clear it for the outer one.
    struct ParentContext
    {
        void* parent;
        UnitInfo info;
        bool from_death;
        LesserState state;
        ParentContext() : parent(g_lesser_parent), info(g_lesser_parent_info), from_death(g_lesser_from_death), state(g_lesser_state) {}
        ~ParentContext()
        {
            g_lesser_parent = parent;
            g_lesser_parent_info = info;
            g_lesser_from_death = from_death;
            g_lesser_state = state;
        }
    };
    std::unordered_set<void*> g_death_handled; // sandbox units whose death spawns were already rolled

    auto sandbox_unit(void* enemy) -> UnitInfo*
    {
        if (!g_sandbox.load(std::memory_order_relaxed) || !enemy) return nullptr;
        auto it = g_units.find(enemy);
        return it == g_units.end() ? nullptr : &it->second;
    }

    // A sandbox unit that still exists (not destroyed or being destroyed). A destroyed unit can still get the
    // callback of its spawn-location query; the game never sees that in a run (it does not destroy units
    // mid-query), so for such a unit nothing is faked and the game's own check stops the spawn.
    auto live_sandbox_unit(void* enemy) -> UnitInfo*
    {
        auto* info = sandbox_unit(enemy);
        if (!info || !Game::is_live_character(reinterpret_cast<std::uintptr_t>(enemy))) return nullptr;
        return info;
    }

    // A multiplier as the game can use it: finite, not negative, at most 1e30 (huge islands would otherwise
    // reach infinity; the game itself caps max health at 1e12).
    auto safe_multiplier(double v) -> float
    {
        if (!(v >= 0.0)) return 0.0f; // NaN or negative
        return static_cast<float>(v > 1e30 ? 1e30 : v);
    }

    // Statistics for the log (only counted while sandbox mode is on).
    std::atomic<std::uint64_t> g_hits_allowed{0};  // team hits we let through
    std::atomic<std::uint64_t> g_hits_blocked{0};  // same-team hits we refused
    std::atomic<std::uint64_t> g_blast_hits_spared{0}; // blast hits on the blast owner's own team we took out
    std::atomic<std::uint64_t> g_blast_hits_other[3]{}; // blast hits on the other team, by the blast owner's team (TEST ONLY count)
    std::atomic<std::uint64_t> g_retargets{0};     // times an enemy got a target from another team
    // (tests) hits that landed on a team unit, by the attacker's team: [0] no team, [1] red, [2] blue
    std::atomic<std::uint64_t> g_hits_by_team[3]{};

    auto log_line(const std::wstring& text) -> void
    {
        Output::send<LogLevel::Normal>(STR("[TACS] {}\n"), text);
    }

    template <typename T>
    auto field(void* object, std::uintptr_t offset) -> T&
    {
        return *reinterpret_cast<T*>(static_cast<std::uint8_t*>(object) + offset);
    }

    // ----- hook: CanDamage -----
    auto hooked_can_damage(void* damage_info, void* target) -> bool
    {
        if (g_sandbox.load(std::memory_order_relaxed) && damage_info && target)
        {
            void* attacker = field<void*>(damage_info, Game::DAMAGE_INFO_ATTACKER);
            if (attacker && attacker != target)
            {
                const int ta = team_of(attacker); // (a dead unit's leftovers keep its team)
                const int tt = ta ? Teams::get(target) : 0;
                if (ta && tt)
                {
                    const bool allow = ta != tt;
                    (allow ? g_hits_allowed : g_hits_blocked).fetch_add(1, std::memory_order_relaxed);
                    if (allow && ta >= 1 && ta <= 2) g_hits_by_team[ta].fetch_add(1, std::memory_order_relaxed);
                    return allow;
                }
            }
            // during a battle with challenge modifiers, damage that belongs to no team (meteors, falling barrels
            // and landmines, burning and freezing ground) hurts units of either team
            if (Game::battle_modifiers_active() && (!attacker || !team_of(attacker)) && attacker != target && Teams::get(target))
            {
                g_hits_allowed.fetch_add(1, std::memory_order_relaxed);
                g_hits_by_team[0].fetch_add(1, std::memory_order_relaxed);
                return true;
            }
        }
        return reinterpret_cast<Game::CanDamageFn>(g_can_damage_original)(damage_info, target);
    }

    // ----- hook: IsHostile -----
    auto hooked_is_hostile(void* a, void* b) -> bool
    {
        if (g_sandbox.load(std::memory_order_relaxed) && a && b && a != b)
        {
            const int ta = team_of(a);
            const int tb = ta ? team_of(b) : 0;
            if (ta && tb) return ta != tb;
        }
        return reinterpret_cast<Game::IsHostileFn>(g_is_hostile_original)(a, b);
    }

    // ----- hook: the AI's target picker -----
    // The game's picker runs first (it also re-arms its own timer). For an enemy with a team we then
    // replace its choice: keep the current target while the enemy is mid-action and the target is a living
    // opponent (as the game does), otherwise take the nearest living opponent. No opponent left = no target.
    auto hooked_pick_target(void* aic) -> void
    {
        reinterpret_cast<Game::PickTargetFn>(g_pick_target_original)(aic);
        if (!g_sandbox.load(std::memory_order_relaxed) || !aic) return;

        void* enemy = field<void*>(aic, Game::AIC_OWNED_ENEMY);
        if (!enemy) return;
        const int team = Teams::get(enemy);
        if (!team) return;

        void* current = field<void*>(aic, Game::AIC_BEST_ENEMY);
        const int current_team = Teams::get(current);
        if (current && current_team && current_team != team && Game::is_alive(current) && Game::is_busy(enemy)) return;

        void* best = Teams::nearest_opponent(enemy, team);
        field<void*>(aic, Game::AIC_BEST_ENEMY) = best;
        field<void*>(enemy, Game::ENEMY_TARGET) = best;
        Game::update_focus(aic);
        if (best) g_retargets.fetch_add(1, std::memory_order_relaxed);
    }

    // ----- hooks: a sandbox unit's stats -----
    // For units the sandbox spawns, InitStats gets the chosen buff instead of a random one: EnemyBuff is set
    // first (the always-on buffs - Shielded, Armored, Regenerating, Resurrecting - read it) and the stat
    // multipliers are scaled as the game's own buff code does (0x140c82f70): Healthy x2 health, Frenzied x2
    // action speed, Angered x1.5 damage, Speedy x2.25 movement speed. The random roll is refused, so a
    // difficulty modifier never re-buffs a sandbox unit. Jumpy's chances are set from Lua (AISettings).
    auto hooked_init_stats(void* enemy, Game::EnemyStats* stats) -> void
    {
        auto original = reinterpret_cast<Game::InitStatsFn>(g_init_stats_original);
        if (g_spawn_buff < 0 || !enemy || !stats) return original(enemy, stats);
        Game::EnemyStats changed = g_spawn_has_stats ? g_spawn_stats : *stats;
        switch (g_spawn_buff)
        {
        case 3: changed.health *= 2.0f; break;
        case 6: changed.damage *= 1.5f; break;
        case 7: changed.action_speed *= 2.0f; break;
        case 8: changed.movement_speed *= 2.25f; break;
        default: break;
        }
        field<std::uint8_t>(enemy, Game::ENEMY_BUFF) = static_cast<std::uint8_t>(g_spawn_buff);
        // with a strength, nothing of the run or the players changes the unit (Double Trouble, modifiers,
        // the elite/boss reduction off their own islands): hidden for this one call
        Game::NeutralRun saved{};
        const bool neutral = g_spawn_has_stats && Game::neutral_run_begin(&saved);
        g_in_our_init = true;
        original(enemy, &changed);
        g_in_our_init = false;
        if (neutral) Game::neutral_run_end(saved);
    }

    // The first action's wait follows the unit's own Ultra Chaos switch, not the run's: for a sandbox unit the
    // game state's difficulty modifiers are, for this one call, just Ultra Chaos or nothing.
    auto hooked_start_ai(void* aic) -> void
    {
        auto original = reinterpret_cast<Game::StartAIFn>(g_start_ai_original);
        if (!g_sandbox.load(std::memory_order_relaxed) || !aic) return original(aic);
        auto it = g_units.find(field<void*>(aic, Game::AIC_OWNED_ENEMY));
        if (it == g_units.end()) return original(aic);
        std::uint8_t modifiers[1]{MODIFIER_ULTRA_CHAOS};
        Game::RunSwap saved{};
        const bool swapped = Game::run_swap_begin(&saved, modifiers, (it->second.flags & FLAG_ULTRA_CHAOS) ? 1 : 0, -1);
        original(aic);
        if (swapped) Game::run_swap_end(saved);
    }

    // One Hit: the game applies it only during a run; for a sandbox unit hit during a battle with One Hit, the
    // check sees a run (match state 3) for this one call.
    auto hooked_take_damage(void* hc, void* damage_info) -> std::uint64_t
    {
        auto original = reinterpret_cast<Game::TakeDamageFn>(g_take_damage_original);
        if (!g_one_hit || !hc || !live_sandbox_unit(field<void*>(hc, Game::HC_OWNER))) return original(hc, damage_info);
        std::uint8_t saved{};
        auto* gs = Game::match_state_begin(&saved);
        const LesserState outer = g_hit_state;
        g_hit_state = {gs, saved};
        const auto result = original(hc, damage_info);
        g_hit_state = outer;
        Game::match_state_end(gs, saved);
        return result;
    }

    // A sandbox unit's proximity explode (slugs, Pufferfish): the game only looks for players near it, so next to
    // the other army it would never go off (the unit only exploded when something killed it). After the game's own
    // check, a living unit of the other team within the same reach (1.5x the explosion radius around the unit +
    // 2 m up, plus a little for the target's size) fires it the game's way: the unit hits itself, and the explosion
    // is its death. Game thread only.
    constexpr float PROXIMITY_TARGET_SIZE = 100.0f; // the game tests overlap with the target's capsule
    auto hooked_enemy_action(void* enemy) -> void
    {
        void* action = enemy ? field<void*>(enemy, Game::ENEMY_CURRENT_ACTION) : nullptr; // (read before: the call may end it)
        reinterpret_cast<Game::EnemyActionFn>(g_enemy_action_original)(enemy);
        if (!g_sandbox.load(std::memory_order_relaxed) || !action || !Game::is_proximity_explode(action)) return;
        const int team = Teams::get(enemy);
        if (!team || field<std::uint8_t>(enemy, Game::ACTOR_ROLE) != Game::ROLE_AUTHORITY || !Game::is_alive(enemy)) return;
        void* aoe = field<void*>(action, Game::PROXIMITY_EXPLOSION_AOE);
        if (!aoe) return;
        const float reach = field<float>(aoe, Game::AOE_RADIUS) * 1.5f + PROXIMITY_TARGET_SIZE;
        void* other = Teams::nearest_opponent(enemy, team);
        if (!other) return;
        auto from = Game::location(enemy);
        from.z += 200.0f;
        const auto to = Game::location(other);
        const float dx = to.x - from.x, dy = to.y - from.y, dz = to.z - from.z;
        if (dx * dx + dy * dy + dz * dz > reach * reach) return;
        Game::explode_self(enemy);
    }

    // Enemy blasts (homing barrels, bombs): in the sandbox both armies are enemies, so a blast picks its targets
    // the way a player's does (no "enemy blast" trace), and then the blast owner's own team is taken out of the
    // hits (the game applies them without asking CanDamage). Game thread only.
    struct BlastHits
    {
        std::uint8_t* data;
        std::int32_t count;
        std::int32_t capacity;
    };
    auto hooked_gather_blast(std::uint64_t a1, std::uint64_t hits, std::uint64_t a3, std::uint64_t a4, std::uint64_t a5,
                             std::uint64_t damage_info, std::uint64_t from_enemy, std::uint64_t a8, std::uint64_t a9) -> std::uint64_t
    {
        const bool sandbox = g_sandbox.load(std::memory_order_relaxed);
        if (sandbox) from_enemy &= ~std::uint64_t{0xFF};
        const auto result = reinterpret_cast<Game::GatherBlastTargetsFn>(g_gather_blast_original)(a1, hits, a3, a4, a5, damage_info,
                                                                                                  from_enemy, a8, a9);
        if (!sandbox || !hits || !damage_info) return result;
        void* attacker = field<void*>(reinterpret_cast<void*>(damage_info), Game::DAMAGE_INFO_ATTACKER);
        const int team = attacker ? team_of(attacker) : 0;
        auto* list = reinterpret_cast<BlastHits*>(hits);
        if (!team || !list->data) return result;
        std::int32_t kept = 0;
        for (std::int32_t i = 0; i < list->count; ++i)
        {
            std::uint8_t* hit = list->data + i * Game::BLAST_HIT_SIZE;
            void* character = *reinterpret_cast<void**>(hit);
            if (character && team_of(character) == team)
            {
                for (const auto block : Game::BLAST_HIT_BLOCKS) Game::free_memory(*reinterpret_cast<void**>(hit + block));
                g_blast_hits_spared.fetch_add(1, std::memory_order_relaxed);
                continue;
            }
            if (character && team_of(character) && team <= 2) g_blast_hits_other[team].fetch_add(1, std::memory_order_relaxed);
            if (kept != i) std::memmove(list->data + kept * Game::BLAST_HIT_SIZE, hit, Game::BLAST_HIT_SIZE);
            ++kept;
        }
        list->count = kept;
        return result;
    }

    // ----- hooks: death spawns and summons of sandbox units -----
    // The game only spawns lesser enemies during a run. For a sandbox unit the queue and the spawn see a run
    // in progress (match state 3) for the length of the call; nothing else changes.
    auto hooked_queue_lesser(void* enemy, void* classes) -> void
    {
        auto original = reinterpret_cast<Game::QueueLesserFn>(g_queue_lesser_original);
        if (!live_sandbox_unit(enemy)) return original(enemy, classes);
        std::uint8_t saved{};
        auto* gs = Game::match_state_begin(&saved);
        original(enemy, classes);
        Game::match_state_end(gs, saved);
    }

    auto hooked_spawn_lesser(void* enemy, void* query_result) -> void
    {
        auto original = reinterpret_cast<Game::SpawnLesserFn>(g_spawn_lesser_original);
        auto* info = live_sandbox_unit(enemy);
        if (!info) return original(enemy, query_result);
        const ParentContext outer;
        g_lesser_parent = enemy;
        g_lesser_parent_info = *info;
        std::uint8_t saved{};
        auto* gs = Game::match_state_begin(&saved);
        g_lesser_state = {gs, saved};
        original(enemy, query_result);
        Game::match_state_end(gs, saved);
    }

    // LM::SpawnEnemy: a child of a sandbox unit gets the parent's strength (as a sandbox spawn with no buff),
    // is never counted toward the island, and joins the parent's team. Every other spawn is the game's.
    auto hooked_spawn_enemy(void* level_manager, void* enemy_class, void* location, void* rotation, bool count) -> void*
    {
        auto original = reinterpret_cast<Game::SpawnEnemyFn>(g_spawn_enemy_original);
        if (!g_lesser_parent) return original(level_manager, enemy_class, location, rotation, count);
        const UnitInfo parent = g_lesser_parent_info;
        void* parent_address = g_lesser_parent;
        g_spawn_buff = g_init_stats_hook ? 0 : -1;
        g_spawn_has_stats = true;
        g_spawn_stats = parent.stats;
        std::uint8_t modifiers[1]{MODIFIER_ULTRA_CHAOS};
        Game::RunSwap swap{};
        const bool swapped = Game::run_swap_begin(&swap, modifiers, (parent.flags & FLAG_ULTRA_CHAOS) ? 1 : 0, (parent.flags & FLAG_LOOPING) ? 29 : 1);
        if (g_lesser_state.gs) Game::match_state_end(g_lesser_state.gs, g_lesser_state.real);
        void* child = original(level_manager, enemy_class, location, rotation, false);
        if (g_lesser_state.gs)
        {
            std::uint8_t ignored{};
            Game::match_state_begin(&ignored);
        }
        if (swapped) Game::run_swap_end(swap);
        g_spawn_buff = -1;
        g_spawn_has_stats = false;
        if (child)
        {
            if (parent.team) Teams::set(reinterpret_cast<std::uintptr_t>(child), parent.team);
            g_units[child] = parent;
            g_death_handled.erase(child); // (a new unit at a reused address)
            g_children.push_back(Child{child, parent_address, g_lesser_from_death || !Game::is_alive(parent_address)});
        }
        return child;
    }

    // After a sandbox unit's elimination: its on-death spawns. The game does them only during a run, through
    // its location query; queuing that query from here for a dying unit corrupted memory (the unit is torn down
    // while the query is pending). So the native part spawns them itself, as the game's spawn does for a dead
    // parent: the unit's own list and chance, the game's spawn function, "from death" set, half health; they
    // stand in a small ring at the parent's position instead of at queried spots. Lesser units have none.
    auto hooked_eliminated(void* enemy) -> void
    {
        // (inside One Hit's hit the game state says "run": the death sees the real state, then the hit goes on)
        struct RealStateForDeath
        {
            LesserState hit = g_hit_state;
            RealStateForDeath()
            {
                if (hit.gs) Game::match_state_end(hit.gs, hit.real);
                g_hit_state = {};
            }
            ~RealStateForDeath()
            {
                g_hit_state = hit;
                std::uint8_t ignored{};
                if (hit.gs) Game::match_state_begin(&ignored);
            }
        } const real_state;
        // (the game also calls this again for a unit already eliminated; bIsEliminated is set by the caller after
        // this returns, so a unit is also remembered as handled)
        const bool was_eliminated = enemy && field<std::uint8_t>(enemy, Game::ENEMY_IS_ELIMINATED);
        reinterpret_cast<Game::EliminatedFn>(g_eliminated_original)(enemy);
        auto* info = was_eliminated ? nullptr : sandbox_unit(enemy);
        if (!info || field<std::uint8_t>(enemy, Game::ENEMY_IS_LESSER)) return;
        if (!g_death_handled.insert(enemy).second) return;
        const auto count = field<std::int32_t>(enemy, Game::ENEMY_DEATH_SPAWNS + 8);
        auto* list = field<std::uintptr_t*>(enemy, Game::ENEMY_DEATH_SPAWNS);
        if (count <= 0 || !list) return;
        const std::vector<std::uintptr_t> classes(list, list + count); // (copied: spawning may change the unit)
        const float chance = field<float>(enemy, Game::ENEMY_DEATH_SPAWN_CHANCE);
        auto roll = reinterpret_cast<Game::RollChanceFn>(g_roll_chance_hook ? g_roll_chance_original : Game::g_functions.roll_chance);
        if (!roll(chance)) return;

        const Game::Vec3 at = Game::location(enemy);
        const UnitInfo parent_info = *info; // (copied: spawning adds to g_units, which may move the entry)
        const ParentContext outer;
        g_lesser_parent = enemy;
        g_lesser_parent_info = parent_info;
        g_lesser_from_death = true;
        g_lesser_state = {};
        for (std::int32_t i = 0; i < count; ++i)
        {
            const float angle = 6.2831853f * static_cast<float>(i) / static_cast<float>(count);
            const Game::Vec3 spot{at.x + 120.0f * std::cos(angle), at.y + 120.0f * std::sin(angle), at.z};
            std::wstring error;
            void* child = Game::spawn_enemy(classes[i], spot, 0.0f, &error);
            if (!child)
            {
                log_line(std::format(L"death spawn {} of {} failed: {}", i + 1, count, error));
                continue;
            }
            field<std::uint8_t>(child, Game::ENEMY_FROM_DEATH) = 1;
            Game::halve_health(child);
        }
    }

    auto hooked_roll_chance(float percent) -> bool
    {
        if (g_in_our_init) return false;
        return reinterpret_cast<Game::RollChanceFn>(g_roll_chance_original)(percent);
    }

    auto install(std::unique_ptr<PLH::x64Detour>& hook, std::uintptr_t target, std::uint64_t callback, std::uint64_t* original, const wchar_t* name)
        -> bool
    {
        hook = std::make_unique<PLH::x64Detour>(static_cast<std::uint64_t>(target), callback, original);
        if (hook->hook())
        {
            log_line(std::format(L"hooked {}", name));
            return true;
        }
        hook.reset();
        log_line(std::format(L"hooking {} failed", name));
        return false;
    }

    auto set_sandbox(bool on) -> bool
    {
        if (on && !g_can_damage_hook)
        {
            if (!g_found)
            {
                log_line(L"cannot switch sandbox mode on: not all game functions were found (game updated?)");
                return false;
            }
            if (!install(g_can_damage_hook, Game::g_functions.can_damage, reinterpret_cast<std::uint64_t>(&hooked_can_damage),
                         &g_can_damage_original, L"CanDamage"))
            {
                return false;
            }
            if (!install(g_pick_target_hook, Game::g_functions.pick_target, reinterpret_cast<std::uint64_t>(&hooked_pick_target),
                         &g_pick_target_original, L"PickTarget"))
            {
                g_can_damage_hook->unHook();
                g_can_damage_hook.reset();
                return false;
            }
            if (!install(g_is_hostile_hook, Game::g_functions.is_hostile, reinterpret_cast<std::uint64_t>(&hooked_is_hostile),
                         &g_is_hostile_original, L"IsHostile"))
            {
                g_pick_target_hook->unHook();
                g_pick_target_hook.reset();
                g_can_damage_hook->unHook();
                g_can_damage_hook.reset();
                return false;
            }
            // the stat hooks only matter for the sandbox's own spawns; without them buffs just do not apply
            if (install(g_init_stats_hook, Game::g_functions.init_stats, reinterpret_cast<std::uint64_t>(&hooked_init_stats),
                        &g_init_stats_original, L"InitStats") &&
                !install(g_roll_chance_hook, Game::g_functions.roll_chance, reinterpret_cast<std::uint64_t>(&hooked_roll_chance),
                         &g_roll_chance_original, L"RollChance"))
            {
                g_init_stats_hook->unHook();
                g_init_stats_hook.reset();
            }
            install(g_start_ai_hook, Game::g_functions.start_ai, reinterpret_cast<std::uint64_t>(&hooked_start_ai),
                    &g_start_ai_original, L"StartAI");
            if (Game::g_functions.take_damage)
            {
                install(g_take_damage_hook, Game::g_functions.take_damage, reinterpret_cast<std::uint64_t>(&hooked_take_damage),
                        &g_take_damage_original, L"TakeDamage");
            }
            if (Game::g_functions.gather_blast_targets)
            {
                install(g_gather_blast_hook, Game::g_functions.gather_blast_targets, reinterpret_cast<std::uint64_t>(&hooked_gather_blast),
                        &g_gather_blast_original, L"GatherBlastTargets");
            }
            if (Game::g_functions.enemy_action && Game::g_functions.apply_damage)
            {
                install(g_enemy_action_hook, Game::g_functions.enemy_action, reinterpret_cast<std::uint64_t>(&hooked_enemy_action),
                        &g_enemy_action_original, L"EnemyAction");
            }
            // death spawns and summons: all four or none
            const auto& f = Game::g_functions;
            if (f.eliminated && f.queue_lesser && f.spawn_lesser)
            {
                const bool ok =
                    install(g_queue_lesser_hook, f.queue_lesser, reinterpret_cast<std::uint64_t>(&hooked_queue_lesser), &g_queue_lesser_original,
                            L"QueueLesser") &&
                    install(g_spawn_lesser_hook, f.spawn_lesser, reinterpret_cast<std::uint64_t>(&hooked_spawn_lesser), &g_spawn_lesser_original,
                            L"SpawnLesser") &&
                    install(g_spawn_enemy_hook, f.spawn_enemy, reinterpret_cast<std::uint64_t>(&hooked_spawn_enemy), &g_spawn_enemy_original,
                            L"SpawnEnemy") &&
                    install(g_eliminated_hook, f.eliminated, reinterpret_cast<std::uint64_t>(&hooked_eliminated), &g_eliminated_original,
                            L"Eliminated");
                if (!ok)
                {
                    for (auto* h : {&g_eliminated_hook, &g_spawn_enemy_hook, &g_spawn_lesser_hook, &g_queue_lesser_hook})
                    {
                        if (*h) (*h)->unHook();
                        h->reset();
                    }
                    log_line(L"death spawns and summons stay off");
                }
            }
        }
        if (!on)
        {
            Game::set_battle_modifiers(nullptr, 0);
            g_one_hit = false;
            g_units.clear();
            g_children.clear();
            g_death_handled.clear();
        }
        g_sandbox = on;
        log_line(on ? L"sandbox mode ON" : L"sandbox mode OFF");
        return true;
    }

    // ----- Lua functions -----
    // Registered into every Lua mod (UE4SS calls on_lua_start for each one). Call them from the game thread only
    // (the mod's own code, or inside ExecuteInGameThread): the state they touch is shared with the game's hooks
    // without a lock. Characters and classes are passed as addresses (obj:GetAddress() in Lua); the native side
    // checks that an address is a live character.
    //   TACS_SetTeam(address, team) -> bool   team 0 removes; false if the address is not a live character
    //   TACS_GetTeam(address) -> integer      0 = no team
    //   TACS_ClearTeams()                     every team, every unit record, pending children
    //   TACS_SetSandbox(on) -> bool           false if sandbox mode could not be switched on
    //   TACS_IsSandbox() -> bool
    //   TACS_SpawnEnemy(class_address, x, y, z, yaw, team[, buff[, health, movement, action, damage[, flags]]])
    //       -> address, or 0 and an error message. Spawns with the game's own spawn function (snapped to the
    //       ground), not counted toward the island, on `team` (0 = none). `buff` (ECrabEnemyBuff, 0 = none) is
    //       applied as the game applies buffs (no random buff is rolled); the four multipliers and flags give it a
    //       strength (strength.lua: as the same enemy on a chosen island, with difficulty switches).
    //   TACS_TakeChildren() -> child1, parent1, fromDeath1, child2, ...: the units sandbox units spawned since
    //       the last call (addresses, addresses, booleans; fromDeath = a death spawn, else a summon).
    //   TACS_SetBattleModifiers(m1, m2, ...) -> bool: the battle's challenge modifiers (ECrabChallengeModifier
    //       numbers) in the game state until called again; no arguments gives the game state its own back.
    //   TACS_SpawnHazard(kind, x, y, z, damage[, owner]) -> true, or false and why: one hazard of an arena
    //       challenge modifier (21-25), as the game spawns it.
    //   TACS_UnitStats(address) -> health, movement, action, damage: a spawned unit's stat multipliers.
    //   TACS_ClearPicture(black_path, white_path, out_path[, size]) -> true, or false and a reason: combines a
    //       capture in front of a black backdrop and the same capture in front of a white one into a see-through
    //       PNG at out_path (Picture.hpp), making its folder if needed; with size, cropped to what is visible,
    //       centred and scaled to size x size. Paths are UTF-8; / or \ both work.
    //   TACS_MakeFolder(path) -> bool         makes a folder and its missing parents (Lua cannot)
    // For tests only (tools/sandboxtest): TACS_GameEnemyStats, TACS_LevelEnemyStats, TACS_HitStats,
    // TACS_AIStartTimer (described where they are registered).
    auto utf8_to_wide(const std::string& s) -> std::wstring
    {
        std::wstring w(static_cast<size_t>(MultiByteToWideChar(CP_UTF8, 0, s.data(), static_cast<int>(s.size()), nullptr, 0)), L'\0');
        MultiByteToWideChar(CP_UTF8, 0, s.data(), static_cast<int>(s.size()), w.data(), static_cast<int>(w.size()));
        return w;
    }

    auto wide_to_utf8(const std::wstring& w) -> std::string
    {
        std::string s(static_cast<size_t>(WideCharToMultiByte(CP_UTF8, 0, w.data(), static_cast<int>(w.size()), nullptr, 0, nullptr, nullptr)), '\0');
        WideCharToMultiByte(CP_UTF8, 0, w.data(), static_cast<int>(w.size()), s.data(), static_cast<int>(s.size()), nullptr, nullptr);
        return s;
    }

    auto register_lua(const LuaMadeSimple::Lua& lua) -> void
    {
        lua.register_function("TACS_MakeFolder", [](const LuaMadeSimple::Lua& l) -> int {
            const std::string path(l.get_string());
            l.set_bool(TACS::Picture::make_folder(utf8_to_wide(path)));
            return 1;
        });
        lua.register_function("TACS_ClearPicture", [](const LuaMadeSimple::Lua& l) -> int {
            // (copied at once: get_string takes the value off the stack)
            const std::string black(l.get_string()), white(l.get_string()), out(l.get_string());
            const int size = l.get_stack_size() > 0 && l.is_integer() ? static_cast<int>(l.get_integer()) : 0;
            const auto wide = utf8_to_wide;
            std::string error;
            if (TACS::Picture::make_clear(wide(black), wide(white), wide(out), &error, size))
            {
                l.set_bool(true);
                return 1;
            }
            l.set_bool(false);
            l.set_string(error);
            return 2;
        });
        lua.register_function("TACS_SetTeam", [](const LuaMadeSimple::Lua& l) -> int {
            const auto address = static_cast<std::uintptr_t>(l.get_integer());
            const auto team = static_cast<int>(l.get_integer());
            l.set_bool(Teams::set(address, team));
            return 1;
        });
        lua.register_function("TACS_GetTeam", [](const LuaMadeSimple::Lua& l) -> int {
            const auto address = static_cast<std::uintptr_t>(l.get_integer());
            l.set_integer(Teams::get(reinterpret_cast<void*>(address)));
            return 1;
        });
        lua.register_function("TACS_ClearTeams", [](const LuaMadeSimple::Lua&) -> int {
            Teams::clear();
            g_units.clear();
            g_children.clear();
            g_death_handled.clear();
            return 0;
        });
        lua.register_function("TACS_SetSandbox", [](const LuaMadeSimple::Lua& l) -> int {
            const bool on = l.get_bool();
            l.set_bool(set_sandbox(on) && g_sandbox == on);
            return 1;
        });
        lua.register_function("TACS_IsSandbox", [](const LuaMadeSimple::Lua& l) -> int {
            l.set_bool(g_sandbox.load());
            return 1;
        });
        // TEST ONLY: TACS_GameEnemyStats(island, nightmare, ultraChaos, impossible) -> health, movement, action,
        // damage as the game computes them (Game::game_enemy_stats), or nothing. TACS_LevelEnemyStats() -> the
        // level's current four.
        lua.register_function("TACS_GameEnemyStats", [](const LuaMadeSimple::Lua& l) -> int {
            const auto island = static_cast<int>(l.get_integer());
            const bool nightmare = l.get_bool();
            const bool ultra_chaos = l.get_bool();
            const bool impossible = l.get_bool();
            Game::EnemyStats s{};
            if (!Game::game_enemy_stats(island, nightmare, ultra_chaos, impossible, &s)) return 0;
            l.set_number(s.health);
            l.set_number(s.movement_speed);
            l.set_number(s.action_speed);
            l.set_number(s.damage);
            return 4;
        });
        // TACS_SetBattleModifiers(m1, m2, ...) -> bool: the battle's challenge modifiers (ECrabChallengeModifier
        // numbers) in the game state until called again; no arguments gives the game state its own back.
        lua.register_function("TACS_SetBattleModifiers", [](const LuaMadeSimple::Lua& l) -> int {
            std::vector<std::uint8_t> list;
            while (l.get_stack_size() > 0 && l.is_integer())
            {
                const auto m = l.get_integer();
                if (m >= 1 && m <= 26) list.push_back(static_cast<std::uint8_t>(m));
            }
            g_one_hit = std::find(list.begin(), list.end(), std::uint8_t{1}) != list.end();
            l.set_bool(Game::set_battle_modifiers(list.data(), static_cast<std::int32_t>(list.size())));
            return 1;
        });
        // TEST ONLY: TACS_HitStats() -> hits landed on team units by attackers with no team, by red, by blue; blast
        // hits taken out because they would have hit the blast owner's own team; blast hits on the other team by
        // red-owned and by blue-owned blasts (all counted since the game started).
        lua.register_function("TACS_HitStats", [](const LuaMadeSimple::Lua& l) -> int {
            for (auto& c : g_hits_by_team) l.set_integer(static_cast<std::int64_t>(c.load()));
            l.set_integer(static_cast<std::int64_t>(g_blast_hits_spared.load()));
            l.set_integer(static_cast<std::int64_t>(g_blast_hits_other[1].load()));
            l.set_integer(static_cast<std::int64_t>(g_blast_hits_other[2].load()));
            return 6;
        });
        // TACS_SpawnHazard(kind, x, y, z, damage[, owner]) -> true, or false and why: one hazard of an arena
        // challenge modifier (kind = its ECrabChallengeModifier, 21-25) at (x, y) near height z, with this damage
        // multiplier, belonging to `owner` (a character's address; it hurts that character's enemies).
        lua.register_function("TACS_SpawnHazard", [](const LuaMadeSimple::Lua& l) -> int {
            const auto kind = static_cast<std::uint8_t>(l.get_integer());
            Game::Vec3 at{};
            at.x = static_cast<float>(l.get_number());
            at.y = static_cast<float>(l.get_number());
            at.z = static_cast<float>(l.get_number());
            const auto damage = static_cast<float>(l.get_number());
            const auto owner = l.is_integer() ? static_cast<std::uintptr_t>(l.get_integer()) : std::uintptr_t{0};
            std::wstring error;
            const bool ok = g_sandbox.load() && Game::spawn_hazard(kind, at, damage, owner, &error);
            l.set_bool(ok);
            if (ok) return 1;
            const std::wstring why = g_sandbox.load() ? error : L"sandbox mode is off";
            l.set_string(wide_to_utf8(why));
            return 2;
        });
        // TACS_TakeChildren(): see the list above.
        lua.register_function("TACS_TakeChildren", [](const LuaMadeSimple::Lua& l) -> int {
            int n = 0;
            for (const auto& c : g_children)
            {
                l.set_integer(static_cast<std::int64_t>(reinterpret_cast<std::uintptr_t>(c.child)));
                l.set_integer(static_cast<std::int64_t>(reinterpret_cast<std::uintptr_t>(c.parent)));
                l.set_bool(c.from_death);
                n += 3;
            }
            g_children.clear();
            return n;
        });
        // TEST ONLY: TACS_AIStartTimer(address) -> the FTimerHandle value of a unit's first-action timer, or 0.
        lua.register_function("TACS_AIStartTimer", [](const LuaMadeSimple::Lua& l) -> int {
            l.set_integer(static_cast<std::int64_t>(Game::ai_start_timer(static_cast<std::uintptr_t>(l.get_integer()))));
            return 1;
        });
        lua.register_function("TACS_UnitStats", [](const LuaMadeSimple::Lua& l) -> int {
            Game::EnemyStats s{};
            if (!Game::unit_stats(static_cast<std::uintptr_t>(l.get_integer()), &s)) return 0;
            l.set_number(s.health);
            l.set_number(s.movement_speed);
            l.set_number(s.action_speed);
            l.set_number(s.damage);
            return 4;
        });
        lua.register_function("TACS_LevelEnemyStats", [](const LuaMadeSimple::Lua& l) -> int {
            Game::EnemyStats s{};
            if (!Game::level_enemy_stats(&s)) return 0;
            l.set_number(s.health);
            l.set_number(s.movement_speed);
            l.set_number(s.action_speed);
            l.set_number(s.damage);
            return 4;
        });
        lua.register_function("TACS_SpawnEnemy", [](const LuaMadeSimple::Lua& l) -> int {
            const auto cls = static_cast<std::uintptr_t>(l.get_integer());
            Game::Vec3 at{};
            at.x = static_cast<float>(l.get_number());
            at.y = static_cast<float>(l.get_number());
            at.z = static_cast<float>(l.get_number());
            const auto yaw = static_cast<float>(l.get_number());
            const auto team = static_cast<int>(l.get_integer());
            int buff = 0;
            if (l.get_stack_size() > 0 && l.is_integer()) buff = static_cast<int>(l.get_integer());
            if (buff < 0 || buff > 9) buff = 0;
            // optional strength: health, movement, action, damage multipliers, then flags
            bool has_stats = false;
            Game::EnemyStats stats{};
            if (l.get_stack_size() >= 4 && l.is_number())
            {
                has_stats = true;
                stats.health = safe_multiplier(l.get_number());
                stats.movement_speed = safe_multiplier(l.get_number());
                stats.action_speed = safe_multiplier(l.get_number());
                stats.damage = safe_multiplier(l.get_number());
            }
            int flags = 0;
            if (has_stats && l.get_stack_size() > 0 && l.is_integer()) flags = static_cast<int>(l.get_integer());
            if (!g_found)
            {
                l.set_integer(0);
                l.set_string("game functions not found");
                return 2;
            }
            std::wstring error;
            g_spawn_buff = g_init_stats_hook ? buff : -1;
            g_spawn_has_stats = has_stats;
            g_spawn_stats = stats;
            // with a strength, the spawn (BeginPlay: the looping elites' and bosses' reduced damage at first)
            // sees the unit's own island side of 28 and Ultra Chaos switch, and no challenge modifiers
            std::uint8_t modifiers[1]{MODIFIER_ULTRA_CHAOS};
            Game::RunSwap swap{};
            const bool swapped = has_stats &&
                                 Game::run_swap_begin(&swap, modifiers, (flags & FLAG_ULTRA_CHAOS) ? 1 : 0, (flags & FLAG_LOOPING) ? 29 : 1);
            void* enemy = Game::spawn_enemy(cls, at, yaw, &error);
            if (swapped) Game::run_swap_end(swap);
            g_spawn_buff = -1;
            g_spawn_has_stats = false;
            if (enemy && has_stats)
            {
                g_units[enemy] = UnitInfo{team, stats, flags};
                g_death_handled.erase(enemy); // (a new unit at a reused address)
            }
            if (!enemy)
            {
                l.set_integer(0);
                l.set_string(wide_to_utf8(error));
                return 2;
            }
            if (team) Teams::set(reinterpret_cast<std::uintptr_t>(enemy), team);
            l.set_integer(static_cast<std::int64_t>(reinterpret_cast<std::uintptr_t>(enemy)));
            return 1;
        });
    }

    // The folder this mod was loaded from (ue4ss/Mods/TACS), found through our own DLL's path.
    auto mod_folder() -> std::filesystem::path
    {
        HMODULE self{};
        GetModuleHandleExW(GET_MODULE_HANDLE_EX_FLAG_FROM_ADDRESS | GET_MODULE_HANDLE_EX_FLAG_UNCHANGED_REFCOUNT,
                           reinterpret_cast<LPCWSTR>(&mod_folder), &self);
        wchar_t path[MAX_PATH]{};
        GetModuleFileNameW(self, path, MAX_PATH);
        return std::filesystem::path(path).parent_path().parent_path(); // .../TACS/dlls/main.dll -> .../TACS
    }
} // namespace

class TacsMod : public CppUserModBase
{
  public:
    TacsMod() : CppUserModBase()
    {
        ModName = STR("TACS");
        ModVersion = STR("0.6");
        ModDescription = STR("Totally Accurate Crab Simulator - native part");
        ModAuthors = STR("Totally Accurate Crab Simulator contributors");
        register_on_unreal_init(&on_unreal_init);
        log_line(L"native mod loaded");
    }

    ~TacsMod() override
    {
        g_sandbox = false;
        if (g_take_damage_hook) g_take_damage_hook->unHook();
        if (g_gather_blast_hook) g_gather_blast_hook->unHook();
        if (g_enemy_action_hook) g_enemy_action_hook->unHook();
        if (g_eliminated_hook) g_eliminated_hook->unHook();
        if (g_spawn_enemy_hook) g_spawn_enemy_hook->unHook();
        if (g_spawn_lesser_hook) g_spawn_lesser_hook->unHook();
        if (g_queue_lesser_hook) g_queue_lesser_hook->unHook();
        if (g_start_ai_hook) g_start_ai_hook->unHook();
        if (g_roll_chance_hook) g_roll_chance_hook->unHook();
        if (g_init_stats_hook) g_init_stats_hook->unHook();
        if (g_is_hostile_hook) g_is_hostile_hook->unHook();
        if (g_pick_target_hook) g_pick_target_hook->unHook();
        if (g_can_damage_hook) g_can_damage_hook->unHook();
    }

    auto on_lua_start(StringViewType,
                      LuaMadeSimple::Lua& lua,
                      LuaMadeSimple::Lua& main_lua,
                      LuaMadeSimple::Lua& async_lua,
                      LuaMadeSimple::Lua* hook_lua) -> void override
    {
        register_lua(lua);
        register_lua(main_lua);
        register_lua(async_lua);
        if (hook_lua) register_lua(*hook_lua);
    }

    auto on_update() -> void override
    {
        // While sandbox mode is on, report activity every 10 s (only when something changed).
        static auto last = std::chrono::steady_clock::now();
        static std::uint64_t last_total = 0;
        if (!g_sandbox) return;
        const auto now = std::chrono::steady_clock::now();
        if (now - last < std::chrono::seconds(10)) return;
        last = now;
        const auto allowed = g_hits_allowed.load(), blocked = g_hits_blocked.load(), retargets = g_retargets.load();
        if (allowed + blocked + retargets == last_total) return;
        last_total = allowed + blocked + retargets;
        log_line(std::format(L"sandbox: {} characters on teams, {} hits between teams, {} same-team hits blocked, {} retargets",
                             Teams::count(), allowed, blocked, retargets));
    }

  private:
    static auto on_unreal_init(CppUserModBase*) -> void
    {
        g_found = Game::find_functions();
        log_line(g_found ? L"all game functions found" : L"some game functions are missing; sandbox mode is unavailable");
        if (std::filesystem::exists(mod_folder() / "sandbox_on.txt"))
        {
            log_line(L"sandbox_on.txt found");
            set_sandbox(true);
        }
    }
};

#define TACS_API __declspec(dllexport)
extern "C"
{
    TACS_API CppUserModBase* start_mod()
    {
        return new TacsMod();
    }

    TACS_API void uninstall_mod(CppUserModBase* mod)
    {
        delete mod;
    }
}
