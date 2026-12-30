// c++ -std=c++17 -I .toolchain/asr/ZeroFG/include tools/asr/zero_pacer_check.cc
#include "zero_ready.h"
#include <cassert>
#include <cstdio>
#include <random>
int main() {
    std::mt19937 rng(42);
    for (unsigned hz : {60,90,120}) for (unsigned factor : {2,3,4}) {
        const uint64_t tick = 1000000000/hz;
        jh_zero::ReadyClock clock;
        uint64_t t = 1000000000;
        for (int i=0; i<30000; ++i) {
            t += 10000000 + rng()%160000000;
            const unsigned n = i ? 1+rng()%factor : 1;
            auto plan = jh_zero::phases(n-1);
            clock.stamp(plan,t,tick,t-t%tick);
            assert(plan.count == n);
            for (unsigned j=0; j<n; ++j) {
                const auto &o = plan.outputs[j];
                assert(o.real == (j+1==n));
                assert(o.phase==float(j+1)/float(n));
                assert(o.present_ns>t);
                if (j) assert(plan.outputs[j-1].present_ns+tick<=o.present_ns);
            }
        }
    }
    auto triple = jh_zero::phases(2);
    assert(triple.outputs[0].phase==1.f/3 && triple.outputs[1].phase==2.f/3 && triple.outputs[2].real);
    puts("ZeroFG: x2/x3/x4, 270000 ready-only schedules passed");
}
