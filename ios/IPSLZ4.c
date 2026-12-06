#include "IPSLZ4.h"
#include <string.h>

int IPS_LZ4_decompress_safe(const uint8_t *src, uint8_t *dst, int srcSize, int dstCapacity) {
    if (!src || !dst || srcSize <= 0 || dstCapacity <= 0) {
        return -1;
    }

    const uint8_t *ip = src;
    const uint8_t *const iend = src + srcSize;
    uint8_t *op = dst;
    uint8_t *const oend = dst + dstCapacity;

    for (;;) {
        if (ip >= iend) return -1;
        unsigned token = *ip++;

        /* 1. Literal copy */
        size_t litLen = token >> 4;
        if (litLen == 15) {
            unsigned s;
            do {
                if (ip >= iend) return -1;
                s = *ip++;
                litLen += s;
            } while (s == 255);
        }

        if ((size_t)(iend - ip) < litLen || (size_t)(oend - op) < litLen) {
            return -1;
        }
        if (litLen > 0) {
            memcpy(op, ip, litLen);
            ip += litLen;
            op += litLen;
        }

        if (ip == iend) {
            /* Standard LZ4 end-of-block always occurs cleanly after trailing literals */
            return (int)(op - dst);
        }

        /* 2. Match offset (16-bit little-endian) */
        if ((size_t)(iend - ip) < 2) return -1;
        size_t offset = (size_t)ip[0] | ((size_t)ip[1] << 8);
        ip += 2;
        if (offset == 0 || offset > (size_t)(op - dst)) {
            return -1;
        }

        /* 3. Match length */
        size_t matchLen = (size_t)(token & 0x0F) + 4;
        if ((token & 0x0F) == 15) {
            unsigned s;
            do {
                if (ip >= iend) return -1;
                s = *ip++;
                matchLen += s;
            } while (s == 255);
        }

        if ((size_t)(oend - op) < matchLen) {
            return -1;
        }

        const uint8_t *match = op - offset;
        if (offset == 1) {
            memset(op, *match, matchLen);
            op += matchLen;
        } else if (offset >= matchLen) {
            memcpy(op, match, matchLen);
            op += matchLen;
        } else {
            /* Overlapping match copy byte-by-byte */
            while (matchLen--) {
                *op++ = *match++;
            }
        }
    }
}
