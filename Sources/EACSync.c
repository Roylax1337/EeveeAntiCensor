#include "EACSync.h"
#include <math.h>

enum { Points = 48, Band = 2048 };

// Worker only. Consider exact stereo zeros up to 100 ms as possible padding.
// The render path still requires a match with the incoming audio.
unsigned EACLeadingSilence(const int16_t *pcm, int64_t frames, unsigned rate) {
    if (!pcm || (rate != 44100 && rate != 48000)) return 0;
    for (unsigned i = 0; i < frames && i <= rate / 10; ++i)
        if (pcm[2*i] || pcm[2*i+1]) return i;
    return 0;
}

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

// A cached start can lock in one callback only if four disjoint windows
// agree on offset and level. Check both channels, not just the search points.
static bool alignedStart(const int16_t *p, const float *left, const float *right,
                         unsigned n, float gain) {
    for (unsigned part = 0; part < 4; ++part) {
        float error = 0, energy = 0;
        for (unsigned i = part * n / 4; i < (part + 1) * n / 4; ++i) {
            float l = left[i], r = right[i];
            float dl = l - p[2*i] * (gain / 32768);
            float dr = r - p[2*i+1] * (gain / 32768);
            error += dl*dl + dr*dr;
            energy += l*l + r*r;
        }
        if (!(energy > 1e-4f && error < .04f * energy)) return false;
    }
    return true;
}

// Until the player confirms the new ID, require fresh stereo evidence in
// every buffer. Never carry the current track's mute allowance into the next.
static bool boundary(EACSync *s, float *l, float *r, unsigned n) {
    unsigned tail = s->cursor < s->length ? (unsigned)(s->length - s->cursor) : 0;
    unsigned head = n - tail;
    int64_t offset = tail ? 0 : s->cursor - s->length;
    if (offset > s->nextFrames || head > s->nextFrames - offset ||
        (tail >= 64 && !alignedStart(s->pcm + 2*s->cursor, l, r, tail, s->gain))) {
        s->hits = 0;
        return false;
    }
    const int16_t *p = s->next + 2*offset;
    float gain = 0;
    if (head >= 64) {
        float xy = 0, yy = 0, variation = 0;
        for (unsigned i = 0; i < head; ++i) {
            float a = p[2*i] / 32768.f, b = p[2*i+1] / 32768.f;
            xy += a*l[tail+i] + b*r[tail+i];
            yy += a*a + b*b;
            if (i) variation += fabsf(l[tail+i]-l[tail+i-1]) + fabsf(r[tail+i]-r[tail+i-1]);
        }
        gain = yy > 1e-5f ? xy / yy : 0;
        if (!(gain > .05f && gain <= 1.f && variation > .01f &&
              alignedStart(p, l+tail, r+tail, head, gain))) {
            s->hits = 0;
            return false;
        }
    }
    // Validate before writing either side. Leave very short slices untouched.
    if (tail >= 64) {
        const int16_t *old = s->pcm + 2*s->cursor;
        for (unsigned i = 0; i < tail; ++i) {
            l[i] = old[2*i] * (s->gain / 32768);
            r[i] = old[2*i+1] * (s->gain / 32768);
        }
    }
    if (head >= 64) {
        for (unsigned i = 0; i < head; ++i) {
            l[tail+i] = p[2*i] * (gain / 32768);
            r[tail+i] = p[2*i+1] * (gain / 32768);
        }
    }
    s->cursor += n;
    return tail >= 64 || head >= 64;
}

bool EACReplace(EACSync *s, float *left, float *right, unsigned n) {
    if (!s || !s->pcm || !left || !right || n < 64 || n > 8192 ||
        (s->rate != 44100 && s->rate != 48000) || s->length < n ||
        s->cursor < 0) return false;
    if (s->cursor > s->length - n && s->hits == 4 && s->next)
        return boundary(s, left, right, n);
    if (s->cursor > s->length) return false;
    int64_t at = s->cursor;
    bool fast = s->warmStart && n >= 256 && at < s->rate / 2 && !s->hits;
    s->warmStart = false;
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
        // the work over callbacks. Reject ambiguous peaks for fast start.
        int offset = (int)(s->sweep + 1) / 2 * (s->sweep % 2 ? 1 : -1);
        s->sweep = (s->sweep + 1) % 49;
        int64_t start = at + offset * Band - Band / 2;
        if (fast && start < 0) start = 0;
        float best = 0, runner = 0;
        int64_t found = at;
        for (int64_t j = start; j < start + Band; ++j) {
            if (j < 0 || j > s->length - n) continue;
            float v = score(s, j, indices, input, energy, &gain);
            if (v > best) { runner = best; best = v; found = j; }
            else if (v > runner) runner = v;
        }
        if (best < .91f) return false;
        fast = fast && best > .98f && best - runner > .003f;
        at = found;
    }
    if (at > s->length - n) { s->hits = 0; return false; }
    float confidence = score(s, at, indices, input, energy, &gain);
    if (confidence >= .91f && gain > .05f && gain < 4.f) {
        fast = fast && gain <= 1 && alignedStart(s->pcm + 2 * at, left, right, n, gain);
        s->cursor = at + n;
        s->weak = 0;
        s->sweep = 0;
        gain = fminf(1, gain);
        s->gain = s->hits ? .95f * s->gain + .05f * gain : gain;
        if (fast) s->hits = 4;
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
