// PNG: stored in the smallest form that has the same pixels, compressed with libdeflate. Lossy, it is
// scaled down and reduced to a palette when that isn't visible at the wanted quality.

#include "Engine.hh"

#include <algorithm>
#include <array>
#include <cmath>
#include <cstring>
#include <optional>
#include <unordered_map>

namespace smol::image {

namespace {

constexpr char signature[] = "\x89PNG\r\n\x1a\n";
constexpr uint64_t max_pixels = 400ULL * 1000 * 1000;

enum ColorType { gray = 0, rgb = 2, indexed = 3, gray_alpha = 4, rgba = 6 };

int channelsOf(int type) {
    switch (type) {
    case rgb: return 3;
    case gray_alpha: return 2;
    case rgba: return 4;
    default: return 1;
    }
}

struct Chunk {
    std::string type;
    Bytes data;
};

// An uncompressed picture as PNG stores it: rows of packed samples, without filters.
struct Picture {
    int width = 0, height = 0, depth = 8, type = rgba;
    Bytes palette, transparency; // PLTE, tRNS
    Bytes rows;

    int bitsPerPixel() const { return depth * channelsOf(type); }
    size_t rowBytes() const { return rowBytes(width); }
    size_t rowBytes(int columns) const { return (size_t(columns) * size_t(bitsPerPixel()) + 7) / 8; }
    size_t pixelBytes() const { return size_t(std::max(1, bitsPerPixel() / 8)); }
};

uint32_t read32(Bytes const& data, size_t at) {
    uint32_t value = 0;
    for (size_t i = 0; i < 4; ++i) value = value << 8 | uint8_t(data[at + i]);
    return value;
}

void append32(Bytes& out, uint32_t value) {
    for (int shift = 24; shift >= 0; shift -= 8) out.push_back(char(value >> shift & 0xFF));
}

uint32_t crc32(char const* data, size_t size) {
    static auto const table = [] {
        std::array<uint32_t, 256> t{};
        for (uint32_t n = 0; n < 256; ++n) {
            uint32_t c = n;
            for (int k = 0; k < 8; ++k) c = c & 1 ? 0xEDB88320u ^ (c >> 1) : c >> 1;
            t[n] = c;
        }
        return t;
    }();
    uint32_t crc = 0xFFFFFFFFu;
    for (size_t i = 0; i < size; ++i) crc = table[(crc ^ uint8_t(data[i])) & 0xFF] ^ (crc >> 8);
    return ~crc;
}

void appendChunk(Bytes& out, std::string const& type, Bytes const& data) {
    append32(out, uint32_t(data.size()));
    size_t start = out.size();
    out += type;
    out += data;
    append32(out, crc32(out.data() + start, out.size() - start));
}

// Undoes the filters of `rows` rows, moving them to `to` without their filter bytes.
void unfilter(uint8_t const* from, uint8_t* to, size_t rows, size_t row_bytes, size_t bpp) {
    std::vector<uint8_t> zero(row_bytes, 0);
    uint8_t const* up = zero.data();
    for (size_t y = 0; y < rows; ++y, from += row_bytes + 1, to += row_bytes) {
        int filter = from[0];
        if (filter > 4) throw Unreadable();
        for (size_t x = 0; x < row_bytes; ++x) {
            int a = x >= bpp ? to[x - bpp] : 0, b = up[x], c = x >= bpp ? up[x - bpp] : 0, predicted = 0;
            switch (filter) {
            case 1: predicted = a; break;
            case 2: predicted = b; break;
            case 3: predicted = (a + b) >> 1; break;
            case 4: {
                int p = a + b - c, pa = std::abs(p - a), pb = std::abs(p - b), pc = std::abs(p - c);
                predicted = pa <= pb && pa <= pc ? a : pb <= pc ? b : c;
                break;
            }
            default: break;
            }
            to[x] = uint8_t(from[x + 1] + predicted);
        }
        up = to;
    }
}

unsigned sampleAt(uint8_t const* row, size_t index, int depth) {
    if (depth == 8) return row[index];
    if (depth == 16) return unsigned(row[index * 2]) << 8 | row[index * 2 + 1];
    size_t bit = index * size_t(depth);
    return unsigned(row[bit / 8]) >> (8 - size_t(depth) - bit % 8) & ((1u << depth) - 1);
}

void decode(Picture& picture, Bytes const& compressed, bool interlaced) {
    struct Pass {
        int x, y, dx, dy;
    };
    static constexpr Pass adam7[] = {{0, 0, 8, 8}, {4, 0, 8, 8}, {0, 4, 4, 8}, {2, 0, 4, 4}, {0, 2, 2, 4}, {1, 0, 2, 2}, {0, 1, 1, 2}};
    size_t const bpp = picture.pixelBytes(), row_bytes = picture.rowBytes();
    picture.rows.assign(size_t(picture.height) * row_bytes, '\0');
    auto rows = reinterpret_cast<uint8_t*>(picture.rows.data());
    if (!interlaced) {
        Bytes raw(size_t(picture.height) * (row_bytes + 1), '\0');
        if (!inflate(compressed.data(), compressed.size(), raw)) throw Unreadable();
        unfilter(reinterpret_cast<uint8_t const*>(raw.data()), rows, size_t(picture.height), row_bytes, bpp);
        return;
    }
    auto size = [&](Pass const& p) {
        return std::pair{(picture.width - p.x + p.dx - 1) / p.dx, (picture.height - p.y + p.dy - 1) / p.dy};
    };
    size_t total = 0;
    for (Pass const& pass : adam7) {
        auto [w, h] = size(pass);
        if (w > 0 && h > 0) total += size_t(h) * (picture.rowBytes(w) + 1);
    }
    Bytes raw(total, '\0');
    if (!inflate(compressed.data(), compressed.size(), raw)) throw Unreadable();
    auto from = reinterpret_cast<uint8_t const*>(raw.data());
    size_t const bits = size_t(picture.bitsPerPixel());
    for (Pass const& pass : adam7) {
        auto [w, h] = size(pass);
        if (w <= 0 || h <= 0) continue;
        size_t const pass_bytes = picture.rowBytes(w);
        std::vector<uint8_t> part(size_t(h) * pass_bytes);
        unfilter(from, part.data(), size_t(h), pass_bytes, bpp);
        from += size_t(h) * (pass_bytes + 1);
        for (int y = 0; y < h; ++y) {
            uint8_t const* source = part.data() + size_t(y) * pass_bytes;
            uint8_t* target = rows + size_t(pass.y + y * pass.dy) * row_bytes;
            for (int x = 0; x < w; ++x) {
                size_t column = size_t(pass.x + x * pass.dx);
                if (bits >= 8) {
                    std::memcpy(target + column * bpp, source + size_t(x) * bpp, bpp);
                } else {
                    unsigned value = sampleAt(source, size_t(x), int(bits));
                    size_t bit = column * bits;
                    target[bit / 8] |= uint8_t(value << (8 - bits - bit % 8));
                }
            }
        }
    }
}

// Whether 16-bit samples only repeat 8-bit ones, so that 8 bits hold them exactly.
bool isReally8Bit(Picture const& picture) {
    for (size_t i = 0; i + 1 < picture.rows.size(); i += 2) {
        if (picture.rows[i] != picture.rows[i + 1]) return false;
    }
    return true;
}

// The picture as 8-bit RGBA: exact, except for 16-bit samples, which keep their high byte.
Raster toRGBA(Picture const& picture) {
    Raster out{picture.width, picture.height, 4, {}};
    out.pixels.resize(size_t(picture.width) * size_t(picture.height) * 4);
    int const n = channelsOf(picture.type), depth = picture.depth;
    unsigned const most = (1u << depth) - 1;
    std::optional<std::array<unsigned, 3>> key;
    if (picture.type == gray && picture.transparency.size() >= 2) {
        unsigned value = unsigned(uint8_t(picture.transparency[0])) << 8 | uint8_t(picture.transparency[1]);
        key = {value, value, value};
    } else if (picture.type == rgb && picture.transparency.size() >= 6) {
        key.emplace();
        for (size_t c = 0; c < 3; ++c) {
            (*key)[c] = unsigned(uint8_t(picture.transparency[c * 2])) << 8 | uint8_t(picture.transparency[c * 2 + 1]);
        }
    }
    uint8_t* to = out.pixels.data();
    for (int y = 0; y < picture.height; ++y) {
        auto row = reinterpret_cast<uint8_t const*>(picture.rows.data()) + size_t(y) * picture.rowBytes();
        for (size_t x = 0; x < size_t(picture.width); ++x, to += 4) {
            if (picture.type == indexed) {
                size_t i = sampleAt(row, x, depth);
                if (i * 3 + 3 > picture.palette.size()) throw Unreadable();
                for (size_t c = 0; c < 3; ++c) to[c] = uint8_t(picture.palette[i * 3 + c]);
                to[3] = i < picture.transparency.size() ? uint8_t(picture.transparency[i]) : 255;
                continue;
            }
            unsigned samples[4];
            for (size_t c = 0; c < size_t(n); ++c) samples[c] = sampleAt(row, x * size_t(n) + c, depth);
            auto scaled = [&](unsigned value) { return uint8_t(depth == 16 ? value >> 8 : value * 255 / most); };
            bool isGray = n < 3;
            for (size_t c = 0; c < 3; ++c) to[c] = scaled(samples[isGray ? 0 : c]);
            to[3] = n == 2 ? scaled(samples[1]) : n == 4 ? scaled(samples[3]) : 255;
            if (key && samples[0] == (*key)[0] && (isGray || (samples[1] == (*key)[1] && samples[2] == (*key)[2]))) to[3] = 0;
        }
    }
    return out;
}

Picture packed(int width, int height, int depth, int type, std::vector<uint8_t> const& samples) {
    Picture out;
    out.width = width, out.height = height, out.depth = depth, out.type = type;
    size_t const count = size_t(width) * size_t(channelsOf(type)), row_bytes = out.rowBytes();
    if (depth == 8) {
        out.rows.assign(samples.begin(), samples.end());
        return out;
    }
    out.rows.assign(row_bytes * size_t(height), '\0');
    for (size_t y = 0; y < size_t(height); ++y) {
        for (size_t x = 0; x < count; ++x) {
            size_t bit = x * size_t(depth);
            char& byte = out.rows[y * row_bytes + bit / 8];
            byte = char(uint8_t(byte) | samples[y * count + x] << (8 - size_t(depth) - bit % 8));
        }
    }
    return out;
}

// A palette picture. Colors that aren't opaque come first, so that the list of alphas stays short.
Picture withPalette(int width, int height, std::vector<uint8_t> const& palette, std::vector<uint8_t> indices) {
    size_t const count = palette.size() / 4;
    std::vector<size_t> order(count);
    for (size_t i = 0; i < count; ++i) order[i] = i;
    std::stable_partition(order.begin(), order.end(), [&](size_t i) { return palette[i * 4 + 3] != 255; });
    std::vector<uint8_t> place(count);
    Bytes colors, alphas;
    for (size_t i = 0; i < count; ++i) {
        size_t from = order[i] * 4;
        place[order[i]] = uint8_t(i);
        for (size_t c = 0; c < 3; ++c) colors.push_back(char(palette[from + c]));
        if (palette[from + 3] != 255) alphas.push_back(char(palette[from + 3]));
    }
    for (uint8_t& index : indices) index = place[index];
    int depth = count <= 2 ? 1 : count <= 4 ? 2 : count <= 16 ? 4 : 8;
    Picture out = packed(width, height, depth, indexed, indices);
    out.palette = colors, out.transparency = alphas;
    return out;
}

// Which forms the color profile that goes with the picture allows.
struct Allowed {
    bool gray = true, color = true;
};

// The forms an RGBA picture can be stored in without changing it: with a palette, and with only the
// channels it needs.
std::vector<Picture> exactForms(Raster const& image, Allowed allowed) {
    std::vector<Picture> forms;
    size_t const count = size_t(image.width) * size_t(image.height);
    bool isOpaque = true, isGray = allowed.gray;
    std::unordered_map<uint32_t, uint8_t> seen;
    std::vector<uint8_t> palette, indices(count);
    bool fits = allowed.color;
    for (size_t i = 0; i < count; ++i) {
        uint8_t const* p = image.pixels.data() + i * 4;
        if (p[3] != 255) isOpaque = false;
        if (p[0] != p[1] || p[1] != p[2]) isGray = false;
        if (!fits) continue;
        uint32_t color;
        std::memcpy(&color, p, 4);
        auto found = seen.find(color);
        if (found == seen.end()) {
            if (seen.size() == 256) {
                fits = false;
                continue;
            }
            found = seen.emplace(color, uint8_t(seen.size())).first;
            palette.insert(palette.end(), p, p + 4);
        }
        indices[i] = found->second;
    }
    if (fits) forms.push_back(withPalette(image.width, image.height, palette, std::move(indices)));
    if (!allowed.color) isGray = true;

    int const type = isGray ? (isOpaque ? gray : gray_alpha) : (isOpaque ? rgb : rgba);
    std::vector<uint8_t> samples;
    samples.reserve(count * size_t(channelsOf(type)));
    for (size_t i = 0; i < count; ++i) {
        uint8_t const* p = image.pixels.data() + i * 4;
        samples.insert(samples.end(), p, p + (isGray ? 1 : 3));
        if (!isOpaque) samples.push_back(p[3]);
    }
    forms.push_back(packed(image.width, image.height, 8, type, samples));
    return forms;
}

// The picture's IDAT data, filtered in the way that compresses best.
Bytes compress(Picture const& picture) {
    size_t const row_bytes = picture.rowBytes(), rows = size_t(picture.height);
    Bytes plain;
    plain.reserve(rows * (row_bytes + 1));
    for (size_t y = 0; y < rows; ++y) {
        plain.push_back('\0');
        plain.append(picture.rows, y * row_bytes, row_bytes);
    }
    Bytes filtered = pngPredict(
        reinterpret_cast<uint8_t const*>(picture.rows.data()), rows, row_bytes, picture.pixelBytes());
    // Quick estimates tell which one is worth the time.
    bool isPlain = deflate(plain.data(), plain.size(), 3).size() <= deflate(filtered.data(), filtered.size(), 3).size();
    Bytes& better = isPlain ? plain : filtered;
    return deflate(better.data(), better.size());
}

Bytes write(Picture const& picture, std::vector<Chunk> const& before, std::vector<Chunk> const& after) {
    Bytes out(signature, 8), header;
    append32(header, uint32_t(picture.width));
    append32(header, uint32_t(picture.height));
    header += {char(picture.depth), char(picture.type), 0, 0, 0};
    appendChunk(out, "IHDR", header);
    for (Chunk const& chunk : before) appendChunk(out, chunk.type, chunk.data);
    if (!picture.palette.empty()) appendChunk(out, "PLTE", picture.palette);
    if (!picture.transparency.empty()) appendChunk(out, "tRNS", picture.transparency);
    appendChunk(out, "IDAT", compress(picture));
    for (Chunk const& chunk : after) appendChunk(out, chunk.type, chunk.data);
    appendChunk(out, "IEND", {});
    return out;
}

} // namespace

Bytes compressPNG(Bytes const& data, SmolImageOptions const& options, Progress const& progress) {
    if (data.size() < 8 || data.compare(0, 8, signature, 8) != 0) throw Unreadable();
    Picture picture;
    std::vector<Chunk> before, after;
    Bytes compressed;
    bool interlaced = false, has_header = false, has_profile = false;
    for (size_t at = 8; at + 12 <= data.size();) {
        size_t length = read32(data, at);
        if (length > data.size() - at - 12) throw Unreadable();
        std::string type = data.substr(at + 4, 4);
        Bytes content = data.substr(at + 8, length);
        at += length + 12;
        if (type == "IHDR") {
            if (length != 13) throw Unreadable();
            uint32_t width = read32(content, 0), height = read32(content, 4);
            picture.depth = uint8_t(content[8]), picture.type = uint8_t(content[9]), interlaced = content[12] != 0;
            int d = picture.depth, t = picture.type;
            bool isValid = (d == 8 && (t <= 6 && t != 1 && t != 5)) || (d == 16 && (t == gray || t == rgb || t == gray_alpha || t == rgba)) ||
                ((d == 1 || d == 2 || d == 4) && (t == gray || t == indexed));
            if (!isValid || width == 0 || height == 0 || uint64_t(width) * height > max_pixels) throw Unreadable();
            picture.width = int(width), picture.height = int(height);
            has_header = true;
        } else if (type == "PLTE") {
            if (picture.type == indexed) picture.palette = content;
        } else if (type == "tRNS") {
            picture.transparency = content;
        } else if (type == "IDAT") {
            compressed += content;
        } else if (type == "IEND") {
            break;
        } else if (type == "acTL") {
            // Only the first picture of an animation would be left.
            throw Unsupported();
        } else if (type == "iCCP" || type == "sRGB" || type == "gAMA" || type == "cHRM" || type == "cICP" || type == "pHYs") {
            if (type == "iCCP") has_profile = true;
            before.push_back({type, content});
        } else if (type == "tEXt" || type == "zTXt" || type == "iTXt" || type == "eXIf" || type == "tIME") {
            if (!options.remove_metadata) after.push_back({type, content});
        } else if (type[0] < 'a') {
            // A critical chunk this doesn't know.
            throw Unsupported();
        }
    }
    if (!has_header || compressed.empty()) throw Unreadable();
    decode(picture, compressed, interlaced);
    progress.report(0.15);

    // A color profile is made for either gray or color pictures.
    bool const was_gray = picture.type == gray || picture.type == gray_alpha;
    Allowed allowed;
    if (has_profile) allowed.gray = was_gray, allowed.color = !was_gray;

    if (picture.depth == 16 && !options.lossy && (!isReally8Bit(picture) || !picture.transparency.empty())) {
        return write(picture, before, after);
    }
    Raster image = toRGBA(picture);
    picture.rows = {};
    if (options.lossy) {
        int width = image.width, height = image.height;
        fit(width, height, options.max_size);
        if (width != image.width || height != image.height) image = downscale(image, width, height, true);
    }
    progress.report(0.25);

    std::vector<Picture> forms = exactForms(image, allowed);
    bool const has_palette = forms.size() > 1;
    if (options.lossy && !has_palette && allowed.color) {
        double const quality = std::clamp(options.quality, 0.0, 1.0);
        int const colors = std::clamp(int(std::lround(32 + 224 * quality / 0.7)), 32, 256);
        Quantized reduced = quantize(image, colors, progress);
        // How far colors may be off on average, of 255.
        if (reduced.error <= 2 + 20 * (1 - quality)) {
            // The exact form still wins when dithering makes a smooth picture larger.
            forms.push_back(withPalette(image.width, image.height, reduced.palette, std::move(reduced.indices)));
        }
    }
    Bytes best;
    for (size_t i = 0; i < forms.size(); ++i) {
        progress.report(0.75 + 0.2 * double(i) / double(forms.size()));
        Bytes candidate = write(forms[i], before, after);
        if (best.empty() || candidate.size() < best.size()) best = std::move(candidate);
    }
    return best;
}

} // namespace smol::image
