class_name SurfaceNormalManager
extends RefCounted
## 全局参数化凹凸法线层。
##
## 对“没有自定义法线”的 StandardMaterial3D / ORMMaterial3D 材质叠加 detail normal：
## - 已有 normal_texture、detail_normal 或使用 ShaderMaterial 的材质保持原样；
## - 车辆组默认 vehicle_gentle；
## - building / railway_subgrade 组按 pbr_level 在 concrete 与 concrete_rough 间切换；
## - 插件可通过 manifest、register_prop 参数或 PluginAPI.set_pbr_level() 提供策略；
## - 所有默认参数、映射阈值与内置对象绑定都在 config/surface_normals.json。

const DEFAULT_CONFIG_PATH := "res://config/surface_normals.json"
const META_APPLIED := &"jhrail_surface_normal"
## Godot 4.8 的 detail_blend_mode=3 是 Multiply；配合默认白色 detail_albedo 不改变底色。
## detail_enabled 默认 MIX，会把未设置的 detail_albedo 当白色混入，D3D12 下整面发白。
const DETAIL_BLEND_MULTIPLY := 3
const OFF_VALUES := ["none", "off", "custom", "skip", "disabled", "0", "false"]

static var config: Dictionary = {}
static var loaded_path := ""
static var _loaded := false
static var _texture_cache: Dictionary = {}
static var _warned_textures: Dictionary = {}

static func reset() -> void:
	config = {}
	loaded_path = ""
	_loaded = false
	_texture_cache.clear()
	_warned_textures.clear()

static func configure(args: Dictionary = {}) -> void:
	var path := String(args.get("surface-normal-config", DEFAULT_CONFIG_PATH))
	var ok := load_config(path)
	if ok and args.has("surface-normals"):
		config["enabled"] = _truthy(args.get("surface-normals"))

static func _truthy(value: Variant) -> bool:
	if value is bool:
		return bool(value)
	var s := String(value).strip_edges().to_lower()
	return not (s in ["0", "false", "off", "no", "disabled"])

static func load_config(path: String = DEFAULT_CONFIG_PATH) -> bool:
	reset()
	loaded_path = path
	_loaded = true
	if not FileAccess.file_exists(path):
		push_warning("[surface_normals] 配置不存在: %s" % path)
		config = {"enabled": false}
		return false
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		push_warning("[surface_normals] 无法读取配置: %s" % path)
		config = {"enabled": false}
		return false
	var parser := JSON.new()
	var err := parser.parse(f.get_as_text())
	if err != OK or not (parser.data is Dictionary):
		push_warning("[surface_normals] 配置不是合法 JSON 对象: %s (line %d)" % [path, parser.get_error_line()])
		config = {"enabled": false}
		return false
	config = parser.data
	return true

static func _ensure_loaded() -> void:
	if not _loaded:
		load_config(DEFAULT_CONFIG_PATH)

static func is_enabled() -> bool:
	_ensure_loaded()
	return bool(config.get("enabled", false))

static func _profiles() -> Dictionary:
	_ensure_loaded()
	var p = config.get("profiles", {})
	return p if p is Dictionary else {}

static func _groups() -> Dictionary:
	_ensure_loaded()
	var g = config.get("groups", {})
	return g if g is Dictionary else {}

static func normalize_group(raw: Variant) -> String:
	_ensure_loaded()
	var s := String(raw).strip_edges().to_lower()
	if s == "":
		return ""
	var aliases = config.get("aliases", {})
	if aliases is Dictionary and aliases.has(s):
		return String(aliases[s])
	return s

static func group_for_def(def: Dictionary) -> String:
	_ensure_loaded()
	for key in ["surface_group", "surface_type", "normal_group"]:
		if def.has(key):
			var explicit := normalize_group(def[key])
			if explicit != "":
				return explicit
	for key in ["category", "kind"]:
		if def.has(key):
			var from_cat := normalize_group(def[key])
			if _groups().has(from_cat):
				return from_cat
	return ""

static func _explicit_profile(def: Dictionary) -> String:
	for key in ["normal_profile", "surface_normal_profile"]:
		if def.has(key):
			return String(def[key]).strip_edges().to_lower()
	return ""

static func _is_off_value(raw: String) -> bool:
	var s := raw.strip_edges().to_lower()
	return s == "" or s in OFF_VALUES

static func _profile_from_pbr_level(group_cfg: Dictionary, raw_level: Variant) -> String:
	var smooth := String(group_cfg.get("smooth_profile", group_cfg.get("profile", "concrete")))
	var rough := String(group_cfg.get("rough_profile", "concrete_rough"))
	var levels = group_cfg.get("levels", {})
	if not (levels is Dictionary):
		levels = {}
	var numeric := 0.0
	if raw_level is bool:
		numeric = 1.0 if bool(raw_level) else 0.0
	elif raw_level is int or raw_level is float:
		numeric = float(raw_level)
	elif raw_level is String:
		var s := String(raw_level).strip_edges().to_lower()
		if (levels as Dictionary).has(s):
			return String((levels as Dictionary)[s])
		if s in ["high", "rough", "ultra", "heavy", "dense"]:
			return rough
		if s in ["low", "smooth", "light", "fine"]:
			return smooth
		if s.is_valid_float():
			numeric = s.to_float()
		else:
			return String(group_cfg.get("profile", smooth))
	else:
		return String(group_cfg.get("profile", smooth))
	if (levels as Dictionary).has(String.num(numeric)):
		return String((levels as Dictionary)[String.num(numeric)])
	if is_equal_approx(numeric, round(numeric)) and (levels as Dictionary).has(str(int(round(numeric)))):
		return String((levels as Dictionary)[str(int(round(numeric)))])
	var rough_from := float(group_cfg.get("rough_from", 2.0))
	return rough if numeric >= rough_from else smooth

static func resolve_profile(def: Dictionary) -> String:
	_ensure_loaded()
	if not bool(config.get("enabled", false)):
		return ""
	if bool(def.get("custom_normal", false)):
		return ""
	var explicit := _explicit_profile(def)
	if explicit != "":
		if _is_off_value(explicit):
			return ""
		return explicit if _profiles().has(explicit) else ""
	var group := group_for_def(def)
	if group == "" or not _groups().has(group):
		return ""
	var group_cfg: Dictionary = _groups()[group]
	var pbr_field := String(group_cfg.get("pbr_level_field", "pbr_level"))
	var has_level := def.has(pbr_field) or def.has("pbr_level")
	var chosen := ""
	if has_level:
		var raw_level = def[pbr_field] if def.has(pbr_field) else def["pbr_level"]
		chosen = _profile_from_pbr_level(group_cfg, raw_level)
	else:
		chosen = String(group_cfg.get("profile", group_cfg.get("smooth_profile", "")))
	if chosen == "" or not _profiles().has(chosen):
		if chosen != "":
			push_warning("[surface_normals] 未定义的法线配置: %s" % chosen)
		return ""
	return chosen

static func describe_style(def: Dictionary) -> Dictionary:
	var profile_name := resolve_profile(def)
	if profile_name == "":
		return {}
	var profile: Dictionary = _profiles()[profile_name]
	var group := group_for_def(def)
	var group_cfg: Dictionary = {}
	if group != "" and _groups().has(group):
		group_cfg = _groups()[group]
	if group_cfg.is_empty():
		group_cfg = profile
	var strength := float(def.get("normal_strength", def.get("normal_scale", profile.get("strength", 1.0))))
	var uv_scale := float(def.get("normal_uv_scale", profile.get("uv_scale", 0.5)))
	var world_space := bool(def.get("normal_world_space", profile.get("world_space", false)))
	var sharpness := clampf(float(def.get("normal_triplanar_sharpness", group_cfg.get("triplanar_sharpness", profile.get("triplanar_sharpness", 1.0)))), 0.05, 8.0)
	var offset_raw = profile.get("offset", [0.0, 0.0])
	var offset := Vector2.ZERO
	if offset_raw is Array and (offset_raw as Array).size() >= 2:
		offset = Vector2(float(offset_raw[0]), float(offset_raw[1]))
	return {
		"profile": profile_name,
		"group": group,
		"strength": clampf(strength, 0.0, 3.0),
		"uv_scale": maxf(uv_scale, 0.001),
		"world_space": world_space,
		"triplanar_sharpness": sharpness,
		"offset": offset,
		"min_roughness": float(group_cfg.get("min_roughness", profile.get("min_roughness", 0.0))),
		"max_roughness": float(group_cfg.get("max_roughness", profile.get("max_roughness", 1.0))),
		"min_metallic": float(group_cfg.get("min_metallic", profile.get("min_metallic", 0.0))),
		"max_metallic": float(group_cfg.get("max_metallic", profile.get("max_metallic", 1.0))),
		"skip_transparent": bool(group_cfg.get("skip_transparent", profile.get("skip_transparent", true))),
		"skip_emissive": bool(group_cfg.get("skip_emissive", profile.get("skip_emissive", true))),
	}

static func _texture_for(profile_name: String, strength: float) -> Texture2D:
	var profile: Dictionary = _profiles().get(profile_name, {})
	var path := String(profile.get("texture", ""))
	if path == "" or not ResourceLoader.exists(path):
		if not _warned_textures.has(path):
			_warned_textures[path] = true
			push_warning("[surface_normals] 法线贴图不存在: %s" % path)
		return null
	# 源 PNG 以高斜率范围存 8-bit（保住 XY 精度），这里按档位 normal_scale × strength
	# 在 half-float 中缩放到最终强度并生成 mipmap，避免低斜率 8-bit 造成的过渡色阶/抖动。
	var base_scale := float(profile.get("normal_scale", 1.0))
	var k := clampf(strength * base_scale, 0.0, 3.0)
	var key := "%s|%.4f|%.5f" % [profile_name, strength, k]
	if _texture_cache.has(key):
		return _texture_cache[key] as Texture2D
	var src = load(path)
	if not (src is Texture2D):
		return null
	var img: Image = (src as Texture2D).get_image()
	if img == null:
		return null
	if img.is_compressed():
		img.decompress()
	img.convert(Image.FORMAT_RGBA8)
	var w := img.get_width()
	var h := img.get_height()
	var data := img.get_data()
	var count := w * h
	var bytes := PackedByteArray()
	bytes.resize(count * 8)
	for i in count:
		var at := i * 4
		var nx := ((float(data[at]) / 255.0) * 2.0 - 1.0) * k
		var ny := ((float(data[at + 1]) / 255.0) * 2.0 - 1.0) * k
		var nz := sqrt(maxf(0.0, 1.0 - nx * nx - ny * ny))
		var o := i * 8
		bytes.encode_half(o, nx * 0.5 + 0.5)
		bytes.encode_half(o + 2, ny * 0.5 + 0.5)
		bytes.encode_half(o + 4, nz * 0.5 + 0.5)
		bytes.encode_half(o + 6, 1.0)
	var himg := Image.create_from_data(w, h, false, Image.FORMAT_RGBAH, bytes)
	himg.generate_mipmaps()
	var out := ImageTexture.create_from_image(himg)
	_texture_cache[key] = out
	return out

static func _accepts_material(mat: Material, style: Dictionary) -> bool:
	if mat == null or not (mat is BaseMaterial3D):
		return false
	var bm := mat as BaseMaterial3D
	if bm.has_meta("jhrail_no_vehicle_bump"):
		return false
	if bm.has_meta(META_APPLIED):
		return false
	if bm.normal_texture != null:
		return false
	if bm.detail_normal != null:
		return false
	if bool(style.get("skip_transparent", true)) and bm.transparency != BaseMaterial3D.TRANSPARENCY_DISABLED:
		return false
	if bool(style.get("skip_emissive", true)) and bm.emission_enabled:
		return false
	if bm.roughness < float(style["min_roughness"]) or bm.roughness > float(style["max_roughness"]):
		return false
	if bm.metallic < float(style["min_metallic"]) or bm.metallic > float(style["max_metallic"]):
		return false
	return true

static func apply_to_material(mat: Material, def: Dictionary, duplicate_mat: bool = true, owner_id: String = "") -> Material:
	if mat == null:
		return mat
	var style := describe_style(def)
	if style.is_empty() or float(style["strength"]) <= 0.0005:
		return mat
	if not _accepts_material(mat, style):
		return mat
	var tex := _texture_for(String(style["profile"]), float(style["strength"]))
	if tex == null:
		return mat
	var own: Material = mat.duplicate() if duplicate_mat else mat
	var bm := own as BaseMaterial3D
	if bm == null:
		return mat
	bm.detail_enabled = true
	bm.detail_uv_layer = BaseMaterial3D.DETAIL_UV_2
	bm.detail_normal = tex
	bm.detail_albedo = null
	bm.detail_mask = null
	bm.detail_blend_mode = DETAIL_BLEND_MULTIPLY
	bm.uv2_triplanar = true
	bm.uv2_world_triplanar = bool(style["world_space"])
	# 越低三轴投影混合越宽，曲面/倒角处的方向切换越平滑（默认 1.0 较硬）。
	bm.uv2_triplanar_sharpness = float(style["triplanar_sharpness"])
	var s := float(style["uv_scale"])
	bm.uv2_scale = Vector3(s, s, s)
	var off: Vector2 = style["offset"]
	bm.uv2_offset = Vector3(off.x, off.y, 0.0)
	own.set_meta(META_APPLIED, {
		"profile": String(style["profile"]),
		"group": String(style["group"]),
		"owner": owner_id,
		"strength": float(style["strength"]),
		"uv_scale": s,
		"world_space": bool(style["world_space"]),
		"triplanar_sharpness": float(style["triplanar_sharpness"]),
	})
	return own

static func apply_to_mesh(mesh: Mesh, def: Dictionary, owner_id: String = "") -> int:
	if mesh == null:
		return 0
	var applied := 0
	for s in mesh.get_surface_count():
		var src := mesh.surface_get_material(s)
		if src == null:
			continue
		var out := apply_to_material(src, def, true, owner_id)
		if out != src:
			mesh.surface_set_material(s, out)
			applied += 1
	return applied

static func apply_to_tree(root: Node, def: Dictionary, owner_id: String = "") -> int:
	if root == null:
		return 0
	var applied := 0
	if root is MeshInstance3D:
		var mi := root as MeshInstance3D
		if mi.mesh != null:
			if mi.material_override != null:
				var out_override := apply_to_material(mi.material_override, def, true, owner_id)
				if out_override != mi.material_override:
					mi.material_override = out_override
					applied += 1
			else:
				for s in mi.mesh.get_surface_count():
					var base := mi.get_active_material(s)
					if base == null:
						continue
					var out_surface := apply_to_material(base, def, true, owner_id)
					if out_surface != base:
						mi.set_surface_override_material(s, out_surface)
						applied += 1
	for child in root.get_children():
		applied += apply_to_tree(child, def, owner_id)
	return applied

static func apply_builtin_metadata(prop_id: String, def: Dictionary) -> void:
	_ensure_loaded()
	var builtins = config.get("builtins", {})
	if not (builtins is Dictionary):
		return
	var raw = (builtins as Dictionary).get(prop_id, {})
	if raw is Dictionary:
		for key in (raw as Dictionary).keys():
			if not def.has(key):
				def[key] = (raw as Dictionary)[key]

static func builtin_def(prop_id: String) -> Dictionary:
	var d := {}
	apply_builtin_metadata(prop_id, d)
	return d

static func apply_builtin(mat: Material, prop_id: String, duplicate_mat: bool = false, owner_id: String = "builtin") -> Material:
	return apply_to_material(mat, builtin_def(prop_id), duplicate_mat, owner_id)

