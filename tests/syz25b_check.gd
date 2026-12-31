extends SceneTree

const Info = preload("res://src/train/body_info.gd")

func _initialize() -> void:
	call_deferred("check")

# Sample the final indexed geometry, not the input vertex buffer. A dropped
# panel used to leave a floating handle and window in an otherwise empty opening.
func check_end_doors(mesh: Mesh, bj: bool) -> void:
	var paint := Color("b54926" if bj else "70847f")
	var probes := [Vector2(.07,1.71),Vector2(-.373,2.54),Vector2(.08,2.61)]
	var hits := {}
	for i in mesh.get_surface_count():
		var mat := mesh.surface_get_material(i) as StandardMaterial3D
		if not mat: continue
		var glass := mat.transparency==BaseMaterial3D.TRANSPARENCY_ALPHA
		if not glass and not mat.albedo_color.is_equal_approx(paint): continue
		var data := mesh.surface_get_arrays(i)
		var v: PackedVector3Array = data[Mesh.ARRAY_VERTEX]
		var ids = data[Mesh.ARRAY_INDEX]
		if ids==null: ids=range(v.size())
		for k in range(0,ids.size(),3):
			var a := v[ids[k]]
			if absf(a.x)>.441 or absf(absf(a.z)-12.756)>.075: continue
			var b := v[ids[k+1]]
			var c := v[ids[k+2]]
			var end := signi(roundi(a.z))
			var face := signi(roundi((c-a).cross(b-a).normalized().z))*end
			if not face: continue
			for j in probes.size():
				var origin := Vector3(probes[j].x,probes[j].y,end*12.6)
				var hit = Geometry3D.segment_intersects_triangle(origin,origin+Vector3.BACK*end*.31,a,b,c)
				if hit==null: continue
				assert(glass==(j==2), "Paint must surround the transparent opening")
				assert(is_equal_approx(absf(hit.z),12.756+face*(.004 if glass else .07)))
				hits[Vector3i(j,end,face)]=true
	assert(hits.size()==12, "Missing inside or outside face on an end door")

func check() -> void:
	var spec := VehicleRegistry.build("syz25b")
	assert(spec.id=="syz25b" and spec.variant_of=="yz25g" and not spec.used_fallback)
	assert(is_equal_approx(spec.max_speed_kmh(),140.) and is_equal_approx(spec.length_m,25.5))
	var cfg := Info.rules(spec)
	assert(cfg.order and cfg.board and cfg.lighting and cfg.weathering and cfg.digits==5)
	assert(Info.check_number("46781",cfg)=="" and Info.draw(cfg).length()==5)
	var manager := JHRailPluginManagerWindow.new()
	var found := false
	for item in manager._collect_entries():
		if item.dir==spec.manifest_path.get_base_dir():
			print("Plugin manager: ",item.name)
			found=item.enabled and item.name.contains("SYZ25B (BJ)") and item.name.contains("SYZ25B (CD)") and item.name.contains("YZ25G")
	manager.free()
	assert(found)
	var route := TrackPath.new()
	route.from_control_points([Vector2.ZERO,Vector2(120,0),Vector2(240,80),
			Vector2(310,200),Vector2(320,340)],TrackPath.BASE_Y,true)
	var tv := TrailerVisual.new()
	root.add_child(tv)
	tv.setup(route,Consist.new().add(spec).add(VehicleRegistry.build("yz25g")),true)
	var car = tv.get_vehicle_node(0)
	var other = tv.get_vehicle_node(1)
	assert(car.name=="SYZ25B" and car.cabin_lights.size()==12)
	assert(car.get_node("ACRotors").get_child_count()==4)
	for season in 4:
		car.get_node("ACRotors").set_ac_season(season)
		assert(car.get_node("ACRotors").running==(season in [1,3]))
	for h in [1.,-.1,.15]:
		car.set_sun_height(h)
		for light in car.cabin_lights: assert(light.visible==(h<0.))
		for glow in car.cabin_glow: assert(glow.emission_enabled==(h<0.))
	assert(car.leaves.size()==4)
	car.set_doors(-1,true)
	car.advance_doors(2.)
	assert(car.leaves[Vector2i(-1,1)].position.z<-.9)
	assert(car.leaves[Vector2i(1,1)].position==Vector3.ZERO)
	car.set_doors(-1,false)
	car.advance_doors(2.)
	for bog in [car.get_node("bogey_A"),car.get_node("bogey_B")]:
		assert(is_equal_approx(absf(bog.position.z),9.25))
		assert(is_equal_approx(bog.get_node("Axle2").position.z-bog.get_node("Axle0").position.z,2.5))
	for ds in [0.,.5,.5,-.5]:
		tv.sync_to_track(route.length*.45+ds)
		var item: Dictionary=tv._items[0]
		assert(item.bogies.size()==2 and item.wheels.size()==4)
		assert(absf(item.bogies[0].node.rotation.y-item.bogies[1].node.rotation.y)>.00001)
		for wheel in item.wheels: assert(absf(wheel.node.rotation.y-wheel.rest_y+ds/wheel.radius)<.001)
	var bj_spec := VehicleRegistry.build("syz25b_bj")
	assert(Info.rules(spec).fixed_bureau=="成局成段")
	assert(Info.rules(bj_spec).get("fixed_bureau","")=="")
	var mixed := Consist.new().add(VehicleRegistry.build("yz25g")).add(VehicleRegistry.build("syz25b"))
	mixed.set_formation({"bureau":"京局京段"})
	for member in mixed.vehicles: assert(member.raw.formation.bureau=="成局成段")
	var rows := [{"id":"yz25g"},{"id":"syz25b"},{"id":"syz25b_bj"}]
	Info.propagate(rows,[0,1],Info.DEFAULT)
	Info.propagate(rows,[2],Info.DEFAULT)
	assert(rows[0].formation.bureau=="成局成段" and rows[1].formation.bureau=="成局成段")
	assert(rows[2].formation.bureau=="京局京段")
	assert(bj_spec.variant_of=="syz25b" and not bj_spec.used_fallback)
	assert(spec.model_name=="SYZ25B (CD)" and bj_spec.model_name=="SYZ25B (BJ)")
	var bj=load(bj_spec.model_path).instantiate()
	var bj_rules := Info.rules(bj_spec)
	assert(bj_rules.digits==6 and Info.check_number("345078",bj_rules)=="")
	bj.set_body_info({"number":"345078","order":18},Info.formation({}))
	var speeds := car.get_node("Markings").find_children("Speed*","MeshInstance3D",false,false)
	assert(speeds.size()==4)
	for speed in speeds:
		assert(is_equal_approx(absf(speed.position.z),9.25))
		assert(is_equal_approx(speed.position.y,1.202) and speed.position.y-speed.mesh.size.y*.5>1.011)
	for level in 3:
		var mesh: Mesh = bj.get_node("Exterior/LOD%d"%level).mesh
		var plaques := 0
		for i in mesh.get_surface_count():
			if mesh.surface_get_material(i).resource_name!="JHRail_BurnishedBrass": continue
			var arrays:=mesh.surface_get_arrays(i)
			var points: PackedVector3Array=arrays[Mesh.ARRAY_VERTEX]
			for j in range(0,points.size(),3):
				var n := (points[j+2]-points[j]).cross(points[j+1]-points[j])
				assert(n.x*points[j].x>0.)
			plaques+=points.size()/6
		assert(plaques==4)
	var boards: Array = bj.get_node("Markings").find_children("DirectionBoard*","MeshInstance3D",false,false)
	assert(boards.size()==2)
	for board in boards:
		var lower: float = board.position.y-board.mesh.size.y*.5
		assert(absf(lower-1.955)<.001 and is_zero_approx(board.position.z))
	var reference_car = load(VehicleRegistry.build("yz25k").model_path).instantiate()
	for key in ["bogey_A","bogey_B"]:
		var frame = bj.get_node(key)
		assert(is_equal_approx(frame.get_node("Axle2").position.z-frame.get_node("Axle0").position.z,2.5))
		for level in 3:
			var lod := "LOD%d"%level
			assert(frame.get_node(lod).mesh==reference_car.get_node(key).get_node(lod).mesh)
			assert(frame.get_node(lod).scale.is_equal_approx(Vector3.ONE))
	reference_car.free()
	assert(bj.partners.size()==4)
	bj.set_doors(1,true)
	bj.advance_doors(2.)
	assert(bj.partners[Vector2i(1,1)].position.z>1.2)
	assert(bj.leaves[Vector2i(1,1)].position.z<-.60)
	for level in 3:
		for coach in [car,bj]:
			var outside: Mesh=coach.get_node("Exterior/LOD%d"%level).mesh
			check_end_doors(outside,coach==bj)
			var skins:=0
			var count := 0
			for part in coach.find_children("LOD%d"%level,"MeshInstance3D",true,false):
				count+=part.mesh.get_faces().size()/3
			print("Geometry ",coach.name," LOD",level," ",count)
			for i in outside.get_surface_count():
				var mat=outside.surface_get_material(i)
				if mat.resource_name!="CoachSkin": continue
				skins+=1
				var arrays := outside.surface_get_arrays(i)
				assert(arrays[Mesh.ARRAY_INDEX]!=null)
				assert(mat.albedo_texture!=null and mat.normal_enabled and mat.normal_texture!=null)
				assert(mat.detail_enabled and mat.detail_normal!=null and mat.detail_uv_layer==BaseMaterial3D.DETAIL_UV_2)
				assert(is_equal_approx(mat.normal_scale,.70))
				assert(mat.uv2_triplanar and not mat.uv2_world_triplanar and mat.texture_repeat)
				assert(mat.uv2_scale.is_equal_approx(Vector3.ONE/8.))
				var relief: Image = mat.detail_normal.get_image()
				assert(relief.get_width()==512 and relief.get_height()==512)
				var dx := 0.
				var dy := 0.
				for y in range(0,510,7):
					for x in range(0,510,7):
						var n := relief.get_pixel(x,y)
						dx += absf(n.r-relief.get_pixel(x+1,y).r)
						dy += absf(n.g-relief.get_pixel(x,y+1).g)
				print("relief gradients ",dx," / ",dy)
				assert(dx>0. and dy>dx*.7 and dy<dx*1.3)
				var uv2: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV2]
				assert(uv2.size()==arrays[Mesh.ARRAY_VERTEX].size())
				var projected := 0.
				var v: PackedVector3Array=arrays[Mesh.ARRAY_VERTEX]
				var ids: PackedInt32Array=arrays[Mesh.ARRAY_INDEX]
				for k in range(0,ids.size(),3):
					var a:=v[ids[k]]
					var b:=v[ids[k+1]]
					var c:=v[ids[k+2]]
					projected+=absf((b-a).cross(c-a).x)*.5
				var expected: float=2.*(2.*coach.END_Z*3.048-2.*(.889*2.283 if coach==car else 1.23*1.919))
				var clear:=.611*(19.*1.075+5.*.566) if coach==car else (10.*.66+8.*.70)*.78+.82*(5.*.94+2.*.57)
				var steps: int=[8,4,2][level]
				var corners:=.074*.074*(4.-2.*steps*sin(PI*.5/steps))
				expected-=2.*(clear-corners*(24 if coach==car else 25))
				expected+=2.*(2.*(bj.DOOR-bj.HALF_LEAF)*.761 if coach==bj else (7.184+7.361)*.26+(7.361+7.649)*.425+(7.649+7.881)*.076)
				if coach==bj: expected+=4.*(.501*(.96+.53)*.5+.26*(2.*bj.HALF_LEAF+.53-.5*.26*.43/.501))
				expected-=4.*.32*.25 # Four through-cut side vents
				expected+=4.*coach.CORNER*(coach.SHOULDER-1.011)
				print(coach.name," LOD",level," projected skin ",projected," expected ",expected)
				assert(absf(expected-projected)<.005)
			assert(skins==1)
	bj.free()
	var previous := 1000000
	for level in 3:
		var suffix := "/LOD%d"%level
		assert(car.get_node("Interior"+suffix).mesh!=other.get_node("Interior"+suffix).mesh)
		assert(car.get_node("bogey_A"+suffix).mesh!=other.get_node("bogey_A"+suffix).mesh)
		var total := 0
		var seen := {}
		for mi: MeshInstance3D in car.find_children("LOD%d"%level,"MeshInstance3D",true,false):
			if mi.mesh==null: continue
			assert(mi.visibility_range_begin==[0,55,160][level] and mi.visibility_range_end==[55,160,0][level])
			total+=mi.mesh.get_faces().size()/3
			if seen.has(mi.mesh): continue
			seen[mi.mesh]=true
			for idx in mi.mesh.get_surface_count():
				var mat=mi.mesh.surface_get_material(idx)
				var arr=mi.mesh.surface_get_arrays(idx)
				var vertices: PackedVector3Array=arr[Mesh.ARRAY_VERTEX]
				var norms: PackedVector3Array=arr[Mesh.ARRAY_NORMAL]
				var indices=arr[Mesh.ARRAY_INDEX]
				if indices==null: indices=range(vertices.size())
				var bad:=0
				var flat:=0
				for j in range(0,indices.size(),3):
					var a:int=indices[j]
					var b:int=indices[j+1]
					var c:int=indices[j+2]
					var n:Vector3=(vertices[c]-vertices[a]).cross(vertices[b]-vertices[a])
					if n.length()<1e-8: flat+=1
					elif norms.size() and n.dot(norms[a]+norms[b]+norms[c])<=0: bad+=1
				if bad or flat: print("CHECK ",mi.get_parent().name," ",idx," ",mat.albedo_color.to_html()," bad=",bad," flat=",flat)
		print("LOD",level," total ",total)
		assert(total<previous)
		previous=total
	tv.free()
	print("PASS syz25b")
	quit()
