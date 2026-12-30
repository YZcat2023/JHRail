extends RefCounted

const LIMITS := {"weather":[0,7], "temp_c":[-20,40], "wind_pct":[0,100], "snow_cm":[5,26]}

static func catalog(entries: Dictionary) -> Dictionary:
	var ids := {}
	for id in entries:
		var item: Dictionary = entries[id]
		if not SceneryGenerator.supports_prop(item,"endpoints") and (item.get("builder") is Callable or item.get("_mesh") is Mesh):
			ids[id] = item.get("display_name",item.get("name",id))
	return ids

static func number(value, low: float, high: float) -> bool:
	return (value is float or value is int) and is_finite(value) and value >= low and value <= high

# Validate the complete program before touching either document.
static func compile(raw, ids: Dictionary, track) -> Dictionary:
	if not raw is Dictionary or raw.is_empty() or raw.size() > 2: return {}
	for field in raw:
		if field not in ["place","env"]: return {}
	var env = raw.get("env",{})
	var ops = raw.get("place",[])
	if not env is Dictionary or not ops is Array or ops.size() > 64: return {}
	for k in env:
		if not LIMITS.has(k) or not number(env[k], LIMITS[k][0], LIMITS[k][1]): return {}
		if k == "weather" and int(env[k]) != env[k]: return {}
	var records := []
	for op in ops:
		if not op is Dictionary or op.size() != 4 or not ids.has(op.get("id")): return {}
		if not number(op.get("s"),0,track.length) or not number(op.get("side"),-200,200) or absf(op.side)<4: return {}
		if not number(op.get("yaw"),-360,360): return {}
		var frame: Transform3D = track.sample_transform(op.s)
		var p := frame.origin + frame.basis.x * float(op.side)
		records.append({"id":op.id,"x":p.x,"z":p.z,"bx":p.x,"bz":p.z,"rot":op.yaw,"height":0.0,"snap":false})
	if records.is_empty() and env.is_empty(): return {}
	return {"records":records,"env":env}
