#include "Game.hpp"
#include "Scan.hpp"

#include <format>
#include <vector>

#include <DynamicOutput/DynamicOutput.hpp>
#include <Unreal/UClass.hpp>
#include <Unreal/UObject.hpp>
#include <Unreal/UObjectArray.hpp>
#include <Unreal/UObjectGlobals.hpp>
#include <Unreal/FMemory.hpp>

#define WIN32_LEAN_AND_MEAN
#include <Windows.h>

using namespace RC;
using namespace RC::Unreal;

namespace TACS::Game
{
    Functions g_functions{};

    namespace
    {
        struct Wanted
        {
            const wchar_t* name;
            const char* pattern; // from tools/re/make_signature.py
            std::uintptr_t Functions::*slot;
            const wchar_t* off{}; // optional functions: what stays off without it
        };

        constexpr Wanted WANTED[] = {
            {L"CanDamage", "48 89 5C 24 08 57 48 83 EC 20 48 8B DA 48 8B F9 48 85 D2 74 28 48 8B 51 40", &Functions::can_damage},
            {L"IsHostile", "40 53 48 83 EC 20 48 8B DA 48 85 D2 74 75", &Functions::is_hostile},
            {L"PickTarget", "4C 8B DC 55 53 49 8D 6B A1 48 81 EC E8 00 00 00 48 8B 05 ?? ?? ?? ?? 48 33 C4 48 89 45 17 48 8B 01",
             &Functions::pick_target},
            {L"UpdateFocus", "40 53 48 83 EC 20 48 83 B9 68 03 00 00 00", &Functions::update_focus},
            {L"IsBusy", "48 83 B9 40 08 00 00 00 75 1E", &Functions::is_busy},
            {L"IsAlive", "80 B9 58 06 00 00 00 75 0C", &Functions::is_alive},
            {L"SpawnEnemy", "48 89 5C 24 18 55 56 57 48 81 EC 80 00 00 00 F2 0F 10 05 ?? ?? ?? ??", &Functions::spawn_enemy},
            {L"InitStats", "40 53 56 57 41 54 48 83 EC 78", &Functions::init_stats},
            {L"RollChance", "48 83 EC 38 0F 29 74 24 20 0F 28 F0 0F 2F 35 ?? ?? ?? ??", &Functions::roll_chance},
            {L"StartAI", "40 55 57 48 8D 6C 24 B1 48 81 EC E8 00 00 00", &Functions::start_ai},
        };

        // Optional (test helper only): missing it never switches the sandbox off.
        constexpr const char* SETUP_ENEMY_STATS = "48 89 5C 24 08 57 48 81 EC 80 00 00 00 48 8B 01";
        // optional: death spawns and summons in the sandbox
        constexpr Wanted OPTIONAL_FUNCTIONS[] = {
            {L"Eliminated", "4C 8B DC 55 53 57 41 55 41 56 49 8D 6B 98", &Functions::eliminated, L"death spawns and summons stay off"},
            {L"QueueLesser", "4C 8B DC 55 49 8D 6B A1 48 81 EC E0 00 00 00 48 8B 05 ?? ?? ?? ?? 48 33 C4 48 89 45 27 48 8B 01",
             &Functions::queue_lesser, L"death spawns and summons stay off"},
            {L"SpawnLesser", "4C 8B DC 49 89 53 10 53 55 48 81 EC B8 00 00 00", &Functions::spawn_lesser, L"death spawns and summons stay off"},
            {L"TakeDamage", "40 53 55 48 83 EC 68 80 B9 D8 00 00 00 00", &Functions::take_damage, L"the One Hit modifier stays off"},
            {L"SpawnDestructible", "48 89 6C 24 18 48 89 74 24 20 41 54 41 56 41 57 48 81 EC A0 00 00 00", &Functions::spawn_destructible,
             L"Barrel Rain and Landmine Rain stay off"},
            {L"SpawnStrike", "48 89 5C 24 08 48 89 6C 24 10 48 89 74 24 18 48 89 7C 24 20 41 56 48 81 EC A0 00 00 00 4C 8B F2 49 8B E8",
             &Functions::spawn_strike, L"Meteor Shower stays off"},
            {L"SpawnDamageArea", "48 89 5C 24 10 48 89 6C 24 18 56 41 56 41 57 48 81 EC B0 00 00 00", &Functions::spawn_damage_area,
             L"Freezing and Burning Ground stay off"},
            {L"GroundBelow", "48 89 5C 24 08 57 48 81 EC E0 00 00 00 48 8B DA 48 8B F9", &Functions::ground_below,
             L"the arena hazards stay off"},
            {L"EnemyAction", "4C 8B DC 55 53 49 8D 6B A1 48 81 EC F8 00 00 00 48 8B 05 ?? ?? ?? ?? 48 33 C4 48 89 45 17",
             &Functions::enemy_action, L"slugs and Pufferfish do not explode next to the other army"},
            {L"ApplyDamage", "40 53 48 83 EC 20 0F 57 C0 48 8B D9 0F 2F 41 08", &Functions::apply_damage,
             L"slugs and Pufferfish do not explode next to the other army"},
            {L"GatherBlastTargets", "4C 8B DC 55 57 49 8D AB A8 FD FF FF 48 81 EC 48 03 00 00 48 8B 05 ?? ?? ?? ?? 48 33 C4 48 89 85 60 01 00 00",
             &Functions::gather_blast_targets, L"enemy blasts do not hurt the other army"},
        };
        constexpr std::uintptr_t GS_MATCH_STATE = 0x278;
        constexpr std::uint8_t MATCH_IN_PROGRESS = 3;
        std::uintptr_t g_setup_enemy_stats{};

        // ACrabGS and ACrabLM fields used by the stats helper.
        constexpr std::uintptr_t GS_DIFFICULTY_MODIFIERS = 0x2A8; // TArray<ECrabDifficultyModifier> (bytes)
        constexpr std::uintptr_t GS_CURRENT_ISLAND = 0x2D4;
        constexpr std::uintptr_t GS_ISLAND_TYPE = 0x2D8;
        constexpr std::uintptr_t LM_ENEMY_STATS = 0x500;          // FCrabEnemyStats
        constexpr std::uintptr_t LM_ENEMY_COUNT_FACTOR = 0x51C;   // touched on Gauntlet islands
        constexpr std::uint8_t ISLAND_TYPE_ARENA = 4;
        constexpr std::uint8_t ISLAND_TYPE_ELITE = 10;
        constexpr std::uintptr_t GS_PLAYER_ARRAY_COUNT = 0x240;          // AGameStateBase::PlayerArray (count)
        constexpr std::uintptr_t GS_DIFFICULTY_MODIFIERS_COUNT = 0x2B0;
        constexpr std::uintptr_t GS_CHALLENGE_MODIFIERS_COUNT = 0x2F8;   // TArray<ECrabChallengeModifier> at 0x2F0
        constexpr std::uintptr_t ENEMY_STATS = 0x7BC;                    // ACrabEnemyC's copy of FCrabEnemyStats
        UObject* g_game_state{};
        using SetupEnemyStatsFn = void (*)(void* level_manager);

        struct RawArray
        {
            void* data;
            std::int32_t count, max;
        };

        auto find_game_state() -> UObject*
        {
            std::vector<UObject*> found;
            UObjectGlobals::FindAllOf(STR("CrabGS"), found);
            for (auto* object : found)
            {
                if (object && !object->HasAnyFlags(RF_ClassDefaultObject)) return object;
            }
            return nullptr;
        }

        // Kept free of C++ objects so the SEH guard works.
        auto guarded_setup_stats(std::uint8_t* gs, std::uint8_t* lm, int island, std::uint8_t* modifiers, std::int32_t count,
                                 EnemyStats* out) -> bool
        {
            __try
            {
                auto* array = reinterpret_cast<RawArray*>(gs + GS_DIFFICULTY_MODIFIERS);
                const RawArray saved_array = *array;
                const std::int32_t saved_island = *reinterpret_cast<std::int32_t*>(gs + GS_CURRENT_ISLAND);
                const std::uint8_t saved_type = gs[GS_ISLAND_TYPE];
                const EnemyStats saved_stats = *reinterpret_cast<EnemyStats*>(lm + LM_ENEMY_STATS);
                const float saved_factor = *reinterpret_cast<float*>(lm + LM_ENEMY_COUNT_FACTOR);

                *array = RawArray{modifiers, count, count};
                *reinterpret_cast<std::int32_t*>(gs + GS_CURRENT_ISLAND) = island;
                gs[GS_ISLAND_TYPE] = ISLAND_TYPE_ARENA;
                reinterpret_cast<SetupEnemyStatsFn>(g_setup_enemy_stats)(lm);
                *out = *reinterpret_cast<EnemyStats*>(lm + LM_ENEMY_STATS);

                *array = saved_array;
                *reinterpret_cast<std::int32_t*>(gs + GS_CURRENT_ISLAND) = saved_island;
                gs[GS_ISLAND_TYPE] = saved_type;
                *reinterpret_cast<EnemyStats*>(lm + LM_ENEMY_STATS) = saved_stats;
                *reinterpret_cast<float*>(lm + LM_ENEMY_COUNT_FACTOR) = saved_factor;
                return true;
            }
            __except (EXCEPTION_EXECUTE_HANDLER)
            {
                return false;
            }
        }

        UClass* g_crab_class{};
        UClass* g_enemy_class{};
        UClass* g_proximity_explode_class{};

        auto find_level_manager() -> UObject*
        {
            std::vector<UObject*> found;
            UObjectGlobals::FindAllOf(STR("CrabLM"), found);
            for (auto* object : found)
            {
                if (object && !object->HasAnyFlags(RF_ClassDefaultObject)) return object;
            }
            return nullptr;
        }

        // Does the global object array hold this exact object, alive? Kept free of C++ objects so the SEH
        // guard works: a bad address or index raises an access violation, which becomes "no".
        auto guarded_is_registered(UObject* object) -> bool
        {
            __try
            {
                const int32_t index = object->GetInternalIndex();
                if (index < 0) return false;
                auto* item = UObjectArray::IndexToObject(index);
                return item && item->GetUObject() == object && item->IsValid(false);
            }
            __except (EXCEPTION_EXECUTE_HANDLER)
            {
                return false;
            }
        }
    } // namespace

    auto find_functions() -> bool
    {
        const auto base = reinterpret_cast<std::uintptr_t>(GetModuleHandleW(nullptr));
        bool all = true;
        for (const auto& w : WANTED)
        {
            const auto r = scan_game_code(w.pattern);
            g_functions.*w.slot = r.address;
            if (r.address)
            {
                Output::send<LogLevel::Normal>(STR("[TACS] {}: +{:#x}\n"), w.name, r.address - base);
            }
            else
            {
                Output::send<LogLevel::Warning>(STR("[TACS] {}: not found ({} matches)\n"), w.name, r.matches);
                all = false;
            }
        }
        for (const auto& w : OPTIONAL_FUNCTIONS)
        {
            const auto r = scan_game_code(w.pattern);
            g_functions.*w.slot = r.address;
            if (r.address) Output::send<LogLevel::Normal>(STR("[TACS] {}: +{:#x}\n"), w.name, r.address - base);
            else Output::send<LogLevel::Warning>(STR("[TACS] {}: not found ({} matches); {}\n"), w.name, r.matches, w.off);
        }
        {
            const auto r = scan_game_code(SETUP_ENEMY_STATS);
            g_setup_enemy_stats = r.address;
            if (r.address) Output::send<LogLevel::Normal>(STR("[TACS] SetupEnemyStats (tests only): +{:#x}\n"), r.address - base);
            else Output::send<LogLevel::Normal>(STR("[TACS] SetupEnemyStats (tests only): not found ({} matches)\n"), r.matches);
        }
        g_crab_class = UObjectGlobals::StaticFindObject<UClass*>(nullptr, nullptr, STR("/Script/CrabChampions.CrabC"));
        g_enemy_class = UObjectGlobals::StaticFindObject<UClass*>(nullptr, nullptr, STR("/Script/CrabChampions.CrabEnemyC"));
        g_proximity_explode_class =
            UObjectGlobals::StaticFindObject<UClass*>(nullptr, nullptr, STR("/Script/CrabChampions.CrabProximityExplodeActionDA"));
        if (!g_crab_class || !g_enemy_class)
        {
            Output::send<LogLevel::Warning>(STR("[TACS] class CrabC or CrabEnemyC not found\n"));
            all = false;
        }
        return all;
    }

    auto is_alive(void* character) -> bool
    {
        return reinterpret_cast<IsAliveFn>(g_functions.is_alive)(character);
    }

    auto is_busy(void* enemy) -> bool
    {
        return reinterpret_cast<IsBusyFn>(g_functions.is_busy)(enemy);
    }

    auto update_focus(void* aic) -> void
    {
        reinterpret_cast<UpdateFocusFn>(g_functions.update_focus)(aic);
    }

    auto location(void* actor) -> Vec3
    {
        auto* root = *reinterpret_cast<std::uint8_t**>(static_cast<std::uint8_t*>(actor) + ACTOR_ROOT_COMPONENT);
        if (!root) return {};
        return *reinterpret_cast<Vec3*>(root + COMPONENT_LOCATION);
    }

    auto is_proximity_explode(void* action) -> bool
    {
        return action && g_proximity_explode_class && reinterpret_cast<UObject*>(action)->IsA(g_proximity_explode_class);
    }

    auto explode_self(void* enemy) -> void
    {
        if (!enemy || !g_functions.apply_damage) return;
        // the game's FCrabDamageInfo as 0x140c863a0 fills it for this hit (0x48 bytes)
        alignas(16) std::uint8_t info[0x50]{};
        *reinterpret_cast<void**>(info + 0x00) = enemy;                // the character hit
        *reinterpret_cast<std::uint32_t*>(info + 0x08) = 0x7F7FFFFF;   // damage: FLT_MAX
        info[0x0C] = 12;                                               // damage tag
        *reinterpret_cast<Vec3*>(info + 0x30) = location(enemy);       // where
        *reinterpret_cast<void**>(info + 0x40) = enemy;                // the attacker
        *reinterpret_cast<std::uint32_t*>(static_cast<std::uint8_t*>(enemy) + 0x654) = 0; // (the game clears it first)
        using ApplyDamageFn = void (*)(void* info);
        reinterpret_cast<ApplyDamageFn>(g_functions.apply_damage)(info);
        free_memory(*reinterpret_cast<void**>(info + 0x20)); // (two arrays the call may have filled)
        free_memory(*reinterpret_cast<void**>(info + 0x10));
    }

    auto is_live_character(std::uintptr_t address) -> bool
    {
        if (!address || !g_crab_class) return false;
        auto* object = reinterpret_cast<UObject*>(address);
        return guarded_is_registered(object) && object->IsA(g_crab_class);
    }

    auto game_enemy_stats(int island, bool nightmare, bool ultra_chaos, bool impossible, EnemyStats* out) -> bool
    {
        if (!g_setup_enemy_stats || !out) return false;
        auto* gs = find_game_state();
        auto* lm = find_level_manager();
        if (!gs || !lm) return false;
        std::uint8_t modifiers[3]{};
        std::int32_t count = 0;
        if (nightmare) modifiers[count++] = 0;   // ECrabDifficultyModifier::Nightmare
        if (ultra_chaos) modifiers[count++] = 1; // UltraChaos
        if (impossible) modifiers[count++] = 9;  // ImpossibleModeI
        return guarded_setup_stats(reinterpret_cast<std::uint8_t*>(gs), reinterpret_cast<std::uint8_t*>(lm), island, modifiers, count, out);
    }

    auto game_state() -> void*
    {
        if (g_game_state && guarded_is_registered(g_game_state) && !g_game_state->HasAnyFlags(RF_ClassDefaultObject)) return g_game_state;
        g_game_state = find_game_state();
        return g_game_state;
    }

    auto unit_stats(std::uintptr_t enemy, EnemyStats* out) -> bool
    {
        if (!out || !g_enemy_class || !is_live_character(enemy)) return false;
        auto* object = reinterpret_cast<UObject*>(enemy);
        if (!object->IsA(g_enemy_class)) return false;
        *out = *reinterpret_cast<EnemyStats*>(enemy + ENEMY_STATS);
        return true;
    }

    auto neutral_run_begin(NeutralRun* saved) -> bool
    {
        auto* gs = static_cast<std::uint8_t*>(game_state());
        if (!gs || !saved) return false;
        saved->gs = gs;
        saved->players = *reinterpret_cast<std::int32_t*>(gs + GS_PLAYER_ARRAY_COUNT);
        saved->difficulty = *reinterpret_cast<std::int32_t*>(gs + GS_DIFFICULTY_MODIFIERS_COUNT);
        saved->challenges = *reinterpret_cast<std::int32_t*>(gs + GS_CHALLENGE_MODIFIERS_COUNT);
        saved->island_type = gs[GS_ISLAND_TYPE];
        *reinterpret_cast<std::int32_t*>(gs + GS_PLAYER_ARRAY_COUNT) = 0;
        *reinterpret_cast<std::int32_t*>(gs + GS_DIFFICULTY_MODIFIERS_COUNT) = 0;
        if (!battle_modifiers_active()) *reinterpret_cast<std::int32_t*>(gs + GS_CHALLENGE_MODIFIERS_COUNT) = 0;
        gs[GS_ISLAND_TYPE] = ISLAND_TYPE_ELITE;
        return true;
    }

    auto neutral_run_end(const NeutralRun& saved) -> void
    {
        if (!saved.gs) return;
        *reinterpret_cast<std::int32_t*>(saved.gs + GS_PLAYER_ARRAY_COUNT) = saved.players;
        *reinterpret_cast<std::int32_t*>(saved.gs + GS_DIFFICULTY_MODIFIERS_COUNT) = saved.difficulty;
        *reinterpret_cast<std::int32_t*>(saved.gs + GS_CHALLENGE_MODIFIERS_COUNT) = saved.challenges;
        saved.gs[GS_ISLAND_TYPE] = saved.island_type;
    }

    auto run_swap_begin(RunSwap* saved, std::uint8_t* modifiers, std::int32_t count, int island) -> bool
    {
        auto* gs = static_cast<std::uint8_t*>(game_state());
        if (!gs || !saved) return false;
        auto* array = reinterpret_cast<RawArray*>(gs + GS_DIFFICULTY_MODIFIERS);
        saved->gs = gs;
        saved->modifiers = array->data;
        saved->count = array->count;
        saved->max = array->max;
        saved->challenges = *reinterpret_cast<std::int32_t*>(gs + GS_CHALLENGE_MODIFIERS_COUNT);
        saved->island = *reinterpret_cast<std::int32_t*>(gs + GS_CURRENT_ISLAND);
        saved->island_set = island >= 0;
        *array = RawArray{modifiers, count, count};
        // a battle's chosen challenge modifiers stay visible; otherwise the run's are hidden
        if (!battle_modifiers_active()) *reinterpret_cast<std::int32_t*>(gs + GS_CHALLENGE_MODIFIERS_COUNT) = 0;
        if (island >= 0) *reinterpret_cast<std::int32_t*>(gs + GS_CURRENT_ISLAND) = island;
        return true;
    }

    auto run_swap_end(const RunSwap& saved) -> void
    {
        if (!saved.gs) return;
        *reinterpret_cast<RawArray*>(saved.gs + GS_DIFFICULTY_MODIFIERS) = RawArray{saved.modifiers, saved.count, saved.max};
        *reinterpret_cast<std::int32_t*>(saved.gs + GS_CHALLENGE_MODIFIERS_COUNT) = saved.challenges;
        if (saved.island_set) *reinterpret_cast<std::int32_t*>(saved.gs + GS_CURRENT_ISLAND) = saved.island;
    }

    namespace
    {
        constexpr std::uintptr_t GS_CHALLENGE_MODIFIERS = 0x2F0;
        struct BattleModifiers
        {
            bool active{};
            std::uint8_t* gs{};
            RawArray saved{};   // the game state's own array, given back at the end
            void* ours{};       // the list we installed (the game may have reallocated it since)
        } g_battle;
    } // namespace

    auto battle_modifiers_active() -> bool { return g_battle.active; }

    auto free_memory(void* block) -> void
    {
        if (block) (*GMalloc)->Free(block);
    }

    auto set_battle_modifiers(const std::uint8_t* modifiers, std::int32_t count) -> bool
    {
        auto* gs = static_cast<std::uint8_t*>(game_state());
        if (g_battle.active && g_battle.gs != gs) g_battle = {}; // (a different world: nothing of ours is left)
        if (!gs) return false;
        auto* array = reinterpret_cast<RawArray*>(gs + GS_CHALLENGE_MODIFIERS);
        if (count <= 0)
        {
            if (!g_battle.active) return true;
            if (array->data && array->data != g_battle.saved.data) (*GMalloc)->Free(array->data);
            *array = g_battle.saved;
            g_battle = {};
            return true;
        }
        // (the new list first: if it cannot be had, the game state keeps the list it has)
        const std::int32_t capacity = count < 8 ? 8 : count;
        auto* list = static_cast<std::uint8_t*>((*GMalloc)->Malloc(capacity));
        if (!list) return false;
        if (!g_battle.active)
        {
            g_battle.active = true;
            g_battle.gs = gs;
            g_battle.saved = *array;
        }
        else if (array->data && array->data != g_battle.saved.data)
        {
            (*GMalloc)->Free(array->data);
        }
        for (std::int32_t i = 0; i < count; ++i) list[i] = modifiers[i];
        *array = RawArray{list, count, capacity};
        g_battle.ours = list;
        return true;
    }

    auto halve_health(void* character) -> void
    {
        constexpr std::uintptr_t CHARACTER_HC = 0x4C0;   // ACrabC's health component (UCrabHC)
        constexpr std::uintptr_t HC_HEALTH = 0x108;      // UCrabHC::HealthInfo.CurrentHealth (HealthInfo at 0xFC)
        constexpr std::uintptr_t HC_MAX_HEALTH = 0x10C;  // UCrabHC::HealthInfo.CurrentMaxHealth
        auto* hc = *reinterpret_cast<std::uint8_t**>(static_cast<std::uint8_t*>(character) + CHARACTER_HC);
        if (!hc) return;
        *reinterpret_cast<float*>(hc + HC_HEALTH) = *reinterpret_cast<float*>(hc + HC_MAX_HEALTH) * 0.5f;
    }

    auto match_state_begin(std::uint8_t* saved) -> std::uint8_t*
    {
        auto* gs = static_cast<std::uint8_t*>(game_state());
        if (!gs || !saved) return nullptr;
        *saved = gs[GS_MATCH_STATE];
        gs[GS_MATCH_STATE] = MATCH_IN_PROGRESS;
        return gs;
    }

    auto match_state_end(std::uint8_t* gs, std::uint8_t saved) -> void
    {
        if (gs) gs[GS_MATCH_STATE] = saved;
    }

    auto ai_start_timer(std::uintptr_t enemy) -> std::uint64_t
    {
        if (!g_enemy_class || !is_live_character(enemy)) return 0;
        if (!reinterpret_cast<UObject*>(enemy)->IsA(g_enemy_class)) return 0;
        auto* aic = *reinterpret_cast<UObject**>(enemy + ENEMY_OWNING_AIC);
        if (!aic || !guarded_is_registered(aic)) return 0;
        return *reinterpret_cast<std::uint64_t*>(reinterpret_cast<std::uint8_t*>(aic) + AIC_START_TIMER);
    }

    auto level_enemy_stats(EnemyStats* out) -> bool
    {
        auto* lm = find_level_manager();
        if (!lm || !out) return false;
        *out = *reinterpret_cast<EnemyStats*>(reinterpret_cast<std::uint8_t*>(lm) + LM_ENEMY_STATS);
        return true;
    }

    namespace
    {
        // Kept free of C++ objects so the SEH guard works.
        auto guarded_spawn_hazard(std::uint8_t kind, void* lm, void* actor_class, Vec3* at, float damage, void* owner) -> bool
        {
            __try
            {
                const float no_rotation[3] = {0.0f, 0.0f, 0.0f};
                const float down[3] = {0.0f, 0.0f, -1.0f}; // (a strike's direction: it checks for ground along it)
                switch (kind)
                {
                case HAZARD_BARREL_RAIN:
                case HAZARD_LANDMINE_RAIN:
                    at->z += 5000.0f; // (the game's drop height)
                    reinterpret_cast<SpawnDestructibleFn>(g_functions.spawn_destructible)(lm, at, no_rotation, false, actor_class,
                                                                                         owner, damage, 0.0f);
                    return true;
                case HAZARD_METEOR_SHOWER:
                    at->z += 2000.0f; // (the game looks from 500 m up; in a battle the player's crab is up there)
                    reinterpret_cast<GroundBelowFn>(g_functions.ground_below)(lm, at);
                    reinterpret_cast<SpawnStrikeFn>(g_functions.spawn_strike)(lm, at, down, actor_class, owner, damage, 1.0f);
                    return true;
                default:
                    at->z += 2000.0f;
                    reinterpret_cast<GroundBelowFn>(g_functions.ground_below)(lm, at);
                    reinterpret_cast<SpawnDamageAreaFn>(g_functions.spawn_damage_area)(lm, at, actor_class, owner, damage, 1.0f);
                    return true;
                }
            }
            __except (EXCEPTION_EXECUTE_HANDLER)
            {
                return false;
            }
        }
    } // namespace

    auto spawn_hazard(std::uint8_t kind, Vec3 at, float damage, std::uintptr_t owner, std::wstring* error) -> bool
    {
        auto fail = [&](const wchar_t* why) -> bool {
            if (error) *error = why;
            return false;
        };
        const auto& f = g_functions;
        if (!f.spawn_destructible || !f.spawn_strike || !f.spawn_damage_area || !f.ground_below) return fail(L"spawn functions not found");
        std::uintptr_t offset{};
        switch (kind)
        {
        case HAZARD_BARREL_RAIN: offset = 0x278; break;     // BarrelRainBarrel
        case HAZARD_LANDMINE_RAIN: offset = 0x280; break;   // LandmineRainLandmine
        case HAZARD_METEOR_SHOWER: offset = 0x310; break;   // MeteorShowerStrike
        case HAZARD_FREEZING_GROUND: offset = 0x4D8; break; // FreezingGroundDamageArea
        case HAZARD_BURNING_GROUND: offset = 0x4E0; break;  // BurningGroundDamageArea
        default: return fail(L"not an arena modifier");
        }
        auto* lm = find_level_manager();
        if (!lm) return fail(L"no level manager (CrabLM) in this level");
        auto* spawnables = *reinterpret_cast<std::uint8_t**>(reinterpret_cast<std::uint8_t*>(lm) + LM_SPAWNABLES);
        if (!spawnables) return fail(L"the level manager has no spawnables");
        void* actor_class = *reinterpret_cast<void**>(spawnables + offset);
        if (!actor_class) return fail(L"no class for this hazard");
        void* owner_object = nullptr;
        if (owner)
        {
            if (!is_live_character(owner)) return fail(L"the owner is not a live character");
            owner_object = reinterpret_cast<void*>(owner);
        }
        if (!guarded_spawn_hazard(kind, lm, actor_class, &at, damage, owner_object)) return fail(L"the game's spawn failed");
        return true;
    }

    auto spawn_enemy(std::uintptr_t enemy_class, Vec3 location, float yaw, std::wstring* error) -> void*
    {
        auto fail = [&](const wchar_t* why) -> void* {
            if (error) *error = why;
            return nullptr;
        };
        if (!g_functions.spawn_enemy || !g_enemy_class) return fail(L"spawn function not found");
        auto* object = reinterpret_cast<UObject*>(enemy_class);
        if (!enemy_class || !guarded_is_registered(object) || !object->IsA<UClass>()) return fail(L"not a class");
        auto* cls = static_cast<UClass*>(object);
        if (!cls->IsChildOf(g_enemy_class)) return fail(L"not an enemy class");
        auto* level_manager = find_level_manager();
        if (!level_manager) return fail(L"no level manager (CrabLM) in this level");

        Vec3 loc = location; // the game snaps it to the ground in place
        float rotation[3] = {0.0f, yaw, 0.0f}; // FRotator: pitch, yaw, roll
        void* enemy = reinterpret_cast<SpawnEnemyFn>(g_functions.spawn_enemy)(level_manager, cls, &loc, rotation, false);
        if (!enemy) return fail(L"the game did not spawn it (blocked location?)");
        return enemy;
    }
} // namespace TACS::Game
