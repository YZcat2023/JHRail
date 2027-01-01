class_name JHRailLoadTransition
extends Control
## 扁平风加载过场：一条两端淡出的长灰线当轨道，把用户现在拥有的车辆摆上去。
## 车厢图形直接复用编组里已经烘好的透明侧视图（vehicle_side_views，车头朝左、轮缘贴底），
## 不重新画车、不重新渲染模型；这里只负责编排：淡出轨道、按车长比例落位、标题与计数、收尾淡出。
## 车库（车辆图鉴）与线路加载共用同一个控件。

signal closed

const Views := preload("res://src/train/vehicle_side_views.gd")

const BACKDROP := Color(0.016, 0.023, 0.034)
const TRACK := Color(0.60, 0.65, 0.70)
const TEXT := Color(0.94, 0.96, 0.98)
const MUTED := Color(0.56, 0.63, 0.70)

## 轨道线两端淡出的长度（占可见线长的比例，单侧）。
const EDGE_FADE := 0.17
## 线从中间画开到两端的时长。
const LINE_IN := 0.20
const CAR_DELAY := 0.10
const CAR_DUR := 0.28
const STAGGER_MAX := 0.26
## 最短展示时间：加载再快也先让过场走完，避免闪一下。
const MIN_SHOW := 0.45
const OUTRO := 0.20
const MAX_CARS := 12
## 单帧最多推进的秒数：主线程被长任务卡住后不要一跳到底。
const STEP_CAP := 0.05

var mode := "garage"
var title := "正在载入"
var subtitle := ""

var _specs: Array[VehicleSpec] = []
var _cars: Array = []
var _slots: Array[Rect2] = []
var _line_y := 0.0
var _t := 0.0
var _outro := -1.0
var _finish_requested := false
var _closed := false
var _views: Node
var _font: FontVariation
var _bold: FontVariation

func _init() -> void:
	mouse_filter = MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	set_process(false)
	_font = preload("res://src/ui/noto_sc.gd").at_weight(500)
	_bold = preload("res://src/ui/noto_sc.gd").at_weight(800)

## 轨道线在 u（0..1）处的可见度：两端平方淡出，中段实线。
static func edge_alpha(u: float) -> float:
	var edge := minf(clampf(u, 0.0, 1.0), 1.0 - clampf(u, 0.0, 1.0))
	var k := clampf(edge / EDGE_FADE, 0.0, 1.0)
	return k * k

func play(p_mode: String, specs: Array[VehicleSpec], p_title: String, p_subtitle: String) -> void:
	mode = p_mode
	title = p_title
	subtitle = p_subtitle
	# 车库在过场期间已经建好，放行点击；线路重建时挡住输入。
	mouse_filter = MOUSE_FILTER_STOP if mode == "route" else MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	if mode == "garage" and not specs.is_empty():
		_specs.clear()
		_specs.append(specs.pick_random())
	else:
		_specs.assign(specs)
	_cars.clear()
	for i in mini(_specs.size(), MAX_CARS):
		var spec: VehicleSpec = _specs[i]
		_cars.append({"key": Views.key_for(spec), "len": clampf(spec.length_m, 4.0, 34.0), "name": JHCatalog.vehicle_label_for(spec)})
	_t = 0.0
	_outro = -1.0
	_closed = false
	_finish_requested = false
	_attach_views()
	_layout()
	set_process(true)
	queue_redraw()

func finish() -> void:
	if _closed:
		return
	_finish_requested = true
	await closed

func dismiss() -> void:
	if _closed:
		return
	_closed = true
	set_process(false)
	closed.emit()
	queue_free()

func is_closed() -> bool:
	return _closed

func car_count() -> int:
	return _cars.size()

## 已经落位（滑到槽位）的车厢数，供测试与调试。
func landed_count() -> int:
	var count := 0
	for i in _cars.size():
		if _car_progress(i) >= 0.999:
			count += 1
	return count

## 过场总时长（含最短展示与收尾），供调用方估算。
func total_time() -> float:
	return _release_time() + OUTRO

func simulate(seconds: float) -> void:
	var left := maxf(seconds, 0.0)
	while left > 0.0 and not _closed:
		var step := minf(left, STEP_CAP)
		_step(step)
		left -= step

func _attach_views() -> void:
	if _views != null and is_instance_valid(_views):
		_views.queue_free()
	_views = Views.new()
	_views.name = "SideViews"
	add_child(_views)
	_views.connect("rendered", Callable(self, "_on_view_rendered"))
	# 缺图时按需补烘；已烘过的直接用静态缓存里的纹理，不重复渲染。
	var missing: Array[VehicleSpec] = []
	for i in _cars.size():
		if not Views.textures.has(String(_cars[i]["key"])):
			missing.append(_specs[i])
	if not missing.is_empty():
		_views.call("prepare", missing, not (mode == "garage" and OS.has_feature("mobile")))

func _on_view_rendered(_key: String) -> void:
	queue_redraw()

func _process(delta: float) -> void:
	if _closed:
		return
	_step(minf(delta, STEP_CAP))
	queue_redraw()

func _step(dt: float) -> void:
	if _closed:
		return
	_t += dt
	if _outro >= 0.0:
		_outro += dt
		if _outro >= OUTRO:
			dismiss()
		return
	if _finish_requested and _t >= _release_time():
		_outro = 0.0

func _release_time() -> float:
	var n := _cars.size()
	return maxf(MIN_SHOW, CAR_DELAY + _stagger() * float(maxi(n - 1, 0)) + CAR_DUR)

func _stagger() -> float:
	var n := _cars.size()
	return 0.0 if n <= 1 else clampf(STAGGER_MAX / float(n - 1), 0.02, 0.075)

func _car_progress(i: int) -> float:
	if i < 0 or i >= _cars.size():
		return 0.0
	var delay := CAR_DELAY + _stagger() * float(i)
	return clampf((_t - delay) / CAR_DUR, 0.0, 1.0)

func _fade() -> float:
	if _outro >= 0.0:
		return clampf(1.0 - _outro / OUTRO, 0.0, 1.0)
	return clampf(_t / 0.12, 0.0, 1.0)

func _layout() -> void:
	_slots.clear()
	if size.x < 32.0 or size.y < 32.0:
		return
	_line_y = size.y * 0.545
	var n := _cars.size()
	if n == 0:
		return
	var span := minf(size.x * 0.74, 1280.0)
	var gap := clampf(size.x * 0.006, 5.0, 12.0)
	var total_len := 0.0
	for car in _cars:
		total_len += float(car["len"])
	var scale := (span - gap * float(n - 1)) / maxf(total_len, 0.001)
	var widths: Array[float] = []
	var total := gap * float(n - 1)
	for i in n:
		var tex := _texture(i)
		var w := maxf(float(_cars[i]["len"]) * scale, 24.0)
		# 极扁或极方的图也不失真：按纹理实际宽高比回填高度。
		if tex != null and tex.get_width() > 0:
			var h := w * float(tex.get_height()) / float(tex.get_width())
			var cap := size.y * 0.20
			if h > cap:
				w *= cap / h
		widths.append(w)
		total += w
	var x := size.x * 0.5 - total * 0.5
	for i in n:
		var h := size.y * 0.034
		var tex := _texture(i)
		if tex != null and tex.get_width() > 0:
			h = widths[i] * float(tex.get_height()) / float(tex.get_width())
		_slots.append(Rect2(x, _line_y - h, widths[i], h))
		x += widths[i] + gap

func _texture(i: int) -> Texture2D:
	if i < 0 or i >= _cars.size():
		return null
	var tex := Views.textures.get(String(_cars[i]["key"])) as Texture2D
	return tex

func _draw() -> void:
	if size.x < 32.0 or size.y < 32.0:
		return
	var fade := _fade()
	if fade <= 0.001:
		return
	draw_rect(Rect2(Vector2.ZERO, size), Color(BACKDROP, BACKDROP.a * fade))
	_layout()
	_draw_line(fade)
	_draw_cars(fade)
	_draw_text(fade)

func _draw_line(fade: float) -> void:
	var x0 := size.x * 0.035
	var width := size.x * 0.93
	var y := _line_y
	var reveal := clampf(_t / LINE_IN, 0.0, 1.0)
	if reveal <= 0.001:
		return
	const SEGMENTS := 72
	for i in SEGMENTS:
		var ua := float(i) / SEGMENTS
		var ub := float(i + 1) / SEGMENTS
		var um := (ua + ub) * 0.5
		if absf(um - 0.5) > reveal * 0.5 + 0.002:
			continue
		var a := edge_alpha(um) * fade
		if a <= 0.004:
			continue
		draw_line(Vector2(x0 + width * ua, y), Vector2(x0 + width * ub, y), Color(TRACK, TRACK.a * a), 2.0, true)

func _draw_cars(fade: float) -> void:
	for i in _cars.size():
		if i >= _slots.size():
			return
		var slot: Rect2 = _slots[i]
		var progress := _car_progress(i)
		if progress <= 0.0:
			continue
		var ease := 1.0 - pow(1.0 - progress, 3.0)
		var x := lerpf(size.x + 140.0, slot.position.x, ease)
		var rect := Rect2(x, slot.position.y, slot.size.x, slot.size.y)
		var tex := _texture(i)
		if tex != null:
			draw_texture_rect(tex, rect, false, Color(1.0, 1.0, 1.0, fade * lerpf(0.35, 1.0, ease)))
		else:
			draw_rect(rect, Color(TRACK, 0.5 * fade * ease), true)

func _draw_text(fade: float) -> void:
	var top := _line_y - (size.y * 0.034)
	if not _slots.is_empty():
		top = _slots[0].position.y
	var title_size := int(clampf(size.y * 0.031, 18.0, 28.0))
	var title_y := top - (76.0 if subtitle != "" else 54.0)
	draw_string(_bold, Vector2(0.0, title_y), title, HORIZONTAL_ALIGNMENT_CENTER, size.x, title_size, Color(TEXT, TEXT.a * fade))
	if subtitle != "":
		draw_string(_font, Vector2(0.0, title_y + 28.0), subtitle, HORIZONTAL_ALIGNMENT_CENTER, size.x, 14, Color(MUTED, MUTED.a * fade))
