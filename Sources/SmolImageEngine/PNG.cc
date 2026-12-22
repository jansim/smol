// PNG: read and written with lodepng, which stores the pixels in the smallest form that holds them, and
// compressed with libdeflate. Lossy, it is scaled down and reduced to a palette when that isn't visible
// at the wanted quality.

#include "Engine.hh"

#include <lodepng.h>

#include <algorithm>
#include <cmath>
#include <cstdlib>
#include <cstring>
#include <stdexcept>

namespace smol::image {

namespace {

constexpr uint64_t max_pixels = 400ULL * 1000 * 1000;
constexpr unsigned unknown_critical_chunk = 69; // lodepng's error

// lodepng's hook for another compressor. `custom_context` points to the level.
unsigned compressZlib(
    unsigned char** out, size_t* out_size, unsigned char const* in, size_t size, LodePNGCompressSettings const* settings) {
    try {
        Bytes data = deflate(in, size, *static_cast<int const*>(settings->custom_context));
        *out = static_cast<unsigned char*>(std::malloc(data.size()));
        if (!*out) return 83; // out of memory
        std::memcpy(*out, data.data(), data.size());
        *out_size = data.size();
        return 0;
    } catch (...) {
        return 83;
    }
}

bool isAnimated(Bytes const& data) {
    auto begin = reinterpret_cast<unsigned char const*>(data.data()), end = begin + data.size();
    return lodepng_chunk_find_const(begin + 8, end, "acTL") != nullptr;
}

Bytes encode(lodepng::State& state, std::vector<uint8_t> const& pixels, int width, int height) {
    auto run = [&](LodePNGFilterStrategy strategy, int level) {
        state.encoder.filter_strategy = strategy;
        state.encoder.zlibsettings.custom_context = &level;
        std::vector<uint8_t> out;
        if (lodepng::encode(out, pixels, unsigned(width), unsigned(height), state)) throw std::runtime_error("PNG encoding failed");
        return Bytes(out.begin(), out.end());
    };
    // Quick estimates tell which way of filtering is worth the time.
    bool isPlain = run(LFS_ZERO, 3).size() <= run(LFS_MINSUM, 3).size();
    return run(isPlain ? LFS_ZERO : LFS_MINSUM, 0);
}

} // namespace

Bytes compressPNG(Bytes const& data, SmolImageOptions const& options, Progress const& progress) {
    auto bytes = reinterpret_cast<unsigned char const*>(data.data());
    lodepng::State state;
    unsigned w = 0, h = 0;
    if (lodepng_inspect(&w, &h, &state, bytes, data.size()) || uint64_t(w) * h > max_pixels) throw Unreadable();
    // Only the first picture of an animation would be left.
    if (isAnimated(data)) throw Unsupported();

    LodePNGInfo& info = state.info_png;
    state.info_raw.bitdepth = info.color.bitdepth == 16 && !options.lossy ? 16 : 8;
    state.decoder.read_text_chunks = !options.remove_metadata;
    std::vector<uint8_t> pixels;
    if (unsigned error = lodepng::decode(pixels, w, h, state, bytes, data.size())) {
        if (error == unknown_critical_chunk) throw Unsupported();
        throw Unreadable();
    }
    progress.report(0.15);

    if (options.remove_metadata) {
        info.time_defined = 0;
        lodepng_clear_exif(&info);
    }
    // These describe how the pixels were stored, which changes.
    info.sbit_defined = info.background_defined = info.interlace_method = 0;
    state.encoder.filter_palette_zero = 0;
    state.encoder.zlibsettings.custom_zlib = compressZlib;
    if (!options.lossy) return encode(state, pixels, int(w), int(h));

    Raster image{int(w), int(h), 4, std::move(pixels)};
    int width = image.w, height = image.h;
    fit(width, height, options.max_size);
    if (width != image.w || height != image.h) image = downscale(image, width, height, true);
    progress.report(0.25);

    Bytes best = encode(state, image.px, width, height);
    LodePNGColorStats stats;
    lodepng_color_stats_init(&stats);
    lodepng_compute_color_stats(&stats, image.px.data(), unsigned(width), unsigned(height), &state.info_raw);
    // Color profiles for gray pictures don't allow palettes.
    bool const has_gray_profile = info.iccp_defined && lodepng_is_greyscale_type(&info.color);
    if (stats.numcolors > 256 && !has_gray_profile) {
        double const quality = std::clamp(options.quality, 0.0, 1.0);
        int const colors = std::clamp(int(std::lround(32 + 224 * quality / 0.7)), 32, 256);
        double error = 0;
        Raster reduced = quantize(image, colors, error, progress);
        // How far colors may be off on average, of 255.
        if (error <= 2 + 20 * (1 - quality)) {
            // The exact form still wins when dithering makes a smooth picture larger.
            Bytes candidate = encode(state, reduced.px, width, height);
            if (candidate.size() < best.size()) best = std::move(candidate);
        }
    }
    return best;
}

} // namespace smol::image
