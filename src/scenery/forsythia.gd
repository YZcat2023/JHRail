class_name ForsythiaShrubBuilder
extends RefCounted
## 连翘灌木：多根拱垂拗枝、先花后叶；每丛由带固定种子的独立无碰撞表面网格组成。
const SHADER := preload("res://src/scenery/forsythia.gdshader")
const UP := Vector3.UP
var rng := RandomNumberGenerator.new()
var vertices := PackedVector3Array()
var normals := PackedVector3Array()
var colors := PackedColorArray()
var uv := PackedVector2Array()
var indices := PackedInt32Array()
var far := false
var branch_count := 0
var flower_count := 0
var leaf_count := 0
var fruit_count := 0
var material: ShaderMaterial

func make_material() -> ShaderMaterial:
	var mat := ShaderMaterial.new()
	mat.shader=SHADER
	mat.set_shader_parameter("season_month",4.0)
	return mat

func build(distant: bool = false,seed_value: int = 72131) -> ArrayMesh:
	far=distant
	rng.seed=seed_value+(4301 if far else 0)
	vertices.clear()
	normals.clear()
	colors.clear()
	uv.clear()
	indices.clear()
	branch_count=0
	flower_count=0
	leaf_count=0
	fruit_count=0
	var canes:=9 if far else 15
	for i in canes:
		var angle:=TAU*float(i)/canes+rng.randf_range(-0.20,0.20)
		var radial:=Vector3(cos(angle),0.0,sin(angle))
		var height:=rng.randf_range(1.15,1.88)
		var reach:=rng.randf_range(0.74,1.42)
		var curve:=_cane_point(radial,height,reach)
		var segments:=7 if far else 12
		for j in segments:
			var t0:=float(j)/segments
			var t1:=float(j+1)/segments
			var radius0:=lerpf(0.012,0.0021,t0)
			var radius1:=lerpf(0.012,0.0015,t1)
			var color:=Color("594839").lerp(Color("95826a"),t0*0.34)
			_tube(curve.call(t0),curve.call(t1),radius0,radius1,color,3 if far else 5)
		branch_count+=1
		var spacing:=rng.randf_range(0.15,0.21)
		var nodes:=int(1.0/spacing)-1
		for j in nodes:
			var t:=0.19+float(j)*spacing
			var p: Vector3=curve.call(t)
			var tangent: Vector3=(curve.call(minf(t+0.025,0.99))-curve.call(maxf(t-0.025,0.0))).normalized()
			var azimuth:=angle+(-1.0 if j%2==0 else 1.0)*rng.randf_range(0.35,0.9)
			var outward:=Vector3(cos(azimuth),0.0,sin(azimuth))
			if not far and rng.randf()<0.17:
				_leaf_pair(p,tangent,outward,0.66,rng.randf_range(0.36,0.72))
			else:
				_leaf_pair(p,tangent,outward,0.9 if far else 1.0,rng.randf_range(0.70,1.20))
			# 腋生花沿老枝成簇但留出可见枝段；三月无叶密花，四月转黄绿交错。
			if j%2==0 or (not far and rng.randf()<0.30):
				var nflower:=1 if far or rng.randf()<0.74 else 2
				for k in nflower:
					var fp:=p+tangent*rng.randf_range(-0.018,0.018)+outward*rng.randf_range(-0.015,0.015)
					_flower(fp,(UP+tangent*0.36+outward*rng.randf_range(-0.3,0.3)).normalized())
					flower_count+=1
			# 细长蒴果在夏秋挂枝，低面数并由同一季相着色器按月份显隐。
			if j%3==0 and (far or rng.randf()<0.72):
				_capsule(p+outward*0.025,(tangent*0.25+outward*0.70+UP*0.12).normalized())
				fruit_count+=1
		# 当年细梢沿老枝上部岔出，形成松散、参差而非球形树冠。
		if not far:
			for j in 2:
				var t:=rng.randf_range(0.52,0.76)
				var base: Vector3=curve.call(t)
				var side:=Vector3(-radial.z,0,radial.x)
				var dir: Vector3=(radial+side*rng.randf_range(-0.75,0.75)).normalized()
				var tip:=base+dir*rng.randf_range(0.24,0.55)+UP*rng.randf_range(0.12,0.32)
				var prev:=base
				for sub in 4:
					var f:=float(sub+1)/4.0
					var next:=base.lerp(tip,f)+UP*sin(f*PI)*0.045
					_tube(prev,next,lerpf(0.0028,0.0010,f),lerpf(0.0022,0.0007,f),Color("735d48"),4)
					prev=next
					if sub==3 and rng.randf()<0.7:
						_flower(next,(UP+dir*0.55).normalized())
						flower_count+=1
	var arrays: Array=[]
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX]=vertices
	arrays[Mesh.ARRAY_NORMAL]=normals
	arrays[Mesh.ARRAY_COLOR]=colors
	arrays[Mesh.ARRAY_TEX_UV]=uv
	arrays[Mesh.ARRAY_INDEX]=indices
	var mesh:=ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,arrays)
	material=make_material()
	mesh.surface_set_material(0,material)
	return mesh

func _cane_point(radial: Vector3,height: float,reach: float) -> Callable:
	var direction:=radial
	var twist:=rng.randf_range(-0.24,0.24)
	return func(t: float) -> Vector3:
		var f:=smoothstep(0.0,1.0,t)
		var rise: float
		if t<0.68:
			rise=lerpf(0.075,height,smoothstep(0.0,0.68,t))
		else:
			rise=lerpf(height,rng.randf_range(0.19,0.48),smoothstep(0.68,1.0,t))
		var side:=Vector3(-direction.z,0,direction.x)*sin(PI*t)*twist
		return direction*(0.075+reach*pow(t,1.12))+side+UP*rise

func _point(p: Vector3,n: Vector3,color: Color,kind: float,v: float) -> void:
	vertices.append(p)
	normals.append(n.normalized())
	colors.append(color.srgb_to_linear())
	uv.append(Vector2(kind,v))

func _tube(a: Vector3,b: Vector3,ra: float,rb: float,color: Color,sides: int) -> void:
	var axis: Vector3=b-a
	if axis.length_squared()<1e-9:
		return
	axis=axis.normalized()
	var x:=axis.cross(UP).normalized()
	if x.length_squared()<0.1:
		x=axis.cross(Vector3.FORWARD).normalized()
	var z:=x.cross(axis).normalized()
	var start:=vertices.size()
	for j in sides+1:
		var u:=float(j)/sides
		var normal:=x*cos(TAU*u)+z*sin(TAU*u)
		_point(a+normal*ra,normal,color,2.0+u,0.0)
		_point(b+normal*rb,normal,color,2.0+u,1.0)
		if j>0:
			var k:=start+j*2
			indices.append_array(PackedInt32Array([k-2,k-1,k,k-1,k+1,k]))

func _leaf_pair(p: Vector3,tangent: Vector3,outward: Vector3,scale: float,variation: float) -> void:
	var perpendicular:=Vector3(-outward.z,0,outward.x)
	for side in [-1.0,1.0]:
		var dir: Vector3=(outward*0.72+perpendicular*side*0.48+UP*0.24).normalized()
		_leaf(p,dir,perpendicular,0.062*scale*variation,0.023*scale*variation)

func _leaf(base: Vector3,direction: Vector3,side: Vector3,length: float,half_width: float) -> void:
	var normal:=side.cross(direction).normalized()
	var start:=vertices.size()
	var steps:=2 if far else 3
	var flip:=1.0 if rng.randf()<0.5 else -1.0
	for j in steps+1:
		var t:=float(j)/steps
		var point:=base+direction*length*t+UP*sin(PI*t)*length*0.11
		var width:=half_width*pow(maxf(sin(PI*t),0.0),0.72)*(0.88+0.12*cos(TAU*t*5.0))
		_point(point-side*width,normal,Color("41713c").lerp(Color("78a650"),t*0.42),0.0,t)
		_point(point+side*width,normal,Color("4e8043"),1.0,t)
		if j>0:
			var k:=start+j*2
			indices.append_array(PackedInt32Array([k-2,k-1,k,k-1,k+1,k]))
	leaf_count+=1
	if flip<0.0:
		for k in range(start,vertices.size()):
			normals[k]=-normals[k]

func _flower(base: Vector3,direction: Vector3) -> void:
	var length:=rng.randf_range(0.023,0.037)*(0.88 if far else 1.0)
	var axis: Vector3=(direction+UP*0.36).normalized()
	var center:=base+axis*length*0.5
	# 四裂绿色花萼，萼片略向下反卷。
	var side:=axis.cross(Vector3.FORWARD).normalized()
	if side.length_squared()<0.1:
		side=axis.cross(Vector3.RIGHT).normalized()
	var across:=axis.cross(side).normalized()
	var green:=Color("768347")
	for j in 4:
		var a:=TAU*float(j)/4.0
		var radial:=side*cos(a)+across*sin(a)
		var begin:=base+radial*0.0020
		var tip:=base+axis*length*0.25+radial*0.006
		_triangle(begin,begin+axis*0.004+radial*0.0015,tip,green,3.0)
	var flower_top:=center+axis*length*0.35
	_tube(base+axis*0.001,flower_top,0.0030,0.0060,Color("e4a912"),7 if not far else 5)
	# 独立的四片长钟形裂片：管基彼此闭合，外端舒展成复瓦状。
	for j in 4:
		var a:=TAU*float(j)/4.0+rng.randf_range(-0.12,0.12)
		var radial:=side*cos(a)+across*sin(a)
		var petal_start:=flower_top-axis*length*0.06
		var petal_end:=flower_top+axis*length*0.57+radial*length*0.23
		var lateral:=axis.cross(radial).normalized()
		for q in 2:
			var lo:=float(q)/2.0
			var hi:=float(q+1)/2.0
			var p0:=petal_start.lerp(petal_end,lo)
			var p1:=petal_start.lerp(petal_end,hi)
			var w0:=length*0.14*(0.6+0.4*sin(PI*lo))
			var w1:=length*0.14*(0.6+0.4*sin(PI*hi))
			var n: Vector3=(p1-p0).cross(lateral).normalized()
			var idx:=vertices.size()
			_point(p0-lateral*w0,n,Color("f0a909"),6.0,lo)
			_point(p0+lateral*w0,n,Color("ffd52c"),7.0,lo)
			_point(p1-lateral*w1,n,Color("f3b412"),6.0,hi)
			_point(p1+lateral*w1,n,Color("ffdb36"),7.0,hi)
			indices.append_array(PackedInt32Array([idx,idx+2,idx+1,idx+1,idx+2,idx+3]))
	# 两枚相邻雄蕊，细花丝伸至冠裂片内。
	for j in 2:
		var offset:=side*(float(j)-0.5)*0.0026
		_tube(center+offset+axis*0.001,center+offset+axis*length*0.38,0.00055,0.00052,Color("ad7610"),3)
		_triangle(center+offset+axis*length*0.34,center+offset+axis*length*0.38+side*0.0008,center+offset+axis*length*0.38-side*0.0008,Color("d19a18"),6.0)

func _triangle(a: Vector3,b: Vector3,c: Vector3,color: Color,kind: float) -> void:
	var normal: Vector3=(b-a).cross(c-a).normalized()
	var start:=vertices.size()
	_point(a,normal,color,kind,0.0)
	_point(b,normal,color,kind,1.0)
	_point(c,normal,color,kind,0.5)
	indices.append_array(PackedInt32Array([start,start+1,start+2]))

func _capsule(base: Vector3,direction: Vector3) -> void:
	var axis:=direction.normalized()
	var helper:=Vector3.UP if absf(axis.dot(Vector3.UP))<0.88 else Vector3.RIGHT
	var side:=axis.cross(helper).normalized()
	var across:=axis.cross(side).normalized()
	var length:=0.034 if not far else 0.028
	var width:=0.0075 if not far else 0.006
	var rings:=4 if not far else 3
	var sides:=6 if not far else 4
	var start:=vertices.size()
	for ring in rings+1:
		var t:=float(ring)/rings
		var along: Vector3=base+axis*(t-0.5)*length
		var radius:=0.0018+width*pow(maxf(sin(PI*t),0.0),0.66)
		for j in sides:
			var angle:=TAU*float(j)/sides
			var radial:=side*cos(angle)+across*sin(angle)
			var p:=along+radial*radius
			var color:=Color("788347").lerp(Color("a18c4d"),t*0.58)
			_point(p,(radial+axis*(0.12-absf(t-0.5)*0.20)).normalized(),color,8.0,t)
			if ring>0:
				var prev:=start+(ring-1)*sides+j
				var curr:=start+ring*sides+j
				var next:=start+ring*sides+(j+1)%sides
				var prev_next:=start+(ring-1)*sides+(j+1)%sides
				indices.append_array(PackedInt32Array([prev,curr,next,prev,next,prev_next]))
