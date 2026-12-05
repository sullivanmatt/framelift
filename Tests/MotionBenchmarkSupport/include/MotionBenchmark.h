// SPDX-License-Identifier: AGPL-3.0-only
#pragma once
#include <stdint.h>
#ifdef __cplusplus
extern "C" {
#endif
typedef struct {
    int32_t columns, rows, blockSize, sceneCut;
    const float *forward, *backward;
    double pyramidMs, estimateMs;
} FMotionResult;
void *fmotion_create(void);
void fmotion_destroy(void *state);
FMotionResult fmotion_estimate(void *state, const uint8_t *a, const uint8_t *b, int32_t width, int32_t height, int32_t fast);
typedef struct { double psnr, ssim, worstTileMAE; } FMotionQuality;
FMotionQuality fmotion_quality(const uint8_t *actual, const uint8_t *expected, int32_t width, int32_t height);
int fmotion_reference(void *state, const uint8_t *a, const uint8_t *b, uint8_t *out, int32_t width, int32_t height);
#ifdef __cplusplus
}
#endif
