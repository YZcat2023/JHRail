extends SceneTree
## 线路编辑器车辆：放置 / 选组 / 移动 / 删除命中 的纯数据回归。
const Yard=preload("res://src/editor/vehicle_placement.gd")

func _initialize()->void:
	call_deferred("run")

func car(id:String)->Dictionary:
	return {"id":id,"reverse":false,"coach_options":{"serial":300000,"ac":false}}

func run()->void:
	# 线路编辑器脚本本身必须能编译（移动/删除按钮就挂在这里）。
	assert(load("res://src/editor/route_editor.gd") != null)
	var body := Node3D.new()
	root.add_child(body)
	body.set_meta("pick_bounds",AABB(Vector3(-1.6,0,-12),Vector3(3.2,4.5,24)))
	body.set_meta("record_index",3)
	body.rotation.y = 0.71
	var farther := body.duplicate()
	root.add_child(farther)
	farther.position = body.basis.x * 8
	farther.set_meta("record_index",5)
	for z in [-11.9,0.0,11.9]:
		assert(JHRailRouteEditor.pick_car([farther,body],body.to_global(Vector3(-10,4.4,z)),body.basis.x)==3)
		assert(JHRailRouteEditor.pick_car([body],body.to_global(Vector3(0,10,z)),Vector3.DOWN)==3)
	assert(JHRailRouteEditor.pick_car([body],body.to_global(Vector3(-10,4.6,0)),body.basis.x)==-1)
	body.free()
	farther.free()
	print("PASS rotated body sides, roof, ends, nearest and miss")
	var track:=TrackPath.new()
	track.generate(2214)
	var span:=22.
	var length:=23.5
	assert(absf(Yard.size_of(car("yz22"))-length)<.001)
	# 旧存档里 id 大小写/空格不同也必须能算出车长，否则点击命中、选组、删除全部失效。
	assert(absf(Yard.size_of(car(" YZ22 "))-length)<.001)
	assert(Yard.size_of({"id":"nope"})==0.)
	print("PASS car length lookup tolerates legacy ids")

	var cars:Array=[]
	var first:=Yard.place(track,cars,[car("yz22"),car("yz22")],track.length*.5)
	assert(not first.has("error"), str(first))
	cars.append_array(first.cars)
	assert(cars.size()==2)
	var indices:=Yard.group_indices(track,cars,0)
	assert(indices.size()==2 and indices.has(1), str(indices))
	print("PASS two-car consist grouped from coupler spacing")

	# 单独再放一辆，远离第一组。
	var single:=Yard.place(track,cars,[car("yz22")],track.length*.82)
	assert(not single.has("error"), str(single))
	cars.append_array(single.cars)
	assert(cars.size()==3)
	assert(Yard.group_indices(track,cars,2).size()==1)

	var target:=track.length*.2
	var moved:=Yard.move_set(track,cars,indices,target)
	assert(not moved.has("error"), str(moved))
	var after:Array=moved.cars
	var a:=Yard.station(track,after[0])
	var b:=Yard.station(track,after[1])
	assert(absf(absf(Yard.delta(track,a,b))-(length+Consist.VEHICLE_GAP_M))<.05)
	var span_c:=absf(Yard.delta(track,Yard.station(track,after[0]),Yard.station(track,after[1])))
	var mid:=track.at_distance(Yard.station(track,after[0])-span_c*.5)
	assert(absf(Yard.delta(track,mid,target))<.05, "consist centre must land on target")
	assert(Vector2(after[0].x-track.sample_transform(a).origin.x,after[0].z-track.sample_transform(a).origin.z).length()<.02)
	print("PASS move_set keeps spacing and rewrites positions")

	# 从两侧接近，留缝和轻微重叠均应先对钩，再检查碰撞。
	var fixed:=Yard.station(track,after[2])
	var pitch:=length+Yard.GAP
	for side in [-1.,1.]:
		for extra in [-3.,4.]:
			var snap:=Yard.move_set(track,after,indices,fixed+side*(pitch*1.5+extra))
			assert(snap.get("joined",false),str(snap))
			assert(Yard.group_indices(track,snap.cars,2).size()==3)
			assert(absf(Yard.station(track,snap.cars[2])-fixed)<.01)
			assert(absf(absf(Yard.delta(track,Yard.group_center(track,snap.cars,indices),fixed))-pitch*1.5)<.01)
	print("PASS coupler snap both directions, gap and overlap")

	# 撞上第三辆车要拒绝，且原数据不变。
	var clash:=Yard.move_set(track,after,indices,Yard.station(track,after[2]))
	assert(clash.has("error"), "overlap must be rejected")
	if not track.curve.closed:
		assert(Yard.move_set(track,after,indices,-30.).has("error"), "endpoint must be rejected")
	else:
		var across:=Yard.move_set(track,cars,indices,0.)
		assert(not across.has("error"))
		assert(absf(Yard.delta(track,Yard.group_center(track,across.cars,indices),0.))<.05)
		var back:=Yard.move_set(track,across.cars,indices,target)
		assert(not back.has("error"))
		for index in indices:
			assert(absf(Yard.delta(track,back.cars[index].rail_s,after[index].rail_s))<.05)
		print("PASS closed-loop seam preserves centre and order")
	print("PASS move_set rejects overlap and endpoints")

	# 反向按整编组执行：每辆车原地掉头，里程与车钩间距不变。
	var flipped:Array=after.duplicate(true)
	var positions:Array=[]
	for index in indices: positions.append(Yard.station(track,after[index]))
	assert(Yard.reverse(flipped,indices)==indices.size())
	for k in indices.size():
		var index:int=indices[k]
		assert(flipped[index].reverse and not after[index].reverse)
		assert(absf(Yard.station(track,flipped[index])-positions[k])<.001, "掉头不得移动车辆")
	assert(Yard.reverse(flipped,[indices[0]])==1 and not flipped[indices[0]].reverse and flipped[indices[1]].reverse)
	print("PASS reverse flips a car or the whole consist in place")

	# 删除按整编组执行：整列一并移除，组外车辆保留。
	var trimmed:Array=flipped.duplicate(true)
	assert(Yard.erase(trimmed,indices)==indices.size() and trimmed.size()==1 and str(trimmed[0].id)=="yz22")
	assert(Yard.erase(trimmed,[0])==1 and trimmed.is_empty())
	print("PASS erase removes a single car or the whole consisted group")

	# 删除命中：最近的车就是被点中的那辆，旧 id 大小写也要能命中。
	var legacy:Array=[{"id":"YZ22","reverse":false,"x":0.,"z":0.}]
	legacy[0].x=track.sample_transform(60.).origin.x
	legacy[0].z=track.sample_transform(60.).origin.z
	var near:=Yard.nearest(track,legacy,61.)
	assert(int(near[0])==0 and float(near[1])<1.5, str(near))
	assert(Yard.size_of(legacy[0])>20.)
	print("PASS nearest picks the clicked car")
	print("PASS VEHICLE MOVE / ERASE")
	quit()
