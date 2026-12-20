extends SceneTree

func _init() -> void:
	call_deferred("run")

func run() -> void:
	var host := Node3D.new()
	root.add_child(host)
	var api := PluginAPI.new()
	api.view_host = host
	api.train_sim = TrainSim.new(Consist.single_ss1())
	api.train_sim.s = 108
	var camera := Camera3D.new()
	host.add_child(camera)
	camera.current = true
	var obj := MeshInstance3D.new()
	obj.mesh = BoxMesh.new()
	obj.position.z = -3
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = Color.RED
	obj.material_override = mat
	host.add_child(obj)
	var denied := await api.capture_driver_view(Vector2i(0,360))
	var normal := await api.capture_driver_view()
	var larger := await api.capture_driver_view(Vector2i(960,540))
	var result := await api.capture_driver_view(Vector2i(320,180))
	if result.error != OK:
		print("capture unavailable: ",result.error)
		quit(1)
		return
	var img: Image = result.image
	var px := img.get_pixel(160,90)
	var ok: bool = denied.error==ERR_INVALID_PARAMETER and img.get_size()==Vector2i(320,180) and result.s_m==108 and px.r>px.g+0.2
	ok = ok and normal.error==OK and normal.image.get_size()==Vector2i(640,360)
	ok = ok and larger.error==OK and larger.image.get_size()==Vector2i(960,540)
	print("default=",normal.get("image")," custom=",larger.get("image"))
	print("render ",img.get_size()," center=",px," PASS=",ok)
	quit(0 if ok else 1)
