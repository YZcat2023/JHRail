# Applied only to the pinned Android checkout. Reject drift instead of guessing.
from pathlib import Path
import subprocess, sys

root = Path(__file__).resolve().parents[2] / ".toolchain/asr/godot"
lab = "--lab" in sys.argv
if lab:
    root = root.with_name("lab")
rd = "servers/rendering/renderer_rd/"
mobile = rd + "forward_mobile/"
changes = {}
def edit(file, old, new, count=1):
    if file not in changes:
        changes[file] = subprocess.check_output(["git", "show", "HEAD:"+file], cwd=root).decode()
    assert changes[file].count(old) == count, (file, old)
    changes[file] = changes[file].replace(old, new)

v = "servers/rendering/renderer_viewport.cpp"
edit(v, "bool upscaler_available = p_viewport->fsr_enabled;", """bool upscaler_available = p_viewport->fsr_enabled;
            // Only the ASR test template translates the Mobile temporal request.
            const bool arm_asr = scaling_3d_mode == RSE::VIEWPORT_SCALING_3D_MODE_FSR2 &&
                OS::get_singleton()->get_current_rendering_method() == "mobile" &&
                OS::get_singleton()->get_current_rendering_driver_name() == "vulkan" &&
                p_viewport->view_count == 1 && !p_viewport->disable_3d &&
                RD::get_singleton()->has_feature(RD::SUPPORTS_HALF_FLOAT);
            upscaler_available |= arm_asr;""")
edit(v, 'if ((scaling_3d_mode == RSE::VIEWPORT_SCALING_3D_MODE_FSR ||', 'if (!arm_asr && (scaling_3d_mode == RSE::VIEWPORT_SCALING_3D_MODE_FSR ||')
edit(v, 'if (p_mode == RSE::VIEWPORT_SCALING_3D_MODE_FSR2) {', 'if (p_mode == RSE::VIEWPORT_SCALING_3D_MODE_FSR2 && rendering_method != "mobile") {')
edit(v, 'msaa_3d = p_viewport->msaa_3d;', 'msaa_3d = arm_asr ? RSE::VIEWPORT_MSAA_DISABLED : p_viewport->msaa_3d;')
edit(rd+'storage_rd/render_scene_buffers_rd.cpp', 'scaling_3d_mode = p_config->get_scaling_3d_mode();', '''scaling_3d_mode = p_config->get_scaling_3d_mode();
    if (!can_be_storage && scaling_3d_mode == RSE::VIEWPORT_SCALING_3D_MODE_FSR2) {
        force_hdr = true;
    }''')
edit(mobile+'scene_shader_forward_mobile.h','SHADER_VERSION_MOTION_VECTORS_MULTIVIEW,','SHADER_VERSION_MOTION_VECTORS_MULTIVIEW,\n\t\tSHADER_VERSION_ASR,')
ss = mobile+'scene_shader_forward_mobile.cpp'
edit(ss,'p_pipeline_key.version == SHADER_VERSION_MOTION_VECTORS_MULTIVIEW)', 'p_pipeline_key.version == SHADER_VERSION_MOTION_VECTORS_MULTIVIEW || p_pipeline_key.version == SHADER_VERSION_ASR)',2)
edit(ss,'// SHADER_VERSION_MOTION_VECTORS_MULTIVIEW',r'''// SHADER_VERSION_MOTION_VECTORS_MULTIVIEW
                shader_versions.push_back(ShaderRD::VariantDefine(shader_group, base_define + "\n#define MODE_RENDER_MOTION_VECTORS\n#define JH_ASR\n", default_enabled));''')
gl = rd+'shaders/forward_mobile/scene_forward_mobile.glsl'
edit('servers/rendering/rendering_device.cpp', 'BIND_ENUM_CONSTANT(SUPPORTS_METALFX_SPATIAL);', 'BIND_ENUM_CONSTANT(SUPPORTS_HALF_FLOAT);\n\tBIND_ENUM_CONSTANT(SUPPORTS_METALFX_SPATIAL);')
edit(ss,'// Convert the specialization from the key to pipeline specialization constants.', '''if (p_pipeline_key.version == SHADER_VERSION_ASR) {
        blend_state = RD::PipelineColorBlendState::create_disabled(2);
    }
    // Convert the specialization from the key to pipeline specialization constants.''')
edit(gl,'layout(location = 0) out vec4 frag_color;', '''layout(location = 0) out vec4 frag_color;
#ifdef JH_ASR
layout(location = 1) out float asr_reactive;
#endif''')
edit(gl,'frag_color = vec4(ndc - prev_ndc, 0.0);','''#ifdef JH_ASR
    vec2 curr_uv = screen_position.xy / screen_position.w - scene_data.taa_jitter;
    vec2 prev_uv = prev_screen_position.xy / prev_screen_position.w - scene_data_block.prev_data.taa_jitter;
    vec2 velocity = (prev_uv - curr_uv) * 0.5;
    bool invalid = prev_screen_position.w <= 0.00001 || any(isnan(velocity)) || any(isinf(velocity));
    frag_color = vec4(invalid ? vec2(0.0) : clamp(velocity, vec2(-1.0), vec2(1.0)), 0.0, 0.0);
    // Keep static edges stable but reject stale samples on moving silhouettes.
    asr_reactive = invalid ? 1.0 : 0.48 * smoothstep(0.5, 8.0, length(velocity * scene_data.viewport_size));
#else
    frag_color = vec4(ndc - prev_ndc, 0.0);
#endif''')
edit(mobile+'render_forward_mobile.h','enum FramebufferConfigType {','void *asr_context = nullptr;\n\t\tenum FramebufferConfigType {')
m = mobile+'render_forward_mobile.cpp'
edit(m, 'textures.push_back(velocity_depth);', '''textures.push_back(velocity_depth);
        if (asr_context) {
            textures.push_back(render_buffers->get_texture(RB_SCOPE_MOBILE, "asr_reactive"));
        }''')
edit(m, 'pass.depth_attachment = 1;\n\t\tpasses.push_back(pass);\n\n\t\tuint32_t view_count = render_buffers->get_view_count();', '''pass.depth_attachment = 1;
        if (asr_context) {
            pass.color_attachments.push_back(2);
        }
        passes.push_back(pass);

        uint32_t view_count = render_buffers->get_view_count();''')
edit(m,'using namespace RendererSceneRenderImplementation;', '''using namespace RendererSceneRenderImplementation;
#include "jh_asr.inc"''')
edit(m,'RenderBufferDataForwardMobile::free_data() {','''RenderBufferDataForwardMobile::free_data() {
    if (asr_context) {
        memdelete(static_cast<JhAsr *>(asr_context));
        asr_context = nullptr;
    }''')
edit(m,'RID velocity_depth = render_buffers->get_velocity_depth_buffer();','''RID velocity_depth = render_buffers->get_velocity_depth_buffer();
    if (asr_context) {
        velocity_depth = render_buffers->get_texture(RB_SCOPE_MOBILE, "asr_depth");
    }''')
edit(m, 'PASS_MODE_MOTION_VECTORS, rp_uniform_set, base_specialization);', 'PASS_MODE_MOTION_VECTORS, rp_uniform_set, base_specialization);\n                render_list_params.view_count = rb->get_view_count();')
edit(m,'pipeline_key.version = SceneShaderForwardMobile::SHADER_VERSION_MOTION_VECTORS_MULTIVIEW;', 'pipeline_key.version = p_params->view_count > 1 ? SceneShaderForwardMobile::SHADER_VERSION_MOTION_VECTORS_MULTIVIEW : SceneShaderForwardMobile::SHADER_VERSION_ASR;')
edit(m,'p_render_data->scene_data->directional_light_count = 0;', '''if (rb_data.is_valid() && !is_reflection_probe && rb->get_scaling_3d_mode() == RSE::VIEWPORT_SCALING_3D_MODE_FSR2) {
        if (!rb_data->asr_context) {
            JhAsr *ctx = memnew(JhAsr);
            if (!ctx->init(rb->get_internal_size(), rb->get_target_size())) {
                memdelete(ctx);
                ERR_FAIL_MSG("Arm ASR context creation failed");
            }
            rb_data->asr_context = ctx;
            rb->ensure_velocity();
            rb->create_texture(RB_SCOPE_MOBILE, "asr_reactive", RD::DATA_FORMAT_R8_UNORM, RD::TEXTURE_USAGE_SAMPLING_BIT | RD::TEXTURE_USAGE_COLOR_ATTACHMENT_BIT);
            rb->create_texture(RB_SCOPE_MOBILE, "asr_depth", RD::DATA_FORMAT_D32_SFLOAT, RD::TEXTURE_USAGE_SAMPLING_BIT | RD::TEXTURE_USAGE_DEPTH_STENCIL_ATTACHMENT_BIT);
        }
        p_render_data->scene_data->calculate_motion_vectors = true;
    }
    p_render_data->scene_data->directional_light_count = 0;''')
# The sky is absent from the opaque motion pass. For small rotations project
# the center ray into the previous view. Discard history on larger turns.
edit(m, 'mv_pass_clear.push_back(Color(0, 0, 0, 0));', '''Color sky_motion(0, 0, 0, 0);
                if (rb_data->asr_context) {
                    auto *scene = p_render_data->scene_data;
                    Vector3 ray = scene->prev_cam_transform.basis.xform_inv(-scene->cam_transform.basis.get_column(2));
                    if (ray.z < -0.99f) {
                        Vector3 clip = scene->prev_cam_projection.xform(ray);
                        sky_motion = Color(clip.x * 0.5f, -clip.y * 0.5f, 0, 0);
                    }
                }
                mv_pass_clear.push_back(sky_motion);
                if (rb_data->asr_context) {
                    mv_pass_clear.push_back(Color(0.75f, 0, 0, 0));
                }''')
edit(m,'_render_buffers_post_process_and_tonemap(p_render_data, use_msaa);','''if (rb_data->asr_context) {
            rb->ensure_upscaled();
            auto *s = p_render_data->scene_data;
            const auto &proj = s->cam_projection;
            Vector2 jitter = s->taa_jitter * Vector2(rb->get_internal_size()) * 0.5f;
            bool cut = s->cam_transform.origin.distance_to(s->prev_cam_transform.origin) > 15.0 ||
                s->cam_transform.basis.get_column(2).dot(s->prev_cam_transform.basis.get_column(2)) < 0.99996f ||
                s->cam_transform.basis.get_column(1).dot(s->prev_cam_transform.basis.get_column(1)) < 0.99996f ||
                !Math::is_equal_approx(proj[1][1], s->prev_cam_projection[1][1]);
            static_cast<JhAsr *>(rb_data->asr_context)->queue(
                rb->get_internal_texture(), rb->get_texture(RB_SCOPE_MOBILE, "asr_depth"),
                rb->get_velocity_buffer(false), rb->get_texture(RB_SCOPE_MOBILE, "asr_reactive"), rb->get_upscaled_texture(), jitter,
                s->z_near, s->z_far, Math::deg_to_rad(proj.get_fovy(proj.get_fov(), 1.0 / proj.get_aspect())), time_step, cut);
        }
        _render_buffers_post_process_and_tonemap(p_render_data, use_msaa);''')

edit('drivers/vulkan/rendering_device_driver_vulkan.h','virtual const Capabilities &get_capabilities() const override final;', '''static VkCommandBuffer asr_command(CommandBufferID id) { return reinterpret_cast<CommandBufferInfo *>(id.id)->vk_command_buffer; }
    virtual const Capabilities &get_capabilities() const override final;''')
edit('platform/android/SCsub','lib = env_android.add_shared_library', '''env_android.Append(LIBS=[env_android.File("#../arm64/libarm_asr.a")])
lib = env_android.add_shared_library''')
if lab:
    changes[rd+"renderer_scene_render_rd.cpp"] = '#include "core/os/os.h"\n' + subprocess.check_output(["git","show","HEAD:"+rd+"renderer_scene_render_rd.cpp"],cwd=root).decode()
    edit("platform/windows/os_windows.cpp", "String OS_Windows::get_config_path() const {", """String OS_Windows::get_config_path() const {
    if (has_environment("JH_LAB_OUT")) return get_environment("JH_LAB_OUT");""")
    tag = 'rb->create_texture(RB_SCOPE_MOBILE, "asr_reactive", RD::DATA_FORMAT_R8_UNORM, RD::TEXTURE_USAGE_SAMPLING_BIT | RD::TEXTURE_USAGE_COLOR_ATTACHMENT_BIT);'
    edit(m, tag, tag[:-2] + " | RD::TEXTURE_USAGE_CAN_COPY_FROM_BIT);")
    edit(rd+"storage_rd/render_scene_buffers_rd.cpp","return get_color_usage_bits(p_resolve, p_msaa, p_storage);","return get_color_usage_bits(p_resolve, p_msaa, p_storage) | RD::TEXTURE_USAGE_CAN_COPY_FROM_BIT;")
    # Enable command-line test packs only in the private lab runner.
    edit("main/main.cpp", '#include "main.h"', '#ifndef OVERRIDE_PATH_ENABLED\n#define OVERRIDE_PATH_ENABLED\n#endif\n#include "main.h"')
    edit(rd+"renderer_scene_render_rd.cpp", "RID color_texture = use_upscaled_texture ?", """if (use_upscaled_texture && scale_mode == RSE::VIEWPORT_SCALING_3D_MODE_FSR2) {
        static bool bypass = OS::get_singleton()->get_environment("JH_LAB_BYPASS") == "1";
        if (bypass) use_upscaled_texture = false;
        static bool printed = false;
        if (!printed) {
            print_line(bypass ? "LAB tonemap=INTERNAL" : "LAB tonemap=ASR");
            printed = true;
        }
    }
    RID color_texture = use_upscaled_texture ?""")
    edit("platform/windows/SCsub", "    prog = env.add_program(", """    asr = env.Clone()
    asr.disable_warnings()
    asr.Append(CPPDEFINES=["FFXM_FSR", "FFXM_VKLOADER_VOLK", "NOMINMAX", "NDEBUG"])
    asr.Prepend(CPPPATH=["#../arm64/include", "#thirdparty", "#thirdparty/vulkan/include"] + ["#../arm/"+x for x in ["", "include", "include/host", "include/gpu", "include/host/backends/vk", "src/components", "src/backends/shared", "src/backends/vk", "src/backends/shared/blob_accessors", "src/backends/shared/blob_accessors/prebuilt_shaders"]])
    for unit in ["src/backends/shared/ffxm_shader_blobs", "src/backends/vk/ffxm_hash", "src/backends/vk/ffxm_vk", "src/components/fsr2/ffxm_fsr2", "src/shared/ffxm_assert", "src/shared/ffxm_object_management", "../arm64/ffxm_fsr2_shaderblobs"]:
        sources += asr.Object("#bin/obj/asrlab/"+unit.split("/")[-1], "#../arm/"+unit+".cpp")
    prog = env.add_program(""")
# Mobile glow gathers 4x4 blocks using destination fragment coordinates.
# Its temporal blur pyramid is target-sized; sample the matching image.
edit(rd+"renderer_scene_render_rd.cpp", "Size2i source_size = rb->get_texture_slice_size(RB_SCOPE_BUFFERS, RB_TEX_COLOR, 0);\n\n\t\t\t\tsource = rb->get_internal_texture(l);",
     """const bool temporal_glow = rb->has_upscaled_texture() && scale_mode == RSE::VIEWPORT_SCALING_3D_MODE_FSR2;
                Size2i source_size = temporal_glow ? rb->get_target_size() : rb->get_texture_slice_size(RB_SCOPE_BUFFERS, RB_TEX_COLOR, 0);
                source = temporal_glow ? rb->get_upscaled_texture(l) : rb->get_internal_texture(l);""")
if lab:
    edit(rd+"renderer_scene_render_rd.cpp", "copy_effects->gaussian_glow_downsample_raster(source, dest, luminance_multiplier, source_size,", """if (OS::get_singleton()->get_environment("JH_LAB_MODE") == "scale") {
                    auto dims = [](RID tex) {
                        auto fmt = RD::get_singleton()->texture_get_format(tex);
                        return Size2i(fmt.width, fmt.height);
                    };
                    static RID previous;
                    if (previous != source) {
                        previous = source;
                        print_line(vformat("SIZES mode=%d color=%s depth=%s velocity=%s glow_in=%s glow_first=%s tone_in=%s target=%s",
                            int(scale_mode), dims(rb->get_internal_texture(l)), dims(rb->get_depth_texture(l)),
                            temporal_glow ? dims(rb->get_velocity_buffer(false)) : Size2i(),
                            dims(source), dims(dest), dims(color_texture), rb->get_target_size()));
                    }
                }
                copy_effects->gaussian_glow_downsample_raster(source, dest, luminance_multiplier, source_size,""")
if lab:
    edit(m, "RD::DrawListID draw_list = RD::get_singleton()->draw_list_begin(framebuffer, load_color ?", """if (rb_data.is_valid() && !is_reflection_probe) {
            static RID last_fb;
            if (last_fb != framebuffer) {
                last_fb = framebuffer;
                auto dims = [](RID id) {
                    auto fmt = RD::get_singleton()->texture_get_format(id);
                    return Size2i(fmt.width, fmt.height);
                };
                print_line(vformat("DRAW target_id=%d mode=%d fb=%s color=%s depth=%s velocity=%s region=%s",
                    rb->get_render_target().get_id(), int(rb->get_scaling_3d_mode()),
                    RD::get_singleton()->framebuffer_get_size(framebuffer), dims(rb->get_internal_texture()),
                    dims(rb->get_depth_texture(0)), rb_data->asr_context ? dims(rb->get_velocity_buffer(false)) : Size2i(),
                    p_render_data->render_region));
            }
        }
        RD::DrawListID draw_list = RD::get_singleton()->draw_list_begin(framebuffer, load_color ?""")
if "--gentle" in sys.argv:
    # cos(8 degrees); retain the existing invalid-vector and camera cut guards.
    for file, old, new, count in [
        (m, "0.99996f", "0.99026807f", 2),
        (m, "Color(0.75f, 0, 0, 0)", "Color(0.30f, 0, 0, 0)", 1),
        (gl, "0.48 * smoothstep", "0.15 * smoothstep", 1),
    ]:
        if changes[file].count(old) != count:
            raise RuntimeError("ASR profile mismatch: " + old)
        changes[file] = changes[file].replace(old, new)
if "--control" in sys.argv:
    # Retain teleport, first frame and stall guards, not ordinary lens changes.
    start = changes[m].index(" > 15.0 ||", changes[m].index("bool cut = s->cam_transform"))
    end = changes[m].index(";", start)
    changes[m] = changes[m][:start] + " > 15.0" + changes[m][end:]
    edit(m,"static_cast<JhAsr *>(rb_data->asr_context)->queue(", """auto *asr = static_cast<JhAsr *>(rb_data->asr_context);
            cut |= asr->settled(s->cam_transform, s->prev_cam_transform);
            asr->queue(""")
    edit(m, "Color(0.75f, 0, 0, 0)", "Color(0, 0, 0, 0)")
    edit(gl, "asr_reactive = invalid ? 1.0 : 0.48 * smoothstep(0.5, 8.0, length(velocity * scene_data.viewport_size));",
         # Reserve one R8 quantization step for visible train fragments.
         # Do not overwrite velocity: ASR still needs real relative motion.
         "asr_reactive = (instances.data[draw_call.instance_index].layer_mask & (1u << 19u)) != 0u ? (1.0 / 255.0) : 0.0;")
if not lab:
    driver = "drivers/vulkan/rendering_device_driver_vulkan.cpp"
    anchor = "VkResult err = vkCreateDevice(physical_device, &create_info,"
    probe = Path(__file__).with_name("neural_probe.inc").read_text(encoding="utf8")
    if "--zero-test" in sys.argv:
        probe = "if (jh_graphics_boot(0, 0) == 0) " + probe
    edit(driver, anchor, probe + "\n        " + anchor)
ctx = "drivers/vulkan/rendering_context_driver_vulkan.cpp"
if not lab and "--ml-test" not in sys.argv and "--zero-test" not in sys.argv:
    if any(s in (root/ctx).read_text(encoding="utf8") for s in ("JH_ZERO_API", "JH_ML_LAYERS")):
        changes[ctx] = subprocess.check_output(["git", "show", "HEAD:"+ctx], cwd=root).decode()
if "--ml-test" in sys.argv:
    assert not lab and "--control" in sys.argv
    ctx = "drivers/vulkan/rendering_context_driver_vulkan.cpp"
    anchor = "instance_info.enabledLayerCount = enabled_layer_names.size();"
    edit(ctx, anchor, Path(__file__).with_name("ml_layers.inc").read_text(encoding="utf8") + "\n    " + anchor)
    anchor = "err = _create_vulkan_instance(&instance_info, &instance);"
    edit(ctx, anchor, anchor + """
    if (err == OK && ml_requested) {
        setenv("JH_ML_LAYERS", "active", 1);
        print_line("JHRail ML Test: Graph + Tensor VkInstance created");
    }""")
# Keep the binding out of production even when reusing the same checkout.
bind = "core/core_bind.cpp"
if "--ml-test" in sys.argv:
    edit(bind, "namespace CoreBind {", "#include <dlfcn.h>\nnamespace CoreBind {")
    anchor = "void OS::_bind_methods() {"
    edit(bind, anchor, Path(__file__).with_name("ml_bind.inc").read_text(encoding="utf8") +
         anchor + '\n    ClassDB::bind_static_method("OS", D_METHOD("jh_ml_test", "mask"), &jh_ml_test);')
elif "--zero-test" in sys.argv:
    assert not lab and "--control" in sys.argv
    import zero_overlay
    zero_overlay.apply(edit, root)
elif not lab and any(s in (root/bind).read_text(encoding="utf8") for s in ("jh_ml_test", "jh_zerofg")):
    changes[bind] = subprocess.check_output(["git", "show", "HEAD:"+bind], cwd=root).decode()
if "--zero-test" not in sys.argv and not lab:
    jni = "platform/android/java_godot_lib_jni.cpp"
    if "jh_graphics_boot" in (root/jni).read_text(encoding="utf8"):
        changes[jni] = subprocess.check_output(["git", "show", "HEAD:"+jni], cwd=root).decode()
    compositor = rd + "renderer_compositor_rd.cpp"
    if "jh_publish_canvas" in (root/compositor).read_text(encoding="utf8"):
        changes[compositor] = subprocess.check_output(["git", "show", "HEAD:"+compositor], cwd=root).decode()
    for relative in ("effects/copy_effects.cpp", "shaders/effects/copy_to_fb.glsl"):
        name = rd + relative
        if "jh_sgsr_copy" in (root/name).read_text(encoding="utf8") or "sgsr1(" in (root/name).read_text(encoding="utf8"):
            changes[name] = subprocess.check_output(["git", "show", "HEAD:"+name], cwd=root).decode()
for name, data in changes.items():
    path = root/name
    if path.read_text(encoding="utf8") != data:
        path.write_text(data, encoding="utf8", newline="\n")
(root/mobile/'jh_asr.inc').write_bytes(Path(__file__).with_name('jh_asr.inc').read_bytes())
if lab:
    bridge = root/mobile/"jh_asr.inc"
    bridge.write_text(bridge.read_text().replace(".rid = ", "").replace(", .usage = ", ", RD::CALLBACK_RESOURCE_TYPE_TEXTURE, "), newline="\n")
