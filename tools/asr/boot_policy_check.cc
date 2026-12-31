// g++ -std=c++17 tools/asr/boot_policy_check.cc -o boot_policy_check
#include "boot_policy.h"
#include <cassert>
#include <cstdio>

using namespace jh_boot;

int main() {
    static_assert(classify(0) == Unknown);
    static_assert(classify(3) == Interrupted && classify(10) == Interrupted);
    static_assert(classify(4) == Crashed && classify(5) == Crashed && classify(6) == Crashed);
    static_assert(available_slots(2, 2) == 1 && available_slots(1, 2) == 1);
    static_assert(available_slots(3, 2) == 2 && available_slots(4, 2) == 3);
    static_assert(available_slots(5, 2) == 4);

    Policy p;
    assert(p.valid() && p.limit(4) == 4 && p.limit(2) == 2 && p.limit(1) == 0);
    for (int next = StandardWSI; next <= GLES; ++next) {
        p.stage = Driver;
        p.recover(Crashed);
        assert(p.renderer == next && p.limit(4) == 0);
        assert(p.scaling() == (next == StandardWSI ? Enhanced : Bilinear));
        assert(p.stage == Clean);
    }
    p.stage = Driver;
    p.recover(Crashed);
    assert(p.renderer == GLES);

    p = {};
    for (int n = 4; n >= 2; --n) {
        p.stage = Interpolation;
        p.trial = n;
        p.recover(Crashed);
        assert(p.limit(4) == lower(n) && p.limit(2) == (n == 2 ? 0 : 2));
        assert(p.renderer == Full && p.scaling() == Enhanced);
        p.finish();
        assert(p.limit(4) == lower(n));
    }
    p = {};
    p.stage = Scaling;
    p.recover(Crashed);
    assert(p.scaling() == Bilinear && p.limit(4) == 4);
    p.stage = Scaling;
    p.recover(Crashed);
    assert(p.scaling() == Native && p.limit(4) == 4);
    p = {};
    p.stage = Scaling;
    p.trial = 2; // already bilinear
    p.recover(Crashed);
    assert(p.scaling() == Native);

    p = {};
    p.stage = Driver;
    p.recover(Unknown);
    assert(p.renderer == Full);
    p.stage = Interpolation;
    p.trial = 3;
    p.recover(Unknown); // two different stages do not count as a repeat
    assert(p.cap == 4 && p.renderer == Full);
    p.stage = Interpolation;
    p.trial = 3;
    p.recover(Unknown);
    assert(p.cap == 2);
    p.stage = Driver;
    p.recover(Interrupted);
    assert(p.renderer == Full && p.cap == 2 && p.stage == Clean);
    p.stage = Driver;
    p.recover(Unknown);
    p.finish(); // a successful launch clears the pending strike
    p.stage = Driver;
    p.recover(Unknown);
    assert(p.renderer == Full);
    p.cap = 1;
    assert(!p.valid());
    p = {};
    p.renderer = 4;
    assert(!p.valid());
    std::puts("PASS: renderer / scaling / FG / swapchain capacity / process exits");
}
