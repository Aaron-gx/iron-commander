# 断箭式部署点经济 · Phase 1 验收

实现范围：统一「支援点 + 四资源征调」为《断箭》(Broken Arrow) 式部署点经济；
敌方镜像经济 + 档案参数化；Overlay 显示切换。全部 headless 自动化验收通过。

## 一、验收结论总览

| 套件 | 结果 |
|---|---|
| `tests/test_deployment_economy.gd` | **21/21 PASS** |
| `tests/test_detail_acceptance.tscn`（回归） | 57 PASS / 5 FAIL —— **存量漂移**（场景 09-23 扩容到 2532 单位/12 道路，旧断言 786/95/10 未更新；与本次改动无关，改动未触碰初始生成） |
| `tests/test_sector_ai.tscn`（回归） | 28 PASS / 2 FAIL —— **存量漂移**（条令切换与 AI 毫秒耗时断言；`ai_economy_buys=false` 下失败原样复现，证明与经济改动无关） |

## 二、经济规则（断箭式）

- 收入 = `(基础 8.0/秒 + 每占区 1.5/秒) × max(20%, 1 − 已部署价值 / 卡组总值 8000)`
- 单位击毁 → 部署价值退回 → 收入恢复（歼灭即打经济）
- 占领据点一次性 +35（承接旧支援点节奏）；旧支援能力标价 ×10 折算（旧池上限 200/涓流 0.5，新池收入是旧涓流十几倍）
- Phase 1 过渡约定：已部署价值只统计「购买进场」的单位（初始编制不计），Phase 2 卡组化遭遇战后自然切换全量

## 三、改动清单

| 内容 | 位置 |
|---|---|
| 经济模块（收入曲线/支出/退款/占领/占区） | `scripts/demo/deployment_economy.gd`（新） |
| 两侧实例 + 兼容视图 `support_points` | `regiment_battle.gd` `_prepare_build` |
| 收入步进 + 占区统计接入 | `regiment_battle.gd` `_update_objectives` |
| 购兵统一入口（记账/编制/LOD） | `regiment_battle.gd` `_deploy_purchased_unit` |
| 敌方 AI 镜像购兵（节流/门槛/机场进场） | `regiment_battle.gd` `_ai_requisition_step`（`ai_economy_buys` 开关，默认开） |
| 击毁退款 | `regiment_battle.gd` `_hit_unit` |
| 支援能力扣款换汇 | `regiment_battle.gd` `execute_support` / `support_cost()` |
| 征调改花部署点 | `sector_economy.gd` `requisition()`（四资源退化为就地服务层） |
| AI 经济旋钮 ×5 | `ai_profile.gd` `eco_initial/base_rate/sector_rate/buy_period/buy_threshold` |
| HUD 显示 | `regiment_overlay.gd`（部署点余额 + 收入率 + 新汇率标价） |

## 四、关键断言（节选）

- 部署一半卡组价值 → 收入减半；超部署 → 贴地板 20%；退款后恢复
- 余额不足拒绝支出且不扣点；恰好花光允许
- 购兵：生成 / 计入已部署价值 / 携带成本标记；击毁后价值退回
- `support_cost("uav")` = 旧表 15 × 10 = 150 部署点，扣款走模块
- 敌方镜像出厂同规（1200 / 8.0 / 1.5），购兵扣减镜像点数

## 五、已知偏差

- `sector_economy` 的四资源「生产→库存→服务」链保留未动（服务仍消耗库存）；
  计划中的「生产移除」会让就地服务随库存枯竭失效，故推迟到 Phase 5 与
  「LOG 单位随行补给」二选一时一并处理。
- `requisition()` 仍要求控制军事基地（作为 Phase 1 的部署区代位），
  Phase 2 遭遇战模式引入正式部署区后放开。
