extends "res://plugins/vehicles/yz25k/coach.gd"

# Side elevation rectified from YZ25T 351325. Longitudinal dimensions in metres.
# The unphotographed flank follows the same bays pending a reverse-side reference.
const NAVY := "102b48"
const PORCELAIN := "ebeae4"
const SILL := "a41f26"
const SKIRT := "282e33"
const TOP := 3.116
const BASE := 1.984
const BAYS := [-9.16,-7.48,-5.80,-4.12,-2.44,-.76,.92,2.60,4.28,5.96,7.64,9.32]
const AC_T := [-11.367,11.367]

func _init() -> void:
	super(Series.T)

func end_paint() -> String:
	return PORCELAIN

func roof_centers() -> Array:
	return AC_T

func surface(color: String, group := "") -> SurfaceTool:
	if color in ["183867","244574","2b4b75"]: color = PORCELAIN
	if color=="a7adb6": color="c8c6c0"
	if color=="858d99": color="b6b4ae"
	if color in [NAVY,PORCELAIN,SILL,SKIRT,"c8c6c0","b6b4ae"] and group=="":
		group="coach_paint"
	return super.surface(color,group)

func roof_unit(s: int, level: int) -> void:
	super.roof_unit(s,level)
	if level==2: return
	var cover: float = AC_T[0 if s<0 else 1]-s*.645
	for side in [-1,1]:
		box("777873",side*1.003,DECK+.19,cover,.01,.176,.51)
		if level==0:
			for i in 5:
				box("50514e",side*1.01,DECK+.135+i*.027,cover,.008,.011,.418)

func _lower(x: float, z: float, length: float, bottom: float, thickness: float) -> void:
	if bottom<.98:
		box(SKIRT,x,(bottom+.98)*.5,z,thickness,.98-bottom,length)
	box(SILL,x,1.007,z,thickness,.054,length)
	box(PORCELAIN,x,(1.034+BASE)*.5,z,thickness,BASE-1.034,length)

func build_leaf(side: int, end: int, level: int) -> void:
	var z := end*12.15
	var x := side*1.522
	_lower(x,z,.889,.574,.074)
	glazed_panel(Vector3(x,(TOP+BASE)*.5,z),Vector3.RIGHT*side,
		Vector2(.889,TOP-BASE),Vector2(.48,.935),.109,.074,-.008,NAVY,level)
	box(PORCELAIN,x,(3.294+TOP)*.5,z,.074,3.294-TOP,.889)
	if level<2:
		for y in [1.327,1.843]:
			box("b3b5b2",side*1.562,y,end*12.02,.01,.16,.069)
			box("555a58",side*1.569,y,end*12.02,.006,.116,.028)
		var lock := Vector3(side*1.559,1.69,end*11.92)
		rod(FRAME,lock,lock+Vector3.RIGHT*side*.012,.021,8)

# The two colours share an edge on the wall itself, not overlapping decal planes.
func _break(side: int, z: float, width: float, level: int) -> void:
	box(PORCELAIN,side*1.5095,(TOP+BASE)*.5,z,.089,TOP-BASE,width+.19)
	var steps: int = [6,3,2][level]
	for sign_z in [-1,1]:
		var edge: float = z+sign_z*width*.5
		var radius := .09
		var rows: Array[Vector2] = []
		for i in steps+1:
			var t := PI*.5*i/steps
			rows.append(Vector2(radius*(1.-cos(t)),radius*(1.-sin(t))))
		for i in range(steps,-1,-1):
			rows.append(Vector2(TOP-BASE-rows[i].x,rows[i].y))
		for j in rows.size()-1:
			var a := rows[j]
			var b := rows[j+1]
			var va := Vector3(side*1.555,BASE+a.x,edge+sign_z*a.y)
			var vb := Vector3(side*1.555,BASE+b.x,edge+sign_z*b.y)
			for paint in [NAVY,PORCELAIN]:
				var limit: float = edge+sign_z*.095 if paint==NAVY else z
				roof_quad(surface(paint,"paint_break"),va,vb,Vector3(va.x,va.y,limit),
						Vector3(vb.x,vb.y,limit),Vector3.RIGHT*side)

func _curtains(side: int, z: float, w: float, index: int, level: int) -> void:
	if level==2: return
	var gap: float = [.13,.035,.075,.32,.04,.115,.065,.028,.25,.065,.04,.125,.018][index]
	var folds := 12 if level==0 else 3
	var span := (w-gap)*.5
	for edge in [-1,1]:
		for i in folds:
			var tint := "a4ad9d" if i%2==0 else "bbc2af"
			var offset := gap*.5+span*(i+.5)/folds
			box(tint,side*(1.411+.01*(i%2)),(TOP+BASE)*.5,z+edge*offset,.014,.931,span/folds+.001)

# Fabric diffuses the saloon light. Only the pleats transmit it, never the glazing.
func add_lods(parent: Node3D, kind: int, side := 0, end := 0) -> void:
	super.add_lods(parent,kind,side,end)
	if kind!=0: return
	for lod: MeshInstance3D in parent.get_children():
		for i in lod.mesh.get_surface_count():
			var mat := lod.mesh.surface_get_material(i) as StandardMaterial3D
			if mat==null or mat.albedo_color.to_html(false) not in ["a4ad9d","bbc2af"]: continue
			var cloth := mat.duplicate() as StandardMaterial3D
			cloth.emission = Color("ffda92")
			cloth.emission_energy_multiplier = .29 if mat.albedo_color.to_html(false)=="a4ad9d" else .41
			lod.set_surface_override_material(i,cloth)
			cabin_glow.append(cloth)

func set_body_info(body_data: Dictionary, shared: Dictionary) -> void:
	super.set_body_info(body_data,shared)
	if not has_node("Markings/Order"): return
	for leaf in leaves.values():
		var old = leaf.get_node_or_null("Order")
		if old: old.free()
	for sign_node in get_node("Markings").find_children("Order*","MeshInstance3D",false,false):
		var key := Vector2i(signf(sign_node.position.x),signf(sign_node.position.z))
		sign_node.reparent(leaves[key],false)
		sign_node.name = "Order"

func cabin_window_height() -> float:
	return .943

func _bay(side: int, z: float, w: float, index: int, level: int) -> void:
	var split := index in [0,5,11,12]
	var height := cabin_window_height()
	var center := (TOP+BASE)*.5
	glazed_panel(Vector3(side*1.51,center,z),Vector3.RIGHT*side,
		Vector2(w+.08,TOP-BASE),Vector2(w,height),.064,.09,0,NAVY,level)
	if level<2:
		window_trim(side,z,w,split,level,height,.036,center,.064)
		if split: box("26313b",side*1.534,center+.172,z,.036,.071,w-.056)
	_curtains(side,z,w,index,level)

func _fill(side: int, lo: float, hi: float) -> void:
	assert(hi>lo)
	box(NAVY,side*1.51,(TOP+BASE)*.5,(lo+hi)*.5,.09,TOP-BASE,hi-lo)

func build_side(side: int, level: int) -> void:
	var x := side*1.51
	box("aaa8a3",side*1.562,eave_y-.005,0,.035,.029,25.51)
	box(PORCELAIN,x,(3.294+eave_y)*.5,0,.09,eave_y-3.294,25.5)
	for region in [[0.,23.413],[-12.672,.156],[12.672,.156]]:
		_lower(x,region[0],region[1],.98,.09)
		box(PORCELAIN,x,(TOP+3.294)*.5,region[0],.09,3.294-TOP,region[1])
	for e in [-1,1]:
		vestibule_door(side,e,level)
		_fill(side,e*12.672-.078,e*12.672+.078)
		if level<2:
			box(FRAME,side*1.562,1.743,e*10.887,.016,.116,.119)
			box("58564d",side*1.574,1.743,e*10.887,.008,.066,.071)
	_fill(side,-11.7065,-10.695)
	_break(side,-10.23,.74,level)
	var last := -9.765
	for i in BAYS.size():
		var z: float = BAYS[i]
		var width := 1.025
		_fill(side,last,z-width*.5-.04)
		_bay(side,z,width,i,level)
		last = z+width*.5+.04
	_fill(side,last,10.125)
	_break(side,10.56,.68,level)
	_fill(side,10.995,11.035)
	_bay(side,11.36,.57,12,level)
	_fill(side,11.685,11.7065)
	_equipment_skirt(side,level)

# A quarter ellipse leaves the sill vertically and meets the underside horizontally.
# Keep the existing longitudinal relief ahead of both bogies. Dimensions in metres.
const SKIRT_DROP := .487
const SKIRT_RETURN := .236
const SKIRT_GAUGE := .024

func _skirt_normal(side: int, angle: float) -> Vector3:
	return Vector3(side*SKIRT_DROP*cos(angle),-SKIRT_RETURN*sin(angle),0).normalized()

func _skirt_point(side: int, angle: float) -> Vector3:
	return Vector3(side*(1.555-SKIRT_RETURN*(1.-cos(angle))),.98-SKIRT_DROP*sin(angle),0)

# Each span shares its two edge normals with the adjacent spans, but the returns
# and end caps are hard edges. Godot front faces use clockwise winding.
func _skirt_span(st: SurfaceTool, a: Vector3, b: Vector3, na: Vector3, nb: Vector3,
		left: Vector2, right: Vector2) -> void:
	var vertices := [a+Vector3.BACK*left.x,a+Vector3.BACK*right.x,
		b+Vector3.BACK*left.y,b+Vector3.BACK*right.y]
	var flip := (b-a).cross(Vector3.BACK).dot(na+nb)<0.
	for k in ([0,2,1,1,2,3] if flip else [0,1,2,1,3,2]):
		st.set_normal(na if k<2 else nb)
		st.add_vertex(vertices[k])

func _equipment_skirt(side: int, level: int) -> void:
	var skin := surface(SKIRT,"paint_break")
	var seam := surface("181c21","panel_gap") if level<2 else skin
	var steps: int = [16,8,4][level]
	for i in steps:
		var t := PI*.5*i/steps
		var u := PI*.5*(i+1)/steps
		var a := _skirt_point(side,t)
		var b := _skirt_point(side,u)
		var na := _skirt_normal(side,t)
		var nb := _skirt_normal(side,u)
		var inner_a := a-na*SKIRT_GAUGE
		var inner_b := b-nb*SKIRT_GAUGE
		var ends := Vector2(6.96-.24*sin(t),6.96-.24*sin(u))
		# Inlay the joint strips in the skin, without floating straight bars.
		var cuts := [-ends]
		if level<2:
			for j in range(-5,6):
				cuts.append(Vector2.ONE*(j*1.227-.0045))
				cuts.append(Vector2.ONE*(j*1.227+.0045))
		cuts.append(ends)
		for j in cuts.size()-1:
			var lo: Vector2 = cuts[j]
			var hi: Vector2 = cuts[j+1]
			_skirt_span(skin if j%2==0 else seam,a,b,na,nb,lo,hi)
			_skirt_span(skin,inner_a,inner_b,-na,-nb,lo,hi)
			if i==0:
				_skirt_span(skin,a,inner_a,Vector3.UP,Vector3.UP,Vector2.ONE*lo.x,Vector2.ONE*hi.x)
			if i==steps-1:
				var inward := Vector3.LEFT*side
				_skirt_span(skin,b,inner_b,inward,inward,Vector2.ONE*lo.y,Vector2.ONE*hi.y)
		for e: int in [-1,1]:
			var za := Vector3.BACK*e*ends.x
			var zb := Vector3.BACK*e*ends.y
			var n := (b+zb-a-za).cross(inner_a-a).normalized()
			if n.z*e<0: n = -n
			roof_quad(skin,a+za,b+zb,inner_a+za,inner_b+zb,n)
	if level==0:
		var angle := asin((.98-.854)/SKIRT_DROP)
		var normal := _skirt_normal(side,angle)
		var latch := BoxMesh.new()
		latch.size = Vector3(.01,.024,.083)
		var basis := Basis(Vector3.BACK,atan2(normal.y*side,normal.x*side))
		for j in range(-5,6):
			for edge in [-1,1]:
				var pos := _skirt_point(side,angle)+normal*.003
				pos.z = j*1.227+edge*.35
				surface("495055").append_from(latch,0,Transform3D(basis,pos))
