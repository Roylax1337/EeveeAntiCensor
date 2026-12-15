#include "EACSync.h"
#include <assert.h>
#include <math.h>
#include <stdio.h>
#include <string.h>

enum { N = 480, Frames = 48000 * 4 };
static int16_t pcm[Frames * 2];
static float left[N], right[N];

static void fill(unsigned at) {
    for (int i = 0; i < N; ++i) {
        left[i] = pcm[2 * (at + i)] / 65536.f;
        right[i] = pcm[2 * (at + i) + 1] / 65536.f;
    }
}

int main(void) {
    unsigned seed = 12;
    for (int i = 0; i < 2 * Frames; ++i) {
        seed = 1664525u * seed + 1013904223u;
        pcm[i] = (int16_t)(seed >> 16);
    }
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
            assert(ok == (j < 125));
            if (ok) assert(fabsf(left[2] - pcm[2*(at+2)] / 65536.f) < 1e-5f);
        }
        assert(!s.hits);
        s.cursor = Frames - N + 1;
        assert(!EACReplace(&s, left, right, N));
    }
    EACSync s = {.pcm=pcm, .length=Frames, .rate=48000};
    for (int i = 0; i < 6; ++i) {
        fill(i*N);
        assert(EACReplace(&s, left, right, N) == (i >= 3));
    }
    fill(40000);
    assert(!EACReplace(&s, left, right, N));
    assert(!s.hits);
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
    puts("49 offsets, warm starts, ambiguous starts, silence and end checks passed");
}
