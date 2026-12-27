extends Node3D
## One LineFence per track. Spans are already clipped to exclusions and tunnel mouths.
const OFFSET := 4.8
const WIDTH := 2.5
const BLOCK := 65.0
const TEX := "res://assets/textures/concrete/concrete_"
var route: TrackPath
var spans := []
var fixed_style := 0
var outer_only := false
var materials := {}
var batches := {}
var sector_styles := {}
var scenery: SceneryGenerator
const Snow := preload("res://src/weather/fence_snow.gd")
var snow_material := ShaderMaterial.new()
var snow_meshes := {}

func build(parent: Node3D, track: TrackPath, allowed: Array, concrete: Material, steel: Material) -> int:
	route = track
	name = "LineFence"
	var count := 0
	for raw in allowed:
		if not raw is Vector2:
			continue
		var a := clampf(raw.x, 0, track.length)
		var b := clampf(raw.y, a, a + track.length)
		if b - a <= 0.5:
			continue
		var n := maxi(1, roundi((b-a)/WIDTH))
		var closed := track.curve.closed and absf(b-a-track.length) < 0.01
		spans.append([a, (b-a)/n, n, closed])
		count += 2 * (n if closed else n+1)
	_materials(concrete, steel)
	parent.add_child(self)
	return count

func _enter_tree() -> void:
	PropMeshFactory.register_snow_material(snow_material)

func _exit_tree() -> void:
	PropMeshFactory.unregister_snow_material(snow_material)

func _ready() -> void:
	var world := get_parent().get_parent()
	if world != null:
		scenery = world.get_node_or_null("Scenery") as SceneryGenerator
		if "current_route_doc" in world and world.current_route_doc != null:
			fixed_style = int(world.current_route_doc.accessories.fence.get("style", 0))
	if scenery != null and fixed_style in [0,5]:
		scenery.generated.connect(_refresh)
	_refresh()

func _materials(c: StandardMaterial3D, s: StandardMaterial3D) -> void:
	c.albedo_color = Color.WHITE
	c.albedo_texture = load(TEX + "albedo.png")
	c.roughness_texture = load(TEX + "orm.png")
	c.roughness_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_GREEN
	c.normal_enabled = true
	c.normal_texture = load(TEX + "normal.png")
	c.normal_scale = 1.25
	c.uv1_triplanar = true
	c.uv1_world_triplanar = true
	c.uv1_scale = Vector3.ONE * 0.72
	s.albedo_color = Color("214339")
	s.metallic = 0.42
	s.roughness = 0.48
	s.normal_enabled = true
	s.normal_texture = c.normal_texture
	s.normal_scale = 0.18
	s.uv1_triplanar = true
	s.uv1_world_triplanar = true
	var lime := c.duplicate() as StandardMaterial3D
	lime.albedo_color = Color(1.68, 1.66, 1.61)
	var zinc := s.duplicate() as StandardMaterial3D
	zinc.albedo_color = Color("777978")
	materials = {"Cast": c, "Lime": lime, "Frame": s, "Wire": s, "Zinc": zinc}
	# No generic face lifting on hidden slat ends or on individual wire segments.
	for mat in [c, s, lime, zinc]:
		PropMeshFactory.attach_surface_wet_after(mat)
		PropMeshFactory.attach_runoff(mat)
	snow_material.shader = preload("res://src/weather/fence_snow.gdshader")
	snow_meshes = {"SnowRail":Snow.shelf(32), "SnowPost":Snow.shelf(6),
		"SnowCoil":Snow.wire(true), "SnowWire":Snow.wire(false)}

func _refresh(_stats := {}) -> void:
	if is_queued_for_deletion():
		return
	var pads: Array = scenery.building_pads if scenery != null else []
	var field: TerrainField = scenery.field if scenery != null else null
	var seed_id := scenery.base_seed if scenery != null else route.seed_value
	var next := {}
	for i in ceili(route.length/BLOCK):
		var fr := route.sample_transform(minf(route.length, (i+0.5)*BLOCK))
		next[i] = fixed_style if fixed_style else _choose(fr, pads, field, hash([seed_id, i]) & 1)
	if next == sector_styles and not next.values().has(5):
		return
	sector_styles = next
	for child in get_children():
		child.free()
	for span in spans:
		for side in ([1] if outer_only else [-1,1]):
			_span(span, side)

func _choose(fr: Transform3D, pads: Array, field: TerrainField, variant: int) -> int:
	var p := fr.origin
	var density := 0.0
	for pad in pads:
		var d := Vector2(p.x-pad.x, p.z-pad.z).length()
		density += 1.0 - smoothstep(35.0, 115.0, d)
	if density >= 1.55:
		return 3 + variant
	if field != null:
		for side in [-1, 1]:
			var q := fr * Vector3(side*24, 0, 0)
			if field.natural_height_at(q.x,q.z) > p.y - TrackPath.BASE_Y + 1.3:
				return 5
	return 1 + variant

func _span(span: Array, side: int) -> void:
	var n: int = span[2]
	var last := 0
	for i in n:
		var u: float = span[0]+i*span[1]
		var a := _foot(u, side)
		var b := _foot(u+span[1], side)
		var style: int = sector_styles[floori(fposmod(u+span[1]*0.5,route.length)/BLOCK)]
		var axis := b-a
		axis.y = 0
		var x := axis.normalized()
		var fr := Transform3D(Basis(x, Vector3.UP, x.cross(Vector3.UP)), a)
		_panel(fr, axis.length(), side, style, last, i == n-1 and not span[3])
		last = style
		if i%32 == 31 or i == n-1:
			_flush()

func _foot(u: float, side: int) -> Vector3:
	var f := route.sample_transform(u)
	var p := f.origin + Vector3(f.basis.x.x,0,f.basis.x.z).normalized()*OFFSET*side
	p.y -= TrackPath.BASE_Y
	return p

func _panel(f: Transform3D, w: float, side: int, kind: int, prev: int, end: bool) -> void:
	var h := 1.98
	if kind == 5:
		h = 2.18
		if scenery != null and scenery.field != null:
			var q := f * Vector3(w/2,0,side*19)
			h += snappedf(clampf(scenery.field.natural_height_at(q.x,q.z)-f.origin.y,-1,3)*0.22,0.22)
	var mat := "Lime" if kind in [4,5] else "Cast"
	for at in ([0.0,w] if end else [0.0]):
		var thin: bool = kind == 1 and (prev == 1 or prev == 0 or at == w)
		var width := 0.066 if thin else 0.16
		_box(f,"Frame" if thin else mat,at,(h-0.16)/2,width,h+0.24,width)
		if not thin:
			_box(f,mat,at,h+0.09,0.19,0.055,0.19)
			_box(f,"SnowPost",at,h+0.1175,0.19,1.0,0.19)
		if kind == 2:
			_box(f,mat,at,-0.035,0.38,0.13,0.38)
	if kind in [3,5]:
		_box(f,mat,w/2,0.015,w,0.31,0.155)
		_box(f,mat,w/2,h-0.06,w,0.12,0.16)
		_box(f,"SnowRail",w/2,h,w,1.0,0.16)
		_box(f,"SnowCoil",w/2,h+0.21,w,1.0,1.0)
		_box(f,"SnowWire",w/2,h+0.21,w,1.0,1.0)
		var pitch := (w-0.16)/12
		for j in range(1,12):
			_box(f,mat,0.08+j*pitch,h/2,pitch*0.52,h-0.18,0.105)
		_box(f,"Zinc",0,h+0.22,0.023,0.45,0.023)
		_box(f,"Zinc",w/2,h+0.21,w,0.009,0.009)
		var p := Vector3(0,h+0.21,Snow.RADIUS)
		for j in range(1,Snow.STEPS+1):
			var angle := TAU*Snow.TWISTS*j/Snow.STEPS
			var q := Vector3(w*j/Snow.STEPS,h+0.21+Snow.RADIUS*sin(angle),Snow.RADIUS*cos(angle))
			_link(f,"Zinc",p,q,0.008)
			p = q
		return
	var base: float = [0.0,0.39,0.065,0.0,1.31][kind]
	if kind != 2:
		_box(f,mat,w/2,(base-0.18)/2,w,base+0.18,0.2)
		_box(f,mat,w/2,base-0.04,w,0.08,0.24)
		_box(f,"SnowRail",w/2,base,w,1.0,0.24)
	_box(f,"SnowRail",w/2,h+0.0225,w,1.0,0.04)
	for y in [base+0.045,h]:
		_box(f,"Frame",w/2,y,w,0.045,0.04)
	var bend := Vector3(0,0.34,side*0.15)
	for at in [0.094,w-0.094]:
		_box(f,"Frame",at,(base+h)/2,0.039,h-base,0.04)
		_link(f,"Frame",Vector3(at,h,0),Vector3(at,h,0)+bend,0.037)
		if kind == 2:
			for y in [0.29,1.04,1.83]:
				_box(f,"Frame",at,y,0.115,0.046,0.055)
	var cols := maxi(2,roundi((w-0.19)/0.077))
	for j in range(1,cols):
		var at := 0.095+(w-0.19)*j/cols
		_box(f,"Wire",at,(base+h)/2,0.007,h-base,0.007)
		_link(f,"Wire",Vector3(at,h,0),Vector3(at,h,0)+bend,0.007)
	var rows := ceili((h-base)/0.17)
	for j in range(1,rows):
		_box(f,"Wire",w/2,base+(h-base)*j/rows,w-0.19,0.007,0.007,0.005)
	for t in [0.43,0.88]:
		_box(f,"Wire",w/2,h+bend.y*t,w-0.19,0.008,0.008,bend.z*t)
		_box(f,"SnowWire",w/2,h+bend.y*t,w-0.19,1.0,1.0,bend.z*t)

func _box(f: Transform3D, key: String, x: float, y: float, w: float, h: float, depth: float, z := 0.0) -> void:
	_add(key,f*Transform3D(Basis.from_scale(Vector3(w,h,depth)),Vector3(x,y,z)))

func _link(f: Transform3D, key: String, a: Vector3, b: Vector3, width: float) -> void:
	var basis := Basis(Quaternion(Vector3.UP,(b-a).normalized())).scaled_local(Vector3(width,a.distance_to(b)+0.002,width))
	_add(key,f*Transform3D(basis,(a+b)/2))

func _add(key: String, xf: Transform3D) -> void:
	if not batches.has(key):
		batches[key] = []
	batches[key].append(xf)

func _flush() -> void:
	for key in batches:
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		var snow := snow_meshes.has(key)
		mm.mesh = snow_meshes[key] if snow else BoxMesh.new()
		mm.instance_count = batches[key].size()
		for k in mm.instance_count:
			mm.set_instance_transform(k,batches[key][k])
		var node := MultiMeshInstance3D.new()
		node.name = key
		node.multimesh = mm
		node.material_override = snow_material if snow else materials[key]
		if snow:
			node.extra_cull_margin = 0.20
			node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		if key in ["Wire","Zinc","SnowCoil","SnowWire"]:
			node.visibility_range_end = 125
			node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(node,true)
	batches.clear()
