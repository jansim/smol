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
