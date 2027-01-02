extends SceneTree
func _initialize() -> void:
	var bytes := FileAccess.get_file_as_bytes("res://assets/branding/jhrail_logo.svg")
	var img := Image.new()
	var err := img.load_svg_from_buffer(bytes, 1.0)
	if err != OK:
		print("[icon] svg load failed: ", err)
		quit()
		return
	print("[icon] svg=", img.get_width(), "x", img.get_height())
	var size := 512
	var target_w := 300
	var ratio := float(img.get_height()) / float(img.get_width())
	img.convert(Image.FORMAT_RGBA8)
	img.resize(target_w, int(round(target_w * ratio)), Image.INTERPOLATE_LANCZOS)
	var canvas := Image.create(size, size, false, Image.FORMAT_RGBA8)
	canvas.fill(Color(1, 1, 1, 1))
	canvas.blit_rect(img, Rect2i(0, 0, img.get_width(), img.get_height()),
			Vector2i((size - img.get_width()) / 2, (size - img.get_height()) / 2))
	var out := "res://assets/branding/jhrail_icon_512.png"
	print("[icon] save ", canvas.save_png(out), " -> ", out)
	quit()
