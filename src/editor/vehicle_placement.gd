extends RefCounted
## Editor records are plain JSON. Reconstruct connected components from coupler spacing.
const GAP:=Consist.VEHICLE_GAP_M
const LIMIT:=.12
const MAGNET:=9.0
const STORE:="user://editor/vehicle_sets.json"
static var lengths:Dictionary={}

static func size_of(rec:Dictionary)->float:
    var key:=str(rec.id)
    if not lengths.has(key):
        var spec:=VehicleRegistry.build(key)
        if spec==null or spec.id!=key or spec.used_fallback:return 0.
        lengths[key]=spec.length_m
    return float(lengths[key])

static func delta(rail:TrackPath,x:float,y:float)->float:
    return wrapf(x-y,-rail.length*.5,rail.length*.5) if rail.curve.closed else x-y

static func station(rail:TrackPath,rec:Dictionary)->float:
    var point:=Vector3(rec.x,TrackPath.BASE_Y,rec.z)
    if rec.has("rail_s"):
        var p:=rail.sample_transform(float(rec.rail_s)).origin
        if Vector2(p.x-point.x,p.z-point.z).length()<.02:return float(rec.rail_s)
    var s:=rail.closest_s(point)
    for i in 3:
        var xf:=rail.sample_transform(s)
        var d:=point-xf.origin
        s=rail.at_distance(s-Vector2(d.x,d.z).dot(Vector2(xf.basis.z.x,xf.basis.z.z)))
    return s

static func groups(rail:TrackPath,cars:Array)->Array:
    var rows:=[]
    for i in cars.size():
        rows.append({"i":i,"s":station(rail,cars[i]),"length":size_of(cars[i])})
    rows.sort_custom(func(a,b):return a.s>b.s)
    var out:=[]
    for row in rows:
        var connected:=false
        if not out.is_empty():
            var last:Dictionary=out.back().back()
            connected=absf(last.s-row.s-(last.length+row.length)*.5-GAP)<LIMIT
        if not connected:out.append([])
        out.back().append(row)
    if rail.curve.closed and out.size()>1:
        var front:Dictionary=out.front().front()
        var rear:Dictionary=out.back().back()
        if absf(rail.length+rear.s-front.s-(front.length+rear.length)*.5-GAP)<LIMIT:
            var wrap:Array=out.pop_back()
            wrap.append_array(out[0])
            out[0]=wrap
    return out

static func pack(cars:Array,group:Array)->Array:
    var saved:=[]
    for row in group:
        var rec:Dictionary=cars[row.i].duplicate(true)
        for key in ["rail_s","x","z"]:rec.erase(key)
        saved.append(rec)
    return saved

static func place(rail:TrackPath,cars:Array,request:Array,at:float)->Dictionary:
    if request.is_empty():return {"error":"请先选择车辆"}
    var length:=-GAP
    var offsets:=[]
    for rec in request:
        var span:=size_of(rec)
        if span<=0:return {"error":"车辆未安装："+str(rec.id)}
        offsets.append(length+GAP+span*.5)
        length+=GAP+span
    var targets:=[]
    var occupied:=[]
    for rec in cars:
        var s:=station(rail,rec)
        var half:=size_of(rec)*.5
        occupied.append(Vector2(s,half))
        var d:=delta(rail,at,s)
        if absf(d)<half*.6:return {"error":"已选择此车组，点击车端外侧可加挂"}
        var diff:=absf(d)-half
        if diff>=-2. and diff<=length*.5+MAGNET:
            targets.append([absf(diff),s+signf(d)*(half+GAP+length*.5)])
    targets.sort_custom(func(a,b):return a[0]<b[0])
    var middle:=at if targets.is_empty() else float(targets[0][1])
    if length+GAP>rail.length or (not rail.curve.closed and (middle-length*.5<0 or middle+length*.5>rail.length)):
        return {"error":"超出轨道端点"}
    for existing in occupied:
        if absf(delta(rail,middle,existing.x))<length*.5+existing.y+GAP-.015:
            return {"error":"车位不足，已取消放置"}
    var result:=[]
    var used:={}
    for car in cars:
        if car.has("coach_options"):used[int(car.coach_options.serial)]=true
    for i in request.size():
        var rec:Dictionary=request[i].duplicate(true)
        var s:=rail.at_distance(middle+length*.5-float(offsets[i]))
        var center:=rail.sample_transform(s).origin
        rec.merge({"rail_s":s,"x":center.x,"z":center.z},true)
        if rec.has("coach_options"):
            var opts:Dictionary=rec.coach_options
            while used.has(int(opts.serial)):opts.serial=randi_range(300000,499999)
            used[int(opts.serial)]=true
        result.append(rec)
    return {"cars":result,"joined":not targets.is_empty()}

static func library()->Dictionary:
    if not FileAccess.file_exists(STORE):return {}
    var data=JSON.parse_string(FileAccess.get_file_as_string(STORE))
    return data if data is Dictionary else {}

static func save_set(title:String,cars:Array)->String:
    if title.strip_edges()=="" or cars.is_empty():return "请先选择车组并填写名称"
    var all:=library()
    if all.has(title):return "已有同名编组，请换个名称"
    all[title]=cars
    if DirAccess.make_dir_recursive_absolute(STORE.get_base_dir())!=OK:return "无法创建编组目录"
    var file:=FileAccess.open(STORE,FileAccess.WRITE)
    if not file:return "无法保存编组"
    file.store_string(JSON.stringify(all))
    file.close()
    return ""
