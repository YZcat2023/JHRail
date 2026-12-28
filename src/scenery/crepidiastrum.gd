extends "res://src/scenery/herb_mesh.gd"
## 尖裂假还阳参 Crepidiastrum sonchifolium。莲座根生叶、互生抱茎叶、黄头状花序。

const HEIGHT := [0.0, 0.034, 0.48, 0.58, 0.65, 0.73, 0.71, 0.60, 0.46]

## 北半球 3 月抽薹，3–5 月错峰开花结实；秋冬以带锯齿的越冬莲座叶留地。
static func stage_for(month: int, _region: String, cohort: int = 0) -> int:
	match month:
		3: return Stage.EARLY if cohort == 0 else Stage.BUD
		4: return Stage.BLOOM if cohort == 0 else Stage.EARLY
		5: return Stage.LATE if cohort == 0 else Stage.BLOOM
		6: return Stage.FRUIT if cohort == 0 else Stage.LATE
		7, 8: return Stage.DRY
	return Stage.ROSETTE

func _height_at(stage: int) -> float:
	return HEIGHT[stage]

## 根生叶低贴地放射；随抽薹上段生叶渐小，宽基部抱茎而非细长对生针叶。
func _foliage() -> void:
	var rosette := phase == Stage.ROSETTE
	var count := (13 if not coarse else 9) if rosette else (9 if coarse else 14)
	var faded := phase == Stage.DRY or phase == Stage.FRUIT
	for i in count:
		var a := GOLDEN * i + rng.randf_range(-0.19, 0.19)
		var radial := _dir(a)
		var color := Color("397d46").lerp(Color("7fb34b"),rng.randf_range(0.05,0.34))
		if faded:
			color = color.lerp(Color("9d9252"),0.42 if phase == Stage.FRUIT else 0.68)
		if rosette:
			var length := rng.randf_range(0.205,0.295) * (0.88 if coarse else 1.0)
			var start := radial*rng.randf_range(0.008,0.042)+UP*0.016
			_leaf(start,radial,length,rng.randf_range(0.048,0.068),0.055,
				rng.randf_range(0.42,0.72),rng.randf_range(-0.18,0.18),color,5 if coarse else 9)
			continue
		var u := (float(i)+rng.randf_range(0,0.6))/count
		var t := 0.13+0.69*u
		var length := lerpf(0.195,0.068,pow(t,1.45))*rng.randf_range(0.83,1.16)
		var width := lerpf(0.050,0.016,pow(t,0.8))*rng.randf_range(0.87,1.11)
		var start := _axis(t)+radial*rng.randf_range(0.0015,0.006)
		var pitch := lerpf(0.30,0.88,t*t)+rng.randf_range(-0.10,0.11)
		var drop := lerpf(0.075,0.022,t)
		if faded and t<0.44:
			color=color.lerp(Color("a08c52"),0.68)
		_leaf(start,radial,length,width,pitch,drop,rng.randf_range(-0.19,0.19),color,4 if coarse else 7)

## 宽椭圆披针叶面沿弧弯折；交替的尖齿切出不均匀锯齿轮廓。
func _leaf(base: Vector3, radial: Vector3, length: float, width: float, pitch: float, bend: float, twist: float, col: Color, steps: int) -> void:
	var side := radial.cross(UP)
	var p := base
	var tooth_phase := rng.randf_range(0.0,TAU)
	for j in steps+1:
		var t := float(j)/steps
		var tangent := radial*cos(pitch-bend*smoothstep(0.0,1.0,t))+UP*sin(pitch-bend*smoothstep(0.0,1.0,t))
		if j>0:
			p += (tangent+side*(twist*0.16*t))*(length/steps)
		var lateral := side.rotated(tangent,twist*t)
		var n := lateral.cross(tangent).normalized()
		var profile := pow(maxf(sin(PI*pow(t,0.83)),0.0),0.72)
		var root_flare := 0.33+0.67*smoothstep(0.0,0.20,t)
		var serration := 1.0+0.14*sin(t*TAU*7.0+tooth_phase)*smoothstep(0.04,0.17,t)*(1.0-smoothstep(0.80,0.96,t))
		var r := width*profile*root_flare*serration
		var shade := col.darkened(0.15*(1.0-t))
		var k := verts.size()
		if j==steps:
			_point(p,n,col,0.5,1.0)
			indices.append_array(PackedInt32Array([k-2,k,k-1]))
		else:
			_point(p-lateral*r,(n+lateral*0.24).normalized(),shade,0.0,t)
			_point(p+lateral*r,(n-lateral*0.24).normalized(),shade,1.0,t)
			if j>0:
				_join(k-2,k,k-1,k+1)

## 顶端伞房状聚伞分枝：枝梗逐级变短，单端绿苞在 3–5 月开放成亮黄小头状花。
func _panicle() -> void:
	var compact := phase==Stage.BUD
	var color := Color("779b49") if phase<Stage.FRUIT else Color("a48a50")
	var branches := 6 if coarse else 11
	for i in branches:
		var f := (float(i)+rng.randf_range(0.15,0.8))/branches
		var t := lerpf(0.67,0.94,f)
		var origin := _axis(t)
		var dir := _dir(GOLDEN*i+rng.randf_range(-0.3,0.3))
		var out := lerpf(0.045,0.116,f)*rng.randf_range(0.72,1.25)
		var up := lerpf(0.045,0.093,1.0-f)*rng.randf_range(0.74,1.18)
		var elbow := origin+dir*out*0.55+UP*up*0.56
		var terminal := origin+dir*out+UP*up
		_tube(origin,elbow,0.00093,0.00060,color,4 if coarse else 5)
		_tube(elbow,terminal,0.00060,0.00031,color,3)
		var flowers_on_branch := 2 if coarse else rng.randi_range(2,4)
		for j in flowers_on_branch:
			var f2:= (float(j)+rng.randf_range(0.35,0.9))/flowers_on_branch
			var root:=terminal+dir.rotated(UP,TAU*float(j)/flowers_on_branch)*f2*0.013
			var raydir:=dir.rotated(UP,GOLDEN*j+i*0.31)
			var pedicel:=rng.randf_range(0.019,0.044)*(0.48 if compact else 1.0)
			var p:=root+raydir*pedicel*0.38+UP*pedicel*0.91
			_tube(root,p,0.00043,0.00025,color,3)
			var open := phase==Stage.BLOOM or (phase==Stage.EARLY and rng.randf()>0.72) or (phase==Stage.LATE and rng.randf()>0.55)
			var fruit := phase==Stage.FRUIT or (phase==Stage.LATE and rng.randf()>0.70)
			_head(p,UP,open,fruit)
			heads+=1
			if open: flowers+=1
			if fruit: pappus+=1

func _head(p: Vector3, axis: Vector3, open: bool, fruit: bool) -> void:
	var h := 0.0046 if open else 0.0074
	var r := 0.0027 if open else 0.0021
	var green := Color("849b48") if not fruit else Color("a39159")
	# 细长总苞，纵棱和轻微渐尖，尚未开放时不画黄色花瓣。
	_tube(p,p+axis*h,r*0.69,r*0.48,green,5)
	if not open:
		return
	var center:=p+axis*h*1.02
	var rays:=10 if coarse else rng.randi_range(12,16)
	var pale:=Color("facb19").lerp(Color("ffe753"),rng.randf_range(0.0,0.32))
	for j in rays:
		var angle:=TAU*float(j)/rays+rng.randf_range(-0.08,0.08)
		var radial:=_dir(angle)
		_petal(center,radial,axis,rng.randf_range(0.0042,0.0070)*(0.83 if coarse else 1.0),
			rng.randf_range(0.0010,0.00155),pale)
	# 橙黄色花盘略高于舌状花基部；每个扇瓣是一个有实体法向的微小三角片。
	var origin:=verts.size()
	_point(center+axis*0.00048,axis,Color("d89108"),10.5,0.65)
	for j in 14:
		var a:=TAU*float(j)/14.0
		var pos:=center+_dir(a)*r*0.63+axis*0.00046
		_point(pos,axis,Color("e5a20b").lightened(0.12 if j%3==0 else 0.0),10.5,1.0)
	for j in 14:
		indices.append_array(PackedInt32Array([origin,origin+1+j,origin+1+(j+1)%14]))

func _petal(center: Vector3, radial: Vector3, axis: Vector3, length: float, width: float, color: Color) -> void:
	var side:=axis.cross(radial).normalized()
	var origin:=verts.size()
	for j in 4:
		var t:=float(j)/3.0
		var p:=center+radial*length*t+axis*(0.00045+0.00045*sin(PI*t))
		var half:=width*pow(maxf(0.0,1.0-t),0.48)*(0.82+0.18*sin(PI*t))
		_point(p-side*half,axis,color.lerp(Color("e5a818"),t*0.24),6.0,t)
		_point(p+side*half,axis,color,7.0,t)
	for j in 3:
		var k:=origin+j*2
		indices.append_array(PackedInt32Array([k,k+1,k+2,k+1,k+3,k+2]))
