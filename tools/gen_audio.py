#!/usr/bin/env python3
"""Procedurally synthesize the small starter SFX set for Spectrum.
No external dependencies; writes mono 16-bit WAVs into assets/audio/.
"""
import math, random, struct, wave
from pathlib import Path

SR = 22050
OUT = Path(__file__).resolve().parent.parent / "assets" / "audio"

def save(name, samples):
    OUT.mkdir(parents=True, exist_ok=True)
    peak = max(1e-6, max(abs(s) for s in samples))
    scale = min(1.0, 0.92 / peak)
    path = OUT / f"{name}.wav"
    with wave.open(str(path), "wb") as w:
        w.setnchannels(1)
        w.setsampwidth(2)
        w.setframerate(SR)
        w.writeframes(b"".join(struct.pack("<h", int(max(-1, min(1, s * scale)) * 32767)) for s in samples))
    print(f"{path.name}: {len(samples)/SR:.2f}s")

def env(t, attack, decay):
    if t < attack:
        return t / max(attack, 1e-5)
    return math.exp(-(t - attack) / max(decay, 1e-5))

def s_fire():
    rng = random.Random(11)
    n = int(0.18 * SR)
    out = []
    phase = 0.0
    for i in range(n):
        t = i / SR
        f = 210 * math.exp(-t * 16) + 52
        phase += 2 * math.pi * f / SR
        body = math.sin(phase) * env(t, 0.002, 0.055)
        noise = (rng.random() * 2 - 1) * env(t, 0.001, 0.022)
        click = math.sin(2 * math.pi * 1400 * t) * env(t, 0.0005, 0.006) * 0.5
        out.append(body * 0.9 + noise * 0.45 + click)
    return out

def s_splat():
    rng = random.Random(23)
    n = int(0.28 * SR)
    out = []
    lp = 0.0
    phase = 0.0
    for i in range(n):
        t = i / SR
        white = rng.random() * 2 - 1
        lp += (white - lp) * 0.22
        f = 170 * math.exp(-t * 12) + 62
        phase += 2 * math.pi * f / SR
        squelch = math.sin(phase) * env(t, 0.004, 0.075)
        noise = lp * env(t, 0.002, 0.06) * 1.8
        out.append(squelch * 0.7 + noise)
    return out

def s_hit():
    n = int(0.09 * SR)
    out = []
    for i in range(n):
        t = i / SR
        s = (math.sin(2 * math.pi * 1250 * t) * 0.6
             + math.sin(2 * math.pi * 1870 * t) * 0.35) * env(t, 0.001, 0.018)
        out.append(s)
    return out

def s_jump():
    n = int(0.16 * SR)
    out = []
    phase = 0.0
    for i in range(n):
        t = i / SR
        f = 260 + 300 * (t / 0.16)
        phase += 2 * math.pi * f / SR
        out.append(math.sin(phase) * env(t, 0.01, 0.08) * 0.8)
    return out

def s_land():
    rng = random.Random(31)
    n = int(0.19 * SR)
    out = []
    phase = 0.0
    lp = 0.0
    for i in range(n):
        t = i / SR
        f = 95 * math.exp(-t * 11) + 44
        phase += 2 * math.pi * f / SR
        lp += ((rng.random() * 2 - 1) - lp) * 0.08
        out.append(math.sin(phase) * env(t, 0.003, 0.075) + lp * env(t, 0.002, 0.04))
    return out

def s_hurt():
    rng = random.Random(41)
    n = int(0.26 * SR)
    out = []
    phase = 0.0
    for i in range(n):
        t = i / SR
        f = 420 * math.exp(-t * 4.5) + 150
        phase += 2 * math.pi * f / SR
        s = math.sin(phase) * env(t, 0.004, 0.09) * 0.8
        s += (rng.random() * 2 - 1) * env(t, 0.002, 0.025) * 0.35
        out.append(s)
    return out

def s_pickup():
    freqs = [660, 880, 1320]
    n = int(0.28 * SR)
    out = []
    for i in range(n):
        t = i / SR
        k = min(2, int(t / 0.07))
        lt = t - k * 0.07
        f = freqs[k]
        out.append(math.sin(2 * math.pi * f * t) * env(lt, 0.005, 0.06) * 0.7)
    return out

def s_ui():
    n = int(0.055 * SR)
    return [math.sin(2 * math.pi * 920 * (i / SR)) * env(i / SR, 0.001, 0.012)
            for i in range(n)]

def s_round_start():
    n = int(0.55 * SR)
    out = []
    for i in range(n):
        t = i / SR
        s = (math.sin(2 * math.pi * 330 * t) + 0.5 * math.sin(2 * math.pi * 440 * t)
             + 0.25 * math.sin(2 * math.pi * 660 * t))
        out.append(s * env(t, 0.02, 0.22) * 0.6)
    return out

def s_ambient():
    # 4-second seamless low ship hum (frequencies are multiples of 0.25 Hz).
    n = 4 * SR
    rng = random.Random(71)
    out = []
    lp = 0.0
    for i in range(n):
        t = i / SR
        hum = (math.sin(2 * math.pi * 55 * t) * 0.35
               + math.sin(2 * math.pi * 82.5 * t) * 0.18
               + math.sin(2 * math.pi * 110 * t) * 0.08)
        lp += ((rng.random() * 2 - 1) - lp) * 0.01
        air = math.sin(2 * math.pi * 0.25 * t) * 0.05
        out.append(hum + lp * 0.5 + air)
    return out

if __name__ == "__main__":
    for name, fn in [
        ("fire", s_fire), ("splat", s_splat), ("hit", s_hit),
        ("jump", s_jump), ("land", s_land), ("hurt", s_hurt),
        ("pickup", s_pickup), ("ui", s_ui), ("round_start", s_round_start),
        ("ambient", s_ambient)]:
        save(name, fn())
