extends RefCounted
## 线路文件以单车为行。formation 是同一编组值的序列化快照，不提供单车覆盖。
const BUREAUS = ["京局京段","哈局三段","上局浦段","广铁广段","乌局乌段","武局武段","昆局昆段","郑局郑段","成局成段","西局西段"]
const DEFAULT = {"bureau":"京局京段","mount":"raised","origin":"北京","dest":"上海","train":"K22",
	"left":"直","right":"达","relay":false,"next":"K21"}
const Express = preload("res://plugins/direction_board/express.gd")

static func formation(source: Dictionary) -> Dictionary:
	var value := DEFAULT.duplicate()
	for k in DEFAULT:
		if source.has(k): value[k] = source[k]
	for k in ["origin_en","dest_en"]:
		if source.has(k): value[k] = source[k]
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

static func assign_shared(rec: Dictionary, value: Dictionary) -> void:
	rec.formation = value
	if rec.has("coach_options"):
		for key in ["origin","dest","train","next","relay"]:
			rec.coach_options[key] = value[key]

static func propagate(cars: Array, members: Array, shared: Dictionary) -> void:
	var value := formation(shared)
	for index in members:
		assign_shared(cars[index],value)

static func bind_spec(spec: VehicleSpec, row: Dictionary) -> void:
	for key in ["body","formation","coach_options"]:
		if row.has(key): spec.raw[key] = row[key].duplicate(true)

static func apply_to(node: Node3D, spec: VehicleSpec) -> void:
	if node.has_method("set_body_info"):
		ensure(spec.raw,rules(spec))
		node.call("set_body_info",spec.raw.body,formation(spec.raw.get("formation",{})))
