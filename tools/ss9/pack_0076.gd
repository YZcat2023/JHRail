extends "res://tools/ss9/pack.gd"
## GROUP01 is the original drawgear. Only GROUP02/03 are underframe gear.
## Preserve MAIN: the Lift tracks target its original nested collectors.

func _initialize():
	palette.merge({
		"Reflector":["f4f3e7",.83,.24],
		"Carmine":["bb2135",.21,.255], "Ivory":["e0e3d9",.15,.29],
		"Deck":["982339",.18,.39], "Pilot":["343d4c",.23,.4],
		"Porcelain":["82402b",.08,.19], "Panel":["246271",.14,.42],
		"Copper":["90513b",.61,.32], "Louvre":["bfc5be",.5,.31],
		"Ceramic":["e6e8df",.12,.18], "Screen":["11313f",.08,.14],
		"Blue":["343d4c",.23,.4], "Red":["d32833",.18,.3]
	},true)
	bake("0076","A0DC2EACC900A89950EE0C7E0551CF9C68B33D66E2E7530EC4E5FD489F21AD73")

func finish(key:String) -> StandardMaterial3D:
	var material:=super(key)
	if key=="LitReflector": material.emission_energy_multiplier=1.65
	return material

func fit_vehicle() -> void:
	for part:MeshInstance3D in vehicle.find_children("*","MeshInstance3D",true,false):
		var key:=String(part.name)
		if key=="MAIN":
			part.mesh=meshes.SideShell
			part.remove_meta("distant_mesh")
			part.remove_meta("switch_level")
			continue
		var fixed:=key in ["GROUP02","GROUP03"]
		if not (fixed or key=="Axle" or key.begins_with("bogey_") or key.begins_with("PANTOGRAPH")):
			part.free()
			continue
		part.mesh=auxiliary(part,part.mesh,fixed)
		if part.has_meta("distant_mesh"):
			part.set_meta("distant_mesh",auxiliary(part,part.get_meta("distant_mesh"),fixed))
		if key=="Axle":
			make(part,"Dish",meshes.WheelDish)
	for key in meshes:
		if key in ["SideShell","Knuckle","WheelDish"]: continue
		var part:=make(vehicle,key,meshes[key])
		if key in ["FrontShell","Corners","Roof","RoofPanels"]:
			part.set_meta("rain_hull",true)
	for end in [-1,1]:
		var hook:=make(vehicle,"Knuckle%d"%end,meshes.Knuckle)
		if end<0: hook.rotation.y=PI
		for s in [-1,1]:
			var lamp:=Node3D.new()
			lamp.name=("light_m_" if end<0 else "light_s_")+str(s)
			lamp.position=Vector3(s*(.81 if end<0 else 1.014),1.872,end*10.77)
			if end>0: lamp.rotation.y=PI
			vehicle.add_child(lamp)
			lamp.owner=vehicle
	var top:=Node3D.new()
	top.name="light_l_projector"
	top.position=Vector3(0,3.841,-9.826)
	vehicle.add_child(top)
	top.owner=vehicle
