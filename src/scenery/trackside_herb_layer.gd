class_name TracksideHerbLayer
extends Node3D
## 单种轨旁草本群落：确定种子、区域斑块频率、常量株数预算、近远 LOD 与禁植掩码。
const BASE := preload("res://src/scenery/herb_mesh.gd")
const CELL := 16.0
const NEAR := 7.0
const FAR := 32.0
var id := ""
var plant: Script
var spec: Dictionary = {}
var _material := BASE.material()
var _meshes := {}
var _cells := {}
var _batches: Array[MultiMeshInstance3D] = []
var _stages: Array[int] = [-1, -1]
var _last_eye := Vector3.INF
var _calendar: WeatherModel.Calendar
var _month := 0
var _clear: Array = []
var _enabled := true
var _low := false
var _range := FAR
var plant_count := 0
var cluster_count := 0

func _init() -> void:
	for i in 4:
		var batch := MultiMeshInstance3D.new()
		batch.name=("Near" if i<2 else "Far")+str(i%2)
		batch.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		batch.multimesh=MultiMesh.new()
		batch.multimesh.transform_format=MultiMesh.TRANSFORM_3D
		add_child(batch)
		_batches.append(batch)

func configure(species_id: String, plant_script: Script, profile: Dictionary) -> void:
	id=species_id
	plant=plant_script
	spec=profile.duplicate(true)
	_last_eye=Vector3.INF

func begin_scatter() -> void:
	_cells.clear()
	plant_count=0
	cluster_count=0
	_last_eye=Vector3.INF

func add_patch(field: TerrainField, track: TrackPath, mask: Image, rect: Rect2, distance: float, side: float, rng: RandomNumberGenerator) -> void:
	if field==null or track==null or mask==null or mask.is_empty():
		return
	var center=track.point_at(distance,side*rng.randf_range(4.7,10.2))
	var size:=Vector2(mask.get_size())
	var size_range: Array=spec.get("cluster_size",[18,46])
	var population:=rng.randi_range(int(size_range[0]),int(size_range[1]))
	var satellites: Array=[]
	var satellites_count:=rng.randi_range(1,3)
	for i in satellites_count:
		satellites.append([
			rng.randf_range(-11.5,11.5),
			rng.randf_range(-4.5,4.5),
			rng.randf_range(0.21,0.37)])
	for i in population:
		if rng.randf()<0.075:
			continue
		var stream:=rng.randf()
		var along: float
		var lateral: float
		if stream<0.71:
			along=rng.randfn(0.0,4.8)
			lateral=rng.randfn(0.0,2.0)
		elif stream<0.91:
			var blob: Array=satellites[rng.randi_range(0,satellites.size()-1)]
			along=float(blob[0])+rng.randfn(0.0,2.8)
			lateral=float(blob[1])+rng.randfn(0.0,1.5)
		else:
			along=rng.randfn(0.0,9.0)
			lateral=rng.randfn(0.0,5.0)
		var p=center+track.sample_transform(distance).basis.x*lateral
		p=track.point_at(distance+along,side*rng.randf_range(4.3,10.7)+lateral)
		var xz:=Vector2(p.x,p.z)
		if not rect.has_point(xz):
			continue
		var texel:=Vector2i((xz-rect.position)/rect.size*size)
		texel.x=clampi(texel.x,0,mask.get_width()-1)
		texel.y=clampi(texel.y,0,mask.get_height()-1)
		if not field.in_bounds(p.x,p.z) or mask.get_pixelv(texel).r<0.10 or field.is_cut_face(p.x,p.z) or field.distance_to_track(p.x,p.z)<3.6:
			continue
		p.y=field.mesh_height_at(p.x,p.z)
		var cohort:=rng.randi_range(0,1)
		var key:=Vector2i(floori(p.x/CELL),floori(p.z/CELL))
		if not _cells.has(key):
			_cells[key]=[[],[]]
		var yaw:=rng.randf_range(-PI,PI)
		var scale:=rng.randf_range(0.78,1.25)*(0.88 if stream>0.91 else 1.0)
		_cells[key][cohort].append(Transform3D(Basis(Vector3.UP,yaw).scaled(Vector3.ONE*scale),p))
		plant_count+=1
	cluster_count+=1

func set_clear(areas: Array) -> void:
	_clear=areas
	_last_eye=Vector3.INF

func _excluded(p: Vector3) -> bool:
	for area in _clear:
		if area.has("rect"):
			if JHRailRouteDoc.clear_rect(area).grow(0.0001).has_point(Vector2(p.x,p.z)): return true
			continue
		if Vector2(p.x-float(area.x),p.z-float(area.z)).length_squared()<float(area.r)*float(area.r):
			return true
	return false

func set_quality(active: bool,low: bool,radius: float) -> void:
	var next_range:=minf(radius,FAR)
	if active==_enabled and low==_low and is_equal_approx(_range,next_range):
		return
	_enabled=active
	visible=active
	set_process(active)
	_low=low
	_range=next_range
	_last_eye=Vector3.INF

func set_wind(direction: Vector2,strength: float) -> void:
	_material.set_shader_parameter("breeze",direction*strength)

func set_weather(wetness: float,frost: float) -> void:
	_material.set_shader_parameter("wetness",wetness)
	_material.set_shader_parameter("frost",frost)

func set_calendar(month: int,calendar: WeatherModel.Calendar) -> void:
	if month==_month and calendar==_calendar:
		return
	_month=month
	_calendar=calendar
	for i in 2:
		var stage:=int(plant.call("stage_for",calendar.local_month(month),calendar.region,i))
		if _stages[i]!=stage:
			_stages[i]=stage
			_last_eye=Vector3.INF

func get_stats() -> Dictionary:
	return {"id":id,"plants":plant_count,"patches":cluster_count,"stages":_stages.duplicate(),
		"visible":visible,"enabled":_enabled,"range_m":_range,"cohorts":_batches.map(func(b):return b.multimesh.visible_instance_count)}

func _process(_delta: float) -> void:
	if _calendar==null:
		return
	var cam:=get_viewport().get_camera_3d()
	if cam!=null:
		stream(cam.global_position)

func stream(eye: Vector3) -> void:
	if _last_eye.distance_squared_to(eye)<0.36:
		return
	_last_eye=eye
	var groups: Array=[[],[],[],[]]
	var tile:=Vector2i(floori(eye.x/CELL),floori(eye.z/CELL))
	var radius:=ceili(_range/CELL)
	for x in range(tile.x-radius,tile.x+radius+1):
		for z in range(tile.y-radius,tile.y+radius+1):
			var key:=Vector2i(x,z)
			if not _cells.has(key):
				continue
			for cohort in 2:
				if _stages[cohort]<=BASE.Stage.DORMANT:
					continue
				for xf: Transform3D in _cells[key][cohort]:
					var d:=eye.distance_squared_to(xf.origin)
					if d>_range*_range or _excluded(xf.origin):
						continue
					var lod:=0 if not _low and d<NEAR*NEAR else 2
					groups[cohort+lod].append(xf)
	for i in 4:
		var mm:=_batches[i].multimesh
		var count: int=groups[i].size()
		if count>0:
			var stage:=_stages[i%2]
			var key:=Vector2i(stage,i)
			if not _meshes.has(key):
				var specimen=plant.new()
				_meshes[key]=specimen.build(stage,i%2,i>=2,_material)
			if mm.mesh!=_meshes[key]:
				mm.mesh=_meshes[key]
			if mm.instance_count<count:
				mm.instance_count=maxi(8,count*2)
			for j in count:
				mm.set_instance_transform(j,groups[i][j])
		mm.visible_instance_count=count
