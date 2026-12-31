"""Vulkan hooks for ZeroFG. Only applied to --control --zero-test."""
from pathlib import Path


def apply(edit, root):
    driver = "drivers/vulkan/rendering_device_driver_vulkan.cpp"
    jni = "platform/android/java_godot_lib_jni.cpp"
    here = Path(__file__).parent
    boot = (here / "android_boot.inc").read_text(encoding="utf8").replace(
        '#include "boot_policy.h"', (here / "boot_policy.h").read_text(encoding="utf8").replace("#pragma once", ""))
    anchor = "static GodotIOJavaWrapper *godot_io_java = nullptr;"
    edit(jni, anchor, anchor + "\n" + boot)
    anchor = "Thread::release_main_thread(); // setup2 will be called from another thread."
    edit(jni, anchor, "jh_boot::begin(env);\n\t" + anchor)
    anchor = "if (Main::setup2(false) != OK) {"
    edit(jni, anchor, anchor + "\n\t\t\tjh_graphics_boot(7, 0);")
    edit(jni, "static void _terminate(JNIEnv *env, bool p_restart = false) {",
         "static void _terminate(JNIEnv *env, bool p_restart = false) {\n\tjh_graphics_boot(5, 0);")
    for event, paused in (("Paused", "true"), ("Resumed", "false")):
        anchor = f"Java_org_godotengine_godot_GodotLib_onRenderer{event}(JNIEnv *env, jclass clazz) {{"
        edit(jni, anchor, anchor + "\n\tjh_boot::pause(" + paused + ");")
    anchor = "rendering_driver_chosen = RenderingServer::get_singleton()->get_current_rendering_driver_name();"
    edit(jni, anchor, anchor + '\n\t\tif (rendering_driver_chosen == "opengl3") jh_graphics_boot(10, 0);')
    # Use the final internal_size chosen by RendererViewport, not an estimate
    # from the screen size. Offscreen subviewports must never override it.
    viewport = "servers/rendering/renderer_viewport.cpp"
    edit(viewport, '#include "renderer_viewport.h"', """#include "renderer_viewport.h"
#include <atomic>
extern void jh_zero_main_extent(int, int);
std::atomic<bool> jh_sgsr_enabled{false};
std::atomic<uint64_t> jh_sgsr_extent{0};
thread_local bool jh_sgsr_main = false;
thread_local uint64_t jh_sgsr_draw = 0;""")
    anchor = "// render standard mono camera\n\t\t\t_draw_viewport(vp);"
    edit(viewport, anchor, """
            const bool jh_main = vp->viewport_to_screen == DisplayServerEnums::MAIN_WINDOW_ID;
            jh_sgsr_main = jh_main && jh_sgsr_enabled.load();
            jh_sgsr_draw = 0;
            _draw_viewport(vp);
            jh_sgsr_main = false;
            if (jh_main) {
                jh_sgsr_extent.store(jh_sgsr_draw);
                if (vp->internal_size.x > 0 && vp->internal_size.y > 0)
                    jh_zero_main_extent(vp->internal_size.x, vp->internal_size.y);
            }""")
    import zero_canvas
    zero_canvas.apply(edit, viewport)
    # Route the internal tonemapped scene through the existing scaling pass
    # before Canvas/UI. Do not resample the composed swapchain for real frames.
    rd = "servers/rendering/renderer_rd/"
    scene = rd + "renderer_scene_render_rd.cpp"
    edit(scene, '#include "renderer_scene_render_rd.h"', """#include "renderer_scene_render_rd.h"
extern thread_local bool jh_sgsr_main;
thread_local bool jh_sgsr_copy = false;""")
    anchor = "bool using_scaling_pass = spatial_upscaler ||"
    edit(scene, anchor, """const bool jh_upscale = jh_sgsr_main && !can_use_storage && can_use_effects &&
            rb->get_view_count() == 1 && scale_mode == RSE::VIEWPORT_SCALING_3D_MODE_BILINEAR &&
            rb->get_internal_size().x < target_size.x && rb->get_internal_size().y < target_size.y;
    bool using_scaling_pass = jh_upscale || spatial_upscaler ||""")
    # The mobile color format only needs raster + sampling usage. Do not
    # require storage-image support for the additional tonemapped texture.
    anchor = 'dest_fb_format, RD::TEXTURE_USAGE_SAMPLING_BIT | RD::TEXTURE_USAGE_STORAGE_BIT | RD::TEXTURE_USAGE_COLOR_ATTACHMENT_BIT, RD::TEXTURE_SAMPLES_1, color_size'
    edit(scene, anchor, anchor.replace("RD::TEXTURE_USAGE_STORAGE_BIT", "(jh_upscale ? 0u : uint32_t(RD::TEXTURE_USAGE_STORAGE_BIT))"))
    anchor = "copy_effects->copy_to_fb_rect(source_texture, dest_fb, Rect2i(Point2i(), rb->get_target_size()), false, false, false, false, RID(), rb->get_view_count() > 1, false, false, false, Rect2(), 1.0, scale_mode != RSE::VIEWPORT_SCALING_3D_MODE_NEAREST);"
    edit(scene, anchor, """jh_sgsr_copy = jh_upscale;
            """ + anchor + """
            jh_sgsr_copy = false;""")
    copy = rd + "effects/copy_effects.cpp"
    edit(copy, '#include "copy_effects.h"', """#include "copy_effects.h"
extern thread_local bool jh_sgsr_copy;
extern thread_local uint64_t jh_sgsr_draw;""")
    anchor = "if (p_force_luminance) {\n\t\tcopy_to_fb.push_constant.flags |= COPY_TO_FB_FLAG_FORCE_LUMINANCE;"
    edit(copy, anchor, """if (jh_sgsr_copy) copy_to_fb.push_constant.flags |= 1u << 9;
    """ + anchor)
    # Record dimensions at the bound scaling draw, not at toggle time.
    start = "if (p_secondary.is_valid()) {\n\t\t// TODO may need to do this differently when reading from depth buffer for multiview"
    edit(copy, start, """if (jh_sgsr_copy) {
        const auto src = RD::get_singleton()->texture_get_format(p_source_rd_texture);
        jh_sgsr_draw = (uint64_t(src.width) << 48) | (uint64_t(src.height) << 32) |
                (uint64_t(p_rect.size.x) << 16) | uint32_t(p_rect.size.y);
    }
    """ + start)
    shader = rd + "shaders/effects/copy_to_fb.glsl"
    anchor = "vec3 linear_to_srgb(vec3 color) {"
    edit(shader, anchor, Path(__file__).with_name("sgsr1.glsl").read_text(encoding="utf8") + "\n" + anchor)
    anchor = "vec4 color = textureLod(source_color, uv, 0.0);\n#ifdef MODE_TWO_SOURCES\n\tcolor +="
    edit(shader, anchor, """vec4 color = textureLod(source_color, uv, 0.0);
    if ((params.flags & (1u << 9)) != 0u) color.rgb = sgsr1(source_color, uv);
#ifdef MODE_TWO_SOURCES
    color +=""")
    ctx = "drivers/vulkan/rendering_context_driver_vulkan.cpp"
    bind = "core/core_bind.cpp"
    (root / "drivers/vulkan/zero_api.h").write_bytes(Path(__file__).with_name("zero_api.h").read_bytes())
    edit(ctx, "app_info.apiVersion = application_api_version;", """extern int jh_graphics_boot(int, int);
    unsetenv("JH_ZERO_API");
    app_info.apiVersion = jh_graphics_boot(2, 4) && instance_api_version >= VK_API_VERSION_1_3 ? VK_API_VERSION_1_3 : application_api_version;
    if (app_info.apiVersion >= VK_API_VERSION_1_3) setenv("JH_ZERO_API", "13", 1);
    else if (instance_api_version >= VK_API_VERSION_1_1 && app_info.apiVersion >= VK_API_VERSION_1_1) {
        setenv("JH_ZERO_API", "11", 1);
    }""")
    edit(bind, "namespace CoreBind {", """#include <dlfcn.h>
#include <atomic>
extern std::atomic<bool> jh_sgsr_enabled;
extern std::atomic<uint64_t> jh_sgsr_extent;
extern std::atomic<bool> jh_fg_ready;
extern std::atomic<bool> jh_canvas_requested;
extern int jh_graphics_boot(int, int);
namespace CoreBind {""")
    anchor = "void OS::_bind_methods() {"
    edit(bind, anchor, r"""
static String jh_zerofg(int mode) {
    if (mode == -10) return itos(jh_graphics_boot(0, 0));
    if (mode == -11) return itos(jh_graphics_boot(1, 0));
    if (mode == -12) return itos(jh_fg_ready.load() ? jh_graphics_boot(2, 4) : 0);
    if (mode == 130) return itos(jh_graphics_boot(3, 0));
    if (mode == 133) return itos(jh_graphics_boot(3, 2));
    if (mode == 131) return itos(jh_graphics_boot(5, 0));
    if (mode == 132) return itos(jh_graphics_boot(6, 0));
    if (mode == 100 || mode == 101) {
        jh_sgsr_enabled.store(mode == 101 && !jh_graphics_boot(1, 0));
        return String();
    }
    if (mode == -2) return jh_sgsr_enabled.load() ? "1" : "0";
    if (mode == -4) {
        if (!jh_sgsr_enabled.load()) return String();
        const uint64_t size = jh_sgsr_extent.load();
        if (!size) return "SGSR: bypass";
        return vformat("SGSR 3D %d×%d → %d×%d", int(size >> 48), int((size >> 32) & 65535),
                int((size >> 16) & 65535), int(size & 65535));
    }
    if (!jh_fg_ready.load() || !jh_graphics_boot(2, 4)) {
        if (mode == -3) return "0";
        return String::utf8("0|当前图形路径未启用插帧");
    }
    if (mode >= 2 && mode <= 4) mode = jh_graphics_boot(2, mode);
    if (mode >= 122 && mode <= 124) mode = 120 + jh_graphics_boot(2, mode - 120);
    static auto lib = dlopen(getenv("JH_ZERO_LEGACY") ? "libjh_zerofg11.so" : "libjh_zerofg.so", RTLD_NOW | RTLD_LOCAL);
    using Fn = void (*)(int, char *, size_t);
    static auto control = lib ? reinterpret_cast<Fn>(dlsym(lib, "jh_zero_control")) : nullptr;
    if (!control) return "0|ZeroFG: load error";
    char buffer[384] = {};
    control(mode, buffer, sizeof(buffer));
    if (mode == 0 || mode == 120 || mode == 121) jh_canvas_requested.store(false);
    if ((mode >= 2 && mode <= 4) || (mode >= 122 && mode <= 124)) jh_canvas_requested.store(true);
    return String::utf8(buffer);
}
void OS::_bind_methods() {
    ClassDB::bind_static_method("OS", D_METHOD("jh_zerofg", "mode"), &jh_zerofg);""")
    anchor = '#define ARRAY_SIZE(a) std_size(a)'
    edit(driver, anchor, r"""
#include "zero_api.h"
#include <atomic>
static thread_local JhZeroCall jh_planes{};
void jh_publish_canvas(uint64_t image, uint64_t view, uint32_t w, uint32_t h, uint32_t rotation) {
    jh_planes.scene = (VkImage)image;
    jh_planes.canvas = (VkImageView)view;
    jh_planes.logical = {w,h};
    jh_planes.rotation = rotation;
}
static void jh_take_canvas(JhZeroCall &call) {
    call.scene = jh_planes.scene;
    call.canvas = jh_planes.canvas;
    call.logical = jh_planes.logical;
    call.rotation = jh_planes.rotation;
    jh_planes = {};
}
extern std::atomic<uint64_t> jh_sgsr_extent;
extern int jh_graphics_boot(int, int);
std::atomic<bool> jh_fg_ready{false};
static std::atomic<uint64_t> jh_size{0};
static std::atomic<uint32_t> jh_priority_family{UINT32_MAX};
void jh_zero_main_extent(int w, int h) {
    uint64_t packed = (uint64_t(w) << 32) | uint32_t(h);
    if (jh_size.exchange(packed) != packed)
        print_verbose(vformat("jh_zero_main_extent %d x %d", w, h));
}
#include <dlfcn.h>
static bool jh_zero(JhZeroCall &call) {
    // Do not dlopen on acquire/present if no eligible surface was ever
    // registered. A replacement surface may precede release of its predecessor.
    static std::atomic<bool> registered{false};
    if (call.device) {
        if (!call.supported) return false;
        registered.store(true);
    } else if (!registered.load()) {
        return false;
    }
    static auto lib = dlopen(getenv("JH_ZERO_LEGACY") ? "libjh_zerofg11.so" : "libjh_zerofg.so", RTLD_NOW | RTLD_LOCAL);
    static auto fn = lib ? reinterpret_cast<bool (*)(JhZeroCall *)>(dlsym(lib, "jh_zero_present_v8")) : nullptr;
    return fn && fn(&call);
}
static void jh_pace(VkDevice device, VkSwapchainKHR chain, uint64_t refresh, uint32_t multiplier) {
    const int cap = Engine::get_singleton()->get_max_fps();
    uint64_t interval = cap > 0 ? 1000000000ULL / (uint64_t(cap) * multiplier) : 0;
    SwappyVk_setSwapIntervalNS(device, chain, MAX(refresh, interval));
}
""" + anchor)
    anchor = "VkDeviceCreateInfo create_info = {};"
    edit(driver, anchor, """unsetenv("JH_ZERO_DEVICE");
    unsetenv("JH_ZERO_LEGACY");
    const char *jh_api = getenv("JH_ZERO_API");
    const bool jh_modern = jh_api && strcmp(jh_api, "13") == 0 &&
            physical_device_properties.apiVersion >= VK_API_VERSION_1_3;
    VkPhysicalDeviceSynchronization2Features jh_sync{};
    if (jh_modern &&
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
    } else if (!jh_modern && jh_api && physical_device_properties.apiVersion >= VK_API_VERSION_1_1 &&
            requested_device_features.shaderStorageImageExtendedFormats && jh_graphics_boot(2, 4)) {
        setenv("JH_ZERO_LEGACY", "1", 1);
        setenv("JH_ZERO_DEVICE", "legacy", 1);
    }
    print_line(vformat("ZeroFG Vulkan api=%d instance=%s storage=%d sync2=%d path=%s",
            physical_device_properties.apiVersion, String(jh_api ? jh_api : "off"),
            int(requested_device_features.shaderStorageImageExtendedFormats), int(jh_sync.synchronization2),
            String(getenv("JH_ZERO_DEVICE") ? getenv("JH_ZERO_DEVICE") : "off")));
    """ + anchor)
    anchor = "_register_requested_device_extension(VK_KHR_SWAPCHAIN_EXTENSION_NAME, true);"
    edit(driver, anchor, anchor + """
    if (getenv("JH_ZERO_API")) {
        _register_requested_device_extension(VK_GOOGLE_DISPLAY_TIMING_EXTENSION_NAME, false);
        VkPhysicalDeviceProperties jh_props{};
        vkGetPhysicalDeviceProperties(physical_device, &jh_props);
        if (jh_props.apiVersion >= VK_API_VERSION_1_3) {
            _register_requested_device_extension(VK_KHR_GLOBAL_PRIORITY_EXTENSION_NAME, false);
        }
    }""")
    anchor = "VkResult err = vkCreateDevice(physical_device, &create_info, VKC::get_allocation_callbacks(VK_OBJECT_TYPE_DEVICE), &vk_device);"
    edit(driver, anchor, Path(__file__).with_name("zero_priority.inc").read_text(encoding="utf8"))
    anchor = 'swappy_frame_pacer_enable = GLOBAL_GET("display/window/frame_pacing/android/enable_frame_pacing");'
    edit(driver, anchor, anchor + "\n    if (jh_graphics_boot(0, 0) >= 2) swappy_frame_pacer_enable = false;")
    anchor = "uint32_t desired_swapchain_images = MAX(p_desired_framebuffer_count, surface_capabilities.minImageCount);"
    edit(driver, anchor, anchor + """
    const auto jh_original_mode = present_mode;
    const auto jh_original_count = surface_capabilities.maxImageCount ?
            MIN(desired_swapchain_images, surface_capabilities.maxImageCount) : desired_swapchain_images;
    const VkImageUsageFlags jh_transfer = VK_IMAGE_USAGE_TRANSFER_SRC_BIT | VK_IMAGE_USAGE_TRANSFER_DST_BIT;
    const int jh_limit = jh_graphics_boot(2, 4);
    bool jh_capable = jh_limit && getenv("JH_ZERO_DEVICE") &&
            (surface_capabilities.supportedUsageFlags & jh_transfer) == jh_transfer &&
            (!surface_capabilities.maxImageCount || surface_capabilities.maxImageCount > surface_capabilities.minImageCount);
    if (jh_capable) {
        desired_swapchain_images = MAX(desired_swapchain_images, surface_capabilities.minImageCount + uint32_t(jh_limit));
        present_mode = VK_PRESENT_MODE_FIFO_KHR;
    }""")
    anchor = "swap_create_info.imageUsage = VK_IMAGE_USAGE_COLOR_ATTACHMENT_BIT;"
    edit(driver, anchor, anchor + """
    if (jh_capable) swap_create_info.imageUsage |= jh_transfer;""")
    anchor = "err = device_functions.CreateSwapchainKHR(vk_device, &swap_create_info, VKC::get_allocation_callbacks(VK_OBJECT_TYPE_SWAPCHAIN_KHR), &swap_chain->vk_swapchain);"
    edit(driver, anchor, anchor + """
    if (jh_capable && err != VK_SUCCESS && err != VK_ERROR_DEVICE_LOST &&
            err != VK_ERROR_SURFACE_LOST_KHR && err != VK_ERROR_OUT_OF_DATE_KHR) {
        jh_capable = false;
        swap_create_info.minImageCount = jh_original_count;
        swap_create_info.imageUsage = VK_IMAGE_USAGE_COLOR_ATTACHMENT_BIT;
        swap_create_info.presentMode = jh_original_mode;
        """ + anchor + """
        if (err == VK_SUCCESS) jh_graphics_boot(9, 0);
    }
    jh_fg_ready.store(jh_capable && err == VK_SUCCESS);
    print_line(vformat("ZeroFG swapchain cap=%d transfer=%d min=%d max=%d result=%d ready=%d",
            jh_limit, int((surface_capabilities.supportedUsageFlags & jh_transfer) == jh_transfer),
            surface_capabilities.minImageCount, surface_capabilities.maxImageCount, int(err), int(jh_fg_ready.load())));""")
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
    jh.boot = jh_graphics_boot;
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
            jh_take_canvas(jh);
            jh.queue = device_queue.queue;
            jh.family = command_queue->queue_family;
            jh.sgsr = jh_sgsr_extent.load() != 0;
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
