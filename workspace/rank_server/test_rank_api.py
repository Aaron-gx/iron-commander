"""天梯服务端自测（pytest）：撮合、ELO 结算、段位映射、防刷拦截。"""

import os
import sys
import time

sys.path.insert(0, os.path.dirname(__file__))

from elo import elo_delta, new_elo, rank_of  # noqa: E402
from rank_store import RankStore  # noqa: E402


def make_store(tmp_path, name="t.db"):
    return RankStore(str(tmp_path / name))


def test_elo_pure_functions():
    assert rank_of(1200) == "白银"
    assert rank_of(1199) == "青铜"
    assert rank_of(1800) == "大师"
    # 同分对局：胜 +16 / 负 -16（K=32 对称）
    assert elo_delta(1200, 1200, True) == 16
    assert elo_delta(1200, 1200, False) == -16
    # 守恒
    a, b = 1200, 1300
    assert new_elo(a, b, True) - a == -(new_elo(b, a, False) - b)


def test_queue_and_match(tmp_path):
    s = make_store(tmp_path)
    s.queue("devA", "甲")
    r = s.poll("devA")
    assert r["status"] == "waiting"
    s.queue("devB", "乙")
    ra, rb = s.poll("devA"), s.poll("devB")
    assert ra["status"] == "matched" and rb["status"] == "matched"
    assert ra["room_id"] == rb["room_id"]
    assert ra["seed"] == rb["seed"] and ra["seed"] != 0
    assert ra["host"] != rb["host"]


def test_report_and_elo(tmp_path):
    s = make_store(tmp_path)
    s.queue("devA"), s.queue("devB")
    ra, rb = s.poll("devA"), s.poll("devB")
    room = ra["room_id"]
    win = s.report("devA", room, "win", 480)
    lose = s.report("devB", room, "loss", 480)
    assert win["delta"] > 0 and lose["delta"] < 0
    assert win["delta"] == -lose["delta"]
    assert s.profile("devA")["wins"] == 1
    assert s.profile("devB")["losses"] == 1


def test_report_twice_rejected(tmp_path):
    s = make_store(tmp_path)
    s.queue("devA"), s.queue("devB")
    room = s.poll("devA")["room_id"]
    s.report("devA", room, "win", 480)
    dup = s.report("devA", room, "win", 480)
    assert "detail" in dup and "重复上报" in dup["detail"]


def test_short_duration_rejected(tmp_path):
    s = make_store(tmp_path)
    s.queue("devA"), s.queue("devB")
    room = s.poll("devA")["room_id"]
    bad = s.report("devA", room, "win", 5)
    assert "detail" in bad and "刷分" in bad["detail"]


def test_report_rate_limit(tmp_path):
    s = make_store(tmp_path)
    s.queue("devA"), s.queue("devB")
    room1 = s.poll("devA")["room_id"]
    s.report("devA", room1, "win", 480)
    s.queue("devA"), s.queue("devB")
    room2 = s.poll("devA")["room_id"]
    freq = s.report("devA", room2, "win", 480)
    assert "detail" in freq and "频繁" in freq["detail"]


def test_room_one_shot(tmp_path):
    s = make_store(tmp_path)
    s.queue("devA"), s.queue("devB")
    room = s.poll("devA")["room_id"]
    s.report("devA", room, "win", 480)
    s._last_report["devB"] = 0.0  # 绕过频率限制，专注验证 room 一次性
    s.report("devB", room, "loss", 480)
    again = s.report("devA", room, "win", 480)
    assert "detail" in again


def test_delayed_match_within_window(tmp_path):
    s = make_store(tmp_path)
    s.queue("devA")
    time.sleep(0.01)
    s.queue("devB")
    assert s.poll("devA")["status"] == "matched"
