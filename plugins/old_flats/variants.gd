extends RefCounted

# 每行一种楼。复制整行并换唯一 id 可增款。variants 控制同款的独立种子数。
# 层数 2–24，开间 3/5/7（自动适配地基宽度）。阳台按左右对称开间编号，1 为紧邻楼梯间。
# roof: flat 平顶 / tile 双坡 / crown 塔冠 / sheet 铁皮挑檐。
# balcony: glass 封窗 / open 敞开 / mixed 混合。age 旧化强度 0–1.5，其余概率 0–1。
const SEED = 1873
const VARIANTS = 2
const TYPES = [
	{ id="dorm", floors=[4,5], bays=5, color="d4bda4", roof="sheet", columns=true, rows=[], balcony="open", cage=0.09, ac=0.37, age=1.0, lit=0.52 },
	{ id="ochre", floors=[6,7], bays=5, color="dbbd83", roof="flat", rows=[2], balcony="glass", cage=0.72, ac=0.55, age=0.9, lit=0.66 },
	{ id="blue", floors=[4,5], bays=7, color="8cacc7", roof="flat", rows=[1,3], balcony="mixed", cage=0.88, ac=0.28, age=0.46, lit=0.61 },
	{ id="gallery", floors=[5,6], bays=5, color="b4aba0", roof="flat", rows=[1,2], balcony="open", cage=0.18, ac=0.35, age=0.74, lit=0.58 },
	{ id="peach", floors=[5,6], bays=7, color="e1ab92", roof="flat", ribs=true, rows=[], balcony="glass", cage=0.65, ac=0.08, age=1.18, lit=0.35 },
	{ id="tower", floors=[15,19], bays=5, color="e3dfcc", roof="crown", ribs=true, rows=[1], balcony="open", cage=0.02, ac=0.08, age=0.27, lit=0.55 },
	{ id="garden", floors=[5,6], bays=7, color="f4efe1", roof="tile", rows=[1,3], balcony="glass", cage=0.06, ac=0.16, age=0.22, lit=0.63 },
	{ id="patchwork", floors=[6,7], bays=5, color="c7afa3", roof="flat", rows=[1,2], balcony="mixed", stagger=true, cage=0.5, ac=0.72, age=1.04, lit=0.67 },
]
