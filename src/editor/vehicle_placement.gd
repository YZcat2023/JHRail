extends RefCounted
## Editor records are plain JSON. Reconstruct connected components from coupler spacing.
const Info=preload("res://src/train/body_info.gd")
const GAP:=Consist.VEHICLE_GAP_M
const LIMIT:=.12
const MAGNET:=9.0
const STORE:="user://editor/vehicle_sets.json"
static var lengths:Dictionary={}
static var integral:Dictionary={}
static var nose_reaches:Dictionary={}

static func nose_join(a:Dictionary,b:Dictionary)->bool:
    return bool(a.get("reverse",false)) and not bool(b.get("reverse",false)) and nose_reaches.has(normalized_id(a)) and nose_reaches.has(normalized_id(b))

static func spacing(a:Dictionary,b:Dictionary)->float:
    if nose_join(a,b):return float(nose_reaches[normalized_id(a)])+float(nose_reaches[normalized_id(b)])
    return 0. if integral.get(normalized_id(a),false) and integral.get(normalized_id(b),false) else GAP

static var can_couple:Dictionary={}
static var numbered:Dictionary={}

## 记录里的 id 可能带大小写或空格（旧线路存档），统一归一化后再查车长，
## 否则会返回 0 让点击命中、选组和删除全部失效。
static func on_rail(rail:TrackPath,rec:Dictionary)->bool:
    return rail != null and rec.get("rail_edge","")==rail.get_meta("rail_edge","")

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
        if spec.raw.has("nose_reach_m"):nose_reaches[key]=spec.raw.nose_reach_m
        integral[key]=spec.raw.get("integral_coupling",false)
        numbered[key]=Info.rules(spec).get("order",false)
        can_couple[key]=spec.kind=="trailer" and (spec.raw.get("scene_trailer",false) or spec.raw.get("body_info",{}).get("legacy_coach",false))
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
    # Only the two outer couplers can snap. Use actual lengths for mixed consists.
    var left_car:Dictionary={}
    var right_car:Dictionary={}
    var left:=INF
    var right:=-INF
    for row in rows:
        var offset:=delta(rail,row.s,center)
        if offset-float(row.length)*.5<left:left_car=cars[row.i]
        if offset+float(row.length)*.5>right:right_car=cars[row.i]
        left=minf(left,offset-float(row.length)*.5)
        right=maxf(right,offset+float(row.length)*.5)
    var occupied:Array[Vector3]=[]
    var corrections:Array[float]=[]
    for j in cars.size():
        if indices.has(j) or not on_rail(rail,cars[j]):continue
        var half:=size_of(cars[j])*.5
        if half<=0:continue
        var other:=station(rail,cars[j])
        var d:=delta(rail,other,at)
        var pitch:=spacing(cars[j],right_car) if d>=0 else spacing(left_car,cars[j])
        occupied.append(Vector3(other,half,pitch))
        var correction:=d-half-pitch-right if d>=0 else d+half+pitch-left
        if absf(correction)<=MAGNET:corrections.append(correction)
    corrections.sort_custom(func(a,b):return absf(a)<absf(b))
    # Try the nearest valid snap before testing the unsnapped pointer position.
    corrections.append(0.)
    var moved:={}
    var joined:=false
    var reason:="目标位置已被占用"
    for k in corrections.size():
        var middle:=center+shift+corrections[k]
        if not rail.curve.closed and (middle+left<-.001 or middle+right>rail.length+.001):
            reason="超出轨道端点"
            continue
        var clear:=true
        for obstacle in occupied:
            var d:=delta(rail,obstacle.x,middle)
            if d+obstacle.y+obstacle.z>left+.015 and d-obstacle.y-obstacle.z<right-.015:
                clear=false
                break
        if not clear:continue
        for row in rows:
            moved[int(row.i)]=rail.at_distance(float(row.s)+shift+corrections[k])
        joined=k<corrections.size()-1
        break
    if moved.is_empty():return {"error":reason}
    var result:=cars.duplicate(true)
    for i in moved.keys():
        var s:float=float(moved[i])
        var c:=rail.sample_transform(s).origin
        result[i]["rail_s"]=s
        result[i]["x"]=c.x
        result[i]["z"]=c.z
    reconcile(rail,result,indices)
    return {"cars":result,"joined":joined}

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
    if rail==null:return []
    var rows:=[]
    for i in cars.size():
        if not on_rail(rail,cars[i]):continue
        rows.append({"i":i,"s":station(rail,cars[i]),"length":size_of(cars[i])})
    rows.sort_custom(func(a,b):return a.s>b.s)
    var out:=[]
    for row in rows:
        var connected:=false
        if not out.is_empty():
            var last:Dictionary=out.back().back()
            connected=absf(last.s-row.s-(last.length+row.length)*.5-spacing(cars[last.i],cars[row.i]))<LIMIT
        if not connected:out.append([])
        out.back().append(row)
    if rail.curve.closed and out.size()>1:
        var front:Dictionary=out.front().front()
        var rear:Dictionary=out.back().back()
        if absf(rail.length+rear.s-front.s-(front.length+rear.length)*.5-spacing(cars[rear.i],cars[front.i]))<LIMIT:
            var wrap:Array=out.pop_back()
            wrap.append_array(out[0])
            out[0]=wrap
    return out

## 反向是整列开关：每辆车原地掉头 180°，里程和车钩间隙不变。
## 全部掉头后从车外看就是整列转向（相当于把每辆车放上转盘各转一圈）。
static func reverse(cars:Array,indices:Array)->int:
    var count:=0
    for index in indices:
        var i:=int(index)
        if i<0 or i>=cars.size():continue
        var rec:Dictionary=cars[i]
        rec.reverse=not bool(rec.get("reverse",false))
        count+=1
    return count

## 按索引一并移除，倒序删除，剩下的车原索引关系不变。
static func erase(cars:Array,indices:Array)->int:
    var sorted:=indices.duplicate()
    sorted.sort()
    var count:=0
    for k in range(sorted.size()-1,-1,-1):
        var i:=int(sorted[k])
        if i<0 or i>=cars.size():continue
        cars.remove_at(i)
        count+=1
    return count

static func pack(cars:Array,group:Array)->Array:
    var saved:=[]
    for row in group:
        var rec:Dictionary=cars[row.i].duplicate(true)
        for key in ["rail_s","rail_edge","x","z"]:rec.erase(key)
        saved.append(rec)
    return saved

static func place(rail:TrackPath,cars:Array,request:Array,at:float)->Dictionary:
    if request.is_empty():return {"error":"请先选择车辆"}
    var length:=0.
    var offsets:=[]
    for rec in request:
        var span:=size_of(rec)
        if span<=0:return {"error":"车辆未安装："+str(rec.id)}
        if not offsets.is_empty(): length+=spacing(request[offsets.size()-1],rec)
        offsets.append(length+span*.5)
        length+=span
    var targets:=[]
    var occupied:=[]
    for rec in cars:
        if not on_rail(rail,rec):continue
        var s:=station(rail,rec)
        var half:=size_of(rec)*.5
        var d:=delta(rail,at,s)
        var pitch:=spacing(request[-1],rec) if d>=0 else spacing(rec,request[0])
        occupied.append(Vector3(s,half,pitch))
        if absf(d)<half*.6:return {"error":"已选择此车组，点击车端外侧可加挂"}
        var diff:=absf(d)-half
        if diff>=-2. and diff<=length*.5+MAGNET:
            targets.append([absf(diff),s+signf(d)*(half+pitch+length*.5)])
    targets.sort_custom(func(a,b):return a[0]<b[0])
    var middle:=at if targets.is_empty() else float(targets[0][1])
    if length+GAP>rail.length or (not rail.curve.closed and (middle-length*.5<0 or middle+length*.5>rail.length)):
        return {"error":"超出轨道端点"}
    for existing in occupied:
        if absf(delta(rail,middle,existing.x))<length*.5+existing.y+existing.z-.015:
            return {"error":"车位不足，已取消放置"}
    var result:=[]
    var used:=numbers(cars)
    for row in request:
        if row.get("body",{}).get("mode")=="fixed":used[row.body.number]=true
    for i in request.size():
        var rec:Dictionary=request[i].duplicate(true)
        var profile:=Info.rules(VehicleRegistry.build(normalized_id(rec)))
        if profile.get("legacy_coach",false):
            var settings:=preload("res://assets/yz22_rebuilt/settings.gd")
            var opts:Dictionary=rec.get("coach_options",settings.saved()).duplicate(true)
            if not rec.has("body"): opts.paint=settings.RANDOM_PAINTS.pick_random()
            rec.coach_options=opts
        Info.ensure(rec,profile,used,true)
        var reason:=Info.check_number(rec.body.number,profile)
        if reason!="":return {"error":reason}
        var s:=rail.at_distance(middle+length*.5-float(offsets[i]))
        var center:=rail.sample_transform(s).origin
        rec.merge({"rail_s":s,"x":center.x,"z":center.z},true)
        rec.erase("rail_edge")
        if rail.has_meta("rail_edge"):rec.rail_edge=rail.get_meta("rail_edge")
        result.append(rec)
    # Existing stock owns the formation on either end of a snap.
    var merged:=cars.duplicate(true)
    merged.append_array(result)
    reconcile(rail,merged,range(cars.size(),merged.size()))
    return {"cars":result,"joined":not targets.is_empty()}

static func numbers(cars:Array, except_index:=-1)->Dictionary:
    var used:={}
    for i in cars.size():
        if i==except_index:continue
        var car:Dictionary=cars[i]
        if car.get("body",{}).has("number"):used[car.body.number]=true
        elif car.has("coach_options"):used[str(int(car.coach_options.serial))]=true
    return used

static func reconcile(rail:TrackPath,cars:Array,incoming:Array=[])->void:
    var used:=numbers(cars)
    for car in cars:
        if not car.get("body",{}).has("number") and size_of(car)>0:
            Info.ensure(car,Info.rules(VehicleRegistry.build(normalized_id(car))),used)
    for group in groups(rail,cars):
        var members:=[]
        var owner:Dictionary=group[0]
        for row in group:
            members.append(row.i)
            if incoming.has(owner.i) and not incoming.has(row.i):owner=row
        var lead:Dictionary=cars[owner.i]
        Info.propagate(cars,members,lead.get("formation",lead.get("coach_options",{})))
        # groups() is in coupler order, including runs spanning a closed line's seam.
        var position:=0
        for index in members:
            var rec:Dictionary=cars[index]
            if numbered.get(normalized_id(rec),false):
                Info.assign_order(rec,position)
                position+=1

static func couplable(row:Dictionary)->bool:
    var key:=normalized_id(row)
    if not lengths.has(key):size_of(row)
    return can_couple.get(key,false)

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
