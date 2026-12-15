// Minimal host for the staged processInPlace and the real EACRender.
// Everything outside the tested path (pitch and EQ) stays disabled.
#include "EACSync.h"
#include <assert.h>
#include <math.h>
#include <stdatomic.h>
#include <stdio.h>
#include <string.h>

typedef bool BOOL;
typedef unsigned UInt32, AudioUnitRenderActionFlags;
typedef struct { atomic_uint flags, bytes, channels; double rate; } Format;
typedef struct { Format hardware; } Output;
typedef struct { UInt32 mNumberChannels, mDataByteSize; void *mData; } Buffer;
typedef struct { UInt32 mNumberBuffers; Buffer mBuffers[2]; } AudioBufferList;
typedef void EeveeTimePitch;
enum {
    kAudioFormatFlagIsFloat = 1, kAudioFormatFlagIsNonInterleaved = 32,
    kLinearPCMFormatFlagsSampleFractionMask = 0x1F80,
    kLinearPCMFormatFlagsSampleFractionShift = 7,
    kAudioUnitRenderAction_OutputIsSilence = 16, kAudioUnitRenderAction_PostRenderError = 256,
    kEeveeTimePitchMaxFrames = 4096, kEeveeTimePitchMaxChannels = 2,
    N = 480
};
#define EqualizerCountRefused() ((void)0)
#define EqualizerRun(...) ((void)0, false)
#define EeveeTimePitchChannels(unit) 2
#define EeveeTimePitchProcess(...) false
#define rateOf(hardware) ((hardware)->rate)

static atomic_bool sg_engaged;
static atomic_bool ready;
static atomic_flag busy = ATOMIC_FLAG_INIT;
static atomic_uint generation;
static unsigned installed;
static EACSync cursor;

#include "render.inc"

static int16_t pcm[N * 240];
static union { float f[2*N]; int32_t i[2*N]; int16_t s[2*N]; } storage[2];

static void check(unsigned bytes, bool floating, bool split, unsigned rate) {
    Output out = {{(floating ? 1u : 0u) | (split ? 32u : 0u), bytes, 2, rate}};
    AudioBufferList data = {.mNumberBuffers = split ? 2u : 1u};
    for (unsigned b = 0; b < data.mNumberBuffers; ++b) {
        data.mBuffers[b] = (Buffer){split ? 1u : 2u, bytes*N*(split ? 1u : 2u), &storage[b]};
    }
    cursor = (EACSync){.pcm = pcm, .length = N*120, .rate = rate};
    ready = true;
    installed = ++generation;
    for (int step = 0; step < 110; ++step) {
        unsigned flags = 0;
        memset(storage, 0, sizeof storage);
        if (step < 4 || step == 104) {
            for (int i = 0; i < N*2; ++i) {
                int pos = (step == 104 ? 0 : step)*N*2 + i;
                writeSample(&storage[split ? i%2 : 0], split ? i/2 : i,
                            pcm[pos]/32768.f, bytes, floating, 0);
            }
        }
        if (step == 105) flags = kAudioUnitRenderAction_OutputIsSilence;
        if (step == 106) flags = kAudioUnitRenderAction_PostRenderError;
        if (step == 107) ++generation;
        if (step == 108) ready = false;
        if (step == 109) data.mBuffers[0].mDataByteSize = 1;
        unsigned char before[sizeof storage];
        memcpy(before, storage, sizeof storage);
        int64_t previous = cursor.cursor;
        processInPlace(&out, NULL, &flags, N, &data);
        if (step >= 4 && step < 104) {
            for (int i = 0; i < N*2; ++i) {
                float actual = readSample(&storage[split ? i%2 : 0], split ? i/2 : i,
                                          bytes, floating, 0);
                assert(fabsf(actual - pcm[step*N*2+i]/32768.f) < 1e-5f);
            }
        } else {
            assert(!memcmp(before, storage, sizeof storage));
            if (step >= 105) assert(previous == cursor.cursor);
        }
    }
}

int main(void) {
    uint32_t seed = 37;
    for (unsigned i = 0; i < sizeof pcm / sizeof *pcm; ++i) {
        seed = 1664525u * seed + 1013904223u;
        pcm[i] = (int16_t)(seed >> 16);
    }
    for (int i = 0; i < 4; ++i) {
        unsigned rate = i < 2 ? 44100 : 48000;
        check(2, false, i%2, rate);
        check(4, false, i%2, rate);
        check(4, true, i%2, rate);
    }
    puts("12 PCM layouts/rates passed, including 1200 muted buffers");
}
