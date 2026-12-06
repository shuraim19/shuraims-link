#include <stdint.h>
#include <stddef.h>
#include <string.h>
#include <dlfcn.h>
#include <zlib.h>

/*
 * Zero-copy C tile scanner, Solid/LZ4/BGRx->RGB encoder & dirty-frame updater for LINK v0.5.0.
 * Compiled automatically to liblinktile.so with: gcc -O3 -shared -fPIC link_tile.c -lz -ldl
 */

typedef int (*lz4_compress_fast_fn)(const char *src, char *dst, int srcSize, int dstCapacity, int acceleration);
typedef int (*lz4_compress_bound_fn)(int inputSize);

static lz4_compress_fast_fn g_lz4_fast = NULL;
static lz4_compress_bound_fn g_lz4_bound = NULL;
static int g_lz4_probed = 0;

static void probe_lz4(void) {
    if (g_lz4_probed) return;
    g_lz4_probed = 1;
    void *h = dlopen("liblz4.so.1", RTLD_LAZY);
    if (!h) h = dlopen("liblz4.so", RTLD_LAZY);
    if (h) {
        g_lz4_fast = (lz4_compress_fast_fn)dlsym(h, "LZ4_compress_fast");
        g_lz4_bound = (lz4_compress_bound_fn)dlsym(h, "LZ4_compressBound");
    }
}

int lz4_available(void) {
    probe_lz4();
    return (g_lz4_fast != NULL && g_lz4_bound != NULL) ? 1 : 0;
}

int diff_bgrx_tiles(
    const uint8_t *prev,
    const uint8_t *cur,
    int width,
    int height,
    int tile_size,
    uint16_t *out_indices,
    uint8_t *out_complexity,
    int max_out
) {
    if (!cur || width <= 0 || height <= 0 || tile_size <= 0 || !out_indices || !out_complexity) {
        return -1;
    }
    int cols = (width + tile_size - 1) / tile_size;
    int rows = (height + tile_size - 1) / tile_size;
    int stride = width * 4;
    int count = 0;

    for (int ty = 0; ty < rows; ty++) {
        int y0 = ty * tile_size;
        int y1 = y0 + tile_size;
        if (y1 > height) y1 = height;
        for (int tx = 0; tx < cols; tx++) {
            int x0 = tx * tile_size;
            int x1 = x0 + tile_size;
            if (x1 > width) x1 = width;
            int tw = x1 - x0;
            size_t tw_bytes = (size_t)tw * 4;

            int dirty = (prev == NULL) ? 1 : 0;
            if (!dirty) {
                /* 64-bit word scan checks 2 pixels/step cleanly */
                if ((tw & 1) == 0 && (((uintptr_t)prev | (uintptr_t)cur) & 7u) == 0 && (x0 & 1) == 0) {
                    int n64 = tw >> 1;
                    for (int y = y0; y < y1; y++) {
                        size_t off = (size_t)y * (size_t)stride + (size_t)x0 * 4;
                        const uint64_t *p64 = (const uint64_t *)(prev + off);
                        const uint64_t *c64 = (const uint64_t *)(cur + off);
                        for (int k = 0; k < n64; k++) {
                            if (p64[k] != c64[k]) {
                                dirty = 1;
                                break;
                            }
                        }
                        if (dirty) break;
                    }
                } else {
                    for (int y = y0; y < y1; y++) {
                        size_t off = (size_t)y * (size_t)stride + (size_t)x0 * 4;
                        if (memcmp(prev + off, cur + off, tw_bytes) != 0) {
                            dirty = 1;
                            break;
                        }
                    }
                }
            }

            if (dirty) {
                if (count < max_out) {
                    const uint32_t first_rgb = (*(const uint32_t *)(cur + (size_t)y0 * (size_t)stride + (size_t)x0 * 4)) & 0x00FFFFFFu;
                    int is_solid = 1;
                    uint64_t seen = 0;

                    for (int y = y0; y < y1; y++) {
                        const uint32_t *rowp = (const uint32_t *)(cur + (size_t)y * (size_t)stride + (size_t)x0 * 4);
                        if (is_solid) {
                            for (int x = 0; x < tw; x++) {
                                if ((rowp[x] & 0x00FFFFFFu) != first_rgb) {
                                    is_solid = 0;
                                    break;
                                }
                            }
                        }
                        if ((y - y0) % 6 == 0) {
                            for (int x = 0; x < tw; x += 4) {
                                uint32_t px = rowp[x] & 0x00F8F8F8u;
                                uint32_t h = ((px >> 19) * 33u ^ (px >> 11) * 7u ^ (px >> 3)) & 63u;
                                seen |= (1ULL << h);
                            }
                        }
                    }
                    uint8_t cpop = (uint8_t)__builtin_popcountll(seen);
                    out_indices[count] = (uint16_t)(ty * cols + tx);
                    out_complexity[count] = is_solid ? 0 : (cpop > 0 ? cpop : 1);
                }
                count++;
            }
        }
    }
    return count;
}

int compress_tile_lz4(
    const uint8_t *cur,
    int full_width,
    int tile_x,
    int tile_y,
    int tile_w,
    int tile_h,
    uint8_t *scratch_raw,
    uint8_t *out_lz4,
    int out_lz4_cap
) {
    probe_lz4();
    if (!g_lz4_fast || !cur || !scratch_raw || !out_lz4 || tile_w <= 0 || tile_h <= 0 || out_lz4_cap <= 0) {
        return -1;
    }
    size_t row_bytes = (size_t)tile_w * 4;
    size_t full_stride = (size_t)full_width * 4;
    for (int y = 0; y < tile_h; y++) {
        const uint8_t *src = cur + (size_t)(tile_y + y) * full_stride + (size_t)tile_x * 4;
        memcpy(scratch_raw + (size_t)y * row_bytes, src, row_bytes);
    }
    int raw_len = (int)(row_bytes * (size_t)tile_h);
    int rc = g_lz4_fast((const char *)scratch_raw, (char *)out_lz4, raw_len, out_lz4_cap, 1);
    return (rc > 0) ? rc : -1;
}

int compress_tile_zlib(
    const uint8_t *cur,
    int full_width,
    int tile_x,
    int tile_y,
    int tile_w,
    int tile_h,
    uint8_t *scratch_raw,
    uint8_t *out_zlib,
    int out_zlib_cap
) {
    if (!cur || !scratch_raw || !out_zlib || tile_w <= 0 || tile_h <= 0 || out_zlib_cap <= 0) {
        return -1;
    }
    size_t row_bytes = (size_t)tile_w * 4;
    size_t full_stride = (size_t)full_width * 4;
    for (int y = 0; y < tile_h; y++) {
        const uint8_t *src = cur + (size_t)(tile_y + y) * full_stride + (size_t)tile_x * 4;
        memcpy(scratch_raw + (size_t)y * row_bytes, src, row_bytes);
    }
    uLong raw_len = (uLong)(row_bytes * (size_t)tile_h);
    uLong dest_len = (uLong)out_zlib_cap;
    int rc = compress2((Bytef *)out_zlib, &dest_len, (const Bytef *)scratch_raw, raw_len, 1);
    if (rc != Z_OK) {
        return -1;
    }
    return (int)dest_len;
}

int extract_tile_bgrx(
    const uint8_t *cur,
    int full_width,
    int tile_x,
    int tile_y,
    int tile_w,
    int tile_h,
    uint8_t *out_raw
) {
    if (!cur || !out_raw || tile_w <= 0 || tile_h <= 0) {
        return -1;
    }
    size_t row_bytes = (size_t)tile_w * 4;
    size_t full_stride = (size_t)full_width * 4;
    for (int y = 0; y < tile_h; y++) {
        const uint8_t *src = cur + (size_t)(tile_y + y) * full_stride + (size_t)tile_x * 4;
        memcpy(out_raw + (size_t)y * row_bytes, src, row_bytes);
    }
    return (int)(row_bytes * (size_t)tile_h);
}

int extract_tile_rgb(
    const uint8_t *cur,
    int full_width,
    int tile_x,
    int tile_y,
    int tile_w,
    int tile_h,
    uint8_t *out_rgb
) {
    if (!cur || !out_rgb || tile_w <= 0 || tile_h <= 0) {
        return -1;
    }
    size_t full_stride = (size_t)full_width * 4;
    uint8_t *dst = out_rgb;
    for (int y = 0; y < tile_h; y++) {
        const uint8_t *src = cur + (size_t)(tile_y + y) * full_stride + (size_t)tile_x * 4;
        for (int x = 0; x < tile_w; x++) {
            dst[0] = src[2];
            dst[1] = src[1];
            dst[2] = src[0];
            dst += 3;
            src += 4;
        }
    }
    return tile_w * tile_h * 3;
}

int copy_bgrx_frame_dirty(
    uint8_t *prev_rw,
    const uint8_t *cur,
    int full_width,
    int full_height,
    int tile_size,
    const uint16_t *indices,
    int count
) {
    if (!prev_rw || !cur || full_width <= 0 || full_height <= 0) {
        return -1;
    }
    if (!indices || count < 0) {
        memcpy(prev_rw, cur, (size_t)full_width * (size_t)full_height * 4);
        return 0;
    }
    int cols = (full_width + tile_size - 1) / tile_size;
    size_t stride = (size_t)full_width * 4;
    for (int i = 0; i < count; i++) {
        uint16_t idx = indices[i];
        int ty = idx / cols;
        int tx = idx % cols;
        int x0 = tx * tile_size;
        int y0 = ty * tile_size;
        int tw = full_width - x0;
        int th = full_height - y0;
        if (tw > tile_size) tw = tile_size;
        if (th > tile_size) th = tile_size;
        size_t row_bytes = (size_t)tw * 4;
        for (int y = 0; y < th; y++) {
            size_t off = (size_t)(y0 + y) * stride + (size_t)x0 * 4;
            memcpy(prev_rw + off, cur + off, row_bytes);
        }
    }
    return count;
}
