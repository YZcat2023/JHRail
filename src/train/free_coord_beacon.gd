extends Node3D
## 自由视角坐标提示器：贴着地面上方的暖黄荧光圆角矩形光圈窗口。
## 文字形如「千禧站上行K0+120m」，只在自由视角下显示；窗口绕竖轴朝向相机，文字保持可读。
## 只保留纯发光外框与字（无底板）；整块按覆盖范围采样地表最高点抬高，绝不与地形穿插。

const VIEW_SIZE := Vector2i(720, 216)
const QUAD_SIZE := Vector2(6.0, 1.8)
## 灯牌整体离地最小间隙（m）：高于覆盖范围内地表最高点，草叶也不会穿过。
const GROUND_CLEARANCE := 0.35
## 地表采样步长（m）：地形网格 4 m，2 m 步长足以覆盖每个峰点。
const GROUND_SAMPLE_STEP := 2.0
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
		# 只画发光外框：多层圆角描边叠出霓虹外晕，不铺任何底板与暗底
		for layer in 5:
			var grow := float(4 - mini(layer, 4)) * 8.0
			var halo := StyleBoxFlat.new()
			halo.bg_color = Color(1.0, 0.78, 0.22, 0.0)
			halo.border_color = Color(1.0, 0.82, 0.30, 0.06 + 0.10 * float(layer))
			halo.set_border_width_all(2)
			halo.set_corner_radius_all(34)
			halo.shadow_color = Color(1.0, 0.72, 0.18, 0.10 + 0.06 * float(layer))
			halo.shadow_size = 22
			draw_style_box(halo, Rect2(Vector2(22.0 - grow, 20.0 - grow), Vector2(w - 44.0 + grow * 2.0, h - 40.0 + grow * 2.0)))
		# 灯管亮芯：一圈圆角亮线
		var tube := StyleBoxFlat.new()
		tube.bg_color = Color(0.0, 0.0, 0.0, 0.0)
		tube.border_color = Color(1.0, 0.86, 0.42, 0.96)
		tube.set_border_width_all(4)
		tube.set_corner_radius_all(30)
		draw_style_box(tube, Rect2(Vector2(22.0, 20.0), Vector2(w - 44.0, h - 40.0)))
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
## 地表高度采样回调 (x, z) -> y；由相机装置注入地形高度。缺失时按 0 兜底。
var underside_sampler := Callable()
var _lift_key := Vector4(INF, INF, INF, INF)
var _lift_cache := 0.0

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
	_apply_ground_clearance(yaw, s)

## 灯牌是平铺的半透明发光面：按它实际覆盖的矩形采样地表，整体抬到最高点之上，
## 避免山坡/路堤/路基把牌子"啃"掉一块。
func _apply_ground_clearance(yaw: float, s: float) -> void:
	if quad == null or not underside_sampler.is_valid():
		return
	var o := global_position
	var key := Vector4(o.x, o.z, yaw, s)
	if _lift_key.distance_to(key) < 0.25:
		quad.position = Vector3(0.0, 0.0, _lift_cache / maxf(s, 0.001))
		return
	var u := Vector3(cos(yaw), 0.0, -sin(yaw))
	var v := Vector3(-sin(yaw), 0.0, -cos(yaw))
	var half_u := QUAD_SIZE.x * 0.5 * s + 0.30
	var half_v := QUAD_SIZE.y * 0.5 * s + 0.30
	var max_g := float(underside_sampler.call(o.x, o.z))
	var count_u := maxi(3, int(ceil(half_u * 2.0 / GROUND_SAMPLE_STEP)))
	var count_v := maxi(3, int(ceil(half_v * 2.0 / GROUND_SAMPLE_STEP)))
	for iv in count_v:
		var tv := -half_v + half_v * 2.0 * float(iv) / float(count_v - 1)
		for iu in count_u:
			var tu := -half_u + half_u * 2.0 * float(iu) / float(count_u - 1)
			var px := o.x + u.x * tu + v.x * tv
			var pz := o.z + u.z * tu + v.z * tv
			max_g = maxf(max_g, float(underside_sampler.call(px, pz)))
	var lift := maxf(max_g + GROUND_CLEARANCE - o.y, 0.0)
	_lift_key = key
	_lift_cache = lift
	quad.position = Vector3(0.0, 0.0, lift / maxf(s, 0.001))
