extends RefCounted
## 300 : 200 : 300，中文站名、拼音、中央徽标和车次都使用独立轮廓。
static var art: Dictionary = {}
const STATIONS = preload("board.gd").STATIONS

const EXTRA = {"北京西":"BEIJINGXI","乌鲁木齐":"WULUMUQI","大连":"DALIAN","成都":"CHENGDU","大庆":"DAQING","东胜西":"DONGSHENGXI","呼和浩特东":"HUHEHAOTEDONG","哈尔滨":"HAERBIN","加格达奇":"JIAGEDAQI","漠河":"MOHE","上海南":"SHANGHAINAN","南京西":"NANJINGXI","广州东":"GUANGZHOUDONG"}
const PAPER := "#fffcf3"
const COLORS = ["#083cae","#cd2430","#1d71bb","#2d7d46"]
const LAYOUTS = ["单程","三站双徽","两组区间","分行合并","三站单徽 · 两站上下排"]
const STACKED := 4
static func roman(station: String) -> String:
	var lines := PackedStringArray()
	for part in station.split(";"):
		lines.append(STATIONS.get(part.strip_edges(),EXTRA.get(part.strip_edges(),"")))
	return ";".join(lines)

static func fields(b: Dictionary) -> Array:
	var service := str(b.train)
	if b.relay: service += "  " + str(b.next)
	return [b.origin,b.dest,b.get("origin_en",roman(b.origin)),
		b.get("dest_en",roman(b.dest)),b.left,b.right,service]

# Service is a constraint on the rendered sign, never a mutation of a shared
# consist record. A saved explicit colour remains available to other vehicles.
const GREEN := 3
const BAND_NAMES := ["蓝色","红色","湖蓝","绿色"]
const SERVICE_LEVELS := ["特快","快速","临时旅客列车","普快","普客","直达特快","通勤列车"]
const SERVICE_TO_BAND := {"特快":0,"快速":1,"临时旅客列车":2,"普快":3,"普客":3,"直达特快":0,"通勤列车":3}
const SERVICE_TO_MARK := {
	"特快":["特","快"], "快速":["快","速"], "临时旅客列车":["临","客"],
	"普快":["普","快"], "普客":["普","客"], "直达特快":["直达","特快"], "通勤列车":["通","勤"]}

static func apply_service_marks(board: Dictionary) -> void:
	if board.get("mark_explicit",false): return
	var level := str(board.get("service_level","")).strip_edges()
	if not SERVICE_TO_MARK.has(level): return
	var pair: Array = SERVICE_TO_MARK[level]
	board.left = pair[0]
	board.right = pair[1]

static func service_board(source: Dictionary, policy: String) -> Dictionary:
	var board := source.duplicate()
	var band := clampi(int(board.get("band",0)),0,COLORS.size()-1)
	var service := str(board.get("service_level","")).strip_edges()
	var explicit := bool(board.get("band_explicit",false)) or band!=0 or board.has("band_color")
	if not explicit and SERVICE_TO_BAND.has(service):
		band = int(SERVICE_TO_BAND[service])
	apply_service_marks(board)
	match policy:
		"green_only":
			band = GREEN
			board.erase("band_color")
		"red_blue":
			if band!=1: band = 0
			if board.has("band_color"):
				var custom := Color.from_string(str(board.band_color),Color.BLACK)
				if custom.r>maxf(custom.g,custom.b): band = 1
				elif custom.b>maxf(custom.r,custom.g): band = 0
				board.erase("band_color")
		"red_default":
			if not explicit: band = 1
		"green_default":
			if not explicit: band = GREEN
	board.band = band
	return board

static func service_level(source: Dictionary) -> String:
	var value := str(source.get("service_level","")).strip_edges()
	if SERVICE_LEVELS.has(value): return value
	var train := str(source.get("train","")).strip_edges().to_upper()
	if train.begins_with("Z"): return "直达特快"
	if train.begins_with("T"): return "特快"
	if train.begins_with("K"): return "快速"
	if train.begins_with("D") or train.begins_with("G"): return "特快"
	return "普客"

static func preset(b: Dictionary) -> String:
	return COLORS[clampi(int(b.get("band",0)),0,COLORS.size()-1)]

static func validate(b: Dictionary) -> String:
	for key in ["band_color","paper_color"]:
		if b.has(key):
			var value := str(b[key])
			if value.length()!=7 or not value.begins_with("#") or not Color.html_is_valid(value):
				return "颜色须为 #RRGGBB"
	if art.is_empty():
		art = JSON.parse_string(FileAccess.get_file_as_string("res://plugins/direction_board/express.json"))
	if b.origin == b.dest: return "两站不能相同"
	if b.relay and str(b.next).strip_edges().is_empty(): return "请填写套跑车次"
	var layout := int(b.get("layout_id",0))
	if layout==STACKED:
		var counts := [b.origin.count(";"),b.dest.count(";")]
		if counts not in [[1,0],[0,1]]: return "三站单徽：点击空行补充第二站"
		var stops := (str(b.origin)+";"+str(b.dest)).split(";")
		if stops[0]==stops[1] or stops[1]==stops[2] or stops[0]==stops[2]:
			return "两站不能相同"
	if layout==1 and b.origin.count(";")!=1: return "三站双徽：始发栏填「上海;大连」，终到栏填「大庆」"
	if layout==2 and (b.origin.count(";")!=1 or b.dest.count(";")!=1): return "两组区间：始发和终到各填两站，用 ; 分隔"
	var values := fields(b)
	for i in values.size():
		var value := str(values[i]).to_upper()
		if i in [0,1] and value.strip_edges().is_empty(): return "请填写始发站、终到站和车次"
		if value.length()>64 or value.count(";") > (2 if i<4 else 0):
			return "站名最多三行，分号仅用于分站"
		for line in value.split(";"):
			if i<2 and line.strip_edges().is_empty(): return "站名不能留空"
			for ch in line:
				if ch!=" " and not art.glyphs.has(ch): return "水牌缺少矢量字形：" + ch
	return ""

static func label(value: String, x: float, y: float, width: float, height: float, gap: float, ink: String, service := false, stretch := 1.) -> String:
	var lines := value.to_upper().split(";")
	var result := ""
	var h := height / lines.size()
	for i in lines.size():
		var line := lines[i].strip_edges()
		if line.is_empty(): continue
		var path := ""
		var cursor := 0.
		var spacing: float = (54. if height>60 and line.length()==2 else gap)*art.em/height
		for ch in line:
			if ch==" ":
				cursor += .35*art.em
			else:
				var g: Array = art.service.get(ch,art.glyphs[ch]) if service else art.glyphs[ch]
				path += '<path transform="translate(%s 0)" d="%s"/>' % [cursor,g[1]]
				cursor += g[0]
			cursor += spacing
		var sx := minf(stretch*height/art.em,width/(cursor-spacing))
		var cy := y + (i-.5*(lines.size()-1)+.38)*h
		result += '<g fill="%s" transform="translate(%s %s) scale(%s %s) translate(%s 0)">%s</g>' % [ink,x,cy,sx,-h/art.em,(spacing-cursor)/2,path]
	return result

static func station(name: String, en: String, x: float, y: float, w: float, h: float, color: String) -> String:
	var out := label(name,x,y+h*.343,w*.94,h*.493,3,"#121114")
	out += '<rect x="%s" y="%s" width="%s" height="%s" fill="%s"/>' % [x-w*.5,y+h*.70,w,h*.30,color]
	return out + label(en,x,y+h*.845,w*.935,h*.169,1.8,"#ffffff")

static func emblem(b: Dictionary, x: float, width: float, service: String, diameter := 0.) -> String:
	var size := diameter if diameter>0. else minf(width*.65,119. if service!="" else 128.)
	var tint := Color("f7d73e").lerp(Color("f5a524"),clampf(float(b.get("gold",.55)),0.,1.))
	var paths: String = art.logo.replace("@wheat","#"+tint.to_html(false))
	var out := '<g transform="translate(%s 4) scale(%s)">%s</g>' % [x-size*.5,size/566.93,paths]
	out += label(b.left,x-width*.41,23,width*.17,22,0,"#161315")
	out += label(b.right,x+width*.41,23,width*.17,22,0,"#161315")
	return out + label(service,x,135 if width>150 else 119,width*.94,20,1,"#10131a",true)

static func svg(board: Dictionary) -> String:
	if not validate(board).is_empty(): return ""
	var v := fields(board)
	var layout := int(board.get("layout_id",0))
	var band := "#"+Color.html(board.get("band_color",preset(board))).to_html(false)
	var paper := "#"+Color.html(board.get("paper_color",PAPER)).to_html(false)
	var code := '<svg xmlns="http://www.w3.org/2000/svg" width="800" height="150" viewBox="0 0 800 150">'
	code += '<rect width="800" height="150" fill="%s"/>' % paper
	var services := [str(board.train),str(board.next) if board.relay else ""]
	match layout:
		STACKED:
			for i in 2:
				var count: int = v[i].count(";")+1
				var x := 162+476*i
				for j in count:
					var y := 75*j
					var cn: String = v[i].get_slice(";",j)
					var en: String = v[i+2].get_slice(";",j)
					var top := y+46 if count==2 else 105
					code += label(cn,x,y+23 if count==2 else 52,308,42 if count==2 else 76,4,"#121114",false,1.15)
					code += '<rect x="%s" y="%s" width="324" height="%s" fill="%s"/>'%[x-162,top,27 if count==2 else 43,band]
					code += label(en,x,top+(13 if count==2 else 22),310,22 if count==2 else 30,1.5,"#ffffff")
			code += emblem(board,400,152,"",117.)
			if board.relay:
				for i in 2: code += label(services[i],363+74*i,139,70,15,0,"#10131a",true)
			else: code += label(services[0],400,139,146,15,0,"#10131a",true)
		1:
			for i in 3:
				var name: String = v[0].get_slice(";",i) if i<2 else v[1]
				var en: String = v[2].get_slice(";",i) if i<2 else v[3]
				code += station(name,en,96+304*i,0,188,150,band)
				if i<2: code += emblem(board,248+304*i,116,services[i])
		2:
			for i in 2:
				var x := 166+468*i
				for j in 2:
					code += station(v[j].get_slice(";",i),v[j+2].get_slice(";",i),x-95+190*j,0,140,150,band)
				code += '<rect x="%s" y="48" width="28" height="8" fill="#cb3c49"/>' % (x-14)
				code += label(services[i],x,127,48,14,0,"#10131a",true)
			code += emblem(board,400,136,"")
		_:
			for i in 2:
				var count: int = v[i].count(";")+1 if layout==3 else 1
				for j in count:
					var name: String = v[i].get_slice(";",j) if count>1 else v[i]
					var en: String = v[i+2].get_slice(";",j) if count>1 else v[i+2]
					code += station(name,en,150+500*i,j*150./count,300,150./count,band)
			code += emblem(board,400,200,v[6])
	return code + "</svg>"
