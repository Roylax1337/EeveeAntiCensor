#include "EACSync.h"
#include <assert.h>
#include <math.h>
#include <stdio.h>
#include <string.h>

enum { N = 480, Frames = 48000 * 20 };
static int16_t pcm[Frames * 2];
static uint32_t marks[Frames / EACStride];
static float left[N], right[N];

static void fill(unsigned at) {
    for (int i = 0; i < N; ++i) {
        left[i] = pcm[2 * (at + i)] / 65536.f;
        right[i] = pcm[2 * (at + i) + 1] / 65536.f;
    }
}

static void checkSeeks(void) {
    EACIndex(pcm, Frames, marks);
    for (unsigned rate = 44100; rate <= 48000; rate += 3900) {
        for (int direction = -1; direction <= 1; direction += 2) {
            for (int k = 0; k < EACStride; ++k) {
                int at = Frames/2 + k;
                int shift = direction * (int)rate * (k % 2 ? 5 : 8);
                EACSync state = {.pcm=pcm, .marks=marks, .length=Frames,
                                 .cursor=at+shift, .rate=rate};
                unsigned n = k % 3 ? N : 128;
                // Gain change, small noise and a clock offset in either direction.
                for (int j = 0; j < 10 && state.hits < 4; ++j) {
                    fill(at);
                    left[7] += .001f;
                    bool ok = EACReplace(&state, left, right, n);
                    at += n;
                    if (ok) assert(state.cursor == at && j >= 3);
                    else assert(state.hits < 4);
                }
                assert(state.hits == 4 && state.cursor == at);
            }
        }
    }
    // Two equally convincing excerpts must not start a distant replacement.
    int from = 5*48000, duplicate = 15*48000;
    memcpy(pcm+2*duplicate, pcm+2*from, 2*N*sizeof(*pcm));
    EACIndex(pcm, Frames, marks);
    EACSync state = {.pcm=pcm, .marks=marks, .length=Frames, .cursor=10*48000, .rate=48000};
    fill(from);
    assert(!EACReplace(&state, left, right, N) && !state.hits);
}

int main(void) {
    unsigned seed = 12;
    for (int i = 0; i < 2 * Frames; ++i) {
        seed = 1664525u * seed + 1013904223u;
        pcm[i] = (int16_t)(seed >> 16);
    }
    checkSeeks();
    for (int delay = -24000; delay <= 24000; delay += 1000) {
        EACSync s = {.pcm=pcm, .length=Frames, .cursor=25000+delay+(delay%2000 != 0), .rate=48000};
        int at = 25000;
        for (int j = 0; j < 52; ++j, at += N) {
            fill(at);
            bool ok = EACReplace(&s, left, right, N);
            if (j >= 51) assert(ok);
            if (ok) assert(s.cursor == at + N);
        }
        for (int j = 0; j < 126; ++j, at += N) {
            memset(left, 0, sizeof left);
            memset(right, 0, sizeof right);
            bool ok = EACReplace(&s, left, right, N);
            assert(ok);
            if (ok) assert(fabsf(left[2] - pcm[2*(at+2)] / 65536.f) < 1e-5f);
        }
        assert(s.hits == 4);
        s.cursor = Frames - N + 1;
        assert(!EACReplace(&s, left, right, N));
    }
    EACSync s = {.pcm=pcm, .length=Frames, .rate=48000};
    for (int i = 0; i < 6; ++i) {
        fill(i*N);
        assert(EACReplace(&s, left, right, N) == (i >= 3));
    }
    // Force 3 seconds of a completely different edit across 0:12–0:13.
    // The output cursor and locked level should be unaffected.
    for (int i = 6; i < 1500; ++i) {
        if (i < 1100) fill(i*N);
        else if (i < 1400) fill(40000);
        else fill(i*N);
        if (i >= 700 && i < 1100) {
            for (int j = 0; j < N; ++j) { left[j] *= .2f; right[j] *= .2f; }
        }
        assert(EACReplace(&s, left, right, N));
        assert(s.cursor == (i+1)*N && fabsf(s.gain-.5f) < 1e-5f);
        assert(fabsf(left[2]-pcm[2*(i*N+2)]/65536.f) < 1e-5f);
        assert(fabsf(right[2]-pcm[2*(i*N+2)+1]/65536.f) < 1e-5f);
    }
    // A player seek installs fresh state. Do not copy until re-confirmed.
    s = (EACSync){.pcm=pcm, .length=Frames, .rate=48000, .cursor=40000};
    for (int i = 0; i < 4; ++i) {
        fill(40000+i*N);
        assert(EACReplace(&s, left, right, N) == (i == 3));
    }
    assert(!EACReplace(&s, NULL, right, N));
    for (unsigned rate = 44100; rate <= 48000; rate += 3900) {
        EACSync warm = {.pcm=pcm, .length=Frames, .rate=rate, .warmStart=true};
        for (int offset = 0; offset <= 1500; offset += 375) {
            s = warm;
            fill(offset);
            left[3] += .001f;
            assert(EACReplace(&s, left, right, N));
            assert(s.cursor == offset + N && s.hits == 4);
            assert(fabsf(left[3] - pcm[2*(offset+3)] / 65536.f) < 1e-5f);
        }
        s = warm;
        fill(0);
        for (int i = 0; i < N/4; ++i) right[i] = -right[i];
        assert(!EACReplace(&s, left, right, N));
        s = warm;
        memset(left, 0, sizeof left);
        memset(right, 0, sizeof right);
        assert(!EACReplace(&s, left, right, N));
        s = warm;
        fill(0);
        assert(!EACReplace(&s, left, right, 128));
    }
    memcpy(pcm + 2*N, pcm, 2*N*sizeof(*pcm));
    s = (EACSync){.pcm=pcm, .length=Frames, .rate=48000, .warmStart=true};
    fill(0);
    assert(!EACReplace(&s, left, right, N));
    puts("256 seek cases, 49 local offsets, warm starts, ambiguity, silence and end checks passed");
}
