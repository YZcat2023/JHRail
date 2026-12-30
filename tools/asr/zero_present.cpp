// Android test presenter. Godot holds the queue mutex across one real-frame group.
// Always present the original unscaled real frame after its synthetic phases.
#include "zero_api.h"
#include <zerofg/zerofg.h>
#include "zero_ready.h"
#include <array>
#include <condition_variable>
#include <thread>
#include <ctime>
#include <android/log.h>
#include <atomic>
#include <algorithm>
#include <chrono>
#include <cstdio>
#include <mutex>
#include <stdexcept>
#include <string>
#include <vector>

namespace {
using namespace std::chrono;
using Clock = steady_clock;
using std::string;
using std::to_string;
constexpr VkFormat rgba = VK_FORMAT_R8G8B8A8_UNORM;
constexpr auto src = VK_IMAGE_LAYOUT_TRANSFER_SRC_OPTIMAL;
constexpr auto dst = VK_IMAGE_LAYOUT_TRANSFER_DST_OPTIMAL;
constexpr auto discard = VK_IMAGE_LAYOUT_UNDEFINED;
constexpr auto present = VK_IMAGE_LAYOUT_PRESENT_SRC_KHR;
constexpr auto sampled = VK_IMAGE_LAYOUT_SHADER_READ_ONLY_OPTIMAL;
constexpr auto general = VK_IMAGE_LAYOUT_GENERAL;
std::atomic<int> wanted{0};
uint64_t now_ns() {
    timespec ts{};
    clock_gettime(CLOCK_MONOTONIC,&ts);
    return uint64_t(ts.tv_sec)*1000000000ull + ts.tv_nsec;
}
// Keep a distinct ID range from the regular Swappy path across mode switches.
uint32_t next_id = 0x52000000u;
std::mutex status_lock;
string status = "关";
void report(string s) {
    std::lock_guard guard(status_lock);
    status = std::move(s);
}
void check(int code, const char *where) {
    if (code) throw std::runtime_error(string(where) + "=" + to_string(code));
}
#define CHECK(x) check(int(x), #x)
bool success(VkResult r) { return r == VK_SUCCESS || r == VK_SUBOPTIMAL_KHR; }

struct Texture {
    zerofg::Image im{};
    VkDeviceMemory memory{};
    void create(const JhZeroCall &s, VkExtent2D size, VkFormat format, VkImageUsageFlags usage) {
        VkImageCreateInfo ci{VK_STRUCTURE_TYPE_IMAGE_CREATE_INFO};
        ci.imageType = VK_IMAGE_TYPE_2D;
        ci.format = format;
        ci.extent = {size.width, size.height, 1};
        ci.mipLevels = ci.arrayLayers = 1;
        ci.samples = VK_SAMPLE_COUNT_1_BIT;
        ci.usage = usage;
        auto dev = s.device;
        CHECK(vkCreateImage(dev, &ci, nullptr, &im.image));
        VkMemoryRequirements req{};
        vkGetImageMemoryRequirements(dev, im.image, &req);
        VkPhysicalDeviceMemoryProperties props{};
        vkGetPhysicalDeviceMemoryProperties(s.gpu, &props);
        VkMemoryAllocateInfo ai{VK_STRUCTURE_TYPE_MEMORY_ALLOCATE_INFO};
        ai.allocationSize = req.size;
        uint32_t i = 0;
        for (; i < props.memoryTypeCount; i++)
            if ((req.memoryTypeBits & (1u << i)) &&
                (props.memoryTypes[i].propertyFlags & VK_MEMORY_PROPERTY_DEVICE_LOCAL_BIT)) break;
        if (i == props.memoryTypeCount) throw std::runtime_error("no device memory");
        ai.memoryTypeIndex = i;
        CHECK(vkAllocateMemory(dev, &ai, nullptr, &memory));
        CHECK(vkBindImageMemory(dev, im.image, memory, 0));
        im.format = format;
        im.width = size.width; im.height = size.height;
        im.usage = usage; im.creation_facts_known = true;
        if (usage & (VK_IMAGE_USAGE_SAMPLED_BIT | VK_IMAGE_USAGE_STORAGE_BIT)) {
            VkImageViewCreateInfo view{VK_STRUCTURE_TYPE_IMAGE_VIEW_CREATE_INFO};
            view.image = im.image; view.viewType = VK_IMAGE_VIEW_TYPE_2D;
            view.format = format; view.subresourceRange = {VK_IMAGE_ASPECT_COLOR_BIT,0,1,0,1};
            CHECK(vkCreateImageView(dev, &view, nullptr, &im.view));
        }
    }
    void destroy(VkDevice dev) {
        if (im.view) vkDestroyImageView(dev, im.view, nullptr);
        if (im.image) vkDestroyImage(dev, im.image, nullptr);
        if (memory) vkFreeMemory(dev, memory, nullptr);
    }
};

void transition(VkCommandBuffer cmd, VkImage image, VkImageLayout from, VkImageLayout to) {
    VkImageMemoryBarrier b{VK_STRUCTURE_TYPE_IMAGE_MEMORY_BARRIER};
    b.image = image; b.oldLayout = from; b.newLayout = to;
    b.srcQueueFamilyIndex = b.dstQueueFamilyIndex = VK_QUEUE_FAMILY_IGNORED;
    b.srcAccessMask = from == discard ? 0 : VK_ACCESS_MEMORY_WRITE_BIT | VK_ACCESS_MEMORY_READ_BIT;
    b.dstAccessMask = to == present ? 0 : VK_ACCESS_MEMORY_WRITE_BIT | VK_ACCESS_MEMORY_READ_BIT;
    b.subresourceRange = {VK_IMAGE_ASPECT_COLOR_BIT,0,1,0,1};
    vkCmdPipelineBarrier(cmd,VK_PIPELINE_STAGE_ALL_COMMANDS_BIT,VK_PIPELINE_STAGE_ALL_COMMANDS_BIT,
                         0,0,nullptr,0,nullptr,1,&b);
}
void blit(VkCommandBuffer cmd,VkImage a,VkExtent2D in,VkImage b,VkExtent2D out) {
    VkImageBlit region{};
    region.srcSubresource = region.dstSubresource = {VK_IMAGE_ASPECT_COLOR_BIT,0,0,1};
    region.srcOffsets[1] = {int32_t(in.width),int32_t(in.height),1};
    region.dstOffsets[1] = {int32_t(out.width),int32_t(out.height),1};
    vkCmdBlitImage(cmd,a,src,b,dst,1,&region,VK_FILTER_LINEAR);
}
void copy(VkCommandBuffer cmd,VkImage a,VkImage b,VkExtent2D size) {
    VkImageCopy region{};
    region.srcSubresource = region.dstSubresource = {VK_IMAGE_ASPECT_COLOR_BIT,0,0,1};
    region.extent = {size.width,size.height,1};
    vkCmdCopyImage(cmd,a,src,b,dst,1,&region);
}

// Compare a few one-pixel scan lines, not whole images. All inputs are
// sampled in the same swapchain format after conversion. No disk I/O and
// no extra GPU wait; consume only after the existing group fence.
struct Samples {
    VkBuffer buffer{};
    VkDeviceMemory memory{};
    uint32_t *pixels{};
    VkExtent2D extent{};
    unsigned stride = 0, count = 0, valid = 0, copies = 0;
    bool previous = false;
    void init(const JhZeroCall &s) {
        if (s.format != VK_FORMAT_R8G8B8A8_UNORM && s.format != VK_FORMAT_B8G8R8A8_UNORM &&
            s.format != VK_FORMAT_R8G8B8A8_SRGB && s.format != VK_FORMAT_B8G8R8A8_SRGB) return;
        extent = s.extent;
        stride = 3 * std::max(extent.width,extent.height);
        VkBufferCreateInfo ci{VK_STRUCTURE_TYPE_BUFFER_CREATE_INFO};
        ci.size = 5ull*stride*sizeof(uint32_t);
        ci.usage = VK_BUFFER_USAGE_TRANSFER_DST_BIT;
        if (vkCreateBuffer(s.device,&ci,nullptr,&buffer) != VK_SUCCESS) return;
        VkMemoryRequirements req{};
        vkGetBufferMemoryRequirements(s.device,buffer,&req);
        VkPhysicalDeviceMemoryProperties mp{};
        vkGetPhysicalDeviceMemoryProperties(s.gpu,&mp);
        constexpr auto flags = VK_MEMORY_PROPERTY_HOST_VISIBLE_BIT | VK_MEMORY_PROPERTY_HOST_COHERENT_BIT;
        for (uint32_t i=0; i<mp.memoryTypeCount; ++i) {
            if (!(req.memoryTypeBits & (1u<<i)) || (mp.memoryTypes[i].propertyFlags & flags) != flags) continue;
            VkMemoryAllocateInfo ai{VK_STRUCTURE_TYPE_MEMORY_ALLOCATE_INFO};
            ai.allocationSize = req.size;
            ai.memoryTypeIndex = i;
            if (vkAllocateMemory(s.device,&ai,nullptr,&memory) != VK_SUCCESS ||
                vkBindBufferMemory(s.device,buffer,memory,0) != VK_SUCCESS) return;
            void *ptr = nullptr;
            if (vkMapMemory(s.device,memory,0,ci.size,0,&ptr) == VK_SUCCESS) pixels = static_cast<uint32_t *>(ptr);
            return;
        }
    }
    void destroy(VkDevice dev) {
        if (pixels) vkUnmapMemory(dev,memory);
        if (buffer) vkDestroyBuffer(dev,buffer,nullptr);
        if (memory) vkFreeMemory(dev,memory,nullptr);
    }
    void record(VkCommandBuffer cb,VkImage im,unsigned slot) {
        if (!pixels) return;
        const bool horiz = extent.width >= extent.height;
        VkBufferImageCopy lines[3]{};
        for (int i=0; i<3; ++i) {
            auto &r = lines[i];
            r.bufferOffset = sizeof(uint32_t)*(stride*slot + i*stride/3);
            r.imageSubresource = {VK_IMAGE_ASPECT_COLOR_BIT,0,0,1};
            r.imageExtent = {horiz ? extent.width : 1u,horiz ? 1u : extent.height,1};
            if (horiz) r.imageOffset.y = (i+1)*extent.height/4;
            else r.imageOffset.x = (i+1)*extent.width/4;
        }
        vkCmdCopyImageToBuffer(cb,im,src,buffer,3,lines);
    }
    static int dist(uint32_t a,uint32_t b) {
        int d = 0;
        for (unsigned shift : {0u,8u,16u})
            d = std::max(d,std::abs(int((a>>shift)&255)-int((b>>shift)&255)));
        return d;
    }
    void consume() {
        if (!pixels || !count) return;
        auto *a = pixels + 4*stride;
        auto *b = pixels;
        if (previous) for (unsigned slot=1; slot<count; ++slot) {
            auto *m = pixels + stride*slot;
            unsigned changed=0, same_a=0, same_b=0;
            for (unsigned i=0; i<stride; ++i) {
                if (dist(a[i],b[i]) < 24) continue;
                ++changed;
                same_a += dist(a[i],m[i]) <= 3;
                same_b += dist(b[i],m[i]) <= 3;
            }
            if (changed >= 32) {
                ++valid;
                if (100*std::max(same_a,same_b) >= 95*changed) ++copies;
            }
        }
        std::copy_n(b,stride,a);
        previous = true;
        count = 0;
    }
};

struct Presenter {
    VkDevice dev{};
    VkQueue queue{};
    VkExtent2D size{}; // The swapchain extent is the only resolution for this generation.
    VkCommandPool pool{};
    VkCommandBuffer cmd{};
    const unsigned mode, multiplier;
    const bool actual;
    jh_zero::ReadyClock clock;
    explicit Presenter(unsigned value) : mode(value), multiplier(value % 10), actual(value < 10) {}
    double group_ms = 0, acquire_ms = 0, present_ms = 0, fence_ms = 0;
    static double elapsed_ms(Clock::time_point t) {
        return duration<double,std::milli>(Clock::now()-t).count();
    }
    VkFence finished{};
    VkSemaphore acquired[3]{};
    std::vector<VkSemaphore> ready;
    std::vector<VkImage> images;
    Texture inputs[2], synthetic[3];
    std::unique_ptr<zerofg::Interpolator> fg;
    Clock::time_point last{}, epoch{};
    uint64_t seq = 0;
    unsigned frames = 0, generated = 0;
    Samples sample;
    zerofg::InlinePacer pacer;
    zerofg::RefreshMeter meter;
    zerofg::InlineReadiness readiness;
    PFN_vkGetPastPresentationTimingGOOGLE history{};
    PFN_vkGetRefreshCycleDurationGOOGLE refresh{};
    uint64_t period = 0, origin = 0, last_shown = 0, longest = 0, gap_sum = 0;
    uint32_t capacity = 1, shown = 0, shown_synth = 0, gaps = 0;
    uint32_t no_slot = 0, no_image = 0, attempts = 0, groups = 0;
    struct Stamp { uint32_t id; uint64_t target; bool real; };
    std::array<Stamp,256> pending{};
    // Observe completion off the queue lock. Sampling it at the start of the
    // next real frame would incorrectly include game logic and CPU frame caps.
    std::thread observer;
    std::mutex gate;
    std::condition_variable changed;
    bool quit = false, working = false;
    uint64_t issued = 0, done = 0;
    VkResult completed = VK_SUCCESS;
    void observe() {
        std::unique_lock guard(gate);
        for (;;) {
            changed.wait(guard,[&]{return quit || working;});
            if (quit) return;
            guard.unlock();
            auto rc = vkWaitForFences(dev,1,&finished,VK_TRUE,UINT64_MAX);
            auto time = now_ns();
            guard.lock();
            completed = rc;
            done = time;
            working = false;
            changed.notify_one();
        }
    }
    void retire() {
        std::unique_lock guard(gate);
        changed.wait(guard,[&]{return !working;});
        check(int(completed),"completion");
        if (issued) readiness.ObserveCompleted(issued,done);
        issued = done = 0;
    }
    void poll(const JhZeroCall &p) {
        if (!history) return;
        VkRefreshCycleDurationGOOGLE cycle{};
        if (refresh(dev,p.chain,&cycle) == VK_SUCCESS && cycle.refreshDuration)
            period = cycle.refreshDuration;
        uint32_t n = 0;
        if (history(dev,p.chain,&n,nullptr) != VK_SUCCESS || !n) return;
        VkPastPresentationTimingGOOGLE events[64]{};
        n = std::min(n,64u);
        auto rc = history(dev,p.chain,&n,events);
        if (rc != VK_SUCCESS && rc != VK_INCOMPLETE) return;
        for (uint32_t i = 0; i < n; ++i) {
            auto &e = events[i];
            auto &stamp = pending[e.presentID % pending.size()];
            if (!e.presentID || stamp.id != e.presentID || !e.actualPresentTime ||
                e.actualPresentTime <= last_shown || e.actualPresentTime > now_ns()) continue;
            if (last_shown) {
                auto gap = e.actualPresentTime-last_shown;
                longest = std::max(longest,gap);
                gap_sum += gap;
                ++gaps;
            }
            last_shown = e.actualPresentTime;
            meter.ObserveScanout(last_shown);
            if (!stamp.real) ++shown_synth;
            else if (!actual) pacer.ObserveRealShown(stamp.target,last_shown);
            ++shown;
            stamp.id = 0;
        }
    }
    ~Presenter() {
        if (!dev) return;
        if (observer.joinable()) {
            {
                std::lock_guard guard(gate);
                quit = true;
            }
            changed.notify_one();
            observer.join();
        }
        // Only on disable / error / swapchain replacement, never per frame.
        if (queue) vkQueueWaitIdle(queue);
        if (pool) vkDestroyCommandPool(dev,pool,nullptr);
        fg.reset();
        sample.destroy(dev);
        for (auto &in : inputs) in.destroy(dev);
        for (auto &out : synthetic) out.destroy(dev);
        for (auto sem : ready) if (sem) vkDestroySemaphore(dev,sem,nullptr);
        for (auto sem : acquired) if (sem) vkDestroySemaphore(dev,sem,nullptr);
        if (finished) vkDestroyFence(dev,finished,nullptr);
    }
    void init(const JhZeroCall &s, const JhZeroCall &p) {
        if (!s.supported) throw std::runtime_error("Vulkan 1.3 / sync2 / storage / transfer");
        dev = s.device; queue = p.queue; size = s.extent;
        if (std::min(size.width,size.height) < 64) throw std::runtime_error("extent");
        auto require = [&](VkFormat format, VkFormatFeatureFlags bits) {
            VkFormatProperties props{};
            vkGetPhysicalDeviceFormatProperties(s.gpu,format,&props);
            if ((props.optimalTilingFeatures & bits) != bits) throw std::runtime_error("sample/blit/storage format");
        };
        require(s.format,VK_FORMAT_FEATURE_SAMPLED_IMAGE_BIT | VK_FORMAT_FEATURE_SAMPLED_IMAGE_FILTER_LINEAR_BIT |
                         VK_FORMAT_FEATURE_BLIT_DST_BIT);
        require(rgba,VK_FORMAT_FEATURE_STORAGE_IMAGE_BIT | VK_FORMAT_FEATURE_BLIT_SRC_BIT |
                     VK_FORMAT_FEATURE_BLIT_DST_BIT | VK_FORMAT_FEATURE_SAMPLED_IMAGE_FILTER_LINEAR_BIT);
        zerofg::CreateInfo info{};
        info.vulkan = {s.instance,s.gpu,dev,vkGetInstanceProcAddr};
        info.frame_context_count = multiplier + 1; // distinct descriptor slots for the phases of a pair
        auto &caps = info.capabilities;
        caps.effective_api_version = VK_API_VERSION_1_3;
        caps.synchronization2_enabled = caps.shader_storage_image_extended_formats_enabled = true;
        caps.shader_float16_supported = caps.shader_float16_enabled = s.fp16;
        zerofg::Status code{};
        fg = zerofg::Interpolator::Create(info,&code);
        check(int(code),"Create");
        if (!fg) throw std::runtime_error("null engine");
        check(int(fg->Resize(size.width,size.height,s.format,rgba)),"Resize");
        VkCommandPoolCreateInfo pool_info{VK_STRUCTURE_TYPE_COMMAND_POOL_CREATE_INFO};
        pool_info.queueFamilyIndex = p.family;
        CHECK(vkCreateCommandPool(dev,&pool_info,nullptr,&pool));
        VkCommandBufferAllocateInfo alloc{VK_STRUCTURE_TYPE_COMMAND_BUFFER_ALLOCATE_INFO};
        alloc.commandPool = pool; alloc.commandBufferCount = 1;
        CHECK(vkAllocateCommandBuffers(dev,&alloc,&cmd));
        VkFenceCreateInfo fc{VK_STRUCTURE_TYPE_FENCE_CREATE_INFO};
        fc.flags = VK_FENCE_CREATE_SIGNALED_BIT;
        CHECK(vkCreateFence(dev,&fc,nullptr,&finished));
        uint32_t n = 0;
        CHECK(vkGetSwapchainImagesKHR(dev,s.chain,&n,nullptr));
        images.resize(n); ready.resize(n);
        CHECK(vkGetSwapchainImagesKHR(dev,s.chain,&n,images.data()));
        VkSemaphoreCreateInfo sem{VK_STRUCTURE_TYPE_SEMAPHORE_CREATE_INFO};
        for (unsigned i = 0; i < multiplier - 1; ++i)
            CHECK(vkCreateSemaphore(dev,&sem,nullptr,&acquired[i]));
        for (auto &r : ready) CHECK(vkCreateSemaphore(dev,&sem,nullptr,&r));
        for (auto &in : inputs) {
            in.create(s,size,s.format,VK_IMAGE_USAGE_TRANSFER_SRC_BIT|VK_IMAGE_USAGE_TRANSFER_DST_BIT|VK_IMAGE_USAGE_SAMPLED_BIT);
            in.im.layout = sampled;
        }
        for (unsigned i = 0; i < multiplier - 1; ++i) {
            synthetic[i].create(s,size,rgba,VK_IMAGE_USAGE_TRANSFER_DST_BIT|VK_IMAGE_USAGE_TRANSFER_SRC_BIT|VK_IMAGE_USAGE_STORAGE_BIT);
            synthetic[i].im.layout = general;
        }
        capacity = n > s.minimum_images ? std::min(multiplier,n-s.minimum_images+1) : 1;
        if (capacity < 2) throw std::runtime_error("无额外交换图像");
        if (s.display_timing) {
            history = reinterpret_cast<PFN_vkGetPastPresentationTimingGOOGLE>(
                vkGetDeviceProcAddr(dev,"vkGetPastPresentationTimingGOOGLE"));
            refresh = reinterpret_cast<PFN_vkGetRefreshCycleDurationGOOGLE>(
                vkGetDeviceProcAddr(dev,"vkGetRefreshCycleDurationGOOGLE"));
            if (!refresh || !s.direct) history = nullptr;
        }
        surface_direct = s.direct;
        sample.init(s);
        period = p.refresh;
        pacer.SetMultiplier(multiplier);
        origin = now_ns();
        observer = std::thread(&Presenter::observe,this);
        epoch = Clock::now();
    }
    void show(JhZeroCall &p,uint32_t idx,const zerofg::InlinePacer::Output &output) {
        auto info = *p.present;
        info.waitSemaphoreCount = 1; info.pWaitSemaphores = &ready[idx];
        info.pImageIndices = &idx;
        VkPresentTimeGOOGLE time{};
        VkPresentTimesInfoGOOGLE schedule{VK_STRUCTURE_TYPE_PRESENT_TIMES_INFO_GOOGLE};
        auto submit = p.submit;
        if (history) {
            // One owner for timestamps. Don't let Swappy insert a second schedule.
            time.presentID = ++next_id;
            time.desiredPresentTime = output.present_ns;
            pending[time.presentID % pending.size()] = {time.presentID,output.present_ns,output.real};
            schedule.pNext = info.pNext;
            schedule.swapchainCount = 1;
            schedule.pTimes = &time;
            info.pNext = &schedule;
            submit = surface_direct;
        }
        const auto start = Clock::now();
        p.result = submit(queue,&info);
        present_ms += elapsed_ms(start);
        if (!success(p.result)) throw std::runtime_error("present=" + to_string(p.result));
        if (info.pResults && !success(info.pResults[0])) {
            p.result = info.pResults[0];
            throw std::runtime_error("surface=" + to_string(p.result));
        }
    }
    PFN_vkQueuePresentKHR surface_direct{};
    void frame(JhZeroCall &p,bool &consumed) {
        if (queue != p.queue) throw std::runtime_error("queue changed");
        const auto start = Clock::now();
        const uint64_t issue = now_ns();
        retire();
        fence_ms += elapsed_ms(start);
        sample.consume();
        CHECK(vkResetCommandPool(dev,pool,0));
        poll(p);
        const bool pair = seq && start-last < milliseconds(250);
        if (!pair) {
            seq += 2;
            clock = {};
            pacer.Reset();
            readiness.Reset();
            meter.Reset();
            origin = issue;
            last_shown = 0;
            pending.fill({});
            sample.previous = false;
        }
        last = start;
        // A game ticking every 4-5 refreshes is not a 12 Hz display.
        // Keep actual scanout timestamps for phase alignment, not panel rate.
        const auto tick = period ? period : meter.EffectiveNs(0);
        pacer.ObserveVsync(tick,meter.LastScanoutNs() ? meter.LastScanoutNs() : origin);
        const uint64_t due = std::max(now_ns(),issue + readiness.MarginNs(tick));
        // Reserve Godot's image for the real frame. A busy swapchain must
        // never make us present a synthetic frame instead of the real one.
        auto preview = pacer;
        // In ready mode the prediction is a shadow counter only. Even if it
        // would reject every phase, request images for each continuous pair.
        const auto prediction = preview.PlanPair(issue,due,multiplier);
        const unsigned requested = !pair ? 1u : (actual ? multiplier : prediction.count);
        const auto available = std::min(capacity,requested);
        if (pair) ++groups;
        std::array<uint32_t,4> indices{};
        uint32_t extra = 0;
        auto since = Clock::now();
        // Spend at most 4 ms total looking for spare images; the real one is reserved.
        const uint64_t limit = now_ns() + 4000000;
        for (; extra+1 < available; ++extra) {
            const auto t = now_ns();
            ++attempts;
            auto rc = vkAcquireNextImageKHR(dev,p.chain,t < limit ? limit-t : 0,acquired[extra],VK_NULL_HANDLE,&indices[extra]);
            if (rc == VK_TIMEOUT || rc == VK_NOT_READY) break;
            if (!success(rc)) {
                p.result = rc;
                throw std::runtime_error("acquire=" + to_string(rc));
            }
            // A later error must retire the chain, not strand an acquired image.
            consumed = true;
        }
        acquire_ms += elapsed_ms(since);
        auto plan = actual ? jh_zero::phases(extra) : pacer.PlanPair(issue,due,extra+1);
        if (actual) pacer = preview;
        if (plan.count != extra+1 || !plan.outputs[extra].real) throw std::runtime_error("pace plan");
        no_slot += prediction.skipped;
        no_image += requested - plan.count;
        indices[extra] = p.present->pImageIndices[0];
        auto &cur = inputs[seq & 1].im;
        auto &prev = inputs[(seq+1) & 1].im;
        cur.sequence = ++seq;
        auto real = images.at(indices[extra]);
        VkCommandBufferBeginInfo begin{VK_STRUCTURE_TYPE_COMMAND_BUFFER_BEGIN_INFO};
        begin.flags = VK_COMMAND_BUFFER_USAGE_ONE_TIME_SUBMIT_BIT;
        CHECK(vkBeginCommandBuffer(cmd,&begin));
        transition(cmd,real,present,src);
        transition(cmd,cur.image,discard,dst);
        copy(cmd,real,cur.image,size);
        sample.record(cmd,real,0);
        transition(cmd,cur.image,dst,sampled);
        transition(cmd,real,src,present);
        for (uint32_t slot = 0; slot < extra; ++slot) {
            auto screen = images.at(indices[slot]);
            auto &out = synthetic[slot].im;
            transition(cmd,out.image,discard,general);
            check(int(fg->Interpolate(cmd,slot,prev,cur,plan.outputs[slot].phase,out)),"Interpolate");
            transition(cmd,out.image,general,src);
            transition(cmd,screen,discard,dst);
            if (cur.format == out.format) copy(cmd,out.image,screen,size);
            else blit(cmd,out.image,size,screen,size);
            if (sample.pixels) {
                transition(cmd,screen,dst,src);
                sample.record(cmd,screen,slot+1);
                transition(cmd,screen,src,present);
            } else transition(cmd,screen,dst,present);
        }
        if (sample.pixels) {
            VkMemoryBarrier b{VK_STRUCTURE_TYPE_MEMORY_BARRIER};
            b.srcAccessMask = VK_ACCESS_TRANSFER_WRITE_BIT;
            b.dstAccessMask = VK_ACCESS_HOST_READ_BIT;
            vkCmdPipelineBarrier(cmd,VK_PIPELINE_STAGE_TRANSFER_BIT,VK_PIPELINE_STAGE_HOST_BIT,0,1,&b,0,nullptr,0,nullptr);
            sample.count = plan.count;
        }
        CHECK(vkEndCommandBuffer(cmd));
        std::vector<VkSemaphore> waits;
        for (uint32_t i=0; i<p.present->waitSemaphoreCount; ++i) waits.push_back(p.present->pWaitSemaphores[i]);
        waits.insert(waits.end(),acquired,acquired+extra);
        std::vector<VkPipelineStageFlags> stages(waits.size(),VK_PIPELINE_STAGE_ALL_COMMANDS_BIT);
        VkSemaphore signals[4]{};
        for (unsigned i=0; i<plan.count; ++i) signals[i] = ready.at(indices[i]);
        VkSubmitInfo sub{VK_STRUCTURE_TYPE_SUBMIT_INFO};
        sub.waitSemaphoreCount = waits.size(); sub.pWaitSemaphores = waits.data();
        sub.pWaitDstStageMask = stages.data();
        sub.commandBufferCount = 1; sub.pCommandBuffers = &cmd;
        sub.signalSemaphoreCount = plan.count; sub.pSignalSemaphores = signals;
        CHECK(vkResetFences(dev,1,&finished));
        CHECK(vkQueueSubmit(queue,1,&sub,finished));
        consumed = true;
        {
            std::lock_guard guard(gate);
            issued = issue;
            working = true;
        }
        changed.notify_one();
        if (actual && history) {
            // Deliberate synchronous experiment. The queue has already been
            // submitted. The fence observer never takes Godot's queue mutex.
            auto t = Clock::now();
            retire();
            fence_ms += elapsed_ms(t);
            clock.stamp(plan,now_ns(),tick,meter.LastScanoutNs());
        }
        for (uint32_t i=0; i<plan.count; ++i) {
            show(p,indices[i],plan.outputs[i]);
            if (!plan.outputs[i].real) ++generated;
        }
        ++frames;
        group_ms += elapsed_ms(start);
        const auto end = Clock::now();
        const double elapsed = duration<double>(end-epoch).count();
        if (elapsed >= 1.0) {
            char msg[256], scan[96];
            if (shown && gaps)
                snprintf(scan,sizeof(scan),"回报%u(插%u) 均/峰%.1f/%.1fms",
                         shown,shown_synth,gap_sum/1e6/gaps,longest/1e6);
            else snprintf(scan,sizeof(scan),"%s",history ? "等待显示回报" : "系统节奏 · 无显示回报");
            char probe[48];
            if (sample.valid) snprintf(probe,sizeof(probe),"近重复 %u/%u",sample.copies,sample.valid);
            else snprintf(probe,sizeof(probe),"近重复 --");
            snprintf(msg,sizeof(msg),"%s×%u %u×%u 原%.1f 插%.1f/s\n%s %s\n帧对%u 申请%u 缺图%u %s%u\n周期%.1f 完成P85 %.1f 等待%.1f ms",
                     actual ? "实到" : "预测",multiplier,size.width,size.height,frames/elapsed,generated/elapsed,scan,probe,
                     groups,attempts,no_image,actual ? "预测会跳" : "时隙跳",no_slot,
                     tick/1e6,readiness.CompletionNs()/1e6,fence_ms/frames);
            groups = attempts = 0;
            sample.copies = sample.valid = 0;
            report(msg);
            frames = generated = no_slot = no_image = shown = shown_synth = gaps = 0;
            longest = gap_sum = 0;
            group_ms = acquire_ms = present_ms = fence_ms = 0;
            epoch = end;
        }
    }
};

// Setup, teardown and presentation are serialized by Godot's render thread.
JhZeroCall surface{};
std::unique_ptr<Presenter> active;
bool paced = false;
void stop(JhZeroCall &p) {
    active.reset();
    if (paced && p.pace) p.pace(surface.device,surface.chain,p.refresh,1);
    paced = false;
}
} // namespace
extern "C" __attribute__((visibility("default"))) bool jh_zero_present_v3(JhZeroCall *p) {
    if (!p->present) {
        if (p->device && !surface.chain) surface = *p;
        else if (!p->device && surface.chain == p->chain) {
            active.reset(); surface = {}; paced = false;
        }
        return false;
    }
    if (p->chain != surface.chain) return false;
    const unsigned target = wanted.load();
    if (active && active->mode != target) stop(*p);
    if (!target) {
        return false;
    }
    bool consumed = false;
    try {
        if (!active) {
            report("初始化中");
            active = std::make_unique<Presenter>(target);
            active->init(surface,*p);
            if (!active->history && p->pace) {
                p->pace(surface.device,p->chain,p->refresh,active->multiplier);
                paced = true;
            }
            report("正在采样");
        }
        active->frame(*p,consumed);
    } catch (const std::exception &e) {
        wanted.store(0);
        stop(*p);
        report(string("已停 · ") + e.what());
        __android_log_print(ANDROID_LOG_ERROR,"JHRailZeroFG","%s",e.what());
        if (consumed && p->result != VK_ERROR_DEVICE_LOST) {
            p->result = VK_ERROR_OUT_OF_DATE_KHR;
            if (p->present->pResults) p->present->pResults[0] = p->result;
        }
    }
    return consumed;
}
extern "C" __attribute__((visibility("default"))) void jh_zero_control(int mode,char *out,size_t n) {
    if (mode == 0 || mode == 2 || mode == 4 || mode == 12 || mode == 14) {
        report(mode ? "等待渲染" : "关");
        wanted.store(mode);
    }
    std::lock_guard guard(status_lock);
    snprintf(out,n,"%d|%s",int(wanted.load()),status.c_str());
}
