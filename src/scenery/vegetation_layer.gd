class_name VegetationLayer
extends Node3D
## 手植植被层：把线路文档 vegetation.trees 里的树木实例画到世界。
## 与自动散布的 SceneryGenerator 并存：自动散布负责底色，本层负责用户用画刷刷下/单株种下的树。
## 网格与材质直接借用 SceneryGenerator 目录里的 _mesh / _mesh_far，阴影与 LOD 距离口径一致。

const CELL := 80.0
const NEAR_LOD_END := 250.0
const FAR_LOD_END := 620.0

var field: TerrainField
var catalog: Dictionary = {}
## Vector2i(格) -> { 树种 id: Array[Transform3D] }
var cells: Dictionary = {}
var cell_roots: Dictionary = {}
var tree_count := 0
var shown_cells := 0

func setup(p_field: TerrainField, p_catalog: Dictionary) -> void:
	field = p_field
	catalog = p_catalog

func clear() -> void:
	for key in cell_roots.keys():
		var node = cell_roots[key]
		if node != null and is_instance_valid(node):
			node.queue_free()
	cell_roots.clear()
	cells.clear()
	tree_count = 0
	shown_cells = 0

func cell_key(x: float, z: float) -> Vector2i:
	return Vector2i(floori(x / CELL), floori(z / CELL))

func has_mesh(id: String) -> bool:
	return catalog.has(id) and catalog[id].get("_mesh", null) is Mesh

func _mesh_for(id: String) -> Mesh:
	if not has_mesh(id):
		return null
	return catalog[id]["_mesh"] as Mesh

func _far_mesh_for(id: String) -> Mesh:
	if not catalog.has(id):
		return null
	var m = catalog[id].get("_mesh_far", null)
	if m is Mesh:
		return m
	return null

func _shadow_for(id: String) -> bool:
	if not catalog.has(id):
		return true
	return bool(catalog[id].get("shadow", true))

## 按文档里的全部手植树实例重建（线路加载/切换/撤销时调用）。
func apply(trees: Array) -> void:
	clear()
	for rec in trees:
		if rec is Dictionary:
			_append(rec)
	_rebuild_all_cells()

## 一次落笔只更新被触及的格，近远两级一起更新。
func add_trees(records: Array) -> void:
	var dirty := {}
	for rec: Dictionary in records:
		if _append(rec):
			dirty[cell_key(rec.x, rec.z)] = true
	for key: Vector2i in dirty:
		_rebuild_cell(key)

## 单株种植。
func add_tree(rec: Dictionary) -> bool:
	if not _append(rec):
		return false
	_rebuild_cell(cell_key(float(rec.get("x", 0.0)), float(rec.get("z", 0.0))))
	return true

func _append(rec: Dictionary) -> bool:
	var id := String(rec.get("species", ""))
	if _mesh_for(id) == null:
		return false
	var x := float(rec.get("x", 0.0))
	var z := float(rec.get("z", 0.0))
	if field != null and not field.in_bounds(x,z):
		return false
	var y := 0.0
	if field != null:
		y = field.height_at(x, z) - 0.08
	var sc := clampf(float(rec.get("scale", 1.0)), 0.3, 3.0)
	var rot := float(rec.get("rot", 0.0))
	var xf := Transform3D(Basis(Vector3.UP, rot).scaled(Vector3(sc, sc, sc)), Vector3(x, y, z))
	var ck := cell_key(x, z)
	if not cells.has(ck):
		cells[ck] = {}
	var d: Dictionary = cells[ck]
	if not d.has(id):
		d[id] = []
	(d[id] as Array).append(xf)
	tree_count += 1
	return true

## 橡皮扫过：删掉圆内的手植树，返回删除数量。文档侧由调用方同步删除对应记录。
func remove_in_disc(x: float, z: float, r: float) -> int:
	var removed := 0
	var rr := r * r
	var lo := cell_key(x - r, z - r)
	var hi := cell_key(x + r, z + r)
	for ck: Vector2i in cells.keys():
		if ck.x < lo.x or ck.x > hi.x or ck.y < lo.y or ck.y > hi.y:
			continue
		var d: Dictionary = cells[ck]
		var changed := false
		for id in d.keys():
			var keep: Array = []
			for xf in (d[id] as Array):
				var o: Vector3 = (xf as Transform3D).origin
				if Vector2(o.x - x, o.z - z).length_squared() <= rr:
					removed += 1
					changed = true
				else:
					keep.append(xf)
			d[id] = keep
		if changed:
			_rebuild_cell(ck)
	tree_count = maxi(tree_count - removed, 0)
	return removed

func count_inside(x: float, z: float, r: float) -> int:
	var n := 0
	var rr := r * r
	for ck in cells.keys():
		for id in (cells[ck] as Dictionary).keys():
			for xf in ((cells[ck] as Dictionary)[id] as Array):
				var o: Vector3 = (xf as Transform3D).origin
				if Vector2(o.x - x, o.z - z).length_squared() <= rr:
					n += 1
	return n

func _rebuild_all_cells() -> void:
	for ck in cell_roots.keys():
		var node = cell_roots[ck]
		if node != null and is_instance_valid(node):
			node.queue_free()
	cell_roots.clear()
	for ck in cells.keys():
		_rebuild_cell(ck)
	tree_count = 0
	for ck in cells.keys():
		for id in (cells[ck] as Dictionary).keys():
			tree_count += ((cells[ck] as Dictionary)[id] as Array).size()

func _rebuild_cell(ck: Vector2i) -> void:
	if cell_roots.has(ck):
		var old = cell_roots[ck]
		if old != null and is_instance_valid(old):
			remove_child(old)
			old.queue_free()
		cell_roots.erase(ck)
	var d: Dictionary = cells.get(ck, {})
	var total := 0
	for id in d.keys():
		total += (d[id] as Array).size()
	if total <= 0:
		cells.erase(ck)
		return
	var root := Node3D.new()
	root.name = "VegCell_%d_%d" % [ck.x, ck.y]
	add_child(root)
	for id in d.keys():
		var list: Array = d[id]
		if list.is_empty():
			continue
		var mesh := _mesh_for(String(id))
		if mesh == null:
			continue
		if catalog[id].has("_distant"):
			SceneryGenerator.tree_batch(root,id,catalog[id],list,FAR_LOD_END)
			continue
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.mesh = mesh
		mm.instance_count = list.size()
		for i in list.size():
			mm.set_instance_transform(i, list[i])
		var mmi := MultiMeshInstance3D.new()
		mmi.name = "MM_" + String(id)
		mmi.multimesh = mm
		mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if _shadow_for(String(id)) else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var far_mesh := _far_mesh_for(String(id))
		var has_far := far_mesh != null
		if has_far:
			var mmf := MultiMesh.new()
			mmf.transform_format = MultiMesh.TRANSFORM_3D
			mmf.mesh = far_mesh
			mmf.instance_count = list.size()
			for i in list.size():
				mmf.set_instance_transform(i, list[i])
			var mmi_far := MultiMeshInstance3D.new()
			mmi_far.name = "MM_%s_LOD1" % String(id)
			mmi_far.multimesh = mmf
			mmi_far.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			mmi_far.visibility_range_begin = 218.0
			mmi_far.visibility_range_end = FAR_LOD_END
			mmi_far.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
			root.add_child(mmi_far)
		mmi.visibility_range_end = NEAR_LOD_END if has_far else FAR_LOD_END
		mmi.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
		root.add_child(mmi)
	root.position = Vector3.ZERO
	cell_roots[ck] = root

## 只保留相机附近的格可见：格中心距相机超过 780 m 的整格隐藏。
func update_streaming(cam_pos: Vector3) -> void:
	if cam_pos == Vector3.ZERO:
		return
	shown_cells = 0
	var keep := 780.0
	for ck in cell_roots.keys():
		var root: Node3D = cell_roots[ck]
		if root == null or not is_instance_valid(root):
			continue
		var c := Vector3((ck.x + 0.5) * CELL, 0.0, (ck.y + 0.5) * CELL)
		var vis := Vector2(c.x - cam_pos.x, c.z - cam_pos.z).length() <= keep
		root.visible = vis
		if vis:
			shown_cells += 1

func get_stats() -> Dictionary:
	return {"trees": tree_count, "cells": cells.size(), "shown_cells": shown_cells}
