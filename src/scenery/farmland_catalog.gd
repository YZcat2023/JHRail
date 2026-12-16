class_name FarmlandCatalog
extends RefCounted
## 中国大宗主粮、油料/经济作物与常见露地蔬菜的参数目录。
## stages / bloom / fruit / ripe 均按 [春, 夏, 秋, 冬] 排列：
## stages: 0=收割后裸地/留茬，0.2..0.4=苗期，0.6..0.9=旺长，1=成熟；
## bloom: 花期显花量；fruit: 穗/花盘/荚果/果实可见度；ripe: 成熟枯黄程度。

const SEASON_NAMES := ["春", "夏", "秋", "冬"]

const CROPS := [
	{"id": "rice", "name": "水稻", "group": "主粮", "archetype": "rice", "height": 0.96, "spacing": 0.42, "weight": 16, "row": true, "row_spacing": 0.55, "max_copies": 34, "far_density": 0.16,
		"leaf": [0.24, 0.46, 0.14], "mature": [0.68, 0.53, 0.18], "fruit_color": [0.86, 0.70, 0.31], "flower": [0.86, 0.82, 0.52], "soil": [0.24, 0.19, 0.12],
		"stages": [0.44, 0.88, 1.0, 0.0], "bloom": [0.0, 0.0, 0.0, 0.0], "fruit": [0.12, 0.68, 1.0, 0.0], "ripe": [0.0, 0.22, 1.0, 0.0], "geom": {"blades": 26, "panicles": 10}},
	{"id": "winter_wheat", "name": "冬小麦", "group": "主粮", "archetype": "cereal", "height": 0.92, "spacing": 1.9, "weight": 15, "row": true, "row_spacing": 0.24,
		"leaf": [0.27, 0.49, 0.16], "mature": [0.73, 0.58, 0.23], "fruit_color": [0.82, 0.67, 0.31], "flower": [0.75, 0.72, 0.42], "soil": [0.31, 0.22, 0.15],
		"stages": [0.72, 1.0, 0.28, 0.22], "bloom": [0.35, 0.25, 0.0, 0.0], "fruit": [0.38, 1.0, 0.0, 0.0], "ripe": [0.0, 1.0, 0.0, 0.0], "winter_fallow": 0.18, "geom": {"blades": 12, "ears": 6, "blade_width": 0.032, "lean": 0.42}},
	{"id": "spring_wheat", "name": "春小麦", "group": "主粮", "archetype": "cereal", "height": 0.88, "spacing": 1.85, "weight": 8, "row": true, "row_spacing": 0.24,
		"leaf": [0.28, 0.50, 0.17], "mature": [0.74, 0.59, 0.24], "fruit_color": [0.84, 0.69, 0.32], "flower": [0.76, 0.73, 0.43], "soil": [0.33, 0.24, 0.16],
		"stages": [0.34, 1.0, 0.0, 0.0], "bloom": [0.0, 0.3, 0.0, 0.0], "fruit": [0.05, 1.0, 0.0, 0.0], "ripe": [0.0, 1.0, 0.0, 0.0], "geom": {"blades": 11, "ears": 6, "blade_width": 0.032, "lean": 0.40}},
	{"id": "barley", "name": "大麦", "group": "主粮", "archetype": "cereal", "height": 0.82, "spacing": 1.8, "weight": 5, "row": true, "row_spacing": 0.24,
		"leaf": [0.29, 0.52, 0.19], "mature": [0.75, 0.62, 0.29], "fruit_color": [0.84, 0.72, 0.39], "flower": [0.78, 0.75, 0.48], "soil": [0.35, 0.26, 0.18],
		"stages": [0.48, 1.0, 0.0, 0.0], "bloom": [0.15, 0.3, 0.0, 0.0], "fruit": [0.12, 1.0, 0.0, 0.0], "ripe": [0.0, 1.0, 0.0, 0.0], "geom": {"blades": 10, "ears": 6, "blade_width": 0.035, "lean": 0.46, "awn": 0.18}},
	{"id": "corn", "name": "玉米", "group": "主粮", "archetype": "corn", "height": 2.25, "spacing": 2.3, "weight": 16, "row": true, "row_spacing": 0.55,
		"leaf": [0.20, 0.43, 0.14], "mature": [0.62, 0.50, 0.20], "fruit_color": [0.88, 0.68, 0.24], "flower": [0.76, 0.67, 0.32], "soil": [0.31, 0.22, 0.14],
		"stages": [0.30, 0.95, 1.0, 0.0], "bloom": [0.0, 0.7, 0.1, 0.0], "fruit": [0.04, 0.82, 1.0, 0.0], "ripe": [0.0, 0.22, 1.0, 0.0], "geom": {"leaves": 9, "ears": 2}},
	{"id": "sorghum", "name": "高粱", "group": "主粮", "archetype": "sorghum", "height": 2.0, "spacing": 2.2, "weight": 4, "row": true, "row_spacing": 0.55,
		"leaf": [0.27, 0.47, 0.18], "mature": [0.63, 0.46, 0.20], "fruit_color": [0.66, 0.24, 0.12], "flower": [0.68, 0.28, 0.15], "soil": [0.34, 0.23, 0.15],
		"stages": [0.25, 0.9, 1.0, 0.0], "bloom": [0.0, 0.65, 0.1, 0.0], "fruit": [0.04, 0.75, 1.0, 0.0], "ripe": [0.0, 0.2, 1.0, 0.0], "geom": {"leaves": 8, "panicles": 5}},
	{"id": "millet", "name": "谷子", "group": "主粮", "archetype": "cereal", "height": 0.88, "spacing": 1.65, "weight": 4, "row": true, "row_spacing": 0.35,
		"leaf": [0.30, 0.50, 0.18], "mature": [0.72, 0.58, 0.24], "fruit_color": [0.86, 0.67, 0.24], "flower": [0.80, 0.70, 0.36], "soil": [0.36, 0.27, 0.17],
		"stages": [0.25, 0.96, 1.0, 0.0], "bloom": [0.0, 0.5, 0.1, 0.0], "fruit": [0.04, 0.82, 1.0, 0.0], "ripe": [0.0, 0.15, 1.0, 0.0], "geom": {"blades": 11, "ears": 7, "blade_width": 0.03, "lean": 0.36, "plume": 0.25}},
	{"id": "buckwheat", "name": "荞麦", "group": "主粮", "archetype": "bush", "height": 0.72, "spacing": 1.8, "weight": 3, "row": false, "row_spacing": 0.35,
		"leaf": [0.28, 0.50, 0.20], "mature": [0.58, 0.44, 0.22], "fruit_color": [0.52, 0.38, 0.23], "flower": [0.86, 0.82, 0.72], "soil": [0.34, 0.26, 0.18],
		"stages": [0.20, 0.86, 0.96, 0.0], "bloom": [0.0, 0.45, 0.85, 0.0], "fruit": [0.0, 0.45, 1.0, 0.0], "ripe": [0.0, 0.15, 1.0, 0.0], "geom": {"height": 0.7, "leaves": 28, "leaf_len": 0.13, "leaf_w": 0.09, "fruit_r": 0.018, "fruits": 18, "fruit_shape": 1}},
	{"id": "soybean", "name": "大豆", "group": "主粮/油料", "archetype": "legume", "height": 0.68, "spacing": 1.65, "weight": 11, "row": true, "row_spacing": 0.38,
		"leaf": [0.26, 0.49, 0.17], "mature": [0.63, 0.50, 0.22], "fruit_color": [0.70, 0.57, 0.28], "flower": [0.78, 0.74, 0.55], "soil": [0.31, 0.22, 0.15],
		"stages": [0.28, 0.90, 0.98, 0.0], "bloom": [0.0, 0.55, 0.0, 0.0], "fruit": [0.0, 0.52, 1.0, 0.0], "ripe": [0.0, 0.12, 1.0, 0.0], "geom": {"height": 0.65, "leaves": 32, "leaf_len": 0.12, "leaf_w": 0.075, "pods": 12, "fruit_r": 0.022}},
	{"id": "peanut", "name": "花生", "group": "油料", "archetype": "legume", "height": 0.48, "spacing": 1.35, "weight": 7, "row": true, "row_spacing": 0.34,
		"leaf": [0.28, 0.52, 0.17], "mature": [0.55, 0.48, 0.22], "fruit_color": [0.76, 0.63, 0.35], "flower": [0.92, 0.76, 0.20], "soil": [0.42, 0.31, 0.19],
		"stages": [0.25, 0.86, 0.98, 0.0], "bloom": [0.0, 0.55, 0.0, 0.0], "fruit": [0.0, 0.42, 1.0, 0.0], "ripe": [0.0, 0.1, 1.0, 0.0], "geom": {"height": 0.42, "leaves": 26, "leaf_len": 0.085, "leaf_w": 0.07, "pods": 9, "fruit_r": 0.02}},
	{"id": "potato", "name": "马铃薯", "group": "主粮/蔬菜", "archetype": "potato", "height": 0.58, "spacing": 1.4, "weight": 8, "row": true, "row_spacing": 0.55,
		"leaf": [0.25, 0.49, 0.18], "mature": [0.54, 0.46, 0.23], "fruit_color": [0.74, 0.58, 0.34], "flower": [0.82, 0.80, 0.90], "soil": [0.31, 0.22, 0.15],
		"stages": [0.30, 0.86, 1.0, 0.0], "bloom": [0.0, 0.55, 0.0, 0.0], "fruit": [0.12, 0.6, 1.0, 0.0], "ripe": [0.0, 0.1, 1.0, 0.0], "geom": {"height": 0.56, "leaves": 30, "flowers": 7}},
	{"id": "sweetpotato", "name": "甘薯", "group": "主粮", "archetype": "sweetpotato", "height": 0.38, "spacing": 1.55, "weight": 7, "row": true, "row_spacing": 0.62,
		"leaf": [0.24, 0.49, 0.16], "mature": [0.48, 0.43, 0.19], "fruit_color": [0.72, 0.42, 0.25], "flower": [0.82, 0.63, 0.72], "soil": [0.34, 0.24, 0.15],
		"stages": [0.25, 0.86, 1.0, 0.0], "bloom": [0.0, 0.15, 0.0, 0.0], "fruit": [0.0, 0.25, 0.9, 0.0], "ripe": [0.0, 0.08, 1.0, 0.0], "geom": {"vines": 6, "leaves": 9}},
	{"id": "rapeseed", "name": "油菜", "group": "油料", "archetype": "rapeseed", "height": 1.42, "spacing": 2.05, "weight": 13, "row": true, "row_spacing": 0.45,
		"leaf": [0.24, 0.46, 0.14], "mature": [0.58, 0.48, 0.19], "fruit_color": [0.69, 0.60, 0.27], "flower": [0.98, 0.78, 0.05], "soil": [0.35, 0.25, 0.16],
		"stages": [1.0, 0.9, 0.28, 0.22], "bloom": [1.0, 0.0, 0.0, 0.0], "fruit": [0.04, 1.0, 0.04, 0.0], "ripe": [0.0, 0.95, 0.0, 0.0], "winter_fallow": 0.2, "geom": {"height": 1.42, "branches": 5}},
	{"id": "cotton", "name": "棉花", "group": "经济作物", "archetype": "bush", "height": 1.25, "spacing": 2.05, "weight": 7, "row": true, "row_spacing": 0.65,
		"leaf": [0.25, 0.45, 0.18], "mature": [0.48, 0.40, 0.23], "fruit_color": [0.92, 0.90, 0.82], "flower": [0.90, 0.78, 0.36], "soil": [0.32, 0.23, 0.16],
		"stages": [0.18, 0.9, 1.0, 0.0], "bloom": [0.0, 0.65, 0.2, 0.0], "fruit": [0.0, 0.28, 1.0, 0.0], "ripe": [0.0, 0.05, 1.0, 0.0], "geom": {"height": 1.18, "leaves": 34, "leaf_len": 0.16, "leaf_w": 0.13, "fruit_r": 0.055, "fruits": 13, "fruit_shape": 1}},
	{"id": "sugarcane", "name": "甘蔗", "group": "经济作物", "archetype": "sugarcane", "height": 2.35, "spacing": 2.2, "weight": 5, "row": true, "row_spacing": 0.95,
		"leaf": [0.27, 0.51, 0.17], "mature": [0.66, 0.55, 0.25], "fruit_color": [0.59, 0.45, 0.24], "flower": [0.84, 0.80, 0.62], "soil": [0.31, 0.22, 0.14],
		"stages": [0.45, 0.95, 1.0, 0.0], "bloom": [0.0, 0.0, 0.2, 0.0], "fruit": [0.0, 0.0, 0.0, 0.0], "ripe": [0.0, 0.15, 0.85, 0.0], "geom": {"stalks": 6, "height": 2.25, "leaves": 7}},
	{"id": "napa", "name": "大白菜", "group": "蔬菜", "archetype": "broadleaf", "height": 0.52, "spacing": 1.15, "weight": 9, "row": true, "row_spacing": 0.55,
		"leaf": [0.34, 0.57, 0.20], "mature": [0.70, 0.72, 0.37], "fruit_color": [0.92, 0.88, 0.64], "flower": [0.88, 0.80, 0.20], "soil": [0.34, 0.24, 0.15],
		"stages": [0.55, 0.35, 0.90, 0.80], "bloom": [0.0, 0.0, 0.0, 0.0], "fruit": [0.0, 0.0, 0.75, 1.0], "ripe": [0.0, 0.0, 0.1, 0.25], "winter_fallow": 0.28, "geom": {"leaves": 13, "len": 0.44, "width": 0.22, "rise": 0.62, "cup": 0.12, "core": 1, "core_r": 0.15, "core_h": 0.24}},
	{"id": "cabbage", "name": "结球甘蓝", "group": "蔬菜", "archetype": "broadleaf", "height": 0.48, "spacing": 1.15, "weight": 9, "row": true, "row_spacing": 0.55,
		"leaf": [0.22, 0.42, 0.25], "mature": [0.42, 0.56, 0.34], "fruit_color": [0.48, 0.65, 0.40], "flower": [0.90, 0.82, 0.28], "soil": [0.32, 0.23, 0.15],
		"stages": [0.50, 0.35, 0.92, 0.86], "bloom": [0.0, 0.0, 0.0, 0.0], "fruit": [0.1, 0.1, 0.8, 1.0], "ripe": [0.0, 0.0, 0.05, 0.1], "winter_fallow": 0.28, "geom": {"leaves": 15, "len": 0.42, "width": 0.34, "rise": 0.42, "cup": 0.18, "core": 1, "core_r": 0.20, "core_h": 0.18}},
	{"id": "bokchoy", "name": "小白菜", "group": "蔬菜", "archetype": "broadleaf", "height": 0.36, "spacing": 0.9, "weight": 8, "row": true, "row_spacing": 0.38,
		"leaf": [0.28, 0.53, 0.18], "mature": [0.45, 0.62, 0.25], "fruit_color": [0.82, 0.86, 0.58], "flower": [0.92, 0.82, 0.22], "soil": [0.35, 0.25, 0.16],
		"stages": [0.68, 0.55, 0.86, 0.48], "bloom": [0.0, 0.0, 0.0, 0.0], "fruit": [0.2, 0.2, 0.8, 0.7], "ripe": [0.0, 0.0, 0.0, 0.0], "winter_fallow": 0.2, "geom": {"leaves": 11, "len": 0.30, "width": 0.15, "rise": 0.58, "cup": 0.10, "core": 1, "core_r": 0.07, "core_h": 0.14}},
	{"id": "spinach", "name": "菠菜", "group": "蔬菜", "archetype": "broadleaf", "height": 0.26, "spacing": 0.72, "weight": 7, "row": true, "row_spacing": 0.28,
		"leaf": [0.20, 0.45, 0.16], "mature": [0.35, 0.57, 0.23], "fruit_color": [0.45, 0.61, 0.31], "flower": [0.72, 0.68, 0.42], "soil": [0.35, 0.25, 0.16],
		"stages": [0.68, 0.45, 0.85, 0.42], "bloom": [0.0, 0.0, 0.0, 0.0], "fruit": [0.0, 0.0, 0.2, 0.0], "ripe": [0.0, 0.0, 0.0, 0.0], "winter_fallow": 0.12, "geom": {"leaves": 12, "len": 0.19, "width": 0.095, "rise": 0.46, "cup": 0.08, "core": 0}},
	{"id": "lettuce", "name": "生菜", "group": "蔬菜", "archetype": "broadleaf", "height": 0.32, "spacing": 0.95, "weight": 7, "row": true, "row_spacing": 0.40,
		"leaf": [0.35, 0.64, 0.22], "mature": [0.52, 0.70, 0.31], "fruit_color": [0.68, 0.80, 0.46], "flower": [0.90, 0.83, 0.35], "soil": [0.37, 0.27, 0.17],
		"stages": [0.62, 0.48, 0.86, 0.32], "bloom": [0.0, 0.0, 0.0, 0.0], "fruit": [0.25, 0.15, 0.75, 0.2], "ripe": [0.0, 0.0, 0.0, 0.0], "winter_fallow": 0.1, "geom": {"leaves": 15, "len": 0.27, "width": 0.22, "rise": 0.40, "cup": 0.13, "core": 1, "core_r": 0.10, "core_h": 0.12}},
	{"id": "celery", "name": "芹菜", "group": "蔬菜", "archetype": "broadleaf", "height": 0.56, "spacing": 0.9, "weight": 6, "row": true, "row_spacing": 0.32,
		"leaf": [0.25, 0.52, 0.17], "mature": [0.48, 0.66, 0.27], "fruit_color": [0.58, 0.72, 0.33], "flower": [0.80, 0.76, 0.55], "soil": [0.33, 0.24, 0.16],
		"stages": [0.58, 0.76, 0.9, 0.35], "bloom": [0.0, 0.0, 0.0, 0.0], "fruit": [0.35, 0.45, 0.8, 0.1], "ripe": [0.0, 0.0, 0.0, 0.0], "winter_fallow": 0.1, "geom": {"leaves": 13, "len": 0.34, "width": 0.075, "rise": 0.72, "cup": 0.04, "core": 0}},
	{"id": "tomato", "name": "番茄", "group": "蔬菜", "archetype": "bush", "height": 1.05, "spacing": 1.55, "weight": 10, "row": true, "row_spacing": 0.62,
		"leaf": [0.22, 0.46, 0.15], "mature": [0.41, 0.46, 0.21], "fruit_color": [0.83, 0.16, 0.07], "flower": [0.96, 0.82, 0.18], "soil": [0.34, 0.24, 0.15],
		"stages": [0.34, 0.95, 1.0, 0.0], "bloom": [0.0, 0.78, 0.2, 0.0], "fruit": [0.0, 0.62, 1.0, 0.0], "ripe": [0.0, 0.2, 1.0, 0.0], "geom": {"height": 1.02, "leaves": 38, "leaf_len": 0.14, "leaf_w": 0.095, "fruit_r": 0.056, "fruits": 12, "fruit_shape": 0}},
	{"id": "cucumber", "name": "黄瓜", "group": "蔬菜", "archetype": "vine", "height": 1.42, "spacing": 1.5, "weight": 9, "row": true, "row_spacing": 0.65,
		"leaf": [0.24, 0.49, 0.15], "mature": [0.42, 0.52, 0.20], "fruit_color": [0.15, 0.36, 0.09], "flower": [0.97, 0.84, 0.12], "soil": [0.33, 0.23, 0.14],
		"stages": [0.30, 0.95, 0.88, 0.0], "bloom": [0.0, 0.88, 0.2, 0.0], "fruit": [0.0, 0.68, 1.0, 0.0], "ripe": [0.0, 0.08, 0.7, 0.0], "geom": {"trellis": 1, "height": 1.38, "leaves": 30, "leaf_len": 0.19, "leaf_w": 0.18, "fruit_len": 0.25, "fruit_r": 0.036, "fruits": 6}},
	{"id": "eggplant", "name": "茄子", "group": "蔬菜", "archetype": "bush", "height": 0.98, "spacing": 1.55, "weight": 9, "row": true, "row_spacing": 0.62,
		"leaf": [0.24, 0.44, 0.18], "mature": [0.43, 0.43, 0.22], "fruit_color": [0.24, 0.10, 0.34], "flower": [0.68, 0.49, 0.78], "soil": [0.33, 0.23, 0.15],
		"stages": [0.30, 0.92, 1.0, 0.0], "bloom": [0.0, 0.72, 0.22, 0.0], "fruit": [0.0, 0.55, 1.0, 0.0], "ripe": [0.0, 0.08, 0.85, 0.0], "geom": {"height": 0.94, "leaves": 34, "leaf_len": 0.19, "leaf_w": 0.13, "fruit_r": 0.065, "fruits": 8, "fruit_shape": 2}},
	{"id": "pepper", "name": "辣椒", "group": "蔬菜", "archetype": "bush", "height": 0.72, "spacing": 1.35, "weight": 9, "row": true, "row_spacing": 0.52,
		"leaf": [0.24, 0.47, 0.16], "mature": [0.43, 0.48, 0.21], "fruit_color": [0.82, 0.13, 0.05], "flower": [0.94, 0.91, 0.80], "soil": [0.34, 0.24, 0.15],
		"stages": [0.28, 0.92, 1.0, 0.0], "bloom": [0.0, 0.76, 0.2, 0.0], "fruit": [0.0, 0.58, 1.0, 0.0], "ripe": [0.0, 0.1, 0.82, 0.0], "geom": {"height": 0.68, "leaves": 32, "leaf_len": 0.115, "leaf_w": 0.075, "fruit_r": 0.038, "fruits": 13, "fruit_shape": 2}},
	{"id": "cowpea", "name": "豇豆", "group": "蔬菜", "archetype": "vine", "height": 1.55, "spacing": 1.45, "weight": 7, "row": true, "row_spacing": 0.65,
		"leaf": [0.25, 0.50, 0.16], "mature": [0.43, 0.49, 0.22], "fruit_color": [0.62, 0.66, 0.31], "flower": [0.67, 0.55, 0.78], "soil": [0.34, 0.24, 0.15],
		"stages": [0.26, 0.94, 0.92, 0.0], "bloom": [0.0, 0.82, 0.2, 0.0], "fruit": [0.0, 0.64, 1.0, 0.0], "ripe": [0.0, 0.1, 0.85, 0.0], "geom": {"trellis": 1, "height": 1.5, "leaves": 34, "leaf_len": 0.115, "leaf_w": 0.085, "fruit_len": 0.34, "fruit_r": 0.022, "fruits": 8}},
	{"id": "radish", "name": "白萝卜", "group": "蔬菜", "archetype": "root", "height": 0.40, "spacing": 1.05, "weight": 7, "row": true, "row_spacing": 0.48,
		"leaf": [0.25, 0.51, 0.16], "mature": [0.44, 0.55, 0.22], "fruit_color": [0.84, 0.84, 0.76], "flower": [0.88, 0.82, 0.35], "soil": [0.35, 0.25, 0.16],
		"stages": [0.48, 0.32, 0.94, 0.50], "bloom": [0.0, 0.0, 0.0, 0.0], "fruit": [0.3, 0.15, 1.0, 0.5], "ripe": [0.0, 0.0, 0.0, 0.0], "winter_fallow": 0.12, "geom": {"leaves": 10, "len": 0.32, "width": 0.11, "rise": 0.62, "root_r": 0.075, "root_h": 0.10}},
	{"id": "carrot", "name": "胡萝卜", "group": "蔬菜", "archetype": "root", "height": 0.34, "spacing": 0.9, "weight": 8, "row": true, "row_spacing": 0.28,
		"leaf": [0.24, 0.49, 0.15], "mature": [0.44, 0.55, 0.22], "fruit_color": [0.90, 0.42, 0.08], "flower": [0.90, 0.84, 0.45], "soil": [0.39, 0.28, 0.17],
		"stages": [0.45, 0.35, 0.95, 0.48], "bloom": [0.0, 0.0, 0.0, 0.0], "fruit": [0.25, 0.15, 1.0, 0.45], "ripe": [0.0, 0.0, 0.0, 0.0], "winter_fallow": 0.12, "geom": {"leaves": 11, "len": 0.27, "width": 0.072, "rise": 0.66, "root_r": 0.045, "root_h": 0.055}},
	{"id": "onion", "name": "洋葱", "group": "蔬菜", "archetype": "allium", "height": 0.46, "spacing": 0.9, "weight": 6, "row": true, "row_spacing": 0.30,
		"leaf": [0.28, 0.51, 0.18], "mature": [0.63, 0.54, 0.24], "fruit_color": [0.79, 0.58, 0.28], "flower": [0.84, 0.82, 0.72], "soil": [0.35, 0.25, 0.16],
		"stages": [0.56, 0.40, 0.94, 0.48], "bloom": [0.0, 0.0, 0.0, 0.0], "fruit": [0.3, 0.2, 1.0, 0.45], "ripe": [0.0, 0.0, 0.15, 0.0], "winter_fallow": 0.12, "geom": {"blades": 8, "radius": 0.075, "bulb": 1, "blade_w": 0.028}},
	{"id": "garlic", "name": "大蒜", "group": "蔬菜", "archetype": "allium", "height": 0.50, "spacing": 0.78, "weight": 7, "row": true, "row_spacing": 0.24,
		"leaf": [0.25, 0.48, 0.18], "mature": [0.62, 0.54, 0.26], "fruit_color": [0.86, 0.83, 0.70], "flower": [0.80, 0.76, 0.62], "soil": [0.34, 0.24, 0.15],
		"stages": [0.72, 0.30, 0.22, 0.64], "bloom": [0.0, 0.0, 0.0, 0.0], "fruit": [0.35, 0.65, 0.2, 0.48], "ripe": [0.0, 0.2, 0.0, 0.0], "winter_fallow": 0.2, "geom": {"blades": 7, "radius": 0.048, "bulb": 1, "blade_w": 0.02}},
	{"id": "scallion", "name": "大葱", "group": "蔬菜", "archetype": "allium", "height": 0.68, "spacing": 0.82, "weight": 7, "row": true, "row_spacing": 0.30,
		"leaf": [0.24, 0.47, 0.16], "mature": [0.43, 0.56, 0.22], "fruit_color": [0.88, 0.89, 0.78], "flower": [0.84, 0.83, 0.72], "soil": [0.33, 0.23, 0.14],
		"stages": [0.66, 0.82, 0.90, 0.64], "bloom": [0.0, 0.0, 0.0, 0.0], "fruit": [0.35, 0.5, 0.6, 0.5], "ripe": [0.0, 0.0, 0.0, 0.0], "winter_fallow": 0.18, "geom": {"blades": 7, "radius": 0.03, "bulb": 0, "blade_w": 0.028, "height": 0.66}},
	{"id": "watermelon", "name": "西瓜", "group": "蔬菜", "archetype": "vine", "height": 0.36, "spacing": 1.7, "weight": 8, "row": false, "row_spacing": 1.1,
		"leaf": [0.22, 0.48, 0.15], "mature": [0.43, 0.50, 0.20], "fruit_color": [0.16, 0.38, 0.11], "flower": [0.98, 0.83, 0.12], "soil": [0.37, 0.26, 0.16],
		"stages": [0.25, 0.95, 0.90, 0.0], "bloom": [0.0, 0.72, 0.1, 0.0], "fruit": [0.0, 0.58, 1.0, 0.0], "ripe": [0.0, 0.08, 0.85, 0.0], "geom": {"trellis": 0, "leaves": 22, "leaf_len": 0.24, "leaf_w": 0.23, "fruit_r": 0.17, "fruits": 3}},
	{"id": "pumpkin", "name": "南瓜", "group": "蔬菜", "archetype": "vine", "height": 0.42, "spacing": 1.8, "weight": 7, "row": false, "row_spacing": 1.1,
		"leaf": [0.24, 0.47, 0.15], "mature": [0.55, 0.43, 0.20], "fruit_color": [0.86, 0.43, 0.08], "flower": [0.98, 0.72, 0.08], "soil": [0.34, 0.24, 0.15],
		"stages": [0.22, 0.90, 1.0, 0.0], "bloom": [0.0, 0.65, 0.1, 0.0], "fruit": [0.0, 0.46, 1.0, 0.0], "ripe": [0.0, 0.05, 0.9, 0.0], "geom": {"trellis": 0, "leaves": 20, "leaf_len": 0.26, "leaf_w": 0.25, "fruit_r": 0.15, "fruits": 3, "squash": 1}},
	{"id": "taro", "name": "芋头", "group": "蔬菜", "archetype": "taro", "height": 1.12, "spacing": 1.45, "weight": 5, "row": true, "row_spacing": 0.62,
		"leaf": [0.21, 0.46, 0.17], "mature": [0.47, 0.51, 0.22], "fruit_color": [0.56, 0.39, 0.25], "flower": [0.86, 0.80, 0.45], "soil": [0.28, 0.22, 0.15],
		"stages": [0.25, 0.86, 1.0, 0.0], "bloom": [0.0, 0.0, 0.0, 0.0], "fruit": [0.0, 0.3, 0.9, 0.0], "ripe": [0.0, 0.05, 0.7, 0.0], "geom": {"leaves": 7, "height": 1.1}},
	{"id": "lotus", "name": "莲藕", "group": "水生蔬菜", "archetype": "lotus", "height": 1.15, "spacing": 2.15, "weight": 4, "row": false, "row_spacing": 1.5,
		"leaf": [0.22, 0.48, 0.20], "mature": [0.48, 0.44, 0.22], "fruit_color": [0.72, 0.61, 0.35], "flower": [0.93, 0.54, 0.65], "soil": [0.19, 0.17, 0.12],
		"stages": [0.34, 0.90, 0.95, 0.0], "bloom": [0.1, 0.9, 0.25, 0.0], "fruit": [0.0, 0.35, 0.9, 0.0], "ripe": [0.0, 0.0, 0.8, 0.0], "geom": {"leaves": 6, "height": 1.12}},
]

## 水稻是唯一按「区域 × 播种方式 × 季节」排程的作物（其余作物仍用自身 stages）：
## - north 华北/东北一季稻：春 分蘖青绿 → 夏 抽穗灌浆挂穗 → 秋 金黄成熟 → 冬 收割后泡田（未播种即水面）；
## - south 华南双季稻：春 早稻青绿 → 夏 早稻金黄挂穗 → 秋 晚稻抽穗挂穗（青黄） → 冬 泡田水面；
## - transplant 育秧移栽（成行成穴、整齐） / direct 直播撒播（株位散乱、分蘖略晚）。
const RICE_REGIONS := {
	"north": {
		"name": "华北一季稻",
		"stages": [0.40, 0.90, 1.0, 0.0],
		"bloom": [0.0, 0.0, 0.0, 0.0],
		"fruit": [0.05, 1.0, 1.0, 0.0],
		"ripe": [0.0, 0.24, 1.0, 0.0],
	},
	"south": {
		"name": "华南双季稻",
		"stages": [0.46, 1.0, 0.86, 0.0],
		"bloom": [0.0, 0.0, 0.0, 0.0],
		"fruit": [0.08, 1.0, 1.0, 0.0],
		"ripe": [0.0, 0.94, 0.26, 0.0],
	},
}

const RICE_METHODS := ["transplant", "direct"]

static func rice_region(region: String) -> Dictionary:
	return RICE_REGIONS.get(region, RICE_REGIONS["north"])

static func rice_phase(region: String, method: String, season: int, key: String) -> float:
	var reg := rice_region(region)
	var v := season_value(reg, key, season)
	if key == "stages" and method == "direct" and v > 0.02 and clampi(season, 0, 3) != 3:
		v = clampf(v * 0.94 + 0.015, 0.0, 1.0)
	return v

static func count() -> int:
	return CROPS.size()

static func by_id(id: String) -> Dictionary:
	for c in CROPS:
		if String(c["id"]) == id:
			return c
	return CROPS[0]

static func index_of(id: String) -> int:
	for i in CROPS.size():
		if String(CROPS[i]["id"]) == id:
			return i
	return 0

static func color3(v: Variant, fallback: Color = Color.WHITE) -> Color:
	if v is Array and (v as Array).size() >= 3:
		return Color(float(v[0]), float(v[1]), float(v[2]), 1.0)
	return fallback

static func season_value(crop: Dictionary, key: String, season: int) -> float:
	var arr: Array = crop.get(key, [])
	if arr.is_empty():
		return 0.0
	return float(arr[clampi(season, 0, arr.size() - 1)])

static func is_paddy(crop: Dictionary) -> bool:
	var a := String(crop.get("archetype", ""))
	return a == "rice" or a == "lotus"
