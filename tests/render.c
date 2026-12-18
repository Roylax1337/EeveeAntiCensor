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
static atomic_bool ready, spotifyOnly;
static atomic_flag busy = ATOMIC_FLAG_INIT;
static atomic_uint generation;
static atomic_uint queueRevision;
static atomic_uint outputRevision, installedOutput;
static atomic_bool interrupted;
static unsigned installed;
static EACSync cursor;
static atomic_uint_fast64_t renderStamp;
#define clock_gettime_nsec_np(clock) UINT64_C(1000000)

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
        if (step >= 4 && step <= 104) {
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

static void transition(unsigned rate, unsigned cut, bool stale, bool wrong, unsigned pad, bool noisy) {
    float l[N], r[N], *lanes[] = {l, r};
    const int16_t *next = pcm + 20*N;
    int16_t file[2*(4801+2*N)] = {0};
    memcpy(file + 2*pad, next, 4*N*sizeof(*file));
    if (noisy) {
        for (unsigned i = 0; i < 2 * pad; ++i) file[i] = i%2 ? -7 : 6;
    }
    unsigned trim = EACQuietIntro(file, pad + 2*N, rate);
    unsigned skip = EACLeadingSilence(file, pad + 2*N, rate);
    assert(skip == (!noisy && pad <= rate/10 ? pad : 0));
    assert(trim == (pad <= rate/10 ? pad : 0));
    ready = true;
    installed = ++generation;
    cursor = (EACSync){.pcm=pcm, .length=N+cut, .cursor=N, .rate=rate,
                       .hits=4, .gain=.5f, .next=file + 2*skip, .nextFrames=2*N+pad-skip, .nextTrim=trim-skip,
                       .revision=++queueRevision};
    if (stale) ++queueRevision;
    for (unsigned i = 0; i < N; ++i) {
        const int16_t *p = i < cut ? pcm + 2*(N+i) : next + 2*(i-cut);
        float level = i < cut ? .5f : wrong ? -.75f : .75f;
        l[i] = p[0] * (level / 32768);
        r[i] = p[1] * (level / 32768);
    }
    l[0] += .001f;
    r[N-1] -= .001f;
    float first = l[0], last = r[N-1];
    bool ok = EACRender(lanes, 2, N, rate);
    assert(renderStamp == (UINT64_C(1000000) | ok));
    if (wrong || stale || pad > rate/10) {
        assert(!ok && first == l[0] && last == r[N-1]);
        return;
    }
    assert(ok && cursor.cursor == 2*N);
    assert(cut && cut < 64 ? first == l[0] : fabsf(first - l[0]) > .0005f);
    assert(N-cut < 64 ? last == r[N-1] : fabsf(last - r[N-1]) > .0005f);
    for (unsigned i = 0; i < N; ++i) {
        l[i] = next[2*(N-cut+i)] / 65536.f;
        r[i] = next[2*(N-cut+i)+1] / 65536.f;
    }
    assert(EACRender(lanes, 2, N, rate));
    assert(!EACRender(lanes, 2, N, rate)); // preview exhausted
}

static void routeAndQueue(void) {
    float left[N], right[N], *lanes[] = {left, right};
    for (int i = 0; i < N; ++i) {
        left[i] = pcm[2*i] / 65536.f;
        right[i] = pcm[2*i+1] / 65536.f;
    }
    ready = true;
    installed = ++generation;
    cursor = (EACSync){.pcm=pcm, .length=N*4, .rate=48000, .hits=4, .gain=.5f,
                       .next=pcm+8*N, .nextFrames=N, .revision=++queueRevision};
    ++outputRevision;
    ++queueRevision;
    assert(!EACReady() && !EACRender(lanes, 2, N, 48000));
    installedOutput = outputRevision;
    spotifyOnly = true;
    assert(!EACReady() && !EACRender(lanes, 2, N, 48000) && cursor.cursor == 0);
    spotifyOnly = false;
    interrupted = true;
    assert(!EACReady() && !EACRender(lanes, 2, N, 48000));
    interrupted = false;
    assert(!EACRender(lanes, 2, N, 44100));
    assert(!(renderStamp & 1));
    assert(!cursor.next && !cursor.cursor);
    ++generation;
    assert(!EACRender(lanes, 2, N, 48000));
    installed = generation;
    cursor.rate = 44100;
    assert(EACRender(lanes, 2, N, 44100) && cursor.cursor == N);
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
    for (unsigned rate = 44100; rate <= 48000; rate += 3900) {
        for (unsigned cut = 0; cut < N; ++cut) transition(rate, cut, false, false, 0, false);
        transition(rate, 240, true, false, 0, false);
        transition(rate, 240, false, true, 0, false);
        transition(rate, 240, false, false, 1, false);
        transition(rate, 240, false, false, 1152, false);
        transition(rate, 240, false, false, rate/10, false);
        transition(rate, 240, false, false, rate/10+1, false);
        transition(rate, 240, false, true, 1152, false);
        transition(rate, 240, false, false, 1152, true);
        transition(rate, N-12, false, false, rate/10, true);
        transition(rate, 240, false, true, 1152, true);
        transition(rate, 240, false, false, rate/10+1, true);
        int16_t quiet[] = {0, 0, 0, 1, 0, 0};
        assert(EACLeadingSilence(quiet, 3, rate) == 1);
        assert(EACLeadingSilence(quiet, 1, rate) == 0);
    }
    routeAndQueue();
    puts("12 PCM layouts/rates, 1200 muted buffers, 960 cuts, route, interruption and queue checks passed");
}
