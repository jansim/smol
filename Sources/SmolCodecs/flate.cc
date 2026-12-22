// Flate (libdeflate) and PNG predictors.

#include "flate.hh"

#include <libdeflate.h>

#include <cstdlib>
#include <cstring>
#include <memory>
#include <mutex>
#include <new>
#include <stdexcept>
#include <vector>

namespace smol {

// Flate -------------------------------------------------------------------------------------------

namespace {
struct CompressorDeleter {
    void operator()(libdeflate_compressor* c) const { libdeflate_free_compressor(c); }
};
} // namespace

Bytes deflate(void const* data, size_t size, int level) {
    // libdeflate picks its CPU-specific checksum code on first use, racily if threads start together.
    static std::once_flag dispatched;
    std::call_once(dispatched, [] {
        char none = 0;
        libdeflate_adler32(1, &none, 0);
    });
    // Level 12 is libdeflate's best; drop a little for very large streams.
    if (level <= 0 || level > 12) level = size <= (16u << 20) ? 12 : size <= (64u << 20) ? 9 : 6;
    thread_local std::unique_ptr<libdeflate_compressor, CompressorDeleter> compressors[13];
    auto& compressor = compressors[level];
    if (!compressor) {
        compressor.reset(libdeflate_alloc_compressor(level));
        if (!compressor) throw std::bad_alloc();
    }
    Bytes out(libdeflate_zlib_compress_bound(compressor.get(), size), '\0');
    size_t written = libdeflate_zlib_compress(compressor.get(), data, size, out.data(), out.size());
    if (written == 0) throw std::runtime_error("deflate failed");
    out.resize(written);
    return out;
}

// PNG predictors ----------------------------------------------------------------------------------

Bytes pngPredict(uint8_t const* data, size_t rows, size_t row_bytes, size_t bpp) {
    Bytes out;
    out.resize(rows * (row_bytes + 1));
    std::vector<uint8_t> zero(row_bytes, 0);
    std::vector<uint8_t> candidate[5];
    for (auto& c : candidate) c.resize(row_bytes);

    for (size_t y = 0; y < rows; ++y) {
        uint8_t const* cur = data + y * row_bytes;
        uint8_t const* up = y ? data + (y - 1) * row_bytes : zero.data();
        for (size_t x = 0; x < row_bytes; ++x) {
            int a = x >= bpp ? cur[x - bpp] : 0;
            int b = up[x];
            int c = x >= bpp ? up[x - bpp] : 0;
            int p = a + b - c;
            int pa = std::abs(p - a), pb = std::abs(p - b), pc = std::abs(p - c);
            int paeth = (pa <= pb && pa <= pc) ? a : (pb <= pc ? b : c);
            candidate[0][x] = cur[x];
            candidate[1][x] = uint8_t(cur[x] - a);
            candidate[2][x] = uint8_t(cur[x] - b);
            candidate[3][x] = uint8_t(cur[x] - ((a + b) >> 1));
            candidate[4][x] = uint8_t(cur[x] - paeth);
        }
        // The usual heuristic: the filter whose output has the smallest sum of signed magnitudes.
        int best = 0;
        unsigned long long best_cost = ~0ULL;
        for (int f = 0; f < 5; ++f) {
            unsigned long long cost = 0;
            for (uint8_t v : candidate[f]) cost += unsigned(std::abs(int(int8_t(v))));
            if (cost < best_cost) {
                best_cost = cost;
                best = f;
            }
        }
        char* row = out.data() + y * (row_bytes + 1);
        row[0] = char(best);
        std::memcpy(row + 1, candidate[best].data(), row_bytes);
    }
    return out;
}

bool inflate(void const* data, size_t size, Bytes& out) {
    std::unique_ptr<libdeflate_decompressor, void (*)(libdeflate_decompressor*)> decompressor(
        libdeflate_alloc_decompressor(), libdeflate_free_decompressor);
    if (!decompressor) throw std::bad_alloc();
    size_t written = 0;
    auto status = libdeflate_zlib_decompress(decompressor.get(), data, size, out.data(), out.size(), &written);
    return status == LIBDEFLATE_SUCCESS && written == out.size();
}

} // namespace smol
