extends RefCounted
## 线路文件以单车为行。formation 是同一编组值的序列化快照，不提供单车覆盖。
# V4 stencil examples, not an allowlist for user-entered affiliations.
const BUREAUS = {
	"京局京段":["唐厂","北京"],"哈局三段":["哈三","哈厂"],"上局浦段":["上沪","浦厂"],
	"广铁广段":["广广","唐厂"],"乌局乌段":["乌乌","乌客"],"武局武段":["武武","唐厂"],
	"昆局昆段":["昆昆","唐厂"],"郑局郑段":["郑郑","唐厂"],"成局成段":["成成","成厂"],"西局西段":["西西","唐厂"]}
const DATES := ["07.11","05.11","06.11","98.11"]

static func inspection(value: Dictionary) -> Dictionary:
	var places: Array = BUREAUS.get(value.bureau,["",""])
	return {"dates":DATES.duplicate(),"places":places.duplicate()}
const DEFAULT = {"bureau":"京局京段","mount":"raised","origin":"北京","service_level":"普客","dest":"上海","train":"K22",
	"left":"普","right":"客","relay":false,"next":"K21","layout_id":0,"band":0,"gold":.55}
const Express = preload("res://plugins/direction_board/express.gd")

static func formation(source: Dictionary) -> Dictionary:
	var value := DEFAULT.duplicate()
	for k in DEFAULT:
		if source.has(k): value[k] = source[k]
	for k in ["mark_explicit","first_order","inspection","technical_proof","origin_en","dest_en","band_color","paper_color","band_explicit"]:
		if source.has(k): value[k] = source[k]
	if value.has("inspection"): value.inspection = value.inspection.duplicate(true)
	value.service_level = Express.service_level(value)
	Express.apply_service_marks(value)
	return value

static func rules(spec: VehicleSpec) -> Dictionary:
	var profile: Dictionary = spec.raw.get("body_info",{}).duplicate()
	if not profile.has("digits"):
		profile.digits = 4 if spec.kind == "powered" else 6
	return profile

static func draw(profile: Dictionary, used: Dictionary = {}) -> String:
	var digits := int(profile.digits)
	var minimum := int(profile.get("min",1))
	var maximum := int(profile.get("max",pow(10,digits)-1))
	if maximum<minimum: return ""
	var start := randi_range(minimum,maximum)
	for offset in range(mini(maximum-minimum+1,used.size()+1)):
		var n := minimum + (start-minimum+offset)%(maximum-minimum+1)
		var code := str(n).pad_zeros(digits)
		if not used.has(code): return code
	return ""

static func check_number(value: String, profile: Dictionary) -> String:
	if value.length()!=int(profile.digits) or not value.is_valid_int() or value.begins_with("+") or value.begins_with("-"):
		return "车号须为 %d 位数字" % int(profile.digits)
	if profile.get("legacy_coach",false) and (int(value)<300000 or int(value)>499999):
		return "该车型车号须在 300000 至 499999 之间"
	return ""

static func ensure(row: Dictionary, profile: Dictionary, used: Dictionary = {}, fresh := false) -> void:
	var body: Dictionary = row.get("body",{}).duplicate()
	var legacy: Dictionary = row.get("coach_options",{})
	if not body.has("number") and legacy.has("serial"):
		body.number = str(int(legacy.serial))
	if not body.has("mode"): body.mode = "random"
	if not body.has("number") or (fresh and body.mode=="random"):
		body.number = draw(profile,used)
	if profile.get("order",false) and not body.has("order"):
		body.order = int(legacy.get("order",1))
	row.body = body
	used[body.number] = true
	if profile.get("legacy_coach",false) and not legacy.is_empty():
		legacy.serial = int(body.number)
		legacy.order = body.order
		if body.has("weathering"): legacy.weathering = body.weathering

# Formation order is independent of the permanent serial and vehicle orientation.
static func assign_order(rec: Dictionary, position: int) -> void:
	var order := int(rec.get("formation",{}).get("first_order",1)) + position
	if rec.has("body"): rec.body.order = order
	if rec.has("coach_options"): rec.coach_options.order = order

static func assign_shared(rec: Dictionary, value: Dictionary) -> void:
	rec.formation = value
	if rec.has("coach_options"):
		for key in ["origin","dest","train","next","relay","bureau","service_level"]:
			rec.coach_options[key] = value[key]

static func fixed_bureau(cars: Array, members: Array) -> String:
	for index in members:
		var key := str(cars[index].get("id","")).strip_edges().to_lower()
		if key.is_empty(): continue
		var spec := VehicleRegistry.build(key)
		if not spec: continue
		var fixed := str(rules(spec).get("fixed_bureau",""))
		if not fixed.is_empty(): return fixed
	return ""

static func propagate(cars: Array, members: Array, shared: Dictionary) -> void:
	var value := formation(shared)
	var fixed := fixed_bureau(cars,members)
	if not fixed.is_empty(): value.bureau = fixed
	for index in members:
		assign_shared(cars[index],value)

static func bind_spec(spec: VehicleSpec, row: Dictionary) -> void:
	for key in ["body","formation","coach_options"]:
		if row.has(key): spec.raw[key] = row[key].duplicate(true)

static func apply_to(node: Node3D, spec: VehicleSpec) -> void:
	if node.has_method("set_body_info"):
		ensure(spec.raw,rules(spec))
		var shared := formation(spec.raw.get("formation",{}))
		var fixed := str(rules(spec).get("fixed_bureau",""))
		if not fixed.is_empty(): shared.bureau = fixed
		node.call("set_body_info",spec.raw.body,shared)

const LAST_BOARD := "user://editor/last_direction_board.json"

static func board_data(value: Dictionary) -> Dictionary:
	var data := formation(value)
	for key in ["bureau","first_order","inspection","technical_proof"]: data.erase(key)
	data.erase("gold")
	return data

static func remember_board(value: Dictionary, path := LAST_BOARD) -> bool:
	var data := board_data(value)
	if DirAccess.make_dir_recursive_absolute(path.get_base_dir())!=OK: return false
	var file := FileAccess.open(path,FileAccess.WRITE)
	if file==null: return false
	file.store_string(JSON.stringify(data))
	file.close()
	return true

static func last_board(path := LAST_BOARD) -> Dictionary:
	if not FileAccess.file_exists(path): return DEFAULT.duplicate()
	var saved = JSON.parse_string(FileAccess.get_file_as_string(path))
	if not saved is Dictionary:
		push_error("水牌设置损坏："+path)
		return {}
	return formation(saved)

static func garage_identity(spec: VehicleSpec, rng: RandomNumberGenerator, path := LAST_BOARD) -> Dictionary:
	var config := last_board(path)
	if config.is_empty(): return {}
	var profile := rules(spec)
	config.gold = rng.randf()
	var width := int(profile.digits)
	var lo := int(profile.get("min",1))
	var hi := int(profile.get("max",pow(10,width)-1))
	return {"formation":config,"body":{"mode":"random","order":rng.randi_range(1,18),
		"number":str(rng.randi_range(lo,hi)).pad_zeros(width)}}
