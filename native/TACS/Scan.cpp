#include "Scan.hpp"

#include <cstring>
#include <optional>
#include <vector>

#define WIN32_LEAN_AND_MEAN
#include <Windows.h>

namespace TACS
{
    namespace
    {
        struct Pattern
        {
            std::vector<std::uint8_t> bytes;
            std::vector<bool> fixed; // false = wildcard
        };

        auto parse(std::string_view text) -> std::optional<Pattern>
        {
            Pattern p;
            std::size_t i = 0;
            auto hex = [](char c) -> int {
                if (c >= '0' && c <= '9') return c - '0';
                if (c >= 'a' && c <= 'f') return c - 'a' + 10;
                if (c >= 'A' && c <= 'F') return c - 'A' + 10;
                return -1;
            };
            while (i < text.size())
            {
                if (text[i] == ' ') { ++i; continue; }
                if (i + 1 >= text.size()) return std::nullopt;
                if (text[i] == '?' && text[i + 1] == '?')
                {
                    p.bytes.push_back(0);
                    p.fixed.push_back(false);
                }
                else
                {
                    int hi = hex(text[i]), lo = hex(text[i + 1]);
                    if (hi < 0 || lo < 0) return std::nullopt;
                    p.bytes.push_back(static_cast<std::uint8_t>(hi * 16 + lo));
                    p.fixed.push_back(true);
                }
                i += 2;
            }
            if (p.bytes.empty() || !p.fixed[0]) return std::nullopt; // first byte must be fixed (fast search)
            return p;
        }
    } // namespace

    auto scan_game_code(std::string_view pattern_text) -> ScanResult
    {
        ScanResult result{};
        auto pattern = parse(pattern_text);
        if (!pattern) return result;

        auto* base = reinterpret_cast<std::uint8_t*>(GetModuleHandleW(nullptr));
        auto* dos = reinterpret_cast<IMAGE_DOS_HEADER*>(base);
        auto* nt = reinterpret_cast<IMAGE_NT_HEADERS*>(base + dos->e_lfanew);
        auto* section = IMAGE_FIRST_SECTION(nt);
        for (unsigned s = 0; s < nt->FileHeader.NumberOfSections; ++s, ++section)
        {
            if (std::memcmp(section->Name, ".text", 6) != 0) continue;

            const std::uint8_t* begin = base + section->VirtualAddress;
            const std::size_t size = section->Misc.VirtualSize;
            const std::size_t n = pattern->bytes.size();
            if (size < n) break;
            const std::uint8_t first = pattern->bytes[0];
            const std::uint8_t* end = begin + size - n + 1;
            for (const std::uint8_t* at = begin; at < end; ++at)
            {
                at = static_cast<const std::uint8_t*>(std::memchr(at, first, static_cast<std::size_t>(end - at)));
                if (!at) break;
                bool ok = true;
                for (std::size_t k = 1; k < n; ++k)
                {
                    if (pattern->fixed[k] && at[k] != pattern->bytes[k]) { ok = false; break; }
                }
                if (ok)
                {
                    ++result.matches;
                    result.address = reinterpret_cast<std::uintptr_t>(at);
                }
            }
            break;
        }
        if (result.matches != 1) result.address = 0;
        return result;
    }
} // namespace TACS
