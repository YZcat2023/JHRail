# Applied only to the pinned Android checkout. Reject drift instead of guessing.
from pathlib import Path
import subprocess

root = Path(__file__).resolve().parents[2] / ".toolchain/asr/godot"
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
edit(gl,'frag_color = vec4(ndc - prev_ndc, 0.0);','''#ifdef JH_ASR
    vec2 curr_uv = screen_position.xy / screen_position.w - scene_data.taa_jitter;
    vec2 prev_uv = prev_screen_position.xy / prev_screen_position.w - scene_data_block.prev_data.taa_jitter;
    frag_color = vec4((prev_uv - curr_uv) * 0.5, 0.0, 0.0);
#else
    frag_color = vec4(ndc - prev_ndc, 0.0);
#endif''')
edit(mobile+'render_forward_mobile.h','enum FramebufferConfigType {','void *asr_context = nullptr;\n\t\tenum FramebufferConfigType {')
m = mobile+'render_forward_mobile.cpp'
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
            rb->create_texture(RB_SCOPE_MOBILE, "asr_depth", RD::DATA_FORMAT_D32_SFLOAT, RD::TEXTURE_USAGE_SAMPLING_BIT | RD::TEXTURE_USAGE_DEPTH_STENCIL_ATTACHMENT_BIT);
        }
        p_render_data->scene_data->calculate_motion_vectors = true;
    }
    p_render_data->scene_data->directional_light_count = 0;''')
edit(m,'_render_buffers_post_process_and_tonemap(p_render_data, use_msaa);','''if (rb_data->asr_context) {
            rb->ensure_upscaled();
            auto *s = p_render_data->scene_data;
            const auto &proj = s->cam_projection;
            Vector2 jitter = s->taa_jitter * Vector2(rb->get_internal_size()) * 0.5f;
            bool cut = s->cam_transform.origin.distance_to(s->prev_cam_transform.origin) > 15.0 ||
                s->cam_transform.basis.get_column(2).dot(s->prev_cam_transform.basis.get_column(2)) < 0.8;
            static_cast<JhAsr *>(rb_data->asr_context)->queue(
                rb->get_internal_texture(), rb->get_texture(RB_SCOPE_MOBILE, "asr_depth"),
                rb->get_velocity_buffer(false), rb->get_upscaled_texture(), jitter,
                s->z_near, s->z_far, Math::deg_to_rad(proj.get_fovy(proj.get_fov(), 1.0 / proj.get_aspect())), time_step, cut);
        }
        _render_buffers_post_process_and_tonemap(p_render_data, use_msaa);''')

edit('drivers/vulkan/rendering_device_driver_vulkan.h','virtual const Capabilities &get_capabilities() const override final;', '''static VkCommandBuffer asr_command(CommandBufferID id) { return reinterpret_cast<CommandBufferInfo *>(id.id)->vk_command_buffer; }
    virtual const Capabilities &get_capabilities() const override final;''')
edit('platform/android/SCsub','lib = env_android.add_shared_library', '''env_android.Append(LIBS=[env_android.File("#../arm64/libarm_asr.a")])
lib = env_android.add_shared_library''')
for name, data in changes.items():
    path = root/name
    if path.read_text(encoding="utf8") != data:
        path.write_text(data, encoding="utf8", newline="\n")
(root/mobile/'jh_asr.inc').write_bytes(Path(__file__).with_name('jh_asr.inc').read_bytes())
