extends RefCounted

const Kit = preload("res://plugins/millennium_buildings/mill_kit.gd")
const B = preload("res://plugins/millennium_buildings/mill_buildings.gd")
const Settings = preload("res://plugins/millennium_buildings/variants.gd")

static func materials_for(spec: Dictionary) -> Dictionary:
	return Kit.new().make_materials(spec)

static func make(spec: Dictionary, variant: int, mats: Dictionary) -> ArrayMesh:
	var k = Kit.new()
	k.begin(mats, Settings.SEED + String(spec.id).hash() + variant * 97)
	var b = B.new(k)
	b.build(String(spec.id))
	return k.commit(mats)
