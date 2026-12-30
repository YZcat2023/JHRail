// Host regression for the generated Android pacing header. No GPU needed.
// Build after build_zero.py: g++ -std=c++17 -I .toolchain/asr/zero-arm64/jh-include tools/asr/zero_pacer_check.cc
#include <zerofg/inline_pacer.h>
#include <cstdio>
#include <random>

int main() {
    constexpr uint64_t ms = 1000000;
    for (int hz : {60, 120}) {
        for (int factor : {2, 4}) {
            zerofg::InlinePacer p;
            p.SetMultiplier(factor);
            uint64_t issue = 1000*ms;
            const uint64_t tick = 1000*ms/hz;
            p.ObserveVsync(tick,issue);
            // 78 ms between real frames; model a 100 ms issue-to-fence tail,
            // not the CPU wait reported in the frame overlay.
            unsigned generated = 0;
            for (int i=0; i<143; ++i,issue+=78*ms) {
                auto plan = p.PlanPair(issue,issue+100*ms+tick+2*ms,4);
                if (!plan.count || !plan.outputs[plan.count-1].real || plan.latency_ns>180*ms) return 1;
                if (i>=13) generated += plan.count-1;
            }
            if (generated < 130) return 2;
        }
    }
    std::mt19937 rng(42);
    for (unsigned hz : {60,90,120}) for (unsigned factor : {2,4}) for (unsigned capacity : {2,3,4}) {
        zerofg::InlinePacer p;
        p.SetMultiplier(factor);
        const uint64_t tick = 1000*ms/hz;
        uint64_t issue = 1000*ms;
        p.ObserveVsync(tick,issue);
        for (int i=0; i<10000; ++i) {
            issue += (10+rng()%100)*ms;
            auto due = issue+tick+(rng()%160)*ms;
            auto preview = p;
            unsigned wanted = preview.PlanPair(issue,due,factor).count;
            if (!wanted) return 3;
            unsigned images = 1+rng()%std::min(wanted,capacity);
            auto plan = p.PlanPair(issue,due,images);
            if (plan.count!=images || !plan.outputs[images-1].real) return 4;
            for (unsigned j=0; j+1<images; ++j) {
                auto out = plan.outputs[j];
                if (out.real || out.phase<=0 || out.phase>=1 || out.present_ns<due ||
                    out.present_ns>=plan.outputs[j+1].present_ns) return 5;
            }
        }
    }
    puts("ZeroFG: low-rate groups and 180000 randomized schedules passed");
}
