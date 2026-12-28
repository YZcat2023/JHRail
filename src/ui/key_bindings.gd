class_name JHRailKeyBindings
extends RefCounted
## 统一快捷键绑定：驾驶操作与驾驶辅助共用一份可持久化的键位表。
## 设置页写入后，主循环与 HUD 立即读取新键位；重复按键按交换处理，保证一键一用。

signal changed

const PREFS_KEY := "key_bindings"
const GROUP_DRIVE := "drive"
const GROUP_UI := "ui"

const ACTIONS := [
	{"id": "throttle_up", "group": GROUP_DRIVE, "group_title": "机车操作", "label": "牵引增", "detail": "按住逐步提升速度手柄", "key": KEY_W},
	{"id": "throttle_down", "group": GROUP_DRIVE, "group_title": "机车操作", "label": "牵引减", "detail": "按住逐步回零速度手柄", "key": KEY_S},
	{"id": "brake_up", "group": GROUP_DRIVE, "group_title": "机车操作", "label": "制动增", "detail": "按住加大全列制动", "key": KEY_A},
	{"id": "brake_down", "group": GROUP_DRIVE, "group_title": "机车操作", "label": "制动减", "detail": "按住缓解全列制动", "key": KEY_D},
	{"id": "direction_forward", "group": GROUP_DRIVE, "group_title": "机车操作", "label": "换向向前", "detail": "停稳且手柄回零后选择前进方向", "key": KEY_E},
	{"id": "direction_neutral", "group": GROUP_DRIVE, "group_title": "机车操作", "label": "换向中立", "detail": "停稳且手柄回零后回到中立位", "key": KEY_X},
	{"id": "direction_reverse", "group": GROUP_DRIVE, "group_title": "机车操作", "label": "换向向后", "detail": "停稳且手柄回零后选择后退方向", "key": KEY_Q},
	{"id": "emergency", "group": GROUP_DRIVE, "group_title": "机车操作", "label": "紧急制动", "detail": "按一下施加紧急制动，列车停稳后自动缓解", "key": KEY_SPACE},
	{"id": "horn", "group": GROUP_DRIVE, "group_title": "机车操作", "label": "鸣笛", "detail": "单次触发机车风笛", "key": KEY_F},
	{"id": "signal_ack", "group": GROUP_DRIVE, "group_title": "机车操作", "label": "冒进解锁", "detail": "停稳后人工确认冒进停车", "key": KEY_R},
	{"id": "camera_cycle", "group": GROUP_UI, "group_title": "驾驶辅助", "label": "循环视角", "detail": "在可用的观察视角间循环切换", "key": KEY_C},
	{"id": "weather_panel", "group": GROUP_UI, "group_title": "驾驶辅助", "label": "天气调节台", "detail": "打开或收起风霜雨雪与环境面板", "key": KEY_K},
	{"id": "control_center", "group": GROUP_UI, "group_title": "驾驶辅助", "label": "控制中心", "detail": "打开或收起驾驶台控制中心", "key": KEY_TAB},
	{"id": "hud_toggle", "group": GROUP_UI, "group_title": "驾驶辅助", "label": "显示/隐藏 HUD", "detail": "切换驾驶仪表与触屏面板显示", "key": KEY_H},
	{"id": "pause", "group": GROUP_UI, "group_title": "驾驶辅助", "label": "暂停/继续", "detail": "冻结列车、时流与天气动画，镜头仍可移动", "key": KEY_P},
	{"id": "voice_ptt", "group": GROUP_UI, "group_title": "驾驶辅助", "label": "按住说话", "detail": "联机中按住向频道发送麦克风语音", "key": KEY_N},
]

const KEY_LABELS := {
	KEY_SPACE: "空格",
	KEY_TAB: "TAB",
	KEY_ESCAPE: "ESC",
	KEY_LEFT: "左方向键",
	KEY_RIGHT: "右方向键",
	KEY_UP: "上方向键",
	KEY_DOWN: "下方向键",
	KEY_BRACKETLEFT: "[",
	KEY_BRACKETRIGHT: "]",
	KEY_BACKSPACE: "BACKSPACE",
	KEY_ENTER: "ENTER",
}

const RESERVED_KEYS := [
	KEY_ESCAPE, KEY_SHIFT, KEY_CTRL, KEY_ALT, KEY_META, KEY_CAPSLOCK,
	KEY_NUMLOCK, KEY_SCROLLLOCK, KEY_UNKNOWN,
	KEY_F1, KEY_F2, KEY_F3, KEY_F4, KEY_F5, KEY_F6, KEY_F7, KEY_F8, KEY_F12,
	KEY_1, KEY_2, KEY_3, KEY_4, KEY_5, KEY_6, KEY_7, KEY_8,
	KEY_G, KEY_T, KEY_M, KEY_BRACKETLEFT, KEY_BRACKETRIGHT,
]

var _keys: Dictionary = {}
var _by_id: Dictionary = {}

func _init() -> void:
	_init_index()
	_reset_memory()
	load_saved()

func _init_index() -> void:
	_by_id.clear()
	for def in ACTIONS:
		var d: Dictionary = def
		_by_id[String(d["id"])] = d

func _reset_memory() -> void:
	_keys.clear()
	for def in ACTIONS:
		var d: Dictionary = def
		_keys[String(d["id"])] = int(d["key"])

func load_saved() -> void:
	_reset_memory()
	var prefs := JHRailPrefs.load_data()
	var raw = prefs.get(PREFS_KEY, {})
	if not (raw is Dictionary):
		return
	var patch: Dictionary = raw
	for def in ACTIONS:
		var d: Dictionary = def
		var id := String(d["id"])
		if not patch.has(id):
			continue
		var code := int(patch[id])
		if not is_bindable_key(code):
			continue
		_apply_unique(id, code)

func _apply_unique(action_id: String, keycode: int) -> String:
	var old_key := int(_keys.get(action_id, 0))
	var holder := action_for_key(keycode)
	if holder != "" and holder != action_id:
		_keys[holder] = old_key
	_keys[action_id] = keycode
	return holder if holder != action_id else ""

func actions_in_group(group_id: String) -> Array:
	var out: Array = []
	for def in ACTIONS:
		var d: Dictionary = def
		if String(d["group"]) == group_id:
			out.append(d)
	return out

func has_action(action_id: String) -> bool:
	return _by_id.has(action_id)

func action_def(action_id: String) -> Dictionary:
	return _by_id.get(action_id, {})

func action_label(action_id: String) -> String:
	return String(action_def(action_id).get("label", action_id))

func default_key(action_id: String) -> int:
	return int(action_def(action_id).get("key", 0))

func keycode(action_id: String) -> int:
	return int(_keys.get(action_id, 0))

func key_name(action_id: String) -> String:
	return format_key(keycode(action_id))

func action_for_key(keycode: int) -> String:
	for def in ACTIONS:
		var d: Dictionary = def
		var id := String(d["id"])
		if int(_keys.get(id, 0)) == keycode:
			return id
	return ""

func is_pressed(action_id: String) -> bool:
	var code := keycode(action_id)
	return code > 0 and Input.is_key_pressed(code)

func matches_event(event: InputEventKey, action_id: String, allow_echo: bool = false) -> bool:
	if event == null:
		return false
	if not event.pressed:
		return false
	if event.echo and not allow_echo:
		return false
	var code := event.keycode if event.keycode != 0 else event.physical_keycode
	return code == keycode(action_id)

func set_key(action_id: String, new_keycode: int, persist: bool = true) -> Dictionary:
	if not has_action(action_id):
		return {"ok": false, "changed": false, "message": "未知的机车操作。"}
	if not is_bindable_key(new_keycode):
		return {"ok": false, "changed": false, "message": "该键已被系统保留（Esc、天气/画质切换或回首页等）；请换一个字母、方向键或未占用的功能键。"}
	var old_key := keycode(action_id)
	if old_key == new_keycode:
		return {"ok": true, "changed": false, "swapped": "", "key": new_keycode, "message": "「%s」仍为 %s。" % [action_label(action_id), format_key(new_keycode)]}
	var swapped := _apply_unique(action_id, new_keycode)
	if persist:
		save()
		changed.emit()
	var message := "「%s」已改为 %s。" % [action_label(action_id), format_key(new_keycode)]
	if swapped != "":
		message = "「%s」改为 %s，并与「%s」交换了键位。" % [action_label(action_id), format_key(new_keycode), action_label(swapped)]
	return {"ok": true, "changed": true, "swapped": swapped, "key": new_keycode, "message": message}

func reset_defaults(persist: bool = true) -> void:
	_reset_memory()
	if persist:
		save()
		changed.emit()

func snapshot() -> Dictionary:
	return _keys.duplicate(true)

func save() -> void:
	JHRailPrefs.save_patch({PREFS_KEY: _keys.duplicate(true)})

static func is_bindable_key(code: int) -> bool:
	return code > 0 and not RESERVED_KEYS.has(code)

static func format_key(code: int) -> String:
	if KEY_LABELS.has(code):
		return String(KEY_LABELS[code])
	var text := OS.get_keycode_string(code)
	if text == "":
		return "未设置"
	if text.length() == 1:
		return text.to_upper()
	return text.to_upper()
