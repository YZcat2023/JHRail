extends RefCounted
## Editor records are plain JSON. Reconstruct connected components from coupler spacing.
const GAP:=Consist.VEHICLE_GAP_M
const LIMIT:=.12
const MAGNET:=9.0
const STORE:="user://editor/vehicle_sets.json"
static var lengths:Dictionary={}

## 记录里的 id 可能带大小写或空格（旧线路存档），统一归一化后再查车长，
## 否则会返回 0 让点击命中、选组和删除全部失效。
static func normalized_id(rec:Dictionary)->String:
    return str(rec.get("id","")).strip_edges().to_lower()

static func size_of(rec:Dictionary)->float:
    var key:=normalized_id(rec)
    if key=="":return 0.
    if not lengths.has(key):
        var spec:=VehicleRegistry.build(key)
        if spec==null or spec.used_fallback:return 0.
        if str(spec.id).strip_edges().to_lower()!=key:return 0.
        lengths[key]=spec.length_m
    return float(lengths[key])

## 返回包含第 picked 辆车的整组索引（前端到列尾）。
static func group_indices(rail:TrackPath,cars:Array,picked:int)->Array:
    if picked<0 or picked>=cars.size():return []
    for group in groups(rail,cars):
        var out:=[]
        for row in group:
            out.append(int(row.i))
        if out.has(picked):
            out.sort()
            return out
    return [picked]

## 把整组车沿轨道平移到 at（组中点落点），保留组内顺序与车钩间距。
static func move_set(rail:TrackPath,cars:Array,indices:Array,at:float)->Dictionary:
    if indices.is_empty():return {"error":"先点击要移动的车"}
    var rows:=[]
    for i in indices:
        var span:=size_of(cars[i])
        if span<=0:return {"error":"车辆未安装："+str(cars[i].get("id",""))}
        rows.append({"i":i,"s":station(rail,cars[i]),"length":span})
    var center:=group_center(rail,cars,indices)
    var shift:=delta(rail,at,center)
    var moved:={}
    for row in rows:
        var target:=float(row.s)+shift
        if not rail.curve.closed and (target<0. or target>rail.length):
            return {"error":"超出轨道端点"}
        var s:=rail.at_distance(target)
        for j in cars.size():
            if indices.has(j):continue
            var other:=size_of(cars[j])
            if other<=0:continue
            if absf(delta(rail,s,station(rail,cars[j])))<float(row.length)*.5+other*.5+GAP-.02:
                return {"error":"目标位置已被占用"}
        moved[int(row.i)]=s
    var result:=cars.duplicate(true)
    for i in moved.keys():
        var s:float=float(moved[i])
        var c:=rail.sample_transform(s).origin
        result[i]["rail_s"]=s
        result[i]["x"]=c.x
        result[i]["z"]=c.z
    return {"cars":result}

## 找到轨道里程 at 处最近的车（删除用），返回 [下标, 中心距]。
static func nearest(rail:TrackPath,cars:Array,at:float)->Array:
    var best:=-1
    var best_d:=INF
    for i in cars.size():
        var d:=absf(delta(rail,at,station(rail,cars[i])))
        if d<best_d:
            best_d=d
            best=i
    return [best,best_d]

## 闭环从最大空隙处展开，避免跨零点时中心跳到线路对面。
static func group_center(rail:TrackPath,cars:Array,indices:Array)->float:
    var positions:Array[float]=[]
    for index in indices:
        positions.append(station(rail,cars[index]))
    positions.sort()
    var center:float=(positions[0]+positions[-1])*.5
    if rail.curve.closed:
        var gap:float=rail.length+positions[0]-positions[-1]
        for i in range(1,positions.size()):
            var distance:=positions[i]-positions[i-1]
            if distance>gap:
                gap=distance
                center=rail.at_distance(positions[i]+(rail.length-gap)*.5)
    return center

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
        if normalized_id(rec)=="yz22":
            var settings:=preload("res://assets/yz22_rebuilt/settings.gd")
            var opts:Dictionary=rec.get("coach_options",settings.saved()).duplicate(true)
            opts.serial=randi_range(300000,499999)
            opts.paint=randi_range(0,settings.PAINTS.size()-1)
            rec.coach_options=opts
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
