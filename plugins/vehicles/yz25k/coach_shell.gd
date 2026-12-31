extends RefCounted
# Exterior is a single UV sheet per flank. Sweep the actual aperture contours:
# no geometry is emitted for a change of paint, nor any walls between bays.
const LINING := "d9d2c3"
const SEAL := "26262a"
const GLASS := "7cabbb5e"
const HALF := 12.75
const X := 1.555
const INNER := 1.465
static var skins := {}

# One atlas per paint scheme. The last two metres hold leaf and end-return paint.
static func texture(bj: bool) -> Texture2D:
	if skins.has(bj): return skins[bj]
	var svg := '<svg xmlns="http://www.w3.org/2000/svg" width="4096" height="640" viewBox="0 0 28 4.375"><rect width="28" height="4.375" fill="#%s"/>'%("f4e9cb" if bj else "ebebe8")
	if bj:
		svg += '<path fill="#ba502b" d="M0 0H28V1.048H0Z M0 1.91H28V2.96H0Z  M0 3.075H28V3.225H0Z M26 0H27V1.048H26Z"/>'
		svg += '<path fill="#f6f4eb" d="M0 .87H25.5V.961H0Z"/>'
		svg += '<path fill="#b54926" d="M27 0H28V4.375H27Z"/>'
	else:
		# CD: continuous thin lower rule above the blue well, stepping
		# down at the two landings. Keep the number field light.
		svg += '<path fill="#254469" d="M0 0H25.5V1.05H0Z M0 1.64H4.94L5.13 1.92H20.37L20.56 1.64H25.5V3.03H0Z"/>'
		svg += '<path fill="#b32629" d="M0 1.05H25.5V1.105H0Z M0 3.03H25.5V3.19H0Z"/>'
		svg += '<path fill="#88999d" d="M0 2.16H25.5V2.88H0Z"/>'
		svg += '<path fill="#70847f" d="M27 0H28V4.375H27Z"/>'
		svg += '<path fill="#b0b6af" d="M26 0H27V4.375H26Z"/>'
	var image := Image.new()
	var error: int = image.load_svg_from_string(svg+"</svg>")
	assert(error==OK)
	image.generate_mipmaps()
	skins[bj] = ImageTexture.create_from_image(image)
	return skins[bj]

var outer: SurfaceTool
var inside: SurfaceTool
var seal: SurfaceTool
var reveal: SurfaceTool
var glass: SurfaceTool
var side: int
var front: float
var back: float
var leaf_center := 0.
var leaf: bool
var slots: Array[Dictionary] = []
var heights: Array[float] = []
var cuts := {}

func _init(car, flank: int,door := false) -> void:
	side = flank
	leaf = door
	front = 1.559 if leaf else X
	back = 1.485 if leaf else INNER
	outer = car.surface("ffffff","skin")
	inside = car.surface(LINING,"liner")
	seal = car.surface(SEAL,"seal")
	reveal = seal if leaf else car.window_reveal()
	glass = car.surface(GLASS,"pane")

func _uv(p: Vector3) -> Vector2:
	return Vector2(26.5+p.z-leaf_center if leaf else p.z+HALF,p.y)/Vector2(28.,4.375)

# Unroll the lower return about its horizontal crease, not onto XY.
static func metric(p: Vector3) -> Vector2:
	var y := p.y
	if y<.51:
		y = .51-Vector2(1.555-absf(p.x),.51-y).length()
	return Vector2(p.z+16.,y+.25)/Vector2(32.,5.)

func _tri(st: SurfaceTool,a: Vector3,b: Vector3,c: Vector3,n: Vector3) -> void:
	var cross := (c-a).cross(b-a)
	if cross.length_squared()<1e-16: return
	for p in ([a,b,c] if cross.dot(n)>0. else [a,c,b]):
		st.set_normal(n)
		if st==outer:
			st.set_uv(_uv(p))
			st.set_uv2(metric(p))
		st.add_vertex(p)

func _point(v: Vector2,x: float) -> Vector3:
	return Vector3(side*x,v.y,v.x)

func _return(a: Vector2,b: Vector2,n: Vector3) -> void:
	var p := _point(a,front)
	var q := _point(b,front)
	var r := _point(a,back)
	var s := _point(b,back)
	_tri(inside,p,q,r,n)
	_tri(inside,q,r,s,n)

func _row(y: float) -> float:
	var k := roundi(y*100000.)
	if not cuts.has(k):
		heights.append(k/100000.)
		cuts[k]=[]
	return k/100000.

func opening(center: Vector2,size: Vector2,radius: float,level: int) -> void:
	var half := size*.5
	var ring := PackedVector2Array()
	var lip := PackedVector2Array()
	var steps: int = [8,4,2][level]
	var arc := PackedVector2Array()
	for j in steps+1:
		var angle := PI*.5*j/steps
		arc.append(Vector2(roundf(radius*(1.-cos(angle))*100000.)/100000.,radius*sin(angle)))
	for corner in 4:
		var sign2 := Vector2(1 if corner in [0,3] else -1,1 if corner<2 else -1)
		var pivot := center+sign2*(half-Vector2.ONE*radius)
		for k in steps+1:
			var v := Vector2.from_angle(PI*.5*(corner+float(k)/steps))
			var p := pivot+v*radius
			p.y = _row(p.y)
			ring.append(p)
			lip.append(pivot+v*(radius-.024))
	var lo := _row(center.y-half.y)
	var hi := _row(center.y+half.y)
	for y in [lo,hi]:
		cuts[roundi(y*100000.)].append_array([center.x-half.x+radius,center.x+half.x-radius])
	slots.append({"lo":lo,"hi":hi,"x":center.x,"half":half.x,"r":radius,"arc":arc})
	for j in ring.size():
		var k := (j+1)%ring.size()
		var v: Vector2 = (lip[k]-lip[j]).normalized()
		var n := Vector3(0,v.x,-v.y)
		for f in [-1,1]:
			var depth: float = front if f==1 else back
			var a := _point(ring[j],depth)
			var b := _point(ring[k],depth)
			var c := _point(lip[j],depth+.004*f)
			var e := _point(lip[k],depth+.004*f)
			var face: Vector3 = Vector3.RIGHT*side*f
			_tri(seal,a,b,c,face)
			_tri(seal,c,b,e,face)
			var x: float = (front+back)*.5+f*.003
			_tri(glass,_point(center,x),_point(lip[j],x),_point(lip[k],x),face)
		var a := _point(lip[j],front+.004)
		var b := _point(lip[k],front+.004)
		var c := _point(lip[j],back-.004)
		var e := _point(lip[k],back-.004)
		_tri(reveal,a,b,c,n)
		_tri(reveal,c,b,e,n)

func notch(x: float,width: float,bottom: float,top: float) -> void:
	for y in [_row(bottom),_row(top)]:
		cuts[roundi(y*100000.)].append_array([x-width*.5,x+width*.5])
	slots.append({"lo":_row(bottom),"hi":_row(top),"x":x,"half":width*.5,"r":0.})
	for e in [-1,1]:
		var z: float = x+e*width*.5
		_return(Vector2(z,bottom),Vector2(z,top),Vector3.FORWARD*e)
	_return(Vector2(x-width*.5,top),Vector2(x+width*.5,top),Vector3.DOWN)

func _extent(hole: Dictionary,y: float) -> float:
	var r: float = hole.r
	# Intersect the actual polygon, not an ideal circle: an adjacent door
	# header can insert a scanline through a coarsely tessellated corner.
	var h: float = minf(y-hole.lo,hole.hi-y)
	if h>=r or r==0.: return hole.half
	var arc: PackedVector2Array = hole.arc
	for i in range(1,arc.size()):
		var a := arc[i-1]
		var b := arc[i]
		if h<=b.x:
			return hole.half-r+lerpf(a.y,b.y,inverse_lerp(a.x,b.x,h))
	return hole.half


func _edge(a: float,b: float,y: float) -> PackedVector2Array:
	var result := PackedVector2Array([Vector2(a,y)])
	for x in cuts[roundi(y*100000.)]:
		if x>a+.00001 and x<b-.00001: result.append(Vector2(x,y))
	result.append(Vector2(b,y))
	return result

func _span(lo: float,hi: float,a: float,b: float,c: float,e: float) -> void:
	var bottom := _edge(a,b,lo)
	var top := _edge(c,e,hi)
	for f in [1,-1]:
		var x := front if f==1 else back
		var st: SurfaceTool = outer if f==1 else inside
		var n: Vector3 = Vector3.RIGHT*side*f
		for j in bottom.size()-1:
			_tri(st,_point(bottom[j],x),_point(bottom[j+1],x),_point(top[0],x),n)
		for j in top.size()-1:
			_tri(st,_point(top[j],x),_point(top[j+1],x),_point(bottom[-1],x),n)

func build(left: float,right: float,bottom: float,top: float) -> void:
	leaf_center = (left+right)*.5
	_row(bottom)
	if not leaf and not slots.any(func(h): return h.lo<=bottom+.0001 and absf(h.x)<10.):
		cuts[roundi(bottom*100000.)].append_array([-7.881,7.881])
	_row(top)
	for row in cuts.values(): row.sort()
	heights.sort()
	slots.sort_custom(func(a,b):return a.x<b.x)
	for j in heights.size()-1:
		var lo := heights[j]
		var hi := heights[j+1]
		var a := left
		var c := left
		for slot in slots:
			if slot.lo>=hi or slot.hi<=lo: continue
			var dx := _extent(slot,lo)
			var dy := _extent(slot,hi)
			_span(lo,hi,a,slot.x-dx,c,slot.x-dy)
			a=slot.x+dx
			c=slot.x+dy
		_span(lo,hi,a,right,c,right)
		_return(Vector2(left,lo),Vector2(left,hi),Vector3.FORWARD)
		_return(Vector2(right,lo),Vector2(right,hi),Vector3.BACK)
	_return(Vector2(left,top),Vector2(right,top),Vector3.UP)
	var start := left
	for slot in slots:
		if slot.lo>bottom+.0001: continue
		_return(Vector2(start,bottom),Vector2(slot.x-slot.half,bottom),Vector3.DOWN)
		start=slot.x+slot.half
	_return(Vector2(start,bottom),Vector2(right,bottom),Vector3.DOWN)
