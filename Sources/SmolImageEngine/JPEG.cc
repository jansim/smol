// JPEG: encoded again with mozjpeg, or losslessly with better entropy coding, whichever is smaller. The
// codec only deals with the picture; this carries the metadata over.

#include "Engine.hh"

#include <jpeg_codec.h>

#include <algorithm>
#include <cmath>
#include <cstdlib>
#include <memory>

namespace smol::image {

namespace {

using Buffer = std::unique_ptr<unsigned char, decltype(&std::free)>;

uint8_t byte(Bytes const& data, size_t i) { return uint8_t(data[i]); }

bool startsWith(Bytes const& data, size_t at, size_t end, char const* text, size_t length) {
    return at + length <= end && data.compare(at, length, text, length) == 0;
}

unsigned read(Bytes const& data, size_t at, int bytes, bool little) {
    unsigned value = 0;
    for (int i = 0; i < bytes; ++i) value |= unsigned(byte(data, at + size_t(i))) << (8 * (little ? i : bytes - 1 - i));
    return value;
}

// The orientation in an EXIF segment's TIFF structure (at `at`), 1 when there is none.
unsigned orientation(Bytes const& data, size_t at, size_t end) {
    if (at + 8 > end) return 1;
    bool little = data[at] == 'I';
    size_t directory = at + read(data, at + 4, 4, little);
    if (directory < at || directory + 2 > end) return 1;
    unsigned count = read(data, directory, 2, little);
    for (unsigned i = 0; i < count; ++i) {
        size_t entry = directory + 2 + size_t(i) * 12;
        if (entry + 12 > end) break;
        if (read(data, entry, 2, little) == 0x0112) {
            unsigned value = read(data, entry + 8, 2, little);
            return value >= 1 && value <= 8 ? value : 1;
        }
    }
    return 1;
}

// An EXIF segment with nothing but the orientation.
Bytes orientationSegment(unsigned value) {
    unsigned char const segment[] = {
        0xFF, 0xE1, 0, 34, 'E', 'x', 'i', 'f', 0, 0, 'M', 'M', 0, 42, 0, 0, 0, 8,
        0, 1, 0x01, 0x12, 0, 3, 0, 0, 0, 1, 0, static_cast<unsigned char>(value), 0, 0, 0, 0, 0, 0,
    };
    return Bytes(reinterpret_cast<char const*>(segment), sizeof segment);
}

// Calls `visit(marker, start, end)` for each segment before the picture data; start includes the marker.
template <typename Visit>
void segments(Bytes const& data, Visit visit) {
    size_t at = 2;
    while (at + 4 <= data.size() && byte(data, at) == 0xFF) {
        uint8_t marker = byte(data, at + 1);
        if (marker == 0xFF) {
            ++at;
            continue;
        }
        if (marker == 0xDA || marker == 0xD9) return;
        size_t end = at + 2 + read(data, at + 2, 2, false);
        if (end > data.size()) return;
        visit(marker, at, end);
        at = end;
    }
}

// The segments to carry over: all but those the encoder writes itself (JFIF, Adobe) and the index of
// further pictures behind the first one (MPF), which aren't kept.
Bytes metadata(Bytes const& data, bool remove) {
    Bytes kept, oriented;
    segments(data, [&](uint8_t marker, size_t start, size_t end) {
        size_t content = start + 4;
        bool isProfile = marker == 0xE2 && startsWith(data, content, end, "ICC_PROFILE\0", 12);
        if (remove && marker == 0xE1 && startsWith(data, content, end, "Exif\0\0", 6)) {
            unsigned value = orientation(data, content + 6, end);
            if (value != 1 && oriented.empty()) oriented = orientationSegment(value);
        }
        bool isMetadata = (marker > 0xE0 && marker <= 0xEF && marker != 0xEE) || marker == 0xFE;
        if (!isMetadata || startsWith(data, content, end, "MPF\0", 4)) return;
        if (isProfile || !remove) kept.append(data, start, end - start);
    });
    return oriented + kept;
}

Bytes withMetadata(unsigned char const* jpeg, size_t size, Bytes const& metadata) {
    Bytes out(reinterpret_cast<char const*>(jpeg), size);
    size_t at = 2;
    // JFIF comes first, if it's there.
    segments(out, [&](uint8_t marker, size_t start, size_t end) {
        if (marker == 0xE0 && start == 2) at = end;
    });
    return out.insert(at, metadata);
}

} // namespace

Bytes compressJPEG(Bytes const& data, SmolImageOptions const& options, Progress const& progress) {
    auto bytes = reinterpret_cast<unsigned char const*>(data.data());
    SmolJPEGInfo info{};
    if (data.size() < 4 || !smol_jpeg_info(bytes, data.size(), &info)) throw Unreadable();
    Bytes const kept = metadata(data, options.remove_metadata != 0);
    progress.report(0.05);

    size_t size = 0;
    Bytes best;
    if (Buffer optimized{smol_jpeg_optimize(bytes, data.size(), &size), std::free}) {
        best = withMetadata(optimized.get(), size, kept);
    }
    progress.report(0.3);

    if (options.lossy) {
        Buffer pixels{smol_jpeg_decode(bytes, data.size(), &info), std::free};
        progress.report(0.5);
        if (pixels) {
            int width = info.width, height = info.height;
            fit(width, height, options.max_size);
            Raster scaled;
            unsigned char const* samples = pixels.get();
            if (width != info.width || height != info.height) {
                size_t count = size_t(info.width) * size_t(info.height) * size_t(info.components);
                scaled = Raster{info.width, info.height, info.components, {samples, samples + count}};
                pixels.reset();
                scaled = downscale(scaled, width, height, false);
                samples = scaled.pixels.data();
            }
            progress.report(0.65);
            int quality = std::clamp(int(std::lround(options.quality * 100)), 1, 100);
            Buffer encoded{smol_jpeg_encode(samples, width, height, info.components, quality, &info, &size), std::free};
            if (encoded) {
                Bytes candidate = withMetadata(encoded.get(), size, kept);
                if (best.empty() || candidate.size() < best.size()) best = std::move(candidate);
            }
        }
    }
    if (best.empty()) throw Unreadable();
    return best;
}

} // namespace smol::image
