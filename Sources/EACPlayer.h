#pragma once
#include <math.h>
#include <stdbool.h>

// Distances are in screen points. A hidden or offscreen cover has no
// finite distance. Prefer the incumbent during a slow drag across center.
static inline bool EACPreferCover(double distance, double best, bool incumbent) {
    return isfinite(distance) && distance + (incumbent ? 8.0 : 0.0) < best;
}
