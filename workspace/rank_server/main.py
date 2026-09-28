"""铁血指挥官 · 天梯匹配参考服务端（FastAPI + SQLite）。

启动：
    pip install -r requirements.txt
    uvicorn main:app --host 0.0.0.0 --port 8000

端点（与策划书 10 §5.2 一致）：
    POST /api/v1/rank/queue     进入匹配池        {device_id, name}
    POST /api/v1/rank/poll      轮询撮合结果      {device_id}
    POST /api/v1/rank/report    上报对局结果      {device_id, room_id, result, duration}
    GET  /api/v1/rank/profile   查询天梯分/段位   ?device_id=xxx
    GET  /api/v1/health         健康检查

撮合成功返回 {room_id, opponent:{name,elo}, seed, host}；
两客户端据此用 ENet 直连（P2P 主机）开打，对局本体不占服务器计算。
"""

from fastapi import FastAPI
from pydantic import BaseModel

from rank_store import RankStore

app = FastAPI(title="Iron Commander Rank Server", version="1.0")
store = RankStore()


class QueueBody(BaseModel):
    device_id: str
    name: str = ""


class PollBody(BaseModel):
    device_id: str


class ReportBody(BaseModel):
    device_id: str
    room_id: str
    result: str = "win"
    duration: int = 0


@app.get("/api/v1/health")
def health():
    return {"status": "ok"}


@app.post("/api/v1/rank/queue")
def queue(body: QueueBody):
    return store.queue(body.device_id, body.name)


@app.post("/api/v1/rank/poll")
def poll(body: PollBody):
    return store.poll(body.device_id)


@app.post("/api/v1/rank/report")
def report(body: ReportBody):
    return store.report(body.device_id, body.room_id, body.result, body.duration)


@app.get("/api/v1/rank/profile")
def profile(device_id: str):
    return store.profile(device_id)
