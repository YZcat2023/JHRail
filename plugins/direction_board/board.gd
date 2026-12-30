extends RefCounted
## Standalone direction-board generator. No vehicle, fonts, network or project singletons.
const INK=preload("paths.gd").LINES
const STATIONS={"北京":"BEIJING","天津":"TIANJIN","沧州":"CANGZHOU","德州":"DEZHOU","济南":"JINAN","徐州":"XUZHOU","蚌埠":"BENGBU","南京":"NANJING","镇江":"ZHENJIANG","常州":"CHANGZHOU","无锡":"WUXI","苏州":"SUZHOU","上海":"SHANGHAI","杭州":"HANGZHOU","合肥":"HEFEI","青岛":"QINGDAO","武汉":"WUHAN","南昌":"NANCHANG","广州":"GUANGZHOU"}
const FIELDS={"origin":"始发站","dest":"终到站","left":"左标记","right":"右标记","service":"车次","origin_en":"始发站英文","dest_en":"终到站英文"}
const DEFAULTS={"origin":"北京","dest":"上海","train":"K22","relay":false,"next":"K21","left":"京局","right":"京段","background":"#16483e","foreground":"#fff6dc","ink":"#192625","paper":"#fff9e5","layout":{}}
const PRESETS=[["#16483e","#fff6dc","#192625","#fff9e5"],["#8f2427","#fff8e6","#261715","#f9efda"],["#213f6b","#ffffff","#0e2841","#fafbfa"]]
const SLOTS={"origin":[280,53,294,66,19],"dest":[920,53,294,66,19],"left":[65,52,84,32,2],"right":[1135,52,84,32,2],"service":[600,38,239,32,3],"origin_en":[280,123,353,24,5],"dest_en":[920,123,353,24,5]}
static func normalize(raw:Dictionary)->Dictionary:
    var d:=DEFAULTS.duplicate(true)
    d.merge(raw,true)
    d.origin_en=str(d.get("origin_en",STATIONS.get(d.origin,""))).to_upper()
    d.dest_en=str(d.get("dest_en",STATIONS.get(d.dest,""))).to_upper()
    d.service=str(d.train).to_upper()+("/"+str(d.next).to_upper() if d.relay else "")
    return d

static func validate(raw:Dictionary)->String:
    var d:=normalize(raw)
    for k in ["origin","dest","train"]:
        if str(d[k]).strip_edges()=="":return "请填写两站及车次"
    if d.origin==d.dest:return "两站不能相同"
    if d.relay and str(d.next).is_empty():return "请填写套跑车次"
    for k in FIELDS:
        if str(d[k]).length()>28:return FIELDS[k]+"长度超过 28"
        for ch in str(d[k]):
            if ch!=" " and not INK.has(ch):return FIELDS[k]+"缺少 SVG 字形："+ch
    for k in ["background","foreground","ink","paper"]:
        if not Color.html_is_valid(d[k]):return "颜色格式错误"
    return ""

static func lettering(value:String,cx:float,cy:float,width:float,size_px:float,gap:float,color:String)->String:
    if value.is_empty():return ""
    var units:=0.
    for ch in value:units+=10. if ch.unicode_at(0)>127 else 6.3
    var scale:=minf(size_px/10.,width/(units+maxi(0,value.length()-1)*gap*10./size_px))
    var spacing:=gap*scale*10./size_px
    var x:=cx-(units*scale+(value.length()-1)*spacing)*.5
    var result:=""
    for ch in value:
        var wide:=ch.unicode_at(0)>127
        if ch!=" ":
            var path:=""
            for stroke in INK[ch].split("|"):
                var start:=true
                for pt in stroke.split(" "):
                    var px:=x+scale*(int(pt[0])+(.5 if wide else .15))
                    var py:=cy+scale*(int(pt[1])-(4.5 if wide else 5.))
                    path+=("M" if start else "L")+"%.2f %.2f"%[px,py]
                    start=false
            result+='<path d="%s" stroke="%s" stroke-width="%.2f"/>'%[path,color,scale*(.79 if wide else 1.12)]
        x+=(10. if wide else 6.3)*scale+spacing
    return result

static func svg(raw:Dictionary)->String:
    if not validate(raw).is_empty():return ""
    var d:=normalize(raw)
    var out:='<svg xmlns="http://www.w3.org/2000/svg" width="1200" height="150" viewBox="0 0 1200 150">'
    out+='<rect x="1" y="1" width="1198" height="148" rx="8" fill="%s" stroke="%s" stroke-width="2"/>'%[d.paper,d.ink]
    out+='<path fill="%s" d="M6 101H1194V144H6Z"/>'%d.background
    out+='<g fill="none" stroke-linecap="round" stroke-linejoin="round">'
    out+='<path stroke="%s" stroke-width="2" d="M119 22V84M1081 22V84M463 69H737M463 69L478 61M737 69L722 61"/>'%d.ink
    out+='<path stroke="%s" stroke-width="3" d="M573 133H627M589 132V114H611V132M585 113H615M579 122C572 100 627 100 621 122"/>'%d.foreground
    for k in FIELDS:
        var q:Array=SLOTS[k]
        var adjust:Dictionary=d.layout.get(k,{})
        out+=lettering(str(d[k]),q[0]+float(adjust.get("x",0)),q[1]+float(adjust.get("y",0)),q[2],float(adjust.get("size",q[3])),float(adjust.get("gap",q[4])),d.foreground if k.ends_with("_en") else d.ink)
    out+='</g>'
    for x in [14,1186]:
        out+='<circle cx="%d" cy="51" r="4" fill="#aaa798" stroke="#5f6058"/>'%x
    return out+"</svg>"

static func raster(raw:Dictionary,scale:=1.)->Image:
    var code:=svg(raw)
    if code.is_empty():return null
    var img:=Image.new()
    if img.load_svg_from_string(code,scale)!=OK:return null
    return img

static func export_pair(raw:Dictionary,folder:String)->String:
    var reason:=validate(raw)
    if not reason.is_empty():return reason
    var img:=raster(raw,.53)
    if img==null:return "SVG 渲染失败"
    if DirAccess.make_dir_recursive_absolute(folder)!=OK:return "无法创建导出目录"
    var dest:=folder.path_join("方向牌_"+str(Time.get_unix_time_from_system()).replace(".","_"))
    if FileAccess.file_exists(dest+".svg") or FileAccess.file_exists(dest+".png"):return "同名文件已存在"
    var file:=FileAccess.open(dest+".svg",FileAccess.WRITE)
    if not file:return "无法保存 SVG"
    file.store_string(svg(raw))
    file.close()
    if img.save_png(dest+".png")!=OK:return "无法保存 PNG"
    return "已导出 SVG + PNG · "+folder.get_file()
