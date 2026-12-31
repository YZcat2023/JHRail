extends "res://plugins/vehicles/yz25k/coach.gd"

func _init() -> void:
	super(Series.G)

# Plug-door G: ribbed pan, twin longitudinal sills and a compact tank pair.
# No K-type cluster of equipment boxes. Keep the pipe between both end hoses.
func underframe(level: int) -> void:
	var ribs: int = [45,27,15][level]
	var pitch := 2.79 / float(ribs-1)
	for j in ribs:
		box(STEEL,-1.395+j*pitch,1.051,0,.026 if level==0 else .04,.032,14.02)
	for side: int in [-1,1]:
		box(FRAME,side*.336,.973,0,.114,.176,14.05)
		if level<2:
			box(LINK,side*.336,.888,0,.154,.023,14.08)
		for end: int in [-1,1]:
			box(STEEL,side*.336,1.068,end*9.891,.102,.058,5.752)
		box(FRAME,0,1.004,side*6.967,2.875,.125,.102)
	if level<2:
		for k in range(-5,6):
			for side: int in [-1,1]:
				box(STEEL,side*.897,1.035,k*1.185,.998,.025,.029)
	# Stow the pipe in the floor over the moving bogies.
	rod(LINK,Vector3(-.47,1.132,-12.57),Vector3(.47,1.132,12.57),.026,8)
	for end: int in [-1,1]:
		var cock := Vector3(end*.47,.938,end*12.57)
		rod(LINK,cock,cock+Vector3.UP*.194,.026,8)
		rod(LINK,cock,cock+Vector3.BACK*end*.18,.026,8)
	# A single offset box and two short parallel cylinders over a common saddle.
	box(FRAME,.907,.855,4.41,.635,.366,.94)
	box(STEEL,0,.944,-.32,1.46,.124,1.025)
	for side: int in [-1,1]:
		var base := Vector3(side*.354,.719,-.32)
		var axis := Vector3.BACK*.479
		var seg: int = [20,12,8][level]
		rod(IRON,base-axis,base+axis,.186,seg)
		if level<2:
			for end: int in [-1,1]:
				var collar := base+axis*end*.7
				rod(STEEL,collar-Vector3.BACK*.021,collar+Vector3.BACK*.021,.195,seg)
				rod(FRAME,base+axis*end,base+axis*end*1.084,.148,seg)
			box(LINK,.907,.931,4.41+side*.36,.662,.27,.047)
	if level==0:
		box(LINK,.907,.67,4.41,.571,.019,.84)
		box(FRAME,1.014,.92,-.26,.275,.235,.55)
		rod(LINK,Vector3(.354,.719,.18),Vector3(.354,.719,.303),.021,8)
		rod(LINK,Vector3(.354,.719,.303),Vector3(.354,.946,.303),.021,8)
