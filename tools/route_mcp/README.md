# JHRail 线路草稿 MCP

Windows，Node.js 22+，无 npm 依赖。使用项目根 godot.exe、已导入的 Godot 项目和图形桌面。需有 D:/TempFiles。示例客户端配置（自行接入，不写全局配置）：

```json
{"mcpServers":{"jhrail-route":{"command":"node","args":["D:/JHRail/tools/route_mcp/server.mjs"]}}}
```

每行一个 JSON-RPC 2.0 请求。启动后 initialize → notifications/initialized → tools/list → tools/call。建议同一草稿只用一个写入进程。预览冷启动约 10 秒，客户端超时建议 75 秒。

## AI 操作顺序

以下为 tools/call 的 params。先 route_validate 带同一批参数试算，确认后 route_apply（不存在则创建），再读回和看图：

```json
{"name":"route_apply","arguments":{"draft":"east","rail_datum":2,"nodes":[{"id":-2,"x":0,"z":0},{"id":-3,"x":60,"z":0,"height":3}],"add_links":[[-2,-3]]}}
{"name":"route_apply","arguments":{"draft":"east","nodes":[{"id":-4,"x":30,"z":1},{"id":-3,"x":65,"z":2}],"remove_links":[[-2,-3]],"add_links":[[-2,-4],[-4,-3]]}}
{"name":"route_validate","arguments":{"draft":"east"}}
{"name":"route_read","arguments":{"draft":"east"}}
{"name":"route_preview","arguments":{"draft":"east","link":[-4,-3],"t":0.4,"yaw":35}}
```

- drafts/rail-名称.json 独立保存，不写主线。名称限 1–48 位小写英文、数字、下划线、短横线。不接受路径、命令、脚本或任意属性。失败返回 isError。批次按 remove_links、remove_nodes、nodes、add_links 顺序，必须显式移除关联边；整批通过后原子替换。
- 米制。rail_nodes 为 [id,x,z] 行，ID -999999 至 -2，坐标 ±100000。rail_links 是有序保存的无向 ID 对。rail_datum 默认 0.77，rail_heights 用字符串 ID；更新节点须给 x/z，height 省略保留、null 恢复默认。标高 -1000 至 10000。
- 节点和边各最多 512。按 connect_rail 顺序检查端点、重复、自环、度数上限 3、水平长度 1–1000 米（每个已有两邻居的端点加 20 米下限）。返回三维总长、最大绝对坡度‰和孤点；不判断工程可行性。
- preview.gd 使用真实 JHRailRouteDoc.connect_rail、rail_height 和 TrackBuilder。沿指定边 t=0..1 定位，yaw 为水平角 ±180°。只构建距中心 105 米内相交的段，累计最多 5 km，固定斜视 640×360。返回 text 路径和 image/png Base64；D:/TempFiles/jhrail-mcp-* 保留输入、日志和图片。仅看直线轨道和坡度，不启动 main.gd，不含 sync_rail_links 的道岔、地形及附属工程，不向运行中场景推送。
- 在项目根运行 node tools/route_mcp/smoke.mjs：启动独立 stdio 子进程，测试握手、枚举、批改、非法操作、读回及 PNG。每次创建唯一 check_ 草稿供复核（Git 忽略）。
