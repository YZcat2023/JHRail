extends SceneTree
const PROG := "res://captures/_aa_probe3_progress.txt"
var _lines: PackedStringArray = []
var main
var vp: Viewport

func _initialize() -> void:
	_run.call_deferred()

func _log(msg: String) -> void:
	print("[aa_probe3] " + msg)
	_lines.append("%d %s" % [Time.get_ticks_msec(), msg])
	var f := FileAccess.open(PROG, FileAccess.WRITE)
	if f != null:
		f.store_string("\n".join(_lines))
		f.close()

func _gpu() -> String:
	var out := []
	var code := OS.execute("nvidia-smi", ["--query-gpu=utilization.gpu,memory.used", "--format=csv,noheader,nounits"], out)
	if out.size() > 0:
		return out[0].strip_edges()
	return "?"

func _sample(label: String, seconds: float) -> void:
	var t_end := Time.get_ticks_msec() + int(seconds * 1000.0)
	var frames := 0
	var last_ms := Time.get_ticks_msec()
	var elapsed := 0.0
	var proc_max := 0.0
	var frames_since := 0
	var last_sample := last_ms
	while Time.get_ticks_msec() < t_end:
		await process_frame
		frames += 1
		frames_since += 1
		var now := Time.get_ticks_msec()
		elapsed += float(now - last_ms) / 1000.0
		last_ms = now
		proc_max = maxf(proc_max, Performance.get_monitor(Performance.TIME_PROCESS))
		if now - last_sample >= 500:
			var fps := float(frames_since) * 1000.0 / float(now - last_sample)
			_log("%s fps=%.1f gpu=[%s] time_process=%.3f" % [label, fps, _gpu(), proc_max])
			frames_since = 0
			last_sample = now

func _run() -> void:
	var t0 := Time.get_ticks_msec()
	main = (load("res://main.tscn") as PackedScene).instantiate()
	root.add_child(main)
	_log("main ready after %d ms" % (Time.get_ticks_msec() - t0))
	for i in 30:
		await process_frame
	if main.home != null and main.home.is_open():
		main.home.close_home()
	if main.splash != null and is_instance_valid(main.splash):
		main.splash.queue_free()
	vp = main.get_viewport()
	var old_preset: String = main.quality_preset
	_log("default aa=%s msaa=%d ssaa=%d taa=%s" % [main.aa_mode, vp.msaa_3d, vp.screen_space_aa, str(vp.use_taa)])
	await _sample("baseline_msaa4", 3.0)
	main.set_quality_aa("taa")
	_log("switched_to_taa msaa=%d ssaa=%d taa=%s" % [vp.msaa_3d, vp.screen_space_aa, str(vp.use_taa)])
	await _sample("taa_first", 4.0)
	main.set_quality_aa("msaa4")
	_log("switched_to_msaa4 msaa=%d taa=%s" % [vp.msaa_3d, str(vp.use_taa)])
	await _sample("msaa4_again", 2.0)
	main.set_quality_aa("taa")
	await _sample("taa_second", 3.0)
	# manual taa + msaa4
	vp.msaa_3d = Viewport.MSAA_4X
	vp.use_taa = true
	_log("manual taa+msaa4 msaa=%d taa=%s" % [vp.msaa_3d, str(vp.use_taa)])
	await _sample("taa_plus_msaa4", 3.0)
	# smaa
	vp.use_taa = false
	vp.msaa_3d = Viewport.MSAA_DISABLED
	vp.screen_space_aa = Viewport.SCREEN_SPACE_AA_SMAA
	_log("manual smaa ssaa=%d" % vp.screen_space_aa)
	await _sample("smaa", 3.0)
	main.apply_quality_preset(old_preset)
	await process_frame
	_log("done")
	quit()
