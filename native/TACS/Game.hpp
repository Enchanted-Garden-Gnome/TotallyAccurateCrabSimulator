#pragma once
// Everything the mod knows about Crab Champions' native code: the functions it finds by byte pattern,
// and the few object offsets it reads directly. Addresses and offsets are for game build 2470;
// see docs/findings/ for how each one was found.
#include <cstdint>
#include <string>

namespace TACS::Game
{
    // ----- object offsets (game build 2470) -----
    constexpr std::uintptr_t DAMAGE_INFO_ATTACKER = 0x40;  // FCrabDamageInfo: the character dealing the damage
    constexpr std::uintptr_t AIC_OWNED_ENEMY = 0x358;      // ACrabEnemyAIC::OwnedC
    constexpr std::uintptr_t AIC_BEST_ENEMY = 0x368;       // ACrabEnemyAIC::BestEnemyC (the AI's target)
    constexpr std::uintptr_t ENEMY_TARGET = 0x820;         // ACrabEnemyC's own copy of the target (set by the picker)
    constexpr std::uintptr_t ACTOR_ROOT_COMPONENT = 0x130; // AActor::RootComponent
    constexpr std::uintptr_t ACTOR_ROLE = 0xF0;            // AActor::Role (ENetRole)
    constexpr std::uint8_t ROLE_AUTHORITY = 3;
    constexpr std::uintptr_t COMPONENT_LOCATION = 0x1D0;   // USceneComponent world transform translation (3 floats)
    constexpr std::uintptr_t ENEMY_BUFF = 0x7E8;           // ACrabEnemyC::EnemyBuff (ECrabEnemyBuff, one byte)
    constexpr std::uintptr_t ENEMY_OWNING_AIC = 0x788;     // ACrabEnemyC::OwningAIC
    constexpr std::uintptr_t AIC_START_TIMER = 0x3D8;      // ACrabEnemyAIC: FTimerHandle of the first action (StartAI)
    constexpr std::uintptr_t ENEMY_DEATH_SPAWN_CHANCE = 0x978; // ACrabEnemyC: chance (%) of its on-death spawns
    constexpr std::uintptr_t ENEMY_DEATH_SPAWNS = 0x980;   // ACrabEnemyC: TArray of enemy classes spawned on death
    constexpr std::uintptr_t ENEMY_IS_LESSER = 0x931;      // ACrabEnemyC::bIsLesserEnemy (summoned)
    constexpr std::uintptr_t ENEMY_IS_ELIMINATED = 0x680;  // ACrabC::bIsEliminated
    constexpr std::uintptr_t ENEMY_FROM_DEATH = 0x932;     // ACrabEnemyC: spawned by another's death (cannot resurrect)

    // FCrabEnemyStats, what InitStats receives (the level's multipliers for this enemy).
    struct EnemyStats
    {
        float health{}, movement_speed{}, action_speed{}, damage{};
    };

    // ----- game functions, found by pattern in find_functions() -----
    // CanDamage(FCrabDamageInfo*, AActor* target) -> bool: refuses enemy-on-enemy hits.
    using CanDamageFn = bool (*)(void* damage_info, void* target);
    // IsHostile(ACrabC* a, ACrabC* b) -> bool: true when exactly one of them is a player. Used e.g. to decide
    // whether a melee hit breaks a Shielded enemy's shield, and by targeting helpers.
    using IsHostileFn = bool (*)(void* a, void* b);
    // ACrabEnemyAIC target picker (runs on a timer): only ever picks players.
    using PickTargetFn = void (*)(void* aic);
    // ACrabEnemyAIC: point the AI's focus at BestEnemyC.
    using UpdateFocusFn = void (*)(void* aic);
    // ACrabEnemyC: is it in the middle of an action (the picker keeps its target while busy)?
    using IsBusyFn = bool (*)(void* enemy);
    // ACrabC: not eliminated and not about to be.
    using IsAliveFn = bool (*)(void* character);
    // ACrabLM::SpawnEnemy(class, location, rotation, count): snaps the location to the ground (+250 up),
    // spawns the enemy, applies the level's enemy stats, and if `count` hooks it into the island's progress.
    using SpawnEnemyFn = void* (*)(void* level_manager, void* enemy_class, void* location, void* rotation, bool count);
    // ACrabEnemyC::InitStats(stats), called by SpawnEnemy: rolls a random buff (only if a difficulty or
    // challenge modifier gives a chance), applies the buff's effects and sets health, speed and action timings.
    using InitStatsFn = void (*)(void* enemy, EnemyStats* stats);
    // RollChance(percent) -> bool: true with `percent` % probability (always at 100 or more).
    using RollChanceFn = bool (*)(float percent);
    // ACrabEnemyAIC::StartAI (0x140c7ca40): runs after the spawn animation (and after a thaw); sets the timer
    // of the first action, 2 s, or 1 s when the run has Ultra Chaos.
    using StartAIFn = void (*)(void* aic);
    // ACrabEnemyC's elimination (0x140c81330, virtual; only `this`): drops, challenge counting, and - only
    // during a run (match state 3) - the on-death spawns and Resurrecting.
    using EliminatedFn = void (*)(void* enemy);
    // QueueLesserEnemies(enemy, const TArray<UClass*>* classes) (0x140c87e10): copies the classes into the
    // enemy's pending list and starts a location query; only during a run. Used by on-death spawns, summon
    // attacks and boss phases.
    using QueueLesserFn = void (*)(void* enemy, void* classes);
    // OnLesserQueryFinished(enemy, TSharedPtr<FEnvQueryResult>*) (0x140c843e0): spawns the pending lesser
    // enemies at the found spots with LM::SpawnEnemy; only during a run. Parent alive: lesser (summon);
    // parent dead: counted, half health (death spawn).
    using SpawnLesserFn = void (*)(void* enemy, void* query_result);
    // UCrabHC::TakeDamage(this, FCrabDamageInfo*) (0x140c77df0): One Hit (1e8 damage) applies only during a run.
    using TakeDamageFn = std::uint64_t (*)(void* hc, void* damage_info);
    constexpr std::uintptr_t HC_OWNER = 0xB0;              // UCrabHC::OwningC

    // The characters a blast reaches (0x140d0fc30, 9 arguments). 2nd: the result, a TArray of BLAST_HIT_SIZE
    // entries (the character first; two heap blocks at +0x10 and +0x20 that the caller frees). 6th: the blast's
    // FCrabDamageInfo (attacker at DAMAGE_INFO_ATTACKER). 7th: "the blast belongs to an enemy", which adds a
    // trace to each target's feet that only lets players be hit (an enemy's body blocks it), so barrels, bombs
    // and other enemy blasts never reach enemies. The hits found are applied without CanDamage.
    constexpr std::size_t BLAST_HIT_SIZE = 0x48;
    constexpr std::size_t BLAST_HIT_BLOCKS[] = {0x10, 0x20};
    using GatherBlastTargetsFn = std::uint64_t (*)(std::uint64_t, std::uint64_t, std::uint64_t, std::uint64_t, std::uint64_t,
                                                   std::uint64_t, std::uint64_t, std::uint64_t, std::uint64_t);

    // Hazards of the arena challenge modifiers, spawned as the game spawns them (the level manager is `context`,
    // no owner). `damage` becomes the hazard's damage multiplier.
    //   SpawnDestructible (0x140d1abc0): rain barrels and landmines; the game drops them 50 m above a spot.
    //   SpawnStrike (0x140d1b6b0): a meteor; the game puts it on the ground below a spot. `direction` is where it
    //   looks for ground (the game passes straight down; without ground there it spawns nothing).
    //   SpawnDamageArea (0x140d1a310): freezing and burning ground; the game passes 1 + 0.25 x island.
    //   GroundBelow (0x140d14160): moves a point to the ground below it (a trace from 2.5 m above).
    using SpawnDestructibleFn = void (*)(void* context, const void* location, const void* rotation, bool snap, void* actor_class,
                                         void* owner, float damage, float extra);
    using SpawnStrikeFn = void (*)(void* context, const void* location, const void* direction, void* actor_class, void* owner,
                                   float damage, float scale);
    using SpawnDamageAreaFn = void (*)(void* context, const void* location, void* actor_class, void* owner, float damage, float extra);
    using GroundBelowFn = void (*)(void* context, void* location);
    // UCrabSpawnablesDA (level manager +0x388) classes of the arena hazards, by ECrabChallengeModifier.
    constexpr std::uintptr_t LM_SPAWNABLES = 0x388;
    constexpr std::uint8_t HAZARD_BARREL_RAIN = 21, HAZARD_LANDMINE_RAIN = 22, HAZARD_METEOR_SHOWER = 23,
                           HAZARD_FREEZING_GROUND = 24, HAZARD_BURNING_GROUND = 25;

    struct Functions
    {
        std::uintptr_t can_damage{};
        std::uintptr_t is_hostile{};
        std::uintptr_t pick_target{};
        std::uintptr_t update_focus{};
        std::uintptr_t is_busy{};
        std::uintptr_t is_alive{};
        std::uintptr_t spawn_enemy{};
        std::uintptr_t init_stats{};
        std::uintptr_t roll_chance{};
        std::uintptr_t start_ai{};
        // optional (death spawns and summons in the sandbox): when missing, that feature is just off
        std::uintptr_t eliminated{};
        std::uintptr_t queue_lesser{};
        std::uintptr_t spawn_lesser{};
        std::uintptr_t take_damage{}; // optional (One Hit in the sandbox)
        std::uintptr_t gather_blast_targets{}; // optional (enemy blasts hurting the other army)
        // optional (slugs and Pufferfish exploding next to the other army): both or none
        std::uintptr_t enemy_action{};
        std::uintptr_t apply_damage{};
        // optional (arena challenge modifiers in battles): all four or none
        std::uintptr_t spawn_destructible{};
        std::uintptr_t spawn_strike{};
        std::uintptr_t spawn_damage_area{};
        std::uintptr_t ground_below{};
    };
    extern Functions g_functions;

    // Finds all functions above; returns false (and logs which) if any is missing or ambiguous.
    auto find_functions() -> bool;

    // Wrappers (only valid after find_functions() returned true).
    auto is_alive(void* character) -> bool;
    auto is_busy(void* enemy) -> bool;
    auto update_focus(void* aic) -> void;

    struct Vec3
    {
        float x{}, y{}, z{};
    };
    auto location(void* actor) -> Vec3;

    // Is this address a live UObject that is a Crab Champions character (ACrabC: player or enemy)?
    // Safe to call with any number: bad addresses return false instead of crashing.
    auto is_live_character(std::uintptr_t address) -> bool;

    // TEST ONLY. The game's own four enemy multipliers for `island` and the three stat-changing difficulty
    // modifiers, as the level manager computes them at an island's start (LM::SetupEnemyStats, 0x140cdc7e0):
    // the game state's island, island type (Arena) and difficulty modifiers are set for the one call and put
    // back, and so are the level's stats. Returns false if the function or the objects are missing.
    auto game_enemy_stats(int island, bool nightmare, bool ultra_chaos, bool impossible, EnemyStats* out) -> bool;
    // The level manager's current enemy stats (LM+0x500), or false.
    auto level_enemy_stats(EnemyStats* out) -> bool;

    // The game state (ACrabGS), or nullptr. Cached; checked to be alive on every call.
    auto game_state() -> void*;

    // An enemy's own copy of its stats (ACrabEnemyC+0x7BC, written by InitStats), or false.
    auto unit_stats(std::uintptr_t enemy, EnemyStats* out) -> bool;

    // What InitStats reads from the run and the players besides the stats it is given (see
    // docs/findings/strength.md). neutral_run_begin() hides all of it for one call - the players (Double
    // Trouble), the difficulty and challenge modifiers, and the island type (set to Elite, so elites and bosses
    // are not reduced) - and neutral_run_end() puts it back. Game thread only.
    struct NeutralRun
    {
        std::uint8_t* gs{};
        std::int32_t players{}, difficulty{}, challenges{};
        std::uint8_t island_type{};
    };
    auto neutral_run_begin(NeutralRun* saved) -> bool;
    auto neutral_run_end(const NeutralRun& saved) -> void;

    // The run as a unit's strength sees it, for one call: the game state's difficulty modifiers are replaced
    // by `modifiers` (ECrabDifficultyModifier bytes; the array must outlive the call), its challenge modifiers
    // hidden, and its island number set to `island` (unless island < 0). run_swap_end puts everything back.
    struct RunSwap
    {
        std::uint8_t* gs{};
        void* modifiers{};
        std::int32_t count{}, max{}, challenges{}, island{};
        bool island_set{};
    };
    auto run_swap_begin(RunSwap* saved, std::uint8_t* modifiers, std::int32_t count, int island) -> bool;
    auto run_swap_end(const RunSwap& saved) -> void;

    // The battle's challenge modifiers (ECrabChallengeModifier bytes) in the game state's ChallengeModifiers
    // array for the length of a battle; count 0 gives the game state back exactly what it had. The list lives
    // in memory from the game's own allocator, so the game may grow or free it like its own. Game thread only.
    auto set_battle_modifiers(const std::uint8_t* modifiers, std::int32_t count) -> bool;
    auto battle_modifiers_active() -> bool;

    // An enemy's action moment (ACrabEnemyC vfunc +0x988, 0x140c863a0; the montage's AnimNotify_Action calls it):
    // fires its current action. For a proximity explode (slugs, Pufferfish) it looks for a living player within
    // 1.5x the explosion's radius around (the enemy + 2 m up) and, if there is one, kills the enemy with its own
    // hit (the explosion is its death); characters that are not players never count.
    using EnemyActionFn = void (*)(void* enemy);
    constexpr std::uintptr_t ENEMY_CURRENT_ACTION = 0x840;     // ACrabEnemyC: the action under way (UCrabActionDA*)
    constexpr std::uintptr_t PROXIMITY_EXPLOSION_AOE = 0x68;   // UCrabProximityExplodeActionDA::ExplosionAOEDA
    constexpr std::uintptr_t AOE_RADIUS = 0x38;                // UCrabAOEDA::Radius
    // Is this action a proximity explode (UCrabProximityExplodeActionDA)?
    auto is_proximity_explode(void* action) -> bool;
    // Fires an enemy's proximity explode as the game does once a player is close: the enemy hits itself for
    // FLT_MAX with damage tag 12 (0x140d10930, the game's apply-damage). Game thread only.
    auto explode_self(void* enemy) -> void;

    // Gives a block from the game's own allocator back to it (FMemory::Free); null is fine.
    auto free_memory(void* block) -> void;

    // A character's current health set to half its max health (as the game starts a death spawn).
    auto halve_health(void* character) -> void;

    // The game state's match state seen as "a run is in progress" (3) for one call; match_state_end puts
    // the real one back. Game thread only.
    auto match_state_begin(std::uint8_t* saved) -> std::uint8_t*;
    auto match_state_end(std::uint8_t* gs, std::uint8_t saved) -> void;

    // TEST ONLY: the FTimerHandle value of an enemy's first-action timer (its AI's StartAI), or 0.
    auto ai_start_timer(std::uintptr_t enemy) -> std::uint64_t;

    // Spawns an enemy with the game's own spawn function, NOT counted toward the island (so it does not
    // affect waves or clearing the island). `enemy_class` must be the address of a loaded enemy class
    // (a UClass derived from ACrabEnemyC). Game thread only. Returns the enemy, or nullptr (and the reason).
    auto spawn_enemy(std::uintptr_t enemy_class, Vec3 location, float yaw, std::wstring* error) -> void*;

    // Spawns one hazard of an arena challenge modifier (HAZARD_*) at (x, y) near height z, as the game does
    // (rain falls from 50 m above, a meteor and ground go on the ground below), with this damage multiplier.
    // Game thread only. Returns false (and why) if it could not.
    // `owner` (0 = none) is the character the hazard belongs to: it hurts that character's enemies.
    auto spawn_hazard(std::uint8_t kind, Vec3 at, float damage, std::uintptr_t owner, std::wstring* error) -> bool;
} // namespace TACS::Game
