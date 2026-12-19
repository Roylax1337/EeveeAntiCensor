#include "EACPlayer.h"
#include <assert.h>
#include <stdio.h>

// Model the incoming and outgoing covers of a 320 pt carousel. A single
// button must not bounce between adjacent cells as the swipe settles.
static int choose(int current, double left, double right) {
    double active = current ? right : left, other = current ? left : right;
    return EACPreferCover(other, active, true) ? 1 - current : current;
}

int main(void) {
    assert(!EACPreferCover(INFINITY, INFINITY, false));
    assert(!EACPreferCover(NAN, 1, true));
    assert(EACPreferCover(32, INFINITY, false));
    assert(EACPreferCover(31, 32, false));
    assert(!EACPreferCover(32, 32, false));

    for (int initial = 0; initial <= 1; ++initial) {
        int current = initial;
        for (int frame = 0; frame < 1000; ++frame) {
            double left = 157 + frame % 7;
            current = choose(current, left, 320 - left);
            assert(current == initial);
        }
    }
    int current = 0, switches = 0;
    for (int x = 0; x <= 320; ++x) {
        int next = choose(current, x, 320 - x);
        switches += next != current;
        current = next;
    }
    assert(current == 1 && switches == 1);
    assert(choose(current, 30, INFINITY) == 0);
    puts("Cover selection passed: hidden neighbors, midpoint jitter and swipe");
}
