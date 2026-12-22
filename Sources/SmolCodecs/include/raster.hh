// Pictures as pixels, shared by the PDF and the image engine.
#pragma once

#include <cstddef>
#include <cstdint>
#include <vector>

namespace smol {

// Interleaved 8-bit samples.
struct Raster {
    int w = 0, h = 0, n = 0;
    std::vector<uint8_t> px;
    size_t size() const { return px.size(); }
};

// Scales down by averaging the area each new pixel covers. With `alpha`, the last channel weighs the
// others, so that the colors of transparent pixels don't bleed into visible ones.
Raster downscale(Raster const& source, int width, int height, bool alpha = false);

} // namespace smol
