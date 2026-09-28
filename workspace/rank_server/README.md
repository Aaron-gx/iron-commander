# 天梯匹配参考服务端（rank_server）

对应《策划书-大兵团/10-多人模式详细策划.md》§5「模式四：天梯匹配」。

## 启动

```bash
cd rank_server
pip install -r requirements.txt
uvicorn main:app --host 0.0.0.0 --port 8000
```

默认监听 8000 端口；数据库文件为 `rank_server/rank.db`（可用环境变量 `RANK_DB` 覆盖）。
游戏内「多人模式 → 天梯匹配」默认连接 `http://127.0.0.1:8000`。

## 端点契约

| 方法 | 路径 | 入参 | 出参 |
|---|---|---|---|
| POST | `/api/v1/rank/queue` | `{device_id, name}` | `{ticket, elo, rank}` |
| POST | `/api/v1/rank/poll` | `{device_id}` | 等待中 `{status:"waiting", queued}`；撮合成功 `{status:"matched", room_id, seed, opponent:{name,elo}, host:"me"/"opponent"}` |
| POST | `/api/v1/rank/report` | `{device_id, room_id, result:"win"/"loss", duration}` | `{elo, delta, rank, wins, losses, streak}`；被拦截时 `{detail:"..."}` |
| GET | `/api/v1/rank/profile` | `?device_id=` | `{name, elo, rank, wins, losses, streak}` |
| GET | `/api/v1/health` | — | `{status:"ok"}` |

## 规则

- ELO 体系：初始 1200，K=32，`delta = K × (实际得分 − 期望胜率)`，双方对称守恒。
- 段位：青铜 / 白银 / 黄金 / 白金 / 钻石 / 大师（映射现有 7 军衔前 6 档），阈值 1200/1350/1500/1650/1800。
- 撮合：匹配池内按入队顺序撮合；撮合成功后**分数较高者担任 P2P 主机**，
  服务器生成锁步种子并下发给双方；对局本体走 ENet 直连，不占服务器计算。
- 防刷：`room_id` 一次性（双方均上报后销毁）、对局时长下限 60 秒、同一设备上报间隔 ≥ 30 秒。

## 自测

```bash
pytest -q
```
