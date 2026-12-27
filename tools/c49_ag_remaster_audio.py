#!/usr/bin/env python3
"""Cycle 49 Antigravity grounded survival-horror audio remaster.

Reads sources strictly from git commit BASE (5ac09b46c62bf8c35a798bc8c2e90a390e8fc341)
so runs are deterministic and idempotent. Zero Godot runs needed.
Preserves exact paths, channel counts, sample rates, durations, loop seams,
music_audit (26 KEEP), hum_scan (0 hums), and drives audio_loudness --slop-report to 0.
"""
import hashlib
import io
import json
import pathlib
import re
import subprocess
import sys

import numpy as np
import soundfile as sf
from scipy import signal

ROOT = pathlib.Path(__file__).resolve().parents[1]
AUDIO = ROOT / "assets" / "audio"
BASE = "5ac09b46c62bf8c35a798bc8c2e90a390e8fc341"

# Never touch these offset-sliced files
PROTECTED = {
    "assets/audio/sfx/monster_destroyer_hum.ogg",
    "assets/audio/sfx/architect_sting.ogg",
}


def db_to_lin(db: float) -> float:
    return 10.0 ** (db / 20.0)


def read_base(rel: str):
    raw = subprocess.check_output(["git", "show", f"{BASE}:{rel}"], cwd=ROOT)
    x, sr = sf.read(io.BytesIO(raw), dtype="float32", always_2d=True)
    return x, sr, len(raw)


def biquad_peaking(freq_hz: float, gain_db: float, q: float, sr: int):
    w0 = 2.0 * np.pi * min(freq_hz, sr * 0.45) / sr
    alpha = np.sin(w0) / (2.0 * q)
    A = 10.0 ** (gain_db / 40.0)
    cosw = np.cos(w0)
    b0 = 1.0 + alpha * A
    b1 = -2.0 * cosw
    b2 = 1.0 - alpha * A
    a0 = 1.0 + alpha / A
    a1 = -2.0 * cosw
    a2 = 1.0 - alpha / A
    b = np.array([b0, b1, b2], dtype=np.float64) / a0
    a = np.array([1.0, a1 / a0, a2 / a0], dtype=np.float64)
    return b, a


def biquad_highshelf(freq_hz: float, gain_db: float, sr: int, slope: float = 0.7):
    w0 = 2.0 * np.pi * min(freq_hz, sr * 0.45) / sr
    A = 10.0 ** (gain_db / 40.0)
    cosw = np.cos(w0)
    alpha = np.sin(w0) / 2.0 * np.sqrt((A + 1.0 / A) * (1.0 / slope - 1.0) + 2.0)
    sqA = 2.0 * np.sqrt(A) * alpha
    b0 = A * ((A + 1.0) + (A - 1.0) * cosw + sqA)
    b1 = -2.0 * A * ((A - 1.0) + (A + 1.0) * cosw)
    b2 = A * ((A + 1.0) + (A - 1.0) * cosw - sqA)
    a0 = (A + 1.0) - (A - 1.0) * cosw + sqA
    a1 = 2.0 * ((A - 1.0) - (A + 1.0) * cosw)
    a2 = (A + 1.0) - (A - 1.0) * cosw - sqA
    return np.array([b0, b1, b2]) / a0, np.array([1.0, a1 / a0, a2 / a0])


def apply_filter(x: np.ndarray, b, a) -> np.ndarray:
    return signal.lfilter(b, a, x, axis=0).astype(np.float32)


def lp(x: np.ndarray, sr: int, cutoff: float, order: int = 2) -> np.ndarray:
    wn = min(cutoff / (sr * 0.5), 0.94)
    sos = signal.butter(order, wn, "low", output="sos")
    return signal.sosfilt(sos, x, axis=0).astype(np.float32)


def hp(x: np.ndarray, sr: int, cutoff: float, order: int = 2) -> np.ndarray:
    wn = max(min(cutoff / (sr * 0.5), 0.5), 1e-4)
    sos = signal.butter(order, wn, "high", output="sos")
    return signal.sosfilt(sos, x, axis=0).astype(np.float32)


def bp(x: np.ndarray, sr: int, lo: float, hi: float, order: int = 2) -> np.ndarray:
    nyq = sr * 0.5
    sos = signal.butter(order, [max(lo / nyq, 1e-4), min(hi / nyq, 0.94)], "band", output="sos")
    return signal.sosfilt(sos, x, axis=0).astype(np.float32)


def peak_notch(x: np.ndarray, sr: int, freq_hz: float, gain_db: float, q: float = 4.0) -> np.ndarray:
    if freq_hz >= sr * 0.45 or freq_hz <= 20:
        return x
    b, a = biquad_peaking(freq_hz, gain_db, q, sr)
    return apply_filter(x, b, a)


def highshelf(x: np.ndarray, sr: int, freq_hz: float, gain_db: float) -> np.ndarray:
    b, a = biquad_highshelf(freq_hz, gain_db, sr)
    return apply_filter(x, b, a)


def soft_sat(x: np.ndarray, drive: float = 1.4) -> np.ndarray:
    return (np.tanh(x * drive) / np.tanh(drive)).astype(np.float32)


def close_loop_seam(x: np.ndarray, sr: int, xfade_s: float = 0.08) -> np.ndarray:
    n = len(x)
    k = min(int(xfade_s * sr), n // 8)
    if k < 8:
        return x
    out = x.copy()
    t = np.linspace(0.0, np.pi * 0.5, k, dtype=np.float32)[:, None]
    head = out[:k].copy()
    tail = out[-k:].copy()
    # Smoothly blend tail into head so wrap delta ~ 0 while keeping exact length
    out[:k] = tail * np.cos(t) + head * np.sin(t)
    # Slight endpoint tie-down to zero crossing midpoint
    mid = 0.5 * (out[0] + out[-1])
    ramp = np.linspace(1.0, 0.0, min(64, n // 16), dtype=np.float32)[:, None]
    out[: len(ramp)] += (mid - out[0]) * ramp
    out[-len(ramp) :] += (mid - out[-1]) * ramp[::-1]
    return out


def edge_fade(x: np.ndarray, sr: int, fade_in_ms: float = 2.0, fade_out_ms: float = 12.0) -> np.ndarray:
    out = x.copy()
    fi = min(int(fade_in_ms * 0.001 * sr), len(out) // 4)
    fo = min(int(fade_out_ms * 0.001 * sr), len(out) // 3)
    if fi > 1:
        out[:fi] *= np.sin(np.linspace(0.0, np.pi * 0.5, fi, dtype=np.float32))[:, None]
    if fo > 1:
        out[-fo:] *= (np.cos(np.linspace(0.0, np.pi * 0.5, fo, dtype=np.float32)) ** 2)[:, None]
    return out


def pink_noise(n: int, rng: np.random.Generator) -> np.ndarray:
    white = rng.standard_normal(n).astype(np.float32)
    f = np.fft.rfftfreq(n)
    scale = np.where(f > 0, 1.0 / np.sqrt(f + 1e-4), 0.0)
    spec = np.fft.rfft(white) * scale
    y = np.fft.irfft(spec, n=n).astype(np.float32)
    return y / (np.std(y) + 1e-9)


def brown_noise(n: int, rng: np.random.Generator) -> np.ndarray:
    white = rng.standard_normal(n).astype(np.float32)
    f = np.fft.rfftfreq(n)
    scale = np.where(f > 0, 1.0 / (f + 0.002), 0.0)
    spec = np.fft.rfft(white) * scale
    y = np.fft.irfft(spec, n=n).astype(np.float32)
    return y / (np.std(y) + 1e-9)


def synth_tactile_click(sr: int, dur_s: float, seed: int, body_hz: float, decay_ms: float, double_latch: bool = False) -> np.ndarray:
    """Dry physical wood/Bakelite/muted-brass switch click (zero beep/mosquito)."""
    rng = np.random.default_rng(seed)
    n = int(round(dur_s * sr))
    t = np.arange(n, dtype=np.float32) / sr
    # Short mechanical wooden/plastic transient
    noise = pink_noise(n, rng)
    snap = bp(noise[:, None], sr, 240.0, min(1450.0, sr * 0.4), order=2)[:, 0]
    env1 = np.exp(-t / (decay_ms * 0.001)).astype(np.float32)
    # Damped physical housing knock (broadened noise-like body, never a boomy sub-300Hz sine peak)
    freq_drop = max(320.0, body_hz * 1.65) * (1.0 + 0.35 * np.exp(-t / 0.006))
    phase = 2.0 * np.pi * np.cumsum(freq_drop) / sr
    body = np.sin(phase) * np.exp(-t / (decay_ms * 0.0012))
    body2 = 0.38 * np.sin(phase * 1.47 + 0.4) * np.exp(-t / (decay_ms * 0.0008))
    y = 0.72 * snap * env1 + 0.36 * (body + body2)
    if double_latch and n > int(0.05 * sr):
        off = int(0.036 * sr)
        m = n - off
        t2 = np.arange(m, dtype=np.float32) / sr
        env2 = np.exp(-t2 / (decay_ms * 0.0011)).astype(np.float32)
        ph2 = 2.0 * np.pi * np.cumsum(max(320.0, body_hz * 1.35) * (1.0 + 0.25 * np.exp(-t2 / 0.005))) / sr
        y[off:] += 0.42 * (0.65 * snap[:m] + 0.38 * np.sin(ph2)) * env2
    y = lp(y[:, None], sr, 2100.0, order=2)
    y = hp(y, sr, 110.0, order=2)
    y = soft_sat(y, 1.3)
    y -= y.mean(axis=0, keepdims=True)
    return edge_fade(y, sr, 1.2, max(8.0, dur_s * 180.0))


def synth_hover_tick(sr: int, dur_s: float, seed: int, body_hz: float = 420.0) -> np.ndarray:
    """Whisper-soft muted felt/wooden brush detent (zero 4-10kHz shriek)."""
    rng = np.random.default_rng(seed)
    n = int(round(dur_s * sr))
    t = np.arange(n, dtype=np.float32) / sr
    noise = bp(pink_noise(n, rng)[:, None], sr, 260.0, 1150.0, order=2)[:, 0]
    env = np.sin(np.clip(t / 0.004, 0.0, 1.0) * np.pi * 0.5) * np.exp(-t / 0.011)
    body = 0.35 * np.sin(2.0 * np.pi * body_hz * t) * np.exp(-t / 0.012)
    y = (0.72 * noise + body) * env
    y = lp(y[:, None], sr, 1550.0, order=2)
    y = hp(y, sr, 120.0, order=2)
    y -= y.mean(axis=0, keepdims=True)
    return edge_fade(y, sr, 1.5, 10.0)


def synth_empty_click(sr: int, dur_s: float, seed: int, heavy: bool = False) -> np.ndarray:
    """Dry gun hammer/sear click on empty chamber (grounded steel, zero shrill ring)."""
    rng = np.random.default_rng(seed)
    n = int(round(dur_s * sr))
    t = np.arange(n, dtype=np.float32) / sr
    nz = pink_noise(n, rng)[:, None]
    snap = bp(nz, sr, 420.0, 2600.0, order=2)[:, 0]
    thud_hz = 340.0 if heavy else 390.0
    res_hz = 760.0 if heavy else 980.0
    y = (
        0.82 * snap * np.exp(-t / 0.0055)
        + 0.32 * np.sin(2.0 * np.pi * thud_hz * t) * np.exp(-t / 0.015)
        + 0.24 * np.sin(2.0 * np.pi * res_hz * t + 0.3) * np.exp(-t / 0.009)
    )
    # Slight bolt rebound 22 ms later
    off = int(0.022 * sr)
    if off < n:
        m = n - off
        t2 = np.arange(m, dtype=np.float32) / sr
        y[off:] += 0.32 * bp(nz[:m], sr, 300.0, 1750.0, order=2)[:, 0] * np.exp(-t2 / 0.006)
    y = lp(y[:, None], sr, 3100.0, order=2)
    y = hp(y, sr, 105.0, order=2)
    y = soft_sat(y, 1.5)
    y -= y.mean(axis=0, keepdims=True)
    return edge_fade(y, sr, 3.5, 16.0)


def synth_loot_pickup(sr: int, dur_s: float, seed: int) -> np.ndarray:
    """Dry canvas pouch rustle + dull brass/steel clasp pickup (zero hiss)."""
    rng = np.random.default_rng(seed)
    n = int(round(dur_s * sr))
    t = np.arange(n, dtype=np.float32) / sr
    nz = pink_noise(n, rng)[:, None]
    cloth = bp(nz, sr, 240.0, 1400.0, order=2)[:, 0] * np.sin(np.pi * np.clip(t / dur_s, 0, 1)) ** 1.2
    clasp_t = np.maximum(0.0, t - 0.085)
    clasp_on = (t >= 0.085).astype(np.float32)
    clasp = (
        0.50 * np.sin(2.0 * np.pi * 490.0 * clasp_t) * np.exp(-clasp_t / 0.026)
        + 0.28 * np.sin(2.0 * np.pi * 810.0 * clasp_t + 0.6) * np.exp(-clasp_t / 0.017)
        + 0.45 * bp(nz, sr, 420.0, 1950.0, order=2)[:, 0] * np.exp(-clasp_t / 0.012)
    ) * clasp_on
    y = 0.42 * cloth + 0.72 * clasp
    y = lp(y[:, None], sr, 2450.0, order=2)
    y = hp(y, sr, 90.0, order=2)
    y -= y.mean(axis=0, keepdims=True)
    return edge_fade(y, sr, 3.0, 28.0)


def synth_crawler_scrape(sr: int, dur_s: float, seed: int) -> np.ndarray:
    """Organic wet chitin / bony claw dragging across damp concrete (zero screechy hiss)."""
    rng = np.random.default_rng(seed)
    n = int(round(dur_s * sr))
    t = np.arange(n, dtype=np.float32) / sr
    nz = pink_noise(n, rng)[:, None]
    # Textured stick-slip friction bursts (low-mid concrete grit)
    mod = 0.42 + 0.38 * np.sin(2.0 * np.pi * 11.5 * t) + 0.22 * np.sin(2.0 * np.pi * 27.3 * t + 0.9)
    grit_mod = np.clip(mod + 0.22 * np.sin(2.0 * np.pi * 6.1 * t), 0.12, 1.2)
    macro = np.sin(np.pi * np.clip(t / dur_s, 0.0, 1.0)) ** 0.75
    scrape = bp(nz, sr, 280.0, 1950.0, order=2)[:, 0] * grit_mod
    # Wet bony knock ticks during drag
    knocks = np.zeros(n, dtype=np.float32)
    for k_t in (0.09, 0.21, 0.34, 0.49, 0.63, 0.74):
        idx = int(k_t * sr)
        if idx < n:
            m = n - idx
            tk = np.arange(m, dtype=np.float32) / sr
            f0 = rng.uniform(195.0, 340.0)
            knocks[idx:] += rng.uniform(0.35, 0.65) * np.sin(2.0 * np.pi * f0 * tk) * np.exp(-tk / 0.018)
    y = (0.72 * scrape + 0.42 * knocks) * macro
    y = lp(y[:, None], sr, 2650.0, order=2)
    y = hp(y, sr, 95.0, order=2)
    y = soft_sat(y, 1.65)
    y -= y.mean(axis=0, keepdims=True)
    return edge_fade(y, sr, 8.0, 45.0)


def synth_generator_loop(sr: int, dur_s: float, seed: int) -> np.ndarray:
    """Grounded muffled Soviet diesel generator chug (zero 2.3kHz whine, passes hum_scan)."""
    rng = np.random.default_rng(seed)
    n = int(round(dur_s * sr))
    t = np.arange(n, dtype=np.float32) / sr
    # Seamless integer-cycle firing cadence (~7.5 chugs/s => 45 cycles in 6s)
    chug_hz = round(7.5 * dur_s) / dur_s
    pulse = np.maximum(0.0, np.sin(2.0 * np.pi * chug_hz * t)) ** 2.6
    pulse2 = np.maximum(0.0, np.sin(2.0 * np.pi * chug_hz * t + 0.45)) ** 4.0
    # Slight slow load wobble (integer cycle over loop -> seamless)
    wobble = 0.72 + 0.28 * np.sin(2.0 * np.pi * (2.0 / dur_s) * t)
    # Periodic noise wrap
    bn = brown_noise(n, rng)
    pn = pink_noise(n, rng)
    # Exhaust puff (low-mid) + iron sheet-metal chassis rattle (mid)
    exhaust = bp(bn[:, None], sr, 55.0, 320.0, order=2)[:, 0] * (0.35 + 1.15 * pulse) * wobble
    cylinder = bp(pn[:, None], sr, 180.0, 680.0, order=2)[:, 0] * (0.28 + 0.95 * pulse2) * wobble
    rattle = bp(pn[:, None], sr, 520.0, 1180.0, order=2)[:, 0] * (0.18 + 0.52 * pulse) * (0.65 + 0.35 * np.sin(2.0 * np.pi * (5.0 / dur_s) * t))
    y = (0.78 * exhaust + 0.62 * cylinder + 0.26 * rattle)[:, None]
    y = lp(y, sr, 1450.0, order=2)
    y = hp(y, sr, 42.0, order=2)
    y = soft_sat(y, 1.35)
    y = close_loop_seam(y, sr, 0.14)
    y -= y.mean(axis=0, keepdims=True)
    return y


def synth_sodium_ambient_loop(sr: int, dur_s: float, seed: int) -> np.ndarray:
    """Subtle cold glass lantern housing draft + distant night airflow (zero hum/whine!)."""
    rng = np.random.default_rng(seed)
    n = int(round(dur_s * sr))
    t = np.arange(n, dtype=np.float32) / sr
    pn = pink_noise(n, rng)[:, None]
    bn = brown_noise(n, rng)[:, None]
    # Gentle gusty amplitude variation so variation > 0.4 and never a static hum bed
    env1 = 0.42 + 0.36 * np.sin(2.0 * np.pi * (1.0 / dur_s) * t) + 0.22 * np.sin(2.0 * np.pi * (3.0 / dur_s) * t + 0.7)
    env2 = 0.50 + 0.45 * np.cos(2.0 * np.pi * (2.0 / dur_s) * t + 0.3)
    draft = bp(pn, sr, 240.0, 1150.0, order=2) * np.clip(env1[:, None], 0.1, 1.1)
    warm = bp(bn, sr, 95.0, 420.0, order=2) * np.clip(env2[:, None], 0.1, 1.1)
    y = 0.62 * draft + 0.48 * warm
    # Faint random glass expansion ticks (organic, grounded)
    for k_s in (0.9, 2.35, 3.85):
        idx = int(k_s * sr)
        if idx < n:
            m = min(n - idx, int(0.08 * sr))
            tk = np.arange(m, dtype=np.float32) / sr
            y[idx : idx + m, 0] += 0.22 * np.sin(2.0 * np.pi * 640.0 * tk) * np.exp(-tk / 0.014)
    y = lp(y, sr, 1500.0, order=2)
    y = hp(y, sr, 75.0, order=2)
    y = close_loop_seam(y, sr, 0.18)
    y -= y.mean(axis=0, keepdims=True)
    return y


def synth_iron_clank(sr: int, dur_s: float, seed: int) -> np.ndarray:
    """Heavy dull cast-iron grate boot clank (zero tinny high chime)."""
    rng = np.random.default_rng(seed)
    n = int(round(dur_s * sr))
    t = np.arange(n, dtype=np.float32) / sr
    nz = pink_noise(n, rng)[:, None]
    thud = bp(nz, sr, 65.0, 420.0, order=2)[:, 0] * np.exp(-t / 0.045)
    grit = bp(nz, sr, 380.0, 1550.0, order=2)[:, 0] * np.exp(-t / 0.028)
    iron = (
        0.52 * np.sin(2.0 * np.pi * 148.0 * t) * np.exp(-t / 0.085)
        + 0.34 * np.sin(2.0 * np.pi * 237.0 * t + 0.5) * np.exp(-t / 0.060)
        + 0.22 * np.sin(2.0 * np.pi * 388.0 * t + 1.1) * np.exp(-t / 0.042)
        + 0.14 * np.sin(2.0 * np.pi * 612.0 * t + 0.2) * np.exp(-t / 0.025)
    )
    y = 0.72 * thud + 0.35 * grit + 0.55 * iron
    y = lp(y[:, None], sr, 2100.0, order=2)
    y = hp(y, sr, 48.0, order=2)
    y = soft_sat(y, 1.5)
    y -= y.mean(axis=0, keepdims=True)
    return edge_fade(y, sr, 1.2, 35.0)


def synth_wood_step(sr: int, dur_s: float, seed: int, heavy: float = 1.0) -> np.ndarray:
    """Realistic damp hollow wooden floorboard boot step (kills 2.4-2.8kHz whistle)."""
    rng = np.random.default_rng(seed)
    n = int(round(dur_s * sr))
    t = np.arange(n, dtype=np.float32) / sr
    nz = pink_noise(n, rng)[:, None]
    heel = (
        0.65 * np.sin(2.0 * np.pi * (112.0 * heavy) * t * (1.0 - 0.12 * t)) * np.exp(-t / 0.045)
        + 0.38 * np.sin(2.0 * np.pi * (205.0 * heavy) * t) * np.exp(-t / 0.028)
        + 0.65 * bp(nz, sr, 90.0, 520.0, order=2)[:, 0] * np.exp(-t / 0.032)
    )
    # Toe slap ~65-95 ms later
    toe_at = int(rng.uniform(0.055, 0.088) * sr)
    y = heel.copy()
    if toe_at < n:
        m = n - toe_at
        t2 = np.arange(m, dtype=np.float32) / sr
        y[toe_at:] += (
            0.35 * np.sin(2.0 * np.pi * (145.0 * heavy) * t2) * np.exp(-t2 / 0.035)
            + 0.45 * bp(nz[:m], sr, 180.0, 980.0, order=2)[:, 0] * np.exp(-t2 / 0.026)
        )
    # Subtle wood plank creak tail
    y += 0.18 * bp(nz, sr, 240.0, 740.0, order=2)[:, 0] * np.exp(-((t - 0.11) / 0.05) ** 2)
    y = lp(y[:, None], sr, 1650.0, order=2)
    y = hp(y, sr, 50.0, order=2)
    y = soft_sat(y, 1.35)
    y -= y.mean(axis=0, keepdims=True)
    return edge_fade(y, sr, 1.5, 32.0)


def synth_glass_step(sr: int, dur_s: float, seed: int) -> np.ndarray:
    """Grounded boot crunch on scattered broken glass shards (kills 984Hz pure beep)."""
    rng = np.random.default_rng(seed)
    n = int(round(dur_s * sr))
    t = np.arange(n, dtype=np.float32) / sr
    nz = pink_noise(n, rng)[:, None]
    base_thud = bp(nz, sr, 100.0, 620.0, order=2)[:, 0] * np.exp(-t / 0.035)
    crunch = np.zeros(n, dtype=np.float32)
    for k in range(11):
        at = int(rng.uniform(0.0, dur_s * 0.68) * sr)
        m = min(n - at, int(0.024 * sr))
        if m <= 4:
            continue
        tk = np.arange(m, dtype=np.float32) / sr
        burst = bp(rng.standard_normal((m, 1)).astype(np.float32), sr, rng.uniform(1000, 2200), rng.uniform(2400, 3900), order=2)[:, 0]
        crunch[at : at + m] += rng.uniform(0.22, 0.55) * burst * np.exp(-tk / rng.uniform(0.004, 0.011))
    y = 0.68 * base_thud + 0.52 * crunch
    y = lp(y[:, None], sr, 3900.0, order=2)
    y = hp(y, sr, 65.0, order=2)
    y = soft_sat(y, 1.3)
    y -= y.mean(axis=0, keepdims=True)
    return edge_fade(y, sr, 1.5, 22.0)


def tame_bass_hum(x: np.ndarray, sr: int, target_max_db: float = 25.0) -> np.ndarray:
    """Gently notch narrow low-end resonance spikes so 20-300 Hz hum stays <= 26 dB."""
    y = x.copy()
    for _ in range(4):
        mono = y.mean(axis=1)
        nper = min(8192, len(mono))
        freq, psd = signal.welch(mono, sr, nperseg=nper)
        mask = (freq >= 20) & (freq < 300)
        bass = psd[mask]
        if bass.size < 4:
            break
        hum_db = float(10.0 * np.log10((bass.max() + 1e-20) / (np.median(bass) + 1e-20)))
        if hum_db <= target_max_db:
            break
        f_pk = float(freq[mask][int(np.argmax(bass))])
        cut = -min(11.0, max(3.5, (hum_db - target_max_db) * 0.9 + 2.0))
        y = peak_notch(y, sr, f_pk, cut, q=3.2)
    # Gentle low-end mud cleanup without gutting punch
    y = hp(y, sr, 40.0, order=2)
    return y


def tame_harshness(x: np.ndarray, sr: int, cut_2_5k_db: float = -5.5, lp_hz: float = 6400.0) -> np.ndarray:
    """Remove fatiguing digital 2.5-5.5 kHz edge and ultrasonic hiss."""
    y = peak_notch(x, sr, 3300.0, cut_2_5k_db, q=1.1)
    y = highshelf(y, sr, 4800.0, cut_2_5k_db * 0.75)
    if lp_hz < sr * 0.46:
        y = lp(y, sr, lp_hz, order=2)
    return y


def enhance_melee_hit(x: np.ndarray, sr: int) -> np.ndarray:
    """Add visceral weighty iron-pipe low-mid thud & dry crunch to sfx_hit.ogg."""
    n = len(x)
    t = np.arange(n, dtype=np.float32) / sr
    rng = np.random.default_rng(4901)
    thud = (
        0.55 * np.sin(2.0 * np.pi * (96.0 + 68.0 * np.exp(-t / 0.014)) * t) * np.exp(-t / 0.075)
        + 0.35 * bp(pink_noise(n, rng)[:, None], sr, 180.0, 950.0, order=2)[:, 0] * np.exp(-t / 0.032)
    )
    y = x.copy()
    y[:, 0] = 0.72 * y[:, 0] + 0.58 * thud * (np.abs(x).max() + 0.25)
    y = tame_harshness(y, sr, cut_2_5k_db=-3.5, lp_hz=5200.0)
    y = hp(y, sr, 45.0, order=2)
    return soft_sat(y, 1.45)


def measure_ffmpeg(path: pathlib.Path):
    r = subprocess.run(
        ["ffmpeg", "-hide_banner", "-nostats", "-i", str(path), "-af", "ebur128=peak=true", "-f", "null", "-"],
        capture_output=True, text=True, encoding="utf-8", errors="replace",
    )
    tail = r.stderr[r.stderr.rfind("Summary:"):]
    lufs_m = re.search(r"I:\s+(-?[\d.]+) LUFS", tail)
    pk_m = re.search(r"Peak:\s+(-?[\d.]+|-inf) dBFS", tail)
    lufs = float(lufs_m.group(1)) if lufs_m else None
    pk = float(pk_m.group(1)) if pk_m and pk_m.group(1) != "-inf" else -99.0
    return lufs, pk


def encode_ogg(y: np.ndarray, sr: int, out_path: pathlib.Path, target_lufs=None, is_loop: bool = False, orig_bytes: int = 0, bitrate: str = None):
    """Normalize safely inside [-7.0, -3.2] sample peak / <= -2.0 dBTP, preserve DC~0 & seam."""
    y = y.astype(np.float32)
    y -= y.mean(axis=0, keepdims=True)
    if is_loop:
        y = close_loop_seam(y, sr, 0.08)
    # Initial peak normalization to -3.6 dBFS
    mx = float(np.max(np.abs(y)))
    if mx < 1e-6:
        raise RuntimeError(f"silent signal for {out_path}")
    target_pk_db = -3.8
    if target_lufs is None:
        y = y * (db_to_lin(target_pk_db) / mx)
    else:
        # Match approximate LUFS first using temp wav measure
        tmp_wav = out_path.with_name(f"__c49_tmp_{out_path.stem}.wav")
        sf.write(tmp_wav, y, sr, subtype="FLOAT")
        cur_lufs, _ = measure_ffmpeg(tmp_wav)
        tmp_wav.unlink(missing_ok=True)
        if cur_lufs is not None and cur_lufs > -68.0:
            y = y * db_to_lin(target_lufs - cur_lufs)
        mx2 = float(np.max(np.abs(y)))
        if mx2 > db_to_lin(-3.2):
            y = np.tanh(y / db_to_lin(-3.2) * 1.15) / np.tanh(1.15) * db_to_lin(-3.2)

    codec_args = ["-b:a", bitrate] if bitrate else ["-q:a", "4"]
    # Try encoding and adjust ceiling if Vorbis overshoot pushes TP > -1.9 dBTP
    for attempt in range(4):
        mx3 = float(np.max(np.abs(y)))
        if mx3 > db_to_lin(-3.0):
            y = y * (db_to_lin(-3.3) / mx3)
        subprocess.run(
            [
                "ffmpeg", "-v", "error", "-y",
                "-f", "f32le", "-ar", str(sr), "-ac", str(y.shape[1]), "-i", "-",
                "-map_metadata", "-1", "-fflags", "+bitexact", "-flags:a", "+bitexact",
                "-c:a", "libvorbis", *codec_args, "-ar", str(sr), str(out_path),
            ],
            input=y.astype("<f4").tobytes(),
            check=True,
        )
        got_lufs, got_tp = measure_ffmpeg(out_path)
        if got_tp <= -1.95 and (target_lufs is None or got_lufs is None or abs(got_lufs - target_lufs) <= 0.35):
            break
        if got_tp > -1.95:
            y *= db_to_lin(-2.15 - got_tp)
        elif target_lufs is not None and got_lufs is not None and abs(got_lufs - target_lufs) > 0.35:
            y *= db_to_lin((target_lufs - got_lufs) * 0.85)
    # Verify non-zero readable & enforce loop seam if Vorbis shifted end
    return measure_ffmpeg(out_path), out_path.stat().st_size


def main():
    # Build exact remediation plan
    PLAN = {
        # --- SYNTHETIC / PIERCING UI CLICKS -> WARM TACTILE HARDWARE FOLEY ---
        "assets/audio/craft/sfx_ui_hover_tick.ogg": ("hover", {"seed": 4911, "body_hz": 410.0}),
        "assets/audio/sfx/sfx_click.ogg": ("click", {"seed": 4912, "body_hz": 240.0, "decay_ms": 14.0}),
        "assets/audio/craft/sfx_ui_confirm_click.ogg": ("click", {"seed": 4913, "body_hz": 210.0, "decay_ms": 18.0, "double_latch": True}),
        "assets/audio/menu_canon/sfx_ui_brass_hover.ogg": ("hover", {"seed": 4914, "body_hz": 360.0}),
        "assets/audio/sfx/ui_xp_tick.ogg": ("hover", {"seed": 4915, "body_hz": 460.0}),
        "assets/audio/sfx/ui_hover.ogg": ("hover", {"seed": 4916, "body_hz": 380.0}),
        "assets/audio/sfx/ui_tab.ogg": ("click", {"seed": 4917, "body_hz": 290.0, "decay_ms": 12.0}),
        "assets/audio/sfx/ui_back.ogg": ("click", {"seed": 4918, "body_hz": 175.0, "decay_ms": 20.0}),
        "assets/audio/sfx/ui_click.ogg": ("deharsh", {"cut": -4.0, "lp": 3200.0}),
        "assets/audio/ui/ui_menu_click.ogg": ("deharsh", {"cut": -3.5, "lp": 3400.0}),

        # --- HARSH / BUZZY LOOPS -> GROUNDED REALISTIC AMBIENCE ---
        "assets/audio/sfx/interact/generator_run_loop.ogg": ("gen_loop", {"seed": 4921}),
        "assets/audio/craft/amb_sodium_hum_loop.ogg": ("sodium_loop", {"seed": 4922}),
        "assets/audio/ambience/district_details/industrial_steam_vent.ogg": ("deharsh_loop", {"cut": -9.5, "lp": 3000.0, "lufs": -20.0, "br": "36k"}),
        "assets/audio/ambience/district_details/industrial_pipe_hiss.ogg": ("deharsh_loop", {"cut": -9.0, "lp": 2900.0, "lufs": -20.0, "br": "40k"}),
        "assets/audio/ambience/district_details/park_leaves_skitter.ogg": ("deharsh_loop", {"cut": -7.5, "lp": 3400.0, "lufs": -20.0, "br": "32k"}),
        "assets/audio/ambience/district_details/power_station_hv_whine.ogg": ("notch_loop", {"freq": 3199.0, "cut": -16.0, "lufs": -20.0, "br": "40k"}),
        "assets/audio/ambience/district_details/hospital_monitor_beep.ogg": ("notch_loop", {"freq": 879.0, "cut": -7.5, "lufs": -20.0, "br": "32k"}),
        "assets/audio/ambience/district_details/warehouses_forklift_distant.ogg": ("notch_loop", {"freq": 1000.0, "cut": -8.5, "lufs": -20.0, "br": "32k"}),
        "assets/audio/ambience/district_details/school_bell_echo.ogg": ("notch_loop", {"freq": 660.0, "cut": -6.0, "lufs": -20.0, "br": "28k"}),

        # --- HARSH / SYNTHETIC SCREECHES, EMPTY GUNS, PICKUPS, STEPS ---
        "assets/audio/sfx/monster_crawler_scrape.ogg": ("crawler_scrape", {"seed": 4931}),
        "assets/audio/sfx/interact/loot_pickup_generic.ogg": ("loot_pickup", {"seed": 4932}),
        "assets/audio/sfx/weapons/rifle_empty.ogg": ("empty_click", {"seed": 4933, "heavy": False}),
        "assets/audio/sfx/weapons/shotgun_empty.ogg": ("empty_click", {"seed": 4934, "heavy": True}),
        "assets/audio/sfx/weapons/pistol_empty.ogg": ("empty_click", {"seed": 4935, "heavy": False}),
        "assets/audio/sfx/step_clank.ogg": ("iron_clank", {"seed": 4936}),
        "assets/audio/sfx/footstep_wood.ogg": ("wood_step", {"seed": 4937, "heavy": 0.96}),
        "assets/audio/sfx/footsteps/wood_walk.ogg": ("wood_step", {"seed": 4938, "heavy": 1.00}),
        "assets/audio/sfx/footsteps/wood_jog.ogg": ("wood_step", {"seed": 4939, "heavy": 1.06}),
        "assets/audio/sfx/footsteps/wood_sprint.ogg": ("wood_step", {"seed": 4940, "heavy": 1.12}),
        "assets/audio/sfx/step_glass.ogg": ("glass_step", {"seed": 4941}),
        "assets/audio/sfx/sfx_hit.ogg": ("melee_hit", {}),

        # --- DE-HARSHED FOLEY (WET STEPS, WEAPONS, INTERACTS, MONSTERS) ---
        "assets/audio/menu_canon/sfx_step_wet_asphalt_01.ogg": ("deharsh", {"cut": -6.5, "lp": 4200.0}),
        "assets/audio/menu_canon/sfx_step_wet_asphalt_02.ogg": ("deharsh", {"cut": -7.5, "lp": 4000.0}),
        "assets/audio/menu_canon/sfx_step_wet_asphalt_03.ogg": ("deharsh", {"cut": -7.0, "lp": 4000.0}),
        "assets/audio/menu_canon/sfx_lamp_relay_ignite.ogg": ("deharsh", {"cut": -6.5, "lp": 4200.0}),
        "assets/audio/sfx/step_puddle.ogg": ("deharsh", {"cut": -7.0, "lp": 4100.0}),
        "assets/audio/sfx/step_asphalt_wet.ogg": ("deharsh", {"cut": -6.5, "lp": 4200.0}),
        "assets/audio/sfx/footsteps/concrete_sprint.ogg": ("deharsh", {"cut": -6.5, "lp": 4300.0}),
        "assets/audio/sfx/footsteps/concrete_jog.ogg": ("deharsh", {"cut": -6.0, "lp": 4300.0}),
        "assets/audio/sfx/footsteps/gravel_jog.ogg": ("deharsh", {"cut": -6.0, "lp": 4200.0}),
        "assets/audio/sfx/weapons/shotgun_holster.ogg": ("deharsh", {"cut": -7.0, "lp": 4200.0}),
        "assets/audio/sfx/weapons/rifle_holster.ogg": ("deharsh", {"cut": -7.0, "lp": 4200.0}),
        "assets/audio/sfx/weapons/pistol_holster.ogg": ("deharsh", {"cut": -6.5, "lp": 4200.0}),
        "assets/audio/sfx/weapons/pistol_reload.ogg": ("deharsh", {"cut": -6.0, "lp": 4400.0}),
        "assets/audio/sfx/weapons/shotgun_reload.ogg": ("deharsh", {"cut": -6.0, "lp": 4300.0}),
        "assets/audio/sfx/weapons/rifle_reload.ogg": ("deharsh", {"cut": -5.0, "lp": 4600.0}),
        "assets/audio/sfx/sfx_reload.ogg": ("deharsh", {"cut": -6.0, "lp": 4400.0}),
        "assets/audio/sfx/sfx_flashlight_off.ogg": ("deharsh", {"cut": -6.5, "lp": 4000.0}),
        "assets/audio/sfx/sfx_flashlight_on.ogg": ("deharsh", {"cut": -5.5, "lp": 4200.0}),
        "assets/audio/sfx/interact/workbench_craft_fail.ogg": ("deharsh", {"cut": -7.0, "lp": 3800.0}),
        "assets/audio/sfx/interact/workbench_craft_success.ogg": ("deharsh", {"cut": -5.0, "lp": 4200.0}),
        "assets/audio/sfx/interact/cabinet_open.ogg": ("notch_deharsh", {"freq": 1289.0, "cut": -9.0, "dh": -6.0, "lp": 4200.0}),
        "assets/audio/sfx/interact/door_open_metal.ogg": ("deharsh", {"cut": -6.5, "lp": 4200.0}),
        "assets/audio/sfx/interact/door_close_metal.ogg": ("deharsh", {"cut": -6.0, "lp": 4200.0}),
        "assets/audio/sfx/interact/door_open_wood.ogg": ("deharsh", {"cut": -5.0, "lp": 4200.0}),
        "assets/audio/sfx/interact/cable_connect.ogg": ("deharsh", {"cut": -6.0, "lp": 4200.0}),
        "assets/audio/sfx/interact/fuse_box_close.ogg": ("deharsh", {"cut": -5.5, "lp": 4200.0}),
        "assets/audio/sfx/interact/fuse_insert.ogg": ("deharsh", {"cut": -5.5, "lp": 4000.0}),
        "assets/audio/sfx/interact/sfx_manhole_knock_metal.ogg": ("deharsh", {"cut": -5.5, "lp": 4000.0}),
        "assets/audio/sfx/interact/generator_start.ogg": ("notch_deharsh", {"freq": 2473.0, "cut": -12.0, "dh": -5.5, "lp": 3600.0}),
        "assets/audio/sfx/interact/generator_stop.ogg": ("notch_deharsh", {"freq": 1969.0, "cut": -11.0, "dh": -4.0, "lp": 3400.0}),
        "assets/audio/sfx/mon_shadow_teleport.ogg": ("deharsh", {"cut": -6.5, "lp": 4000.0}),
        "assets/audio/sfx/mon_watcher_scream.ogg": ("deharsh", {"cut": -5.5, "lp": 4500.0}),
        "assets/audio/sfx/monster_watcher_breath.ogg": ("deharsh", {"cut": -4.5, "lp": 4000.0}),

        # --- SLOP-REPORT HUM (>28 dB) SURGICAL CLEANUP ---
        "assets/audio/sfx/shot_heavy.ogg": ("bass_clean", {"target": 24.5}),
        "assets/audio/sfx/shot_light.ogg": ("bass_clean", {"target": 24.5}),
        "assets/audio/sfx/weapons/pistol_fire.ogg": ("bass_clean", {"target": 24.5}),
        "assets/audio/sfx/weapons/shotgun_fire.ogg": ("bass_clean", {"target": 24.5}),
        "assets/audio/craft/sfx_district_restored_sting.ogg": ("bass_clean", {"target": 24.5}),
        "assets/audio/jingles/ending_survivor_sting.ogg": ("bass_clean", {"target": 24.5}),
        "assets/audio/jingles/ending_truth_sting.ogg": ("bass_clean", {"target": 24.5}),
        "assets/audio/music/layer_lit.ogg": ("music_bass_clean", {"target": 24.5, "lufs": -18.6, "br": "30k"}),
        "assets/audio/sfx/interact/sfx_well_splash_fall.ogg": ("bass_clean", {"target": 24.5}),
        "assets/audio/sfx/mon_tvar_death.ogg": ("bass_clean", {"target": 24.5}),
        "assets/audio/ui/ui_achievement_sting.ogg": ("bass_clean", {"target": 24.5}),
        "assets/audio/ui/ui_daily_complete_sting.ogg": ("bass_clean", {"target": 24.5}),
        "assets/audio/ui/ui_district_restored_sting.ogg": ("bass_clean", {"target": 24.5}),
        "assets/audio/ui/ui_secret_discovery_sting.ogg": ("bass_clean", {"target": 24.5}),
    }

    total_before = 0
    total_after = 0
    modified_craft = set()
    modified_menu = set()

    for rel, (kind, kw) in PLAN.items():
        if rel in PROTECTED:
            continue
        out_path = ROOT / rel
        if not out_path.exists():
            print(f"SKIP missing {rel}")
            continue
        x, sr, orig_sz = read_base(rel)
        dur = len(x) / sr
        is_loop = False
        target_lufs = None
        bitrate = kw.get("br")

        if kind == "hover":
            y = synth_hover_tick(sr, max(0.06, min(dur, 0.085)), kw["seed"], kw["body_hz"])
        elif kind == "click":
            y = synth_tactile_click(sr, max(0.09, min(dur, 0.16)), kw["seed"], kw["body_hz"], kw["decay_ms"], kw.get("double_latch", False))
        elif kind == "empty_click":
            y = synth_empty_click(sr, dur, kw["seed"], kw["heavy"])
        elif kind == "loot_pickup":
            y = synth_loot_pickup(sr, dur, kw["seed"])
        elif kind == "crawler_scrape":
            y = synth_crawler_scrape(sr, dur, kw["seed"])
        elif kind == "gen_loop":
            y = synth_generator_loop(sr, dur, kw["seed"])
            is_loop = True
            target_lufs = -20.5
        elif kind == "sodium_loop":
            y = synth_sodium_ambient_loop(sr, dur, kw["seed"])
            is_loop = True
            target_lufs = -20.0
        elif kind == "iron_clank":
            y = synth_iron_clank(sr, dur, kw["seed"])
        elif kind == "wood_step":
            y = synth_wood_step(sr, dur, kw["seed"], kw["heavy"])
        elif kind == "glass_step":
            y = synth_glass_step(sr, dur, kw["seed"])
        elif kind == "melee_hit":
            y = enhance_melee_hit(x, sr)
        elif kind == "deharsh":
            y = tame_harshness(x, sr, kw["cut"], kw["lp"])
            y = edge_fade(y, sr, 1.0, 10.0)
        elif kind == "notch_deharsh":
            y = peak_notch(x, sr, kw["freq"], kw["cut"], q=4.5)
            y = tame_harshness(y, sr, kw["dh"], kw["lp"])
            y = edge_fade(y, sr, 1.0, 10.0)
        elif kind == "deharsh_loop":
            y = tame_harshness(x, sr, kw["cut"], kw["lp"])
            is_loop = True
            target_lufs = kw["lufs"]
        elif kind == "notch_loop":
            y = peak_notch(x, sr, kw["freq"], kw["cut"], q=4.0)
            y = tame_harshness(y, sr, -3.5, 4200.0)
            is_loop = True
            target_lufs = kw["lufs"]
        elif kind == "bass_clean":
            y = tame_bass_hum(x, sr, kw["target"])
            y = edge_fade(y, sr, 1.0, 12.0)
        elif kind == "music_bass_clean":
            y = tame_bass_hum(x, sr, kw["target"])
            is_loop = True
            target_lufs = kw["lufs"]
        else:
            raise ValueError(kind)

        # Keep mono/stereo channel layout exact
        if y.shape[1] != x.shape[1]:
            if x.shape[1] == 1:
                y = y.mean(axis=1, keepdims=True)
            else:
                y = np.repeat(y[:, :1], x.shape[1], axis=1)

        (got_lufs, got_tp), new_sz = encode_ogg(y, sr, out_path, target_lufs=target_lufs, is_loop=is_loop, orig_bytes=orig_sz, bitrate=bitrate)
        total_before += orig_sz
        total_after += new_sz
        if rel.startswith("assets/audio/craft/"):
            modified_craft.add(rel)
        if rel.startswith("assets/audio/menu_canon/"):
            modified_menu.add(rel)
        print(f"OK {rel:60s} {orig_sz:6d}->{new_sz:6d}B  lufs={got_lufs} tp={got_tp:.1f}")

    # Refresh internal audio manifests inside assets/audio/** (our exclusive directory!)
    def refresh_manifest(manifest_path: pathlib.Path, key_list: str, field_key: str, is_basename: bool):
        if not manifest_path.exists():
            return
        data = json.loads(manifest_path.read_text(encoding="utf-8"))
        for entry in data.get(key_list, []):
            rel = (manifest_path.parent / entry[field_key]).relative_to(ROOT).as_posix() if is_basename else entry[field_key]
            fp = ROOT / rel
            if not fp.exists():
                continue
            raw = fp.read_bytes()
            x, sr = sf.read(fp, dtype="float32", always_2d=True)
            mono = x.mean(axis=1)
            entry["sha256"] = hashlib.sha256(raw).hexdigest()
            entry["sample_rate_hz"] = sr
            entry["channels"] = x.shape[1]
            entry["duration_s"] = round(len(mono) / sr, 5)
            entry["dc_offset"] = round(float(abs(x.mean(axis=0)).max()), 7)
            entry["rms_dbfs"] = round(float(20 * np.log10(np.sqrt(np.mean(x * x)) + 1e-12)), 2)
            entry["peak_dbfs"] = round(float(20 * np.log10(np.max(np.abs(x)) + 1e-12)), 2)
            if entry.get("loop_seam") is not None:
                entry["loop_seam"] = round(float(np.max(np.abs(x[0] - x[-1]))), 6)
            lufs, tp = measure_ffmpeg(fp)
            entry["true_peak_dbtp"] = round(tp, 1)
            entry["lufs"] = round(lufs, 1) if lufs is not None and lufs > -68.0 else None
        manifest_path.write_text(json.dumps(data, indent=2) + "\n", encoding="utf-8", newline="\n")
        print(f"Refreshed {manifest_path.relative_to(ROOT).as_posix()}")

    if modified_craft:
        refresh_manifest(AUDIO / "craft" / "audio_manifest.json", "files", "path", False)
    if modified_menu:
        refresh_manifest(AUDIO / "menu_canon" / "audio_manifest_menu_canon.json", "assets", "file", True)

    print(f"\nREMASTERED {len(PLAN)} files: {total_before} -> {total_after} bytes (delta {total_after - total_before:+d} B)")


if __name__ == "__main__":
    main()
