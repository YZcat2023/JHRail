#pragma once

// Serialized integers. The user's requested settings live separately.
namespace jh_boot {
enum Renderer { Full, StandardWSI, StockVulkan, GLES };
enum Scale { Enhanced, Bilinear, Native };
enum Stage { Clean, Driver, Scaling, Interpolation };
enum Exit { Unknown, Interrupted, Crashed };

constexpr int lower(int factor) { return factor > 2 ? factor - 1 : 0; }
constexpr bool valid_factor(int n) { return n == 0 || (n >= 2 && n <= 4); }
constexpr unsigned available_slots(unsigned images, unsigned minimum) {
    return images > minimum ? images - minimum + 1 : 1;
}
constexpr Exit classify(int reason) {
    // ApplicationExitInfo: CRASH / CRASH_NATIVE / ANR. Never treat low
    // memory or a user-initiated stop as an initialization crash.
    if (!reason) return Unknown;
    return reason == 4 || reason == 5 || reason == 6 ? Crashed : Interrupted;
}

struct Policy {
    int renderer = Full, scale = Enhanced, cap = 4;
    int stage = Clean, trial = 0, uncertain = Clean;
    bool valid() const {
        return renderer >= Full && renderer <= GLES && scale >= Enhanced && scale <= Native &&
            valid_factor(cap) && valid_factor(trial) && stage >= Clean && stage <= Interpolation &&
            uncertain >= Clean && uncertain <= Interpolation;
    }
    int limit(int requested) const {
        if (renderer != Full || !valid_factor(requested)) return 0;
        return requested > cap ? cap : requested;
    }
    int scaling() const {
        return renderer >= StockVulkan && scale == Enhanced ? Bilinear : scale;
    }
    void finish() { stage = trial = uncertain = 0; }
    void recover(Exit reason) {
        if (stage == Clean || reason == Interrupted) {
            finish();
            return;
        }
        // No reliable exit history on older phones: require a repeat at the same stage.
        if (reason == Unknown && uncertain != stage) {
            uncertain = stage;
            stage = trial = 0;
            return;
        }
        if (stage == Interpolation && trial >= 2) {
            cap = lower(trial);
        } else if (stage == Scaling && scaling() < Native) {
            scale = trial == 2 ? Native : scaling() + 1;
        } else if (renderer < GLES) {
            ++renderer;
        }
        finish();
    }
};
}
