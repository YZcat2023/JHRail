extends Control

const WHITE := Color('f3f2e9')
const GOLD := Color('ffce72')
const INK := Color('151a1e')
const RED := Color('ff7765')
var hud: CanvasLayer
var right := false
var drag := -1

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
 if(split){wh.y=115.; if(p.y>=120.) p.y-=125.;}
 vec2 q=abs(p-wh*.5)-wh*.5+16.;
 float d=length(max(q,vec2(0.)))+min(max(q.x,q.y),0.)-16.;
 float grain=fract(52.982*fract(dot(FRAGCOORD.xy,vec2(.06711,.005837))));
 vec3 c=mix(vec3(.31,.34,.36),vec3(.17,.19,.21),p.y/wh.y);
 c=mix(c,textureLod(screen,SCREEN_UV,3.5).rgb,.16)+.026*(grain-.5);
 COLOR=vec4(c+.22*smoothstep(-1.7,-.5,d),1.-smoothstep(-1.,0.,d));
}"""
	mat.set_shader_parameter('split',right)
	mat.set_shader_parameter('extent',size)
	resized.connect(func(): mat.set_shader_parameter('extent',size))
	glass.material = mat
	add_child(glass)

func box(r: Rect2, c: Color, radius := 5) -> void:
	var style := StyleBoxFlat.new()
	style.bg_color = c
	style.set_corner_radius_all(radius)
	draw_style_box(style,r)

func text(x: float,y: float,t: String,px := 14,c := WHITE) -> void:
	var f: Font = hud.theme.font('body')
	draw_string(f,Vector2(round(x-f.get_string_size(t,0,-1,px).x/2),y),t,0,-1,px,c)

func dial(o: Vector2,r: float,value: float,limit: int,unit: String,second := -1.0) -> void:
	for i in 4:
		draw_circle(o,r-[0,2,4,7][i],[INK,Color('99a1a3'),Color('30353a'),Color('11171b')][i],true,-1,true)
	for i in 61:
		var u := Vector2.from_angle(deg_to_rad(135+4.5*i))
		var major := i%10==0
		draw_line(o+u*(r-11),o+u*(r-(22 if major else 16)),WHITE if second>=0 or i<50 else RED,2 if major else 1,true)
		if major:
			var p := o+u*(r-32)
			text(p.x,p.y+4,str(roundi(limit*i/60.0)),12)
	text(o.x,o.y+32,unit,12)
	for v in [second,value]:
		if v<0: continue
		var u := Vector2.from_angle(deg_to_rad(135+270*minf(v/limit,1)))
		var n := u.orthogonal()*3
		draw_colored_polygon(PackedVector2Array([o-u*10+n,o+u*(r-12),o-u*10-n]),GOLD if v==value else WHITE)
	draw_circle(o,7,INK)
	draw_circle(o,4,Color('adb4b4'))
	if second<0: text(o.x,o.y+56,'%.1f'%value,21,GOLD)

func _draw() -> void:
	var sim: TrainSim = hud.driver_sim
	if sim==null: return
	if not right:
		var pipe := 0 if sim.emergency else roundi(500-140*sim.brake)
		var cyl := roundi(380*sim.cylinder_ratio())
		dial(Vector2(103,100),89,sim.speed_kmh(),120,'km/h')
		dial(Vector2(265,90),69,pipe,600,'kPa',cyl)
		text(380,51,'风压 · 估算',12)
		text(380,84,'列管 %03d'%pipe,15,GOLD)
		text(380,115,'闸缸 %03d'%cyl,15)
		text(310,181,'牵引力 %.1f kN    功率 %.0f kW'%[sim.last_te/1000,sim.power_kw()],13)
		text(103,210,hud.speed_status_pill.text,14,RED if sim.emergency or sim.slipping else WHITE)
		text(310,209,hud.distance_label.text,13)
		return
	for i in 4:
		var x := 16+184*(i%2)
		var y := 125*floori(i/2.0)
		var v: float = [(sim.direction+1)*.5,sim.throttle,sim.brake,sim.independent][i]
		text(x+32,y+29,['换向','速度手柄','大闸','小闸'][i],15)
		text(x+125,y+29,['后退','中立','前进'][sim.direction+1] if i==0 else '%d%%'%roundi(v*100),16,GOLD)
		box(Rect2(x,y+59,152,10),INK)
		for k in (3 if i==0 else 11):
			var dx: float = x+8+k*(68 if i==0 else 13.6)
			draw_line(Vector2(dx,y+51),Vector2(dx,y+43 if i==0 or k%5==0 else y+47),WHITE,1,true)
		var cx := x+8+136*v
		box(Rect2(cx-15,y+49,30,31),Color('090d10'))
		box(Rect2(cx-13,y+50,26,25),Color('343b41'))
		box(Rect2(cx-11,y+51,22,3),Color('83898b'))
		box(Rect2(cx-1.5,y+54,3,18),GOLD,1)
		text(x+10,y+100,['后','零','缓解','缓解'][i],12)
		if i==0: text(x+76,y+100,'中',12)
		text(x+142,y+100,['前','牵引','全列','机车'][i],12)

func _gui_input(event: InputEvent) -> void:
	var sim: TrainSim = hud.driver_sim
	if sim==null or hud.is_overlay_open(): return
	if event is InputEventMouseButton and event.button_index==MOUSE_BUTTON_LEFT:
		drag = -1
		if not event.pressed or fmod(event.position.y,125)>115: return
		var col := int(event.position.x>=184)
		if event.position.y<38 and col==0: return
		drag = col+2*int(event.position.y>=125)
	elif not (event is InputEventMouseMotion and event.button_mask & MOUSE_BUTTON_MASK_LEFT): return
	if drag<0: return
	var v := clampf((event.position.x-24-184*(drag%2))/136.0,0,1)
	match drag:
		0:
			if not sim.select_direction(roundi(v*2)-1): hud.show_toast('请停车并将速度手柄回零后换向')
		1: sim.throttle = v
		2: sim.brake = v
		3: sim.independent = v
	queue_redraw()

