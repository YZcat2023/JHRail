#pragma once
#include <zerofg/inline_pacer.h>

// Diagnostic alternative to predicting GPU completion before recording.
// A group owns exactly one real image, plus the extra images already acquired.
namespace jh_zero {
using Plan = zerofg::InlinePacer::Plan;
inline Plan phases(unsigned extra) {
    Plan plan{};
    plan.count = extra + 1;
    for (unsigned i = 0; i < plan.count; ++i)
        plan.outputs[i] = {0, float(i+1)/float(plan.count), i == extra};
    return plan;
}

struct ReadyClock {
    uint64_t previous = 0, cadence = 0, last_target = 0;
    // The fence has actually signalled. Never give all phases the same stale
    // target. Space a group over the measured cadence, quantized to refresh.
    void stamp(Plan &plan,uint64_t done,uint64_t period,uint64_t scanout) {
        if (!period || period > 50000000ull) period = 0;
        if (previous && done > previous && done-previous < 250000000ull) {
            auto dt = done-previous;
            cadence = cadence ? (3*cadence+dt)/4 : dt;
        } else {
            cadence = 0;
            last_target = 0;
        }
        previous = done;
        if (!period) return; // no grid, leave time selection to the platform
        uint64_t first = done + 2000000ull;
        if (scanout && first >= scanout)
            first += (period - (first-scanout)%period)%period;
        if (last_target) first = std::max(first,last_target + period);
        // Do not compound stale plans indefinitely at a high game rate.
        if (first > done + period*plan.count + 2000000ull) {
            first = done + period;
        }
        const uint64_t span = std::clamp<uint64_t>((cadence + period/2)/period,
                                                   plan.count, std::max<uint64_t>(plan.count,100000000ull/period));
        for (unsigned i=0; i<plan.count; ++i) {
            auto ticks = (span*i + plan.count/2)/plan.count;
            plan.outputs[i].present_ns = first + ticks*period;
        }
        last_target = plan.outputs[plan.count-1].present_ns;
    }
};
} // namespace jh_zero
