class_name VehicleRegistry
extends RefCounted
## 车辆插件注册表：扫描 plugins/vehicles/<id>/manifest.json，解析 base / variant，
## 将 JSON 数据构造为 PoweredVehicle 或 TrailerVehicle。
##
## 约定：
## - vehicles 字典中的每个条目都有 role = "base" | "variant"；
## - variant 通过 base 字段继承任意基型，可省略转向架与车内视角文件；显式写 false / [] / "" 可清空；
## - 清单顶层 fallback（或调用方传入的 fallback_override）必须是任意一个 base 的 id，
##   当目标条目缺失或没有任何可显示/动力/声音参数时，退回该基型。

const VEHICLE_DIR := "res://plugins/vehicles"
const MANIFEST_NAME := "manifest.json"
const SCHEMA := "jhrail.vehicle/1"
const KMH_TO_MPS := 1.0 / 3.6
const MPH_TO_MPS := 0.44704
const _PART_KEYS := ["model_path", "model", "file", "engine_sound", "horn_sound", "bogey", "interior_file", "length_m", "mass_t", "mass_kg"]

static func list_manifests(dir_path: String = VEHICLE_DIR) -> Array:
	var out: Array = []
	var da := DirAccess.open(dir_path)
	if da == null:
		return out
	var subs := da.get_directories()
	subs.sort()
	for sub in subs:
		if String(sub).begins_with(".") or String(sub).begins_with("_"):
			continue
		var base_dir := dir_path.path_join(String(sub))
		var path := base_dir.path_join(MANIFEST_NAME)
		if not FileAccess.file_exists(path):
			path = base_dir.path_join("vehicle.json")
		if not FileAccess.file_exists(path):
			continue
		var m := _read_manifest(path)
		if not m.is_empty():
			out.append(m)
	if dir_path == VEHICLE_DIR:
		var installed := DirAccess.open("user://plugins")
		if installed != null:
			for folder in installed.get_directories():
				var entry := installed_manifest("user://plugins".path_join(folder))
				if not entry.is_empty():
					out.append(entry)
	return out

static func installed_manifest(folder: String) -> Dictionary:
	for file in ["manifest.json", "vehicle.json", "plugin.json"]:
		var path := folder.path_join(file)
		if not FileAccess.file_exists(path):
			continue
		var m := _read_manifest(path)
		if m.has("vehicles"):
			return m
		if file != "plugin.json" or String(m.get("id", "")).is_empty():
			continue
		if m.get("surface_group") == "vehicle" or m.get("category") in ["车辆与编组", "车辆", "vehicle"] or m.get("scenery_category") == "vehicle":
			var id := String(m.id)
			if m.has("model") or m.has("model_path"):
				return {"id": id, "_dir": folder, "_path": path, "vehicles": {id: m}}
	return {}

## Read the catalogue once, without loading vehicle scenes. Inherited templates
## aren't additional vehicles, and broken entries mustn't duplicate a fallback.
static func catalog(dir_path: String = VEHICLE_DIR) -> Array[VehicleSpec]:
	var records := _collect_records(list_manifests(dir_path))
	var templates := {}
	for record in records.values():
		if record.has("base"):
			templates[record.base] = true
	var result: Array[VehicleSpec] = []
	for id in records:
		if templates.has(id) and _is_base(records[id]) and not records[id].get("show_in_catalog",false):
			continue
		var data := _resolve_record(id, records, {})
		if _is_displayable(data):
			result.append(_spec_from_data(id, data))
	result.sort_custom(func(a: VehicleSpec, b: VehicleSpec) -> bool:
		if a.kind != b.kind:
			return a.kind == "powered"
		return a.model_name.naturalnocasecmp_to(b.model_name) < 0
	)
	return result

static func build(vehicle_id: String, dir_path: String = VEHICLE_DIR, fallback_override: String = "") -> VehicleSpec:
	return build_from_manifests(list_manifests(dir_path), vehicle_id, fallback_override)

static func build_from_manifests(manifests: Array, vehicle_id: String, fallback_override: String = "") -> VehicleSpec:
	var records := _collect_records(manifests)
	if records.is_empty():
		return null
	var wanted := vehicle_id.strip_edges()
	var rec := _resolve_record(wanted, records, {})
	var fallback_used := false
	var fallback_id := ""
	if rec.is_empty() or not _is_displayable(rec):
		var picked := _pick_fallback(wanted, rec, records, fallback_override)
		if picked.is_empty():
			return null
		fallback_id = String(picked.get("_record_id", ""))
		rec = picked
		fallback_used = true
	var spec := _spec_from_data(wanted if not fallback_used else fallback_id, rec)
	if spec != null:
		spec.used_fallback = fallback_used
		spec.fallback_id = fallback_id
	return spec

static func build_from_manifest(manifest: Dictionary, vehicle_id: String, fallback_override: String = "") -> VehicleSpec:
	return build_from_manifests([manifest], vehicle_id, fallback_override)

static func _read_manifest(path: String) -> Dictionary:
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return {}
	var parsed = JSON.parse_string(f.get_as_text())
	if not (parsed is Dictionary):
		return {}
	var m: Dictionary = (parsed as Dictionary).duplicate(true)
	m["_path"] = path
	m["_dir"] = path.get_base_dir()
	return m

static func _prepare_manifest(m: Dictionary) -> Dictionary:
	var out: Dictionary = m.duplicate(true)
	if not out.has("_dir"):
		out["_dir"] = VEHICLE_DIR
	if not out.has("_path"):
		out["_path"] = String(out["_dir"]).path_join(MANIFEST_NAME)
	out["_id"] = String(out.get("id", "vehicle"))
	out["_fallback"] = String(out.get("fallback", ""))
	var units = out.get("units", {})
	out["_units"] = units if units is Dictionary else {}
	return out

static func _collect_records(manifests: Array) -> Dictionary:
	var records: Dictionary = {}
	for raw_m in manifests:
		if not (raw_m is Dictionary):
			continue
		var m := _prepare_manifest(raw_m as Dictionary)
		var vehicles = m.get("vehicles", {})
		if vehicles is Array:
			var as_dict: Dictionary = {}
			for item in vehicles:
				if item is Dictionary and String((item as Dictionary).get("id", "")) != "":
					as_dict[String((item as Dictionary)["id"])] = item
			vehicles = as_dict
		if not (vehicles is Dictionary):
			continue
		for key in (vehicles as Dictionary).keys():
			var rid := String(key)
			var rec = (vehicles as Dictionary)[key]
			if not (rec is Dictionary):
				continue
			var r: Dictionary = (rec as Dictionary).duplicate(true)
			if String(r.get("id", "")) == "":
				r["id"] = rid
			# 在继承前解析相对路径，跨包变体沿用基型包内的侧视图。
			if r.has("side_view_path") and not r.has("side_view"):
				r["side_view"] = r.side_view_path
			if r.has("side_view"):
				r.side_view = _resolve_path(String(r.side_view), String(m._dir)) if _non_empty(r.side_view) else ""
			elif r.has("base") and (r.has("model") or r.has("model_path") or r.has("file")):
				r["side_view"] = ""
			r["_record_id"] = rid
			r["_manifest_id"] = String(m["_id"])
			r["_manifest_path"] = String(m["_path"])
			r["_manifest_dir"] = String(m["_dir"])
			r["_manifest_fallback"] = String(m["_fallback"])
			r["_manifest_units"] = (m["_units"] as Dictionary).duplicate(true)
			if not r.has("role"):
				r["role"] = "variant" if String(r.get("base", "")) != "" else "base"
			records[rid] = r
	return records

static func _deep_merge(base_data: Dictionary, over_data: Dictionary) -> Dictionary:
	var out: Dictionary = base_data.duplicate(true)
	for key in over_data.keys():
		var v = over_data[key]
		if out.has(key) and out[key] is Dictionary and v is Dictionary:
			out[key] = _deep_merge(out[key] as Dictionary, v as Dictionary)
		elif v is Array or v is Dictionary:
			out[key] = v.duplicate(true)
		else:
			out[key] = v
	return out

static func _resolve_record(record_id: String, records: Dictionary, visiting: Dictionary) -> Dictionary:
	if not records.has(record_id):
		return {}
	if visiting.has(record_id):
		return {}
	visiting[record_id] = true
	var raw: Dictionary = records[record_id]
	var out: Dictionary = raw.duplicate(true)
	var base_id := String(raw.get("base", ""))
	if base_id != "":
		var base_rec := _resolve_record(base_id, records, visiting)
		if not base_rec.is_empty():
			out = _deep_merge(base_rec, raw)
			out["_base_id"] = base_id
	visiting.erase(record_id)
	out["_record_id"] = record_id
	out["_manifest_id"] = String(raw.get("_manifest_id", ""))
	out["_manifest_path"] = String(raw.get("_manifest_path", ""))
	out["_manifest_dir"] = String(raw.get("_manifest_dir", ""))
	out["_manifest_fallback"] = String(raw.get("_manifest_fallback", ""))
	out["_manifest_units"] = raw.get("_manifest_units", {})
	return out

static func _non_empty(v) -> bool:
	if v == null:
		return false
	if v is String:
		return not (v as String).strip_edges().is_empty()
	if v is Array:
		return not (v as Array).is_empty()
	if v is Dictionary:
		return not (v as Dictionary).is_empty()
	if v is bool:
		return v
	return true

static func _is_displayable(rec: Dictionary) -> bool:
	for key in _PART_KEYS:
		if rec.has(key) and _non_empty(rec[key]):
			return true
	return false

static func _is_base(rec: Dictionary) -> bool:
	var role := String(rec.get("role", "base")).to_lower()
	return role == "base" or String(rec.get("base", "")) == ""

static func _pick_fallback(requested_id: String, requested_rec: Dictionary, records: Dictionary, fallback_override: String) -> Dictionary:
	var candidates: Array[String] = []
	var override_id := fallback_override.strip_edges()
	if override_id != "":
		candidates.append(override_id)
	var declared := String(requested_rec.get("_manifest_fallback", "")) if not requested_rec.is_empty() else ""
	if declared != "" and not (declared in candidates):
		candidates.append(declared)
	# 再尝试与目标同一清单中的任意 base（按清单内顺序），最后尝试全局任意 base。
	if not requested_rec.is_empty():
		var manifest_id := String(requested_rec.get("_manifest_id", ""))
		var ordered: Array = records.keys()
		ordered.sort()
		for key in ordered:
			var r: Dictionary = records[key]
			if String(r.get("_manifest_id", "")) != manifest_id:
				continue
			if _is_base(r) and not (String(key) in candidates):
				candidates.append(String(key))
	var ordered_all: Array = records.keys()
	ordered_all.sort()
	for key in ordered_all:
		var r2: Dictionary = records[key]
		if _is_base(r2) and not (String(key) in candidates):
			candidates.append(String(key))
	for cid in candidates:
		if cid == requested_id or not records.has(cid):
			continue
		var r3: Dictionary = records[cid]
		if not _is_base(r3):
			continue
		var resolved := _resolve_record(cid, records, {})
		if not resolved.is_empty() and _is_displayable(resolved):
			return resolved
	return {}

static func _resolve_path(raw_path: String, manifest_dir: String) -> String:
	var p := raw_path.strip_edges()
	if p == "" or p.begins_with("res://") or p.begins_with("user://") or p.is_absolute_path():
		return p
	return manifest_dir.path_join(p) if manifest_dir != "" else p

static func _num(d: Dictionary, keys: Array, default_value: float) -> float:
	for key in keys:
		if d.has(key) and d[key] != null:
			return float(d[key])
	return default_value

static func _vec3(v, fallback: Vector3) -> Vector3:
	if v is Vector3:
		return v as Vector3
	if v is Array and (v as Array).size() >= 3:
		var a: Array = v
		return Vector3(float(a[0]), float(a[1]), float(a[2]))
	return fallback

static func _parse_aabb(v) -> Variant:
	if v is AABB:
		return v as AABB
	if v is Array and (v as Array).size() >= 6:
		var a: Array = v
		return AABB(Vector3(float(a[0]), float(a[1]), float(a[2])), Vector3(float(a[3]), float(a[4]), float(a[5])))
	if v is Dictionary:
		var d: Dictionary = v
		if d.has("min") and d.has("max"):
			var lo := _vec3(d["min"], Vector3.ZERO)
			var hi := _vec3(d["max"], Vector3.ZERO)
			return AABB(lo, hi - lo)
		if d.has("position") and d.has("size"):
			return AABB(_vec3(d["position"], Vector3.ZERO), _vec3(d["size"], Vector3.ZERO))
	return null

static func _apply_camera_data(spec: VehicleSpec, d: Dictionary) -> void:
	if d.has("eye_local"):
		spec.eye_local = _vec3(d["eye_local"], spec.eye_local)
		spec.eye_local_overridden = true
	if d.has("orbit_anchor"):
		spec.orbit_anchor = _vec3(d["orbit_anchor"], spec.orbit_anchor)
		spec.orbit_anchor_overridden = true
	if d.has("pick_bounds"):
		var box = _parse_aabb(d["pick_bounds"])
		if box != null:
			spec.pick_bounds = box as AABB
			spec.pick_bounds_overridden = true

static func _apply_interior_file(spec: VehicleSpec, raw_path: String, manifest_dir: String) -> void:
	var path := _resolve_path(raw_path, manifest_dir)
	if path == "":
		return
	if not FileAccess.file_exists(path) and not ResourceLoader.exists(path):
		return
	spec.interior_file = path
	var ext := path.get_extension().to_lower()
	if ext == "json":
		var f := FileAccess.open(path, FileAccess.READ)
		if f == null:
			return
		var parsed = JSON.parse_string(f.get_as_text())
		if parsed is Dictionary:
			var idata: Dictionary = parsed
			_apply_camera_data(spec, idata)
			var scene_path := String(idata.get("scene", ""))
			if scene_path != "":
				spec.interior_scene = _resolve_path(scene_path, path.get_base_dir())
	elif ext == "tscn" or ext == "scn" or ext == "glb" or ext == "gltf":
		spec.interior_scene = path

static func _apply_smoke_data(pv: PoweredVehicle, data: Dictionary) -> void:
	# smoke: { "position": [x,y,z], "type": "diesel"|"steam", "size": 0.1..1.0 }
	# 也接受平铺的 smoke_position / smoke_type / smoke_size。
	var smoke: Dictionary = data.get("smoke", {}) if data.get("smoke", {}) is Dictionary else {}
	var has_smoke := not smoke.is_empty() or data.has("smoke_position") or data.has("smoke_type") or data.has("smoke_size")
	if not has_smoke:
		return
	pv.smoke_configured = true
	pv.smoke_position = _vec3(smoke.get("position", data.get("smoke_position", pv.smoke_position)), pv.smoke_position)
	var raw_type := String(smoke.get("type", data.get("smoke_type", pv.traction_type))).strip_edges().to_lower()
	match raw_type:
		"exhaust", "black", "fuel":
			raw_type = "diesel"
		"white", "vapor", "vapour":
			raw_type = "steam"
	pv.smoke_type = raw_type if raw_type in ["diesel", "steam"] else (pv.traction_type if pv.traction_type in ["diesel", "steam"] else "")
	pv.smoke_size = clampf(_num(smoke, ["size"], _num(data, ["smoke_size"], pv.smoke_size)), 0.1, 1.0)

static func _apply_bogey_data(spec: VehicleSpec, v) -> void:
	if v == null:
		return
	spec.bogey_specified = true
	spec.bogey_nodes = PackedStringArray()
	if v is bool:
		if bool(v):
			spec.bogey_nodes.append("bogey*")
	elif v is String:
		if String(v).strip_edges() != "":
			spec.bogey_nodes.append(String(v).strip_edges())
	elif v is Array:
		for item in (v as Array):
			var s := String(item).strip_edges()
			if s != "":
				spec.bogey_nodes.append(s)

static func _spec_from_data(requested_id: String, data: Dictionary) -> VehicleSpec:
	var type_name := String(data.get("kind", "trailer")).to_lower()
	var spec: VehicleSpec = PoweredVehicle.new() if type_name == "powered" else TrailerVehicle.new()
	spec.id = String(data.get("id", requested_id))
	spec.display_name = String(data.get("display_name", data.get("name", spec.id)))
	spec.model_name = String(data.get("model_name", data.get("_manifest_id", "")))
	spec.variant_of = String(data.get("_base_id", ""))
	spec.manifest_id = String(data.get("_manifest_id", ""))
	spec.manifest_path = String(data.get("_manifest_path", ""))
	spec.cargo = String(data.get("cargo", ""))
	spec.summary = String(data.get("summary", data.get("description", "")))
	var manifest_dir := String(data.get("_manifest_dir", VEHICLE_DIR))
	var units: Dictionary = data.get("_manifest_units", {}) if data.get("_manifest_units", {}) is Dictionary else {}
	spec.region = String(data.get("region", units.get("region", "CN"))).to_upper()
	spec.speed_unit = String(data.get("speed_unit", units.get("speed", ""))).to_lower()
	if spec.speed_unit == "":
		spec.speed_unit = "mph" if spec.region == "US" else "km/h"
	if spec.speed_unit == "kmh":
		spec.speed_unit = "km/h"
	if spec.speed_unit != "mph":
		spec.speed_unit = "km/h"

	spec.length_m = _num(data, ["length_m"], spec.length_m)
	spec.mass_kg = _num(data, ["mass_kg"], spec.mass_kg)
	if data.has("mass_t"):
		spec.mass_kg = _num(data, ["mass_t"], spec.mass_kg / 1000.0) * 1000.0
	elif data.has("mass"):
		spec.mass_kg = _num(data, ["mass"], spec.mass_kg / 1000.0) * 1000.0

	if data.has("max_speed_mps"):
		spec.max_speed_mps = _num(data, ["max_speed_mps"], spec.max_speed_mps)
	elif data.has("max_speed_kmh"):
		spec.max_speed_mps = _num(data, ["max_speed_kmh"], spec.max_speed_mps * 3.6) * KMH_TO_MPS
	elif data.has("max_speed_mph"):
		spec.max_speed_mps = _num(data, ["max_speed_mph"], spec.max_speed_mps * 2.236936292) * MPH_TO_MPS
	elif data.has("max_speed"):
		var raw_speed := float(data["max_speed"])
		spec.max_speed_mps = raw_speed * (MPH_TO_MPS if spec.speed_unit == "mph" else KMH_TO_MPS)

	var brake: Dictionary = data.get("brake", {}) if data.get("brake", {}) is Dictionary else {}
	spec.brake_force_n = _num(brake, ["service_kn"], _num(data, ["brake_force_kn"], spec.brake_force_n / 1000.0)) * 1000.0
	spec.emergency_brake_n = _num(brake, ["emergency_kn"], _num(data, ["emergency_brake_kn"], spec.emergency_brake_n / 1000.0)) * 1000.0
	if data.has("brake_force_n"):
		spec.brake_force_n = _num(data, ["brake_force_n"], spec.brake_force_n)
	if data.has("emergency_brake_n"):
		spec.emergency_brake_n = _num(data, ["emergency_brake_n"], spec.emergency_brake_n)

	var res: Dictionary = data.get("resistance", {}) if data.get("resistance", {}) is Dictionary else {}
	spec.davis_a = _num(res, ["a"], _num(data, ["davis_a"], spec.davis_a))
	spec.davis_b = _num(res, ["b"], _num(data, ["davis_b"], spec.davis_b))
	spec.davis_c = _num(res, ["c"], _num(data, ["davis_c"], spec.davis_c))

	if spec is PoweredVehicle:
		var pv := spec as PoweredVehicle
		var trac: Dictionary = data.get("traction", {}) if data.get("traction", {}) is Dictionary else {}
		pv.traction_type = String(trac.get("type", data.get("traction_type", pv.traction_type)))
		pv.power_w = _num(trac, ["power_kw"], _num(data, ["power_kw"], pv.power_w / 1000.0)) * 1000.0
		pv.max_traction_n = _num(trac, ["max_traction_kn"], _num(data, ["max_traction_kn"], pv.max_traction_n / 1000.0)) * 1000.0
		pv.adhesion_dry = _num(trac, ["adhesion_dry"], _num(data, ["adhesion_dry"], pv.adhesion_dry))
		_apply_smoke_data(pv, data)
	elif spec is TrailerVehicle:
		var tv := spec as TrailerVehicle
		tv.payload_kg = _num(data, ["payload_kg"], tv.payload_kg)
		if data.has("payload_t"):
			tv.payload_kg = _num(data, ["payload_t"], tv.payload_kg / 1000.0) * 1000.0
		tv.braked = bool(data.get("braked", tv.braked))

	spec.side_view_path = String(data.get("side_view", ""))
	var model_raw := ""
	for key in ["model_path", "model", "file"]:
		if data.has(key) and _non_empty(data[key]):
			model_raw = String(data[key])
			break
	if model_raw != "":
		spec.model_path = _resolve_path(model_raw, manifest_dir)
	for key in ["horn_sound", "horn_sound_path"]:
		if data.has(key) and _non_empty(data[key]):
			spec.horn_sound_path = _resolve_path(String(data[key]), manifest_dir)
			break
	for key in ["engine_sound", "engine_sound_path"]:
		if data.has(key) and _non_empty(data[key]):
			spec.engine_sound_path = _resolve_path(String(data[key]), manifest_dir)
			break

	# 先读车内视角文件，再让 manifest 的 camera 字段显式覆盖。
	if data.has("interior_file"):
		if _non_empty(data["interior_file"]):
			_apply_interior_file(spec, String(data["interior_file"]), manifest_dir)
		else:
			spec.interior_file = ""
			spec.interior_scene = ""
	var camera: Dictionary = data.get("camera", {}) if data.get("camera", {}) is Dictionary else {}
	_apply_camera_data(spec, camera)
	_apply_camera_data(spec, data)

	if data.has("bogey"):
		_apply_bogey_data(spec, data["bogey"])
	if data.has("lights") and data["lights"] is Dictionary:
		spec.lights = (data["lights"] as Dictionary).duplicate(true)
	if data.has("animations") and data["animations"] is Array:
		spec.animations = (data["animations"] as Array).duplicate(true)
	spec.raw = data.duplicate(true)
	preload("vehicle_edits.gd").apply(spec)
	return spec
