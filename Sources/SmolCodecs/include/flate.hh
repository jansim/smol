// Flate compression and PNG predictors, shared by the PDF and the image engine.
#pragma once

#include <cstddef>
#include <cstdint>
#include <string>

namespace smol {

// Binary data. std::string because that's what qpdf's stream APIs take.
using Bytes = std::string;

// zlib-format (FlateDecode, PNG's IDAT) compression with libdeflate. Level 0 picks the best level that
// is still reasonably fast for the size; lower levels are for quick size estimates.
Bytes deflate(void const* data, size_t size, int level = 0);

// Applies PNG predictors, choosing the best filter per row (FlateDecode /Predictor 15).
Bytes pngPredict(uint8_t const* data, size_t rows, size_t row_bytes, size_t bytes_per_pixel);

} // namespace smol
