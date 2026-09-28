"""ELO 计算与段位映射（纯函数，便于单测）。"""

K = 32
START_ELO = 1200
MIN_DURATION = 60          # 防刷：对局时长下限（秒）
REPORT_COOLDOWN = 30.0     # 防刷：上报最小间隔（秒）

# 段位（映射现有 7 军衔的前 6 档）
TIERS = [
    (1800, "大师"),
    (1650, "钻石"),
    (1500, "白金"),
    (1350, "黄金"),
    (1200, "白银"),
    (0, "青铜"),
]


def rank_of(elo: int) -> str:
    for threshold, name in TIERS:
        if elo >= threshold:
            return name
    return "青铜"


def expected_score(a: float, b: float) -> float:
    """A 的期望胜率。"""
    return 1.0 / (1.0 + 10 ** ((b - a) / 400.0))


def elo_delta(a: float, b: float, won: bool, k: int = K) -> int:
    """A 的积分变化量（胜为正、负为负，且 A/B 对称守恒）。"""
    return int(round(k * ((1.0 if won else 0.0) - expected_score(a, b))))


def new_elo(a: float, b: float, won: bool, k: int = K) -> int:
    return int(round(a + elo_delta(a, b, won, k)))
