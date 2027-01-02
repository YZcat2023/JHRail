extends SceneTree
## 探针：进「设置」页（画质卡所在页），按抗锯齿那一排按钮，读回 aa_mode 与视口真实 AA 状态。

func _initialize() -> void:
	_run.call_deferred()

func _frames(n: int) -> void:
	for i in n:
		await process_frame

func _find_aa(mode: String) -> Button:
	return root.find_child("QualityAA_" + mode, true, false) as Button

func _white_panels(b: Button) -> int:
	var c := 0
	for ch in b.get_children():
		if ch is Panel:
			c += 1
	return c

func _wait_button(mode: String) -> Button:
	for i in 900:
		var b := _find_aa(mode)
		if b != null:
			return b
		await process_frame
	return null

func _run() -> void:
	var main = (load("res://main.tscn") as PackedScene).instantiate()
	root.add_child(main)
	await _frames(20)
	main.home.open_home()
	await _frames(4)
	main.home.show_page("settings")
	var b := await _wait_button("fxaa")
	var vp: Viewport = main.get_viewport()
	print("[probe] page=%s aa_mode=%s preset=%s screen_aa=%d msaa=%d fxaa_button=%s" % [
		main.home.current_page(), main.aa_mode, main.quality_preset, vp.screen_space_aa, vp.msaa_3d, b != null])
	if b == null:
		quit()
		return
	for mode in ["msaa4", "smaa", "fxaa"]:
		var btn := _find_aa(mode)
		if btn == null:
			print("[probe] %s missing" % mode)
			continue
		print("[probe] before %s: white=%d" % [mode, _white_panels(btn)])
		btn.pressed.emit()
		await _frames(6)
		print("[probe] click %s -> aa_mode=%s screen_aa=%d msaa=%d white=%d" % [
			mode, main.aa_mode, vp.screen_space_aa, vp.msaa_3d, _white_panels(btn)])
	quit()