extends RefCounted

const QUERIES := {
	-10: "renderer", -11: "scaling", -12: "fg_limit",
	-1: "ZeroFG", -3: "adaptive", -2: "SGSR", -4: "extent",
}

static func snapshot(prefs: Dictionary) -> String:
	var lines := PackedStringArray([
		"JHRail Android | %s | Godot %s" % [Time.get_datetime_string_from_system(), Engine.get_version_info().string],
		"%s | %s | %s" % [OS.get_model_name(), OS.get_version(), OS.get_version_alias()],
		"GPU: %s | %s" % [RenderingServer.get_video_adapter_name(), RenderingServer.get_video_adapter_api_version()],
		"%s / %s | %s @ %.1f Hz" % [RenderingServer.get_current_rendering_method(),
			RenderingServer.get_current_rendering_driver_name(), DisplayServer.window_get_size(), DisplayServer.screen_get_refresh_rate()],
		"requested: enabled=%s factor=%s adaptive=%s SGSR=%s" % [prefs.get("zero_enabled", true),
			prefs.get("zero_factor", 2), prefs.get("zero_adaptive", false), prefs.get("zero_sgsr", true)],
	])
	if OS.has_method("jh_zerofg"):
		for mode in QUERIES:
			lines.append("%s=%s" % [QUERIES[mode], OS.call("jh_zerofg", mode)])
	else:
		lines.append("ZeroFG: 未加载插帧接口")
	return "\n".join(lines)

static func filtered_log(raw: String) -> String:
	var lines := PackedStringArray()
	for line in raw.split("\n", false):
		var lower := line.to_lower()
		if "token" in lower or "password" in lower or "key" in lower or "://" in line or "authorization" in lower:
			continue
		if "JHRailBoot" in line or "JHRailZeroFG" in line or "vulkan" in lower or "vk_error" in lower or "sgsr" in lower or "zerofg" in lower:
			lines.append(line.left(300))
	var result := "\n".join(lines)
	if result.length() > 2800:
		return result.left(800) + "\n…中间省略…\n" + result.right(1900)
	return result

static func copy_log(prefs: Dictionary) -> String:
	if not OS.has_feature("android") or not DisplayServer.has_feature(DisplayServer.FEATURE_CLIPBOARD):
		return "剪贴板不可用"
	var report := snapshot(prefs)
	var output := []
	var code := OS.execute("/system/bin/logcat", ["-d", "-b", "main", "--pid=%d" % OS.get_process_id(),
		"-v", "time", "JHRailBoot:I", "JHRailZeroFG:I", "godot:V", "vulkan:V", "*:S"], output)
	var logs := filtered_log("".join(output)) if code == 0 else ""
	if logs.is_empty():
		logs = "未取得本进程图形日志 (logcat=%d)" % code
	report += "\n--- 本进程图形日志 ---\n" + logs
	DisplayServer.clipboard_set(report)
	if DisplayServer.clipboard_get() != report:
		return "未能确认复制，请重试"
	return "已复制诊断信息（无日志）" if logs.begins_with("未取得") else "已复制诊断日志，可直接粘贴"
