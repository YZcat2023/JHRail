class_name BirdCatalog
extends RefCounted
## 中国常见飞鸟图鉴：7 个地理区域、10 个物种。
## 数据是主铁路世界投放、独立展台和 B 键图鉴面板共用的唯一来源。
## 模型只使用自然羽色；behavior 权重乘以季节/时段活动系数与每只鸟自己的随机数决定下一段动作。
## 四季数量由「区域生境 × 物种栖息地亲和度 × 每季丰度 λ」泊松抽样得到（不是硬编码常量），
## 因此同一区域换种子/重掷后个体数会变；体形大的涉禽只是低频偶见。候鸟秋季按 flock 参数编队过境。

const REGION_ORDER := ["northeast", "north_china", "yangtze", "south_china", "southwest", "northwest", "tibet"]

const REGIONS := {
	"northeast": {
		"id": "northeast", "name": "东北地区", "habitat": "松嫩平原 · 芦苇沼泽",
		"short": "东北湿地", "tone": Color(0.80, 0.46, 0.32),
		"range": "黑龙江、吉林、辽宁及内蒙古东部；冬季南迁至江苏盐城、山东黄河三角洲等湿地。",
		"description": "湿地辽阔、芦苇连片，是丹顶鹤等大型涉禽的重要繁殖地。",
		"center_frac": 0.004, "bird_density": 0.85, "habitats": ["wetland", "reedmarsh", "farmland", "grassland"], "span_half": 46.0, "flight_side": 1.0, "flight_near": 14.0, "flight_far": 58.0, "lateral_center": 36.0, "lateral_half": 22.0,
		"alt_min": 8.0, "alt_max": 22.0, "floor_tone": Color(0.45, 0.52, 0.36),
	},
	"north_china": {
		"id": "north_china", "name": "华北地区", "habitat": "麦田 · 村舍 · 城市公园",
		"short": "华北平原", "tone": Color(0.78, 0.65, 0.40),
		"range": "北京、天津、河北、山西、山东、河南等地；多在地势平缓的农田、村庄和城镇绿地活动。",
		"description": "平原开阔、村落稠密，喜鹊与树麻雀是最贴近日常生活的两种常客。",
		"center_frac": 0.132, "bird_density": 1.15, "habitats": ["farmland", "village", "urban_park", "woodland_edge", "wetland"], "span_half": 42.0, "flight_side": -1.0, "flight_near": 12.0, "flight_far": 60.0, "lateral_center": -36.0, "lateral_half": 24.0,
		"alt_min": 4.5, "alt_max": 16.0, "floor_tone": Color(0.62, 0.58, 0.38),
	},
	"yangtze": {
		"id": "yangtze", "name": "长江中下游", "habitat": "湖荡 · 稻田 · 水乡灌丛",
		"short": "长江中下游", "tone": Color(0.38, 0.64, 0.63),
		"range": "湖北、湖南、江西、安徽、江苏、浙江、上海及周边；湖泊、水田和河汊纵横。",
		"description": "水网密布、四季分明，是白鹭、家燕与白头鹎最常见的夏季家园。",
		"center_frac": 0.268, "bird_density": 1.10, "habitats": ["wetland", "paddy", "lake", "woodland_edge", "urban_park"], "span_half": 50.0, "flight_side": 1.0, "flight_near": 13.0, "flight_far": 62.0, "lateral_center": 37.5, "lateral_half": 24.5,
		"alt_min": 4.5, "alt_max": 19.0, "floor_tone": Color(0.38, 0.56, 0.47),
	},
	"south_china": {
		"id": "south_china", "name": "华南地区", "habitat": "季雨林 · 榕树 · 四季花木",
		"short": "华南季雨林", "tone": Color(0.30, 0.60, 0.42),
		"range": "广东、广西、海南、福建南部及香港、澳门；终年温暖，花木繁盛。",
		"description": "常绿阔叶林与城市绿地交错，体型娇小的叉尾太阳鸟在花丛间穿梭悬停。",
		"center_frac": 0.412, "bird_density": 0.95, "habitats": ["evergreen_forest", "garden", "urban_park", "coast"], "span_half": 40.0, "flight_side": -1.0, "flight_near": 10.0, "flight_far": 48.0, "lateral_center": -29.0, "lateral_half": 19.0,
		"alt_min": 2.8, "alt_max": 11.0, "floor_tone": Color(0.28, 0.46, 0.30),
	},
	"southwest": {
		"id": "southwest", "name": "西南地区", "habitat": "横断山 · 常绿阔叶林 · 溪谷",
		"short": "西南山地", "tone": Color(0.45, 0.43, 0.67),
		"range": "四川、重庆、贵州、云南及西藏东南部；山高谷深，森林与灌丛层次丰富。",
		"description": "山地森林保存完整，红嘴蓝鹊成群滑翔时，长尾是最醒目的标志。",
		"center_frac": 0.556, "bird_density": 0.80, "habitats": ["mountain_forest", "woodland_edge", "valley_stream"], "span_half": 44.0, "flight_side": 1.0, "flight_near": 12.0, "flight_far": 58.0, "lateral_center": 35.0, "lateral_half": 23.0,
		"alt_min": 6.5, "alt_max": 21.0, "floor_tone": Color(0.36, 0.43, 0.34),
	},
	"northwest": {
		"id": "northwest", "name": "西北地区", "habitat": "内陆湖泊 · 河湾 · 荒漠绿洲",
		"short": "西北湖泊", "tone": Color(0.77, 0.56, 0.32),
		"range": "新疆、青海北部、甘肃、宁夏、内蒙古西部；大天鹅在湖泊、水库与河湾停歇。",
		"description": "干旱区里的湖泊与绿洲是候鸟驿站，大天鹅每年春秋沿此迁徙。",
		"center_frac": 0.694, "bird_density": 0.60, "habitats": ["lake", "riverbend", "oasis", "farmland"], "span_half": 46.0, "flight_side": -1.0, "flight_near": 15.0, "flight_far": 64.0, "lateral_center": -39.5, "lateral_half": 24.5,
		"alt_min": 7.0, "alt_max": 21.0, "floor_tone": Color(0.66, 0.52, 0.34),
	},
	"tibet": {
		"id": "tibet", "name": "青藏高原", "habitat": "高原湖泊 · 沼泽草甸 · 河谷",
		"short": "青藏高原", "tone": Color(0.48, 0.62, 0.78),
		"range": "青海、西藏、四川西部、甘肃南部及新疆东南部；繁殖于高原湖沼，部分种群在云贵高原越冬。",
		"description": "海拔高、空气稀薄，黑颈鹤是唯一终生生活在高原的鹤类。",
		"center_frac": 0.840, "bird_density": 0.50, "habitats": ["alpine_lake", "marsh_meadow", "river_valley"], "span_half": 46.0, "flight_side": 1.0, "flight_near": 18.0, "flight_far": 66.0, "lateral_center": 42.0, "lateral_half": 24.0,
		"alt_min": 13.0, "alt_max": 31.0, "floor_tone": Color(0.50, 0.55, 0.54),
	},
}

const SEASON_KEYS := ["spring", "summer", "autumn", "winter"]
const SEASON_NAMES := ["春季", "夏季", "秋季", "冬季"]

## 各季节的通用活动系数：春天求偶营巢（停枝、鸣叫高），夏天育雏活跃（短飞、悬停、俯冲高），
## 秋天迁徙集结（爬升、滑翔高），冬天留鸟集群低活动（巡游、停枝高而鸣叫少）。
const SEASON_BEHAVIOR := {
	"spring": {"cruise": 0.85, "glide": 0.95, "burst": 0.95, "climb": 0.95, "swoop": 0.95, "hover": 1.05, "perch": 1.40, "call": 1.60},
	"summer": {"cruise": 0.92, "glide": 0.85, "burst": 1.12, "climb": 1.00, "swoop": 1.15, "hover": 1.25, "perch": 1.05, "call": 1.10},
	"autumn": {"cruise": 1.08, "glide": 1.35, "burst": 1.12, "climb": 1.25, "swoop": 0.95, "hover": 0.85, "perch": 1.05, "call": 0.85},
	"winter": {"cruise": 1.30, "glide": 1.08, "burst": 0.90, "climb": 0.78, "swoop": 0.72, "hover": 0.55, "perch": 1.40, "call": 0.55},
}

## 晨昏活动高峰（黎明/黄昏）与季节性的午间系数。
const TIME_DAWN_DUSK := {"cruise": 0.95, "glide": 0.95, "burst": 1.15, "climb": 1.10, "swoop": 1.05, "hover": 1.05, "perch": 1.05, "call": 1.35}
const TIME_MIDDAY := {
	"spring": {"cruise": 1.05, "glide": 1.00, "burst": 0.95, "climb": 0.95, "swoop": 0.95, "hover": 1.00, "perch": 1.10, "call": 0.85},
	"summer": {"cruise": 1.00, "glide": 1.00, "burst": 0.80, "climb": 0.90, "swoop": 0.80, "hover": 0.95, "perch": 1.45, "call": 0.70},
	"autumn": {"cruise": 1.05, "glide": 1.00, "burst": 0.95, "climb": 0.95, "swoop": 0.95, "hover": 0.95, "perch": 1.10, "call": 0.85},
	"winter": {"cruise": 1.10, "glide": 1.10, "burst": 1.10, "climb": 1.00, "swoop": 0.95, "hover": 0.85, "perch": 0.85, "call": 0.95},
}

const SPECIES_ORDER := [
	"red_crowned_crane", "oriental_magpie", "tree_sparrow", "little_egret", "barn_swallow",
	"light_vented_bulbul", "fork_tailed_sunbird", "red_billed_blue_magpie", "whooper_swan", "black_necked_crane",
]

static func _c(r: float, g: float, b: float) -> Color:
	return Color(r, g, b)

static func build_species() -> Dictionary:
	var d := {}
	# ── 东北 ────────────────────────────────────────────────────────────────
	d["red_crowned_crane"] = {
		"id": "red_crowned_crane", "name": "丹顶鹤", "latin": "Grus japonensis", "region": "northeast",
		"range": "繁殖于黑龙江、吉林、内蒙古东部的芦苇沼泽；冬季迁往江苏盐城、山东黄河三角洲等地越冬。",
		"habitat": "开阔芦苇沼泽、浅水湖泊与草甸。",
		"summary": "体羽雪白、颈尾墨黑，头顶一点朱红。飞行时颈向前伸直、双腿后伸，常以家庭小群缓慢鼓翼。",
		"marks": ["头顶朱红色皮区，颈侧与喉部黑色", "白色体羽配黑色飞羽与尾羽", "长颈前伸、长腿后伸，翼展可达 2.4 米"],
		"behavior": {"cruise": 0.36, "glide": 0.24, "burst": 0.08, "climb": 0.14, "call": 0.18},
		"regions": ["northeast", "yangtze"], "habitats": ["reedmarsh", "wetland", "marsh_meadow"], "abundance": {"spring": 0.9, "summer": 1.6, "autumn": 2.6, "winter": 0.0}, "abundance_overrides": {"yangtze": {"winter": 1.1}}, "flock": {"seasons": ["autumn"], "style": "vee", "arm_m": 3.0, "back_m": 4.4, "lead_m": 70.0},
		"season_notes": {"spring": "迁徙过境，成对活动", "summer": "芦苇沼泽繁殖，领域性鸣叫", "autumn": "南迁前集群集结", "winter": "已南迁至沿海湿地，本区不见"},
		"season_behavior": {"spring": {"climb": 1.35, "call": 1.45}, "summer": {"glide": 1.15, "call": 0.90}, "autumn": {"climb": 1.40, "call": 1.45}},
		"count": 3, "speed": 9.5, "flap_freq": 1.65, "max_bank": 0.34, "perch": false, "small": false,
		"scale_world": 1.0, "scale_showcase": 1.0, "build": "longbird",
		"size": {"length_m": 1.45, "wingspan_m": 2.35},
		"model": {
			"body": Vector3(0.145, 0.155, 0.33), "back": _c(0.95, 0.94, 0.90), "belly": _c(0.88, 0.87, 0.84),
			"wing_span": 1.20, "wing_chord": 0.40, "chord_tip": 0.55, "wing_sweep": 0.05, "wing_lift": 0.035,
			"wing": _c(0.94, 0.93, 0.89), "wing_rear": _c(0.86, 0.86, 0.84), "wing_tip": _c(0.065, 0.065, 0.07), "wing_bar": _c(0.82, 0.82, 0.80), "wing_tip_start": 0.40,
			"primaries": 7, "primary_spread": 1.15,
			"tail_len": 0.20, "tail_width": 0.22, "tail": _c(0.07, 0.07, 0.075), "tail_tip": _c(0.05, 0.05, 0.055), "feathers": 8,
			"neck_len": 0.62, "neck_rise": 0.10, "neck_radius": 0.052, "neck_col": _c(0.075, 0.08, 0.09), "neck_s_curve": 0.0,
			"head_r": 0.068, "head_col": _c(0.95, 0.94, 0.90), "crown_col": _c(0.72, 0.10, 0.08), "crown_size": Vector3(0.62, 0.36, 0.72),
			"bill_len": 0.185, "bill_r": 0.024, "bill_col": _c(0.40, 0.41, 0.32), "bill_tip_col": _c(0.30, 0.31, 0.25), "bill_curve": 0.02,
			"leg_len": 0.82, "leg_r": 0.015, "leg_col": _c(0.13, 0.13, 0.12), "foot_col": _c(0.13, 0.13, 0.12),
			"features": ["nape_white", "crane_face_blacktrail"],
		},
	}
	# ── 华北 ────────────────────────────────────────────────────────────────
	d["oriental_magpie"] = {
		"id": "oriental_magpie", "name": "喜鹊", "latin": "Pica serica", "region": "north_china",
		"range": "全国大部分地区可见，华北平原的村庄、农田、城市公园和林缘尤为常见。",
		"habitat": "农田、村落、城市绿地与稀疏林缘，常在地面跳跃觅食。",
		"summary": "黑白分明的长尾鸦科鸟类，肩羽与腹部洁白，翅尾在阳光下泛蓝绿金属光。性机警，常成对或小群活动。",
		"marks": ["头、颈、胸黑色，腹部与肩羽白色", "翅羽和长尾带蓝绿色金属光泽", "尾长接近体长，飞行时呈楔形展开"],
		"behavior": {"cruise": 0.34, "glide": 0.18, "burst": 0.25, "climb": 0.08, "swoop": 0.05, "perch": 0.10},
		"regions": ["northeast", "north_china", "yangtze", "south_china", "southwest", "northwest"], "habitats": ["farmland", "village", "urban_park", "woodland_edge", "grassland", "oasis", "river_valley"], "abundance": {"spring": 2.2, "summer": 2.3, "autumn": 2.6, "winter": 3.2},
		"season_notes": {"spring": "营巢繁殖，枝头鸣叫增多", "summer": "育雏期，频繁往返觅食", "autumn": "幼鸟离巢，小群游荡", "winter": "集群觅食，停歇时间变长"},
		"season_behavior": {"spring": {"perch": 1.20, "call": 1.30}, "autumn": {"glide": 1.15, "burst": 1.15}, "winter": {"burst": 1.20, "perch": 1.20, "call": 0.80}},
		"count": 5, "speed": 9.0, "flap_freq": 3.0, "max_bank": 0.62, "perch": true, "small": false,
		"scale_world": 1.0, "scale_showcase": 1.0, "build": "songbird",
		"size": {"length_m": 0.46, "wingspan_m": 0.58},
		"model": {
			"body": Vector3(0.058, 0.060, 0.135), "back": _c(0.055, 0.075, 0.10), "belly": _c(0.93, 0.93, 0.90),
			"head_r": 0.040, "head_col": _c(0.05, 0.065, 0.085), "crown_col": _c(0.06, 0.075, 0.095), "crown_size": Vector3(0.95, 0.52, 0.95),
			"throat_col": _c(0.055, 0.07, 0.09), "bib_col": _c(0.055, 0.07, 0.09),
			"wing_span": 0.29, "wing_chord": 0.125, "chord_tip": 0.52, "wing_sweep": 0.10, "wing_lift": 0.05,
			"wing": _c(0.06, 0.085, 0.12), "wing_rear": _c(0.08, 0.12, 0.17), "wing_tip": _c(0.06, 0.12, 0.18), "wing_tip_start": 0.78,
			"wing_bar": _c(0.92, 0.93, 0.93), "wing_bar_t": Vector2(0.0, 0.34), "wing_bar_c": Vector2(0.06, 0.66),
			"primaries": 6, "primary_spread": 0.9,
			"tail_len": 0.28, "tail_width": 0.075, "tail": _c(0.05, 0.085, 0.13), "tail_tip": _c(0.07, 0.16, 0.20), "feathers": 6, "graduated": 0.24,
			"bill_len": 0.040, "bill_r": 0.010, "bill_col": _c(0.07, 0.07, 0.07), "bill_tip_col": _c(0.05, 0.05, 0.05), "bill_curve": 0.02,
			"leg_len": 0.070, "leg_r": 0.0075, "leg_col": _c(0.08, 0.08, 0.08), "foot_col": _c(0.08, 0.08, 0.08),
			"features": ["magpie_shoulder", "magpie_black_bib", "white_belly_patch"],
		},
	}
	d["tree_sparrow"] = {
		"id": "tree_sparrow", "name": "树麻雀", "latin": "Passer montanus", "region": "north_china",
		"range": "除高寒荒漠外几乎遍布全国，华北的村镇、麦田、校园和城市绿化带数量众多。",
		"habitat": "人类居住区附近的灌丛、屋檐、农田与草地。",
		"summary": "体形小巧的棕褐色麻雀，头顶栗褐、脸颊白而各有一枚黑斑，喉部有黑色小围兜。常结群在地面蹦跳啄食。",
		"marks": ["头顶栗褐色，耳羽白色中央有一枚黑斑", "喉部黑色小围兜，腹部灰白", "翅上有一道浅色横纹，尾短而略分叉"],
		"behavior": {"cruise": 0.20, "glide": 0.08, "burst": 0.44, "swoop": 0.06, "perch": 0.22},
		"regions": ["northeast", "north_china", "yangtze", "south_china", "southwest", "northwest", "tibet"], "habitats": ["farmland", "village", "urban_park", "woodland_edge", "grassland", "oasis", "river_valley"], "abundance": {"spring": 6.5, "summer": 7.0, "autumn": 9.0, "winter": 11.0},
		"season_notes": {"spring": "求偶鸣叫，灌丛与枝头活跃", "summer": "育雏捕虫，短距飞行频繁", "autumn": "秋收后结群，田边与林缘聚集", "winter": "大群越冬，树冠停歇与短途转移最多"},
		"season_behavior": {"spring": {"call": 1.50, "perch": 1.15}, "summer": {"burst": 1.15, "swoop": 1.10}, "autumn": {"burst": 1.25, "climb": 1.10}, "winter": {"burst": 1.25, "perch": 1.15, "call": 0.70}},
		"count": 11, "speed": 7.2, "flap_freq": 5.2, "max_bank": 0.72, "perch": true, "small": true,
		"scale_world": 1.0, "scale_showcase": 1.0, "build": "songbird",
		"size": {"length_m": 0.145, "wingspan_m": 0.22},
		"model": {
			"body": Vector3(0.034, 0.037, 0.074), "back": _c(0.44, 0.31, 0.18), "belly": _c(0.80, 0.77, 0.68),
			"head_r": 0.029, "head_col": _c(0.46, 0.32, 0.19), "crown_col": _c(0.40, 0.21, 0.10), "crown_size": Vector3(0.98, 0.55, 0.98),
			"throat_col": _c(0.10, 0.09, 0.075), "bib_col": _c(0.095, 0.085, 0.07),
			"wing_span": 0.118, "wing_chord": 0.050, "chord_tip": 0.58, "wing_sweep": 0.12, "wing_lift": 0.05,
			"wing": _c(0.40, 0.27, 0.16), "wing_rear": _c(0.30, 0.22, 0.15), "wing_tip": _c(0.17, 0.13, 0.10), "wing_tip_start": 0.72,
			"wing_bar": _c(0.82, 0.74, 0.56), "wing_bar_t": Vector2(0.06, 0.40), "wing_bar_c": Vector2(0.18, 0.62),
			"primaries": 5, "primary_spread": 0.85,
			"tail_len": 0.068, "tail_width": 0.052, "tail": _c(0.34, 0.24, 0.15), "tail_tip": _c(0.24, 0.18, 0.12), "feathers": 6, "fork": 0.12,
			"bill_len": 0.022, "bill_r": 0.0075, "bill_col": _c(0.10, 0.09, 0.08), "bill_tip_col": _c(0.06, 0.06, 0.05), "bill_curve": 0.02,
			"leg_len": 0.040, "leg_r": 0.0045, "leg_col": _c(0.42, 0.29, 0.22), "foot_col": _c(0.38, 0.27, 0.21),
			"features": ["sparrow_cheek_spot", "sparrow_bib"],
		},
	}
	# ── 长江中下游 ──────────────────────────────────────────────────────────
	d["little_egret"] = {
		"id": "little_egret", "name": "白鹭", "latin": "Egretta garzetta", "region": "yangtze",
		"range": "长江中下游及华南、东南沿海常见；北方种群冬季南迁，湖泊、水田、河滩与红树林均可见。",
		"habitat": "浅水湖泊、水稻田、河汊、鱼塘与潮间带泥滩。",
		"summary": "通体洁白的中型涉禽，嘴黑、腿黑而脚趾鲜黄。飞行时颈部缩成 S 形、双腿向后伸直，鼓翼缓慢而从容。",
		"marks": ["全身白色，黑色细长嘴与黑色腿", "脚趾鲜黄色，繁殖期枕部有两条细长饰羽", "飞行时颈缩成 S 形，双翅宽圆、鼓翼较慢"],
		"behavior": {"cruise": 0.36, "glide": 0.22, "burst": 0.10, "climb": 0.08, "swoop": 0.24},
		"regions": ["northeast", "north_china", "yangtze", "south_china"], "habitats": ["wetland", "paddy", "lake", "coast"], "abundance": {"spring": 1.0, "summer": 1.5, "autumn": 0.9, "winter": 0.3}, "abundance_overrides": {"northeast": {"summer": 0.6}, "south_china": {"winter": 0.6}},
		"season_notes": {"spring": "浅水产卵场活动，低空掠过水面", "summer": "育雏觅食，水田与湖荡低飞", "autumn": "南迁前分散觅食，滑翔增多", "winter": "少数个体留居温暖水湾，数量最少"},
		"season_behavior": {"spring": {"swoop": 1.20}, "summer": {"swoop": 1.15, "burst": 1.10}, "autumn": {"glide": 1.15, "swoop": 1.10}, "winter": {"cruise": 1.15, "burst": 0.85}},
		"count": 4, "speed": 8.2, "flap_freq": 2.75, "max_bank": 0.48, "perch": false, "small": false,
		"scale_world": 1.0, "scale_showcase": 1.0, "build": "longbird",
		"size": {"length_m": 0.60, "wingspan_m": 1.05},
		"model": {
			"body": Vector3(0.070, 0.072, 0.155), "back": _c(0.96, 0.96, 0.94), "belly": _c(0.90, 0.91, 0.89),
			"wing_span": 0.56, "wing_chord": 0.215, "chord_tip": 0.60, "wing_sweep": 0.04, "wing_lift": 0.04,
			"wing": _c(0.96, 0.96, 0.94), "wing_rear": _c(0.89, 0.90, 0.89), "wing_tip": _c(0.93, 0.94, 0.92), "wing_bar": _c(0.88, 0.89, 0.88), "wing_tip_start": 0.86,
			"primaries": 7, "primary_spread": 1.0,
			"tail_len": 0.105, "tail_width": 0.13, "tail": _c(0.93, 0.93, 0.91), "tail_tip": _c(0.87, 0.88, 0.87), "feathers": 7,
			"neck_len": 0.34, "neck_rise": 0.18, "neck_radius": 0.026, "neck_col": _c(0.95, 0.95, 0.93), "neck_s_curve": 1.0,
			"head_r": 0.040, "head_col": _c(0.95, 0.95, 0.93), "crown_col": _c(0.95, 0.95, 0.93), "crown_size": Vector3(0.9, 0.45, 0.9),
			"bill_len": 0.14, "bill_r": 0.016, "bill_col": _c(0.075, 0.075, 0.07), "bill_tip_col": _c(0.05, 0.05, 0.05), "bill_curve": 0.02,
			"leg_len": 0.48, "leg_r": 0.0075, "leg_col": _c(0.08, 0.085, 0.085), "foot_col": _c(0.86, 0.68, 0.18),
			"features": ["egret_plumes", "egret_yellow_foot"],
		},
	}
	d["barn_swallow"] = {
		"id": "barn_swallow", "name": "家燕", "latin": "Hirundo rustica", "region": "yangtze",
		"range": "夏季繁殖于全国大部分地区，长江中下游的村落、稻田与河湖上空尤其常见；冬季迁往东南亚。",
		"habitat": "村庄屋檐、农田、水面上空与电线附近。",
		"summary": "背羽钢蓝、额喉栗红、腹面乳白，叉状长尾上带一排白斑。飞行迅速多变，常贴近水面和田野掠飞捕食飞虫。",
		"marks": ["头顶和背羽深钢蓝色，额与喉栗红色", "腹面乳白，尾下覆羽偏白", "深叉状长尾，两侧尾羽细长如剪"],
		"behavior": {"cruise": 0.20, "glide": 0.10, "burst": 0.34, "climb": 0.08, "swoop": 0.28},
		"regions": ["northeast", "north_china", "yangtze", "south_china", "southwest", "northwest"], "habitats": ["farmland", "village", "urban_park", "paddy", "wetland", "oasis", "valley_stream"], "abundance": {"spring": 3.2, "summer": 5.0, "autumn": 2.0, "winter": 0.0},
		"season_notes": {"spring": "南来筑巢，空中追虫开始增多", "summer": "育雏与捕虫高峰，贴水疾飞", "autumn": "结群准备南迁，爬升与滑翔增多", "winter": "已迁往东南亚，本区不见"},
		"season_behavior": {"spring": {"burst": 1.10}, "summer": {"burst": 1.20, "swoop": 1.25}, "autumn": {"climb": 1.35, "glide": 1.25, "burst": 1.05}},
		"count": 9, "speed": 11.5, "flap_freq": 5.0, "max_bank": 0.85, "perch": false, "small": true,
		"scale_world": 1.0, "scale_showcase": 1.0, "build": "swallow",
		"size": {"length_m": 0.18, "wingspan_m": 0.34},
		"model": {
			"body": Vector3(0.031, 0.031, 0.070), "back": _c(0.055, 0.10, 0.17), "belly": _c(0.88, 0.84, 0.76),
			"head_r": 0.027, "head_col": _c(0.05, 0.095, 0.16), "crown_col": _c(0.05, 0.095, 0.16), "crown_size": Vector3(0.92, 0.5, 0.9),
			"throat_col": _c(0.62, 0.23, 0.11), "forehead_col": _c(0.62, 0.23, 0.11),
			"wing_span": 0.172, "wing_chord": 0.056, "chord_tip": 0.38, "wing_sweep": 0.42, "wing_lift": 0.065,
			"wing": _c(0.05, 0.095, 0.165), "wing_rear": _c(0.075, 0.13, 0.21), "wing_tip": _c(0.04, 0.07, 0.125), "wing_tip_start": 0.70,
			"wing_bar": _c(0.07, 0.12, 0.19),
			"primaries": 6, "primary_spread": 1.35,
			"tail_len": 0.080, "tail_width": 0.055, "tail": _c(0.045, 0.065, 0.10), "tail_tip": _c(0.06, 0.08, 0.12), "feathers": 6, "fork": 0.72, "streamers": 0.075,
			"bill_len": 0.018, "bill_r": 0.006, "bill_col": _c(0.07, 0.065, 0.065), "bill_tip_col": _c(0.04, 0.04, 0.04), "bill_curve": 0.02,
			"leg_len": 0.026, "leg_r": 0.0035, "leg_col": _c(0.10, 0.10, 0.10), "foot_col": _c(0.10, 0.10, 0.10),
			"features": ["swallow_forehead", "swallow_tail_spots"],
		},
	}
	d["light_vented_bulbul"] = {
		"id": "light_vented_bulbul", "name": "白头鹎", "latin": "Pycnonotus sinensis", "region": "yangtze",
		"range": "长江中下游及华南、东南地区常见，近年分布区向北扩展；城市公园、校园与灌丛中很普遍。",
		"habitat": "低山丘陵、林缘灌丛、城市公园与庭院绿地。",
		"summary": "羽色橄榄绿，头部乌黑，后枕有一大片醒目的白斑，因此俗称“白头翁”。活泼好动，常在枝头跳跃鸣叫，飞行呈波浪状。",
		"marks": ["头羽黑色，后枕白色斑块宽大醒目", "背和翅橄榄绿色，飞羽边缘偏黄绿", "腹部灰白，尾羽暗橄榄褐"],
		"behavior": {"cruise": 0.22, "glide": 0.07, "burst": 0.27, "swoop": 0.10, "perch": 0.34},
		"regions": ["north_china", "yangtze", "south_china", "southwest"], "habitats": ["woodland_edge", "urban_park", "garden", "farmland", "evergreen_forest", "valley_stream"], "abundance": {"spring": 4.2, "summer": 3.4, "autumn": 3.2, "winter": 4.0},
		"season_notes": {"spring": "繁殖鸣唱，枝头跳跃频繁", "summer": "育雏期，林缘与公园穿梭", "autumn": "换羽与结群，短距滑翔增多", "winter": "留鸟越冬，集群在常绿灌丛停歇"},
		"season_behavior": {"spring": {"perch": 1.15, "burst": 1.10}, "summer": {"burst": 1.10, "swoop": 1.10}, "autumn": {"burst": 1.15, "glide": 1.15}, "winter": {"cruise": 1.15, "perch": 1.15}},
		"count": 6, "speed": 7.6, "flap_freq": 4.2, "max_bank": 0.68, "perch": true, "small": false,
		"scale_world": 1.0, "scale_showcase": 1.0, "build": "songbird",
		"size": {"length_m": 0.19, "wingspan_m": 0.27},
		"model": {
			"body": Vector3(0.040, 0.042, 0.082), "back": _c(0.34, 0.37, 0.20), "belly": _c(0.84, 0.84, 0.79),
			"head_r": 0.032, "head_col": _c(0.075, 0.08, 0.075), "crown_col": _c(0.065, 0.07, 0.068), "crown_size": Vector3(0.95, 0.52, 0.95),
			"throat_col": _c(0.11, 0.11, 0.10), "bib_col": _c(0.12, 0.12, 0.11),
			"wing_span": 0.145, "wing_chord": 0.058, "chord_tip": 0.58, "wing_sweep": 0.11, "wing_lift": 0.05,
			"wing": _c(0.32, 0.35, 0.18), "wing_rear": _c(0.44, 0.44, 0.23), "wing_tip": _c(0.20, 0.23, 0.14), "wing_tip_start": 0.74,
			"wing_bar": _c(0.55, 0.55, 0.30), "wing_bar_t": Vector2(0.32, 0.56), "wing_bar_c": Vector2(0.15, 0.55),
			"primaries": 6, "primary_spread": 0.9,
			"tail_len": 0.086, "tail_width": 0.058, "tail": _c(0.24, 0.25, 0.15), "tail_tip": _c(0.18, 0.19, 0.12), "feathers": 6, "fork": 0.08,
			"bill_len": 0.026, "bill_r": 0.008, "bill_col": _c(0.07, 0.07, 0.065), "bill_tip_col": _c(0.04, 0.04, 0.04), "bill_curve": 0.03,
			"leg_len": 0.044, "leg_r": 0.005, "leg_col": _c(0.13, 0.12, 0.11), "foot_col": _c(0.12, 0.11, 0.10),
			"features": ["bulbul_white_nape", "bulbul_dark_cap"],
		},
	}
	# ── 华南 ────────────────────────────────────────────────────────────────
	d["fork_tailed_sunbird"] = {
		"id": "fork_tailed_sunbird", "name": "叉尾太阳鸟", "latin": "Aethopyga christinae", "region": "south_china",
		"range": "广东、广西、福建、海南、云南东南部及香港等地；常在城市公园的花丛、榕树和灌丛间活动。",
		"habitat": "常绿阔叶林、林缘、花园花丛与灌丛，喜吸食花蜜。",
		"summary": "体形纤小、嘴细长下弯，雄鸟头背具金属绿色光泽，喉胸暗红，尾端白色而略呈叉状。能在花前快速振翅悬停，也会像蜂鸟一样左右横移。",
		"marks": ["雄鸟头背墨绿带金属光泽，喉胸暗红色", "腹面橄榄黄，尾羽黑蓝且端部白色", "嘴细长明显下弯，常悬停吸蜜"],
		"behavior": {"cruise": 0.20, "glide": 0.06, "burst": 0.24, "swoop": 0.10, "hover": 0.40},
		"regions": ["south_china"], "habitats": ["garden", "evergreen_forest", "urban_park"], "abundance": {"spring": 2.8, "summer": 2.0, "autumn": 1.6, "winter": 2.4},
		"season_notes": {"spring": "花期访花高峰，悬停吸蜜多", "summer": "炎热时段减少悬停，多在阴凉处巡飞", "autumn": "花期间隙，林缘与花丛间移动", "winter": "华南花期仍盛，访花悬停回升"},
		"season_behavior": {"spring": {"hover": 1.45, "burst": 1.05}, "summer": {"hover": 0.80, "cruise": 1.10}, "autumn": {"hover": 1.35, "glide": 1.05}, "winter": {"hover": 2.50, "perch": 1.20}},
		"count": 6, "speed": 5.8, "flap_freq": 9.5, "max_bank": 0.7, "perch": false, "small": true,
		"scale_world": 1.0, "scale_showcase": 1.0, "build": "sunbird",
		"size": {"length_m": 0.11, "wingspan_m": 0.16},
		"model": {
			"body": Vector3(0.021, 0.023, 0.044), "back": _c(0.07, 0.30, 0.20), "belly": _c(0.56, 0.53, 0.20),
			"head_r": 0.018, "head_col": _c(0.07, 0.30, 0.21), "crown_col": _c(0.06, 0.25, 0.19), "crown_size": Vector3(0.95, 0.5, 0.95),
			"throat_col": _c(0.58, 0.10, 0.10), "bib_col": _c(0.56, 0.09, 0.09),
			"wing_span": 0.084, "wing_chord": 0.028, "chord_tip": 0.42, "wing_sweep": 0.10, "wing_lift": 0.06,
			"wing": _c(0.13, 0.22, 0.17), "wing_rear": _c(0.16, 0.23, 0.18), "wing_tip": _c(0.07, 0.10, 0.14), "wing_tip_start": 0.70,
			"wing_bar": _c(0.15, 0.25, 0.19),
			"primaries": 5, "primary_spread": 1.1,
			"tail_len": 0.052, "tail_width": 0.036, "tail": _c(0.055, 0.07, 0.11), "tail_tip": _c(0.88, 0.88, 0.85), "feathers": 6, "fork": 0.30, "streamers": 0.038,
			"bill_len": 0.028, "bill_r": 0.005, "bill_col": _c(0.09, 0.085, 0.08), "bill_tip_col": _c(0.055, 0.05, 0.05), "bill_curve": 0.36,
			"leg_len": 0.028, "leg_r": 0.003, "leg_col": _c(0.09, 0.08, 0.07), "foot_col": _c(0.08, 0.07, 0.06),
			"features": ["sunbird_red_breast", "sunbird_curved_bill"],
		},
	}
	# ── 西南 ────────────────────────────────────────────────────────────────
	d["red_billed_blue_magpie"] = {
		"id": "red_billed_blue_magpie", "name": "红嘴蓝鹊", "latin": "Urocissa erythroryncha", "region": "southwest",
		"range": "西南山地至华中、华南的丘陵森林常见；四川、云南、贵州、重庆等地的林缘和景区较易见到。",
		"habitat": "常绿阔叶林、针阔混交林、山坡灌丛与林缘，常成小群活动。",
		"summary": "头颈乌黑、嘴脚朱红，背翅蓝紫，尾羽极长且具白色端斑。飞行时成串的长尾如飘带般起伏，姿态十分飘逸。",
		"marks": ["头、颈和胸黑色，后颈有一块白色大斑", "背、翅和尾羽蓝紫色，尾端白色", "嘴、脚鲜红，尾羽占体长一半以上"],
		"behavior": {"cruise": 0.32, "glide": 0.25, "burst": 0.15, "climb": 0.06, "swoop": 0.12, "perch": 0.10},
		"regions": ["southwest", "yangtze", "south_china", "north_china"], "habitats": ["mountain_forest", "woodland_edge", "valley_stream"], "abundance": {"spring": 1.2, "summer": 1.6, "autumn": 2.6, "winter": 2.2},
		"season_notes": {"spring": "林缘营巢，短距滑翔巡视", "summer": "育雏期，树冠层活跃", "autumn": "家族群集结，长尾滑翔频繁", "winter": "集群在林间游荡，短途飞行增多"},
		"season_behavior": {"spring": {"glide": 1.10, "perch": 1.10}, "autumn": {"glide": 1.25, "climb": 1.20, "burst": 1.10}, "winter": {"burst": 1.15, "cruise": 1.10, "glide": 1.10}},
		"count": 4, "speed": 8.6, "flap_freq": 2.35, "max_bank": 0.55, "perch": true, "small": false,
		"scale_world": 1.0, "scale_showcase": 1.0, "build": "songbird",
		"size": {"length_m": 0.66, "wingspan_m": 0.82},
		"model": {
			"body": Vector3(0.075, 0.075, 0.165), "back": _c(0.17, 0.31, 0.60), "belly": _c(0.75, 0.79, 0.85),
			"head_r": 0.048, "head_col": _c(0.055, 0.065, 0.085), "crown_col": _c(0.06, 0.07, 0.09), "crown_size": Vector3(0.95, 0.55, 0.95),
			"throat_col": _c(0.055, 0.065, 0.085), "bib_col": _c(0.06, 0.07, 0.09),
			"wing_span": 0.41, "wing_chord": 0.135, "chord_tip": 0.55, "wing_sweep": 0.08, "wing_lift": 0.04,
			"wing": _c(0.17, 0.31, 0.60), "wing_rear": _c(0.25, 0.40, 0.70), "wing_tip": _c(0.80, 0.85, 0.92), "wing_tip_start": 0.84,
			"wing_bar": _c(0.30, 0.45, 0.74), "wing_bar_t": Vector2(0.24, 0.44), "wing_bar_c": Vector2(0.2, 0.55),
			"primaries": 7, "primary_spread": 0.95,
			"tail_len": 0.56, "tail_width": 0.085, "tail": _c(0.16, 0.30, 0.62), "tail_tip": _c(0.90, 0.92, 0.95), "feathers": 6, "graduated": 0.30,
			"bill_len": 0.056, "bill_r": 0.014, "bill_col": _c(0.68, 0.18, 0.10), "bill_tip_col": _c(0.55, 0.13, 0.08), "bill_curve": 0.03,
			"leg_len": 0.080, "leg_r": 0.0085, "leg_col": _c(0.66, 0.22, 0.12), "foot_col": _c(0.62, 0.20, 0.11),
			"features": ["blue_magpie_nape", "blue_magpie_black_face", "blue_magpie_long_tail"],
		},
	}
	# ── 西北 ────────────────────────────────────────────────────────────────
	d["whooper_swan"] = {
		"id": "whooper_swan", "name": "大天鹅", "latin": "Cygnus cygnus", "region": "northwest",
		"range": "繁殖于新疆、内蒙古东北部等地，迁徙经西北、华北至长江中下游越冬；西北内陆湖泊与河湾是重要驿站。",
		"habitat": "开阔湖泊、水库、河湾、沼泽与冬小麦田。",
		"summary": "体形硕大的白色天鹅，嘴基黄色并向前延伸成楔形、嘴端黑色。飞行时颈部向前伸直，鼓翼沉稳有力，常排成斜列或 V 字形。",
		"marks": ["全身洁白，颈部修长", "嘴黑色，基部有大块柠檬黄楔形斑", "腿黑色，翼展可达 2.2 米以上"],
		"behavior": {"cruise": 0.34, "glide": 0.24, "burst": 0.18, "climb": 0.14, "call": 0.10},
		"regions": ["northwest", "northeast", "north_china", "tibet", "yangtze"], "habitats": ["lake", "riverbend", "wetland", "farmland"], "abundance": {"spring": 3.2, "summer": 1.2, "autumn": 6.5, "winter": 1.0}, "abundance_overrides": {"northwest": {"autumn": 7.5}, "yangtze": {"winter": 0.8}}, "flock": {"seasons": ["autumn"], "style": "vee", "arm_m": 2.8, "back_m": 4.2, "lead_m": 75.0},
		"season_notes": {"spring": "北迁过境高峰，队列爬升与鸣叫多", "summer": "少量个体在西北湖泊繁殖", "autumn": "南迁过境高峰，成群滑翔集结", "winter": "少数留在未封冻湖湾，活动偏低"},
		"season_behavior": {"spring": {"climb": 1.40, "call": 1.45, "glide": 1.10}, "summer": {"glide": 1.15, "call": 0.80, "climb": 0.90}, "autumn": {"climb": 1.40, "call": 1.40, "burst": 1.05}, "winter": {"cruise": 1.20, "burst": 0.80}},
		"count": 3, "speed": 10.5, "flap_freq": 2.0, "max_bank": 0.38, "perch": false, "small": false,
		"scale_world": 1.0, "scale_showcase": 1.0, "build": "longbird",
		"size": {"length_m": 1.45, "wingspan_m": 2.25},
		"model": {
			"body": Vector3(0.20, 0.205, 0.47), "back": _c(0.96, 0.96, 0.94), "belly": _c(0.89, 0.90, 0.89),
			"wing_span": 1.17, "wing_chord": 0.42, "chord_tip": 0.64, "wing_sweep": 0.07, "wing_lift": 0.035,
			"wing": _c(0.96, 0.96, 0.94), "wing_rear": _c(0.89, 0.90, 0.89), "wing_tip": _c(0.84, 0.86, 0.87), "wing_tip_start": 0.84,
			"wing_bar": _c(0.90, 0.91, 0.90),
			"primaries": 8, "primary_spread": 1.05,
			"tail_len": 0.22, "tail_width": 0.24, "tail": _c(0.93, 0.93, 0.91), "tail_tip": _c(0.85, 0.86, 0.86), "feathers": 8,
			"neck_len": 0.72, "neck_rise": 0.11, "neck_radius": 0.054, "neck_col": _c(0.95, 0.95, 0.93), "neck_s_curve": 0.0,
			"head_r": 0.064, "head_col": _c(0.95, 0.95, 0.93), "crown_col": _c(0.95, 0.95, 0.93), "crown_size": Vector3(0.86, 0.45, 0.86),
			"bill_len": 0.19, "bill_r": 0.034, "bill_col": _c(0.90, 0.72, 0.18), "bill_tip_col": _c(0.085, 0.085, 0.08), "bill_curve": 0.015,
			"leg_len": 0.20, "leg_r": 0.016, "leg_col": _c(0.09, 0.09, 0.09), "foot_col": _c(0.09, 0.09, 0.09),
			"features": ["swan_bill", "eye_white_ring"],
		},
	}
	# ── 青藏高原 ────────────────────────────────────────────────────────────
	d["black_necked_crane"] = {
		"id": "black_necked_crane", "name": "黑颈鹤", "latin": "Grus nigricollis", "region": "tibet",
		"range": "繁殖于青藏高原的湖泊沼泽，云南大山包、会泽和贵州草海等地可越冬；是唯一终生栖居高原的鹤类。",
		"habitat": "高原淡水湖泊、沼泽草甸、河谷与农田休耕地。",
		"summary": "体羽灰白，头颈与飞羽墨黑，眼后有一小块白斑，头顶暗红。飞行时颈腿伸直，常排成“一”字或“人”字队列，鸣声高亢。",
		"marks": ["头颈黑色，眼后白色小斑，头顶暗红", "体羽灰白，飞羽与尾羽黑色", "嘴黄绿色或暗橄榄色，长腿黑色"],
		"behavior": {"cruise": 0.36, "glide": 0.26, "burst": 0.10, "climb": 0.14, "call": 0.14},
		"regions": ["tibet", "southwest"], "habitats": ["alpine_lake", "marsh_meadow", "river_valley"], "abundance": {"spring": 0.7, "summer": 1.4, "autumn": 2.2, "winter": 0.0}, "abundance_overrides": {"southwest": {"winter": 0.9}}, "flock": {"seasons": ["autumn"], "style": "vee", "arm_m": 3.0, "back_m": 4.4, "lead_m": 70.0},
		"season_notes": {"spring": "北迁返回高原，成对活动", "summer": "高原湖沼繁殖，鸣叫与滑翔", "autumn": "南迁前集结，爬升与鸣叫增多", "winter": "已迁往云贵高原越冬，本区不见"},
		"season_behavior": {"spring": {"climb": 1.40, "call": 1.40}, "summer": {"glide": 1.10, "call": 1.05}, "autumn": {"climb": 1.40, "call": 1.45}},
		"count": 3, "speed": 9.2, "flap_freq": 1.72, "max_bank": 0.34, "perch": false, "small": false,
		"scale_world": 1.0, "scale_showcase": 1.0, "build": "longbird",
		"size": {"length_m": 1.38, "wingspan_m": 2.25},
		"model": {
			"body": Vector3(0.145, 0.155, 0.32), "back": _c(0.85, 0.86, 0.85), "belly": _c(0.80, 0.82, 0.82),
			"wing_span": 1.15, "wing_chord": 0.40, "chord_tip": 0.55, "wing_sweep": 0.055, "wing_lift": 0.035,
			"wing": _c(0.85, 0.86, 0.85), "wing_rear": _c(0.72, 0.75, 0.77), "wing_tip": _c(0.06, 0.065, 0.075), "wing_bar": _c(0.18, 0.19, 0.20), "wing_tip_start": 0.42,
			"primaries": 7, "primary_spread": 1.15,
			"tail_len": 0.19, "tail_width": 0.21, "tail": _c(0.065, 0.07, 0.08), "tail_tip": _c(0.05, 0.055, 0.065), "feathers": 8,
			"neck_len": 0.58, "neck_rise": 0.10, "neck_radius": 0.050, "neck_col": _c(0.065, 0.07, 0.08), "neck_s_curve": 0.0,
			"head_r": 0.064, "head_col": _c(0.065, 0.07, 0.08), "crown_col": _c(0.46, 0.09, 0.075), "crown_size": Vector3(0.55, 0.30, 0.68),
			"bill_len": 0.175, "bill_r": 0.023, "bill_col": _c(0.46, 0.44, 0.26), "bill_tip_col": _c(0.32, 0.31, 0.19), "bill_curve": 0.02,
			"leg_len": 0.80, "leg_r": 0.015, "leg_col": _c(0.08, 0.08, 0.085), "foot_col": _c(0.08, 0.08, 0.085),
			"features": ["blackneck_eye_patch", "blackneck_crown"],
		},
	}
	return d

static var _cache: Dictionary = {}

static func all_species() -> Dictionary:
	if _cache.is_empty():
		_cache = build_species()
	return _cache

static func species(id: String) -> Dictionary:
	return all_species().get(id, {})

static func region(id: String) -> Dictionary:
	return REGIONS.get(id, {})

static func region_species_ids(region_id: String) -> Array:
	var out: Array = []
	for sid in SPECIES_ORDER:
		var sp: Dictionary = species(sid)
		var rg = sp.get("regions", [])
		if rg is Array and (rg as Array).has(region_id):
			out.append(sid)
	return out

static func total_count() -> int:
	var n := 0
	for sid in SPECIES_ORDER:
		n += int(species(sid).get("count", 0))
	return n

static func season_key(season: int) -> String:
	return String(SEASON_KEYS[clampi(season, 0, 3)])

static func season_name(season: int) -> String:
	return String(SEASON_NAMES[clampi(season, 0, 3)])

## 物种在该区域的栖息地匹配度：物种栖息地标签有多少比例能在该区域找到。
## 0 表示该区域没有它需要的生境，直接不投放；1 表示完全匹配。
static func habitat_fit(spec: Dictionary, region_id: String) -> float:
	var tags = spec.get("habitats", [])
	var region_tags = (REGIONS.get(region_id, {}) as Dictionary).get("habitats", [])
	if not (tags is Array) or not (region_tags is Array) or (tags as Array).is_empty():
		return 0.0
	var hit := 0
	for t in (tags as Array):
		if (region_tags as Array).has(t):
			hit += 1
	return float(hit) / float((tags as Array).size())

## 某区域某季该物种的期望个体数（泊松 λ）：每季丰度 × 区域生境承载力 × 栖息地匹配度。
static func region_lambda(spec: Dictionary, region_id: String, season: int) -> float:
	var ab = spec.get("abundance", {})
	if not (ab is Dictionary):
		return 0.0
	var key := season_key(season)
	var lam := float((ab as Dictionary).get(key, 0.0))
	var ov = spec.get("abundance_overrides", {})
	if ov is Dictionary:
		var pr = (ov as Dictionary).get(region_id, {})
		if pr is Dictionary and (pr as Dictionary).has(key):
			lam = float((pr as Dictionary)[key])
	if lam <= 0.0:
		return 0.0
	var dens := float((REGIONS.get(region_id, {}) as Dictionary).get("bird_density", 1.0))
	return maxf(0.0, lam * dens * habitat_fit(spec, region_id))

static func _standard_normal(rng: RandomNumberGenerator) -> float:
	var u1 := maxf(rng.randf(), 1e-7)
	var u2 := rng.randf()
	return sqrt(-2.0 * log(u1)) * cos(TAU * u2)

## 泊松抽样：同一 λ 每次抽到的个体数不同，重掷种子后种群组成会变。
static func sample_count(rng: RandomNumberGenerator, lambda: float) -> int:
	if lambda <= 0.0:
		return 0
	if lambda > 24.0:
		return clampi(int(round(lambda + sqrt(lambda) * _standard_normal(rng))), 0, 40)
	var l := exp(-lambda)
	var k := 0
	var q := 1.0
	while true:
		k += 1
		q *= rng.randf()
		if q <= l:
			return k - 1
	return 0

## 某区域某季的完整种群（物种 -> 个体数）。按真实丰度抽样，不再硬编码。
static func region_counts(region_id: String, season: int, rng: RandomNumberGenerator) -> Dictionary:
	var out: Dictionary = {}
	for sid in region_species_ids(region_id):
		out[sid] = sample_count(rng, region_lambda(species(sid), region_id, season))
	return out

## 候鸟秋季编队：该季是否成队飞行（如大天鹅、丹顶鹤、黑颈鹤的“雁阵”）。
static func is_flocking(spec: Dictionary, season: int) -> bool:
	var f = spec.get("flock", {})
	if not (f is Dictionary):
		return false
	var seasons = (f as Dictionary).get("seasons", [])
	return seasons is Array and (seasons as Array).has(season_key(season))

static func flock_style(spec: Dictionary) -> Dictionary:
	var f = spec.get("flock", {})
	return f if f is Dictionary else {}

static func region_season_species(region_id: String, season: int) -> Array:
	var out: Array = []
	for sid in region_species_ids(region_id):
		if region_lambda(species(sid), region_id, season) > 0.0:
			out.append(sid)
	return out

static func season_present_species(season: int) -> Array:
	var out: Array = []
	for sid in SPECIES_ORDER:
		for rid in REGION_ORDER:
			if region_lambda(species(sid), rid, season) > 0.0:
				out.append(sid)
				break
	return out

static func season_note(spec: Dictionary, season: int) -> String:
	var notes = spec.get("season_notes", {})
	if notes is Dictionary:
		return String((notes as Dictionary).get(season_key(season), ""))
	return ""

## 基础 behavior 权重 × 季节通用系数 × 该物种的季节行为修正。
static func season_behavior_multiplier(spec: Dictionary, season: int, key: String) -> float:
	var mult := 1.0
	var prof = SEASON_BEHAVIOR.get(season_key(season), {})
	if prof is Dictionary:
		mult *= float((prof as Dictionary).get(key, 1.0))
	var overrides = spec.get("season_behavior", {})
	if overrides is Dictionary:
		var sp = (overrides as Dictionary).get(season_key(season), {})
		if sp is Dictionary:
			mult *= float((sp as Dictionary).get(key, 1.0))
	return maxf(0.0, mult)

## 晨昏高峰与季节午间修正：夏季正午更偏停歇/少剧烈飞行，冬季正午更适合巡飞觅食。
static func time_activity_multiplier(season: int, hour: float, key: String) -> float:
	var h := fposmod(hour, 24.0)
	if (h >= 5.5 and h <= 8.2) or (h >= 16.8 and h <= 19.4):
		return float(TIME_DAWN_DUSK.get(key, 1.0))
	if h >= 11.0 and h <= 15.0:
		var prof = TIME_MIDDAY.get(season_key(season), {})
		if prof is Dictionary:
			return float((prof as Dictionary).get(key, 1.0))
	return 1.0
