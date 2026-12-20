// Pictures for the sandbox's menus: see Picture.hpp.
#include "Picture.hpp"

#include <algorithm>
#include <cmath>
#include <cstdio>
#include <filesystem>
#include <system_error>

#define WIN32_LEAN_AND_MEAN
#define NOMINMAX
#include <Windows.h>
#include <wincodec.h>

namespace TACS::Picture
{
    namespace
    {
        // COM for the calling thread, for as long as the object lives (only undone if this call set it up).
        struct Com
        {
            bool mine{};
            bool ok{};
            Com()
            {
                const HRESULT hr = CoInitializeEx(nullptr, COINIT_MULTITHREADED);
                mine = SUCCEEDED(hr); // S_OK or S_FALSE: balanced by CoUninitialize
                ok = mine || hr == RPC_E_CHANGED_MODE; // already set up differently on this thread: still usable
            }
            ~Com()
            {
                if (mine) CoUninitialize();
            }
        };

        template <typename T> struct Ptr
        {
            T* p{};
            ~Ptr()
            {
                if (p) p->Release();
            }
            T** put() { return &p; }
            T* operator->() const { return p; }
        };

        auto factory(IWICImagingFactory** out) -> HRESULT
        {
            return CoCreateInstance(CLSID_WICImagingFactory, nullptr, CLSCTX_INPROC_SERVER, IID_PPV_ARGS(out));
        }

        auto fail(std::string* error, const char* what, HRESULT hr = S_OK) -> bool
        {
            if (error)
            {
                char buf[96];
                std::snprintf(buf, sizeof(buf), "%s (0x%08lx)", what, static_cast<unsigned long>(hr));
                *error = hr == S_OK ? std::string(what) : std::string(buf);
            }
            return false;
        }
    } // namespace

    auto read_png(const std::wstring& path, Image* out, std::string* error) -> bool
    {
        Com com;
        if (!com.ok) return fail(error, "COM could not start");
        Ptr<IWICImagingFactory> wic;
        HRESULT hr = factory(wic.put());
        if (FAILED(hr)) return fail(error, "no image library", hr);
        Ptr<IWICBitmapDecoder> decoder;
        hr = wic->CreateDecoderFromFilename(path.c_str(), nullptr, GENERIC_READ, WICDecodeMetadataCacheOnDemand, decoder.put());
        if (FAILED(hr)) return fail(error, "cannot open the file", hr);
        Ptr<IWICBitmapFrameDecode> frame;
        hr = decoder->GetFrame(0, frame.put());
        if (FAILED(hr)) return fail(error, "cannot read the picture", hr);
        Ptr<IWICFormatConverter> converter;
        hr = wic->CreateFormatConverter(converter.put());
        if (SUCCEEDED(hr))
            hr = converter->Initialize(frame.p, GUID_WICPixelFormat32bppBGRA, WICBitmapDitherTypeNone, nullptr, 0.0, WICBitmapPaletteTypeCustom);
        if (FAILED(hr)) return fail(error, "cannot convert the picture", hr);
        UINT w{}, h{};
        converter->GetSize(&w, &h);
        Image img{static_cast<int>(w), static_cast<int>(h), std::vector<std::uint8_t>(static_cast<size_t>(w) * h * 4)};
        hr = converter->CopyPixels(nullptr, w * 4, static_cast<UINT>(img.bgra.size()), img.bgra.data());
        if (FAILED(hr)) return fail(error, "cannot copy the pixels", hr);
        *out = std::move(img);
        return true;
    }

    auto write_png(const std::wstring& path, const Image& img, std::string* error) -> bool
    {
        if (img.width <= 0 || img.height <= 0 || img.bgra.size() != static_cast<size_t>(img.width) * img.height * 4)
            return fail(error, "bad image");
        Com com;
        if (!com.ok) return fail(error, "COM could not start");
        Ptr<IWICImagingFactory> wic;
        HRESULT hr = factory(wic.put());
        if (FAILED(hr)) return fail(error, "no image library", hr);
        Ptr<IWICStream> stream;
        hr = wic->CreateStream(stream.put());
        if (SUCCEEDED(hr)) hr = stream->InitializeFromFilename(path.c_str(), GENERIC_WRITE);
        if (FAILED(hr)) return fail(error, "cannot create the file", hr);
        Ptr<IWICBitmapEncoder> encoder;
        hr = wic->CreateEncoder(GUID_ContainerFormatPng, nullptr, encoder.put());
        if (SUCCEEDED(hr)) hr = encoder->Initialize(stream.p, WICBitmapEncoderNoCache);
        Ptr<IWICBitmapFrameEncode> frame;
        if (SUCCEEDED(hr)) hr = encoder->CreateNewFrame(frame.put(), nullptr);
        if (SUCCEEDED(hr)) hr = frame->Initialize(nullptr);
        if (SUCCEEDED(hr)) hr = frame->SetSize(static_cast<UINT>(img.width), static_cast<UINT>(img.height));
        WICPixelFormatGUID format = GUID_WICPixelFormat32bppBGRA;
        if (SUCCEEDED(hr)) hr = frame->SetPixelFormat(&format);
        if (SUCCEEDED(hr) && format != GUID_WICPixelFormat32bppBGRA) hr = E_FAIL;
        if (SUCCEEDED(hr))
            hr = frame->WritePixels(static_cast<UINT>(img.height), static_cast<UINT>(img.width) * 4, static_cast<UINT>(img.bgra.size()),
                                    const_cast<BYTE*>(img.bgra.data()));
        if (SUCCEEDED(hr)) hr = frame->Commit();
        if (SUCCEEDED(hr)) hr = encoder->Commit();
        if (FAILED(hr)) return fail(error, "cannot write the picture", hr);
        return true;
    }

    auto combine(const Image& black, const Image& white, Image* out, std::string* error) -> bool
    {
        if (black.width != white.width || black.height != white.height || black.bgra.size() != white.bgra.size() ||
            black.bgra.size() != static_cast<size_t>(black.width) * black.height * 4)
            return fail(error, "the two shots differ in size");
        Image img{black.width, black.height, std::vector<std::uint8_t>(black.bgra.size())};
        const size_t pixels = static_cast<size_t>(black.width) * black.height;
        size_t solid = 0;
        for (size_t i = 0; i < pixels; ++i)
        {
            const std::uint8_t* b = &black.bgra[i * 4];
            const std::uint8_t* w = &white.bgra[i * 4];
            std::uint8_t* o = &img.bgra[i * 4];
            const double through = ((w[0] - b[0]) + (w[1] - b[1]) + (w[2] - b[2])) / 3.0 / 255.0;
            const double a = std::clamp(1.0 - through, 0.0, 1.0);
            if (a < 1.0 / 255.0)
            {
                o[0] = o[1] = o[2] = o[3] = 0;
                continue;
            }
            for (int c = 0; c < 3; ++c) o[c] = static_cast<std::uint8_t>(std::clamp(std::lround(b[c] / a), 0L, 255L));
            o[3] = static_cast<std::uint8_t>(std::lround(a * 255.0));
            if (o[3] >= 230) ++solid;
        }
        // something solid must be in it: not nothing, and not only haze (a unit caught hidden inside its own cloud)
        if (solid * 100 < pixels) return fail(error, "empty: nothing solid in the picture");
        *out = std::move(img);
        return true;
    }

    auto fit(const Image& img, int size, double room, Image* out, std::string* error) -> bool
    {
        // what counts as visible: faint haze around a unit (a glow, smoke) does not widen the crop
        constexpr std::uint8_t VISIBLE = 40;
        if (size <= 0 || room < 0 || room >= 0.5 || img.bgra.size() != static_cast<size_t>(img.width) * img.height * 4)
            return fail(error, "bad fit");
        int minx = img.width, maxx = -1, miny = img.height, maxy = -1;
        for (int y = 0; y < img.height; ++y)
            for (int x = 0; x < img.width; ++x)
                if (img.bgra[(static_cast<size_t>(y) * img.width + x) * 4 + 3] >= VISIBLE)
                    minx = std::min(minx, x), maxx = std::max(maxx, x), miny = std::min(miny, y), maxy = std::max(maxy, y);
        if (maxx < 0) return fail(error, "empty: nothing visible to fit");
        // the square around what is visible (source pixels), with room on each side
        const double w = maxx - minx + 1.0, h = maxy - miny + 1.0;
        const double side = std::max(w, h) / (1.0 - 2.0 * room);
        const double left = minx + w / 2.0 - side / 2.0, top = miny + h / 2.0 - side / 2.0;
        const double step = side / size;
        constexpr int N = 4; // samples per output pixel, per axis
        Image result{size, size, std::vector<std::uint8_t>(static_cast<size_t>(size) * size * 4)};
        for (int oy = 0; oy < size; ++oy)
            for (int ox = 0; ox < size; ++ox)
            {
                double acc[4] = {0, 0, 0, 0}; // premultiplied b, g, r, and alpha
                for (int sy = 0; sy < N; ++sy)
                    for (int sx = 0; sx < N; ++sx)
                    {
                        const int x = static_cast<int>(std::floor(left + (ox + (sx + 0.5) / N) * step));
                        const int y = static_cast<int>(std::floor(top + (oy + (sy + 0.5) / N) * step));
                        if (x < 0 || y < 0 || x >= img.width || y >= img.height) continue;
                        const std::uint8_t* p = &img.bgra[(static_cast<size_t>(y) * img.width + x) * 4];
                        const double a = p[3] / 255.0;
                        acc[0] += p[0] * a, acc[1] += p[1] * a, acc[2] += p[2] * a, acc[3] += a;
                    }
                std::uint8_t* o = &result.bgra[(static_cast<size_t>(oy) * size + ox) * 4];
                const double a = acc[3] / (N * N);
                if (a <= 0)
                {
                    o[0] = o[1] = o[2] = o[3] = 0;
                    continue;
                }
                for (int c = 0; c < 3; ++c) o[c] = static_cast<std::uint8_t>(std::clamp(std::lround(acc[c] / acc[3]), 0L, 255L));
                o[3] = static_cast<std::uint8_t>(std::clamp(std::lround(a * 255.0), 0L, 255L));
            }
        *out = std::move(result);
        return true;
    }

    auto make_folder(const std::wstring& path) -> bool
    {
        std::error_code ec;
        std::filesystem::create_directories(path, ec);
        return std::filesystem::is_directory(path, ec);
    }

    auto make_clear(const std::wstring& black, const std::wstring& white, const std::wstring& out, std::string* error, int size) -> bool
    {
        Image b, w, result;
        if (!read_png(black, &b, error)) return false;
        if (!read_png(white, &w, error)) return false;
        if (!combine(b, w, &result, error)) return false;
        if (size > 0)
        {
            Image fitted;
            if (!fit(result, size, 0.06, &fitted, error)) return false;
            result = std::move(fitted);
        }
        const auto folder = std::filesystem::path(out).parent_path();
        if (!folder.empty() && !make_folder(folder.wstring())) return fail(error, "cannot make the picture's folder");
        const std::wstring tmp = out + L".tmp";
        if (!write_png(tmp, result, error))
        {
            DeleteFileW(tmp.c_str());
            return false;
        }
        if (!MoveFileExW(tmp.c_str(), out.c_str(), MOVEFILE_REPLACE_EXISTING))
        {
            DeleteFileW(tmp.c_str());
            return fail(error, "cannot move the picture into place", HRESULT_FROM_WIN32(GetLastError()));
        }
        return true;
    }
} // namespace TACS::Picture
