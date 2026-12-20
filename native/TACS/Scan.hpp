#pragma once
// Finding game functions by byte pattern instead of fixed addresses, so the mod keeps working when a game
// update moves code around (as long as the functions themselves stay the same).
#include <cstddef>
#include <cstdint>
#include <string_view>

namespace TACS
{
    struct ScanResult
    {
        std::uintptr_t address{}; // valid only when matches == 1
        std::size_t matches{};    // 0 = not found, >1 = pattern is ambiguous (both are treated as failure)
    };

    // Searches the game executable's code section (.text) for a pattern such as "48 89 5C 24 ?? 57".
    // "??" matches any byte. Patterns come from tools/re/make_signature.py.
    auto scan_game_code(std::string_view pattern) -> ScanResult;
} // namespace TACS
