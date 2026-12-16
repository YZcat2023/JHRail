# Swell（Godot 4.7.2+ 免费水系统）调研与获取进展

日期：2026-12-17（Asia/Shanghai）
发起：用户发来标题截图「Swell——适用于 Godot 4.7.2+ 的免费水系统（部分 4.8 功能）」并说「你去找他们吧」。
落点：JHRail 水系（`src/water/`，Godot 4.8.stable Forward+，Windows D3D12）。

## 0. 结论（先看这里）

- 标题对应 Godot 官方论坛帖子：**“Swell – a free water system for Godot 4.7.2+ (Some 4.8 features)”**（topic 146916），作者 **Lasse Edsvik**（瑞典独立开发者，Nimbus Skies 作者，GitHub `lasseedsvik`）。
- 截至 2026-12-17，**Swell 尚未公开发布**：
  - 作者 GitHub 账号 `lasseedsvik` 的 12 个公开仓库中没有 Swell；GitHub 全局搜索也没有对应的 Swell 仓库。
  - Godot Asset Store（store.godotengine.org，搜索 `swell`）与旧 Godot Asset Library 均无 Swell。
  - 帖子 #1（2026-11-08）写明插件与 tech demo **会免费发布在 GitHub**，并争取上 Godot Asset Store；“Release expected 1st quarter 2027 if all goes well”。#25（2026-11-11）：“available late this year or early next year”。#64/#65（2026-12-12）仍是开发中进度贴，无下载链接。
- 因此本轮**无法下载、无法读源码、无法在 JHRail 里实测**；现有 `src/water/` 自研模块（已由线路编辑器线程内嵌到 `route_editor.gd` 水系面板，54/54 + 35/35 测试通过）保持不动，继续可用。

## 1. 来源与官方渠道

| 渠道 | 地址 | 核验情况（2026-12-17） |
|---|---|---|
| Godot 官方论坛原帖（topic 146916） | https://forum.godotengine.org/t/swell-a-free-water-system-for-godot-4-7-2-some-4-8-features/146916 | 可访问；首楼 2026-11-08 00:23 UTC；59 楼；最后更新 2026-12-12 16:59 UTC |
| 作者主页 | https://lasseedsvik.se/ | 可访问；动态栏多条 Swell 进展 |
| 作者 GitHub | https://github.com/lasseedsvik | 可访问；12 个公开仓库，无 Swell |
| 作者 Bluesky | https://bsky.app/profile/lasseedsvik.se | 帖子里给出；本机网络未能直连 |
| 作者 YouTube | 主页指向 www.youtube.com/ledsvik | 本机网络未能直连 |
| 作者邮箱 | lasse@lasseedsvik.se（主页 mailto） | 公开 |
| Godot Asset Store 搜索 | https://store.godotengine.org/search/?query=swell | 3 条均为无关资产（Pixel Water、Ocean3D Lite 等），无 Swell |
| 旧 Godot Asset Library API | https://godotengine.org/asset-library/api/asset?filter=water | 6 条水相关资产，无 Swell |

本机转存的证据在 `captures/swell_research/`：

- `topic_146916.json` —— 原帖全量 JSON（print view，203,476 字节）。
- `mountain_lake_dawn_64.jpeg` —— #64「Mountain lake at dawn」截图（1920×1080）。已打开查看：高山湖晨雾、太阳在水面拉出的高光带与碎裂闪光、独木舟及其身后涟漪、水面倒映岸线/山影；属于写实向。
- `muddy_waters_28.jpeg` —— #28「Swamp & a muddy river」演示窗口截图（1920×1080，标题栏 `swell-for-godot-demo (DEBUG)`，右上角 36 FPS）。已打开查看：左上调试面板有滑杆 `Swamp: colour in the water (duckweed, algae): 0.4`、`Swamp: how far you see down: 0.9`、`Mist: 0.05`、`Muddy plume in the bay: 0.5`、`Stream depth (m): 0.35` 以及 `Spectrum waves on the streams` 勾选框；场景是睡莲、芦苇、枯树与一条棕色浑浊的溪流汇入湾。说明“水体颜色/清澈度/泥沙羽流”是按水体调节的演示参数，但**是否对外暴露为统一的 turbidity 参数未知**。
- `editor_50.jpeg` —— #50 的编辑器截图转存（未逐张查看）。

## 2. 作者公布的功能（按帖子原文归纳，均未运行验证）

- **海**：Gerstner 层叠波或频谱（FFT）波；calm→storm 预设；rogue waves；远海涌浪（独立方向/周期，成组到来，11-24 贴）。`SwellWaterClipmap` 跟随相机、无边界。
- **泡沫**：白浪、破碎浪尖、持久泡沫、物体周围与岸边的泡沫；近几周重做：泡沫“变老”撕裂成蕾丝细丝、气泡成簇、陡坡上泡沫滑下、破碎浪后留下平滑水带（#64）。
- **浅水/岸**：浅水波变小、朝岸转向、surf/swash、湿沙、水线 meniscus；湖面近岸受风区（fetch）影响更平静（#64）。需 `SwellShoreDepthMap`，可从指定 Mesh 射线采样烘焙、从 Terrain3D 读取或从物理碰撞体读取；改地形后重烘或开 auto_bake（#17）。
- **河、溪、瀑布、湖**：
  - `SwellStreamPathGenerator` 沿手绘路径生成流动水面，表面跟随路径高度，可下坡、急流、岩石、瀑布（#17）。
  - 编辑器：Streams 有 width / banks / depth / **speed** / rocks / islands / culverts 画笔与手柄；湖可绘制或“填洼”（fill a hollow with a lake in one click）、拖水位（岸线随地形）、增删轮廓点、吸附岸线（#37/#50/#52）。
  - 新工具 `Trace River Downhill`：点击河流起点，自动沿最陡下降寻路并保持平缓弯道，遇陡坎成瀑布、遇洼地成池再溢出继续（#64）。
  - 可 Carve lake/stream beds into terrain（ carve 河床/湖床）（#50/#52）。
  - 湖节点 `SwellWaterPolygon`（轮廓 + 水位 Y + 材质 + 深度，运行时增删并自动注册给浮力/查询）；水体体积 `SwellWaterBodyVolume`；不同湖可共享/复用材质（#17/#59）。
- **天气**：风、雨、水洼、雪、冰与冻结/解冻（#5/#10/#53）；雨滴落水形成涟漪+小冠+回弹（#65）；风暴 spindrift、镜头雨滴（#64）。
- **水下与光**：水下雾、caustics、god rays、从水下看水面；水中悬浮浮游/淤泥颗粒随深度淡出（#64）；太阳/月亮 glitter、夜间海面 sparkle、浪尖透光；反射与折射。
- **浮力/船**：浮体、船、游泳者用与着色器相同的波浪数学查询水面高度；尾迹、船首飞沫、螺旋桨洗流、简单帆船（#1/#17）。
- **交互涟漪**：船、桨、打水漂、鸭子、海鸥、鱼、落石发出水环，相互交叉、在岸线反弹；睡莲随环起伏（#64）。
- **风格**：写实为主，另有 toon / pixel art / low poly / voxel / 浮世绘 / anime（#31/#35/#39/#49）。
- **质量与性能**：Low→Ultra 质量档、可降内部渲染分辨率；作者在 GTX 1070 Ti 上跑 63 场景 / 390 项基准（#15/#19/#23/#32/#43）。这些是作者自述数字。
- **编辑器**：3D 视图工具栏 `Swell` 栏，分 Water / Boats / Preview / Check 面板；可撤销；有场景检查、成本标签、天气与潮汐时间线、水探头（#50/#52）。帖子里多次提到仍在重做 UI（#50/#52）。

作者自述的工程做法（仅记录）：大量代码由 Claude Opus 5.5 编写，作者负责设计与验收，并称每次发布前在两版 Godot 上跑 747 项 API 单测、全场景/全着色器编译等（#22）；#44/#45 有论坛用户因此表示不感兴趣。

## 3. 硬性要求与风险

- **Godot 版本**：4.7.2 或更新，作者在 4.7.2 与 4.8-beta2 / beta3 上测试（#1/#22/#64）。JHRail 为 `4.8.stable.official.6b1d9928d`、`config/features=PackedStringArray("4.8", "Forward Plus")` —— 版本满足；4.8 stable 的兼容性待发布后实测。
- **渲染器**：仅 Forward+、仅桌面（Windows / Linux）；不支持 Mobile / Compatibility / Web。JHRail 是 Windows 桌面 Forward+（本机实测需 `--rendering-driver d3d12`），满足。
- FFT 海面需要 compute shader（#17）。
- #43（2026-11-25）：“The physics side moved to C++ this week” —— 发布包可能带原生扩展/C++ 二进制；Windows 二进制是否随仓库提供、是否需自行编译，要等发布确认。
- **许可证未知**：作者只说“免费、放 GitHub”，未写具体许可证。“免费”不等于可任意商用/修改，发布后先读 LICENSE。
- 帖子里显示的 36 FPS 是作者在调试构建、旧机器上的演示数字，不能当作 RTX 3070 上的预期性能。
- MANUAL.md 约 140 页、747 项单测、59 楼更新等都是作者自述，未经第三方验证。

## 4. 对照用户对 JHRail 水系的需求

| 用户要求 | Swell 作者公布（待验证） | JHRail 现自研 `src/water`（已测试） |
|---|---|---|
| 湖泊 + 河流同属水系 | 湖 `SwellWaterPolygon` / `SwellWaterBodyVolume`；溪流 `SwellStreamPathGenerator`；海 clipmap | `WaterLake` / `WaterRiver extends WaterBody`，`WaterSystem` 统一管理 |
| 先用地形编辑器挖坑，再加水 | 编辑器 Carve lake/stream beds；fill a hollow with a lake in one click；paint a river；`Trace River Downhill` | `WaterField.dig_at` / `carve_channel`；挖坑后 `depression_info` + `create_lake_from_basin` |
| 自定义浑浊度 | 演示有 colour in the water / how far you see down / muddy plume / stream depth 滑杆；近岸更浑浊；水下悬浮颗粒。未确认单一 turbidity 0..1 参数 | `set_turbidity(id, 0..1)`，Beer–Lambert 吸收/散射混合 |
| 自定义水位 | 湖水位可拖动、岸线随地形；每湖独立水位（节点 Y）；`SwellWaterBodyVolume` | `set_water_level(id, m)`，`level_min_m..level_max_m` |
| 风变大 → 浪高、波光粼粼 | 风/风暴/白浪/spindrift/calm→storm 预设；sun & moon glitter、sea sparkle、浪尖透光；fetch 影响近岸 | `base_wind01` 与 WeatherModel.wind 同量纲；`metrics(wind)` 给出波高/波长/闪光；近似 PBR 高光 |
| 起点终点工具确定后允许设流速 | 溪流每点手柄；画笔含 **speed**；`Trace River Downhill` 点起点自动寻路；湖泊/溪流各自水位与流速 | `set_river_start` / `set_river_end` → `build_river_channel` 成功后解锁 `set_flow_speed`（0..8 m/s） |
| 流速改变拍岸速度/幅度与浪高 | 急流白沫顺流拉丝、岸边泡沫撕裂成丝、四档波纹沿流向拉长、河床 caustics、驻波、岸边涡流；浅水 surf/swash | 随流速单调提高 `wave_height_m`、`bank_impact_speed_mps`、`bank_impact_hz`、`bank_amplitude_m`（`tests/water_lab_flow_test.gd` 35/35 通过） |
| 写实风 | 作者近几周专门去除卡通感：泡沫老化蕾丝、飞沫为小水滴、河面撕裂状白沫、瀑布透光、meniscus、水下悬浮物、雨滴成冠（#64/#65）；截图 `mountain_lake_dawn_64.jpeg` 观感写实 | 写实近似 PBR 片元着色器（无 SSR / 真实反射探针 / 真实折射，湖床解析色） |
| Terrain 接入 | 从任意 Mesh 射线采样 / Terrain3D / 物理碰撞体烘焙 `SwellShoreDepthMap`（#17） | 仅 `WaterField`（180 m 独立高度场）；主世界 `TerrainField`（1000 m）适配器未做，当前线路编辑器采用内嵌 180 m 预览 |

结论：Swell 公布的功能集合与用户提出的水系需求高度吻合（除了“浑浊度是否有单一参数”未确认），是发布后值得优先评估的升级/替换候选；但在拿到源码前无法给出兼容性与性能结论。现有自研模块不要提前推倒。

## 5. 已做的获取尝试（可审计）

1. 2026-12-17 GitHub API：`/users/lasseedsvik/repos` → 12 个仓库无 Swell；`search/repositories?q=swell+godot`、`q=swell+godot+in:name,description,readme` 等 → 无对应项目。
2. Godot Asset Store：`/search/?query=swell` → 3 条无关资产；`/api/v1/assets?search=swell` 不带筛选的列表里也无 Swell。
3. 旧 Asset Library：`/api/asset?filter=water&godot_version=4.7` → 6 条，无 Swell。
4. Godot 官方论坛 Discourse Search API：`/search.json?q=swell%20water%20system` → 命中 topic 146916，标题与用户截图逐字对应；随后抓取 `/t/146916.json?print=true` 通读全部 59 楼，确认发布状态与功能清单，并存档 JSON 与 3 张图。
5. 作者主页 `lasseedsvik.se`、`nimbusskies.com` 可访问，无下载入口；邮箱 `lasse@lasseedsvik.se` 公开。
6. 本机网络：itch.io、DuckDuckGo、Reddit、Bluesky 公共 API、YouTube 均连接超时或 SSL 失败，未能从这些渠道二次核验；论坛帖与作者主页已足够得出结论。

## 6. 后续获取计划（等发布）

1. 盯三个入口：GitHub `lasseedsvik` 新仓库、`store.godotengine.org` 搜 `swell`、论坛 topic 146916 的后续楼。
2. 发布后先读 LICENSE；确认 Windows 原生扩展是否随包；把 addon 解压到独立目录（如 `addons/swell/` 或 `vendor/swell/`），**不覆盖 `src/water/`**。
3. 在独立 probe 场景用 `godot_console.exe --rendering-driver d3d12` 跑其 demo 章节并截图，检查日志有无 `SHADER ERROR` / `SCRIPT ERROR` / `Parse Error`。
4. 逐项实测 §4 中“未确认”项：turbidity / water colour 是否按水体可调；stream speed 是否可脚本设置并改变近岸浪高/拍岸；起点终点是否可脚本设定；`SwellShoreDepthMap` 能否对 `WaterField` 的程序化地形网格烘焙；在 RTX 3070 上的帧时间。
5. 再决定是“仅把 Swell 当渲染后端挂到 `WaterSystem` 下面”还是“整体迁移到 Swell 节点”，保留现有已通过测试的模块直到新路径验证通过。

## 7. 给作者的联系信草稿（英文，可直接发邮件 lasse@lasseedsvik.se 或回帖）

Subject: JHRail (Godot 4.8) — asking about Swell availability and license

Hi Lasse,

I'm working on JHRail, a Godot 4.8 realistic railway simulation and route editor. We need a water system for lakes and rivers: carving basins in the terrain, per-body water level and turbidity, wind-driven waves and sparkle, and rivers whose flow speed is unlocked once start/end points are set (affecting wave height and bank impact). Swell looks like exactly what we need — your recent realism work on foam, river froth and ripples is very impressive.

Could you share:
1. Is there an ETA for the GitHub release, and is there any early/beta build we could try?
2. What license will the addon and demo use?
3. Does Swell expose turbidity / water colour per water body, and a per-stream flow speed that also changes bank wave impact (height, speed, amplitude)?
4. Will the Windows build work on Godot 4.8 stable, and does it include any native/C++ binaries?
5. Can Swell read the shore depth from an arbitrary Mesh (procedural terrain mesh) instead of Terrain3D/colliders?

We'd be happy to test it on our project and send feedback.

Thanks,
<name>

## 8. 待用户决定

- 是否要由用户自己的账号把 §7 的信发出（本机无论坛/邮箱账号凭据，无法代发）。
- 是否要我挂一个定期检查（GitHub 新仓库 / Asset Store / 论坛帖）的提醒，发布时来试用并接入。