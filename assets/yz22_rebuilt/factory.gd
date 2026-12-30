extends RefCounted
const DRIVER=preload("coach.gd")
const Settings=preload("settings.gd")
static var prototypes:Dictionary={}

static func create(data:Dictionary) -> Node3D:
    var options:=Settings.DEFAULT.duplicate()
    options.merge(data,true)
    var coach:=DRIVER.new()
    coach.options=options
    coach.name="YZ22_"+str(options.serial)
    for level in 3:
        var key:=("AC" if options.ac else "Coach")+str(level)
        var path:=str(get_script_path()).path_join(key+".glb")
        if not prototypes.has(key):
            if ResourceLoader.exists(path,"PackedScene") and FileAccess.file_exists(path+".import"):
                prototypes[key]=load(path)
            else:
                var doc:=GLTFDocument.new()
                var state:=GLTFState.new()
                if doc.append_from_file(path,state)!=OK:
                    push_error("YZ22 missing "+path)
                    coach.free()
                    return null
                var scene:=doc.generate_scene(state)
                var packed:=PackedScene.new()
                for n in scene.find_children("*","",true,false):n.owner=scene
                var err:=packed.pack(scene)
                scene.free()
                if err!=OK:
                    coach.free()
                    return null
                prototypes[key]=packed
        var stage:Node3D=prototypes[key].instantiate()
        stage.name=["Near","Medium","Far"][level]
        stage.visible=level==0
        coach.add_child(stage)
    return coach

static func get_script_path()->String:
    var script:Script=DRIVER
    return script.resource_path.get_base_dir()
