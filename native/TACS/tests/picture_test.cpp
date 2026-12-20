// Tests for Picture.cpp (combining a black-backdrop and a white-backdrop shot into a see-through picture).
// Built and run by `native\build.bat test`. Prints PASS, or FAIL lines; the exit code is 0 only when all pass.
#include "../Picture.hpp"

#include <algorithm>
#include <cstdio>
#include <filesystem>
#include <string>

#define WIN32_LEAN_AND_MEAN
#define NOMINMAX
#include <Windows.h>

using TACS::Picture::Image;
namespace P = TACS::Picture;

static int g_failures = 0;
static void check(bool ok, const char* what)
{
    if (!ok)
    {
        std::printf("FAIL %s\n", what);
        ++g_failures;
    }
}

static Image filled(int w, int h, std::uint8_t r, std::uint8_t g, std::uint8_t b)
{
    Image img{w, h, std::vector<std::uint8_t>(static_cast<size_t>(w) * h * 4)};
    for (int i = 0; i < w * h; ++i)
    {
        img.bgra[i * 4 + 0] = b;
        img.bgra[i * 4 + 1] = g;
        img.bgra[i * 4 + 2] = r;
        img.bgra[i * 4 + 3] = 255;
    }
    return img;
}
static void set(Image& img, int x, int y, std::uint8_t r, std::uint8_t g, std::uint8_t b)
{
    auto* p = &img.bgra[(static_cast<size_t>(y) * img.width + x) * 4];
    p[0] = b, p[1] = g, p[2] = r, p[3] = 255;
}
static const std::uint8_t* at(const Image& img, int x, int y) { return &img.bgra[(static_cast<size_t>(y) * img.width + x) * 4]; }
static bool is(const Image& img, int x, int y, int r, int g, int b, int a)
{
    const auto* p = at(img, x, y);
    return p[2] == r && p[1] == g && p[0] == b && p[3] == a;
}

int main()
{
    // 1. the combining rule, on four pixels of a 40x40 pair whose other pixels are solid grey in both shots
    {
        Image black = filled(40, 40, 90, 90, 90), white = filled(40, 40, 90, 90, 90);
        set(black, 0, 0, 0, 0, 0), set(white, 0, 0, 255, 255, 255);       // pure background
        set(black, 1, 0, 200, 10, 10), set(white, 1, 0, 200, 10, 10);     // solid unit
        set(black, 2, 0, 50, 0, 0), set(white, 2, 0, 178, 128, 128);      // half see-through
        set(black, 3, 0, 0, 0, 0), set(white, 3, 0, 253, 253, 253);       // almost all background
        Image out;
        std::string error;
        check(P::combine(black, white, &out, &error), "combine succeeds on a picture with something in it");
        check(out.width == 40 && out.height == 40, "the result has the shots' size");
        check(is(out, 0, 0, 0, 0, 0, 0), "background comes out fully see-through");
        check(is(out, 1, 0, 200, 10, 10, 255), "a solid pixel keeps its colour and is solid");
        check(is(out, 2, 0, 100, 0, 0, 127), "a half see-through pixel: alpha 127, colour black/alpha");
        check(is(out, 3, 0, 0, 0, 0, 2), "an almost-background pixel: alpha 2");
        check(is(out, 5, 5, 90, 90, 90, 255), "the grey stays solid grey");
    }
    // 2. nothing in the picture
    {
        Image black = filled(100, 100, 0, 0, 0), white = filled(100, 100, 255, 255, 255), out;
        std::string error;
        check(!P::combine(black, white, &out, &error) && error.find("empty") != std::string::npos, "an empty picture is refused (empty)");
    }
    // 2b. only haze (a cloud with nothing solid in it) is refused too
    {
        Image black = filled(100, 100, 0, 0, 0), white = filled(100, 100, 255, 255, 255), out;
        for (int y = 20; y < 80; ++y)
            for (int x = 20; x < 80; ++x) set(black, x, y, 20, 60, 20), set(white, x, y, 147, 187, 147); // alpha 0.5
        std::string error;
        check(!P::combine(black, white, &out, &error) && error.find("empty") != std::string::npos, "a picture of haze only is refused (empty)");
    }
    // 3. shots of different sizes
    {
        Image black = filled(10, 10, 0, 0, 0), white = filled(12, 10, 255, 255, 255), out;
        std::string error;
        check(!P::combine(black, white, &out, &error) && error.find("size") != std::string::npos, "different sizes are refused (size)");
    }
    // 4. files: a 20x20 solid square in the middle of a 64x64 pair
    wchar_t tmp[MAX_PATH];
    GetTempPathW(MAX_PATH, tmp);
    const auto dir = std::filesystem::path(tmp) / L"tacs_picture_test";
    std::filesystem::create_directories(dir);
    const auto bpath = (dir / L"black.png").wstring(), wpath = (dir / L"white.png").wstring(), opath = (dir / L"out.png").wstring();
    std::filesystem::remove(opath);
    {
        Image black = filled(64, 64, 0, 0, 0), white = filled(64, 64, 255, 255, 255);
        for (int y = 22; y < 42; ++y)
            for (int x = 22; x < 42; ++x) set(black, x, y, 30, 140, 60), set(white, x, y, 30, 140, 60);
        std::string error;
        check(P::write_png(bpath, black, &error) && P::write_png(wpath, white, &error), "write_png writes both shots");
        check(P::make_clear(bpath, wpath, opath, &error), "make_clear succeeds");
        Image back;
        check(P::read_png(opath, &back, &error), "read_png reads the result");
        int solid = 0, clear = 0;
        for (int i = 0; i < back.width * back.height; ++i)
        {
            if (back.bgra[i * 4 + 3] == 255) ++solid;
            if (back.bgra[i * 4 + 3] == 0) ++clear;
        }
        check(back.width == 64 && back.height == 64, "the file is 64x64");
        check(solid == 400 && clear == 64 * 64 - 400, "the file keeps 400 solid pixels and a see-through rest");
        check(is(back, 30, 30, 30, 140, 60, 255), "the square keeps its colour in the file");
        check(!std::filesystem::exists(opath + L".tmp"), "no .tmp file is left behind");
    }
    // 5. the output's folder does not exist yet: make_clear makes it
    {
        const auto nested = (dir / L"made" / L"deeper" / L"out.png").wstring();
        std::string error;
        check(P::make_clear(bpath, wpath, nested, &error), "make_clear makes the output's folders");
        check(std::filesystem::exists(nested), "...and writes the picture there");
        check(P::make_folder((dir / L"folder" / L"inside").wstring()) && std::filesystem::is_directory(dir / L"folder" / L"inside"),
              "make_folder makes a folder and its parents");
        check(P::make_folder((dir / L"folder" / L"inside").wstring()), "make_folder on an existing folder is fine");
    }
    // 6. fitting: what is visible is cropped, centred and scaled to a square of the given size, with room
    {
        Image img{200, 120, std::vector<std::uint8_t>(200 * 120 * 4, 0)};
        for (int y = 10; y < 50; ++y)
            for (int x = 140; x < 180; ++x) set(img, x, y, 200, 40, 40); // a 40x40 red square near a corner
        Image out;
        std::string error;
        check(P::fit(img, 64, 0.1, &out, &error), "fit succeeds");
        check(out.width == 64 && out.height == 64, "fit makes a 64x64 square");
        int minx = 64, maxx = -1, miny = 64, maxy = -1;
        for (int y = 0; y < 64; ++y)
            for (int x = 0; x < 64; ++x)
                if (at(out, x, y)[3] >= 128) minx = std::min(minx, x), maxx = std::max(maxx, x), miny = std::min(miny, y), maxy = std::max(maxy, y);
        check(minx >= 5 && minx <= 8 && maxx >= 55 && maxx <= 58, "the square fills the width but the room (x)");
        check(miny >= 5 && miny <= 8 && maxy >= 55 && maxy <= 58, "...and is centred (y)");
        check(is(out, 32, 32, 200, 40, 40, 255), "its colour is kept");
        check(at(out, 1, 1)[3] == 0, "around it stays see-through");
        Image empty{50, 50, std::vector<std::uint8_t>(50 * 50 * 4, 0)};
        check(!P::fit(empty, 64, 0.1, &out, &error), "fitting nothing is refused");
    }
    // 7. a missing shot
    {
        const auto missing = (dir / L"missing.png").wstring(), out2 = (dir / L"out2.png").wstring();
        std::filesystem::remove(out2);
        std::string error;
        check(!P::make_clear(missing, wpath, out2, &error) && !error.empty(), "a missing shot is refused with a reason");
        check(!std::filesystem::exists(out2), "nothing is written for a missing shot");
    }
    std::filesystem::remove_all(dir);
    if (g_failures == 0) std::printf("PASS\n");
    return g_failures == 0 ? 0 : 1;
}
