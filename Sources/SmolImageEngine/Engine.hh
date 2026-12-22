// Internal interfaces of the image engine.
#pragma once

#include "SmolImageEngine.h"

#include <flate.hh>

#include <cstdint>
#include <functional>
#include <vector>

namespace smol::image {

struct Unreadable {};
struct Unsupported {};
struct Cancelled {};

struct Progress {
    SmolImageProgress callback;
    void* context;

    // Throws Cancelled when the caller asks to stop.
    void report(double fraction) const {
        if (callback && callback(context, fraction)) throw Cancelled();
    }
};

// Interleaved 8-bit samples.
struct Raster {
    int width = 0, height = 0, channels = 0;
    std::vector<uint8_t> pixels;
};

// The size that fits `max_size` (0 for any), never larger than it was.
void fit(int& width, int& height, int max_size);

// Scales down by averaging the area each new pixel covers. With `alpha`, the last channel weighs the
// others, so that the colors of transparent pixels don't bleed into visible ones.
Raster downscale(Raster const& source, int width, int height, bool alpha);

// A picture with at most 256 colors.
struct Quantized {
    std::vector<uint8_t> palette; // RGBA
    std::vector<uint8_t> indices; // one per pixel
    double error = 0;             // root mean square per channel, before dithering
};

// Picks the `colors` that suit an RGBA picture best, and dithers it to them.
Quantized quantize(Raster const& rgba, int colors, Progress const& progress);

Bytes compressJPEG(Bytes const& data, SmolImageOptions const& options, Progress const& progress);
Bytes compressPNG(Bytes const& data, SmolImageOptions const& options, Progress const& progress);

} // namespace smol::image
