#include "drivers/vulkan/rendering_device_driver_vulkan.h"
#include "../arm/include/host/ffxm_fsr2.h"
#include "../arm64/include/host/backends/vk/ffxm_vk.h"

// One history per render buffer. Godot owns the four images and schedules
// transitions; Arm owns all intermediate resources and the temporal history.
namespace {
struct JhAsr {
    arm::VkDeviceContext device{};
    arm::FfxmFsr2Context context{};
    void *scratch = nullptr;
    bool ready = false;
    bool first = true;
    bool moving = false;
    unsigned quiet_frames = 0;

    // Per viewport, invalidate exactly once after a transition to rest.
    bool settled(const Transform3D &cur, const Transform3D &prev) {
        const float travel = cur.origin.distance_squared_to(prev.origin);
        const float turn = (cur.basis.get_column(2)-prev.basis.get_column(2)).length_squared()
                         + (cur.basis.get_column(1)-prev.basis.get_column(1)).length_squared();
        if (travel > 0.0001f || turn > 0.000001f) {
            moving = true;
            quiet_frames = 0;
        } else if (moving && travel < 0.000004f && turn < 0.00000004f) {
            if (++quiet_frames >= 2) {
                moving = false;
                print_verbose("ASR: settled history reset");
                return true;
            }
        } else {
            quiet_frames = 0;
        }
        return false;
    }
    Size2i input, output;
    struct Job {
        JhAsr *owner;
        arm::FfxmFsr2DispatchDescription desc{};
    };
    ~JhAsr() {
        if (ready) {
            vkDeviceWaitIdle(device.vkDevice);
            arm::ffxmFsr2ContextDestroy(&context);
        }
        if (scratch) {
            memfree(scratch);
        }
    }
    bool init(Size2i in, Size2i out) {
        using namespace arm;
        input = in;
        output = out;
        RD *rd = RD::get_singleton();
        device.vkDevice = (VkDevice)rd->get_driver_resource(RD::DRIVER_RESOURCE_LOGICAL_DEVICE);
        device.vkPhysicalDevice = (VkPhysicalDevice)rd->get_driver_resource(RD::DRIVER_RESOURCE_PHYSICAL_DEVICE);
        device.vkDeviceProcAddr = vkGetDeviceProcAddr;
        const size_t bytes = ffxmGetScratchMemorySizeVK(device.vkPhysicalDevice, 1);
        if (!bytes) return false;
        scratch = memalloc(bytes);
        if (!scratch) return false;
        memset(scratch, 0, bytes);
        FfxmFsr2ContextDescription info{};
        info.qualityMode = FFXM_FSR2_SHADER_QUALITY_MODE_BALANCED;
        info.flags = FFXM_FSR2_ENABLE_DEPTH_INVERTED | FFXM_FSR2_ENABLE_HIGH_DYNAMIC_RANGE;
        info.maxRenderSize = {uint32_t(in.x), uint32_t(in.y)};
        info.displaySize = {uint32_t(out.x), uint32_t(out.y)};
        if (ffxmGetInterfaceVK(&info.backendInterface, ffxmGetDeviceVK(&device), scratch, bytes, 1) != FFXM_OK) return false;
        ready = ffxmFsr2ContextCreate(&context, &info) == FFXM_OK;
        return ready;
    }
    static void dispatch(RDD *, RDD::CommandBufferID id, void *data) {
        using namespace arm;
        Job *job = static_cast<Job *>(data);
        job->desc.commandList = ffxmGetCommandListVK(RenderingDeviceDriverVulkan::asr_command(id));
        auto result = ffxmFsr2ContextDispatch(&job->owner->context, &job->desc);
        if (result == FFXM_OK && job->owner->first) {
            print_line(vformat("JHRail Arm ASR: Vulkan dispatch OK %s -> %s", job->owner->input, job->owner->output));
            job->owner->first = false;
        }
        memdelete(job);
        ERR_FAIL_COND_MSG(result != FFXM_OK, vformat("ASR dispatch failed: %d", int(result)));
    }
    void queue(RID color, RID depth, RID velocity, RID reactive, RID dst, Vector2 jitter, float near_z, float far_z, float fovy, float dt, bool cut) {
        using namespace arm;
        RD *rd = RD::get_singleton();
        auto image = [rd](RID rid, Size2i size, FfxmSurfaceFormat format, FfxmResourceUsage usage, FfxmResourceStates state) {
            FfxmResourceDescription d{};
            d.type = FFXM_RESOURCE_TYPE_TEXTURE2D;
            d.format = format;
            d.width = size.x;
            d.height = size.y;
            d.depth = d.mipCount = 1;
            d.usage = usage;
            return ffxmGetResourceVK((void *)rd->get_driver_resource(RD::DRIVER_RESOURCE_TEXTURE, rid), d, nullptr, state);
        };
        Job *job = memnew(Job);
        job->owner = this;
        auto &d = job->desc;
        d.color = image(color, input, FFXM_SURFACE_FORMAT_R16G16B16A16_FLOAT, FFXM_RESOURCE_USAGE_READ_ONLY, FFXM_RESOURCE_STATE_PIXEL_COMPUTE_READ);
        d.depth = image(depth, input, FFXM_SURFACE_FORMAT_R32_FLOAT, FFXM_RESOURCE_USAGE_DEPTHTARGET, FFXM_RESOURCE_STATE_PIXEL_COMPUTE_READ);
        d.motionVectors = image(velocity, input, FFXM_SURFACE_FORMAT_R16G16_FLOAT, FFXM_RESOURCE_USAGE_READ_ONLY, FFXM_RESOURCE_STATE_PIXEL_COMPUTE_READ);
        d.reactive = image(reactive, input, FFXM_SURFACE_FORMAT_R8_UNORM, FFXM_RESOURCE_USAGE_READ_ONLY, FFXM_RESOURCE_STATE_PIXEL_COMPUTE_READ);
        d.output = image(dst, output, FFXM_SURFACE_FORMAT_R16G16B16A16_FLOAT, FFXM_RESOURCE_USAGE_RENDERTARGET, FFXM_RESOURCE_STATE_PIXEL_WRITE);
        d.renderSize = {uint32_t(input.x), uint32_t(input.y)};
        d.jitterOffset = {jitter.x, jitter.y};
        d.motionVectorScale = {float(input.x), float(input.y)};
        d.frameTimeDelta = dt * 1000.f;
        d.preExposure = 1.f;
        d.reset = first || cut || dt > 0.25f;
        d.cameraNear = far_z;
        d.cameraFar = near_z;
        d.cameraFovAngleVertical = fovy;
        d.viewSpaceToMetersFactor = 1.f;
        RD::CallbackResource res[] = {
            { .rid = color, .usage = RD::CALLBACK_RESOURCE_USAGE_TEXTURE_SAMPLE },
            { .rid = depth, .usage = RD::CALLBACK_RESOURCE_USAGE_TEXTURE_SAMPLE },
            { .rid = velocity, .usage = RD::CALLBACK_RESOURCE_USAGE_TEXTURE_SAMPLE },
            { .rid = reactive, .usage = RD::CALLBACK_RESOURCE_USAGE_TEXTURE_SAMPLE },
            { .rid = dst, .usage = RD::CALLBACK_RESOURCE_USAGE_ATTACHMENT_COLOR_READ_WRITE },
        };
        if (rd->driver_callback_add(dispatch, job, VectorView<RD::CallbackResource>(res, 5)) != OK) {
            memdelete(job);
            ERR_FAIL_MSG("Failed to queue ASR");
        }
    }
};
}
