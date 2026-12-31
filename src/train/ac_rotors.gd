extends Node3D
## Independent impellers, never the fixed guards or the saloon ceiling fans.
static var blades: Array[ArrayMesh] = []
var running := true
var _weather: WeatherModel
var _season := -1
var _angle := 0.
var _root_view := false

func _init() -> void:
	name = "ACRotors"
	if blades.is_empty():
		for level in 3: blades.append(_mesh(level))

func _ready() -> void:
	var scene := get_tree().current_scene
	_root_view = get_viewport()==get_tree().root
	if _root_view and scene:
		var sky := scene.get_node_or_null("Weather") as WeatherSystem
		if sky: _weather = sky.model
	if _weather: set_ac_season(_weather.season)
	elif _season<0:
		set_ac_season(WeatherModel.Calendar.new().season_at(Time.get_date_dict_from_system().month))

func _exit_tree() -> void:
	_weather = null
	request_ready()

func set_ac_season(value: int) -> void:
	_season = value
	running = value in [WeatherModel.Season.SUMMER,WeatherModel.Season.WINTER]

func _process(delta: float) -> void:
	if _root_view and not _weather and get_tree().current_scene:
		var sky := get_tree().current_scene.get_node_or_null("Weather") as WeatherSystem
		if sky: _weather = sky.model
	if _weather and _season!=_weather.season: set_ac_season(_weather.season)
	if not running or not is_visible_in_tree(): return
	_angle = fposmod(_angle+delta*8.,TAU)
	for rotor in get_children(): rotor.rotation.y = _angle

func add_rotor(center: Vector3, size := Vector3.ONE) -> void:
	var rotor := Node3D.new()
	rotor.name = "Impeller%d"%get_child_count()
	rotor.position = center
	rotor.scale = size
	add_child(rotor)
	for level in 3:
		var mi := MeshInstance3D.new()
		mi.name = "LOD%d"%level
		mi.mesh = blades[level]
		mi.visibility_range_begin = [0,55,160][level]
		mi.visibility_range_end = [55,160,0][level]
		rotor.add_child(mi)

static func _mesh(level: int) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color("acb7bb")
	mat.roughness = .38
	st.set_material(mat)
	var stations := [[.078,0.,.028,.017],[.142,.045,.048,.015],[.219,.19,.063,.012],[.245,.28,.053,.01]]
	var spans: Array = [[0,1,2,3],[0,2,3],[0,3]][level]
	for i in 6:
		var previous := PackedVector3Array()
		for idx in spans:
			var section: Array = stations[idx]
			var radial := Vector3.RIGHT.rotated(Vector3.UP,i*TAU/6+section[1])
			var tangent := Vector3.UP.cross(radial)
			var mid := radial*float(section[0])
			var chord := tangent*float(section[2])+Vector3.UP*float(section[3])
			var edge := PackedVector3Array([mid-chord,mid+chord])
			if not previous.is_empty():
				for tri in [[previous[0],previous[1],edge[0]],[edge[0],previous[1],edge[1]]]:
					var normal: Vector3 = (tri[2]-tri[0]).cross(tri[1]-tri[0]).normalized()
					for point in tri:
						st.set_normal(normal)
						st.add_vertex(point)
			previous = edge
	return st.commit()
