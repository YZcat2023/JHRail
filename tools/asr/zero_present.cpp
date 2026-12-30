// Android test presenter. Godot holds the queue mutex across one real-frame group.
// Always present the original unscaled real frame after its synthetic phases.
#include "zero_api.h"
#include <zerofg/zerofg.h>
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
constexpr float phase_for(unsigned slot, unsigned multiplier) {
    return float(slot + 1) / float(multiplier);
}
static_assert(phase_for(0, 2) == 0.5f);
static_assert(phase_for(0, 4) == 0.25f && phase_for(1, 4) == 0.5f && phase_for(2, 4) == 0.75f);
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

struct Presenter {
    VkDevice dev{};
    VkQueue queue{};
    VkExtent2D size{}; // The swapchain extent is the only resolution for this generation.
    VkCommandPool pool{};
    VkCommandBuffer cmd[4]{};
    const unsigned multiplier;
    explicit Presenter(unsigned factor) : multiplier(factor) {}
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
    ~Presenter() {
        if (!dev) return;
        // Only on disable / error / swapchain replacement, never per frame.
        if (queue) vkQueueWaitIdle(queue);
        if (pool) vkDestroyCommandPool(dev,pool,nullptr);
        fg.reset();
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
        alloc.commandPool = pool; alloc.commandBufferCount = multiplier;
        CHECK(vkAllocateCommandBuffers(dev,&alloc,cmd));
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
        epoch = Clock::now();
    }
    void submit(int slot,uint32_t idx,const VkSemaphore *waits,uint32_t count,bool final) {
        CHECK(vkEndCommandBuffer(cmd[slot]));
        std::vector<VkPipelineStageFlags> stages(count,VK_PIPELINE_STAGE_ALL_COMMANDS_BIT);
        VkSubmitInfo sub{VK_STRUCTURE_TYPE_SUBMIT_INFO};
        sub.waitSemaphoreCount = count; sub.pWaitSemaphores = waits; sub.pWaitDstStageMask = stages.data();
        sub.commandBufferCount = 1; sub.pCommandBuffers = &cmd[slot];
        sub.signalSemaphoreCount = 1; sub.pSignalSemaphores = &ready[idx];
        if (final) CHECK(vkResetFences(dev,1,&finished));
        CHECK(vkQueueSubmit(queue,1,&sub,final ? finished : VK_NULL_HANDLE));
    }
    void show(JhZeroCall &p,uint32_t idx) {
        auto info = *p.present;
        info.waitSemaphoreCount = 1; info.pWaitSemaphores = &ready[idx];
        info.pImageIndices = &idx;
        const auto start = Clock::now();
        p.result = p.submit(queue,&info);
        present_ms += elapsed_ms(start);
        if (!success(p.result)) throw std::runtime_error("present=" + to_string(p.result));
        if (info.pResults && !success(info.pResults[0])) {
            p.result = info.pResults[0];
            throw std::runtime_error("surface=" + to_string(p.result));
        }
    }
    void frame(JhZeroCall &p,bool &consumed) {
        if (queue != p.queue) throw std::runtime_error("queue changed");
        const auto start = Clock::now();
        CHECK(vkWaitForFences(dev,1,&finished,VK_TRUE,UINT64_MAX));
        fence_ms += elapsed_ms(start);
        CHECK(vkResetCommandPool(dev,pool,0));
        auto now = Clock::now();
        const bool pair = seq && now-last < milliseconds(250);
        if (!pair) seq += 2; // never interpolate across a pause
        last = now;
        auto &cur = inputs[seq & 1].im;
        auto &prev = inputs[(seq+1) & 1].im;
        cur.sequence = ++seq;
        uint32_t idx = p.present->pImageIndices[0];
        const unsigned count = pair ? multiplier : 1;
        // First slot consumes Godot's acquired image. The other slots own
        // separate acquire semaphores until the last queue fence retires.
        for (unsigned slot = 0; slot < count; ++slot) {
            const bool final = slot == count - 1;
            const VkSemaphore *wait = p.present->pWaitSemaphores;
            uint32_t waits = p.present->waitSemaphoreCount;
            if (slot) {
                const auto t = Clock::now();
                wait = &acquired[slot-1];
                waits = 1;
                p.result = vkAcquireNextImageKHR(dev,p.chain,150000000,*wait,VK_NULL_HANDLE,&idx);
                acquire_ms += elapsed_ms(t);
                if (!success(p.result)) throw std::runtime_error("acquire=" + to_string(p.result));
            }
            const auto screen = images.at(idx);
            auto cb = cmd[slot];
            VkCommandBufferBeginInfo begin{VK_STRUCTURE_TYPE_COMMAND_BUFFER_BEGIN_INFO};
            begin.flags = VK_COMMAND_BUFFER_USAGE_ONE_TIME_SUBMIT_BIT;
            CHECK(vkBeginCommandBuffer(cb,&begin));
            if (!slot) {
                transition(cb,screen,present,src);
                transition(cb,cur.image,discard,dst);
                // This lossless copy doubles as the saved real and the next pair's history.
                copy(cb,screen,cur.image,size);
                transition(cb,cur.image,dst,sampled);
            }
            if (!pair) {
                transition(cb,screen,src,present);
            } else {
                transition(cb,screen,slot ? discard : src,dst);
                if (final) {
                    transition(cb,cur.image,sampled,src);
                    copy(cb,cur.image,screen,size);
                    transition(cb,cur.image,src,sampled);
                } else {
                    // Keep both input identities fixed: ZeroFG reuses the
                    // pair's motion estimation for the second and third phases.
                    auto &out = synthetic[slot].im;
                    transition(cb,out.image,discard,general);
                    check(int(fg->Interpolate(cb,slot,prev,cur,phase_for(slot,count),out)),"Interpolate");
                    transition(cb,out.image,general,src);
                    if (cur.format == out.format) copy(cb,out.image,screen,size);
                    else blit(cb,out.image,size,screen,size); // format conversion only, 1:1
                }
                transition(cb,screen,dst,present);
            }
            submit(slot,idx,wait,waits,final);
            consumed = true;
            show(p,idx);
            if (!final) ++generated;
        }
        ++frames;
        group_ms += elapsed_ms(start);
        const auto end = Clock::now();
        const double elapsed = duration<double>(end-epoch).count();
        if (elapsed >= 1.0) {
            char msg[240];
            snprintf(msg,sizeof(msg),"×%u  %u×%u  原 %.1f + 插 %.1f = 提交 %.1f/s\n每组 %.1f ms · 等GPU %.1f · 取图 %.1f · 呈现 %.1f",
                     multiplier,size.width,size.height,frames/elapsed,generated/elapsed,(frames+generated)/elapsed,
                     group_ms/frames,fence_ms/frames,acquire_ms/frames,present_ms/frames);
            report(msg);
            frames = generated = 0;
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
extern "C" __attribute__((visibility("default"))) bool jh_zero_present_v2(JhZeroCall *p) {
    if (!p->present) {
        if (p->device && !surface.chain) surface = *p;
        else if (!p->device && surface.chain == p->chain) {
            active.reset(); surface = {}; paced = false;
        }
        return false;
    }
    if (p->chain != surface.chain) return false;
    const unsigned target = wanted.load();
    if (active && active->multiplier != target) stop(*p);
    if (!target) {
        return false;
    }
    bool consumed = false;
    try {
        if (!active) {
            report("初始化中");
            active = std::make_unique<Presenter>(target);
            active->init(surface,*p);
            if (p->pace) {
                p->pace(surface.device,p->chain,p->refresh,target);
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
    if (mode == 0 || mode == 2 || mode == 4) {
        report(mode ? "等待渲染" : "关");
        wanted.store(mode);
    }
    std::lock_guard guard(status_lock);
    snprintf(out,n,"%d|%s",int(wanted.load()),status.c_str());
}
