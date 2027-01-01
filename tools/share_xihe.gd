extends SceneTree
const Route = preload("res://src/core/mobile_route.gd")
const OUTPUT = "res://assets/mobile_routes/xihe_shared.res"

func fingerprint(m: Mesh) -> String:
	var h := HashingContext.new()
	h.start(HashingContext.HASH_SHA256)
	for i in m.get_surface_count():
		for a in m.surface_get_arrays(i):
			h.update(var_to_bytes(a))
	return h.finish().hex_encode()

func _initialize():
	quit(0 if bake() else 1)

func bake() -> bool:
	var bank = load("res://assets/treegen_library.res")
	var models: Dictionary = bank.get_meta("models")
	var keys := {}
	for id in models:
		for level in 3:
			keys[fingerprint(models[id][level])] = [id,level]
	var pack = load("res://assets/mobile_routes/xihe.res")
	var data: Dictionary = pack.get_meta("route")
	var links := []
	var seen := {}
	var signatures := []
	for chunk in data.chunks.values():
		var scene = chunk.scene.instantiate()
		for n in scene.get_children():
			if not n is MultiMeshInstance3D or not n.multimesh: continue
			var mm: MultiMesh = n.multimesh
			if not mm.mesh: return false
			if not seen.has(mm.mesh): seen[mm.mesh] = keys.get(fingerprint(mm.mesh),[])
			var pair: Array = seen[mm.mesh]
			if pair.is_empty():
				if n.has_meta("tg_level"): return false
				continue
			var buffer := mm.buffer
			links.append([mm,pair[0],pair[1],mm.instance_count,mm.visible_instance_count,buffer])
			signatures.append([pair[0],pair[1],mm.instance_count,mm.visible_instance_count,buffer])
		scene.free()
	# Store the baked buffer separately so loading never uploads a placeholder.
	for row in links:
		var mm: MultiMesh = row[0]
		mm.visible_instance_count = -1
		mm.instance_count = 0
		mm.mesh = null
	data.flora_format = 2
	data.flora_links = links
	pack.set_meta("route",data)
	if ResourceSaver.save(pack,OUTPUT,ResourceSaver.FLAG_COMPRESS)!=OK: return false
	var saved = ResourceLoader.load(OUTPUT,"Resource",ResourceLoader.CACHE_MODE_IGNORE)
	var route: Dictionary = saved.get_meta("route")
	var start := Time.get_ticks_msec()
	if Route.bind_flora(route,null) or not Route.bind_flora(route,bank): return false
	print("Xihe bind ms=",Time.get_ticks_msec()-start)
	var index := 0
	var lookup := {}
	for id in models:
		for level in 3: lookup[models[id][level]] = [id,level]
	for chunk in route.chunks.values():
		var scene = chunk.scene.instantiate()
		for n in scene.get_children():
			if not n is MultiMeshInstance3D or not n.multimesh: continue
			var mm: MultiMesh = n.multimesh
			if not mm.mesh: return false
			if not lookup.has(mm.mesh): continue
			if index>=signatures.size() or signatures[index]!=lookup[mm.mesh]+[mm.instance_count,mm.visible_instance_count,mm.buffer]: return false
			index+=1
		scene.free()
	print("Xihe shared verified ",index," / ",links.size()," bytes ",FileAccess.get_file_as_bytes(OUTPUT).size())
	return index==6177 and index==links.size()
