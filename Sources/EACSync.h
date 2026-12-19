#pragma once
#include <stdbool.h>
#include <stdint.h>

enum { EACStride = 64 };
// One immutable decoded track, stereo interleaved S16 at the device rate.
// Only the render thread mutates the cursor. No files or allocations there.
typedef struct {
    const int16_t *pcm;
    const uint32_t *marks; // optional, one per complete EACStride frames
    int64_t length, cursor;
    int64_t candidate; // next source position for a provisional match (hits 1–3)
    unsigned rate, sweep, hits; // four verified windows lock until the host resets the cursor
    float gain;
    bool warmStart;
    const int16_t *next;
    unsigned nextFrames, nextTrim, revision;
} EACSync;

unsigned EACLeadingSilence(const int16_t *pcm, int64_t frames, unsigned rate);
unsigned EACQuietIntro(const int16_t *pcm, int64_t frames, unsigned rate);
void EACIndex(const int16_t *pcm, int64_t frames, uint32_t *marks);
bool EACReplace(EACSync *s, float *left, float *right, unsigned frames);
