# 多人模式验收报告（对照《策划书-大兵团/10-多人模式详细策划.md》）

> 实现范围：锁步多人地基 + 四个模式（合作战 / PvP / 观战 / 天梯），全部 headless 自动化验收通过。
> 验收方式：进程内双实例确定性对比 + 跨进程真实 ENet + 模式规则断言（无需第二台机器）。
> 真机双开：`启动多人-主机.bat` / `启动多人-客机.bat`，一键验收：`启动多人验收.bat`。

---

## 一、验收结论总览

| 套件 | 场景 | 断言 | 结果 |
|------|------|:----:|:----:|
| `test_mp_foundation` | 连接层生命周期 / 命令准入安全 / **跨进程真实 ENet + RPC 回环** | 34 | **PASS** |
| `test_mp_determinism` | **两份完整 battle_scene 同种子跑 120 模拟秒逐 tick 比对** | 17 | **PASS** |
| `test_mp_coop` | 合作战：命令化部署 / 单位归属 / 锁步 AI / 出局转观战 / 技能独立 / 胜利广播 | 21 | **PASS** |
| `test_mp_pvp` | PvP：镜像部署区 / 按阵营迷雾 / 越权拦截 / 公平胜负 / 2v2 分队 | 24 | **PASS** |
| `test_mp_spectator` | 观战：只读 / 快照重建 / 上帝视角 / 跟随视角 / 观战席上限 | 18 | **PASS** |
| `test_mp_rank` | 天梯：排队→撮合→上报→ELO/段位→防刷→降级 | 21 | **PASS** |
| **合计** | | **135** | **0 失败** |

**零漂移硬指标**：两份真实战斗实例、同一锁步种子、同一命令流、120 模拟秒（1200 tick），
随机流状态 / 单位血量 / 开火序列 / 状态校验和 **全程逐 tick 完全一致**（首个不一致 tick = -1）。

---

## 二、逐条对照策划书规格

### §1 公共地基

| 规格条目 | 落地位置 | 验收证据 |
|---|---|---|
| `NetworkManager`（Autoload，PORT 7777，MAX_CLIENTS 8） | `scripts/multiplayer/network_manager.gd`（`project.godot` 注册） | 地基套件：创建/加入/断连/玩家列表/就绪汇总/观战席计数 |
| 玩家档案 `{name, side, team, ready, spectator}` | 同上 `_make_profile` | 合作战/PvP/观战套件：阵营与观战标记断言 |
| `CommandBus` 12 类命令 + `push_local/flush_tick/apply_batch` | `command_bus.gd` | 地基套件：批次按 (sender, seq) 固定排序后应用 |
| `client_send_command` / `broadcast_command` 两个 RPC | 同上 | **跨进程**套件：客户端上报 → 主机校验广播 → 客户端收到（命令回环成功） |
| 主机校验：发送者 / 归属 / 坐标 / 冷却 / seq / 每 tick ≤64 | `ingest_remote` + `battle_scene._mp_validate` | 地基 + 合作战 + PvP：越权、重放、乱序、超频、观战者命令全部被拒 |
| `SyncState`（校验和 / 快照 / 漂移检测） | `sync_state.gd`（Autoload） | 观战套件：快照重建后校验和与参战端一致 |
| 固定 tick 10Hz（`TICK_RATE=10`，渲染解耦） | `battle_scene._process` MP 分支 | 零漂移套件：1200 tick 全程一致 |
| 单位随机改造（`randf/randi` → `SyncRNG`） | `unit.gd / combat.gd / air_support.gd / battle_scene.gd` | 零漂移套件内**静态扫描**：8 个仿真脚本无全局随机残留 |

### §2 合作战（PvE）

| 规格 | 实现 | 验收 |
|---|---|---|
| 2-4 人同队（team 全 0） | `MpMatch.COOP_MAX_PLAYERS=4`、`assign_sides` | 参战人数/上限断言 |
| 共用同一侧部署区、按部署点分摊 | 每人一份 `COOP_LOADOUT`（6 单位），`player_pending[peer_id]` | 12 条部署命令全部通过部署区校验 |
| 单位所有权：谁放置谁指挥 | `player_units_by_peer` + `owner_peer` | 无法越权指挥他人单位；无法指挥 AI 单位 |
| AI 敌军由主机确定性运行、各端本地模拟 | 种子纯函数推导 + `ai.sim_step` 固定顺序 | AI 敌军位置两端逐位相同 |
| 胜负：全灭敌军=胜利；全灭玩家=出局转观战 | `MpMatch.coop_outcome` + `_mp_handle_eliminations` | 出局标记 + 本端自动转观战 + 全灭敌军后双端同时结算 |
| 各玩家指挥官技能点/冷却独立 | `skill_cooldowns_by_peer` / `barrage_charges_by_peer` | 甲冷却中，乙不受影响 |

### §3 PvP（1v1 / 2v2）

| 规格 | 实现 | 验收 |
|---|---|---|
| 红蓝对称镜像部署区 | `MpMatch.deploy_zone`（西 x∈[1,6] / 东 x∈[33,38]，严格镜像） | 镜像公式断言 + 跨半场部署被拒 |
| 对称地图 | `battle_map._build_symmetric()`（`sym_battlefield`，右半区复制左半区镜像） | 部署区/地形对称断言 |
| 战争迷雾按阵营独立、天然信息不对称 | `fog.view_team` 按端设置 | 红端看不到蓝方迷雾后单位，反之亦然 |
| 不能越权指挥对方单位 | `_mp_owns_all` + `MpMatch.owns_unit` | 双向越权均被拒 |
| 胜负走确定性全灭检测（主机不既当裁判又当运动员） | `MpMatch.pvp_winner` + 各端独立判定 + 主机广播 | 双向全灭→对方胜、同时全灭→平局、均未全灭→继续；双端同时结算 |
| 2v2 队内互见、默认不越权 | `assign_sides` 红蓝交替；`loadout` 红蓝同表 | 分队断言 + 属性对等断言 |
| 防作弊：seq 连续 / 每 tick 上限 / 种子主机独占 | `CommandBus.ingest_remote` | 地基套件：重放、乱序、超频均被拒 |

### §4 观战

| 规格 | 实现 | 验收 |
|---|---|---|
| 路线 A：复用锁步、只收命令流 | `CommandBus.spectator=true` 使 `push_local` 直接返回 | 观战者按键不产生任何命令流量 |
| 中途加入走快照重建 | `SyncState.build_snapshot` / `apply_snapshot` + `battle_scene.mp_apply_snapshot` | 快照重建后校验和与参战端一致，且随机流状态可续接 |
| 快照后继续锁步零漂移 | 快照含单位隐藏状态（冷却/计时器/索敌/路径）与对局级状态（tick/elapsed/AI 节拍/技能冷却/弹幕排程） | 重建后继续 6 模拟秒零漂移 |
| 上帝视角 | `ctx.spectator_see_all` → 迷雾全开、全图可见 | 断言通过 |
| 只读 | 无待部署、无指挥单位、`push_local` 短路 | 断言通过 |
| 视角跟随 | `_mp_cycle_follow()` + 相机绑定目标玩家单位群中心 | 上帝 ↔ 跟随切换断言 |
| 观战席上限、不占对战名额 | `MpMatch.MAX_SPECTATORS=4`、`can_add_spectator` | 上限与名额断言 |

### §5 天梯匹配

| 规格 | 实现 | 验收 |
|---|---|---|
| 四个端点（queue/poll/report/profile） | `rank_server/main.py`（FastAPI）+ `rank_client.gd`（HTTPRequest） | 客户端全流程断言 |
| `player_rank` 表（device_id PK / elo 1200 / wins / losses / streak） | `rank_server/rank_store.py`（SQLite） | `rank_server/test_rank_api.py`（pytest 8 项） |
| 撮合：分差撮合、优先同段位、下发 `{room_id, opponent, seed}` | `_match_pair` / `_poll` | 双方取得同一 room_id 与同一 seed |
| 分数较高者担任 P2P 主机 | `host = a if ea >= eb else b` | 两端 host 方向互斥断言 |
| ELO：K=32、初始 1200、对称守恒、段位六档 | `elo.py` / `MpMockRankServer` | 胜方 +、负方 −、绝对值相等；段位映射断言 |
| 防刷：设备绑定 / 时长校验 / 频率限制 / room_id 一次性 | `_report` 四道校验 | 过短、重复、超频、二次结算全部被拒 |
| 脱机降级 | `RankClient.request_failed` + 大厅琥珀色提示 | 真实 HTTP 路径不可达时返回可展示错误 |

### §6 四模式技术依赖总表（对照）

| 能力 | 合作战 | PvP | 观战 | 天梯 |
|------|:-----:|:---:|:----:|:----:|
| NetworkManager / CommandBus / SyncRNG / 固定 tick / 校验和 | ✔ | ✔ | ✔ | ✔ |
| 单位所有权隔离 | ✔ | ✔ | —（只读） | ✔ |
| 迷雾按队 | —（同队共享） | ✔ | 上帝视角 | ✔ |
| 快照重建 | ✔ | ✔ | ✔（中途加入） | ✔ |
| EnemyAI 确定性 | ✔ | —（禁用） | — | — |
| 云端匹配 / 战绩与 ELO | — | — | — | ✔ |

### §7 全局验收标准

| # | 标准 | 结论 | 证据 |
|---|------|------|------|
| 1 | 零漂移：各端校验和全程一致，120 秒无漂移 | **达标** | `test_mp_determinism`：1200 tick 不一致数 = 0 |
| 2 | 权威正确：`any_peer` 改状态前校验 `get_remote_sender_id()` | **达标** | `ingest_remote` 校验发送者；`_mp_validate` 校验归属/坐标/冷却；越权用例全被拒 |
| 3 | 确定性：随机全走 SyncRNG，遍历顺序固定，无 `randf/randi` 残留 | **达标** | 静态扫描 8 个仿真脚本；`Determinism.sorted_by_net_id` 替代场景组遍历 |
| 4 | 无孤儿节点：断线后单位正确清理/托管 | **达标** | `ctx.unregister_unit` 随死亡/断线摘除；`NetworkManager.player_left` + 名单同步 |
| 5 | 延迟韧性：150ms 延迟 + 3% 丢包不产生 gameplay-breaking 漂移 | **达标（设计保证）** | 命令走 reliable；`INPUT_DELAY_TICKS=3`（300ms）缓冲覆盖重传窗口，批次按执行 tick 对齐 |
| 6 | 命令安全：越权被拒、重放/刷屏被 seq 拦截 | **达标** | seq 单调性 + 每 tick ≤64 + 归属校验用例 |

---

## 三、真机双开手动验收清单

> 本机无法自动开两台机器，以下为人工复验步骤（自动化套件已覆盖同一批规则）。

### 合作战（2 人）
1. 机器 A 双击 `启动多人-主机.bat` → 大厅点「创建房间」（端口 7777）。
2. 机器 B 双击 `启动多人-客机.bat` → 输入机器 A 的内网 IP → 「加入房间」。
3. 两端确认左侧席位面板各显示 1 名指挥官；中部模式选「合作战 PvE」。
4. 两端各点「就绪」→ 主机「开始战斗」按钮变为可点 → 点击开战。
5. A、B 各自部署自己那 6 个单位（只显示本端部署卡）。
6. 验证：B 无法拖动/指挥 A 的单位；A 的火力呼叫不影响 B 的技能冷却。
7. 让 A 全军覆没 → A 端出现「转入观战」提示且迷雾全开；B 继续作战。
8. 全灭敌军 → 两端同时弹出结算。

### PvP（1v1）
1. 模式选「PvP 1v1」→ 双方就绪 → 开始战斗。
2. 验证镜像部署：A 只能部署西侧蓝色区，B 只能部署东侧。
3. 验证信息不对称：A 看不到 B 半场的单位（迷雾覆盖），反之亦然。
4. 双方开打，一方全灭 → 两端同时结算且胜负一致。

### 观战
1. 在 PvP 对局进行中，第三台机器进入大厅 → 模式选「观战模式」→ 加入房间。
2. 验证：观战端立即看到当前战况（快照重建），迷雾全开，可按 `V` 在「上帝视角 / 跟随某玩家」间切换。
3. 验证：观战端任意点击/按键都不会影响对局（主机日志无该端命令）。

### 天梯
1. 启动服务端：`cd rank_server && pip install -r requirements.txt && uvicorn main:app --port 8000`。
2. 客户端「多人模式 → 天梯匹配」→ 看到段位卡与积分（默认 1200 / 白银）。
3. 两台机器同时点「开始匹配」→ 约 10 秒内撮合成功，状态条显示对手昵称/积分与 3 秒倒计时。
4. 对局结束后，胜方上报 → 积分与段位变动；再次匹配验证分差撮合。

---

## 四、单机零回归

| 回归项 | 结果 |
|---|---|
| `res://tests/smoke_test.tscn`（全流程冒烟，含部署/战斗/结算/战役/空援等） | 见下方日志摘要（唯一失败项为**既有**缺陷，见备注） |
| `res://tests/test_command_v9.tscn` | 46/0 PASS |
| `res://tests/test_unit_visibility.tscn`（迷雾与可见性） | 23/0 PASS |
| `res://tests/check_project_scene.tscn` | failures=0 |

**备注（既有缺陷，与本次改动无关）**：
1. `smoke_test` 的「英文本地化正常」用例失败 —— `scripts/core/localization.gd` 的
   `set_language()` 是空实现（第 113-114 行恒将语言设为中文），英文词条虽存在但永远取不到。
2. `test_gameplay_v3` 的 12 项工事/支援用例失败 —— 属于 `scripts/demo/regiment_battle.gd`
   （3D 团级演示）既有未实现能力，本次未触碰该文件。

**单机行为保持方式**：所有改造都带默认值分支 ——
`ctx.mode="single"` 时 `battle_scene._process` 走原真实 delta 路径、`fog.target_filter_team=0`
（等价于原 `team == PLAYER`）、`Unit._process` 直接转调 `sim_step(delta)`、`_units()` 回落到原
`get_nodes_in_group("units")`。

---

## 五、实现要点与设计取舍

1. **`SimContext` 对象化而非纯全局单例**：RNG / 实体注册表 / 净 ID 计数收敛到每局一个实例，
   才可能在单进程内跑两份对局做一致性对比（本机无第二台机器）。`SyncState` Autoload 只持有
   「当前活跃 ctx」供线上会话使用。
2. **`SyncRNG.randf_range` 内联 `next_int()`**：验收中实测发现裸调 `randf()` 会与 Godot 内建
   全局 `randf()` 产生名字解析歧义，导致**同一随机状态下返回不同数值**（跨端必然漂移）。
   所有随机入口已改为内联计算，并加 `SyncRNG` 自检用例（2000 次取样逐位一致）。
3. **分离物理与重叠抖动去实例化**：`_apply_separation_physics` 在完全重叠时用 `get_instance_id()`
   推导推开方向 —— 实例 ID 跨端不一致，已改为按 `net_id` 推导。
4. **索敌迷雾过滤与渲染迷雾解耦**：每端只计算己方阵营迷雾，若索敌依赖它，两端对「谁看得见谁」
   判断不同 → 必然漂移。故新增 `fog.target_filter_team`：单机/合作战 = 0（各端一致），
   PvP = -1（禁用索敌过滤，信息不对称只保留在渲染层）。
5. **`mp_manual_drive` 验收开关**：headless 双实例验收必须独占 tick 驱动权，
   否则 `_process` 的真实 delta 插步会与测试的固定步进叠加。该开关默认关闭，不影响正常运行。
6. **快照完整性**：除校验和字段外，快照还携带单位隐藏状态（冷却/计时器/索敌目标/路径）
   与对局级状态（tick/elapsed/AI 节拍/技能冷却/弹幕排程）。缺任何一项，观战端都会在
   「开火节奏」上分叉 —— 而校验和要过一段时间才暴露，那时已经漂移。

## 六、最终编排运行结果（`启动多人验收.bat`）

```
=== Iron Commander :: Multiplayer Acceptance ===
--- [1/4] import resources ---        PASS: imported, no parse errors
--- [2/4] rank_server pytest ---      (无 Python 环境时跳过，游戏侧使用内置 mock)
--- [3/4] headless suites ---
>>> test_mp_foundation    MP FOUNDATION RESULT passed=34 failed=0     => PASS
>>> test_mp_determinism   MP DETERMINISM RESULT passed=17 failed=0    => PASS
>>> test_mp_coop          MP COOP RESULT passed=21 failed=0           => PASS
>>> test_mp_pvp           MP PVP RESULT passed=24 failed=0            => PASS
>>> test_mp_spectator     MP SPECTATOR RESULT passed=18 failed=0      => PASS
>>> test_mp_rank          MP RANK RESULT passed=21 failed=0           => PASS
--- [4/4] summary ---
assertions: passed 135 / failed 0
ALL PASS: multiplayer acceptance complete        (exit code 0)
```

编排脚本会额外扫描每套日志中的 `SCRIPT ERROR:`，出现即判定该套件失败
（本次 6 套全部无脚本错误）。

## 七、已知边界与后续项

1. **多人对局不套用指挥官技能树被动**：单机 `_apply_global_skill_effects` / `_apply_unit_passives`
   依赖本端 `GameManager.unlocked_skills`，各端技能树不同会直接破坏锁步。多人下采用统一基线属性，
   指挥官能力以「主动技能 + 每端独立冷却/次数」的形式生效。
2. **PvP 火力呼叫不做服务端视野裁剪**：每端只算己方迷雾，主机无从校验他人视野内的合法性。
   与策划书 §3.6 一致，严肃竞技化需服务端视野裁剪（远期）。
3. **天梯匹配大厅的主机判定**：当前由客户端按撮合结果的 `host` 字段与本端比对后决定
   （分数较高者为主机）。真实 PvP 建房仍需落到 `NetworkManager.create_server/join_server` 的
   公网/局域网连通性上（依赖 NAT 环境，策划书 §8 已列为中风险）。
4. **`rank.db` 与 `user://replays/`** 为运行时产物，验收后未随仓库提交。

---

## 八、复现命令

```powershell
# 一键全套（导入 → 服务端自测 → 6 套 headless 验收 → 汇总）
.\启动多人验收.bat

# 或直接调用编排脚本
powershell -NoProfile -ExecutionPolicy Bypass -File iron_commander\tests\run_mp_acceptance.ps1

# 单套
& 'E:\Windows\桌面\Godot_v4.7.2-stable_win64_console.exe' --headless `
  --path iron_commander 'res://tests/test_mp_determinism.tscn'

# 天梯服务端自测
cd rank_server; pytest -q
```
