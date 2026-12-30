// c++ -std=c++17 -pthread tools/asr/zero_worker_check.cc -o zero_worker_check
#include "zero_worker.h"
#include <atomic>
#include <cassert>
#include <future>
#include <cstdio>
#include <vector>

int main() {
    using namespace jh_zero;
    constexpr auto landscape = oriented({1200,540},{2400,1080});
    constexpr auto rotated = oriented({1200,540},{1080,2400});
    constexpr auto odd = oriented({912,429},{2560,1204});
    static_assert(landscape.width == 1200 && landscape.height == 540);
    static_assert(rotated.width == 540 && rotated.height == 1200);
    static_assert(odd.width == 912 && odd.height == 429);
    ForegroundCheck recovery;
    for (int pass=0;pass<100;++pass) {
        recovery.begin(false);
        for (int i=0;i<30;++i) assert(!recovery.observe(false,true));
        recovery.begin(true);
        for (int i=0;i<60;++i) assert(!recovery.observe(false,false));
        for (int i=0;i<11;++i) assert(!recovery.observe(false,true));
        assert(recovery.observe(false,true));
        assert(!recovery.observe(true,true) && !recovery.failed && !recovery.checking);
        recovery.begin(true);
        for (int i=1;i<=100;++i) assert(recovery.observe(false,true)==(i==12));
        assert(recovery.failed && recovery.retries==1);
    }
    puts("ZeroFG: 100 foreground cycles, opt-out, adaptive suppression and one-shot retry passed");
    Startup startup;
    assert(!startup.ready(2,{0,0}));
    assert(!startup.ready(2,{32,48}));
    assert(!startup.ready(2,{2560,1364}));
    assert(!startup.ready(2,{1715,914}));
    assert(startup.ready(2,{1715,914}));
    startup = {}; // New Android surface, same saved 2x request.
    assert(!startup.ready(2,{1715,914}));
    assert(startup.ready(2,{1715,914}));
    assert(!startup.ready(0,{1715,914}));
    assert(!startup.ready(2,{1715,914}));
    assert(!startup.ready(4,{1715,914}));
    assert(startup.ready(4,{1715,914}));
    puts("ZeroFG: startup, resize, surface recreation, cancel and mode switch passed");
    // Prove acquisition may resume while completion is still blocked.
    Worker<int> w;
    std::promise<void> fence;
    auto key = fence.get_future();
    std::atomic<bool> complete{false};
    auto caller = std::this_thread::get_id();
    w.start([&](int &value){
        assert(value == 7 && std::this_thread::get_id()!=caller);
        w.allow_next_acquire();
        key.wait();
        complete = true;
        return 0;
    });
    assert(w.enqueue(7)==0);
    assert(w.before_acquire()==0 && !complete);
    fence.set_value();
    w.drain();
    assert(complete);

    struct Job { int seq; std::vector<int> waits; };
    for (int pass=0; pass<50; pass++) {
        Worker<Job> worker;
        int count = 0;
        worker.start([&](Job &j) {
            assert(j.seq==count++ && j.waits.at(0)==j.seq);
            if (j.seq%2) worker.allow_next_acquire();
            return 0;
        });
        for (int i=0; i<200; ++i) {
            assert(!worker.before_acquire());
            Job next{i,{i}};
            assert(!worker.enqueue(next));
            next.waits[0] = -1;
        }
        worker.drain();
        assert(count==200);
    }
    // Simulate compute -> display handoff. No batch may overtake a real
    // frame, even when display releases the GPU resources early.
    Worker<int> compute, display;
    int lastShown = 0;
    display.start([&](int &v) {
        assert(v == ++lastShown);
        display.allow_next_acquire();
        std::this_thread::yield();
        return 0;
    });
    compute.start([&](int &v) {
        assert(!display.before_acquire());
        assert(!display.idle());
        assert(!display.enqueue(v));
        compute.allow_next_acquire();
        return 0;
    });
    for (int i=1; i<=5000; ++i) {
        assert(!compute.before_acquire());
        assert(!compute.enqueue(i));
    }
    compute.drain(); display.drain();
    assert(lastShown == 5000);
    Worker<int> failed;
    failed.start([](int&){return -99;});
    assert(!failed.enqueue(1));
    assert(failed.before_acquire()==-99);
    assert(failed.enqueue(2)==-99);
    puts("ZeroFG: extent, worker overlap, 10000 ordered jobs, drain and error propagation passed");
}