#pragma once
#include <algorithm>
#include <chrono>
#include <condition_variable>
#include <cstdint>
#include <mutex>
#include <thread>
#include <utility>

namespace jh_zero {
// One outstanding group. No unbounded buildup of latency, borrowed pointers
// or duplicate swapchain images. Admission may wait; the queue mutex must
// never be held while it waits. Drain before changing a device or surface.
template<class Job> class Worker {
    using Clock = std::chrono::steady_clock;
    std::mutex mutex;
    std::condition_variable cv;
    std::thread thread;
    Job job{};
    bool busy = false, spare = false, ending = false;
    int error = 0;
    double waited = 0;
    template<class F> int wait(std::unique_lock<std::mutex> &lock, F predicate) {
        const auto start = Clock::now();
        cv.wait(lock, predicate);
        waited += std::chrono::duration<double,std::milli>(Clock::now()-start).count();
        return error;
    }
public:
    template<class F> void start(F execute) {
        thread = std::thread([this, execute] {
            std::unique_lock lock(mutex);
            for (;;) {
                cv.wait(lock,[this]{ return busy || ending; });
                if (!busy) return;
                lock.unlock();
                int rc = execute(job);
                lock.lock();
                error = rc;
                busy = spare = false;
                cv.notify_all();
            }
        });
    }
    int enqueue(Job next) {
        std::unique_lock lock(mutex);
        wait(lock,[this]{return !busy;});
        if (error || ending) return error ? error : -1;
        job = std::move(next);
        busy = true;
        cv.notify_all();
        return 0;
    }
    // No worker acquisition can still be pending at this point. The caller
    // can acquire another image without violating minImageCount.
    void allow_next_acquire() {
        std::lock_guard lock(mutex);
        spare = true;
        cv.notify_all();
    }
    int idle() {
        std::unique_lock lock(mutex);
        return wait(lock,[this]{return !busy;});
    }
    int before_acquire() {
        std::unique_lock lock(mutex);
        return wait(lock,[this]{return !busy || spare;});
    }
    double take_wait_ms() {
        std::lock_guard lock(mutex);
        return std::exchange(waited,0.);
    }
    void drain() {
        if (!thread.joinable()) return;
        {
            std::lock_guard lock(mutex);
            ending = true;
            cv.notify_all();
        }
        thread.join();
    }
    ~Worker() { drain(); }
};

// One foreground check per lifecycle event. Confirm a *synthetic* present,
// not merely a successful initialization. No repeated retries on failure.
struct ForegroundCheck {
    unsigned frames = 0, retries = 0;
    bool checking = false, failed = false;
    void begin(bool enabled) {
        *this = {};
        checking = enabled;
    }
    bool observe(bool presented, bool eligible) {
        if (!checking) return false;
        if (presented) { checking = false; return false; }
        if (!eligible || ++frames < 12) return false;
        frames = 0;
        if (!retries) { ++retries; return true; }
        checking = false;
        failed = true;
        return false;
    }
};

struct Extent { uint32_t width, height; };

// Render-thread only. A request persists across surface recreation; a
// first, provisional extent must never initialize the interpolator.
struct Startup {
    Extent prior{};
    unsigned factor = 0;
    bool ready(unsigned requested, Extent size) {
        if (!requested || std::min(size.width,size.height)<64) {
            *this = {};
            return false;
        }
        const bool stable = requested == factor && size.width == prior.width && size.height == prior.height;
        prior = size;
        factor = requested;
        return stable;
    }
};
constexpr Extent oriented(Extent render, Extent surface) {
    // Android may pre-rotate the swapchain. Keep the internal pixel count,
    // swapping axes only for the physical WSI orientation.
    return ((render.width > render.height) != (surface.width > surface.height))
        ? Extent{render.height,render.width} : render;
}
} // namespace jh_zero
