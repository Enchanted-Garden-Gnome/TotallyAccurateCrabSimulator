#pragma once
// Pictures for the sandbox's menus (see docs/findings/pictures.md).
//
// The game cannot save a see-through picture: every pixel of a capture is solid. So the Lua part captures each
// unit twice in the same frame, once in front of a pure black backdrop and once in front of a pure white one,
// and combine() works out how see-through every pixel is from how much the backdrop shows through:
//   alpha = 1 - mean(white - black) / 255, colour = black / alpha (straight alpha, not premultiplied).
// PNG files are read and written with Windows' own image library (WIC). Plain C++: no Unreal or UE4SS types,
// so tests/picture_test.cpp builds it on its own.
#include <cstdint>
#include <string>
#include <vector>

namespace TACS::Picture
{
    struct Image
    {
        int width{};
        int height{};
        std::vector<std::uint8_t> bgra; // width * height * 4 bytes, blue-green-red-alpha, rows top to bottom
    };

    auto read_png(const std::wstring& path, Image* out, std::string* error) -> bool;
    auto write_png(const std::wstring& path, const Image& img, std::string* error) -> bool;
    // False (with error "size" or "empty") when the shots differ in size, or when fewer than 1% of the pixels
    // came out solid (alpha >= 230): nothing, or only haze, was in the picture.
    auto combine(const Image& black, const Image& white, Image* out, std::string* error) -> bool;
    // Crops `img` to what is visible in it (alpha >= 40: faint haze such as a glow does not count), centres that in a square with `room` (a fraction of the
    // side, on each edge) around it, and scales it to size x size (averaging, in premultiplied alpha). False when
    // nothing is visible.
    auto fit(const Image& img, int size, double room, Image* out, std::string* error) -> bool;
    // Makes a folder and any missing parents; true if it exists afterwards.
    auto make_folder(const std::wstring& path) -> bool;
    // Reads both shots, combines them and writes the result to `out` (written to out.tmp, then moved over),
    // making out's folder first if it is missing.
    // size > 0: the result is also fitted (fit) to size x size with room 0.06.
    auto make_clear(const std::wstring& black, const std::wstring& white, const std::wstring& out, std::string* error, int size = 0) -> bool;
} // namespace TACS::Picture
