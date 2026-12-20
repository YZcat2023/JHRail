# PluginAPI · 获取驾驶视图

已启用的 GDScript 插件可从自己的操作回调中异步请求一帧。适用于本地 AI 观察、回归验证或插件内预览。不要在插件注册阶段调用，相机必须已就绪。

```gdscript
func observe() -> void:
    var frame := await api.capture_driver_view(Vector2i(320, 180))
    if frame.error != OK:
        return
    var picture: Image = frame.image
    var meters: float = frame.s_m
    var png: PackedByteArray = picture.save_png_to_buffer()
    print(meters, " m · ", png.size(), " bytes")
```

返回值为 Dictionary。成功时 error 为 OK，image 为 Godot Image，s_m 为请求时本务机中心里程（米）。仅渲染当前游戏相机的 3D 世界，不含桌面、其他窗口及 HUD，不自动落盘或发送数据。不是桌面截图或远程控制接口。

- 不传尺寸时默认 640×360。可传入 Vector2i(1920, 1080) 等更高分辨率，实际可用尺寸受图形设备和显存限制。宽或高非正时返回 ERR_INVALID_PARAMETER。
- 同一 API 一次只处理一帧，重叠请求返回 ERR_BUSY。等待前一帧完成后再请求。
- 无图形设备、无活动相机、俯拍或场景已退出返回 ERR_UNAVAILABLE。读回失败返回 ERR_CANT_ACQUIRE_RESOURCE。
- 在主线程调用。每次请求需要独立渲染和 GPU 读回，按需调用，不要在每个物理帧循环请求。
