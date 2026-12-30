// Test APK only. No Godot images, swapchain or presentation hooks. One run per
// process because the SDK caches a global Vulkan dispatch table on first use.
#include <vulkan/vulkan.h>
#include <android/log.h>
#include <algorithm>
#include <cstring>
#include <mutex>
#include <stdexcept>
#include <string>
#include <thread>
#include <vector>
#include <ffx_nss.h>
#include <ffx_framegeneration.h>
#include "jh_ml_abi.h"

namespace {
using std::string;
using std::to_string;
constexpr uint32_t W = 320, H = 192;
constexpr size_t bytes = W * H * 4;
std::mutex lock;
string status;
bool started = false;

void report(const string &s) {
    std::lock_guard<std::mutex> guard(lock);
    status = s;
    __android_log_write(ANDROID_LOG_INFO, "JHRailML", s.c_str());
}
void check(int code, const char *label) {
    if (code) throw std::runtime_error(string(label) + "=" + to_string(code));
}
#define VK_OK(call) check((call), #call)

// Test-only probe exception. Never change the reported vendor or the SDK result.
// A second reason bit (e.g. missing optical flow) must still block that effect.
constexpr bool qualcomm_vendor_only(uint32_t vendor, int rc, FfxApiPrerequisiteResult r) {
    return vendor == 0x5143u && rc == FFX_API_RETURN_OK &&
           r.support == FFX_API_PREREQUISITE_SUPPORT_UNSUPPORTED &&
           r.reasons == FFX_API_PREREQUISITE_REASON_DEVICE_UNSUPPORTED;
}
static_assert(qualcomm_vendor_only(0x5143, 0, {0, 2}));
static_assert(!qualcomm_vendor_only(0x5143, 0, {0, 2 | 16}));
static_assert(!qualcomm_vendor_only(0x5143, 1, {0, 2}));
static_assert(!qualcomm_vendor_only(0x13b5, 0, {0, 2}));
static_assert(!qualcomm_vendor_only(0x5143, 0, {0, 0}));

struct Device {
    VkInstance instance{};
    VkPhysicalDevice gpu{};
    VkDevice device{};
    VkQueue queue{};
    uint32_t family = UINT32_MAX;
    VkPhysicalDeviceMemoryProperties memory{};
    ffxCreateBackendVKDesc backend{};
    string results;
    ~Device() {
        if (device) vkDestroyDevice(device, nullptr);
        if (instance) vkDestroyInstance(instance, nullptr);
    }
    uint32_t type(uint32_t bits, VkMemoryPropertyFlags flags) {
        for (uint32_t i = 0; i < memory.memoryTypeCount; i++)
            if ((bits & (1u << i)) && (memory.memoryTypes[i].propertyFlags & flags) == flags) return i;
        throw std::runtime_error("memory type");
    }
    void setup(int &mask) {
        const char *layers[] = {"VK_LAYER_ML_Graph_Emulation", "VK_LAYER_ML_Tensor_Emulation"};
        const char *surface = VK_KHR_SURFACE_EXTENSION_NAME;
        VkApplicationInfo app{VK_STRUCTURE_TYPE_APPLICATION_INFO};
        app.apiVersion = VK_API_VERSION_1_3;
        VkInstanceCreateInfo ic{VK_STRUCTURE_TYPE_INSTANCE_CREATE_INFO};
        ic.pApplicationInfo = &app;
        ic.enabledLayerCount = 2;
        ic.ppEnabledLayerNames = layers;
        ic.enabledExtensionCount = 1;
        ic.ppEnabledExtensionNames = &surface;
        VK_OK(vkCreateInstance(&ic, nullptr, &instance));
        uint32_t n = 0;
        VK_OK(vkEnumeratePhysicalDevices(instance, &n, nullptr));
        if (!n) throw std::runtime_error("no GPU");
        std::vector<VkPhysicalDevice> devices(n);
        VK_OK(vkEnumeratePhysicalDevices(instance, &n, devices.data()));
        gpu = devices.front();
        VkPhysicalDeviceProperties props{};
        vkGetPhysicalDeviceProperties(gpu, &props);
        ffxQueryBackendVKPrerequisitesDesc query{};
        query.header.type = FFX_API_QUERY_DESC_TYPE_BACKEND_VK_PREREQUISITES;
        query.vkInstance = instance;
        query.vkPhysicalDevice = gpu;
        query.vkGetInstanceProcAddr = vkGetInstanceProcAddr;
        query.instanceApiVersion = app.apiVersion;
        auto probe = [&](auto &desc, uint32_t kind, int bit, const char *name) {
            FfxApiPrerequisiteResult r{};
            desc.header = {kind, &query.header};
            desc.pOutResult = &r;
            int rc = ffxQuery(nullptr, &desc.header);
            if (qualcomm_vendor_only(props.vendorID, rc, r)) {
                results += string(name) + ((mask & bit) ? " 厂商限制=2，仅实测放行  " : " 未选  ");
                return;
            }
            results += string(name) + (rc ? " SDK错误=" + to_string(rc) :
                r.support == 1 ? " SDK通过" : (r.support ? " SDK部分=" : " SDK不支持=") + to_string(r.reasons)) + "  ";
            if (rc || !r.support) mask &= ~bit;
        };
        ffxApiQueryDescNssPrerequisites nss{};
        ffxApiQueryDescFrameGenerationPrerequisites fg{};
        probe(nss, FFX_API_QUERY_DESC_TYPE_NSS_PREREQUISITES, 1, "NSS");
        probe(fg, FFX_API_QUERY_DESC_TYPE_FG_PREREQUISITES, 2, "NFRU");
        if (!mask) return;
        report(results + "\n创建离屏设备");
        VK_OK(vkEnumerateDeviceExtensionProperties(gpu, nullptr, &n, nullptr));
        std::vector<VkExtensionProperties> exts(n);
        VK_OK(vkEnumerateDeviceExtensionProperties(gpu, nullptr, &n, exts.data()));
        auto has = [&](const char *s) {
            return std::any_of(exts.begin(), exts.end(), [s](auto &e){ return !strcmp(e.extensionName, s); });
        };
        std::vector<const char *> enable = {"VK_KHR_swapchain", "VK_ARM_tensors", "VK_ARM_data_graph",
                                           "VK_KHR_deferred_host_operations"};
        if (mask & 2) enable.push_back("VK_ARM_data_graph_optical_flow");
        // The experimental layers consume graph flags and expand replicated
        // graph constants. Never advertise missing extensions to the ICD.
        if (has("VK_KHR_maintenance5")) enable.push_back("VK_KHR_maintenance5");
        else if (has("VK_KHR_extended_flags")) enable.push_back("VK_KHR_extended_flags");
        for (auto e : enable) if (!has(e)) throw std::runtime_error(e);
        VkPhysicalDeviceFeatures2 f{VK_STRUCTURE_TYPE_PHYSICAL_DEVICE_FEATURES_2};
        VkPhysicalDeviceVulkan11Features v11{VK_STRUCTURE_TYPE_PHYSICAL_DEVICE_VULKAN_1_1_FEATURES};
        VkPhysicalDeviceVulkan12Features v12{VK_STRUCTURE_TYPE_PHYSICAL_DEVICE_VULKAN_1_2_FEATURES};
        VkPhysicalDeviceVulkan13Features v13{VK_STRUCTURE_TYPE_PHYSICAL_DEVICE_VULKAN_1_3_FEATURES};
        VkPhysicalDeviceTensorFeaturesARM tensor{VK_STRUCTURE_TYPE_PHYSICAL_DEVICE_TENSOR_FEATURES_ARM};
        VkPhysicalDeviceDataGraphFeaturesARM graph{VK_STRUCTURE_TYPE_PHYSICAL_DEVICE_DATA_GRAPH_FEATURES_ARM};
        VkPhysicalDeviceDataGraphOpticalFlowFeaturesARM flow{VK_STRUCTURE_TYPE_PHYSICAL_DEVICE_DATA_GRAPH_OPTICAL_FLOW_FEATURES_ARM};
        VkPhysicalDeviceShaderReplicatedCompositesFeaturesEXT rep{VK_STRUCTURE_TYPE_PHYSICAL_DEVICE_SHADER_REPLICATED_COMPOSITES_FEATURES_EXT};
        f.pNext = &v11; v11.pNext = &v12; v12.pNext = &v13;
        v13.pNext = &tensor; tensor.pNext = &graph;
        if (mask & 2) graph.pNext = &flow;
        if (has("VK_EXT_shader_replicated_composites")) {
            enable.push_back("VK_EXT_shader_replicated_composites");
            rep.pNext = graph.pNext; graph.pNext = &rep;
        }
        vkGetPhysicalDeviceFeatures2(gpu, &f);
        if (!graph.dataGraph || !graph.dataGraphShaderModule || !tensor.tensors ||
            !v12.shaderInt8 || !v12.vulkanMemoryModel || !v12.vulkanMemoryModelDeviceScope ||
            !v13.synchronization2 || !f.features.shaderInt16 || !v12.storageBuffer8BitAccess ||
            !f.features.fragmentStoresAndAtomics) throw std::runtime_error("shader/graph features");
        if ((mask & 2) && !flow.dataGraphOpticalFlow) throw std::runtime_error("optical flow");
        vkGetPhysicalDeviceQueueFamilyProperties(gpu, &n, nullptr);
        std::vector<VkQueueFamilyProperties> queues(n);
        vkGetPhysicalDeviceQueueFamilyProperties(gpu, &n, queues.data());
        constexpr auto bits = VK_QUEUE_GRAPHICS_BIT | VK_QUEUE_COMPUTE_BIT | VK_QUEUE_DATA_GRAPH_BIT_ARM;
        for (uint32_t i = 0; i < n; ++i)
            if ((queues[i].queueFlags & bits) == bits) { family = i; break; }
        if (family == UINT32_MAX) throw std::runtime_error("graph queue");
        float priority = 0.5f;
        VkDeviceQueueCreateInfo qc{VK_STRUCTURE_TYPE_DEVICE_QUEUE_CREATE_INFO};
        qc.queueFamilyIndex = family; qc.queueCount = 1; qc.pQueuePriorities = &priority;
        VkDeviceCreateInfo dc{VK_STRUCTURE_TYPE_DEVICE_CREATE_INFO};
        dc.queueCreateInfoCount = 1; dc.pQueueCreateInfos = &qc;
        dc.enabledExtensionCount = enable.size(); dc.ppEnabledExtensionNames = enable.data();
        dc.pNext = &f;
        VK_OK(vkCreateDevice(gpu, &dc, nullptr, &device));
        vkGetDeviceQueue(device, family, 0, &queue);
        vkGetPhysicalDeviceMemoryProperties(gpu, &memory);
        backend.header.type = FFX_API_CREATE_CONTEXT_DESC_TYPE_BACKEND_VK;
        backend.vkInstance = instance; backend.vkPhysicalDevice = gpu; backend.vkDevice = device;
        backend.vkDeviceProcAddr = vkGetDeviceProcAddr;
        backend.vkGetInstanceProcAddr = vkGetInstanceProcAddr;
    }
};

struct Test {
    Device &d;
    VkDevice dev;
    bool fg;
    uint32_t w, h;
    VkImage image[4]{};
    VkDeviceMemory mem[5]{};
    VkBuffer buffer{};
    VkCommandPool pool{};
    VkCommandBuffer cmd{};
    ffxContext ctx{};
    ffxApiCreateContextDescNss ns{};
    ffxApiCreateContextDescFrameGeneration fs{};
    FfxApiResource res[4]{};
    uint32_t *mapped = nullptr;
    Test(Device &d, bool fg) : d(d), dev(d.device), fg(fg), w(fg ? W : W/2), h(fg ? H : H/2) {}
    ~Test() {
        if (pool) vkDestroyCommandPool(dev, pool, nullptr);
        if (ctx) ffxDestroyContext(&ctx, nullptr);
        if (mapped) vkUnmapMemory(dev, mem[4]);
        if (buffer) vkDestroyBuffer(dev, buffer, nullptr);
        for (auto i : image) if (i) vkDestroyImage(dev, i, nullptr);
        for (auto m : mem) if (m) vkFreeMemory(dev, m, nullptr);
    }
    void alloc(int i, VkMemoryRequirements req, VkMemoryPropertyFlags flags) {
        VkMemoryAllocateInfo ai{VK_STRUCTURE_TYPE_MEMORY_ALLOCATE_INFO};
        ai.memoryTypeIndex = d.type(req.memoryTypeBits, flags); ai.allocationSize = req.size;
        VK_OK(vkAllocateMemory(dev, &ai, nullptr, &mem[i]));
    }
    void setup() {
        VkCommandPoolCreateInfo pc{VK_STRUCTURE_TYPE_COMMAND_POOL_CREATE_INFO};
        pc.queueFamilyIndex = d.family;
        VK_OK(vkCreateCommandPool(dev, &pc, nullptr, &pool));
        VkCommandBufferAllocateInfo ca{VK_STRUCTURE_TYPE_COMMAND_BUFFER_ALLOCATE_INFO};
        ca.commandPool = pool; ca.commandBufferCount = 1;
        VK_OK(vkAllocateCommandBuffers(dev, &ca, &cmd));
        VkMemoryRequirements req{};
        VkBufferCreateInfo bi{VK_STRUCTURE_TYPE_BUFFER_CREATE_INFO};
        bi.size = bytes * 2; bi.usage = VK_BUFFER_USAGE_TRANSFER_SRC_BIT | VK_BUFFER_USAGE_TRANSFER_DST_BIT;
        VK_OK(vkCreateBuffer(dev, &bi, nullptr, &buffer));
        vkGetBufferMemoryRequirements(dev, buffer, &req);
        alloc(4, req, VK_MEMORY_PROPERTY_HOST_VISIBLE_BIT | VK_MEMORY_PROPERTY_HOST_COHERENT_BIT);
        VK_OK(vkBindBufferMemory(dev, buffer, mem[4], 0));
        void *ptr = nullptr;
        VK_OK(vkMapMemory(dev, mem[4], 0, bi.size, 0, &ptr));
        mapped = static_cast<uint32_t *>(ptr);
        for (int i = 0; i < 4; i++) {
            VkImageCreateInfo ci{VK_STRUCTURE_TYPE_IMAGE_CREATE_INFO};
            ci.imageType = VK_IMAGE_TYPE_2D;
            ci.format = i == 1 ? VK_FORMAT_R32_SFLOAT : i == 2 ? VK_FORMAT_R16G16_SFLOAT :
                fg ? VK_FORMAT_R8G8B8A8_UNORM : VK_FORMAT_B10G11R11_UFLOAT_PACK32;
            ci.extent = {i == 3 ? W : w, i == 3 ? H : h, 1};
            ci.mipLevels = ci.arrayLayers = 1; ci.samples = VK_SAMPLE_COUNT_1_BIT;
            ci.usage = VK_IMAGE_USAGE_SAMPLED_BIT | VK_IMAGE_USAGE_TRANSFER_DST_BIT | VK_IMAGE_USAGE_TRANSFER_SRC_BIT;
            if (i == 3) ci.usage |= VK_IMAGE_USAGE_COLOR_ATTACHMENT_BIT;
            VK_OK(vkCreateImage(dev, &ci, nullptr, &image[i]));
            vkGetImageMemoryRequirements(dev, image[i], &req);
            alloc(i, req, VK_MEMORY_PROPERTY_DEVICE_LOCAL_BIT);
            VK_OK(vkBindImageMemory(dev, image[i], mem[i], 0));
            auto &r = res[i];
            r.resource = image[i];
            r.description.type = FFX_API_RESOURCE_TYPE_TEXTURE2D;
            r.description.format = i == 1 ? FFX_API_SURFACE_FORMAT_R32_FLOAT : i == 2 ? FFX_API_SURFACE_FORMAT_R16G16_FLOAT :
                fg ? FFX_API_SURFACE_FORMAT_R8G8B8A8_UNORM : FFX_API_SURFACE_FORMAT_R11G11B10_FLOAT;
            r.description.width = ci.extent.width; r.description.height = ci.extent.height;
            r.description.depth = r.description.mipCount = 1;
            r.description.usage = i == 3 ? FFX_API_RESOURCE_USAGE_RENDERTARGET : FFX_API_RESOURCE_USAGE_READ_ONLY;
            r.state = i == 3 ? FFX_API_RESOURCE_STATE_RENDER_TARGET : FFX_API_RESOURCE_STATE_PIXEL_COMPUTE_READ;
        }
        ffxCreateContextDescHeader *header;
        if (fg) {
            fs.header.type = FFX_API_CREATE_CONTEXT_DESC_TYPE_FRAMEGENERATION;
            fs.flags = FFX_API_FG_CONTEXT_FLAG_MANAGE_PREVIOUS_COLOR | FFX_API_FG_CONTEXT_FLAG_MANAGE_PREVIOUS_DEPTH |
                       FFX_API_FG_CONTEXT_FLAG_DISABLE_16BIT;
            fs.displaySize = fs.renderSize = fs.mvDepthSize = {W,H};
            fs.backBufferFormat = res[0].description.format;
            fs.initialViewProjection[0] = fs.initialViewProjection[5] =
                fs.initialViewProjection[10] = fs.initialViewProjection[15] = 1;
            header = &fs.header;
        } else {
            ns.header.type = FFX_API_CREATE_CONTEXT_DESC_TYPE_NSS;
            ns.flags = FFX_API_NSS_CONTEXT_FLAG_QUANTIZED | FFX_API_NSS_CONTEXT_FLAG_MANAGE_HISTORY |
                       FFX_API_NSS_CONTEXT_FLAG_DISABLE_16BIT;
            ns.qualityMode = FFX_API_NSS_SHADER_QUALITY_MODE_PERFORMANCE;
            ns.maxRenderSize = {w,h}; ns.maxUpscaleSize = {W,H};
            header = &ns.header;
        }
        header->pNext = &d.backend.header;
        check(ffxCreateContext(&ctx, header, nullptr), "ffxCreateContext");
        if (fg) {
            ffxApiConfigureDescFrameGeneration c{};
            c.header.type = FFX_API_CONFIGURE_DESC_TYPE_FRAMEGENERATION;
            c.frameGenerationEnabled = true;
            c.flags = FFX_API_FG_DISPATCH_FLAG_NO_SWAPCHAIN_CONTEXT_NOTIFY;
            check(ffxConfigure(&ctx, &c.header), "ffxConfigure");
        }
    }

    void barrier(int i, VkImageLayout before, VkImageLayout after) {
        VkImageMemoryBarrier b{VK_STRUCTURE_TYPE_IMAGE_MEMORY_BARRIER};
        b.image = image[i]; b.oldLayout = before; b.newLayout = after;
        b.srcQueueFamilyIndex = b.dstQueueFamilyIndex = VK_QUEUE_FAMILY_IGNORED;
        b.srcAccessMask = before == VK_IMAGE_LAYOUT_UNDEFINED ? 0 : VK_ACCESS_MEMORY_WRITE_BIT;
        b.dstAccessMask = VK_ACCESS_MEMORY_READ_BIT | VK_ACCESS_MEMORY_WRITE_BIT;
        b.subresourceRange = {VK_IMAGE_ASPECT_COLOR_BIT,0,1,0,1};
        vkCmdPipelineBarrier(cmd, VK_PIPELINE_STAGE_ALL_COMMANDS_BIT, VK_PIPELINE_STAGE_ALL_COMMANDS_BIT,
                             0,0,nullptr,0,nullptr,1,&b);
    }
    void dispatch(int frame) {
        if (!fg) {
            ffxApiDispatchDescNss n{};
            n.header.type = FFX_API_DISPATCH_DESC_TYPE_NSS;
            n.commandList = cmd; n.color = res[0]; n.depth = res[1]; n.motionVectors = res[2]; n.output = res[3];
            n.renderSize = {w,h}; n.upscaleSize = {W,H}; n.motionVectorScale = {float(w),float(h)};
            n.cameraNear = 0.1f; n.cameraFar = 100.f; n.cameraFovAngleVertical = 1.f;
            n.exposure = 1.f; n.frameTimeDelta = 33.f; n.reset = !frame;
            check(ffxDispatch(&ctx, &n.header), "ffxDispatch");
            return;
        }
        ffxApiDispatchDescFrameGenerationPrepare p{};
        p.header.type = FFX_API_DISPATCH_DESC_TYPE_FRAMEGENERATION_PREPARE;
        p.frameID = frame; p.commandList = cmd;
        p.depth = res[1]; p.motionVectors = res[2];
        p.motionVectorScale = {float(w),float(h)};
        p.mvSimilarityThreshold = .25f; p.mvSimilarityNoiseThreshold = .125f;
        p.mvSimilarityRelativeThreshold = .002f;
        p.frameTimeDelta = 33.f; p.cameraNear = .1f; p.cameraFar = 100.f; p.cameraFovAngleVertical = 1.f;
        memcpy(p.viewProjection, fs.initialViewProjection, sizeof(p.viewProjection));
        check(ffxDispatch(&ctx, &p.header), "prepare");
        ffxApiDispatchDescFrameGeneration f{};
        f.header.type = FFX_API_DISPATCH_DESC_TYPE_FRAMEGENERATION;
        f.frameID = frame; f.commandList = cmd; f.reset = !frame;
        f.numGeneratedFrames = 1; f.presentColor = res[0]; f.outputs[0] = res[3];
        check(ffxDispatch(&ctx, &f.header), "ffxDispatch");
    }
    uint32_t draw(int frame) {
        VK_OK(vkResetCommandPool(dev, pool, 0));
        VkCommandBufferBeginInfo begin{VK_STRUCTURE_TYPE_COMMAND_BUFFER_BEGIN_INFO};
        VK_OK(vkBeginCommandBuffer(cmd, &begin));
        // A red/green edge moving 8 pixels right. Blue is the unwritten sentinel.
        for (uint32_t i = 0; i < w*h; ++i) {
            bool red = i % w < w/2 + frame*8;
            mapped[i] = fg ? (red ? 0xff0000ffu : 0xff00ff00u) : (red ? 960u : 960u << 11);
        }
        VkBufferImageCopy copy{};
        copy.imageSubresource = {VK_IMAGE_ASPECT_COLOR_BIT,0,0,1};
        copy.imageExtent = {w,h,1};
        for (int i = 0; i < 4; i++) {
            barrier(i, VK_IMAGE_LAYOUT_UNDEFINED, VK_IMAGE_LAYOUT_TRANSFER_DST_OPTIMAL);
            if (i == 0) {
                vkCmdCopyBufferToImage(cmd, buffer, image[i], VK_IMAGE_LAYOUT_TRANSFER_DST_OPTIMAL, 1, &copy);
            } else {
                VkClearColorValue color{};
                if (i == 1) color.float32[0] = .5f;
                if (i == 2 && frame) color.float32[0] = -8.f/w;
                if (i == 3) color.float32[2] = 1.f;
                VkImageSubresourceRange range{VK_IMAGE_ASPECT_COLOR_BIT,0,1,0,1};
                vkCmdClearColorImage(cmd, image[i], VK_IMAGE_LAYOUT_TRANSFER_DST_OPTIMAL, &color, 1, &range);
            }
            barrier(i, VK_IMAGE_LAYOUT_TRANSFER_DST_OPTIMAL, i == 3 ?
                    VK_IMAGE_LAYOUT_COLOR_ATTACHMENT_OPTIMAL : VK_IMAGE_LAYOUT_SHADER_READ_ONLY_OPTIMAL);
        }
        dispatch(frame);
        barrier(3, VK_IMAGE_LAYOUT_COLOR_ATTACHMENT_OPTIMAL, VK_IMAGE_LAYOUT_TRANSFER_SRC_OPTIMAL);
        copy.imageExtent = {W,H,1}; copy.bufferOffset = bytes;
        vkCmdCopyImageToBuffer(cmd, image[3], VK_IMAGE_LAYOUT_TRANSFER_SRC_OPTIMAL, buffer, 1, &copy);
        VkMemoryBarrier mb{VK_STRUCTURE_TYPE_MEMORY_BARRIER};
        mb.srcAccessMask = VK_ACCESS_TRANSFER_WRITE_BIT; mb.dstAccessMask = VK_ACCESS_HOST_READ_BIT;
        vkCmdPipelineBarrier(cmd, VK_PIPELINE_STAGE_TRANSFER_BIT, VK_PIPELINE_STAGE_HOST_BIT,
                             0,1,&mb,0,nullptr,0,nullptr);
        VK_OK(vkEndCommandBuffer(cmd));
        VkSubmitInfo submit{VK_STRUCTURE_TYPE_SUBMIT_INFO};
        submit.commandBufferCount = 1; submit.pCommandBuffers = &cmd;
        VK_OK(vkQueueSubmit(d.queue, 1, &submit, VK_NULL_HANDLE));
        VK_OK(vkQueueWaitIdle(d.queue));
        auto *pixels = mapped + W*H;
        uint32_t good = 0, edge = 0;
        for (uint32_t i = 0; i < W*H; i++) {
            auto px = pixels[i];
            uint32_t r = fg ? px & 255 : px & 2047;
            uint32_t g = fg ? (px >> 8) & 255 : (px >> 11) & 2047;
            if (!fg && (r >= 1984 || g >= 1984 || (px >> 22) >= 992)) throw std::runtime_error("NaN/Inf");
            if (i % W < W/4 && r > g) good++;
            if (i % W >= 3*W/4 && g > r) good++;
            if (r > g) edge++;
        }
        if (good < W*H*45/100) throw std::runtime_error("读回颜色异常");
        return (edge + H/2)/H;
    }
};
void run(int mask) {
    Device d;
    try {
        d.setup(mask);
        for (int bit : {1,2}) {
            if (!(bit & mask)) continue;
            d.results += bit == 1 ? "\nNSS " : "\nNFRU ";
            try {
                Test test(d, bit == 2);
                report(d.results + "创建模型");
                test.setup();
                report(d.results + "首帧派发");
                auto x = test.draw(0);
                report(d.results + "第二帧派发");
                auto y = test.draw(1);
                d.results += "已读回，边缘 " + to_string(x) + " → " + to_string(y);
                if (bit == 2) d.results += (y > x && y < x+8) ? "（中间位置）" : "（插值未确认）";
            } catch (const std::exception &e) {
                d.results += e.what();
            }
        }
    } catch (const std::exception &e) {
        d.results += string("\n") + e.what();
    }
    report(d.results + "\n测试结束 · 重启应用可重测");
}
} // namespace

extern "C" __attribute__((visibility("default"))) void jh_ml_run(int mask, char *out, size_t size) {
    std::lock_guard<std::mutex> guard(lock);
    if (!started && (mask & 3)) {
        started = true;
        status = "正在查询 Arm SDK";
        try {
            std::thread(run, mask & 3).detach();
        } catch (const std::exception &e) {
            status = e.what();
        }
    }
    snprintf(out, size, "%s", status.c_str());
}
