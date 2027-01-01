extends Node3D

# Near, medium and distant geometry are baked offline, including the rolling parts.
var targets := {-1:0.0,1:0.0}
var phases := {-1:0.0,1:0.0}
var lamps: Array[OmniLight3D] = []
var night := false

# The standard train pipe keeps references to its articulated sections in
# non-exported fields. Initialise it after instantiation, not in the baked scene.
const PIPE = preload("res://assets/yz22_rebuilt/train_pipe.gd")
var hoses := {}

func _ready() -> void:
	for direction in [-1,1]:
		if direction == get_meta("cab_end"): continue
		var pipe := PIPE.new()
		pipe.name = "TrainPipe%d"%(direction+1)
		pipe.setup(direction)
		pipe.position.z = direction*(float(get_meta("half"))-.14-11.82)
		add_child(pipe)
		hoses[direction] = pipe
	call_deferred("_connect_pipes")
	for child in get_children():
		if child is OmniLight3D:
			lamps.append(child)
			child.visible = night

func set_sun_height(height: float) -> void:
	if night == (height < 0.0): return
	night = height < 0.0
	for lamp in lamps:
		lamp.visible = night

func set_doors(side: int, opened: bool) -> void:
	if targets.has(side): targets[side] = 1.0 if opened else 0.0

func _process(delta: float) -> void:
	var scene := get_tree().current_scene
	if scene:
		var weather := scene.get_node_or_null("Weather") as WeatherSystem
		if weather and weather.model:
			set_sun_height(weather.model.sun_direction(weather.model.time_hours).y)
	for side: int in [-1,1]:
		if phases[side] == targets[side]: continue
		var t := move_toward(float(phases[side]),targets[side],delta/1.9)
		phases[side] = t
		var leaf := get_node("DoorL" if side < 0 else "DoorR") as Node3D
		leaf.position = Vector3(side*.15*smoothstep(0.,.24,t),0.,get_meta("slide",1.)*1.41*smoothstep(.24,1.,t))

func _connect_pipes() -> void:
	if not is_inside_tree(): return
	var parent: Node = self
	while parent and not (parent.get_parent() is TrailerVisual):
		parent = parent.get_parent()
	if parent == null: return
	var train := parent.get_parent() as TrailerVisual
	for item in train._items:
		if item.node!=parent: continue
		for direction in hoses:
			var adjacent := int(item.index)+int(direction)
			if adjacent<0 or adjacent>=train.consist.vehicles.size(): continue
			var neighbor := train.get_vehicle_node(adjacent)
			if neighbor==null and adjacent==0: neighbor = train.get_parent() as Node3D
			if neighbor:
				hoses[direction].target = neighbor
				hoses[direction].offset = train.consist.vehicles[adjacent].length_m*.5-.14
		break
