extends SceneTree

const DRIVE = preload("coach.gd")
var car
var cam: Camera3D
var speed := 1.1
var saved := 1.1
var views := [
    [Vector3(3.36,.54,9.56),Vector3(1,.51,9.25)],
    [Vector3(5,2.5,12.9),Vector3(0,2.15,10.37)],
    [Vector3(-.45,2.42,.77),Vector3(1.43,2.58,.77)],
    [Vector3(0,2.45,11.05),Vector3(0,2.56,1)]]
func _initialize() -> void:
    call_deferred("start")

func view(i: int) -> void:
    cam.position=views[i][0]
    cam.look_at(views[i][1])

func start() -> void:
    var world := Node3D.new()
    root.add_child(world)
    var env := WorldEnvironment.new()
    env.environment=Environment.new()
    env.environment.background_mode=Environment.BG_COLOR
    env.environment.background_color=Color(.33,.41,.45)
    env.environment.ambient_light_source=Environment.AMBIENT_SOURCE_COLOR
    env.environment.ambient_light_color=Color(.84,.89,1)
    env.environment.ambient_light_energy=.85
    world.add_child(env)
    var sun := DirectionalLight3D.new()
    sun.rotation_degrees=Vector3(-38,51,0)
    sun.light_energy=1.6
    sun.shadow_enabled=true
    world.add_child(sun)
    cam=Camera3D.new()
    cam.fov=51
    world.add_child(cam)
    view(0)
    car=DRIVE.new()
    for i in 3:
        var doc := GLTFDocument.new()
        var state := GLTFState.new()
        var err := doc.append_from_file(get_script().resource_path.get_base_dir().path_join("Coach%d.glb"%i),state)
        if err!=OK:
            push_error("Coach load failed %d"%err)
            quit(1)
            return
        var model := doc.generate_scene(state)
        model.name=["Near","Medium","Far"][i]
        model.visible=i==0
        car.add_child(model)
    world.add_child(car)
    print("AXLES=",car.axles.size()," FINISHES=",car.finishes.size())
    if car.axles.size()!=12 or car.finishes.is_empty():
        quit(2)
        return
    if "--verify" in OS.get_cmdline_user_args():
        speed=0.
        for d in [10.,55.,180.,15.]:
            cam.position=Vector3(d,0,0)
            car.position.z+=PI*car.RADIUS*.5
            car._process(0.)
            var expected := 0 if d<45 else (1 if d<150 else 2)
            for i in 3:
                if car.get_child(i).visible!=(i==expected):
                    quit(3)
                    return
            for axis in car.axles:
                if abs(axis.basis.y.z-sin(car.phase))>.001:
                    quit(4)
                    return
        car.position.z=0
        car._process(0.)
        if abs(sin(car.phase))>.001:
            quit(5)
            return
        print("LOD, forward and reverse checks passed")
        quit()
        return
    var panel := PanelContainer.new()
    root.add_child(panel)
    var column := VBoxContainer.new()
    panel.add_child(column)
    var buttons := HBoxContainer.new()
    column.add_child(buttons)
    for i in 4:
        var button := Button.new()
        button.text=["轮对","车端","窗帘","客室"][i]
        button.pressed.connect(view.bind(i))
        buttons.add_child(button)
    var pause := Button.new()
    pause.text="暂停 / 继续"
    pause.pressed.connect(toggle)
    buttons.add_child(pause)
    var reverse := Button.new()
    reverse.text="换向"
    reverse.pressed.connect(invert)
    buttons.add_child(reverse)
    var row := HBoxContainer.new()
    column.add_child(row)
    for key in ["dust","streaks","rust","fade"]:
        var label := Label.new()
        label.text={"dust":"尘","streaks":"雨","rust":"锈","fade":"褪色"}[key]
        row.add_child(label)
        var slider := HSlider.new()
        slider.custom_minimum_size.x=81
        slider.max_value=1
        slider.step=.01
        slider.value=car.get(key)
        slider.value_changed.connect(adjust.bind(key))
        row.add_child(slider)

func adjust(amount:float,key:String) -> void:
    car.set(key,amount)

func invert() -> void:
    speed=-speed
    saved=-saved

func toggle() -> void:
    speed=saved if speed==0 else 0.

func _process(delta:float) -> bool:
    if car and speed!=0:
        car.roll(delta*speed)
    return false
