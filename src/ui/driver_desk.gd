extends Control

const WHITE := Color('f3f2e9')
const GOLD := Color('ffce72')
const INK := Color('151a1e')
const RED := Color('ff7765')
var hud: CanvasLayer
var right := false
var bank := false
var drag := -1
var light_overlay: ColorRect
var lit := false

func _ready() -> void:
	var glass := ColorRect.new()
	glass.mouse_filter = MOUSE_FILTER_IGNORE
	glass.show_behind_parent = true
	glass.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	var mat := ShaderMaterial.new()
	mat.shader = Shader.new()
	mat.shader.code = """
shader_type canvas_item;
uniform sampler2D screen : hint_screen_texture, filter_linear_mipmap;
uniform vec2 extent;
uniform bool split;
void fragment(){
 vec2 wh=extent;
 vec2 p=UV*wh;
 if(split){wh.y=169.; if(p.y>=174.) p.y-=179.;}
 vec2 q=abs(p-wh*.5)-wh*.5+16.;
 float d=length(max(q,vec2(0.)))+min(max(q.x,q.y),0.)-16.;
 float grain=fract(52.982*fract(dot(FRAGCOORD.xy,vec2(.06711,.005837))));
 vec3 c=mix(vec3(.42,.45,.48),vec3(.24,.27,.30),p.y/wh.y);
 c=mix(c,textureLod(screen,SCREEN_UV,3.5).rgb,.11)+.026*(grain-.5);
 COLOR=vec4(c+.22*smoothstep(-1.7,-.5,d),1.-smoothstep(-1.,0.,d));
}"""
	mat.set_shader_parameter('split',right)
	mat.set_shader_parameter('extent',size)
	resized.connect(func(): mat.set_shader_parameter('extent',size))
	glass.material = mat
	add_child(glass)
	if not right and not bank:
		make_lights()
		light_overlay.hide()

# Local additive light pools clipped to the inside of each bezel.
func make_lights() -> void:
	light_overlay = ColorRect.new()
	light_overlay.mouse_filter = MOUSE_FILTER_IGNORE
	light_overlay.size = Vector2(434,222)
	var mat := ShaderMaterial.new()
	mat.shader = Shader.new()
	mat.shader.code = """
shader_type canvas_item;
render_mode unshaded, blend_add;
float pool(vec2 q) {
    float d = dot(q,q);
    return .32*exp(-d/156.) + .50*exp(-d/28.) + .44*exp(-d/4.);
}
float ring(vec2 q, float r) {
    float edge = r-length(q);
    vec2 lamp = vec2(.8,.6)*(r-1.8);
    return smoothstep(0.,1.5,edge)*(1.-smoothstep(1.,max(8.,r*.32),edge))*(.16+pool(abs(q)-lamp));
}
void fragment(){
    vec2 p = UV*vec2(434.,222.);
    float light = ring(p-vec2(106.,111.),76.) + ring(p-vec2(268.,111.),62.);
    vec2 q = abs(p-vec2(378.,113.5));
    float edge = min(32.-q.x,63.5-q.y);
    light += smoothstep(0.,2.,edge)*(1.-smoothstep(1.,16.,edge))*(.11+pool(q-vec2(30.,38.)));
    COLOR = vec4(vec3(.10,1.,.30)*light,1.);
}"""
	light_overlay.material = mat
	add_child(light_overlay)

func box(r: Rect2, c: Color, radius := 5) -> void:
	var style := StyleBoxFlat.new()
	style.bg_color = c
	style.set_corner_radius_all(radius)
	draw_style_box(style,r)

func text(x: float,y: float,t: String,px := 14,c := WHITE) -> void:
	var f: Font = hud.theme.font('body')
	draw_string(f,Vector2(round(x-f.get_string_size(t,0,-1,px).x/2),y),t,0,-1,px,c)

func screw(x: float,y: float) -> void:
	var o := Vector2(x,y)
	draw_circle(o,4,Color('111415'),true,-1,true)
	draw_circle(o-Vector2(.4,.6),3,Color('81878a'),true,-1,true)
	draw_line(o-Vector2(2,1),o+Vector2(2,1),INK,1.5,true)

func plate(r: Rect2) -> void:
	box(r.grow(1),Color('94999b'),6)
	box(r,Color('080a0c'))
	box(r.grow(-2),Color('24282b'),4)
	for x in [r.position.x+9,r.end.x-9]:
		for y in [r.position.y+9,r.end.y-9]: screw(x,y)

func badge(x: float,y: float,t: String,w: float) -> void:
	box(Rect2(x-w/2,y-13,w,19),Color('949897'),2)
	box(Rect2(x-w/2+1,y-12,w-2,17),Color('16191b'),2)
	text(x,y+1,t,12)

func dial(o: Vector2,r: float,value: float,limit: int,unit: String,second := -1.0) -> void:
	var air := second>=0
	var ink := INK if air else WHITE
	draw_circle(o+Vector2(2,4),r+1,Color('00000088'),true,-1,true)
	for i in 6:
		draw_circle(o,r-[0,1,3,5,7,9][i],[Color('878c8c'),Color('090b0d'),Color('484c4e'),Color('131416'),Color('080909'),(Color('b6bdb6') if lit else Color('e7e6dc')) if air else Color('17191a')][i],true,-1,true)
	draw_arc(o,r-4,3.3,5.4,48,Color('adb2b3'),1.4,true)
	for i in 61:
		var u := Vector2.from_angle(deg_to_rad(135+4.5*i))
		var major := i%10==0
		draw_line(o+u*(r-11),o+u*(r-(22 if major else (19 if i%5==0 else 16))),ink if air or i<50 else RED,2 if major else 1,true)
		if major:
			var p := o+u*(r-32)
			text(p.x,p.y+4,str(roundi(limit*i/60.0)),12,ink)
	text(o.x,o.y+27,unit,13,ink)
	for j in 2:
		var v := second if j==0 else value
		if v<0: continue
		var u := Vector2.from_angle(deg_to_rad(135+270*minf(v/limit,1)))
		var n := u.orthogonal()*2.5
		draw_colored_polygon(PackedVector2Array([o-u*12+n,o+u*(r-13),o-u*12-n]),(INK if j else Color('b33122')) if air else Color('ffe893'))
	draw_circle(o,7,INK)
	draw_circle(o,4,Color('adb4b4'))
	if not air:
		box(Rect2(o.x-24,o.y+34,48,21),Color('080b0b'),2)
		text(o.x,o.y+50,'%.1f'%value,16,Color('cce9d5'))

const LAMPS := ['前照灯','副照灯','标志灯','仪表灯','司机室灯']
const SWITCH_SPACING := 52.0

## 第 6 个开关随牵引类型变化：电力/动车组＝升弓，内燃＝起机，蒸汽与拖车没有。
func _traction_kind() -> String:
	return hud.driver_sim.traction_control() if hud.driver_sim != null else ""

func _switch_count() -> int:
	return 6 if _traction_kind() != "" else 5

func _switch_x(i: int, count: int) -> float:
	return size.x * 0.5 + (float(i) - (count - 1) * 0.5) * SWITCH_SPACING

func _switch_label(i: int) -> String:
	if i < LAMPS.size():
		return LAMPS[i]
	return hud.driver_sim.traction_control_label() if hud.driver_sim != null else ""

func _switch_on(i: int) -> bool:
	if i < LAMPS.size():
		return bool(hud.lamps[i])
	return hud.driver_sim.traction_control_enabled() if hud.driver_sim != null else true

func _toggle_switch(i: int) -> void:
	if i < LAMPS.size():
		hud.lamps[i] = not hud.lamps[i]
		hud.lamp_changed.emit(i, hud.lamps[i])
	elif hud.driver_sim != null:
		hud.driver_sim.toggle_traction_control()
	if hud.instruments != null:
		hud.instruments.queue_redraw()
	queue_redraw()

func switches() -> void:
	for x in [8,322]:
		for y in [9,99]: screw(x,y)
	var count := _switch_count()
	for i in count:
		var x := _switch_x(i, count)
		var on := _switch_on(i)
		box(Rect2(x-10,22,22,50),Color('8c9193'),2)
		box(Rect2(x-10,21,21,49),Color('101214'),2)
		box(Rect2(x-8,24,17,43),Color('303336'),1)
		text(x-20,32,'开',11,WHITE if on else Color('bfc3c5'))
		text(x-20,68,'关',11,WHITE if not on else Color('bfc3c5'))
		var y := 16 if on else 47
		var base := 54 if on else 34
		draw_colored_polygon(PackedVector2Array([Vector2(x-7,base),Vector2(x+8,base),Vector2(x+11,y+6),Vector2(x-11,y+6)]),Color('131518'))
		box(Rect2(x-9,mini(base,y+9),15,absi(base-y-9)),Color('25292d'),2)
		box(Rect2(x-12,y,24,20),Color('0b0c0e'),3)
		box(Rect2(x-11,y+1,19,16),Color('22262a'),2)
		box(Rect2(x-10,y+3,18,3),Color('747a7d'),1)
		box(Rect2(x-10,y+5,18,2),WHITE,1)
		draw_rect(Rect2(x-24,78.5,48,18),Color('d2d6d6'),false,1.0)
		text(x,92,_switch_label(i),12)

func electric_meter(power_kw: float) -> void:
	# Ideal input current, ignoring losses and power factor; no live line-voltage model.
	const KV := 25.0
	var amps := power_kw/KV
	badge(378,35,'网压 / 电流',76)
	box(Rect2(341,45,74,153),Color('090b0e'),4)
	box(Rect2(343,47,70,149),Color('42464a'),3)
	box(Rect2(346,50,64,127),Color('131518'),2)
	for side in [-1,1]:
		var edge := PackedVector2Array()
		for k in 61:
			var t := k/60.0
			edge.append(Vector2(378+side*(24+3*sin(PI*t)),168-109*t))
		draw_polyline(edge,Color('97aba0') if lit else Color('edf1eb'),5,true)
		var count := 30 if side<0 else 40
		for k in range(count+1):
			var t := float(k)/count
			var pt := Vector2(378+side*(24+3*sin(PI*t)),168-109*t)
			var major := k%(5 if side<0 else 10)==0
			draw_line(pt,pt-Vector2(side*(8 if major else 5),0),WHITE,1,true)
			if major: text(pt.x-side*(15 if side<0 else 16),pt.y+3,str(k if side<0 else k*10-200),9,WHITE)
		var ratio := KV/30.0 if side<0 else clampf((amps+200)/400,0,1)
		var y := 168-109*ratio
		var x: float = 378+side*(24+3*sin(PI*ratio))
		draw_line(Vector2(x+side*4,y),Vector2(x-side*9,y),Color('71eabb'),3,true)
	screw(350,186)
	screw(406,186)
	box(Rect2(357,180,42,13),Color('d6e6df'),1)
	text(378,190,'kV     A',10,INK)

## 列车管/制动缸气压跟随：目标值按手柄位置给出，实际值按时间常数逼近，
## 避免指针一帧跳到目标、紧急时管压瞬间归零的抽搐感。
const PIPE_RELEASE_KPA := 500.0
const PIPE_SERVICE_REDUCTION_KPA := 140.0
const CYL_MAX_KPA := 380.0
const CYL_EMERGENCY_KPA := 420.0
const TAU_PIPE_SERVICE := 0.9
const TAU_PIPE_RELEASE := 2.6
const TAU_PIPE_EMERGENCY := 0.5
const TAU_CYL_APPLY := 1.4
const TAU_CYL_RELEASE := 2.6
const TAU_CYL_EMERGENCY := 0.7

var pipe_kpa := PIPE_RELEASE_KPA
var cyl_kpa := 0.0

static func _approach_kpa(current: float, target: float, tau: float, dt: float) -> float:
	if tau <= 0.0 or dt <= 0.0:
		return target
	return lerpf(current, target, 1.0 - exp(-dt / tau))

func _process(delta: float) -> void:
	var sim: TrainSim = hud.driver_sim if hud != null else null
	if sim == null:
		return
	var target_pipe := PIPE_RELEASE_KPA - PIPE_SERVICE_REDUCTION_KPA * clampf(sim.brake, 0.0, 1.0)
	var target_cyl := CYL_MAX_KPA * clampf(maxf(sim.brake, sim.independent), 0.0, 1.0)
	var tau_pipe := TAU_PIPE_SERVICE if target_pipe < pipe_kpa else TAU_PIPE_RELEASE
	var tau_cyl := TAU_CYL_APPLY if target_cyl > cyl_kpa else TAU_CYL_RELEASE
	if sim.emergency:
		target_pipe = 0.0
		target_cyl = CYL_EMERGENCY_KPA
		tau_pipe = TAU_PIPE_EMERGENCY
		tau_cyl = TAU_CYL_EMERGENCY
	var next_pipe := _approach_kpa(pipe_kpa, target_pipe, tau_pipe, delta)
	var next_cyl := _approach_kpa(cyl_kpa, target_cyl, tau_cyl, delta)
	if absf(next_pipe - pipe_kpa) > 0.01 or absf(next_cyl - cyl_kpa) > 0.01:
		pipe_kpa = next_pipe
		cyl_kpa = next_cyl
		if is_inside_tree() and not right and not bank:
			queue_redraw()

func reset_air() -> void:
	pipe_kpa = PIPE_RELEASE_KPA
	cyl_kpa = 0.0

func _draw() -> void:
	if bank:
		switches()
		return
	var sim: TrainSim = hud.driver_sim
	if sim==null: return
	if not right:
		lit = hud.lamps[3]
		light_overlay.visible = lit
		var pipe := pipe_kpa
		var cyl := cyl_kpa
		plate(Rect2(9,9,416,204))
		dial(Vector2(106,111),85,sim.speed_kmh(),120,'km/h')
		dial(Vector2(268,111),71,pipe,600,'kPa',cyl)
		electric_meter(sim.power_kw())
		if not lit: box(Rect2(19,22,393,177),Color('050b1322'),5)
		return
	for y in [0,179]:
		plate(Rect2(10,y+10,276,149))
		draw_line(Vector2(148,y+20),Vector2(148,y+149),Color('545759'),1)
	for i in 4:
		var x := 68+138*(i%2)
		var y := 179*floori(i/2.0)
		var v: float = [(sim.direction+1)*.5,sim.throttle,sim.brake,sim.independent][i]
		var names := [['前','中','后'],['满','半','零'],['缓解','常用','全制'],['缓解','半制','全制']]
		badge(x+11,y+144,['换 向','速度手柄','大 闸','小 闸'][i],76)
		if i!=1:
			rotary(i,1-v if i==0 else v,names[i])
			continue
		box(Rect2(x-18,y+23,36,101),Color('61676a'),10)
		box(Rect2(x-17,y+24,34,99),Color('0b0d0e'),9)
		box(Rect2(x-9,y+26,18,95),Color('020304'),7)
		for k in 11:
			var yy := y+34+k*7.8
			draw_line(Vector2(x+20,yy),Vector2(x+(30 if k%5==0 else 25),yy),WHITE,1,true)
			if k%5==0: text(x+48,yy+4,names[i][k/5],12)
		var h := y+34+78*(1-v if i<2 else v)
		var pivot := Vector2(x,y+75)
		var head := Vector2(x-9,h)
		for j in 5:
			draw_circle(pivot,17-j*3,[Color('07090b'),Color('c4c8c7'),Color('494e50'),Color('17191a'),Color('afb2af')][j],true,-1,true)
		draw_line(pivot+Vector2(4,3),head+Vector2(4,3),Color('000000aa'),15,true)
		for j in 4:
			var shift := Vector2(-j*1.3,0)
			draw_line(pivot+shift,head+shift,[Color('32373c'),Color('969b9e'),WHITE,Color('868e90')][j],12-j*3,true)
		grip(head,i)
	for i in 2:
		var y := [57,117][i] as int
		var hot: bool = i==1 and sim.emergency
		box(Rect2(302,y-27,50,54),Color('1c2023'),6)
		box(Rect2(305,y-25,44,46),Color('e8593f') if hot else (Color('a2392c') if i==1 else Color('40464b')),4)
		draw_line(Vector2(309,y-23),Vector2(345,y-23),Color('ffffff55'),2)
		text(327,y+4,['鸣笛','缓解' if hot else '紧急'][i],14)
	text(327,296,'大 %d%%'%roundi(sim.brake*100),12)
	text(327,318,'小 %d%%'%roundi(sim.independent*100),12)

const SWEEP := 0.76
const STEEL := ['232831','616974','939ba7','dddfe3','f5f4f3','c2c7cb','989fab','727a85','525963','333a44','757e8a','a8acb4','343940']

func hub(i: int) -> Vector2:
	return Vector2(71,74) if i==0 else Vector2(93+138*(i%2),253)

func steel_rod(a: Vector2,b: Vector2,r: float) -> void:
	var normal := (b-a).normalized().orthogonal()
	draw_line(a,b,Color('101216'),2*r+2,true)
	for j in STEEL.size():
		var shift := normal*r*(j/6.0-1)
		draw_line(a+shift,b+shift,Color(STEEL[j]),r/6+.55,true)

func plinth(o: Vector2, reverser: bool) -> void:
	# Fixed engraved face, separate from the moving spindle.
	draw_circle(o+Vector2(1,2),52,Color('08090b'),true,-1,true)
	draw_circle(o,52,Color('585a5e') if reverser else Color('b4b0a7'),true,-1,true)
	draw_circle(o,51,Color('18191d') if reverser else Color('101114'),true,-1,true)
	draw_arc(o,50.5,PI,PI*1.65,48,Color('ffffff44'),1,true)
	if not reverser:
		for k in 60:
			var u := Vector2.from_angle(k*TAU/60)
			draw_line(o+u*49,o+u*(44 if k%5==0 else 47),Color('d7d3c7'),1,true)

func reverser(o: Vector2,angle: float) -> void:
	plinth(o,true)
	for k in 3:
		var pos := o-Vector2.from_angle(SWEEP*(1-k))*35
		text(pos.x,pos.y+4,['后退','0','前进'][k],12)
	draw_set_transform(o,angle)
	box(Rect2(8,-4,54,8),Color('060709'),3)
	box(Rect2(12,-3,42,2),Color('303136'),1)
	box(Rect2(41,-9,32,18),Color('050608'),6)
	box(Rect2(42,-8,30,11),Color('1b1c20'),5)
	box(Rect2(45,-6,23,2),Color('37383b'),1)
	for j in 4:
		draw_circle(Vector2.ZERO,21-j,[Color('060709'),Color('323338'),Color('090a0c'),Color('202125')][j],true,-1,true)
	# Plain triangular index, not the painted red emblem.
	draw_polyline(PackedVector2Array([Vector2(-14,0),Vector2(7,-9),Vector2(7,9),Vector2(-14,0)]),Color('c2c3c4'),1.6,true)
	draw_set_transform(Vector2.ZERO)

func rotary(i: int,v: float,labels: Array) -> void:
	var o := hub(i)
	var angle := SWEEP*(1-2*v)
	if i==0:
		reverser(o,-angle)
		return
	plinth(o,false)
	for k in 3:
		var pos := o+Vector2.from_angle(SWEEP*(1-k))*31
		text(pos.x,pos.y+4,labels[k],11)
	for j in 4:
		draw_circle(o,18-j,[Color('9c9ea1'),Color('383a40'),Color('15171c'),Color('818890')][j],true,-1,true)
	draw_set_transform(o,angle)
	draw_line(Vector2(42,0),Vector2(50,0),GOLD,2.5,true)
	if i==2:
		# One-sided, round-ended polished handle, capped at the spindle.
		steel_rod(Vector2.ZERO,Vector2(-34,0),5)
		for j in 2:
			var end := Vector2(-27-34*j,0)
			draw_circle(end,10,Color('2a2d33'),true,-1,true)
			draw_circle(end,9,Color('929ba5'),true,-1,true)
			draw_circle(end+Vector2(-1,-2),6,Color('c3cbd1'),true,-1,true)
		steel_rod(Vector2(-27,0),Vector2(-61,0),9)
		draw_arc(Vector2(-61,0),8,PI,PI*1.5,18,Color('e5ebef'),2,true)
		for j in 5:
			draw_circle(Vector2.ZERO,14-j*2,[Color('42474f'),Color('e3e5e8'),Color('858d96'),Color('b0b7be'),Color('c5cbd1')][j],true,-1,true)
	else:
		steel_rod(Vector2.ZERO,Vector2(-23,5),4)
		steel_rod(Vector2(-22,5),Vector2(-46,0),4)
		for j in 24:
			var t := j/23.0
			var rad := 5+7*smoothstep(0,1,t)
			var pt := Vector2(-40-24*t,0)
			draw_circle(pt,rad,Color('08090b'),true,-1,true)
			draw_circle(pt-Vector2(0,1),rad*.85,Color('1b1c20'),true,-1,true)
		for j in 9:
			draw_circle(Vector2(-64,-3),8-j,Color('202125').lerp(Color('67686b'),pow(j/9.0,3)),true,-1,true)
		draw_circle(Vector2.ZERO,14,Color('555b61'),true,-1,true)
		for j in 3:
			var points := PackedVector2Array()
			for k in 6:
				points.append(Vector2.from_angle(TAU*k/6)*(13-2*j))
			draw_colored_polygon(points,[Color('282c31'),Color('d4d7da'),Color('858e98')][j])
	draw_set_transform(Vector2.ZERO)

func grip(p: Vector2,i: int) -> void:
	var w := [11,23,15,12][i] as int
	var radius := 13 if i==0 else 6
	box(Rect2(p.x-w+3,p.y-10,w*2,28),Color('00000099'),radius)
	for k in 13:
		var c := Color('090a0b').lerp(Color('54585b'),pow(1.0-absf(k-8)/9.0,3))
		box(Rect2(p.x-w+k*.35,p.y-13+k*.24,w*2-k*.7,27-k*1.2),c,radius)
	box(Rect2(p.x-w*.55,p.y-9,w*1.1,2),Color('ffffff66'),1)
	if i>1: draw_line(p-Vector2(w-4,0),p+Vector2(w-4,0),Color('858789'),1)

func _gui_input(event: InputEvent) -> void:
	var sim: TrainSim = hud.driver_sim
	if sim==null or hud.is_overlay_open(): return
	if event is InputEventMouseButton and event.button_index==MOUSE_BUTTON_LEFT:
		if bank:
			var count := _switch_count()
			var idx := roundi((event.position.x - _switch_x(0, count)) / SWITCH_SPACING)
			if event.pressed and idx>=0 and idx<count:
				_toggle_switch(idx)
			return
		drag = -1
		if not event.pressed: return
		var p: Vector2 = event.position
		if p.x>=290:
			if absf(p.y-57)<27: hud._on_touch_tap('horn')
			elif absf(p.y-117)<27: hud._on_touch_tap('emergency')
			return
		if fmod(p.y,179)<15 or fmod(p.y,179)>130: return
		drag = int(p.x>=148)+2*int(p.y>=179)
	elif not (event is InputEventMouseMotion and event.button_mask & MOUSE_BUTTON_MASK_LEFT): return
	if drag<0: return
	var v := clampf((event.position.y-34-179*floori(drag/2.0))/78.0,0,1)
	if drag!=1:
		var delta: Vector2 = event.position-hub(drag)
		if delta.length()<12: return
		# The engraved scale and handle are on opposite sides of the spindle.
		if (drag==0 and delta.x<0) or (drag!=0 and delta.x>0):
			delta = -delta
		var angle := atan2(-delta.y,delta.x) if drag==0 else atan2(-delta.y,-delta.x)
		v = clampf(.5-angle/(2*SWEEP),0,1)
	match drag:
		0:
			if not sim.select_direction(1-roundi(v*2)):
				hud.show_toast('请停车并将速度手柄回零后换向')
				drag = -1
		1: sim.throttle = 1-v
		2: sim.brake = v
		3: sim.independent = v
	queue_redraw()
