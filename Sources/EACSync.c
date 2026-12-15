#include "EACSync.h"
#include <math.h>

enum { Points = 48, Band = 2048 };

static float score(const EACSync *s, int64_t at, const unsigned *indices,
                   const float *input, float energy, float *gain) {
    float xy = 0, yy = 0;
    const int16_t *p = s->pcm + 2 * at;
    for (unsigned i = 0; i < Points; ++i) {
        float y = p[indices[i]] * (1.f / 32768);
        xy += input[i] * y;
        yy += y * y;
    }
    if (xy <= 0 || yy < 1e-6f || energy < 1e-6f) return 0;
    *gain = xy / yy;
    return xy / sqrtf(yy * energy);
}

bool EACReplace(EACSync *s, float *left, float *right, unsigned n) {
    if (!s || !s->pcm || !left || !right || n < 64 || n > 8192 ||
        (s->rate != 44100 && s->rate != 48000) || s->length < n ||
        s->cursor < 0 || s->cursor > s->length) return false;
    int64_t at = s->cursor;
    s->cursor += n;
    float input[Points], energy = 0, gain = 0;
    unsigned indices[Points];
    for (unsigned i = 0; i < Points; ++i) {
        unsigned frame = i * (n - 1) / (Points - 1);
        indices[i] = 2 * frame + i % 2;
        float x = i % 2 ? right[frame] : left[frame];
        input[i] = x;
        energy += x * x;
    }
    if (!isfinite(energy)) {
        s->hits = 0;
        return false;
    }
    if (!s->hits) {
        if (energy < 1e-5f) return false;
        // Search alternating bands around the advancing player clock, spreading
        // the work over callbacks. Always validate on subsequent fresh buffers.
        int offset = (int)(s->sweep + 1) / 2 * (s->sweep % 2 ? 1 : -1);
        s->sweep = (s->sweep + 1) % 49;
        int64_t start = at + offset * Band - Band / 2;
        float best = 0;
        int64_t found = at;
        for (int64_t j = start; j < start + Band; j += 2) {
            if (j < 0 || j > s->length - n) continue;
            float v = score(s, j, indices, input, energy, &gain);
            if (v > best) { best = v; found = j; }
        }
        if (best < .78f) return false;
        at = found;
        for (int d = -1; d <= 1; d += 2) {
            int64_t j = found + d;
            if (j < 0 || j > s->length - n) continue;
            float v = score(s, j, indices, input, energy, &gain);
            if (v > best) { best = v; at = j; }
        }
    }
    if (at > s->length - n) { s->hits = 0; return false; }
    float confidence = score(s, at, indices, input, energy, &gain);
    if (confidence >= .91f && gain > .05f && gain < 4.f) {
        s->cursor = at + n;
        s->weak = 0;
        s->sweep = 0;
        gain = fminf(1, gain);
        s->gain = s->hits ? .95f * s->gain + .05f * gain : gain;
        if (s->hits < 4) ++s->hits;
        if (s->hits < 4) return false;
    } else {
        // Only bridge a short edit after lock. Hardware silence is separately
        // excluded by the host. A different loud signal cancels immediately.
        s->weak += n;
        if (s->hits < 4 || s->weak > s->rate * 5 / 4 ||
            (energy > 1e-5f && confidence < .22f)) {
            s->hits = 0;
            return false;
        }
    }
    const int16_t *p = s->pcm + 2 * at;
    float scale = s->gain / 32768;
    for (unsigned i = 0; i < n; ++i) {
        left[i] = p[2 * i] * scale;
        right[i] = p[2 * i + 1] * scale;
    }
    return true;
}
