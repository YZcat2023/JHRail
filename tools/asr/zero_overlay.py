"""Vulkan hooks for ZeroFG. Only applied to --control --zero-test."""
from pathlib import Path


def apply(edit, root):
    driver = "drivers/vulkan/rendering_device_driver_vulkan.cpp"
    # Use the final internal_size chosen by RendererViewport, not an estimate
    # from the screen size. Offscreen subviewports must never override it.
    viewport = "servers/rendering/renderer_viewport.cpp"
    edit(viewport, '#include "renderer_viewport.h"', '#include "renderer_viewport.h"\nextern void jh_zero_main_extent(int, int);')
    anchor = "// render standard mono camera\n\t\t\t_draw_viewport(vp);"
    edit(viewport, anchor, anchor + """
            if (vp->viewport_to_screen == DisplayServerEnums::MAIN_WINDOW_ID &&
                    vp->internal_size.x > 0 && vp->internal_size.y > 0) {
                jh_zero_main_extent(vp->internal_size.x, vp->internal_size.y);
            }""")
    ctx = "drivers/vulkan/rendering_context_driver_vulkan.cpp"
    bind = "core/core_bind.cpp"
    (root / "drivers/vulkan/zero_api.h").write_bytes(Path(__file__).with_name("zero_api.h").read_bytes())
    edit(ctx, "app_info.apiVersion = application_api_version;", """app_info.apiVersion = instance_api_version >= VK_API_VERSION_1_3 ? VK_API_VERSION_1_3 : application_api_version;
    if (app_info.apiVersion >= VK_API_VERSION_1_3) setenv("JH_ZERO_API", "13", 1);""")
    edit(bind, "namespace CoreBind {", "#include <dlfcn.h>\nnamespace CoreBind {")
    anchor = "void OS::_bind_methods() {"
    edit(bind, anchor, r"""
static String jh_zerofg(int mode) {
    static auto lib = dlopen("libjh_zerofg.so", RTLD_NOW | RTLD_LOCAL);
    using Fn = void (*)(int, char *, size_t);
    static auto control = lib ? reinterpret_cast<Fn>(dlsym(lib, "jh_zero_control")) : nullptr;
    if (!control) return "ZeroFG: load error";
    char buffer[384] = {};
    control(mode, buffer, sizeof(buffer));
    return String::utf8(buffer);
}
void OS::_bind_methods() {
    ClassDB::bind_static_method("OS", D_METHOD("jh_zerofg", "mode"), &jh_zerofg);""")
    anchor = '#define ARRAY_SIZE(a) std_size(a)'
    edit(driver, anchor, r"""
#include "zero_api.h"
#include <atomic>
static std::atomic<uint64_t> jh_size{0};
static std::atomic<uint32_t> jh_priority_family{UINT32_MAX};
void jh_zero_main_extent(int w, int h) {
    uint64_t packed = (uint64_t(w) << 32) | uint32_t(h);
    if (jh_size.exchange(packed) != packed)
        print_verbose(vformat("jh_zero_main_extent %d x %d", w, h));
}
#include <dlfcn.h>
static bool jh_zero(JhZeroCall &call) {
    static auto lib = dlopen("libjh_zerofg.so", RTLD_NOW | RTLD_LOCAL);
    static auto fn = lib ? reinterpret_cast<bool (*)(JhZeroCall *)>(dlsym(lib, "jh_zero_present_v5")) : nullptr;
    return fn && fn(&call);
}
static void jh_pace(VkDevice device, VkSwapchainKHR chain, uint64_t refresh, uint32_t multiplier) {
    const int cap = Engine::get_singleton()->get_max_fps();
    uint64_t interval = cap > 0 ? 1000000000ULL / (uint64_t(cap) * multiplier) : 0;
    SwappyVk_setSwapIntervalNS(device, chain, MAX(refresh, interval));
}
""" + anchor)
    anchor = "VkDeviceCreateInfo create_info = {};"
    edit(driver, anchor, """VkPhysicalDeviceSynchronization2Features jh_sync{};
    if (getenv("JH_ZERO_API") && physical_device_properties.apiVersion >= VK_API_VERSION_1_3 &&
            context_driver->functions_get().GetPhysicalDeviceFeatures2) {
        VkPhysicalDeviceFeatures2 query{};
        query.sType = VK_STRUCTURE_TYPE_PHYSICAL_DEVICE_FEATURES_2;
        query.pNext = &jh_sync;
        jh_sync.sType = VK_STRUCTURE_TYPE_PHYSICAL_DEVICE_SYNCHRONIZATION_2_FEATURES;
        context_driver->functions_get().GetPhysicalDeviceFeatures2(physical_device, &query);
        if (jh_sync.synchronization2 && requested_device_features.shaderStorageImageExtendedFormats) {
            jh_sync.pNext = create_info_next;
            create_info_next = &jh_sync;
            setenv("JH_ZERO_DEVICE", "ready", 1);
        }
    }
    """ + anchor)
    anchor = "_register_requested_device_extension(VK_KHR_SWAPCHAIN_EXTENSION_NAME, true);"
    edit(driver, anchor, anchor + """
    _register_requested_device_extension(VK_GOOGLE_DISPLAY_TIMING_EXTENSION_NAME, false);
    if (getenv("JH_ZERO_API")) {
        VkPhysicalDeviceProperties jh_props{};
        vkGetPhysicalDeviceProperties(physical_device, &jh_props);
        if (jh_props.apiVersion >= VK_API_VERSION_1_3) {
            _register_requested_device_extension(VK_KHR_GLOBAL_PRIORITY_EXTENSION_NAME, false);
        }
    }""")
    anchor = "VkResult err = vkCreateDevice(physical_device, &create_info, VKC::get_allocation_callbacks(VK_OBJECT_TYPE_DEVICE), &vk_device);"
    edit(driver, anchor, Path(__file__).with_name("zero_priority.inc").read_text(encoding="utf8"))
    anchor = "uint32_t desired_swapchain_images = MAX(p_desired_framebuffer_count, surface_capabilities.minImageCount);"
    edit(driver, anchor, anchor + """
    // Three generated frames and one following real can overlap. Godot clamps this to maxImageCount.
    if (getenv("JH_ZERO_DEVICE")) {
        desired_swapchain_images = MAX(desired_swapchain_images, surface_capabilities.minImageCount + 4u);
        present_mode = VK_PRESENT_MODE_FIFO_KHR;
    }""")
    anchor = "swap_create_info.imageUsage = VK_IMAGE_USAGE_COLOR_ATTACHMENT_BIT;"
    edit(driver, anchor, anchor + """
    const VkImageUsageFlags jh_transfer = VK_IMAGE_USAGE_TRANSFER_SRC_BIT | VK_IMAGE_USAGE_TRANSFER_DST_BIT;
    const bool jh_capable = getenv("JH_ZERO_DEVICE") && (surface_capabilities.supportedUsageFlags & jh_transfer) == jh_transfer;
    if (jh_capable) swap_create_info.imageUsage |= jh_transfer;""")
    anchor = "err = device_functions.GetSwapchainImagesKHR(vk_device, swap_chain->vk_swapchain, &image_count, nullptr);"
    edit(driver, anchor, """JhZeroCall jh{};
    jh.chain = swap_chain->vk_swapchain;
    jh.device = vk_device;
    jh.gpu = physical_device;
    jh.instance = context_driver->instance_get();
    jh.extent = extent;
    jh.minimum_images = surface_capabilities.minImageCount;
    jh.display_timing = enabled_device_extension_names.has(VK_GOOGLE_DISPLAY_TIMING_EXTENSION_NAME);
    jh.direct = device_functions.QueuePresentKHR;
    jh.format = swap_chain->format;
    jh.supported = jh_capable;
    jh.fp16 = shader_capabilities.shader_float16_is_supported;
    jh_zero(jh);
    """ + anchor)
    anchor = "void RenderingDeviceDriverVulkan::_swap_chain_release(SwapChain *swap_chain) {"
    edit(driver, anchor, anchor + """
    if (swap_chain->vk_swapchain) {
        JhZeroCall jh{};
        jh.chain = swap_chain->vk_swapchain;
        jh_zero(jh);
    }""")
    anchor = "err = device_functions.AcquireNextImageKHR(vk_device, swap_chain->vk_swapchain, UINT64_MAX, semaphore,"
    edit(driver, anchor, """JhZeroCall pending{};
    pending.chain = swap_chain->vk_swapchain;
    pending.before_acquire = true;
    if (jh_zero(pending)) {
        err = pending.result;
    } else {
        """ + anchor)
    anchor = "semaphore, VK_NULL_HANDLE, &swap_chain->image_index);"
    edit(driver, anchor, anchor + "\n    }")
    start = "device_queue.submit_mutex.lock();\n#if defined(SWAPPY_FRAME_PACING_ENABLED)"
    edit(driver, start, """device_queue.submit_mutex.lock();
        JhZeroCall jh{};
        if (swapchains.size() == 1 && (queue_family_properties[command_queue->queue_family].queueFlags & VK_QUEUE_COMPUTE_BIT)) {
            jh.chain = swapchains[0];
            jh.queue = device_queue.queue;
            jh.family = command_queue->queue_family;
            jh.high_priority = jh.family == jh_priority_family.load();
            const uint64_t dims = jh_size.load();
            jh.internal = {uint32_t(dims >> 32), uint32_t(dims)};
            jh.queue_mutex = &device_queue.submit_mutex;
            jh.queue_lock = [](void *ptr, bool lock) {
                auto *mutex = static_cast<BinaryMutex *>(ptr);
                if (lock) mutex->lock(); else mutex->unlock();
            };
            jh.present = &present_info;
            jh.submit = device_functions.QueuePresentKHR;
            if (swappy_frame_pacer_enable) {
                jh.submit = SwappyVk_queuePresent;
                jh.pace = jh_pace;
                jh.refresh = ((SwapChain *)p_swap_chains[0].id)->refresh_duration;
            }
        }
        // A retiring worker may still need the submission mutex.
        bool handled = false;
        if (jh.present) {
            device_queue.submit_mutex.unlock();
            handled = jh_zero(jh);
            device_queue.submit_mutex.lock();
        }
        if (handled) {
            err = jh.result;
        } else
#if defined(SWAPPY_FRAME_PACING_ENABLED)""")
