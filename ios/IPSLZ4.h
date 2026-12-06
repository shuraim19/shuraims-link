#ifndef IPS_LZ4_H
#define IPS_LZ4_H

#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

/**
 * Standard bounds-checked LZ4 block decompressor for ARMv7 NEON / iOS 6+.
 * Compatible with liblz4 LZ4_compress_default / LZ4_compress_fast output.
 * Returns decompressed byte count on success, or negative on malformed input.
 */
int IPS_LZ4_decompress_safe(const uint8_t *src, uint8_t *dst, int srcSize, int dstCapacity);

#ifdef __cplusplus
}
#endif

#endif
