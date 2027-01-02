extends SceneTree
const OUT := "res://captures/_aa_probe"

func _initialize() -> void:
	_run.call_deferred()

func _frames(n: int) -> void:
	for i in n:
		await process_frame

func _snap(name: String) -> void:
	await RenderingServer.frame_post_draw
	var img := root.get_texture().get_image()
	img.save_png(OUT.path_join(name + ".png"))

func _run() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT))
	var t0 := Time.get_ticks_msec()
	var main = (load("res://main.tscn") as PackedScene).instantiate()
	root.add_child(main)
	print("[aa_probe] main ready after %d ms" % (Time.get_ticks_msec() - t0))
	await _frames(40)
	if main.home != null and main.home.is_open():
		main.home.close_home()
	if main.splash != null and is_instance_valid(main.splash):
		main.splash.queue_free()
	var old_aa: String = main.aa_mode
	var old_preset: String = main.quality_preset
	var vp: Viewport = main.get_viewport()
	print("[aa_probe] window size=%s vp size=%s" % [str(root.size), str(vp.get_visible_rect().size)])
	for mode in ["off", "fxaa", "msaa2", "msaa4", "msaa8", "taa", "off", "taa"]:
		var t1 := Time.get_ticks_msec()
		main.set_quality_aa(mode)
		var switch_ms := Time.get_ticks_msec() - t1
		await _frames(20)
		var f0 := Time.get_ticks_msec()
		await _frames(90)
		var f_ms := Time.get_ticks_msec() - f0
		var fps := 90000.0 / maxf(float(f_ms), 1.0)
		await _snap("aa_" + mode + "_" + str(Time.get_ticks_msec()))
		print("[aa_probe] mode=%s switch_ms=%d msaa=%d ssaa=%d taa=%s scale=%.2f fps=%.1f" % [mode, switch_ms, vp.msaa_3d, vp.screen_space_aa, str(vp.use_taa), vp.scaling_3d_scale, fps])
	# restore
	main.apply_quality_preset(old_preset)
	await _frames(5)
	print("[aa_probe] restored preset=%s aa=%s" % [main.quality_preset, main.aa_mode])
	quit()

