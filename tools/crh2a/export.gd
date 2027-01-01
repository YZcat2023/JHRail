extends SceneTree
# --script res://tools/crh2a/export.gd -- <new destination> [lod]
# Preserve transforms and texture alpha but never stack hidden LODs in a GLB.
const DIR:="res://plugins/vehicles/crh2a/"
var level:=0
var failed:=false

func _initialize()->void:
	_run.call_deferred()

func save_model(subject:Node3D,path:String)->void:
	if FileAccess.file_exists(path):
		push_error("Refusing to replace "+path)
		failed=true
		return
	var doc:=GLTFDocument.new()
	doc.image_format="PNG"
	var data:=GLTFState.new()
	var e:=doc.append_from_scene(subject,data)
	if e==OK: e=doc.write_to_filesystem(data,path)
	if e!=OK:
		push_error(error_string(e))
		failed=true
		return
	var readback:=GLTFState.new()
	e=doc.append_from_file(path,readback)
	if e!=OK:
		push_error(error_string(e))
		failed=true
		return
	var model:=doc.generate_scene(readback)
	var count:=model.find_children("*","MeshInstance3D",true,false).size()
	var wheels:=model.find_children("wheel_*","Node3D",true,false).size()
	print(path.get_file()," meshes=",count," images=",readback.get_images().size()," wheelsets=",wheels)
	if wheels!=subject.find_children("wheel_*","Node3D",true,false).size() or readback.get_images().size()<3:
		failed=true
	model.free()

func _run()->void:
	var args:=OS.get_cmdline_user_args()
	if args.size()>1: level=int(args[1])
	for series in [2455,2032]:
		var train:=Node3D.new()
		train.name="CRH2A_"+str(series)
		root.add_child(train)
		var out:=args[0].path_join(str(series))
		DirAccess.make_dir_recursive_absolute(out)
		for i in range(2,8):
			var id:="%d%02d"%[series,i]
			var car:Node3D=load(DIR+id+".scn").instantiate()
			train.add_child(car)
			car._select(level)
			car.set_process(false)
			for mi in car.find_children("*","MeshInstance3D",true,false):
				if mi.has_meta("lod_level") and int(mi.get_meta("lod_level"))!=level:
					mi.free()
				else:
					mi.visible=true
			for lamp in car.find_children("*","Light3D",true,false):
				lamp.free()
			save_model(car,out.path_join("CRH2A-%s-LOD%d.glb"%[id,level]))
			car.position.z=(i-4.5)*25.
		for i in 6:
			var a:=train.get_child(i)
			if i==2: a.lift(0.)
			if i>0:
				var b:=train.get_child(i-1)
				a.link_end(-1,b,12.5)
				b.link_end(1,a,12.5)
				a._fit_hose(-1)
				b._fit_hose(1)
		save_model(train,args[0].path_join("CRH2A-%d-02-07-LOD%d.glb"%[series,level]))
		train.free()
	quit(1 if failed else 0)
