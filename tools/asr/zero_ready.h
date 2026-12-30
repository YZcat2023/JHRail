#pragma once
#include <zerofg/inline_pacer.h>

// Schedule only completed GPU work.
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

// Integrate refresh credit: a 24 fps game on 60 Hz should alternate
// two and three output slots instead of selecting a constant 2x or 3x.
inline bool valid_period(uint64_t tick) {
    return tick >= 1000000ull && tick <= 50000000ull;
}

struct RefreshBudget {
    uint64_t previous = 0, credit = 0, period = 0;
    unsigned request(uint64_t issue,uint64_t tick,unsigned maximum,bool pair,bool adaptive) {
        if (!adaptive || !valid_period(tick)) {
            *this = {};
            return pair ? maximum : 1u;
        }
        const auto dt = issue > previous ? issue - previous : 0;
        const bool restart = !pair || !previous || !dt || dt >= 250000000ull;
        previous = issue;
        // A fluctuating duration is not a new stream. On an actual rate
        // change discard fractional credit, but still use this arrival.
        if (restart || tick > period + period/50 || tick + period/50 < period) {
            credit = tick/2;
            period = tick;
        }
        if (!pair) return 1;
        if (restart) return maximum;
        credit += dt;
        const auto slots = credit/tick;
        credit %= tick;
        return unsigned(std::clamp<uint64_t>(slots,1,maximum));
    }
};

struct ReadyClock {
    uint64_t previous = 0, cadence = 0, last_target = 0;
    // The fence has actually signalled. Never give all phases the same stale
    // target. Space a group over the measured cadence, quantized to refresh.
    void stamp(Plan &plan,uint64_t done,uint64_t period,uint64_t scanout) {
        if (!valid_period(period)) period = 0;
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
        // FIFO orders the surplus when generation outruns scanout. Don't
        // carry a full refresh of additional latency per surplus output.
        if (last_target && last_target < first)
            first = std::max(first,last_target + period);
        const uint64_t span = std::clamp<uint64_t>((cadence + period/2)/period,
                                                   plan.count, std::max<uint64_t>(plan.count,100000000ull/period));
        for (unsigned i=0; i<plan.count; ++i) {
            auto ticks = (span*i + plan.count/2)/plan.count;
            last_target = std::max<uint64_t>(last_target+1,first + ticks*period);
            plan.outputs[i].present_ns = last_target;
        }
    }
};
} // namespace jh_zero
