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
    for (unsigned hz : {60,90,120}) for (unsigned fps : {12,24,30,45,60,90,120})
        for (unsigned limit : {1,2,3,4}) {
            jh_zero::RefreshBudget budget;
            const uint64_t tick=1000000000ull/hz, start=1000000000ull;
            unsigned total=0;
            for (unsigned i=0; i<=fps*10; ++i) {
                unsigned n=budget.grant(start+i*1000000000ull/fps,tick,limit);
                assert(n>=1 && n<=limit);
                if (i) total+=n;
            }
            unsigned target=10*std::max(fps,std::min(hz,limit*fps));
            assert(total==target);
            assert(budget.grant(start+11000000000ull,tick,limit)==1);
            assert(budget.grant(start+11030000000ull,tick*2,limit)==1);
        }
    auto triple = jh_zero::phases(2);
    assert(triple.outputs[0].phase==1.f/3 && triple.outputs[1].phase==2.f/3 && triple.outputs[2].real);
    puts("ZeroFG: x2/x3/x4, 270000 ready-only schedules passed");
}
