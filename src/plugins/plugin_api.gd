class_name PluginAPI
extends RefCounted
## 插件可用的最小 API 表面：注册景物类型、读取天气/列车状态、写日志。
## 每个插件通过 on_enable 注册的内容在禁用时由管理器自动回收。

const MODEL_ATTRIBUTES := {
	"building": "建筑", "tree": "树木", "bush": "灌木", "rock": "岩石",
	"near": "近景", "vehicle": "车辆", "signal": "信号",
	"fence":"围栏", "catenary":"接触网", "rail_snap":"钢轨吸附", "endpoints":"双端点",
}

static func model_attributes(source: Dictionary) -> Array:
	var values = source.get("model_attributes", [])
	return values.duplicate() if values is Array else []

const SURFACE_KEYS := [
	"surface_group", "normal_profile", "pbr_level", "normal_strength",
	"normal_scale", "normal_uv_scale", "normal_world_space", "custom_normal",
]

var manager
var scenery: SceneryGenerator
var grass: GrassField
var weather_model: WeatherModel
var train_sim: TrainSim
var current_plugin_id: String = ""
var current_manifest: Dictionary = {}
var current_instance = null
var logs: Array = []
var _owned_props: Dictionary = {}
var _surface_defaults: Dictionary = {}

func _surface_defaults_for(plugin_id: String) -> Dictionary:
	if not _surface_defaults.has(plugin_id):
		_surface_defaults[plugin_id] = {}
	return _surface_defaults[plugin_id] as Dictionary

## 运行期设置当前插件的 PBR 等级；register_prop 未显式给出 pbr_level 时自动带入。
func set_pbr_level(level: Variant) -> void:
	if current_plugin_id != "":
		_surface_defaults_for(current_plugin_id)["pbr_level"] = level

## 运行期设置当前插件的表面组，例如 "building" / "railway_subgrade" / "vehicle"。
func set_surface_group(group: String) -> void:
	if current_plugin_id != "":
		_surface_defaults_for(current_plugin_id)["surface_group"] = group

## 运行期指定法线配置；传 "none" 可关闭该插件的全局凹凸法线。
func set_normal_profile(profile: String) -> void:
	if current_plugin_id != "":
		_surface_defaults_for(current_plugin_id)["normal_profile"] = profile

func register_prop(id: String, def: Dictionary) -> bool:
	if scenery == null:
		return false
	var d: Dictionary = def.duplicate(true)
	# 单模型显式值（包括空数组）优先于插件默认值；布点仍只用 category。
	var source := d if d.has("model_attributes") else current_manifest
	if source.has("model_attributes"):
		var attributes := model_attributes(source)
		d["model_attributes"] = attributes
		if not attributes.is_empty():
			var aliases := PackedStringArray(d.get("aliases", d.get("tags", [])))
			for key in attributes:
				if MODEL_ATTRIBUTES.has(key):
					for term in [key, MODEL_ATTRIBUTES[key]]:
						if term not in aliases:
							aliases.append(term)
			d["aliases"] = Array(aliases)
	if current_plugin_id != "":
		var plugin_defaults: Dictionary = _surface_defaults.get(current_plugin_id, {})
		for key in SURFACE_KEYS:
			if d.has(key):
				continue
			if plugin_defaults.has(key):
				d[key] = plugin_defaults[key]
				continue
			# 兼容插件脚本自己声明的 pbr_level 属性。
			if key == "pbr_level" and current_instance != null:
				var runtime_level = current_instance.get("pbr_level")
				if runtime_level != null:
					d[key] = runtime_level
					continue
			if current_manifest.has(key):
				d[key] = current_manifest[key]
		if not d.has("plugin_id"):
			d["plugin_id"] = current_plugin_id
	scenery.register_prop(id, d)
	if current_plugin_id != "":
		if not _owned_props.has(current_plugin_id):
			_owned_props[current_plugin_id] = []
		if not (id in _owned_props[current_plugin_id]):
			_owned_props[current_plugin_id].append(id)
	write_log("注册景物: " + id)
	return true

func unregister_prop(id: String) -> void:
	if scenery != null:
		scenery.unregister_prop(id)

func release_owned(plugin_id: String) -> void:
	if scenery != null and _owned_props.has(plugin_id):
		for id in _owned_props[plugin_id]:
			scenery.unregister_prop(String(id))
		_owned_props.erase(plugin_id)
	_surface_defaults.erase(plugin_id)

func get_weather_snapshot() -> Dictionary:
	return weather_model.snapshot() if weather_model != null else {}

func get_train_speed_kmh() -> float:
	return train_sim.speed_kmh() if train_sim != null else 0.0

func write_log(msg: String) -> void:
	logs.append("[%s] %s" % [current_plugin_id, msg])

## 仅返回游戏内当前驾驶相机的三维画面，不包含桌面、HUD 或文件写入。
var view_host: Node
var _render_busy := false

func capture_driver_view(size := Vector2i(640,360)) -> Dictionary:
	if size.x < 1 or size.y < 1:
		return {"error":ERR_INVALID_PARAMETER}
	if _render_busy: return {"error":ERR_BUSY}
	if not is_instance_valid(view_host) or not view_host.is_inside_tree() or DisplayServer.get_name()=="headless":
		return {"error":ERR_UNAVAILABLE}
	var cam := view_host.get_viewport().get_camera_3d()
	if cam == null or not cam.current or train_sim == null: return {"error":ERR_UNAVAILABLE}
	if absf(cam.global_basis.z.y)>0.84: return {"error":ERR_UNAVAILABLE}
	_render_busy = true
	var vp := SubViewport.new()
	vp.size = size
	vp.world_3d = cam.get_world_3d()
	vp.render_target_update_mode = SubViewport.UPDATE_ONCE
	view_host.add_child(vp)
	var eye := Camera3D.new()
	vp.add_child(eye)
	eye.global_transform = cam.global_transform
	eye.set_perspective(cam.fov, cam.near, cam.far)
	eye.cull_mask = cam.cull_mask
	eye.environment = cam.environment
	eye.current = true
	var at_s := train_sim.s
	await RenderingServer.frame_post_draw
	_render_busy = false
	if not is_instance_valid(vp): return {"error":ERR_UNAVAILABLE}
	var img := vp.get_texture().get_image()
	vp.queue_free()
	if img == null or img.is_empty() or img.get_size() != size: return {"error":ERR_CANT_ACQUIRE_RESOURCE}
	return {"error":OK, "image":img, "s_m":at_s}
