# JHRail 水系模块（Water）

> 本目录由水系线程负责，全部为**新增文件**，不改 `main.gd`、HUD、线路编辑器控件。线路编辑器 /「地表」面板属并行线程（01a27f18），只读复用这里的 `WaterBody / WaterLake / WaterRiver / WaterSystem / WaterField` 即可；**软件内水系面板 UI 由该线程按其面板规范实现**，本模块提供数据与运行时 API，并自带一个独立实验室场景 `water_lab.tscn` 用于演示与自动截图验收。

## 1. 文件边界

| 文件 | 作用 |
| --- | --- |
| `water_body.gd` | `WaterBody` 水系基类：水位 `water_level_m`、浑浊度 `turbidity(0..1)`、风浪/拍岸指标（纯逻辑，可无头测试） |
| `water_lake.gd` | `WaterLake extends WaterBody`：湖泊（静水，`supports_flow()==false`），水位被限制在 `[level_min_m, level_max_m]`，湖面掩码 `mask_bytes/mask_cells/max_depth_m`，`to_dict()/apply_dict()` |
| `water_river.gd` | `WaterRiver extends WaterBody`：河流；起点/终点 `set_start_point/set_end_point` → 自动寻路、弯曲、开挖河槽 `build_channel()`；仅 `is_flow_unlocked()` 为真时 `set_flow_speed(0..8 m/s)` 生效 |
| `water_field.gd` | `WaterField`：180 m×180 m 实验高度场（109×109，1.667 m/格）。挖坑/抬升 `dig_at`、洼地判定 `depression_info`、低代价寻路 `find_low_cost_path`、`smooth_polyline`、河槽开挖 `carve_channel`、湖面连通域 `flood_lake_mask`、水面着色器用的 `height_texture` |
| `water_system.gd` | `WaterSystem extends Node3D`：运行时根节点。创建/删除水体、水面网格与材质、风场、每帧指标、拾取 `pick_body`、对外 `update()` 驱动 |
| `water_surface.gdshader` | 湖泊+河流共用的写实风着色器（见 §6） |
| `water_lab.gd` / `.tscn` | 独立水系实验室场景（自带示例场景、工具与最小演示面板；**软件内正式 UI 归并行线程**） |
| `tests/water_tests.gd` | 无头逻辑测试（54 项） |
| `tests/water_lab_flow_test.gd` | 无头交互链路测试（35 项）：挖坑→加湖→调参→起终点→解锁流速→风场联动→拾取 |
| `docs/水系系统设计.md` | 设计、公式、参数表、集成方式、验收记录与限制 |
| `docs/water_handoff.md` | 给并行线程（线路编辑器/地表面板）的对接说明 |


## 2. 独立场景（演示 / 验收用）

```powershell
# 交互窗口（D3D12）
& 'C:\Users\Administrator\Desktop\JHRail\godot.exe' --path 'C:\Users\Administrator\Desktop\JHRail' --rendering-driver d3d12 res://src/water/water_lab.tscn

# 自动截图（参数在 `--` 之后）
& 'C:\Users\Administrator\Desktop\JHRail\godot_console.exe' --path 'C:\Users\Administrator\Desktop\JHRail' --rendering-driver d3d12 res://src/water/water_lab.tscn -- `
  --capture=res://captures/water_lab_verify/final_lake_calm.png --capture-wait=2.0 `
  --capture-wind=0.32 --capture-gust=0 --capture-select=lake
```

截图参数：`--capture=<png>` `--capture-wait=<秒>` `--capture-wind=0..1` `--capture-gust=0|1` `--capture-select=lake|river` `--capture-turbidity=0..1` `--capture-level=0..1`（水位归一化）`--capture-flow=<m/s>`。

无头测试：

```powershell
& 'C:\Users\Administrator\Desktop\JHRail\godot_console.exe' --headless --path 'C:\Users\Administrator\Desktop\JHRail' --script res://tests/water_tests.gd
& 'C:\Users\Administrator\Desktop\JHRail\godot_console.exe' --headless --path 'C:\Users\Administrator\Desktop\JHRail' --script res://tests/water_lab_flow_test.gd
```


## 3. 对外 API（供线路编辑器 /「地表」面板调用）

### 3.1 `WaterField`（地形高度场，`RefCounted`）

```gdscript
const WORLD_HALF := 90.0      # 世界坐标 x,z ∈ [-90, 90]
const COLS := 109; const ROWS := 109; const CELL_SIZE := 1.6666667
const HEIGHT_ENC_MIN := -12.0; const HEIGHT_ENC_MAX := 12.0   # height_texture 归一化解码范围

var heights: PackedFloat32Array        # 真实高度（米），行主序 iz*COLS+ix
var height_texture: ImageTexture       # R32F 归一化高度，仅着色器用（0→-12 m, 1→+12 m）
var version: int

func build_default(seed: int = DEFAULT_SEED) -> void
func height_at(x: float, z: float) -> float          # 双线性高度
func normal_at(x: float, z: float, eps: float = 0.8) -> Vector3
func in_bounds(x: float, z: float, margin: float = 0.0) -> bool
func dig_at(center: Vector2, radius: float, delta_m: float) -> int   # 负=挖坑，正=抬升；平滑笔刷、锁边 2 格
func depression_info(center: Vector2, search_radius: float = 24.0) -> Dictionary
#   → {ok, reason, spill, basin_radius, depth, level_min, level_max}；不是坑/无蓄水时 ok=false
func find_low_cost_path(start: Vector2, end: Vector2) -> PackedVector2Array
func smooth_polyline(raw: PackedVector2Array, iterations := 3, spacing := 2.5) -> PackedVector2Array
func carve_channel(points, half_width, center_depth, water_level, bank_blend := 6.0) -> Dictionary
func flood_lake_mask(center: Vector2, water_level: float, max_radius: float) -> Dictionary
#   → {bytes, texture, area_cells, mean_depth, max_depth, coverage}
```

> **重要（地形改动后）**：`dig_at` / `carve_channel` 成功后 `height_texture` 已更新；请立刻调用 `WaterSystem.refresh_after_terrain_edit()` 重算湖泊掩码、水深和指标。

### 3.2 `WaterSystem`（`Node3D`，每块场景放一个）

```gdscript
signal bodies_changed                 # 增删水体（重建列表）
signal body_updated(id: StringName)   # 某水体指标/参数变化

# ---- 生命周期 ----
func setup(field: WaterField) -> void
func clear_all() -> void

# ---- 查询 ----
func all_bodies() -> Array                   # 先 lakes 后 rivers
func find_body(id: StringName) -> WaterBody
func find_lake(id: StringName) -> WaterLake
func find_river(id: StringName) -> WaterRiver
func get_metrics(id: StringName) -> Dictionary   # 最近一帧指标（见 3.4）
func get_effective_wind01() -> float
func get_effective_wind_mps() -> float
func pick_body(world_xz: Vector2) -> WaterBody # 世界 xz 拾取湖/河（UI 点选）

# ---- 增删 ----
func create_lake_from_basin(center: Vector2, fill_ratio := 0.72, search_radius := 24.0) -> WaterLake
#   仅当 WaterField 中该处是低于溢流口的洼地才成功；失败返回 null，原因在 `last_error`（中文，可直接显示）
func add_river(display_name := "") -> WaterRiver      # 新建空白河流（未设起终点，流速锁定）
func remove_body(id: StringName) -> bool

# ---- 河流起点/终点 → 解锁流速 ----
func set_river_start(river: WaterRiver, p: Vector2) -> void   # 会令旧河道失效、流速归零
func set_river_end(river: WaterRiver, p: Vector2) -> void
func build_river_channel(river: WaterRiver) -> Dictionary
#   → {ok, length_m, points, water_level_m}；成功后 river.is_flow_unlocked()==true
#   起终点需在 bounds(边距 9 m) 内且相距 ≥ 14 m；否则 {ok:false, reason}

# ---- 参数 ----
func set_water_level(id: StringName, value_m: float) -> bool   # 自动夹在 [level_min_m, level_max_m]
func set_turbidity(id: StringName, value: float) -> bool       # 0..1
func set_flow_speed(id: StringName, value_mps: float) -> bool  # 0..8；湖泊或未解锁河流返回 false 且不生效
func refresh_after_terrain_edit() -> void                      # 地形/河槽变动后调用

# ---- 风场 / 光照 / 雾（两种驱动方式二选一）----
# A) 实验室自动驱动（默认）：_process 内部推进
func set_wind(wind01: float, azimuth_deg: float = NAN) -> void  # wind01 0..1（与 WeatherModel.wind 同量纲）
func set_gust_enabled(enabled: bool) -> void                    # 阵风起伏（约 8.6 s + 3.3 s 周期）

# B) 主程序每帧外部驱动（调用后内部 _process 自动关闭）
func update(delta: float, wind01: float, az_deg: float = NAN) -> void          # az_deg：风吹来的方位角（度），NAN=保持
func update_with_wind_vector(delta: float, wind01: float, wind_vector: Vector2) -> void  # wind_vector：世界 xz 方向
func set_weather_look(sun_dir: Vector3, sun_color: Color, daylight: float) -> void
func set_atmosphere_fog(color: Color, density: float) -> void  # 与 WorldEnvironment 雾保持一致（水面自绘雾）
var camera_world_pos: Vector3                                   # 每帧写入相机世界坐标（镜面高光/雾需要）
```

**对外数据模型字段**（面板可直接读写/绑定）：

- `WaterBody`：`id: StringName`、`display_name`、`water_level_m`、`turbidity`、`center_xz`、`basin_radius_m`、`level_min_m`、`level_max_m`、`mean_depth_m`、`open_water_ratio`；方法 `kind_id()/kind_label()`、`supports_flow()`、`is_flow_unlocked()`、`set_turbidity()`、`set_water_level()`、`water_level_normalized()`、`flow_speed_mps()`、`set_flow_speed()`、`metrics(wind01, wind_dir, fetch, depth)`。
- `WaterLake`：`mask_cells/max_depth_m`、`to_dict()/apply_dict()`。
- `WaterRiver`：`has_start/has_end/start_xz/end_xz/path_points/path_length/path_ready/half_width_m/center_depth_m`、`flow_unlock_hint()`（中文锁定原因，适合直接做提示）、`distance_to_centerline(p)`、`contains(p, tol)`。


## 4. 每块水体的指标（`get_metrics(id)` / `body.metrics(...)`）

| 键 | 单位 | 含义 |
| --- | --- | --- |
| `wind01` / `wind_mps` | — / m/s | 有效风级 / 风速 = `0.6 + 17.2*wind01^1.35` |
| `wind_dir` | Vector2 | 世界 xz 风向（单位向量） |
| `wave_height_m` | m | 有效浪高（风浪 + 河流流速叠加） |
| `wavelength_m` | m | 主波长（风越大/吹程越长越大） |
| `bank_impact_speed_mps` | m/s | 拍岸速度 |
| `bank_impact_hz` | Hz | 拍岸频率 |
| `bank_amplitude_m` | m | 拍岸幅度（= 浪高 × 岸坡增益） |
| `sparkle` | 0..1 | 波光强度（风级 + 流速修正） |
| `flow_speed_mps` / `flow_intensity` / `flow_wave_height_m` | m/s / 0..1 / m | 河流流速相关（湖泊恒为 0） |
| `fetch_m` / `mean_depth_m` / `shore_gain` | m / m / — | 吹程、平均水深、岸坡增益 |

所有值均在 `WaterSystem._advance()` 里按当前风场更新，下一帧生效（面板读 `get_metrics` 即可；改风后等 1 帧再取值）。


## 5. 与 `TerrainField`（主世界 1000 m 地形）的集成

本模块目前自带 `WaterField`（180 m 独立实验高度场，支持挖坑/开挖河槽）。**主程序 `src/core/terrain_field.gd` 的 `TerrainField` 不在本模块改动范围**。接线方式二选一：

1. **独立水系场景（当前可直接用）**：主程序以 `add_child(preload("res://src/water/water_lab.tscn").instantiate())` 或只实例化 `WaterSystem` + `WaterField` 的子场景方式进入水系；`WaterSystem` 自带全部水面网格/材质/风浪，只依赖传入的 `WaterField`。
2. **桥接到主世界 `TerrainField`（需适配，尚未实现）**：`WaterSystem` 只调用 `field` 的以下成员：
   `WORLD_HALF / COLS / ROWS / CELL_SIZE / N / HEIGHT_ENC_MIN / HEIGHT_ENC_MAX`、`heights`、`height_texture`、`height_at(x,z)`、`in_bounds(x,z,margin)`、`dig_at(center,radius,delta)`、`depression_info`、`find_low_cost_path`、`smooth_polyline`、`carve_channel`、`flood_lake_mask`、`rebuild_texture()`。
   且主世界地形是只读高度函数（`TerrainField.height_at`），没有 `dig_at/carve_channel`；因此真正接入主世界需要写一个 `WaterTerrainAdapter`：用 `TerrainField.height_at` 采样到独立的水系编辑栅格（可只覆盖线路附近的分块），把"水系编辑层"（挖坑/河槽引起的 Δh 叠加）与主地形分开存，再生成 `height_texture` 与掩码；`TerrainField` 本身无需修改。该适配器尚未编写，`docs/water_handoff.md` 里记录了接口清单。
   若线路编辑器只需要 UI 数据与参数编辑（不渲染主世界水面），可直接持有 `WaterLake/WaterRiver` 对象或字典，无需 `WaterField`。


## 6. 着色器说明（写实风）

- `render_mode unshaded, blend_mix, depth_draw_never, cull_disabled, fog_disabled`；水面自己按 `fog_color/fog_density` 混距离雾，避免 Godot 内置雾把远处水面洗成灰白。
- **高度解码**：`terrain_height_tex` 是 `WaterField` 的 R32F 归一化高度（0→`terrain_h_min(-12)`，1→`terrain_h_max(+12)`），`depth = water_level - terrain_h` 为真实水深（米）。顶点按 `water_y`（= `water_level_m`）放置，再叠加顶点位移浪。
- **水体本色**：Beer–Lambert 逐通道吸收 `exp(-σ·depth)`（清水泥沙先吸红 → 青绿/深蓝；浑水 σ 增大且散射变黄褐）+ 指数散射；浅水 5–20 cm 内快速变不透明，岸线只留窄抗锯齿过渡。
- **天空反射**：Fresnel（F0=0.02）+ 程序化天空（天顶蓝→地平线暖灰蓝 + 太阳晕）。
- **波光**：Blinn 宽高光 + 高频细粒噪声峰顶碎闪（`sparkle` 越强越密越亮），沿太阳反射方向成带。
- **风浪**：4 组解析涌浪（相位/波长由 `wavelength_m`、`skew` 与 `wave_height_m` 驱动）+ 风驱细粒法线；河流沿 UV2 流向叠加顺流波列、拉长细纹与流场指标。
- **岸波/泡沫**：`bank_phase = s*5.2 + TIME*bank_impact_hz*2π`，`bank_amp/bank_ratio` 来自指标；岸线薄泡沫 + 拍岸一呼一吸 + 浪尖细碎白条（高风速才出现）+ 高速流顺流泡沫线。
- **浑浊度**：0 清（青绿透底，见湖底沙色）、1 浑黄褐几乎不透。
- 调参自由变量集中在 `water_system._push_uniforms()`：`wave_height/wavelength/wind01/wind_speed/wind_dir/flow_speed/bank_*/sparkle/turbidity/sun_*/daylight/fog_*`。

## 7. 测试与验收摘要

| 项 | 结果 |
| --- | --- |
| `tests/water_tests.gd` | **54 passed / 0 failed**（高度场、坑判定、寻路、河槽、湖掩码、指标单调性、序列化） |
| `tests/water_lab_flow_test.gd` | **35 passed / 0 failed**（无头模拟真实工具链路） |
| D3D12 截图 | `captures/water_lab_verify/final_*.png`（湖泊静风/大风、河流常速/高速、浑水湖）；日志无 `SHADER ERROR / SCRIPT ERROR` |

未做/限制：真正的 `TerrainField` 适配器未写（见 §5）；水面着色器是手写近似 PBR（非物理模拟），没有 SSR/折射真实场景采样（湖底为解析近似）；未用鼠标在真实窗口手动操作过（交互由无头事件链路测试覆盖）。

## 8. 与并行线程的交接

已把要点通过线程消息发给 01a27f18（此前多次 `invalid arguments`，本次成功），同时把对接说明写在 `docs/water_handoff.md`。要点：本目录全部只读复用；软件内「水系」UI 由对方按自己的 liquid_glass 面板实现，直接调用 §3 的 API 与数据模型；不要改 `water_surface.gdshader` 的 uniform 契约（`_push_uniforms` 负责填充）；对方的回信写在 `docs/water_handoff.md` §6 回信区。