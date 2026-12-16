extends Node3D
## 自由视角坐标提示器：贴着地面上方的暖黄荧光圆角矩形光圈窗口。
## 文字形如「千禧站上行K0+120m」，只在自由视角下显示；窗口绕竖轴朝向相机，文字保持可读。

const VIEW_SIZE := Vector2i(720, 216)
const QUAD_SIZE := Vector2(6.0, 1.8)
const SUBTEXT_DEFAULT := "自由视角 · 点击车体重新跟随"

class BeaconFace extends Control:
	var main_text := ""
	var sub_text := "自由视角 · 点击车体重新跟随"
	var title_font: SystemFont
	var body_font: SystemFont

	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		title_font = SystemFont.new()
		title_font.font_names = PackedStringArray(["Bahnschrift", "Microsoft YaHei UI", "Microsoft YaHei", "Noto Sans SC"])
		title_font.font_weight = 700
		body_font = SystemFont.new()
		body_font.font_names = PackedStringArray(["Microsoft YaHei UI", "Microsoft YaHei", "Noto Sans SC", "Bahnschrift"])
		body_font.font_weight = 500

	func set_texts(main_t: String, sub_t: String) -> void:
		main_text = main_t
		sub_text = sub_t
		queue_redraw()

	func _draw() -> void:
		var w := size.x
		var h := size.y
		# 暖黄荧光外晕：多层圆角矩形描边 + 柔和阴影
		for layer in 4:
			var grow := float(4 - layer) * 9.0
			var halo := StyleBoxFlat.new()
			halo.bg_color = Color(1.0, 0.78, 0.22, 0.030 + 0.018 * float(layer))
			halo.border_color = Color(1.0, 0.82, 0.30, 0.10 + 0.14 * float(layer))
			halo.set_border_width_all(2)
			halo.set_corner_radius_all(34)
			halo.shadow_color = Color(1.0, 0.72, 0.18, 0.12 + 0.08 * float(layer))
			halo.shadow_size = 18
			draw_style_box(halo, Rect2(Vector2(18.0 - grow, 16.0 - grow), Vector2(w - 36.0 + grow * 2.0, h - 32.0 + grow * 2.0)))
		# 暗色窗口底 + 暖黄亮边
		var fill := StyleBoxFlat.new()
		fill.bg_color = Color(0.055, 0.048, 0.022, 0.62)
		fill.border_color = Color(1.0, 0.84, 0.38, 0.94)
		fill.set_border_width_all(3)
		fill.set_corner_radius_all(30)
		draw_style_box(fill, Rect2(Vector2(22.0, 20.0), Vector2(w - 44.0, h - 40.0)))
		# 内圈细线（双线光圈）
		var inner := StyleBoxFlat.new()
		inner.bg_color = Color(0.0, 0.0, 0.0, 0.0)
		inner.border_color = Color(1.0, 0.86, 0.42, 0.55)
		inner.set_border_width_all(1)
		inner.set_corner_radius_all(24)
		draw_style_box(inner, Rect2(Vector2(30.0, 28.0), Vector2(w - 60.0, h - 56.0)))
		# 文本：先画暖黄光晕再画亮芯
		var text_w := w - 80.0
		var main_pos := Vector2(40.0, 118.0)
		for off in [Vector2(0.0, 3.0), Vector2(3.0, 0.0), Vector2(-3.0, 0.0), Vector2(0.0, -3.0), Vector2(2.0, 2.0), Vector2(-2.0, -2.0)]:
			draw_string(title_font, main_pos + off, main_text, HORIZONTAL_ALIGNMENT_CENTER, text_w, 66, Color(1.0, 0.72, 0.20, 0.34))
		draw_string(title_font, main_pos, main_text, HORIZONTAL_ALIGNMENT_CENTER, text_w, 66, Color(1.0, 0.90, 0.52, 1.0))
		draw_string(body_font, Vector2(40.0, 166.0), sub_text, HORIZONTAL_ALIGNMENT_CENTER, text_w, 25, Color(1.0, 0.82, 0.38, 0.88))

var viewport: SubViewport
var face: BeaconFace
var quad: MeshInstance3D
var _built := false

func setup() -> void:
	_build()

func _ready() -> void:
	_build()

func _build() -> void:
	if _built:
		return
	_built = true
	viewport = SubViewport.new()
	viewport.name = "BeaconViewport"
	viewport.size = VIEW_SIZE
	viewport.transparent_bg = true
	viewport.disable_3d = true
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	viewport.gui_disable_input = true
	add_child(viewport)
	face = BeaconFace.new()
	face.name = "BeaconFace"
	face.size = Vector2(VIEW_SIZE.x, VIEW_SIZE.y)
	viewport.add_child(face)
	quad = MeshInstance3D.new()
	quad.name = "BeaconQuad"
	var qm := QuadMesh.new()
	qm.size = QUAD_SIZE
	quad.mesh = qm
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.albedo_texture = viewport.get_texture()
	mat.albedo_color = Color(1.2, 1.14, 0.95, 1.0)
	mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	mat.render_priority = 2
	quad.material_override = mat
	quad.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(quad)

func set_coordinate(main_text: String, sub_text: String = SUBTEXT_DEFAULT) -> void:
	_build()
	face.set_texts(main_text, sub_text)
	visible = true
	if viewport != null:
		viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS

func hide_coordinate() -> void:
	visible = false
	if viewport != null:
		viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED

func face_camera(cam_pos: Vector3) -> void:
	if not visible:
		return
	var d := global_position.distance_to(cam_pos)
	var s := clampf(d / 30.0, 0.75, 1.8)
	var dx := global_position.x - cam_pos.x
	var dz := global_position.z - cam_pos.z
	if absf(dx) + absf(dz) < 0.0001:
		dx = 0.0
		dz = -1.0
	var yaw := atan2(-dx, -dz)
	var b := Basis(Vector3.UP, yaw) * Basis(Vector3.RIGHT, -PI * 0.5) * Basis.from_scale(Vector3.ONE * s)
	global_transform = Transform3D(b, global_position)
