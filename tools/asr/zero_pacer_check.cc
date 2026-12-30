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
            auto last = clock.last_target;
            clock.stamp(plan,t,tick,t-t%tick);
            assert(plan.outputs[0].present_ns > last);
            assert(clock.last_target <= t+102000000ull+2*tick);
            assert(plan.count == n);
            for (unsigned j=0; j<n; ++j) {
                const auto &o = plan.outputs[j];
                assert(o.real == (j+1==n));
                assert(o.phase==float(j+1)/float(n));
                assert(o.present_ns>t);
                if (j) {
                    assert(plan.outputs[j-1].present_ns<o.present_ns);
                    if (last <= t) assert(plan.outputs[j-1].present_ns+tick<=o.present_ns);
                }
            }
        }
    }
    for (unsigned hz : {60,90,120}) for (unsigned fps : {12,24,30,45,60,90,120})
        for (unsigned limit : {1,2,3,4}) {
            jh_zero::RefreshBudget budget;
            const uint64_t tick=1000000000ull/hz, start=1000000000ull;
            unsigned total=0;
            for (unsigned i=0; i<=fps*10; ++i) {
                unsigned n=budget.request(start+i*1000000000ull/fps,tick,limit,i!=0,true);
                assert(n>=1 && n<=limit);
                if (i) total+=n;
            }
            unsigned target=10*std::max(fps,std::min(hz,limit*fps));
            assert(total==target);
            assert(budget.request(start+11000000000ull,tick,limit,false,true)==1);
            assert(budget.request(start+11090000000ull,tick*2,limit,true,true)==std::min(limit,unsigned((90000000ull+tick)/(2*tick))));
        }
    for (unsigned factor : {2,3,4}) for (bool adaptive : {false,true}) {
        jh_zero::RefreshBudget budget;
        unsigned requests=0;
        for (unsigned i=0;i<=11;++i) {
            auto count=budget.request(1000000000ull+i*90000000ull,16666666ull+i%2,factor,i!=0,adaptive);
            requests+=count-1;
        }
        assert(requests==11*(factor-1));
        printf("90ms + 1ns jitter, x%u adaptive=%d: request=%u limited=0\n",factor,adaptive,requests);
        for (auto invalid : {0ull,999999ull,50000001ull,90000000ull})
            assert(budget.request(2000000000ull,invalid,factor,true,adaptive)==factor);
        assert(budget.request(2010000000ull,16666667,factor,true,false)==factor);
        assert(budget.request(2020000000ull,16666667,factor,true,true)==factor);
        assert(budget.request(2030000000ull,16666667,factor,true,true)==1);
        assert(budget.request(2040000000ull,16666667,factor,true,false)==factor);
        jh_zero::ReadyClock clock;
        for(unsigned i=0;i<10000;++i) {
            auto plan=jh_zero::phases(factor-1);
            auto t=3000000000ull+i*5000000ull;
            auto last=clock.last_target;
            clock.stamp(plan,t,16666667,t);
            assert(plan.outputs[0].present_ns>last && clock.last_target<t+90000000ull);
        }
    }
    auto triple = jh_zero::phases(2);
    assert(triple.outputs[0].phase==1.f/3 && triple.outputs[1].phase==2.f/3 && triple.outputs[2].real);
    puts("ZeroFG: x2/x3/x4, 270000 ready-only schedules passed");
}
