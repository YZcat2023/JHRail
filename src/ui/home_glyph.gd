extends RefCounted
## 首页大图标共用 48 格画布，坐标直接落到内容层，随卡片一起做顶点透视。
## 所有状态只绘制一层纯白图形，悬停和选中由底下的玻璃控件处理。

var canvas: CanvasItem
var grid: Transform2D
var unit: float

func _init(target: CanvasItem, center: Vector2, side: float) -> void:
	canvas = target
	unit = side / 48.0
	grid = Transform2D(Vector2.RIGHT * unit, Vector2.DOWN * unit, center - Vector2.ONE * side * 0.5)

func _stroke(points: PackedVector2Array, width: float = 2.2) -> void:
	canvas.draw_polyline(grid * points, Color.WHITE, width * unit, true)

func _bar(y: float, half_width: float, width: float = 2.2) -> void:
	_stroke([Vector2(24 - half_width, y), Vector2(24 + half_width, y)], width)

func paint(kind: String) -> void:
	match kind:
		"route":
			# 近端轨距和枕距同步展开，枕木两端伸出钢轨。
			for sign_x in [-1, 1]:
				_stroke([Vector2(24 + sign_x * 6, 5), Vector2(24 + sign_x * 16, 43)], 2.8)
			for y in [8, 13, 19, 27, 37]:
				var t := (float(y) - 5.0) / 38.0
				_bar(y, lerpf(9.5, 21.5, t), lerpf(1.8, 2.8, t))
		"train":
			# 电力机车正立面。受电弓、双幅风挡、腰线和轨脚沿中轴展开。
			_bar(3, 8, 1.9)
			_stroke([Vector2(16, 10), Vector2(21, 3), Vector2(27, 3), Vector2(32, 10)], 1.8)
			_stroke([Vector2(9, 34), Vector2(9, 16), Vector2(12, 11), Vector2(16, 10),
				Vector2(32, 10), Vector2(36, 11), Vector2(39, 16), Vector2(39, 34),
				Vector2(36, 37), Vector2(12, 37), Vector2(9, 34)], 2.5)
			_bar(25, 15)
			for sign_x in [-1, 1]:
				var x := float(sign_x)
				canvas.draw_rect(Rect2(grid * Vector2(24 + 6 * x - 4.8, 15), Vector2(9.6, 6.4) * unit), Color.WHITE)
				canvas.draw_circle(grid * Vector2(24 + 10 * x, 31), 1.9 * unit, Color.WHITE, true, -1, true)
				_stroke([Vector2(24 + 9 * x, 37), Vector2(24 + 15 * x, 45)], 2.5)
			_bar(42, 13, 1.9)
		"folder":
			# 水平底边、折角标签与前后两层夹面。
			_stroke([Vector2(4, 38), Vector2(4, 9), Vector2(5, 8), Vector2(18, 8),
				Vector2(23, 13), Vector2(41, 13), Vector2(42, 14), Vector2(42, 20)], 2.5)
			_stroke([Vector2(4, 38), Vector2(8, 20), Vector2(45, 20), Vector2(41, 39),
				Vector2(5, 39), Vector2(4, 38)], 2.5)
		"network":
			# 经纬线只画可见半球，纬线端点由圆方程确定。
			var center := grid * Vector2(24, 24)
			canvas.draw_arc(center, 19 * unit, 0, TAU, 96, Color.WHITE, 2.5 * unit, true)
			var meridian := PackedVector2Array()
			for i in 97:
				var theta := TAU * i / 96.0
				meridian.append(Vector2(24 + 9 * cos(theta), 24 + 19 * sin(theta)))
			_stroke(meridian, 1.9)
			for dy in [-9, 0, 9]:
				_bar(24 + dy, sqrt(19 * 19 - dy * dy), 1.9)
