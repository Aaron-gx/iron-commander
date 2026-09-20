# -*- coding: utf-8 -*-
"""程序化生成战斗音效 WAV（22050Hz 16bit 单声道），供 Godot 运行时直接解析。"""
import math
import os
import random
import struct
import wave

SR = 22050
random.seed(20260910)
OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "assets", "audio")


def write_wav(name, samples):
    os.makedirs(OUT, exist_ok=True)
    path = os.path.join(OUT, name + ".wav")
    clamped = [max(-1.0, min(1.0, s)) for s in samples]
    with wave.open(path, "wb") as f:
        f.setnchannels(1)
        f.setsampwidth(2)
        f.setframerate(SR)
        frames = b"".join(struct.pack("<h", int(s * 32767)) for s in clamped)
        f.writeframes(frames)
    print("wrote", path, len(clamped), "samples")


def sec(t):
    return int(t * SR)


def silence(t):
    return [0.0] * sec(t)


def mix(*tracks):
    n = max(len(t) for t in tracks)
    out = [0.0] * n
    for t in tracks:
        for i, s in enumerate(t):
            out[i] += s
    return out


def env_exp(n, k=8.0):
    return [math.exp(-k * i / n) for i in range(n)]


def sine(freq, t, amp=1.0):
    return [amp * math.sin(2 * math.pi * freq * i / SR) for i in range(sec(t))]


def sine_sweep(f0, f1, t, amp=1.0):
    n = sec(t)
    out = []
    phase = 0.0
    for i in range(n):
        f = f0 + (f1 - f0) * i / n
        phase += 2 * math.pi * f / SR
        out.append(amp * math.sin(phase))
    return out


def square_wave(freq, t, amp=0.5):
    out = []
    n = sec(t)
    for i in range(n):
        v = 1.0 if math.sin(2 * math.pi * freq * i / SR) >= 0 else -1.0
        out.append(amp * v)
    return out


def white_noise(t, amp=1.0):
    return [amp * random.uniform(-1, 1) for _ in range(sec(t))]


def brown_noise(t, amp=1.0):
    out = []
    v = 0.0
    for _ in range(sec(t)):
        v = (v + random.uniform(-0.08, 0.08)) * 0.995
        out.append(amp * v * 6.0)
    return out


def lowpass(samples, a=0.25):
    out = []
    prev = 0.0
    for s in samples:
        prev += a * (s - prev)
        out.append(prev)
    return out


def apply_env(samples, env):
    return [s * e for s, e in zip(samples, env)]


def concat(*parts):
    out = []
    for p in parts:
        out.extend(p)
    return out


# ---- 枪声：白噪爆发 + 低通 + 快速衰减 ----
def make_rifle():
    n = white_noise(0.16, 1.0)
    n = lowpass(n, 0.35)
    body = apply_env(n, env_exp(len(n), 11.0))
    crack = apply_env(white_noise(0.02, 0.8), env_exp(sec(0.02), 20.0))
    return mix(body, concat(crack, silence(0.14)))


# ---- 机枪：三连点射 ----
def make_mg():
    burst = apply_env(lowpass(white_noise(0.07, 1.0), 0.4), env_exp(sec(0.07), 9.0))
    gap = silence(0.045)
    return concat(burst, gap, burst, gap, burst, silence(0.05))


# ---- 迫击炮发射：低频闷响 ----
def make_mortar():
    thump = apply_env(sine_sweep(120, 55, 0.3, 1.0), env_exp(sec(0.3), 7.0))
    puff = apply_env(lowpass(white_noise(0.12, 0.5), 0.2), env_exp(sec(0.12), 12.0))
    return mix(thump, concat(puff, silence(0.18)))


# ---- 爆炸：棕噪 + 隆隆声 ----
def make_explosion():
    n = sec(1.1)
    boom = apply_env(brown_noise(1.1, 1.0), env_exp(n, 5.0))
    rumble = [0.5 * math.sin(2 * math.pi * (46 - i / n * 14) * i / SR) * math.exp(-3.5 * i / n) for i in range(n)]
    crack = apply_env(white_noise(0.05, 0.7), env_exp(sec(0.05), 18.0))
    return mix(boom, rumble, concat(crack, silence(1.05)))


# ---- 命中：短促闷响 ----
def make_hit():
    thud = apply_env(sine_sweep(160, 80, 0.09, 0.9), env_exp(sec(0.09), 10.0))
    noise = apply_env(lowpass(white_noise(0.06, 0.4), 0.3), env_exp(sec(0.06), 14.0))
    return mix(thud, noise)


# ---- UI ----
def make_click():
    return apply_env(sine(900, 0.05, 0.7), env_exp(sec(0.05), 10.0))


def make_select():
    return apply_env(sine_sweep(500, 880, 0.09, 0.6), env_exp(sec(0.09), 6.0))


def make_command():
    b1 = apply_env(sine(700, 0.05, 0.6), env_exp(sec(0.05), 8.0))
    b2 = apply_env(sine(950, 0.06, 0.6), env_exp(sec(0.06), 8.0))
    return concat(b1, b2)


def make_move():
    return apply_env(sine_sweep(420, 300, 0.12, 0.5), env_exp(sec(0.12), 5.0))


def make_alert():
    b1 = apply_env(square_wave(880, 0.09, 0.35), env_exp(sec(0.09), 5.0))
    b2 = apply_env(square_wave(880, 0.09, 0.35), env_exp(sec(0.09), 5.0))
    return concat(b1, silence(0.07), b2)


def make_levelup():
    notes = [392, 494, 587, 784]
    parts = []
    for i, f in enumerate(notes):
        parts.append(apply_env(sine(f, 0.11, 0.55) , env_exp(sec(0.11), 4.0)))
    return concat(*parts)


def make_victory():
    notes = [(523, 0.4), (659, 0.4), (784, 0.4), (1047, 0.7)]
    parts = []
    for f, t in notes:
        n = sec(t)
        tone = mix(sine(f, t, 0.4), apply_env(square_wave(f, t, 0.12), env_exp(n, 3.0)))
        parts.append(apply_env(tone, env_exp(n, 2.2)))
    return concat(*parts)


def make_defeat():
    notes = [(440, 0.5), (349, 0.5), (294, 0.5), (247, 0.9)]
    parts = []
    for f, t in notes:
        n = sec(t)
        parts.append(apply_env(mix(sine(f, t, 0.45), sine(f / 2, t, 0.25)), env_exp(n, 2.5)))
    return concat(*parts)


if __name__ == "__main__":
    write_wav("rifle", make_rifle())
    write_wav("mg", make_mg())
    write_wav("mortar", make_mortar())
    write_wav("explosion", make_explosion())
    write_wav("hit", make_hit())
    write_wav("click", make_click())
    write_wav("select", make_select())
    write_wav("command", make_command())
    write_wav("move", make_move())
    write_wav("alert", make_alert())
    write_wav("levelup", make_levelup())
    write_wav("victory", make_victory())
    write_wav("defeat", make_defeat())
    print("done")
