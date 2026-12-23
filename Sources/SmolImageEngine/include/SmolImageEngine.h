#ifndef SMOL_IMAGE_ENGINE_H
#define SMOL_IMAGE_ENGINE_H

/*
 * Makes JPEG and PNG files smaller: losslessly, or with fewer pixels, colors or details. Plain C so
 * Swift can call it directly. Other formats go through ImageIO (see Sources/SmolImage).
 */

#include <stddef.h>

#ifdef __cplusplus
extern "C" {
#endif

typedef struct SmolImageOptions {
    /* Allow changes to the pixels. Without it, they stay exactly the same. */
    int lossy;
    /* 0 (smallest) ... 1 (best). Used with lossy. */
    double quality;
    /* Scale down so that the longer side is at most this many pixels; 0 keeps the size. With lossy. */
    int max_size;
    /* Remove EXIF, XMP, comments and the like. What decides how the image looks (its color profile and
       orientation) is always kept. */
    int remove_metadata;
} SmolImageOptions;

typedef enum SmolImageStatus {
    SMOL_IMAGE_OK = 0,
    SMOL_IMAGE_UNREADABLE,
    /* Rewriting it would lose something, such as an animation. */
    SMOL_IMAGE_UNSUPPORTED,
    SMOL_IMAGE_FAILED,
    SMOL_IMAGE_CANCELLED,
} SmolImageStatus;

/* Reports the fraction done (0 ... 1), between steps. Return non-zero to cancel. */
typedef int (*SmolImageProgress)(void* context, double fraction);

/* The result is malloc'ed; free() it. It may be larger than the input. */
SmolImageStatus smol_image_jpeg(
    const unsigned char* data, size_t size, const SmolImageOptions* options,
    SmolImageProgress progress, void* context, unsigned char** out, size_t* out_size);

SmolImageStatus smol_image_png(
    const unsigned char* data, size_t size, const SmolImageOptions* options,
    SmolImageProgress progress, void* context, unsigned char** out, size_t* out_size);

#ifdef __cplusplus
}
#endif

#endif
