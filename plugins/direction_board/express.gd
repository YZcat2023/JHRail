extends RefCounted
## 300 : 200 : 300，中文站名、拼音、中央徽标和车次都使用独立轮廓。
static var art: Dictionary = {}
const STATIONS = preload("board.gd").STATIONS

static func roman(station: String) -> String:
	var lines := PackedStringArray()
	for part in station.split(";"):
		lines.append(STATIONS.get(part.strip_edges(),""))
	return ";".join(lines)

static func fields(b: Dictionary) -> Array:
	var service := str(b.train)
	if b.relay: service += "/" + str(b.next)
	return [b.origin,b.dest,b.get("origin_en",roman(b.origin)),
		b.get("dest_en",roman(b.dest)),b.left,b.right,service]

static func validate(b: Dictionary) -> String:
	if art.is_empty():
		art = JSON.parse_string(FileAccess.get_file_as_string("res://plugins/direction_board/express.json"))
	if b.origin == b.dest: return "两站不能相同"
	if b.relay and str(b.next).strip_edges().is_empty(): return "请填写套跑车次"
	var values := fields(b)
	for i in values.size():
		var value := str(values[i]).to_upper()
		if i in [0,1,6] and value.strip_edges().is_empty(): return "请填写始发站、终到站和车次"
		if value.length()>64 or value.count(";") > (2 if i<4 else 0):
			return "站名最多三行，分号仅用于分站"
		for line in value.split(";"):
			if i<2 and line.strip_edges().is_empty(): return "站名不能留空"
			for ch in line:
				if ch!=" " and not art.glyphs.has(ch): return "水牌缺少矢量字形：" + ch
	return ""

static func label(value: String, x: float, y: float, width: float, height: float, gap: float, ink: String) -> String:
	var lines := value.to_upper().split(";")
	var result := ""
	var h := height / lines.size()
	for i in lines.size():
		var line := lines[i].strip_edges()
		if line.is_empty(): continue
		var path := ""
		var cursor := 0.
		var spacing: float = (26. if height>60 and line.length()==2 else gap)*art.em/height
		for ch in line:
			if ch==" ":
				cursor += .35*art.em
			else:
				var g: Array = art.glyphs[ch]
				path += '<path transform="translate(%s 0)" d="%s"/>' % [cursor,g[1]]
				cursor += g[0]
			cursor += spacing
		var sx := minf(height/art.em,width/(cursor-spacing))
		var cy := y + (i-.5*(lines.size()-1)+.38)*h
		result += '<g fill="%s" transform="translate(%s %s) scale(%s %s) translate(%s 0)">%s</g>' % [ink,x,cy,sx,-h/art.em,(spacing-cursor)/2,path]
	return result

static func svg(board: Dictionary) -> String:
	if not validate(board).is_empty(): return ""
	var v := fields(board)
	var code := '<svg xmlns="http://www.w3.org/2000/svg" width="800" height="150" viewBox="0 0 800 150">'
	code += '<path fill="#ffffff" d="M0 0H800V150H0Z"/><path fill="#0039a6" d="M0 105H300V150H0ZM500 105H800V150H500Z"/>'
	code += '<g transform="translate(344 2) scale(.19755)">%s</g>' % art.logo
	for i in 2:
		code += label(v[i],150+500*i,52,282,72,2,"#141b25")
		code += label(v[i+2],150+500*i,127,282,24,4,"#ffffff")
		code += label(v[i+4],322+156*i,62,38,30,1,"#171b21")
	return code + label(v[6],400,131,186,23,2,"#101924") + "</svg>"
