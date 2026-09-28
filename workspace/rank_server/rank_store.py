"""SQLite 持久层与匹配池撮合逻辑。"""

import json
import os
import sqlite3
import time
import uuid

from elo import MIN_DURATION, REPORT_COOLDOWN, elo_delta, new_elo, rank_of

DB_PATH = os.environ.get("RANK_DB", os.path.join(os.path.dirname(__file__), "rank.db"))

SCHEMA = """
CREATE TABLE IF NOT EXISTS player_rank (
    device_id  TEXT PRIMARY KEY,
    name       TEXT,
    elo        INTEGER DEFAULT 1200,
    wins       INTEGER DEFAULT 0,
    losses     INTEGER DEFAULT 0,
    streak     INTEGER DEFAULT 0,
    updated_at INTEGER
);
CREATE TABLE IF NOT EXISTS match_queue (
    device_id  TEXT PRIMARY KEY,
    ticket     TEXT,
    enqueued_at INTEGER
);
CREATE TABLE IF NOT EXISTS match_rooms (
    room_id    TEXT PRIMARY KEY,
    seed       INTEGER,
    player_a   TEXT,
    player_b   TEXT,
    host       TEXT,
    elo_a      INTEGER DEFAULT 1200,
    elo_b      INTEGER DEFAULT 1200,
    reported   TEXT DEFAULT '{}',
    created_at INTEGER
);
"""


class RankStore:
    def __init__(self, db_path: str = DB_PATH):
        self.db_path = db_path
        self.conn = sqlite3.connect(db_path, check_same_thread=False)
        self.conn.row_factory = sqlite3.Row
        self.conn.executescript(SCHEMA)
        self.conn.commit()
        self._last_report = {}

    # ---------------- 档案 ----------------

    def ensure(self, device_id: str, name: str = "") -> dict:
        cur = self.conn.execute("SELECT * FROM player_rank WHERE device_id=?", (device_id,))
        row = cur.fetchone()
        if row is None:
            self.conn.execute(
                "INSERT INTO player_rank(device_id,name,elo,updated_at) VALUES(?,?,?,?)",
                (device_id, name or "指挥官", 1200, int(time.time())))
            self.conn.commit()
            row = self.conn.execute(
                "SELECT * FROM player_rank WHERE device_id=?", (device_id,)).fetchone()
        return dict(row)

    def profile(self, device_id: str) -> dict:
        p = self.ensure(device_id)
        p["rank"] = rank_of(p["elo"])
        return p

    # ---------------- 匹配池 ----------------

    def queue(self, device_id: str, name: str) -> dict:
        prof = self.ensure(device_id, name)
        ticket = "tk-" + uuid.uuid4().hex[:12]
        self.conn.execute(
            "INSERT OR REPLACE INTO match_queue(device_id,ticket,enqueued_at) VALUES(?,?,?)",
            (device_id, ticket, int(time.time())))
        self.conn.commit()
        return {"ticket": ticket, "elo": prof["elo"], "rank": rank_of(prof["elo"])}

    def poll(self, device_id: str) -> dict:
        self._match_pair()
        row = self.conn.execute(
            "SELECT room_id,host,seed,player_a,player_b FROM match_rooms "
            "WHERE player_a=? OR player_b=?", (device_id, device_id)).fetchone()
        if row is None:
            n = self.conn.execute("SELECT COUNT(*) c FROM match_queue").fetchone()["c"]
            return {"status": "waiting", "queued": n}
        opp = row["player_b"] if row["player_a"] == device_id else row["player_a"]
        opp_prof = self.profile(opp)
        return {
            "status": "matched",
            "room_id": row["room_id"],
            "seed": row["seed"],
            "opponent": {"name": opp_prof["name"], "elo": opp_prof["elo"]},
            "host": "me" if row["host"] == device_id else "opponent",
        }

    def _match_pair(self) -> None:
        rows = self.conn.execute(
            "SELECT device_id FROM match_queue ORDER BY enqueued_at").fetchall()
        if len(rows) < 2:
            return
        a, b = rows[0]["device_id"], rows[1]["device_id"]
        self.conn.execute("DELETE FROM match_queue WHERE device_id IN (?,?)", (a, b))
        pa, pb = self.profile(a), self.profile(b)
        host = a if pa["elo"] >= pb["elo"] else b
        room_id = "room-" + uuid.uuid4().hex[:12]
        seed = int(time.time() * 1000) % 900000 + 100000
        # 记录撮合时刻的双方积分：结算必须基于赛前积分，才能保证双方加减分严格对称守恒
        self.conn.execute(
            "INSERT INTO match_rooms(room_id,seed,player_a,player_b,host,elo_a,elo_b,created_at)"
            " VALUES(?,?,?,?,?,?,?,?)",
            (room_id, seed, a, b, host, pa["elo"], pb["elo"], int(time.time())))
        self.conn.commit()

    # ---------------- 结算 ----------------

    def report(self, device_id: str, room_id: str, result: str, duration: int) -> dict:
        row = self.conn.execute(
            "SELECT * FROM match_rooms WHERE room_id=?", (room_id,)).fetchone()
        if row is None:
            return {"detail": "对局不存在或已结算（room_id 一次性）"}
        if device_id not in (row["player_a"], row["player_b"]):
            return {"detail": "非本对局参战者"}
        reported = json.loads(row["reported"] or "{}")
        if device_id in reported:
            return {"detail": "重复上报被拒绝"}
        now = time.time()
        last = self._last_report.get(device_id, 0.0)
        if now - last < REPORT_COOLDOWN:
            return {"detail": "上报过于频繁，被防刷规则拦截"}
        self._last_report[device_id] = now
        if duration < MIN_DURATION:
            return {"detail": "对局时长不足 %d 秒，判定为刷分" % MIN_DURATION}

        opp = row["player_b"] if row["player_a"] == device_id else row["player_a"]
        me = self.ensure(device_id)
        self.ensure(opp)
        is_a = row["player_a"] == device_id
        ea = row["elo_a"] if is_a else row["elo_b"]
        eb = row["elo_b"] if is_a else row["elo_a"]
        won = result == "win"
        delta = elo_delta(ea, eb, won)
        new = max(100, min(3000, int(me["elo"]) + delta))
        wins = me["wins"] + (1 if won else 0)
        losses = me["losses"] + (0 if won else 1)
        streak = max(1, me["streak"] + 1) if won else min(-1, me["streak"] - 1)
        self.conn.execute(
            "UPDATE player_rank SET elo=?,wins=?,losses=?,streak=?,updated_at=? "
            "WHERE device_id=?",
            (new, wins, losses, streak, int(time.time()), device_id))
        reported[device_id] = True
        self.conn.execute("UPDATE match_rooms SET reported=? WHERE room_id=?",
                          (json.dumps(reported), room_id))
        self.conn.commit()
        if len(reported) >= 2:
            self.conn.execute("DELETE FROM match_rooms WHERE room_id=?", (room_id,))
            self.conn.commit()
        return {"elo": new, "delta": delta, "rank": rank_of(new),
                "wins": wins, "losses": losses, "streak": streak}

    def close(self) -> None:
        self.conn.close()
