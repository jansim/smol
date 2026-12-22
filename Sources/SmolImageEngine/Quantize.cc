// Reduces a picture to a palette: a median cut by variance, refined with k-means, then dithered
// (Floyd-Steinberg). Colors are weighed by their opacity throughout.

#include "Engine.hh"

#include <algorithm>
#include <array>
#include <cmath>
#include <unordered_map>

namespace smol::image {

namespace {

// Premultiplied RGB and alpha, 0 ... 255.
using Color = std::array<float, 4>;

Color premultiplied(uint8_t const* p) {
    float a = float(p[3]) / 255.f;
    return {float(p[0]) * a, float(p[1]) * a, float(p[2]) * a, float(p[3])};
}

float distance(Color const& a, Color const& b) {
    float sum = 0;
    for (size_t c = 0; c < 4; ++c) sum += (a[c] - b[c]) * (a[c] - b[c]);
    return sum;
}

struct Entry {
    Color color;
    float weight;
    int cluster;
};

struct Box {
    size_t begin, end;
    Color mean{};
    double spread = 0; // weighted squared distance to the mean
    size_t axis = 0;   // where it is spread most
};

// The picture's colors and how often each occurs. Close colors are merged when there are very many.
std::vector<Entry> histogram(Raster const& image) {
    for (int bits : {8, 6, 5}) {
        unsigned mask = 0xFFu << (8 - bits) & 0xFFu;
        struct Sum {
            std::array<double, 4> color{};
            double weight = 0;
        };
        std::unordered_map<uint32_t, Sum> counts;
        bool tooMany = false;
        for (size_t i = 0; i < image.pixels.size(); i += 4) {
            uint8_t const* p = image.pixels.data() + i;
            uint32_t key = p[3] == 0 ? 0 : (p[0] & mask) << 24 | (p[1] & mask) << 16 | (p[2] & mask) << 8 | std::max(p[3] & mask, 1u);
            Sum& sum = counts[key];
            Color color = premultiplied(p);
            for (size_t c = 0; c < 4; ++c) sum.color[c] += double(color[c]);
            sum.weight += 1;
            if (counts.size() > 60000 && bits > 5) {
                tooMany = true;
                break;
            }
        }
        if (tooMany) continue;
        std::vector<Entry> entries;
        entries.reserve(counts.size());
        for (auto const& [key, sum] : counts) {
            Entry entry{{}, float(sum.weight), 0};
            for (size_t c = 0; c < 4; ++c) entry.color[c] = float(sum.color[c] / sum.weight);
            entries.push_back(entry);
        }
        // The map's order differs between systems; the result shouldn't.
        std::sort(entries.begin(), entries.end(), [](Entry const& a, Entry const& b) { return a.color < b.color; });
        return entries;
    }
    return {};
}

void measure(std::vector<Entry> const& entries, Box& box) {
    std::array<double, 4> sum{}, squares{};
    double weight = 0;
    for (size_t i = box.begin; i < box.end; ++i) {
        weight += double(entries[i].weight);
        for (size_t c = 0; c < 4; ++c) {
            double value = double(entries[i].color[c]);
            sum[c] += value * double(entries[i].weight);
            squares[c] += value * value * double(entries[i].weight);
        }
    }
    box.spread = 0;
    double widest = -1;
    for (size_t c = 0; c < 4; ++c) {
        box.mean[c] = float(sum[c] / weight);
        double spread = std::max(0.0, squares[c] - sum[c] * sum[c] / weight);
        box.spread += spread;
        if (spread > widest) widest = spread, box.axis = c;
    }
}

std::vector<Color> cut(std::vector<Entry>& entries, size_t colors) {
    std::vector<Box> boxes{{0, entries.size()}};
    measure(entries, boxes[0]);
    while (boxes.size() < colors) {
        auto widest = std::max_element(boxes.begin(), boxes.end(), [](Box const& a, Box const& b) { return a.spread < b.spread; });
        if (widest->end - widest->begin < 2 || widest->spread <= 0) break;
        Box box = *widest;
        float middle = box.mean[box.axis];
        auto begin = entries.begin() + long(box.begin), end = entries.begin() + long(box.end);
        auto split = std::partition(begin, end, [&](Entry const& e) { return e.color[box.axis] < middle; });
        if (split == begin || split == end) {
            // Only rounding is left to split.
            widest->spread = 0;
            continue;
        }
        size_t at = size_t(split - entries.begin());
        Box left{box.begin, at}, right{at, box.end};
        measure(entries, left);
        measure(entries, right);
        *widest = left;
        boxes.push_back(right);
    }
    std::vector<Color> palette;
    for (Box const& box : boxes) palette.push_back(box.mean);
    return palette;
}

size_t nearest(std::vector<Color> const& palette, Color const& color) {
    size_t best = 0;
    float least = distance(palette[0], color);
    for (size_t i = 1; i < palette.size(); ++i) {
        float d = distance(palette[i], color);
        if (d < least) least = d, best = i;
    }
    return best;
}

// Moves the palette's colors to the middle of what they stand for. Returns the mean squared error.
double refine(std::vector<Entry> const& entries, std::vector<Color>& palette) {
    std::vector<std::array<double, 5>> sums(palette.size());
    double error = 0, total = 0;
    for (Entry const& entry : entries) {
        size_t i = nearest(palette, entry.color);
        double weight = double(entry.weight);
        error += double(distance(palette[i], entry.color)) * weight;
        total += weight;
        for (size_t c = 0; c < 4; ++c) sums[i][c] += double(entry.color[c]) * weight;
        sums[i][4] += weight;
    }
    for (size_t i = 0; i < palette.size(); ++i) {
        if (sums[i][4] <= 0) continue;
        for (size_t c = 0; c < 4; ++c) palette[i][c] = float(sums[i][c] / sums[i][4]);
    }
    return total > 0 ? error / total : 0;
}

} // namespace

Quantized quantize(Raster const& image, int colors, Progress const& progress) {
    auto entries = histogram(image);
    progress.report(0.3);
    auto palette = cut(entries, size_t(colors));
    double error = 0;
    for (int i = 0; i < 4; ++i) {
        error = refine(entries, palette);
        progress.report(0.35 + 0.05 * i);
    }

    Quantized result;
    result.error = std::sqrt(error / 4);
    for (Color& color : palette) {
        // Nothing that was opaque or transparent becomes almost that.
        float alpha = color[3] >= 253 ? 255.f : color[3] <= 2 ? 0.f : std::round(color[3]);
        for (size_t c = 0; c < 3; ++c) {
            float value = alpha > 0 ? std::clamp(color[c] * 255.f / color[3], 0.f, 255.f) : 0;
            result.palette.push_back(uint8_t(std::lround(value)));
        }
        result.palette.push_back(uint8_t(alpha));
        color = premultiplied(&result.palette[result.palette.size() - 4]);
    }

    // The nearest color of each small cell of the color space, filled in as needed.
    std::vector<uint16_t> cells(size_t(1) << 22, 0xFFFF);
    auto find = [&](Color const& color) {
        auto level = [](float value, int bits) { return size_t(std::clamp(value, 0.f, 255.f)) >> (8 - bits); };
        size_t key = level(color[0], 6) << 16 | level(color[1], 6) << 10 | level(color[2], 6) << 4 | level(color[3], 4);
        if (cells[key] == 0xFFFF) cells[key] = uint16_t(nearest(palette, color));
        return size_t(cells[key]);
    };

    size_t const width = size_t(image.width), height = size_t(image.height);
    result.indices.resize(width * height);
    std::vector<Color> errors(width + 2), below(width + 2);
    // Full strength makes flat areas noisy, which looks worse and compresses badly.
    float const strength = 0.8f;
    for (size_t y = 0; y < height; ++y) {
        if (y % 64 == 0) progress.report(0.55 + 0.2 * double(y) / double(height));
        std::fill(below.begin(), below.end(), Color{});
        bool const backwards = y % 2 == 1;
        for (size_t k = 0; k < width; ++k) {
            size_t x = backwards ? width - 1 - k : k;
            uint8_t const* pixel = image.pixels.data() + (y * width + x) * 4;
            Color wanted = premultiplied(pixel), exact = wanted;
            // Transparent stays transparent, and passes no error on.
            if (pixel[3] != 0) {
                for (size_t c = 0; c < 4; ++c) wanted[c] = std::clamp(wanted[c] + errors[x + 1][c] * strength, 0.f, 255.f);
                if (pixel[3] == 255) wanted[3] = 255;
            }
            size_t index = distance(palette[find(exact)], exact) == 0 ? find(exact) : find(wanted);
            result.indices[y * width + x] = uint8_t(index);
            if (pixel[3] == 0) continue;
            size_t ahead = backwards ? x : x + 2, behind = backwards ? x + 2 : x;
            for (size_t c = 0; c < 4; ++c) {
                float off = wanted[c] - palette[index][c];
                errors[ahead][c] += off * 7 / 16;
                below[behind][c] += off * 3 / 16;
                below[x + 1][c] += off * 5 / 16;
                below[ahead][c] += off * 1 / 16;
            }
        }
        std::swap(errors, below);
    }
    return result;
}

} // namespace smol::image
