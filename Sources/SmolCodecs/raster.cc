// Scaling pictures down with stb_image_resize2.

#include "raster.hh"

#include <new>

#define STB_IMAGE_RESIZE_IMPLEMENTATION
#define STB_IMAGE_RESIZE_STATIC
#include <stb_image_resize2.h>

namespace smol {

Raster downscale(Raster const& source, int width, int height, bool alpha) {
    int const n = source.n;
    Raster out{width, height, n, std::vector<uint8_t>(size_t(width) * size_t(height) * size_t(n))};
    if (n > 4) {
        // More channels than stb takes (spot colours in PDFs): one at a time.
        Raster plane{source.w, source.h, 1, std::vector<uint8_t>(size_t(source.w) * size_t(source.h))};
        for (size_t c = 0; c < size_t(n); ++c) {
            for (size_t i = 0; i < plane.size(); ++i) plane.px[i] = source.px[i * size_t(n) + c];
            Raster const scaled = downscale(plane, width, height);
            for (size_t i = 0; i < scaled.size(); ++i) out.px[i * size_t(n) + c] = scaled.px[i];
        }
        return out;
    }
    // Not the number of channels: stb takes 4 for RGBA, and would weigh CMYK's colours by its black.
    stbir_pixel_layout const layout = alpha ? (n == 4 ? STBIR_RGBA : STBIR_RA)
        : n == 1 ? STBIR_1CHANNEL : n == 2 ? STBIR_2CHANNEL : n == 3 ? STBIR_RGB : STBIR_4CHANNEL;
    if (!stbir_resize(source.px.data(), source.w, source.h, 0, out.px.data(), width, height, 0, layout,
                      STBIR_TYPE_UINT8, STBIR_EDGE_CLAMP, STBIR_FILTER_BOX)) {
        throw std::bad_alloc();
    }
    return out;
}

} // namespace smol
