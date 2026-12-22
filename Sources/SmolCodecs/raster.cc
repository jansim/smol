// Scaling pictures down.

#include "raster.hh"

#include <algorithm>
#include <cmath>

namespace smol {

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
    int const n = source.n, colors = alpha ? n - 1 : n;
    auto const columns = spans(source.w, width), rows = spans(source.h, height);
    Raster out{width, height, n, std::vector<uint8_t>(size_t(width) * size_t(height) * size_t(n))};
    std::vector<float> sums(size_t(width) * size_t(n));
    for (int y = 0; y < height; ++y) {
        std::fill(sums.begin(), sums.end(), 0.f);
        Span const& row = rows[size_t(y)];
        for (size_t j = 0; j < row.weights.size(); ++j) {
            uint8_t const* line = source.px.data() + size_t(row.first + int(j)) * size_t(source.w) * size_t(n);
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
        uint8_t* to = out.px.data() + size_t(y) * size_t(width) * size_t(n);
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

} // namespace smol
