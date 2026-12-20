#pragma once
// Which team each character is on. Team 0 means "no team": the game's own rules apply to it.
// Characters are remembered through weak object pointers, so a destroyed character (or a new one that
// happens to reuse its memory) is never mistaken for the old one.
#include <cstddef>
#include <cstdint>

namespace TACS::Teams
{
    // Puts a character on a team (team 0 removes it). Returns false if the address is not a live character.
    auto set(std::uintptr_t character, int team) -> bool;
    // The character's team, or 0.
    auto get(const void* character) -> int;
    auto clear() -> void;
    auto count() -> std::size_t;

    // The nearest living character on a different (non-zero) team than `team`, or nullptr.
    auto nearest_opponent(void* from, int team) -> void*;
} // namespace TACS::Teams
