"""Android ZeroFG: preserve post-tonemap 3D before any main Canvas draws."""
def apply(edit, viewport):
    rd = "servers/rendering/renderer_rd/"
    compositor = rd + "renderer_compositor_rd.cpp"
    anchor = '#include "renderer_compositor_rd.h"'
    edit(compositor, anchor, anchor + """
#include "effects/copy_effects.h"
#include <atomic>
extern std::atomic<bool> jh_fg_ready;
std::atomic<bool> jh_canvas_requested{false};
extern void jh_publish_canvas(uint64_t, uint64_t, uint32_t, uint32_t, uint32_t);
static RID jh_clean, jh_main_target;
static Size2i jh_clean_size;
thread_local bool jh_clear_coverage = false;

void jh_begin_canvas_frame() {
    jh_main_target = RID();
    jh_publish_canvas(0, 0, 0, 0, 0);
}
void jh_before_canvas(RID target) {
    RD *rd = RD::get_singleton();
    if (!rd || !jh_fg_ready.load() || !jh_canvas_requested.load()) return;
    auto *storage = RendererRD::TextureStorage::get_singleton();
    if (!storage || storage->render_target_is_using_hdr(target) ||
            storage->render_target_get_transparent(target) ||
            storage->render_target_get_msaa(target) != RSE::VIEWPORT_MSAA_DISABLED) return;
    RID color = storage->render_target_get_rd_texture(target);
    if (color.is_null()) return;
    auto fmt = rd->texture_get_format(color);
    if (fmt.format != RD::DATA_FORMAT_R8G8B8A8_UNORM || fmt.array_layers != 1 ||
            !(fmt.usage_bits & RD::TEXTURE_USAGE_CAN_COPY_FROM_BIT)) return;
    const Size2i size(fmt.width, fmt.height);
    if (jh_clean.is_null() || jh_clean_size != size) {
        if (jh_clean.is_valid()) rd->free_rid(jh_clean);
        fmt.usage_bits = RD::TEXTURE_USAGE_CAN_COPY_TO_BIT | RD::TEXTURE_USAGE_CAN_COPY_FROM_BIT |
                RD::TEXTURE_USAGE_SAMPLING_BIT;
        fmt.shareable_formats.clear();
        jh_clean = rd->texture_create(fmt, RD::TextureView());
        jh_clean_size = size;
    }
    if (jh_clean.is_null() || rd->texture_copy(color, jh_clean, Vector3(), Vector3(),
            Vector3(size.x, size.y, 1), 0, 0, 0, 0) != OK) return;
    // Keep scene RGB for screen-reading glass, reset only A. Canvas source-over
    // then accumulates coverage in A without drawing the UI a second time.
    jh_clear_coverage = true;
    RendererRD::CopyEffects::get_singleton()->copy_to_fb_rect(jh_clean,
            storage->render_target_get_rd_framebuffer(target), Rect2i(Point2i(), size));
    jh_clear_coverage = false;
    jh_main_target = target;
}
""")
    anchor = 'void RendererCompositorRD::finalize() {'
    edit(compositor, anchor, anchor + """
    if (jh_clean.is_valid()) RD::get_singleton()->free_rid(jh_clean);
    jh_clean = RID();""")
    anchor = '\t\tblit.push_constant.output_max_value = output_max_value;'
    edit(compositor, anchor, anchor + """
        if (p_screen == DisplayServerEnums::MAIN_WINDOW_ID && p_amount == 1 &&
                jh_main_target.is_valid() && jh_main_target == p_render_targets[i].render_target &&
                mode == BLIT_MODE_NORMAL && p_render_targets[i].src_rect == Rect2(0,0,1,1) &&
                p_render_targets[i].dst_rect == Rect2i(Point2i(), jh_clean_size) &&
                Size2i(screen_size) == jh_clean_size) {
            auto *rd = RD::get_singleton();
            jh_publish_canvas(rd->get_driver_resource(RD::DRIVER_RESOURCE_TEXTURE, jh_clean),
                    rd->get_driver_resource(RD::DRIVER_RESOURCE_TEXTURE_VIEW, rd_texture),
                    jh_clean_size.x, jh_clean_size.y, (screen_rotation_degrees + 360) % 360);
        }""")
    anchor = 'void RendererViewport::_draw_viewport(Viewport *p_viewport) {'
    edit(viewport, anchor, 'extern void jh_begin_canvas_frame();\nextern void jh_before_canvas(RID);\n' + anchor)
    anchor = 'void RendererViewport::draw_viewports(bool p_swap_buffers) {'
    edit(viewport, anchor, anchor + '\n\tjh_begin_canvas_frame();')
    anchor = '\t\t_draw_3d(p_viewport);\n\t}\n\n\tif (can_draw_2d)'
    edit(viewport, anchor, anchor.replace('_draw_3d(p_viewport);', '''_draw_3d(p_viewport);
        if (p_viewport->viewport_to_screen == DisplayServerEnums::MAIN_WINDOW_ID && can_draw_2d) {
            jh_before_canvas(p_viewport->render_target);
        }'''))
    copy = rd + 'effects/copy_effects.cpp'
    anchor = '#include "copy_effects.h"'
    edit(copy, anchor, anchor + '\nextern thread_local bool jh_clear_coverage;')
    anchor = 'if (p_force_luminance) {\n\t\tcopy_to_fb.push_constant.flags |= COPY_TO_FB_FLAG_FORCE_LUMINANCE;'
    edit(copy, anchor, 'if (jh_clear_coverage) copy_to_fb.push_constant.flags |= 1u << 10;\n\t' + anchor)
    anchor = 'frag_color = color / params.luminance_multiplier;'
    edit(rd+'shaders/effects/copy_to_fb.glsl', anchor, anchor +
         '\n\tif ((params.flags & (1u << 10)) != 0u) frag_color.a = 0.0;')
