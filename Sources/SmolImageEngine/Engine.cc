// The C interface.

#include "Engine.hh"

#include <algorithm>
#include <cmath>
#include <cstdlib>
#include <cstring>

namespace smol::image {

void fit(int& width, int& height, int max_size) {
    int longest = std::max(width, height);
    if (max_size <= 0 || longest <= max_size) return;
    double factor = double(max_size) / longest;
    width = std::max(1, int(std::lround(width * factor)));
    height = std::max(1, int(std::lround(height * factor)));
}

namespace {

// The source pixels a new pixel covers along one axis, and how much of each.
struct Span {
    int first;
    std::vector<float> weights;
};

std::vector<Span> spans(int from, int to) {
    std::vector<Span> result(static_cast<size_t>(to));
    double ratio = double(from) / to;
    for (int i = 0; i < to; ++i) {
        double start = i * ratio, end = std::min(double(from), (i + 1) * ratio);
        int first = int(start), last = std::min(from - 1, int(std::ceil(end)) - 1);
        Span& span = result[size_t(i)];
        span.first = first;
        for (int x = first; x <= last; ++x) {
            span.weights.push_back(float((std::min(end, x + 1.0) - std::max(start, double(x))) / ratio));
        }
    }
    return result;
}

} // namespace

Raster downscale(Raster const& source, int width, int height, bool alpha) {
    int const n = source.channels, colors = alpha ? n - 1 : n;
    auto const columns = spans(source.width, width), rows = spans(source.height, height);
    Raster out{width, height, n, std::vector<uint8_t>(size_t(width) * size_t(height) * size_t(n))};
    std::vector<float> sums(size_t(width) * size_t(n));
    for (int y = 0; y < height; ++y) {
        std::fill(sums.begin(), sums.end(), 0.f);
        Span const& row = rows[size_t(y)];
        for (size_t j = 0; j < row.weights.size(); ++j) {
            uint8_t const* line = source.pixels.data() + size_t(row.first + int(j)) * size_t(source.width) * size_t(n);
            for (int x = 0; x < width; ++x) {
                Span const& column = columns[size_t(x)];
                uint8_t const* pixel = line + size_t(column.first) * size_t(n);
                float* sum = sums.data() + size_t(x) * size_t(n);
                for (float weight : column.weights) {
                    weight *= row.weights[j];
                    if (alpha) {
                        sum[colors] += weight * pixel[colors];
                        weight *= float(pixel[colors]) / 255.f;
                    }
                    for (int c = 0; c < colors; ++c) sum[c] += weight * pixel[c];
                    pixel += n;
                }
            }
        }
        uint8_t* to = out.pixels.data() + size_t(y) * size_t(width) * size_t(n);
        for (int x = 0; x < width; ++x, to += n) {
            float const* sum = sums.data() + size_t(x) * size_t(n);
            float scale = 1;
            if (alpha) {
                scale = sum[colors] > 0 ? 255.f / sum[colors] : 0;
                to[colors] = uint8_t(std::min(255.f, sum[colors] + 0.5f));
            }
            for (int c = 0; c < colors; ++c) to[c] = uint8_t(std::min(255.f, sum[c] * scale + 0.5f));
        }
    }
    return out;
}

} // namespace smol::image

namespace {

using namespace smol::image;

template <typename Compress>
SmolImageStatus run(
    Compress compress, const unsigned char* data, size_t size, const SmolImageOptions* options,
    SmolImageProgress callback, void* context, unsigned char** out, size_t* out_size) {
    try {
        Progress progress{callback, context};
        progress.report(0);
        smol::Bytes result = compress(smol::Bytes(reinterpret_cast<char const*>(data), size), *options, progress);
        progress.report(1);
        *out = static_cast<unsigned char*>(std::malloc(std::max<size_t>(result.size(), 1)));
        if (!*out) return SMOL_IMAGE_FAILED;
        std::memcpy(*out, result.data(), result.size());
        *out_size = result.size();
        return SMOL_IMAGE_OK;
    } catch (Unreadable const&) {
        return SMOL_IMAGE_UNREADABLE;
    } catch (Unsupported const&) {
        return SMOL_IMAGE_UNSUPPORTED;
    } catch (Cancelled const&) {
        return SMOL_IMAGE_CANCELLED;
    } catch (...) {
        return SMOL_IMAGE_FAILED;
    }
}

} // namespace

SmolImageStatus smol_image_jpeg(
    const unsigned char* data, size_t size, const SmolImageOptions* options,
    SmolImageProgress progress, void* context, unsigned char** out, size_t* out_size) {
    return run(compressJPEG, data, size, options, progress, context, out, out_size);
}

SmolImageStatus smol_image_png(
    const unsigned char* data, size_t size, const SmolImageOptions* options,
    SmolImageProgress progress, void* context, unsigned char** out, size_t* out_size) {
    return run(compressPNG, data, size, options, progress, context, out, out_size);
}
