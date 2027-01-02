extends SceneTree
const OUT := "res://captures/_aa_probe2"
const PROG := "res://captures/_aa_probe_progress.txt"
var _lines: PackedStringArray = []

func _initialize() -> void:
	_run.call_deferred()

func _log(msg: String) -> void:
	var line := "%d %s" % [Time.get_ticks_msec(), msg]
	print("[aa_probe2] " + msg)
	_lines.append(line)
	var f := FileAccess.open(PROG, FileAccess.WRITE)
	if f != null:
		f.store_string("\n".join(_lines))
		f.close()

func _frames(n: int) -> void:
	for i in n:
		await process_frame

func _snap(name: String) -> void:
	await RenderingServer.frame_post_draw
	var img := root.get_texture().get_image()
	img.save_png(OUT.path_join(name + ".png"))
	_log("snapped " + name)

func _run() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT))
	var t0 := Time.get_ticks_msec()
	var main = (load("res://main.tscn") as PackedScene).instantiate()
	root.add_child(main)
	_log("main ready after %d ms" % (Time.get_ticks_msec() - t0))
	await _frames(30)
	if main.home != null and main.home.is_open():
		main.home.close_home()
	if main.splash != null and is_instance_valid(main.splash):
		main.splash.queue_free()
	var old_preset: String = main.quality_preset
	var vp: Viewport = main.get_viewport()
	_log("window size=%s vp=%s default aa=%s msaa=%d taa=%s" % [str(root.size), str(vp.get_visible_rect().size), main.aa_mode, vp.msaa_3d, str(vp.use_taa)])
	for mode in ["msaa4", "msaa8", "taa", "off", "fxaa", "taa"]:
		_log("mode " + mode + " start")
		var t1 := Time.get_ticks_msec()
		main.set_quality_aa(mode)
		_log("mode %s set in %d ms msaa=%d ssaa=%d taa=%s" % [mode, Time.get_ticks_msec() - t1, vp.msaa_3d, vp.screen_space_aa, str(vp.use_taa)])
		await _frames(20)
		_log("mode " + mode + " after 20 frames")
		var f0 := Time.get_ticks_msec()
		await _frames(60)
		var f_ms := Time.get_ticks_msec() - f0
		_log("mode %s fps=%.1f (60f in %d ms)" % [mode, 60000.0 / maxf(float(f_ms), 1.0), f_ms])
		await _snap("aa_" + mode + "_" + str(Time.get_ticks_msec()))
	_log("all done, restoring preset")
	main.apply_quality_preset(old_preset)
	await _frames(5)
	quit()
