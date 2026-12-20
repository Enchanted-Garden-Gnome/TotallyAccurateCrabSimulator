#include "Teams.hpp"
#include "Game.hpp"

#include <limits>
#include <mutex>
#include <unordered_map>

#include <Unreal/FWeakObjectPtr.hpp>
#include <Unreal/UObject.hpp>

using namespace RC::Unreal;

namespace TACS::Teams
{
    namespace
    {
        struct Entry
        {
            FWeakObjectPtr weak;
            int team{};
        };

        std::mutex g_mutex;
        std::unordered_map<const void*, Entry> g_entries;

        // Still the same live object? (Called with g_mutex held.)
        auto alive_entry(const void* key, const Entry& e) -> bool
        {
            return e.weak.Get() == key;
        }
    } // namespace

    auto set(std::uintptr_t character, int team) -> bool
    {
        if (!Game::is_live_character(character)) return false;
        auto* object = reinterpret_cast<UObject*>(character);
        std::lock_guard lock(g_mutex);
        if (team == 0)
        {
            g_entries.erase(object);
        }
        else
        {
            g_entries[object] = Entry{FWeakObjectPtr(object), team};
        }
        return true;
    }

    auto get(const void* character) -> int
    {
        if (!character) return 0;
        std::lock_guard lock(g_mutex);
        auto it = g_entries.find(character);
        if (it == g_entries.end()) return 0;
        if (!alive_entry(it->first, it->second))
        {
            g_entries.erase(it);
            return 0;
        }
        return it->second.team;
    }

    auto clear() -> void
    {
        std::lock_guard lock(g_mutex);
        g_entries.clear();
    }

    auto count() -> std::size_t
    {
        std::lock_guard lock(g_mutex);
        return g_entries.size();
    }

    auto nearest_opponent(void* from, int team) -> void*
    {
        const auto origin = Game::location(from);
        void* best = nullptr;
        float best_d2 = std::numeric_limits<float>::max();
        std::lock_guard lock(g_mutex);
        for (auto it = g_entries.begin(); it != g_entries.end();)
        {
            if (!alive_entry(it->first, it->second))
            {
                it = g_entries.erase(it);
                continue;
            }
            auto* other = const_cast<void*>(it->first);
            if (it->second.team != team && other != from && Game::is_alive(other))
            {
                const auto p = Game::location(other);
                const float dx = p.x - origin.x, dy = p.y - origin.y, dz = p.z - origin.z;
                const float d2 = dx * dx + dy * dy + dz * dz;
                if (d2 < best_d2)
                {
                    best_d2 = d2;
                    best = other;
                }
            }
            ++it;
        }
        return best;
    }
} // namespace TACS::Teams
