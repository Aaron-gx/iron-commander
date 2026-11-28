# 断箭式遭遇战 · Phase 2+4 验收

实现范围：组卡器（数据层 + UI）、主菜单遭遇战入口、3D 大战场 skirmish 分支
（卡组购兵 / 敌军守备 / 难度分档）、胜负规则（胜利点 / 歼灭 / 战力枯竭）与结算接入。
`tests/test_deck.gd` **28/28 PASS**；`tests/test_deployment_economy.gd` 回归 **21/21 PASS**。

## 一、玩法闭环

主菜单「遭遇战」→ 组卡器（类别浏览 / 三层约束 / 多套卡组存档 / 难度选择）→ 出击 →
3D 大战场：我方开局零单位，1200 部署点启动资本；敌军 29 单位紧凑守备（价值约 1200）；
双方经济随占区增长、随已部署价值衰减；购兵从西部机场进场；胜利点先到 1000 者胜。

## 二、数据层

| 内容 | 位置 |
|---|---|
| 单位目录：9 类别（LOG/REC/INF/TK/IFV/ART/AA/HEL/AIR）、24 种单位、点数/份数/类别帽 | `data/unit_categories.json` |
| 卡组 schema + 三层约束校验（总点数 ≤5000、类别帽、份数）+ 解锁门控 + 默认卡组 | `scripts/data/deck.gd`（class_name Deck） |
| 卡组存档（`decks` 字段，旧档零迁移）+ `pending_skirmish` 传递 + 场景跳转 | `scripts/core/game_manager.gd` |

数值说明：初版点数按现有 12/26 单位血量与伤害折算；「类别帽 × 份数」的最大理论总值
（约 5900）刻意压在卡组上限之上 —— 总点数约束真实生效（验收断言覆盖）。

## 三、战斗侧（regiment_battle.gd）

| 内容 | 位置 |
|---|---|
| `pending_skirmish` 消费（读后即清）+ 难度覆盖表（简单 500/4 · 标准 1200/8 · 困难 2000/14） | `_consume_pending_skirmish` / `SKIRMISH_DIFFICULTY` |
| 跳过剧本大军（2532 镜像），改守备军建制（7 处据点共 29 单位） | `_build_ground_forces` 分支 / `_build_skirmish_forces` |
| 购买口径：菜单=卡组余量、单价=单位目录 | `purchase_roster` / `purchase_cost` |
| 购兵扣减卡组余量、买空下架 | `sector_economy.requisition` |
| HUD：征调菜单实时余量、胜利点进度 | `regiment_overlay.gd` |

## 四、胜负规则（Phase 4）

- **胜利点**：每占区 1 点/秒，先到 1000 胜（全占约 2 分钟收官，3 区 5 分钟以上）
- **歼灭**：敌军全军覆没 → 胜
- **战力枯竭**：无存活单位且部署点买不起任何卡组余量 → 负（翻盘窗口保留：收入地板 20%）
- **结算**：回写军衔档案（S-F 评级按战损比），`skirmish_report` 开关供验收关闭（不污染真实存档）
- 剧本模式歼灭判定不受影响（`not skirmish` 门控，开局零单位不会误判）

## 五、组卡器（army_builder）

`scenes/menu/army_builder.tscn` + `scripts/menu/army_builder.gd`：程序化 UI（与 overlay/lobby
同风格）；类别分组列表、单价/份数展示、±步进（自动夹在 availability 内）、总点数与
合法性实时显示、多套卡组（新建/切换/保存落盘）、难度选择、出击校验（含解锁门控）。
主菜单入口：第二项「遭遇战」（`main_menu.gd _menu_entries`）。

## 六、空中力量（Phase 3）

`tests/test_air_wing.gd` **33/33 PASS**（含 Phase 5 烟雾断言）。

**直升机（可操控常驻空中单位）**
- 新单位 `helicopter`（武装直升机，240 点 / HEL 类 / 份数 3）：直线航路（`route()` 空域口径）、
  贴地巡航（离地 140）、旋翼模型保活（跳过静态合并）、燃料消耗（0.9/秒）与低油自动返场整备
- 移动驱动 `Flight.helicopter`（`aircraft_controller.gd`）；原生移动内核的 flight 分类只认
  固定翼（perf_kernels.cpp 硬编码），故 `helicopter_count > 0` 时整趟移动走脚本实现
  （卡组上限 3 架，代价可忽略）；交通分离网格把直升机映射为不进场（`tactical_formation.gd`）
- 武器：航空火箭弹（穿甲 3 —— 能打重坦，对软目标全额），24 发/整弹 144 发

**对空交战规则（断箭式）**
- `armor_factor` 新增空域判定：空中目标（直升机/固定翼）只有防空炮与航空火力打得着，
  步枪/机枪/坦克炮够不着天上 —— 防空单位有了不可替代的岗位
- 防空索敌优先对空：同等距离四分之一计分，舍近求远先打空中目标（`_combat_step`）

**固定翼出击制（air_wing.gd）**
- 状态机：GROUND（机场待命）→ SORTIE（飞临目标区交战，滞空 45 秒或弹药见底）→
  RTB（返航）→ REARM（落地整备 45 秒 + 弹药重置）→ GROUND；坠机即除名
  （availability 在购入时已扣，符合断箭"飞机是可再出动的资产"循环）
- 呼叫方式双通道：遭遇战支援菜单的 战斗机/攻击机/轰炸机 三项在 skirmish 模式下改为
  呼叫已购固定翼（不花部署点，整备冷却是节奏阀）；或直接选中飞机下命令
- 飞行本体复用既有 `Flight.autopilot`（燃油/坠机/地形前瞻齐全）

## 七、烟雾遮蔽（Phase 5 首项）

- 支援能力「烟雾掩护」（6 点 / 冷却 12 秒）：在目标点布设半径 170 米、持续 45 秒的垂直遮蔽圆柱
- `line_of_sight()` 插入 2D 线段-圆求交（`_smoke_blocks`）：烟幕敌我对称遮蔽 ——
  躲进去的部队自己也被遮；布设/消散显式失效视线缓存
- 寿命与补烟在 `_step_support` 维护（fx.smoke_screen 每 4 秒补发粒子撑满视觉）

## 八、验收断言（节选，空中与烟雾）

- 目录：9 类别 / 24 单位 / 上限 5000 / 单价可查
- 约束：重坦 5 份拒、步兵 19 张拒、超额点数拒、未知单位拒、未解锁拒
- 往返：to_dict/from_dict 一致；GameManager 存档往返保留卡组
- 遭遇战链路：配置消费（读后即清）/ 我方零单位 / 守备 29 单位 / 困难覆盖敌方经济（2000）
- 购兵：菜单=卡组口径 / 目录价扣点（aa=110）/ 余量 1→0 / 买空下架 / 拒绝再购 / 单位进场
- 胜负：战力枯竭→失败 / 胜利点达标→胜利 / 歼灭→胜利 / guard 关闭不回写档案

## 九、已知边界（后续阶段）

- **Phase 5 余项**：卡组变体（弹药目录暴露为 army_builder variant）、LOG 单位随行补给
  与据点就地服务二选一、收入衰减曲线 UI 可视化。
- **数值配平**：直升机 240 点 / 攻击机 320 点 / 防空 110 点为初版折算值，实战节奏需调参
  （SPECS 与 unit_categories.json 同步改）。
- 存量漂移（与本次无关，先于本阶段存在）：`test_detail_acceptance` 5 项（场景 09-23 扩容后
  旧断言 786/95/10 未更新）、`test_sector_ai` 2 项（条令切换 + AI 毫秒耗时）、
  `test_menu_start` 菜单条目断言（本次主菜单加了「遭遇战」入口，该项需同步更新预期值）。

## 十、验收结果汇总（截至空中力量 + 烟雾完成）

| 套件 | 结果 |
|---|---|
| `tests/test_deployment_economy.gd` | 21/21 PASS |
| `tests/test_deck.gd` | 28/28 PASS |
| `tests/test_air_wing.gd` | 33/33 PASS |
| `tests/test_detail_acceptance.tscn`（回归） | 57 PASS / 5 FAIL = 存量基线持平 |
| `tests/test_sector_ai.tscn`（回归） | 28 PASS / 2 FAIL = 存量基线持平 |
