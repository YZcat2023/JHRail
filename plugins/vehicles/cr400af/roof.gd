extends RefCounted
## AF head car: two paired banks of curved roof grilles and two shoulder
## intakes. Keep the radio aerials and their original stations. No pantograph.
const SLOTS := "res://plugins/vehicles/cr400af/art/hvac_slots.png"
static var _parts := {}
static var _equipment: ArrayMesh

# Surfaces for the enamel, recessed plenum, punched sheet and tilted vanes.
class SurfaceBatch:
	var pos := PackedVector3Array()
	var normals := PackedVector3Array()
	var uv := PackedVector2Array()
	var ids := PackedInt32Array()

	func quad(a: Vector3,b: Vector3,c: Vector3,d: Vector3,n: Vector3,other := Vector3.ZERO,u0 := 0.0,u1 := 1.0) -> void:
		var start := pos.size()
		pos.append_array(PackedVector3Array([a,b,c,d]))
		if other==Vector3.ZERO: other=n
		normals.append_array(PackedVector3Array([n,other,other,n]))
		uv.append_array(PackedVector2Array([Vector2(u0,0),Vector2(u1,0),Vector2(u1,1),Vector2(u0,1)]))
		var order := [0,1,2,0,2,3] if (c-a).cross(b-a).dot(n+other)>0 else [0,2,1,0,3,2]
		for i in order: ids.append(start+i)

	func finish(mesh: ArrayMesh, mat: Material) -> void:
		var a := []
		a.resize(Mesh.ARRAY_MAX)
		a[Mesh.ARRAY_VERTEX] = pos
		a[Mesh.ARRAY_NORMAL] = normals
		a[Mesh.ARRAY_TEX_UV] = uv
		a[Mesh.ARRAY_INDEX] = ids
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,a)
		mesh.surface_set_material(mesh.get_surface_count()-1,mat)

static func _mask() -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.resource_name = "AF punched HVAC screen"
	var image := Image.new()
	var err := image.load_png_from_buffer(FileAccess.get_file_as_bytes(SLOTS))
	if err != OK:
		push_error("CR400AF: invalid HVAC PNG mask")
		return null
	image.generate_mipmaps()
	mat.albedo_texture = ImageTexture.create_from_image(image)
	mat.albedo_color = Color("717a81")
	mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	mat.texture_repeat = false
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.roughness = .58
	mat.metallic = .28
	return mat

# Interpolate the same barrel stations as the adjacent roof, including the
# two outer normal samples; do not float a flat plate over a curved deck.
const ARCH := [
	Vector3(0,4.050,0),Vector3(.052,4.04845,.011),
	Vector3(.41413,4.037673,.0856),Vector3(.622,4.01183,.159),
	Vector3(.70996,4.000892,.1896)]
static func _bank(deck: SurfaceBatch,well: SurfaceBatch,screen: SurfaceBatch,side: float) -> void:
	for k in range(1,ARCH.size()):
		var l: Vector3 = ARCH[k-1]
		var r: Vector3 = ARCH[k]
		var a := Vector3(l.x*side,l.y,0)
		var b := Vector3(r.x*side,r.y,0)
		var n := Vector3(l.z*side,sqrt(1-l.z*l.z),0)
		var m := Vector3(r.z*side,sqrt(1-r.z*r.z),0)
		var start := 10.137085
		for span in [[10.667,11.667],[11.867,12.867],[13.137047,13.137047]]:
			var front := Vector3(0,0,start)
			var back: Vector3 = Vector3(0,0,float(span[0]))
			deck.quad(a+front,b+front,b+back,a+back,n,m)
			if span[1]==span[0]: break
			var end: Vector3 = Vector3(0,0,float(span[1]))
			start = span[1]
			if k in [1,4]:
				deck.quad(a+back,b+back,b+end,a+end,n,m)
				continue
			var floor := Vector3.DOWN*.112
			screen.quad(a+back,b+back,b+end,a+end,n,m,(l.x-.052)/.57,(r.x-.052)/.57)
			well.quad(a+back+floor,b+back+floor,b+end+floor,a+end+floor,n,m)
			well.quad(a+back,b+back,b+back+floor,a+back+floor,Vector3.BACK)
			well.quad(a+end,b+end,b+end+floor,a+end+floor,Vector3.FORWARD)
			var edge := a if k==2 else b
			well.quad(edge+back,edge+end,edge+end+floor,edge+back+floor,Vector3.RIGHT*side*(1 if k==2 else -1))

static func _intake(deck: SurfaceBatch,well: SurfaceBatch,blades: SurfaceBatch,side: float) -> void:
	var a := Vector3(side*1.5073,3.4664,0)
	var b := Vector3(side*1.4369,3.621,0)
	var n := Vector3(side*.91,.414,0).normalized()
	var f := Vector3.BACK*10.487
	var e := Vector3.BACK*11.497
	deck.quad(a+Vector3.BACK*10.137085,b+Vector3.BACK*10.137085,b+f,a+f,n)
	deck.quad(a+e,b+e,b+Vector3.BACK*12.137059,a+Vector3.BACK*12.137059,n)
	var depth := -n*.071
	var up := (b-a).normalized()
	well.quad(a+f+depth,b+f+depth,b+e+depth,a+e+depth,n)
	for z: Vector3 in [f,e]:
		well.quad(a+z,b+z,b+z+depth,a+z+depth,Vector3.BACK if z==f else Vector3.FORWARD)
	for p: Vector3 in [a,b]:
		well.quad(p+f,p+e,p+e+depth,p+f+depth,up if p==a else -up)
	for i in 6:
		var edge := a.lerp(b,(i+.13)/6.0)-n*.002
		var lip := edge+up*.023-n*.021
		var normal := (n*.023+up*.021).normalized()
		blades.quad(edge+f,lip+f,lip+e,edge+e,normal)
		# Back of a thin vane has its own return below the leading lip.
		blades.quad(edge+f-up*.0015,edge+e-up*.0015,lip+e-up*.0015,lip+f-up*.0015,-normal)

static func _replace(node: MeshInstance3D) -> ArrayMesh:
	var a := node.mesh.surface_get_arrays(0)
	# Convert imported mesh coordinates into car space before filtering; the roof
	# stations below use car X as width and car Z as length.
	var xf: Transform3D = node.get_parent().transform * node.transform
	var actual_name := String(node.get_meta("original_name",node.name))
	var v: PackedVector3Array = a[Mesh.ARRAY_VERTEX]
	var ids: PackedInt32Array = a[Mesh.ARRAY_INDEX]
	var keep := PackedInt32Array()
	for i in range(0,ids.size(),3):
		var p := xf*((v[ids[i]]+v[ids[i+1]]+v[ids[i+2]])/3)
		if actual_name=="roofG":
			if p.y>3.98 and absf(p.x)<.71 and p.z>10.137 and p.z<13.137: continue
			if p.y>3.4664 and p.y<3.621 and absf(p.x)>1.43 and p.z>10.137 and p.z<12.137: continue
		elif actual_name=="grille":
			if p.y>3.98 and absf(p.x)<.64 and p.z>10.66 and p.z<12.87: continue
			if p.y>3.46 and p.y<3.63 and absf(p.x)>1.43 and p.z>10.4 and p.z<11.54: continue
		else:
			if p.y>3.46 and p.y<3.63 and absf(p.x)>1.43 and p.z>10.4 and p.z<11.54: continue
		keep.append_array(ids.slice(i,i+3))
	a[Mesh.ARRAY_INDEX] = keep
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,a)
	mesh.surface_set_material(0,node.get_active_material(0))
	return mesh

static func install(car: Node3D) -> void:
	if car.has_node("AFRoofAir"): return
	for key in ["roofG","grille","seamThin"]:
		var node := car.find_child(key,true,false) as MeshInstance3D
		if not _parts.has(key): _parts[key] = _replace(node)
		node.mesh = _parts[key]
	if not _equipment:
		_equipment = ArrayMesh.new()
	var equipment_root := Node3D.new()
	equipment_root.name = "AFRoofAir"
	car.add_child(equipment_root)
	for side in [-1.0,1.0]:
		var shell := SurfaceBatch.new()
		var well := SurfaceBatch.new()
		var screen := SurfaceBatch.new()
		var blades := SurfaceBatch.new()
		_bank(shell,well,screen,side)
		_intake(shell,well,blades,side)
		var bank := ArrayMesh.new()
		bank.resource_name = "AF crowned HVAC bank"
		var cavity := StandardMaterial3D.new()
		cavity.albedo_color = Color("151a1e")
		cavity.roughness = .86
		var paint := car.find_child("roofG",true,false).get_active_material(0) as Material
		shell.finish(bank,paint)
		well.finish(bank,cavity)
		screen.finish(bank,_mask())
		blades.finish(bank,car.find_child("grille",true,false).get_active_material(0))
		for node: MeshInstance3D in car.find_children("*","MeshInstance3D",true,false):
			var name := String(node.name)
			if name not in ["roofG","grille","seamThin"]: continue
			var world: Transform3D = node.get_parent().transform*node.transform
			var p := world*node.mesh.get_aabb().get_center()
			if name=="roofG" and absf(p.x)>0.72 and p.y<3.82: continue
			if name=="grille" and absf(p.x)<1.0: continue
			if name=="seamThin" and p.y>3.23 and p.z>9.7: continue
			node.set_meta("original_name",name)
			if not _parts.has(name): _parts[name]=_replace(node)
			node.mesh=_parts[name]
			if name=="roofG" and absf(p.x)<.72 and p.z>10.0: node.hide()
		var mi := MeshInstance3D.new()
		mi.name = "AF roof equipment " + ("L" if side<0 else "R")
		mi.mesh = bank
		equipment_root.add_child(mi)
