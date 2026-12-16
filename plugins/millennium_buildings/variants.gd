extends RefCounted

# 千禧年老建筑：每行一种楼。复制整行并换唯一 id 可增款。
# age 旧化强度 0–1.5，lit 夜間亮灯概率 0–1，curtain 窗帘概率 0–1，panel 幕墙分格（米）。
const SEED = 2087
const VARIANTS = 1
const TYPES = [
	{ id="cinema", name="老影剧院", age=0.98, lit=0.45, curtain=0.30 },
	{ id="civic", name="机关办公楼", age=0.92, lit=0.50, curtain=0.38 },
	{ id="tile_corner", name="白瓷砖玻璃角楼", age=0.60, lit=0.52, curtain_age=0.45 },
	{ id="round_crown", name="圆冠粉白楼", age=1.02, lit=0.42, curtain=0.32 },
	{ id="brick_walkup", name="红砖玻璃阳台楼", age=1.10, lit=0.60, curtain=0.42 },
	{ id="telecom", name="电信白塔", age=0.42, lit=0.55, curtain_age=0.40, panel=Vector2(1.05,1.45) },
	{ id="bay_apartments", name="灰混凝土凸窗公寓", age=1.25, lit=0.66, curtain=0.34 },
	{ id="spiral_tower", name="米色螺旋外廊高楼", age=0.72, lit=0.50, curtain=0.36 },
]
