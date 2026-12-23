// Internal interfaces of the image engine.
#pragma once

#include "SmolImageEngine.h"

#include <flate.hh>
#include <raster.hh>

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

// The size that fits `max_size` (0 for any), never larger than it was.
void fit(int& width, int& height, int max_size);

// Reduces an RGBA picture to the `colors` that suit it best, dithered. Sets `error` to how far they are
// off: the root mean square per channel, before dithering.
Raster quantize(Raster const& rgba, int colors, double& error, Progress const& progress);

Bytes compressJPEG(Bytes const& data, SmolImageOptions const& options, Progress const& progress);
Bytes compressPNG(Bytes const& data, SmolImageOptions const& options, Progress const& progress);

} // namespace smol::image
