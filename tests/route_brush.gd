extends SceneTree
## 编辑器真场景回归：只改内存里的独立线路文档，不调用保存/退出编辑器。
var failed := 0
var passed := 0

func check(ok: bool, msg: String) -> void:
	if ok:
		passed += 1
	else:
		failed += 1
		push_error(msg)

func mouse(pos: Vector2, button: MouseButton, pressed: bool) -> void:
	var e := InputEventMouseButton.new()
	e.button_index = button
	e.pressed = pressed
	e.position = pos
	root.push_input(e, true)

func tap(pos: Vector2, button := MOUSE_BUTTON_LEFT) -> void:
	mouse(pos, button, true)
	mouse(pos, button, false)

func motion(pos: Vector2, delta: Vector2, mask: MouseButtonMask) -> void:
	var m := InputEventMouseMotion.new()
	m.button_mask = mask
	m.relative = delta
	m.position = pos
	root.push_input(m, true)

func key(code: Key, pressed: bool) -> void:
	var e := InputEventKey.new()
	e.keycode = code
	e.pressed = pressed
	if code == KEY_UP:
		Input.parse_input_event(e)
		Input.flush_buffered_events()
	else:
		root.push_input(e, true)

func _initialize() -> void:
	run.call_deferred()

func run() -> void:
	root.size = Vector2i(640,360)
	var main = load("res://main.tscn").instantiate()
	root.add_child(main)
	for i in 3: await process_frame
	main.open_route_editor("vegetation")
	var doc := JHRailRouteDoc.new()
	main.route_editor.doc = doc
	main.current_route_doc = doc
	for i in 4: await process_frame
	main._apply_vegetation_doc(doc)
	var themed: JHRailHomeWidgets.Fonts = main.home.fonts
	check(themed.ui is FontVariation and themed.bold is FontVariation and themed.ui.base_font.resource_path == "res://assets/fonts/NotoSansSC.ttf" and themed.bold.variation_opentype.get(TextServerManager.get_primary_interface().name_to_tag("wght")) == 700, "首页文字使用随包 Noto Sans SC 可变字体")
	check(themed.bold.base_font.has_char("横".unicode_at(0)) and themed.bold.base_font.has_char("幅".unicode_at(0)), "字体内含简体中文字形")
	var brush: VegetationBrush = main.vegetation_brush
	var rig: CameraRig = main.cam_rig
	check(rig.mode == CameraRig.Mode.FREE and brush.active, "绿植页进入自由视角")
	rig.free_pos = Vector3(67, 32, 142)
	rig.free_pitch = -0.64
	rig.free_yaw = 0.0
	rig.free_agl = rig.free_pos.y - main.field.height_at(67,142)
	rig.update(0)
	var p := Vector2(940,520)
	var tool := doc.vegetation_tool()
	tool.mode = "keep_clear"
	var yaw := rig.free_yaw
	mouse(p,MOUSE_BUTTON_LEFT,true)
	await process_frame
	motion(p + Vector2(90,-20),Vector2(90,-20),MOUSE_BUTTON_MASK_LEFT)
	await process_frame
	mouse(p + Vector2(90,-20),MOUSE_BUTTON_LEFT,false)
	check(is_equal_approx(rig.free_yaw,yaw - 90 * 0.0045) and not rig.free_glide_active, "跨帧左拖环顾不飞行")
	var fov := rig.free_fov
	tap(p,MOUSE_BUTTON_WHEEL_UP)
	check(is_equal_approx(rig.free_fov, clampf(fov * 0.90, 28, 75)), "与驾驶相同的滚轮缩放")
	tap(p)
	check(rig.free_glide_active and doc.keep_clear_areas().is_empty(), "左键点地面飞行不落笔")
	rig.update(3)
	var start := rig.free_pos
	key(KEY_UP,true)
	main._process(0.05)
	key(KEY_UP,false)
	check(absf(rig.free_pos.y - start.y - 0.5) < 0.001, "编辑器允许方向键升降")
	var signature: String = main.scenery.layout_signature
	var first: Node = main.scenery.chunks[0].root
	var now := Time.get_ticks_usec()
	mouse(p,MOUSE_BUTTON_RIGHT,true)
	motion(p+Vector2(2,1),Vector2(2,1),MOUSE_BUTTON_MASK_RIGHT)
	mouse(p,MOUSE_BUTTON_RIGHT,false)
	print("BRUSH keep_clear_us=",Time.get_ticks_usec()-now, " chunks=",main.scenery.chunks.size()," pads=",main.field.pads_count())
	check(doc.keep_clear_areas().size() == 1 and not brush.stroke_active,"右键落笔，细微抖动不重复盖章")
	check(first == main.scenery.chunks[0].root and signature == main.scenery.layout_signature and not first.is_queued_for_deletion(),"橡皮不重建整条线路")
	var side: Vector2 = main.route_editor.column.get_global_rect().get_center()
	tap(side,MOUSE_BUTTON_RIGHT)
	check(doc.keep_clear_areas().size()==1,"侧栏不落笔")
	main._veg_clear_dirty = false
	main._veg_grass_dirty = false
	tool.mode = "tree_brush"
	for id in main.scenery.catalog:
		var entry: Dictionary = main.scenery.catalog[id]
		if id != "rock" and entry.get("category","") == "tree" and entry.get("_mesh") != null:
			tool.tree_species = id
			break
	check(tool.tree_species != "", "可用树种")
	var samples: Array[int] = []
	for i in 12:
		now = Time.get_ticks_usec()
		tap(Vector2(670+60*i,600),MOUSE_BUTTON_RIGHT)
		samples.append(Time.get_ticks_usec()-now)
	samples.sort()
	print("BRUSH tree_us=",samples, " count=",doc.painted_trees().size())
	check(not doc.painted_trees().is_empty() and main.vegetation_layer.tree_count == doc.painted_trees().size(),"实景树刷与线路文档一致")
	check(not main._veg_clear_dirty and not main._veg_grass_dirty,"种树不触发草层和景物重建")
	var before := doc.painted_trees().size()
	tool.mode = "grass_brush"
	tool.grass_group = "meadow"
	doc.upsert_vegetation_group({"kind":"grass","id":"meadow","members":[{"id":"meadow","abundance":1.0}]})
	tap(Vector2(720,520),MOUSE_BUTTON_RIGHT)
	var grass: GrassField = main.grass
	check(grass._painted_nodes.size() == 1,"首笔创建草层")
	if not grass._painted_nodes.is_empty():
		var grass_node := grass._painted_nodes[0]
		var mask := grass_node.mask
		now = Time.get_ticks_usec()
		tap(Vector2(1040,620),MOUSE_BUTTON_RIGHT)
		print("BRUSH grass_us=",Time.get_ticks_usec()-now)
		check(grass_node == grass._painted_nodes[0] and mask == grass_node.mask and doc.grass_zones().size() == 2,"同组后续笔画保留节点和遮罩贴图")
	tap(p)
	check(doc.painted_trees().size() == before,"左键未种树")
	key(KEY_ESCAPE,true)
	key(KEY_ESCAPE,false)
	check(rig.mode == CameraRig.Mode.ORBIT and main.route_editor.is_open(),"Esc 退环绕不关编辑器")
	for i in 4: tap(Vector2(1440,100))
	check(rig.mode == CameraRig.Mode.FREE,"空白四击进入自由视角")
	main.route_editor._on_tab_pressed("ground")
	await process_frame
	await process_frame
	check(main._veg_mode_active and brush.water_editor == main.route_editor and rig.mode == CameraRig.Mode.FREE,"地表页切换共用画刷且保留自由机位")
	main.route_editor._on_tab_pressed("signal")
	await process_frame
	await process_frame
	check(not main._veg_mode_active and rig.mode == CameraRig.Mode.FREE,"无画刷的信号页保留自由机位")
	var yaw2 := rig.free_yaw
	var blank := Vector2(1440,100)
	check(not rig.follow_allowed,"编辑器里相机禁止跟随")
	check(not rig.focus_from_free(0) and rig.mode == CameraRig.Mode.FREE,"编辑器内追求目标被拒绝，仍在自由视角")
	check(rig.pick_vehicle_strict(blank) == -1,"环顾测试从空白处起拖")
	mouse(blank,MOUSE_BUTTON_LEFT,true)
	motion(blank+Vector2(35,0),Vector2(35,0),MOUSE_BUTTON_MASK_LEFT)
	mouse(blank,MOUSE_BUTTON_LEFT,false)
	check(not is_equal_approx(rig.free_yaw,yaw2),"非绿植页同样可左拖环顾")
	key(KEY_C,true)
	key(KEY_C,false)
	check(rig.mode == CameraRig.Mode.CHASE,"C 按驾驶键位循环视角")
	_test_mask(main.scenery)
	main.queue_free()
	await process_frame
	await process_frame
	print("BRUSH passed=%d failed=%d" % [passed, failed])
	quit(int(failed > 0))

func _test_mask(scenery: SceneryGenerator) -> void:
	var chunk := Node3D.new()
	root.add_child(chunk)
	scenery.catalog["probe"] = {"category":"tree"}
	var layout: Array = []
	var transforms: Array = []
	for i in 4:
		var xf := Transform3D(Basis.IDENTITY, Vector3(i * 10.0,0.0,1.0))
		layout.append({"type":"probe","transform":xf})
		transforms.append(xf)
	for suffix in ["","_LOD1"]:
		var mmi := MultiMeshInstance3D.new()
		mmi.name = "MM_probe" + suffix
		var mm := MultiMesh.new()
		mm.mesh = BoxMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.use_custom_data = true
		mm.instance_count = 4
		for i in 4:
			mm.set_instance_transform(i,transforms[i])
			mm.set_instance_custom_data(i, scenery._trackside_scrub_tint("probe", 2, transforms[i]))
		mmi.multimesh = mm
		chunk.add_child(mmi)
	var grid := scenery._clear_grid([{"x":10,"z":1,"r":12}])
	check(SceneryGenerator.clear_indices(transforms,1,grid) == PackedInt32Array([1,2]), "橡皮保留用户手工景物，仅筛除圆内自动树")
	# Dummy 后端不保存实例变换；仅在图形后端验证变换和颜色回读。
	var original: MultiMesh = chunk.get_child(0).multimesh
	scenery._mask_chunk(chunk, {"probe":1}, grid, layout, 2)
	check(chunk.get_child(0).multimesh.instance_count == 2 and chunk.get_child(1).multimesh.instance_count == 2, "近远景同步筛除两株")
	if RenderingServer.get_rendering_device() != null:
		for obj: MultiMeshInstance3D in chunk.get_children():
			var mm := obj.multimesh
			check(mm.instance_count == 2 and mm.get_instance_transform(1).origin.x == 30.0 and mm.get_instance_custom_data(1).is_equal_approx(original.get_instance_custom_data(3)), "橡皮近远景保留正确的变换和色调")
	scenery._mask_chunk(chunk, {"probe":1}, {}, layout, 2)
	check(chunk.get_child(0).multimesh == original and not chunk.get_child(0).has_meta(&"unpainted"),"解除禁植恢复原始网格")
	chunk.free()
