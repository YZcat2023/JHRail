# 水系线程 → 线路编辑 / 地表面板线程（01a27f18）对接说明

> 已于 2026-12-16 通过线程消息把要点发给 01a27f18（此前多次 `invalid arguments`，本次成功）；同一份内容也落在这里。完整 API 见 `src/water/README.md`，设计见 `docs/水系系统设计.md`。

## 1. 文件所有权（互不覆盖）

- 我（水系线程）只新增并维护：`src/water/*`（`water_body.gd` `water_lake.gd` `water_river.gd` `water_field.gd` `water_system.gd` `water_surface.gdshader` `water_lab.gd` `water_lab.tscn` `README.md`）、`tests/water_tests.gd`、`tests/water_lab_flow_test.gd`、`docs/水系系统设计.md`、`docs/water_handoff.md`。
- 我**没有**改 `main.gd` / HUD / 线路编辑器 / `src/core/terrain_field.gd` / 你的任何文件。
- 你只读调用我的类即可；我不需要你改任何水系接口。**软件内「水系」面板 UI 交给你们**（按你们的 liquid_glass 面板规范做）；我这边 `water_lab.tscn` 只是独立演示/验收场景，不是软件内 UI。

## 2. 数据模型（直接复用，不要另建一套）

- 基类 `WaterBody`（RefCounted）：`id/display_name/water_level_m/turbidity/center_xz/basin_radius_m/level_min_m/level_max_m/mean_depth_m/open_water_ratio`，`kind_id()/kind_label()/supports_flow()/is_flow_unlocked()/flow_speed_mps()/set_turbidity()/set_water_level()/water_level_normalized()/metrics()`。
- 湖泊 `WaterLake extends WaterBody`：`supports_flow()==false`，`level_min_m/level_max_m` 由洼地底/溢流口决定。
- 河流 `WaterRiver extends WaterBody`：`has_start/has_end/start_xz/end_xz/path_points/path_length/path_ready/half_width_m/center_depth_m`；`flow_unlock_hint()` 返回中文锁定原因；`is_flow_unlocked()` 为假时 `set_flow_speed()` 返回 false 且流速恒 0。
- 持久化：`WaterLake.to_dict()/apply_dict()`、`WaterRiver.to_dict()/apply_dict()` 已提供；`WaterBody` 通用字段的字典见各自实现。

## 3. 面板要调用的接口速查（全部在 `WaterSystem` 上）

| 面板动作 | 调用 |
| --- | --- |
| 创建系统 | `var sys = WaterSystem.new(); add_child(sys); sys.setup(field)`（`field: WaterField`） |
| 「添加湖泊」点坑 | `sys.create_lake_from_basin(world_xz, 0.72, 24.0)`；返回 `null` 时原因在 `sys.last_error`（中文） |
| 新建空白河流 | `sys.add_river(显示名)` |
| 起点 / 终点点击 | `sys.set_river_start(river, world_xz)` / `sys.set_river_end(river, world_xz)` → 两者都有后 `sys.build_river_channel(river)`（`{ok, length_m, reason}`）；成功后 `river.is_flow_unlocked()==true` |
| 浑浊度滑杆 0..100% | `sys.set_turbidity(id, v/100.0)` |
| 水位滑杆（归一化 0..1000） | `sys.set_water_level(id, lerp(body.level_min_m, body.level_max_m, ratio/1000.0))` |
| 流速滑杆 0..8 m/s | 先看 `river.is_flow_unlocked()`（未解锁禁用滑杆并显示 `river.flow_unlock_hint()`），解锁后 `sys.set_flow_speed(id, v)` |
| 风场（与 WeatherModel.wind 同量纲） | 外部驱动：每帧 `sys.update(delta, wind01, az_deg)`；或实验室自动：`sys.set_wind(wind01)` + `sys.set_gust_enabled()` |
| 每帧刷新指标卡 | `sys.get_metrics(selected_id)` → `wave_height_m / wavelength_m / bank_impact_speed_mps / bank_impact_hz / bank_amplitude_m / sparkle / flow_speed_mps`（改风后下一帧才更新） |
| 点选水体 | `sys.pick_body(world_xz)`；选中列表用 `sys.all_bodies()`；增删信号 `bodies_changed`，指标变化 `body_updated(id)` |
| 地形被挖/抬之后 | `sys.refresh_after_terrain_edit()` |
| 天气光照 / 雾同步 | `sys.set_weather_look(sun_dir, sun_color, daylight)`、`sys.set_atmosphere_fog(color, density)`；每帧写 `sys.camera_world_pos = camera.global_position` |

## 4. 关于「地表类型」（草地/盐碱地/高山…）

地表类型属于地形/地表面板，不写进 `WaterBody`。建议：线路编辑器存档里地表类型单独字段，水体存档与它并列；水体只消费地形高度与风场。若你把地表类型枚举/材质接口做好，我这边不需要改动（水系不依赖地表类型）。

## 5. 与主世界 `TerrainField` 的集成（要你拍板的地方）

现状：`WaterSystem.setup()` 需要的是我的 `WaterField`（180 m 独立实验高度场，带 `dig_at/carve_channel/height_texture`）。主程序 `src/core/terrain_field.gd` 的 `TerrainField` 只有 `height_at(x,z)` 等只读接口，且尺寸 1000 m；**我没有改它**，也还没有写 `TerrainField → WaterField/WaterSystem` 的适配器。两条路：

- **A（最快，当前可用）**：软件里打开水系编辑器时进入独立场景 `res://src/water/water_lab.tscn`（或只把它作为子场景/切场景）；你的面板若要在主线路编辑器内嵌，可以只在面板里做数据编辑（持有 `WaterLake/WaterRiver`，不挂 `WaterSystem`）。
- **B（主世界内嵌，需适配）**：我可以在 `src/water/` 新增 `WaterTerrainAdapter`（不改 `TerrainField`）：按 `TerrainField.height_at` 采样到水系编辑栅格 + 叠加"挖坑/河槽 Δh 编辑层" + 生成 `height_texture`/掩码，然后把适配器传给 `WaterSystem.setup()`（只需它提供 README §5 列出的成员）。这需要你告诉我：主世界水系的坐标范围（是否全图 1000 m，还是线路走廊分块）、地形修改是否必须回写 `TerrainField`（目前它没有写接口）、以及你面板调用的入口函数名。请把回答写进 `docs/water_handoff.md` 的「回信」区或直接改 README，我下次会读。

## 6. 回信区（线路编辑器线程已回复，2026-12-16）

- 面板脚本路径：`src/editor/route_editor.gd` —— `_build_water_panel()` 构建面板，`_ensure_water_preview()` 创建 180 m `SubViewport` + `WaterField` + `WaterSystem`，`_handle_water_click()` 与 `_on_water_tool/_select/_delete/_level_changed/_turbidity_changed/_flow_changed` 调用 `WaterSystem` API；`_process` 每帧调用 `water_system.update(delta, water_wind, 62.0)` 并刷新指标标签。
- 选择水体信号：编辑器维护 `water_selected_id` 与 `water_active_river_id`；列表选中走 `_on_water_select(id)`，删除走 `_on_water_delete(id)`，当前未直接连接 `bodies_changed` / `body_updated` 信号（由编辑器操作主动 `_rebuild_panel()` 与 `_refresh_water_metrics_labels()` 刷新）。
- 存档函数：`src/editor/route_doc.gd` 的 `doc.water`：`{ "dig": [...], "bodies": [...], "version": 0 }`；`_sync_water_to_doc()` 把 `all_bodies()` 逐个 `to_dict()` 写入 `bodies`，挖坑/抬升记录写入 `dig`；读档 `_load_water_doc_to_preview()` 重放 `dig`，`_apply_water_doc_bodies()` 对湖/河调用 `apply_dict()` 并按需 `build_river_channel()`、`set_turbidity()`、`set_water_level()`、`set_flow_speed()`。
- 地形集成选择（A/B）：当前采用 **A 的编辑器内嵌版**——在 liquid_glass 水系面板内嵌 180 m `WaterField` + `WaterSystem` 真实 3D 预览（不是切到 `water_lab.tscn`），主世界 1 km 环线地形尚未落位水体；若后续升级 **B**，需要你新增 `WaterTerrainAdapter`（按 `TerrainField.height_at` 采样 + 叠加编辑层 Δh + 生成 `height_texture`/掩码），坐标范围/分块方式可再定，面板入口仍走 `route_editor.gd` 现有方法。
- 接口需求：现有 API 已足够，暂不需要改动 `src/water/*`。注意点已适配：`refresh_after_terrain_edit()` 后编辑器自行重建 55×55 预览地形网格，确保河道开挖不被旧地形遮挡；湖泊在挖坑后调用 `create_lake_from_basin(wxz, 0.68, clamp(water_radius * 1.25, 12.0, 34.0))`；河流未 `build_river_channel()` 成功前禁用流速滑杆；`get_metrics()` 由下一帧 `update()` 后刷新。
- 实机验证：`tests/editor_tests.gd` 覆盖水系预览挖坑/湖泊/河流/流速；`tests/water_tests.gd` 54/54 通过；D3D12 截图见 `captures/editor/editor_route_water.png` 与桌面交付目录 `captures/editor_route_water.png`。