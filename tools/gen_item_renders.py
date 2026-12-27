#!/usr/bin/env python3
"""Renders the small still lifes that had been flat signs: heart, lungs, battery, rounds, dynamite,
taser, transformer, and what stands for skills, effects, notices and places: eye, boot, medal, skull, watch, siren, lamp, drop, match, padlock.

Each one is a solid described by distances and traced on the CPU: one warm lamp from the upper left with a soft shadow, a cool edge
from behind, a dim room mirrored in what is wet or polished, dirt in the hollows and wear on the edges. That is the light the painted
pictures of the pack (assets/textures/items) already have, so the two stand side by side.

    python tools/gen_item_renders.py [--draft] [name ...]
"""
import sys
from concurrent.futures import ProcessPoolExecutor, ThreadPoolExecutor
from pathlib import Path

import numpy as np
from PIL import Image, ImageFilter

OUT = Path(__file__).resolve().parents[1] / "assets/textures/items"
SIZE, SS = 128, 2 if "--draft" in sys.argv else 4
F = np.float32


def v(*a) -> np.ndarray:
    return np.array(a, F)


def unit(a: np.ndarray) -> np.ndarray:
    return a / np.maximum(np.linalg.norm(a, axis=-1, keepdims=True), 1e-6)


def smin(a, b, k):
    h = np.clip(0.5 + 0.5 * (b - a) / k, 0, 1)
    return b * (1 - h) + a * h - k * h * (1 - h)


def egg(p, c, r):
    """An ellipsoid."""
    q = p - v(*c)
    r = v(*r)
    k0 = np.linalg.norm(q / r, axis=-1)
    k1 = np.linalg.norm(q / (r * r), axis=-1)
    return k0 * (k0 - 1) / np.maximum(k1, 1e-5)


def rod(p, a, b, r0, r1=None):
    """A round limb from a to b."""
    a, b = v(*a), v(*b)
    r1 = r0 if r1 is None else r1
    d = b - a
    t = np.clip(((p - a) @ d) / (d @ d), 0, 1)
    return np.linalg.norm(p - a - t[..., None] * d, axis=-1) - (r0 + (r1 - r0) * t)


def pipe(p, pts, r0, r1=None):
    """A bent tube through points."""
    r1 = r0 if r1 is None else r1
    n = len(pts) - 1
    d = None
    for i in range(n):
        s = rod(p, pts[i], pts[i + 1], r0 + (r1 - r0) * i / n, r0 + (r1 - r0) * (i + 1) / n)
        d = s if d is None else smin(d, s, 0.03)
    return d


def tin(p, r, h, soft):
    """A can along y with soft edges."""
    q = np.stack([np.hypot(p[..., 0], p[..., 2]) - r + soft, np.abs(p[..., 1]) - h + soft], -1)
    return np.linalg.norm(np.maximum(q, 0), axis=-1) + np.minimum(q.max(-1), 0) - soft


def box(p, half, soft):
    q = np.abs(p) - v(*half) + soft
    return np.linalg.norm(np.maximum(q, 0), axis=-1) + np.minimum(q.max(-1), 0) - soft


def lathe(p, profile, soft=0.0):
    """A turned part along y from (y, radius) pairs."""
    y = p[..., 1]
    ys, rs = zip(*profile)
    r = np.interp(y, ys, rs)
    side = (np.hypot(p[..., 0], p[..., 2]) - r) * 0.72
    return np.maximum(side, np.abs(y - (ys[0] + ys[-1]) / 2) - (ys[-1] - ys[0]) / 2) - soft


def turn(p, x=0.0, y=0.0, z=0.0):
    """Turns the world the other way, which turns the part."""
    for axis, deg in ((2, z), (1, y), (0, x)):
        if deg:
            c, s = np.cos(np.radians(deg)), np.sin(np.radians(deg))
            i, j = [(1, 2), (2, 0), (0, 1)][axis]
            p = p.copy()
            a, b = p[..., i].copy(), p[..., j].copy()
            p[..., i], p[..., j] = c * a + s * b, -s * a + c * b
    return p


# --- noise -------------------------------------------------------------------------------------------------------------------------
_RNG = np.random.default_rng(47)
_LATTICE = _RNG.random((32, 32, 32)).astype(F)


def noise(p, f=1.0):
    q = p * f + 100.0
    i = np.floor(q).astype(int)
    t = q - i
    t = t * t * (3 - 2 * t)
    out = 0
    for dx in (0, 1):
        for dy in (0, 1):
            for dz in (0, 1):
                w = (t[..., 0] if dx else 1 - t[..., 0]) * (t[..., 1] if dy else 1 - t[..., 1]) * (t[..., 2] if dz else 1 - t[..., 2])
                out = out + w * _LATTICE[(i[..., 0] + dx) % 32, (i[..., 1] + dy) % 32, (i[..., 2] + dz) % 32]
    return out


def fbm(p, f=1.0, n=4):
    return sum(noise(p, f * 2.03 ** i) * 0.5 ** i for i in range(n)) / (2 - 0.5 ** (n - 1))


def ridge(p, f):
    """Branching lines, 1 on the line."""
    return 1 - np.abs(2 * fbm(p, f, 2) - 1)


def mix(a, b, t):
    return np.asarray(a, F) * (1 - t[..., None]) + np.asarray(b, F) * t[..., None]


def rusty(p):
    """Rust: broad stains that break up into fine grain at their edge."""
    return step(0.36, 0.64, 0.62 * fbm(p, 4.2, 5) + 0.38 * noise(p + 5, 19.0) + 0.10 * noise(p, 40.0) - 0.05)


def step(a, b, x):
    t = np.clip((x - a) / (b - a), 0, 1)
    return t * t * (3 - 2 * t)


# --- the parts: a list of (distance, id); paint(id, p, n) gives colour, roughness, metal, wet, glow through -------------------------
def heart(p):
    p = turn(p, z=-16)
    body = smin(egg(p, (0.10, -0.16, 0.0), (0.40, 0.56, 0.36)), egg(p, (-0.18, -0.04, 0.10), (0.34, 0.44, 0.30)), 0.10)
    body = smin(body, egg(p, (0.16, -0.50, 0.02), (0.20, 0.26, 0.19)), 0.14)
    body = smin(body, egg(p, (-0.34, 0.26, 0.04), (0.21, 0.20, 0.20)), 0.06)
    body = smin(body, egg(p, (0.32, 0.26, -0.02), (0.19, 0.17, 0.19)), 0.06)
    veins = 0.024 * step(0.84, 0.99, ridge(p * v(1, 0.7, 1), 2.6)) + 0.012 * step(0.88, 0.99, ridge(p, 6.5)) + 0.020 * fbm(p * v(1.6, 0.8, 1.6), 9.0, 3)
    # the groove between the chambers and the big vessel that lies in it
    seam = np.abs(p[..., 0] - 0.02 + 0.34 * (p[..., 1] - 0.1) * -0.55 + 0.03 * np.sin(p[..., 1] * 11))
    veins = veins - 0.030 * np.exp(-(seam / 0.06) ** 2) + 0.045 * np.exp(-(seam / 0.024) ** 2)
    body = body - veins * step(0.45, 0.10, p[..., 1])
    great = pipe(p, [(0.0, 0.20, 0.0), (0.02, 0.50, 0.0), (0.14, 0.70, -0.04), (0.34, 0.72, -0.12), (0.46, 0.56, -0.2)], 0.125, 0.10)
    lung = pipe(p, [(-0.06, 0.24, 0.2), (0.08, 0.46, 0.18), (0.30, 0.50, 0.06), (0.52, 0.46, -0.05)], 0.105, 0.085)
    cava = pipe(p, [(-0.30, 0.30, -0.02), (-0.30, 0.56, -0.06), (-0.27, 0.80, -0.08)], 0.095, 0.085)
    stubs = np.minimum(pipe(p, [(0.10, 0.70, -0.02), (0.06, 0.92, 0.0)], 0.05), pipe(p, [(0.27, 0.74, -0.09), (0.30, 0.93, -0.1)], 0.045))
    for hole in (rod(p, (-0.27, 0.80, -0.08), (-0.265, 0.95, -0.08), 0.055), rod(p, (0.055, 0.9, 0.0), (0.05, 1.0, 0.0), 0.028),
                 rod(p, (0.30, 0.92, -0.1), (0.31, 1.0, -0.1), 0.025), rod(p, (0.52, 0.46, -0.05), (0.7, 0.44, -0.1), 0.055)):
        cava, stubs, lung = np.maximum(cava, -hole), np.maximum(stubs, -hole), np.maximum(lung, -hole)
    return [(body, 0), (smin(great, stubs, 0.05) - 0.006 * fbm(p, 12, 2), 1), (np.minimum(lung, cava) - 0.006 * fbm(p, 12, 2), 2)]


def heart_paint(i, p, n):
    p = turn(p, z=-16)
    if i == 0:
        c = mix((0.36, 0.022, 0.018), (0.085, 0.004, 0.007), step(0.25, 0.75, fbm(p, 4.0, 5)))
        seam = np.abs(p[..., 0] - 0.02 + 0.34 * (p[..., 1] - 0.1) * -0.55 + 0.03 * np.sin(p[..., 1] * 11))
        c = mix(c, (0.44, 0.25, 0.11), 0.80 * np.exp(-(seam / 0.10) ** 2) * step(0.35, 0.65, fbm(p, 7.0)) * step(0.4, 0.0, p[..., 1]))
        c = mix(c, (0.20, 0.012, 0.05), 0.75 * step(0.88, 0.98, ridge(p * v(1, 0.7, 1), 2.6)))
        return c, 0.20 + 0.18 * fbm(p, 14), 0.0, 1.0, 0.45
    base = (0.34, 0.062, 0.045) if i == 1 else (0.105, 0.050, 0.085)
    c = mix(base, tuple(x * 0.45 for x in base), fbm(p, 6))
    return c, 0.26 + 0.1 * fbm(p, 12), 0.0, 0.9, 0.3


def lungs(p):
    q = p.copy()
    q[..., 0] = np.abs(q[..., 0])
    lobe = smin(egg(q, (0.31, 0.14, 0.0), (0.21, 0.46, 0.24)), egg(q, (0.43, -0.34, 0.0), (0.31, 0.50, 0.27)), 0.20)
    lobe = np.maximum(lobe, -egg(q, (0.06, -0.40, 0.10), (0.16, 0.44, 0.40)))  # the hollow where the heart lay
    lobe = np.maximum(lobe, -egg(q, (0.42, -1.08, 0.0), (0.44, 0.42, 0.5)))  # and the dome under them
    cut = np.abs(q[..., 1] - 0.75 * (q[..., 0] - 0.3) + 0.10 + 0.02 * np.sin(q[..., 0] * 17))
    lobe = lobe + 0.045 * np.exp(-(cut / 0.024) ** 2) - 0.034 * fbm(p, 6, 4) - 0.010 * ridge(p, 7.0)
    wind = rod(p, (0, 0.20, 0.02), (0, 0.88, 0.0), 0.082) - 0.016 * np.sin(p[..., 1] * 62)
    fork = pipe(q, [(0.0, 0.22, 0.02), (0.14, 0.08, 0.04), (0.28, 0.0, 0.05)], 0.066, 0.05)
    return [(lobe, 0), (smin(wind, fork, 0.05), 1)]


def lungs_paint(i, p, n):
    if i == 0:
        c = mix((0.34, 0.115, 0.095), (0.13, 0.035, 0.038), step(0.3, 0.7, fbm(p, 4.0)))
        c = mix(c, (0.075, 0.016, 0.024), 0.8 * step(0.86, 0.97, ridge(p, 5.4)))
        c = mix(c, (0.040, 0.034, 0.034), 0.75 * step(0.50, 0.68, fbm(p + 7, 7.0)))  # soot
        return c, 0.32 + 0.16 * fbm(p, 14), 0.0, 0.8, 0.35
    c = mix((0.42, 0.29, 0.21), (0.20, 0.085, 0.065), 0.5 + 0.5 * np.sin(p[..., 1] * 62 + 2.6))
    return c, np.full(p.shape[:-1], 0.34, F), 0.0, 0.6, 0.25


BAT = dict(x=16, z=-20)


def battery(p):
    p = turn(p, **BAT)
    wrap = tin(p, 0.36, 0.66, 0.035) - 0.004 * fbm(p, 16, 2)
    rim = np.minimum(tin(p - v(0, 0.69, 0), 0.355, 0.055, 0.03), tin(p + v(0, 0.69, 0), 0.355, 0.055, 0.03))
    nub = tin(p - v(0, 0.79, 0), 0.13, 0.085, 0.03)
    return [(wrap, 0), (rim, 1), (nub, 1)]


def battery_paint(i, p, n):
    p = turn(p, **BAT)
    if i == 1:
        c = mix((0.56, 0.54, 0.50), (0.26, 0.16, 0.09), step(0.52, 0.72, fbm(p, 5)))
        return c, 0.26 + 0.35 * fbm(p, 8), 1.0, 0.0, 0.0
    y = p[..., 1]
    a = np.arctan2(p[..., 0], p[..., 2])
    band = step(0.13, 0.15, y)
    c = mix((0.030, 0.032, 0.036), (0.42, 0.165, 0.018), band)
    c = mix(c, (0.30, 0.27, 0.21), step(0.012, 0.004, np.abs(y - 0.14) - 0.012))
    # a plus sign pressed into the wrap
    plus = np.minimum(np.maximum(np.abs(a) * 0.36 - 0.10, np.abs(y - 0.40) - 0.028), np.maximum(np.abs(a) * 0.36 - 0.028, np.abs(y - 0.40) - 0.10))
    c = mix(c, (0.05, 0.03, 0.02), step(0.006, -0.004, plus))
    worn = step(0.55, 0.66, fbm(p * v(1, 0.5, 1), 6.5, 5))
    c = mix(c, (0.17, 0.125, 0.085), worn * 0.85)
    return c, 0.34 + 0.4 * worn + 0.1 * fbm(p, 20), 0.0, 0.0, 0.0


ROUND = [(-0.86, 0.150), (-0.845, 0.172), (-0.81, 0.172), (-0.79, 0.140), (-0.755, 0.140), (-0.73, 0.172), (0.20, 0.160), (0.36, 0.106), (0.52, 0.104),
         (0.522, 0.094), (0.62, 0.090), (0.74, 0.074), (0.86, 0.044), (0.95, 0.008)]
ROUNDS = (dict(o=(-0.18, 0.02, 0.10), z=-24), dict(o=(0.27, -0.06, -0.14), z=16))


def ammo(p):
    out = []
    for r in ROUNDS:
        out.append((lathe(turn(p - v(*r["o"]), z=r["z"]), ROUND, 0.004), len(out)))
    return out


def ammo_paint(i, p, n):
    p = turn(p - v(*ROUNDS[i]["o"]), z=ROUNDS[i]["z"])
    y = p[..., 1]
    c = mix((0.62, 0.37, 0.115), (0.50, 0.17, 0.065), step(0.515, 0.525, y))
    grime = step(0.40, 0.66, fbm(p * v(1, 0.6, 1), 5.0, 5))
    c = mix(c, (0.13, 0.085, 0.04), 0.75 * grime)
    c = mix(c, (0.05, 0.035, 0.02), 0.8 * step(0.018, 0.0, np.abs(y + 0.772) - 0.012))
    return c, 0.20 + 0.42 * grime + 0.08 * fbm(p * v(1, 8, 1), 9), 1.0, 0.0, 0.0


STICKS = ((-0.27, 0.0, 0.05), (0.0, 0.05, 0.16), (0.27, 0.0, 0.05), (-0.13, 0.03, -0.17), (0.13, 0.03, -0.17))
TNT = dict(x=10, y=-14, z=-14)


def explosive(p):
    p = turn(p, **TNT)
    paper = None
    for x, y, z in STICKS:
        d = tin(p - v(x, y - 0.10, z), 0.145, 0.56, 0.03)
        paper = d if paper is None else np.minimum(paper, d)
    paper = paper - 0.006 * fbm(p, 14, 2)
    q = p * v(1, 1, 1.35)
    tape = None
    for y in (0.16, -0.36):
        d = np.maximum(np.hypot(q[..., 0], q[..., 2]) * 0 + np.maximum(box(p - v(0, y, 0), (0.43, 0.075, 0.325), 0.15), np.abs(p[..., 1] - y) - 0.075), -9)
        d = box(p - v(0, y + 0.02 * np.sin(1.0), 0), (0.435, 0.08, 0.33), 0.075)
        tape = d if tape is None else np.minimum(tape, d)
    fuse = pipe(p, [(0.0, 0.48, 0.16), (0.02, 0.66, 0.16), (0.14, 0.78, 0.14), (0.30, 0.80, 0.10), (0.42, 0.90, 0.08)], 0.030)
    fuse = fuse - 0.006 * np.sin((p[..., 0] + p[..., 1] * 1.3) * 70)
    return [(paper, 0), (tape - 0.005 * fbm(p, 18, 2), 1), (fuse, 2)]


def explosive_paint(i, p, n):
    p = turn(p, **TNT)
    if i == 0:
        c = mix((0.27, 0.024, 0.016), (0.085, 0.009, 0.008), step(0.3, 0.7, fbm(p, 4.0, 5)))
        top = step(0.425, 0.445, p[..., 1])
        c = mix(c, (0.27, 0.19, 0.11), top)
        worn = step(0.58, 0.70, fbm(p * v(1.4, 0.5, 1.4), 8))
        return mix(c, (0.27, 0.14, 0.09), worn * 0.7 * (1 - top)), 0.62 + 0.2 * fbm(p, 15), 0.0, 0.0, 0.0
    if i == 1:
        c = mix((0.095, 0.090, 0.080), (0.035, 0.034, 0.032), fbm(p * v(0.6, 3, 0.6), 7))
        return c, 0.46 + 0.2 * fbm(p, 11), 0.0, 0.0, 0.0
    return mix((0.27, 0.21, 0.13), (0.09, 0.065, 0.04), fbm(p, 16)), np.full(p.shape[:-1], 0.8, F), 0.0, 0.0, 0.0


GUN = dict(y=-26, z=8)


def taser(p):
    p = turn(p, **GUN)
    grip = turn(p - v(0.36, -0.34, 0), z=-14)
    frame = smin(box(p - v(0.0, 0.26, 0), (0.62, 0.20, 0.15), 0.06), box(grip, (0.17, 0.42, 0.125), 0.07), 0.05)
    frame = frame + 0.012 * np.exp(-(((np.abs(p[..., 2]) - 0.02) / 0.012) ** 2)) * step(0.42, 0.46, p[..., 1])
    ribs = step(0.0, 0.5, np.sin(grip[..., 1] * 46)) * step(0.30, 0.18, np.abs(grip[..., 1])) * step(0.07, 0.11, np.abs(grip[..., 2]))
    frame = frame + 0.010 * ribs
    side = step(0.12, 0.135, np.abs(p[..., 2]))
    plate = box(p - v(0.12, 0.26, 0), (0.36, 0.115, 1.0), 0.03)
    frame = frame + side * (0.022 * np.exp(-(plate / 0.012) ** 2))
    for x in (-0.16, 0.40):
        frame = frame + side * 0.020 * step(0.034, 0.024, np.hypot(p[..., 0] - x, p[..., 1] - 0.26))
    vents = step(0.2, 0.6, np.sin(p[..., 0] * 60)) * step(0.10, 0.09, np.abs(p[..., 0] - 0.12)) * step(0.06, 0.05, np.abs(p[..., 1] - 0.26))
    frame = frame + side * 0.022 * vents
    guard = np.maximum(np.abs(np.hypot(p[..., 0] - 0.03, p[..., 1] + 0.05) - 0.17) - 0.025, np.abs(p[..., 2]) - 0.05) - 0.012
    guard = np.maximum(guard, p[..., 1] - 0.10)
    trigger = pipe(p, [(0.09, 0.06, 0), (0.05, -0.04, 0), (0.0, -0.10, 0)], 0.03)
    head = box(p - v(-0.70, 0.27, 0), (0.17, 0.175, 0.14), 0.03)
    band = box(p - v(-0.46, 0.27, 0), (0.05, 0.212, 0.162), 0.03)
    tips = np.minimum(rod(p, (-0.84, 0.36, 0.05), (-0.97, 0.36, 0.05), 0.026), rod(p, (-0.84, 0.18, 0.05), (-0.97, 0.18, 0.05), 0.026))
    return [(np.minimum(frame, guard), 0), (head, 0), (band, 1), (np.minimum(trigger, tips), 2)]


def taser_paint(i, p, n):
    p = turn(p, **GUN)
    if i == 1:
        c = mix((0.40, 0.23, 0.022), (0.10, 0.06, 0.015), step(0.4, 0.65, fbm(p, 7)))
        return c, 0.42 + 0.2 * fbm(p, 12), 0.0, 0.0, 0.0
    if i == 2:
        return mix((0.60, 0.52, 0.40), (0.24, 0.17, 0.10), fbm(p, 9)), 0.28 + 0.2 * fbm(p, 12), 1.0, 0.0, 0.0
    c = mix((0.040, 0.041, 0.044), (0.012, 0.0125, 0.014), fbm(p, 5))
    scuff = step(0.62, 0.74, fbm(p * v(0.5, 2, 1), 8))
    return mix(c, (0.115, 0.105, 0.09), scuff * 0.7), 0.44 + 0.2 * fbm(p, 16), 0.0, 0.0, 0.0


GAZE = unit(v(-0.26, 0.14, 0.95))
BALL = (-0.10, 0.10, 0.0)


def eye(p):
    ball = smin(egg(p, BALL, (0.66, 0.66, 0.66)), egg(p, tuple(np.array(BALL) + GAZE * 0.31), (0.41, 0.41, 0.41)), 0.06)
    nerve = pipe(p, [(0.22, -0.26, -0.42), (0.50, -0.54, -0.34), (0.66, -0.78, -0.20), (0.62, -0.96, -0.10)], 0.150, 0.075) - 0.02 * fbm(p, 9, 3)
    flesh = np.minimum.reduce([pipe(p, pts, 0.085, 0.030) for pts in (
        [(0.30, 0.22, -0.40), (0.56, 0.06, -0.36), (0.78, -0.14, -0.26)], [(-0.10, -0.40, -0.36), (0.14, -0.66, -0.26), (0.30, -0.90, -0.12)])])
    return [(ball - 0.008 * step(0.86, 0.98, ridge(p, 4.2)), 0), (smin(nerve, flesh - 0.016 * fbm(p, 12, 3), 0.08), 1)]


def eye_paint(i, p, n):
    if i == 1:
        c = mix((0.34, 0.045, 0.035), (0.10, 0.010, 0.012), step(0.3, 0.7, fbm(p, 6)))
        return c, 0.24 + 0.2 * fbm(p, 14), 0.0, 1.0, 0.4
    out = unit(p - v(*BALL))
    away = np.arccos(np.clip(out @ GAZE, -1, 1))
    side = unit(np.cross(GAZE, v(0, 1, 0)))
    up = np.cross(side, GAZE)
    round_ = np.arctan2(out @ up, out @ side)
    c = mix((0.62, 0.52, 0.40), (0.40, 0.17, 0.11), step(0.55, 1.45, away + 0.5 * fbm(p, 3.0)))
    c = mix(c, (0.36, 0.016, 0.014), 0.9 * step(0.80, 0.97, ridge(p, 4.2)) * step(0.50, 0.85, away))
    c = mix(c, (0.42, 0.030, 0.022), 0.7 * step(0.86, 0.98, ridge(p + 5, 8.0)) * step(0.50, 0.80, away))
    rays = 0.5 + 0.5 * np.sin(round_ * 41 + 5 * noise(np.stack([round_ * 3, away * 5, away * 0], -1), 1.0))
    iris = mix((0.50, 0.21, 0.030), (0.12, 0.040, 0.010), np.clip(rays * 0.65 + step(0.30, 0.45, away) * 0.55, 0, 1))
    c = mix(c, iris, step(0.475, 0.445, away))
    c = mix(c, (0.012, 0.007, 0.005), np.clip(step(0.19, 0.165, away) + 0.85 * np.exp(-((away - 0.465) / 0.030) ** 2), 0, 1))
    return c, np.full(p.shape[:-1], 0.10, F), 0.0, 1.0, 0.25


BOOT = dict(x=14, y=-34, z=5)


def track(p, x0, x1, r, y, h):
    """A slab with the outline of a sole."""
    t = np.clip(p[..., 0], x0, x1)
    q = np.stack([np.hypot(p[..., 0] - t, p[..., 2]) - r + 0.02, np.abs(p[..., 1] - y) - h + 0.02], -1)
    return np.linalg.norm(np.maximum(q, 0), axis=-1) + np.minimum(q.max(-1), 0) - 0.02


def boot(p):
    p = turn(p, **BOOT)
    q = p * v(1, 1, 1.08)
    shaft = rod(q, (-0.30, 0.95, 0), (-0.33, -0.30, 0), 0.295, 0.265)
    foot = smin(egg(q, (0.34, -0.47, 0), (0.42, 0.27, 0.265)), rod(q, (-0.28, -0.30, 0), (0.22, -0.44, 0), 0.265, 0.25), 0.10)
    skin = smin(shaft, foot, 0.12)
    creases = 0.018 * np.sin(p[..., 1] * 26 + 5 * fbm(p, 3.0)) * step(0.25, -0.05, p[..., 1]) * step(-0.35, -0.10, p[..., 1])
    skin = np.maximum(skin - creases - 0.012 * fbm(p, 10, 3), -0.62 - p[..., 1])
    skin = np.maximum(skin, p[..., 1] - 0.80 - 0.05 * p[..., 0])
    skin = np.maximum(skin, -rod(q, (-0.30, 1.1, 0), (-0.32, 0.30, 0), 0.235))
    collar = np.maximum(np.abs(rod(q, (-0.30, 0.95, 0), (-0.33, -0.30, 0), 0.300, 0.270)) - 0.030, np.abs(p[..., 1] - 0.76 - 0.05 * p[..., 0]) - 0.055) - 0.012
    sole = np.minimum(track(p, -0.34, 0.50, 0.275, -0.665, 0.065), np.maximum(track(p, -0.34, 0.0, 0.270, -0.775, 0.075), p[..., 0] + 0.04))
    laces = None
    for k in range(6):
        y = 0.62 - k * 0.145
        front = -0.305 + 0.292 if k < 5 else 0.05
        for s in (-1, 1):
            d = rod(p, (front - 0.045, y, -0.13 * s), (front + 0.030, y - 0.07, 0.0), 0.024)
            d = np.minimum(d, rod(p, (front + 0.030, y - 0.07, 0.0), (front - 0.045, y - 0.14, 0.13 * s), 0.024))
            laces = d if laces is None else np.minimum(laces, d)
    loose = pipe(p, [(0.02, 0.56, 0.02), (0.10, 0.46, 0.14), (0.04, 0.26, 0.24), (0.10, 0.10, 0.28)], 0.020)
    return [(skin, 0), (smin(collar, skin + 0.02, 0.02), 1), (sole, 2), (np.minimum(laces, loose), 3)]


def boot_paint(i, p, n):
    p = turn(p, **BOOT)
    mud = step(-0.20, -0.66, p[..., 1] + 0.34 * fbm(p, 5.0, 4) - 0.17)
    if i == 2:
        return mix((0.020, 0.019, 0.018), (0.150, 0.105, 0.062), np.clip(mud * step(0.35, 0.62, fbm(p, 8.0)), 0, 1)), 0.62 + 0.2 * fbm(p, 12), 0.0, 0.1, 0.0
    if i == 3:
        return mix((0.30, 0.25, 0.17), (0.13, 0.10, 0.065), fbm(p, 14)), np.full(p.shape[:-1], 0.8, F), 0.0, 0.0, 0.0
    c = mix((0.165, 0.072, 0.030), (0.060, 0.026, 0.013), step(0.3, 0.7, fbm(p, 4.0, 5)))
    c = mix(c, (0.26, 0.145, 0.072), 0.65 * step(0.60, 0.74, fbm(p + 2, 7.0, 5)))
    c = mix(c, (0.165, 0.118, 0.070), 0.85 * mud)
    return c * (0.75 if i == 1 else 1.0), 0.36 + 0.30 * mud + 0.16 * fbm(p, 16), 0.0, 0.35, 0.0


MEDAL = dict(x=-10, y=16, z=6)


def medal(p):
    p = turn(p, **MEDAL)
    q = p - v(0, -0.30, 0)
    r = np.hypot(q[..., 0], q[..., 1])

    def coin(radius, half, soft):
        k = np.stack([r - radius + soft, np.abs(q[..., 2]) - half + soft], -1)
        return np.linalg.norm(np.maximum(k, 0), axis=-1) + np.minimum(k.max(-1), 0) - soft

    disc = coin(0.52, 0.055, 0.03)
    rim = np.maximum(np.abs(r - 0.475) - 0.040, np.abs(q[..., 2]) - 0.090) * 0.9
    beads = np.arctan2(q[..., 1], q[..., 0]) / (2 * np.pi) * 40
    a = (np.round(beads) / 40) * 2 * np.pi
    pearl = np.linalg.norm(q - np.stack([0.40 * np.cos(a), 0.40 * np.sin(a), np.full_like(a, 0.055)], -1), axis=-1) - 0.020
    lamp = pipe(q, [(-0.13, -0.29, 0.05), (-0.13, 0.12, 0.05), (-0.08, 0.23, 0.05), (0.04, 0.26, 0.05), (0.10, 0.20, 0.05)], 0.034, 0.028)
    lamp = np.minimum(lamp, rod(q, (0.02, 0.165, 0.05), (0.19, 0.165, 0.05), 0.036))
    lamp = np.minimum(lamp, rod(q, (-0.20, -0.29, 0.05), (-0.06, -0.29, 0.05), 0.036))
    for x in (-0.055, 0.105, 0.265):
        lamp = np.minimum(lamp, rod(q, (0.105 + (x - 0.105) * 0.42, 0.075, 0.05), (x, -0.20, 0.05), 0.017))
    ring = np.hypot(np.hypot(p[..., 0], p[..., 1] - 0.27) - 0.085, p[..., 2]) - 0.026
    metal = np.minimum.reduce([smin(disc, rim, 0.02), pearl, smin(lamp, disc + 0.02, 0.02), ring]) - 0.003 * fbm(p, 14, 2)
    cloth = None
    for s, z in ((-1, 0.03), (1, -0.03)):
        k = turn(p - v(0, 0.24, z), z=24 * s)
        d = box(k - v(0, 0.36, 0.016 * np.sin(4.0)), (0.150, 0.42, 0.016), 0.012)
        cloth = d if cloth is None else np.minimum(cloth, d)
    cloth = np.maximum(cloth - 0.012 * fbm(p, 4, 2), p[..., 1] - 0.90 - 0.03 * np.sin(p[..., 0] * 40))
    return [(metal, 0), (np.maximum(cloth, 0.30 - p[..., 1]), 1)]


def medal_paint(i, p, n):
    p = turn(p, **MEDAL)
    if i == 0:
        green = step(0.52, 0.70, fbm(p, 5.0, 5))
        c = mix((0.56, 0.31, 0.105), (0.20, 0.095, 0.040), step(0.35, 0.65, fbm(p + 4, 4.0, 4)))
        c = mix(c, (0.075, 0.135, 0.105), 0.45 * green)
        return c, 0.24 + 0.36 * green + 0.08 * fbm(p, 18), 1.0, 0.0, 0.0
    c = np.zeros(p.shape, F)
    for s, z in ((1, -0.03), (-1, 0.03)):
        k = turn(p - v(0, 0.24, z), z=24 * s)
        band = np.abs(k[..., 0])
        mine = mix((0.22, 0.020, 0.018), (0.40, 0.215, 0.050), step(0.052, 0.044, band))
        mine = mix(mine, (0.030, 0.026, 0.026), step(0.104, 0.112, band))
        c = np.where((band < 0.155)[..., None] & (c.sum(-1, keepdims=True) == 0) | ((s == -1) & (band < 0.152)[..., None]), mine, c)
    c = c * (0.72 + 0.5 * fbm(p, 9.0, 4))[..., None] * (0.90 + 0.10 * np.sin(p[..., 1] * 150))[..., None]
    return c, np.full(p.shape[:-1], 0.82, F), 0.0, 0.0, 0.0


SKULL = dict(x=8, y=-24, z=4)


def skull(p):
    p = turn(p, **SKULL)
    q = p.copy()
    q[..., 0] = np.abs(q[..., 0])
    bone = smin(egg(p, (0, 0.26, -0.10), (0.58, 0.54, 0.66)), egg(p, (0, -0.22, 0.22), (0.36, 0.42, 0.36)), 0.16)
    bone = smin(bone, egg(q, (0.33, -0.14, 0.30), (0.17, 0.10, 0.20)), 0.08)
    bone = smin(bone, pipe(q, [(0.05, 0.16, 0.54), (0.22, 0.20, 0.50), (0.40, 0.10, 0.36)], 0.07, 0.06), 0.09)
    bone = smin(bone, egg(p, (0, -0.62, 0.22), (0.27, 0.20, 0.27)), 0.07)
    bone = -smin(-bone, egg(q, (0.205, -0.01, 0.56), (0.150, 0.140, 0.30)), 0.03)
    bone = np.maximum(bone, -egg(q, (0.050, -0.235, 0.58), (0.055, 0.105, 0.20)))
    bone = np.maximum(bone, -egg(q, (0.44, -0.40, 0.16), (0.11, 0.18, 0.40)))
    mouth = step(0.30, 0.24, q[..., 0]) * step(0.14, 0.10, np.abs(p[..., 1] + 0.56))
    bone = bone + 0.028 * mouth * (np.abs(np.sin(p[..., 0] * 34)) < 0.24) + 0.050 * step(0.022, 0.008, np.abs(p[..., 1] + 0.555 - 0.4 * p[..., 0] ** 2)) * mouth
    crack = step(0.90, 0.985, ridge(p + 1.3, 2.4)) * step(0.15, 0.35, p[..., 1])
    return [(bone + 0.020 * crack - 0.014 * fbm(p, 8, 4), 0)]


def skull_paint(i, p, n):
    p = turn(p, **SKULL)
    c = mix((0.46, 0.375, 0.245), (0.175, 0.110, 0.058), step(0.34, 0.72, fbm(p, 3.6, 5)))
    c = mix(c, (0.075, 0.045, 0.026), 0.75 * step(0.90, 0.985, ridge(p + 1.3, 2.4)) * step(0.15, 0.35, p[..., 1]))
    c = mix(c, (0.030, 0.016, 0.010), step(0.62, 0.42, p[..., 2] + 0.10 * np.abs(p[..., 0])) * step(0.20, 0.13, np.hypot(np.abs(p[..., 0]) - 0.205, p[..., 1] + 0.01)))
    return c, 0.40 + 0.25 * fbm(p, 12), 0.0, 0.25, 0.12


WATCH = dict(x=-14, y=-20, z=-10)


def watch(p):
    p = turn(p, **WATCH)
    q = p - v(0, -0.16, 0)
    r = np.hypot(q[..., 0], q[..., 1])
    case = np.linalg.norm(np.stack([np.maximum(r - 0.60, 0), np.maximum(np.abs(q[..., 2]) - 0.06, 0)], -1), axis=-1) - 0.075
    face = np.maximum(r - 0.555, np.abs(q[..., 2] - 0.09) - 0.035)
    case = np.maximum(case, -np.maximum(r - 0.555, 0.105 - q[..., 2]))
    crown = tin(p - v(0, 0.60, 0), 0.085, 0.080, 0.02) + 0.010 * np.sin(np.arctan2(p[..., 0], p[..., 2]) * 14)
    bow = np.hypot(np.hypot(p[..., 0], p[..., 1] - 0.80) - 0.140, p[..., 2]) - 0.032
    hands = np.minimum(rod(q, (0, 0, 0.145), (-0.17, 0.27, 0.145), 0.026, 0.012), rod(q, (0, 0, 0.158), (0.30, 0.30, 0.158), 0.020, 0.009))
    hands = np.minimum(hands, egg(q, (0, 0, 0.15), (0.045, 0.045, 0.03)))
    chain = None
    for k in range(7):
        at = v(0.14 + 0.095 * k, 0.86 - 0.012 * k * k * 1.6, 0.02 * (k % 2))
        w = turn(p - at, z=-28 - 9 * k, x=80 * (k % 2))
        d = np.hypot(np.hypot(np.maximum(np.abs(w[..., 0]) - 0.022, 0), w[..., 1]) - 0.042, w[..., 2]) - 0.014
        chain = d if chain is None else np.minimum(chain, d)
    return [(np.minimum.reduce([case, crown, bow, chain]) - 0.003 * fbm(p, 14, 2), 0), (face, 1), (hands, 2)]


def watch_paint(i, p, n):
    p = turn(p, **WATCH)
    q = p - v(0, -0.16, 0)
    grime = step(0.45, 0.70, fbm(p, 5.0, 5))
    if i == 0:
        return mix((0.60, 0.40, 0.165), (0.135, 0.080, 0.036), 0.8 * grime), 0.20 + 0.36 * grime, 1.0, 0.0, 0.0
    if i == 2:
        return np.broadcast_to(v(0.018, 0.018, 0.024), p.shape).copy(), np.full(p.shape[:-1], 0.3, F), 0.3, 0.2, 0.0
    r, a = np.hypot(q[..., 0], q[..., 1]), np.arctan2(q[..., 0], q[..., 1]) / (2 * np.pi)
    c = mix((0.60, 0.53, 0.39), (0.29, 0.195, 0.105), step(0.35, 0.80, fbm(p, 4.0, 5)) * 0.8 + 0.25 * step(0.35, 0.55, r))
    hour, minute = np.abs(a * 12 - np.round(a * 12)) / 12, np.abs(a * 60 - np.round(a * 60)) / 60
    ink = np.maximum(step(0.012, 0.008, hour) * (np.abs(r - 0.425) < 0.065), step(0.0032, 0.0018, minute) * (np.abs(r - 0.510) < 0.018))
    c = mix(c, (0.020, 0.016, 0.014), 0.92 * ink)
    c = mix(c, (0.05, 0.03, 0.02), 0.6 * step(0.93, 0.99, ridge(p + 3, 2.0)))
    return c, np.full(p.shape[:-1], 0.12, F), 0.0, 0.9, 0.1


SIREN = dict(x=14, y=20, z=-5)


def siren(p):
    p = turn(p, **SIREN)
    dome = lathe(p, [(-0.40, 0.44), (0.10, 0.435), (0.30, 0.40), (0.44, 0.32), (0.53, 0.20), (0.57, 0.05)], 0.02)
    dome = dome - 0.012 * np.cos(np.arctan2(p[..., 0], p[..., 2]) * 22) * step(0.45, 0.15, p[..., 1])
    base = np.minimum(tin(p - v(0, -0.62, 0), 0.60, 0.115, 0.04), tin(p - v(0, -0.45, 0), 0.50, 0.075, 0.03))
    a = np.round(np.arctan2(p[..., 0], p[..., 2]) / (np.pi / 3)) * (np.pi / 3)
    bolts = np.linalg.norm(p - np.stack([0.545 * np.sin(a), np.full_like(a, -0.505), 0.545 * np.cos(a)], -1), axis=-1) - 0.040
    cage = np.minimum(np.hypot(np.hypot(p[..., 0], p[..., 2]) - 0.480, p[..., 1] - 0.02) - 0.024, 9)
    for k in range(4):
        x, z = 0.480 * np.sin(k * np.pi / 2 + 0.5), 0.480 * np.cos(k * np.pi / 2 + 0.5)
        cage = np.minimum(cage, pipe(p, [(x, -0.45, z), (x, 0.22, z), (x * 0.80, 0.50, z * 0.80), (0, 0.66, 0)], 0.022))
    return [(dome, 0), (np.minimum(base, bolts) - 0.005 * fbm(p, 12, 3), 1), (cage, 1)]


def siren_paint(i, p, n):
    p = turn(p, **SIREN)
    if i == 0:
        heart_ = np.exp(-((p[..., 1] - 0.02) / 0.26) ** 2) * np.clip(n[:, 2], 0, 1) ** 2.2
        c = mix((0.55, 0.018, 0.010), (3.4, 0.60, 0.16), heart_)
        return c, np.full(p.shape[:-1], 0.10, F), 0.0, 1.0, 0.6
    rust = rusty(p)
    return mix((0.155, 0.150, 0.140), (0.150, 0.062, 0.026), rust), 0.38 + 0.35 * rust, 1.0 - 0.8 * rust, 0.0, 0.0


def lamp(p):
    post = pipe(p, [(0.52, -1.02, 0), *[(0.16 + 0.36 * np.cos(a), 0.44 + 0.40 * np.sin(a), 0) for a in np.linspace(0, np.pi * 0.86, 13)]], 0.052, 0.038)
    post = np.minimum(post, tin(p - v(0.52, -0.90, 0), 0.125, 0.13, 0.03))
    post = np.minimum(post, tin(p - v(0.52, -0.02, 0), 0.075, 0.035, 0.02))
    q = turn(p - v(-0.20, 0.42, 0), x=-16)
    shade = lathe(q, [(-0.12, 0.50), (-0.085, 0.49), (0.02, 0.30), (0.10, 0.17), (0.20, 0.115), (0.24, 0.08)], 0.008)
    shade = np.maximum(shade, -lathe(q + v(0, 0.03, 0), [(-0.12, 0.49), (0.02, 0.27), (0.10, 0.14)], 0.0))
    bulb = egg(q, (0, -0.16, 0), (0.185, 0.200, 0.185))
    return [(post - 0.004 * fbm(p, 12, 2), 0), (shade - 0.004 * fbm(p, 10, 2), 1), (bulb, 2)]


def lamp_paint(i, p, n):
    if i == 2:
        return mix((3.0, 1.25, 0.30), (5.4, 3.5, 1.55), np.clip(n[:, 2], 0, 1) ** 2), np.full(p.shape[:-1], 0.2, F), 0.0, 0.5, 1.0
    rust = rusty(p)
    c = mix((0.085, 0.100, 0.098), (0.185, 0.075, 0.030), rust)
    if i == 1:
        c = c + (np.clip(-n[:, 1] + 0.1, 0, 1) * 1.1)[:, None] * v(0.62, 0.30, 0.085)
    return c, 0.36 + 0.36 * rust, 0.75 * (1 - rust), 0.0, 0.0


TEAR = [(0.86 * np.cos(a), 0.66 * np.sin(a) * np.sin(a / 2) ** 1.5) for a in np.linspace(np.pi, 0.0, 41)]


def drop(p):
    big = lathe(turn(p - v(-0.08, 0.0, 0), z=-8), TEAR, 0.012)
    small = lathe(turn(p - v(0.56, 0.38, 0.05), z=-14) / 0.32, TEAR, 0.012) * 0.32
    return [(np.minimum(big, small) - 0.006 * fbm(p, 3.0, 2), 0)]


def drop_paint(i, p, n):
    c = mix((0.26, 0.004, 0.005), (0.045, 0.0008, 0.002), np.clip(step(0.25, 0.85, 1 - n[:, 2]) + 0.35 * step(0.4, 0.7, fbm(p, 3.0)) - 0.55 * step(0.1, -0.6, p[..., 1]) * n[:, 2], 0, 1))
    return c, np.full(p.shape[:-1], 0.06, F), 0.0, 1.0, 0.55


def match(p):
    stick = box(turn(p - v(0.30, -0.42, 0), z=32), (0.062, 0.62, 0.062), 0.012)
    head = egg(turn(p - v(-0.03, 0.09, 0), z=32), (0, 0, 0), (0.115, 0.150, 0.115)) - 0.02 * fbm(p, 9, 3)
    q = p - v(-0.06, 0.0, 0)
    sway = 0.10 * np.sin(q[..., 1] * 4.2 + 0.4) * step(0.0, 0.8, q[..., 1])
    q = np.stack([q[..., 0] - sway, q[..., 1], q[..., 2]], -1)
    fire = lathe(q, [(-0.10, 0.03), (-0.04, 0.17), (0.08, 0.265), (0.24, 0.285), (0.42, 0.215), (0.62, 0.115), (0.80, 0.045), (0.96, 0.006)], 0.012)
    lick = lathe(turn(q - v(0.21, 0.20, 0.04), z=-20), [(-0.12, 0.02), (0.02, 0.095), (0.16, 0.070), (0.36, 0.006)], 0.008)
    return [(stick - 0.004 * fbm(p * v(1, 0.3, 1), 14, 2), 0), (head, 1), (smin(fire, lick, 0.08), 2)]


def match_paint(i, p, n):
    if i == 2:
        core = np.clip(n[:, 2], 0, 1) ** 1.6 * step(0.92, 0.30, p[..., 1])
        c = mix((1.9, 0.33, 0.035), (4.6, 2.55, 0.62), core)
        c = mix(c, (0.34, 0.30, 0.85), 0.75 * step(0.10, -0.08, p[..., 1]))
        return c, np.full(p.shape[:-1], 0.7, F), 0.0, 0.0, 1.0
    if i == 1:
        return np.broadcast_to(v(0.030, 0.012, 0.009), p.shape).copy(), np.full(p.shape[:-1], 0.8, F), 0.0, 0.0, 0.0
    k = turn(p - v(0.30, -0.42, 0), z=32)
    c = mix((0.46, 0.30, 0.145), (0.27, 0.155, 0.070), fbm(k * v(9, 1.2, 9), 1.0, 3))
    return mix(c, (0.022, 0.014, 0.010), step(0.16, 0.42, k[..., 1] + 0.10 * fbm(p, 9))), np.full(p.shape[:-1], 0.7, F), 0.0, 0.0, 0.0


COIL = dict(x=20, y=-32, z=0)


def transformer(p):
    p = turn(p, **COIL)
    core = box(p - v(0, 0.02, 0), (0.70, 0.60, 0.20), 0.03)
    for s in (-1, 1):
        core = np.maximum(core, -box(p - v(0.33 * s, 0.02, 0), (0.17, 0.42, 0.5), 0.02))
    core = core + 0.005 * np.sin(p[..., 2] * 130)
    coil = box(p - v(0, 0.02, 0), (0.300, 0.385, 0.40), 0.12) - 0.014 * np.abs(np.sin(p[..., 1] * 44))
    ends = np.minimum(box(p - v(0, 0.40, 0), (0.33, 0.026, 0.43), 0.02), box(p - v(0, -0.36, 0), (0.33, 0.026, 0.43), 0.02))
    feet = box(p - v(0, -0.62, 0), (0.80, 0.040, 0.30), 0.02)
    q = np.abs(p) * v(1, 0, 1) + p * v(0, 1, 0)
    bolts = np.minimum(tin(q - v(0.70, -0.55, 0.22), 0.055, 0.045, 0.01), tin(p - v(-0.42, 0.66, 0), 0.05, 0.05, 0.01))
    wires = np.minimum(pipe(p, [(-0.14, 0.40, 0.36), (-0.16, 0.62, 0.34), (-0.30, 0.82, 0.24), (-0.46, 0.80, 0.10)], 0.032),
                       pipe(p, [(0.14, 0.40, 0.36), (0.18, 0.66, 0.36), (0.34, 0.86, 0.26), (0.56, 0.78, 0.16)], 0.032))
    return [(core, 0), (coil, 1), (ends, 2), (np.minimum(feet, bolts), 0), (wires, 3)]


def transformer_paint(i, p, n):
    p = turn(p, **COIL)
    rust = rusty(p)
    if i == 1:
        return mix((0.72, 0.275, 0.090), (0.20, 0.070, 0.030), 0.75 * rust), 0.24 + 0.25 * rust, 1.0, 0.0, 0.0
    if i == 2:
        return mix((0.30, 0.22, 0.11), (0.14, 0.09, 0.045), fbm(p, 6)), np.full(p.shape[:-1], 0.7, F), 0.0, 0.0, 0.0
    if i == 3:
        return mix((0.42, 0.030, 0.018), (0.14, 0.012, 0.010), step(0.4, 0.7, fbm(p, 8))), np.full(p.shape[:-1], 0.35, F), 0.0, 0.4, 0.0
    return mix((0.150, 0.155, 0.160), (0.165, 0.070, 0.030), rust), 0.36 + 0.35 * rust, 1.0 - 0.8 * rust, 0.0, 0.0


LOCK = dict(x=8, y=-20, z=5)


def lock(p):
    p = turn(p, **LOCK)
    body = box(p - v(0, -0.32, 0), (0.52, 0.42, 0.19), 0.10)
    plate = box(p - v(0, -0.32, 0.17), (0.40, 0.30, 0.045), 0.03)
    hole = np.minimum(egg(p, (0, -0.27, 0.22), (0.075, 0.075, 0.12)), box(p - v(0, -0.38, 0.22), (0.032, 0.12, 0.12), 0.01))
    plate = np.maximum(plate, -hole)
    shackle = pipe(p, [(-0.33, 0.02, 0), *[(-0.33 * np.cos(a), 0.44 + 0.38 * np.sin(a), 0) for a in np.linspace(0, np.pi, 13)], (0.33, 0.02, 0)], 0.082)
    q = np.abs(p - v(0, -0.32, 0)) * v(1, 1, 0) + p * v(0, 0, 1)
    rivets = np.linalg.norm(q - v(0.445, 0.345, 0.185), axis=-1) - 0.040
    return [(np.minimum(body, rivets) - 0.006 * fbm(p, 9, 4), 0), (plate - 0.004 * fbm(p, 12, 3), 1), (shackle - 0.004 * fbm(p, 12, 3), 2)]


def lock_paint(i, p, n):
    p = turn(p, **LOCK)
    rust = rusty(p)
    base = ((0.120, 0.122, 0.128), (0.50, 0.310, 0.115), (0.33, 0.32, 0.31))[i]
    return mix(base, (0.150, 0.062, 0.028), (0.80, 0.50, 0.55)[i] * rust), 0.28 + 0.40 * rust, 1.0 - 0.7 * rust, 0.0, 0.0


_CUT = [np.linspace(-0.55, 0.58, 90)]  # the cut of the coat, its corners rounded off
_CUT.append(np.convolve(np.pad(np.interp(_CUT[0], [-0.52, -0.30, -0.05, 0.02, 0.22, 0.36, 0.45, 0.52, 0.56], [0.315, 0.275, 0.215, 0.220, 0.255, 0.262, 0.205, 0.115, 0.08]),
                               6, mode="edge"), np.hanning(13) / np.hanning(13).sum(), "valid"))


def survivor(p):
    q = p.copy()
    q[..., 0] = np.abs(q[..., 0])
    y = p[..., 1]
    turn_ = np.arctan2(p[..., 0], p[..., 2])
    flat = np.hypot(p[..., 0], p[..., 2] / 0.68)
    r = np.interp(y, *_CUT)
    folds = 0.018 * np.sin(turn_ * 9 + 2.5 * noise(p, 3.0)) * step(0.0, -0.45, y) + 0.012 * np.sin(y * 46 + 6 * noise(p, 4.0) + p[..., 0] * 9) * step(0.16, 0.02, np.abs(y - 0.02))
    coat = np.maximum((flat - r) * 0.62 - folds * 0.6, np.maximum(-0.52 - 0.03 * np.sin(p[..., 0] * 14) - y, y - 0.56))
    coat = np.maximum(coat, -(np.maximum(np.abs(p[..., 0] - 0.012) - 0.010 - 0.06 * step(-0.10, -0.55, y), 0.10 - p[..., 2])))
    coat = smin(coat, rod(q, (0.10, 0.43, -0.01), (0.255, 0.375, -0.01), 0.088, 0.092), 0.06)
    left = pipe(p, [(-0.285, 0.37, 0.0), (-0.345, 0.05, 0.0), (-0.335, -0.23, 0.07)], 0.092, 0.060)
    right = pipe(p, [(0.285, 0.37, 0.0), (0.350, 0.07, 0.01), (0.285, -0.02, 0.24)], 0.092, 0.062)
    sleeves = np.minimum(left, right) - 0.0065 * np.sin(y * 74 + 15 * noise(p, 4.0)) * (0.35 + noise(p + 2, 5.0))
    coat = smin(coat, sleeves, 0.030)
    hood = smin(egg(p, (0.0, 0.690, -0.01), (0.150, 0.185, 0.165)), egg(p, (0, 0.545, -0.01), (0.175, 0.085, 0.145)), 0.07)
    hood = np.maximum(hood, -egg(p, (0, 0.675, 0.17), (0.098, 0.138, 0.165))) - 0.006 * np.sin(p[..., 0] * 40 + y * 30 + 11 * noise(p, 5.0))
    face = smin(egg(p, (0, 0.665, 0.030), (0.082, 0.115, 0.080)), egg(p, (0, 0.655, 0.115), (0.016, 0.035, 0.020)), 0.03)
    face = np.maximum(face, -egg(q, (0.034, 0.690, 0.110), (0.024, 0.016, 0.022)))
    scarf = egg(p, (0, 0.555, 0.045), (0.125, 0.062, 0.110)) - 0.009 * np.sin(y * 120 + p[..., 0] * 34 + 9 * noise(p, 6.0))
    legs = pipe(q, [(0.118, -0.40, -0.01), (0.126, -0.66, 0.015), (0.130, -0.88, 0.0)], 0.105, 0.078) - 0.0065 * np.sin(y * 66 + 15 * noise(p, 4.0)) * (0.35 + noise(p + 2, 5.0))
    boots = smin(rod(q, (0.132, -0.72, 0.0), (0.134, -0.93, 0.0), 0.090, 0.080), egg(q, (0.142, -0.945, 0.085), (0.080, 0.062, 0.135)), 0.05)
    boots = np.maximum(boots, -0.985 - y)
    sole = np.maximum(np.minimum(egg(q, (0.142, -0.985, 0.075), (0.092, 0.05, 0.150)), egg(q, (0.134, -0.985, -0.01), (0.088, 0.05, 0.09))), np.abs(y + 0.985) - 0.022)
    hands = np.minimum(egg(p, (-0.332, -0.295, 0.095), (0.052, 0.078, 0.052)), egg(p, (0.272, -0.030, 0.300), (0.062, 0.060, 0.062)))
    pack = box(p - v(0, 0.24, -0.255), (0.255, 0.275, 0.115), 0.07) - 0.008 * noise(p, 9.0)
    roll = rod(p, (-0.27, 0.545, -0.25), (0.27, 0.545, -0.25), 0.085) - 0.006 * np.sin(p[..., 0] * 60)
    chest = np.maximum((flat - r) * 0.62 - 0.016, np.abs(y - 0.22) - 0.26)
    strap = np.maximum(np.maximum(chest, np.abs(q[..., 0] - 0.135 + 0.10 * (y - 0.2)) - 0.026), -p[..., 2])
    belt = np.maximum((flat - r) * 0.62 - 0.020, np.abs(y + 0.045) - 0.030)
    buckle = box(p - v(0.012, -0.045, 0.172), (0.044, 0.038, 0.012), 0.008)
    t = turn(p - v(0.262, -0.012, 0.36), x=78, z=0)
    grip = lathe(t, [(-0.10, 0.036), (0.05, 0.036), (0.07, 0.056), (0.125, 0.060)], 0.004)
    glass = tin(t - v(0, 0.125, 0), 0.052, 0.010, 0.004)
    return [(coat, 0), (hood, 0), (face, 1), (scarf, 2), (legs, 3), (boots, 4), (sole, 5), (hands, 4), (np.minimum(pack, roll), 6), (np.minimum(strap, belt), 7),
            (buckle, 8), (grip, 9), (glass, 10)]


def survivor_paint(i, p, n):
    flat = np.full(p.shape[:-1], 1.0, F)
    grime = step(0.36, 0.70, fbm(p, 5.0, 5))
    mud = step(-0.30, -0.95, p[..., 1] + 0.25 * fbm(p, 6.0, 4))
    if i == 0:  # waxed canvas, wet on the shoulders
        c = mix((0.098, 0.090, 0.058), (0.030, 0.029, 0.022), grime)
        c = mix(c, (0.075, 0.050, 0.029), 0.65 * mud)
        weave = 0.80 + 0.40 * noise(p * v(1.0, 2.4, 1.0), 42.0)
        c = c * weave[..., None]
        return c, 0.60 - 0.26 * step(0.15, 0.50, p[..., 1]) + 0.12 * fbm(p, 14), 0.0, 0.35, 0.0
    if i == 1:
        return mix((0.105, 0.058, 0.040), (0.030, 0.017, 0.013), np.clip(step(0.655, 0.72, p[..., 1]) + step(0.055, 0.085, np.abs(p[..., 0])), 0, 1)), 0.45 * flat, 0.0, 0.2, 0.15
    if i == 2:
        return mix((0.150, 0.018, 0.013), (0.045, 0.008, 0.007), grime) * (0.7 + 0.6 * noise(p, 40.0))[..., None], 0.85 * flat, 0.0, 0.0, 0.0
    if i == 3:
        return mix((0.052, 0.058, 0.070), (0.085, 0.062, 0.040), np.clip(0.3 * grime + 0.7 * mud, 0, 1)), 0.75 * flat, 0.0, 0.1, 0.0
    if i == 4:
        return mix((0.120, 0.058, 0.028), (0.080, 0.058, 0.036), np.clip(0.4 * grime + 0.5 * mud, 0, 1)), 0.40 + 0.2 * grime, 0.0, 0.4, 0.0
    if i == 5:
        return np.broadcast_to(v(0.022, 0.020, 0.018), p.shape).copy(), 0.8 * flat, 0.0, 0.0, 0.0
    if i == 6:
        return mix((0.098, 0.074, 0.040), (0.045, 0.034, 0.022), grime), 0.7 * flat, 0.0, 0.1, 0.0
    if i == 7:
        return mix((0.120, 0.055, 0.022), (0.036, 0.018, 0.010), grime), 0.38 * flat, 0.0, 0.2, 0.0
    if i == 8:
        return mix((0.62, 0.42, 0.17), (0.20, 0.12, 0.05), grime), 0.28 * flat, 1.0, 0.0, 0.0
    if i == 9:
        return mix((0.20, 0.19, 0.18), (0.07, 0.065, 0.06), grime), 0.32 * flat, 1.0, 0.0, 0.0
    return mix((1.75, 1.22, 0.55), (1.10, 0.50, 0.13), step(0.012, 0.050, np.hypot(p[..., 0] - 0.262, p[..., 1] - 0.014))), 0.2 * flat, 0.0, 0.0, 1.0


IRON = dict(x=16, y=-24, z=-40)


def iron_pipe(p):
    """A length of water pipe with its coupling still on, bound with rag and tape where the hands go."""
    p = turn(p, **IRON)
    q = p - v(0, -0.02, 0)
    tube = np.maximum(tin(q, 0.115, 1.06, 0.012), -tin(q - v(0, 1.02, 0), 0.075, 0.16, 0.004))
    thread = step(0.80, 0.82, q[..., 1]) * 0.010 * np.sin(q[..., 1] * 95)
    tube = tube - thread - 0.007 * fbm(p, 11, 3)
    sleeve = tin(q - v(0, 0.60, 0), 0.190, 0.165, 0.022)
    for y in (0.465, 0.735):
        sleeve = np.minimum(sleeve, tin(q - v(0, y, 0), 0.216, 0.034, 0.012))
    tee = np.maximum(rod(q, (0, 0.60, 0), (0.34, 0.60, 0), 0.128), -rod(q, (0.24, 0.60, 0), (0.60, 0.60, 0), 0.082))
    collar = np.maximum(rod(q, (0.29, 0.60, 0), (0.345, 0.60, 0), 0.158), -rod(q, (0.24, 0.60, 0), (0.60, 0.60, 0), 0.082))
    head = np.maximum(np.minimum(smin(sleeve, tee, 0.03), collar), -tin(q - v(0, 0.60, 0), 0.10, 0.5, 0.004))
    wind = np.abs(np.sin((q[..., 1] + 0.10 * np.arctan2(q[..., 2], q[..., 0]) / np.pi) * 21.0))
    grip = tin(q - v(0, -0.66, 0), 0.150, 0.30, 0.03) + 0.016 * (1 - wind) ** 2 - 0.010 * fbm(p, 14, 3)
    tail = rod(q, (0.13, -0.40, 0.05), (0.27, -0.60, 0.10), 0.030, 0.016)
    return [(tube, 0), (head - 0.006 * fbm(p, 13, 3), 1), (np.minimum(grip, tail), 2)]


def iron_pipe_paint(i, p, n):
    p = turn(p, **IRON)
    rust = rusty(p)
    if i == 2:
        c = mix((0.36, 0.30, 0.22), (0.13, 0.095, 0.065), step(0.30, 0.72, fbm(p, 6)))
        return mix(c, (0.16, 0.022, 0.014), 0.75 * step(0.60, 0.70, fbm(p + 2, 5))), np.full(p.shape[:-1], 0.85, F), 0.0, 0.0, 0.0
    base = (0.36, 0.355, 0.35) if i == 0 else (0.25, 0.235, 0.22)
    return mix(base, (0.27, 0.105, 0.040), (0.72 if i == 0 else 0.92) * rust), 0.26 + 0.42 * rust, 1.0 - 0.75 * rust, 0.0, 0.0


SHOP = {"melee": (iron_pipe, iron_pipe_paint, 0.98), "icon_health": (heart, heart_paint, 1.06), "icon_stamina": (lungs, lungs_paint, 1.02), "icon_battery": (battery, battery_paint, 1.02),
        "icon_ammo": (ammo, ammo_paint, 1.06), "explosive": (explosive, explosive_paint, 1.04), "taser": (taser, taser_paint, 1.08),
        "icon_eye": (eye, eye_paint, 1.04), "icon_boot": (boot, boot_paint, 1.02), "icon_medal": (medal, medal_paint, 1.00),
        "icon_skull": (skull, skull_paint, 0.98), "icon_watch": (watch, watch_paint, 1.02), "icon_siren": (siren, siren_paint, 0.92),
        "icon_lamp": (lamp, lamp_paint, 1.10), "icon_drop": (drop, drop_paint, 1.02), "icon_match": (match, match_paint, 1.10),
        "transformer": (transformer, transformer_paint, 1.02), "icon_lock": (lock, lock_paint, 1.02),
        "../screens_v2/survivor_equipment_silhouette": (survivor, survivor_paint, 1.02, (256, 512))}
KEY = unit(v(-0.55, 0.80, 0.70))
BACK = unit(v(0.75, 0.35, -0.55))


def room(d, rough):
    """What a wet or polished side mirrors: a long lamp above, a window to the right, a dark floor."""
    lamp = np.exp(-(((d @ unit(v(-0.45, 0.85, 0.35))) - 1) / (0.020 + rough * 0.35)) ** 2 * 0.5)
    pane = np.exp(-(((d @ unit(v(0.9, 0.25, 0.25))) - 1) / (0.030 + rough * 0.35)) ** 2 * 0.5)
    sky = 0.5 + 0.5 * d[..., 1]
    gain = 1.0 / (1.0 + 3.0 * rough)
    return (v(0.10, 0.105, 0.12) * (0.25 + 0.75 * sky)[..., None] + v(5.2, 4.5, 3.5) * (lamp * gain)[..., None] + v(1.0, 1.35, 1.9) * (pane * gain)[..., None])


def picture(name: str) -> Image.Image:
    solid, paint, scale, *frame = SHOP[name]
    wide, tall = frame[0] if frame else (SIZE, SIZE)
    axis = ((np.arange(wide * SS) + 0.5) / (tall * SS) * 2 - wide / tall).astype(F) * scale
    x, y = np.meshgrid(axis, (1 - (np.arange(tall * SS) + 0.5) / (tall * SS) * 2).astype(F) * scale)
    x, y = x.ravel(), y.ravel()

    def closest(p):
        return np.minimum.reduce([d for d, _ in solid(p)])

    def dist(p):  # in small lots, which stay in the cache of the processor
        lots = [p[i:i + 12000] for i in range(0, len(p), 12000)]
        return np.concatenate(list(crew.map(closest, lots))) if len(lots) > 1 else closest(p)

    crew = ThreadPoolExecutor(5 if frame else 1)

    o = np.stack([x, y, np.full_like(x, 1.6)], -1)
    down = v(0, 0, -1)
    t = np.zeros_like(x)
    live = np.ones(x.shape, bool)
    hit = np.zeros(x.shape, bool)
    for _ in range(90):
        idx = np.flatnonzero(live)
        if not idx.size:
            break
        d = dist(o[idx] + t[idx, None] * down)
        t[idx] += d * 0.75
        hit[idx[d < 0.0015]] = True
        live[idx] = (d >= 0.0015) & (t[idx] < 3.2)
    at = np.flatnonzero(hit)
    p = o[at] + t[at, None] * down

    def slope(e):
        g = [dist(p + v(*(e if i == j else 0 for j in range(3)))) - dist(p - v(*(e if i == j else 0 for j in range(3)))) for i in range(3)]
        return unit(np.stack(g, -1))

    n = slope(0.004)
    edge = np.clip(1 - np.sum(n * slope(0.05), -1), 0, 1)

    shade = np.ones(len(p), F)  # soft shadow of the lamp
    s = np.full(len(p), 0.03, F)
    for _ in range(26):
        d = dist(p + n * 0.012 + s[:, None] * KEY)
        shade = np.minimum(shade, np.clip(7.0 * d / s, 0, 1))
        s += np.clip(d, 0.015, 0.12)
    dark = np.zeros(len(p), F)
    for i in range(1, 6):
        h = 0.045 * i
        dark += (h - dist(p + n * h)) * 0.72 ** i
    hollow = np.clip(1 - 2.6 * dark, 0.08, 1)

    parts = solid(p)
    near = np.argmin(np.stack([d for d, _ in parts]), 0)
    ids = np.array([i for _, i in parts])[near]
    colour, rough = np.zeros((len(p), 3), F), np.zeros(len(p), F)
    metal, wet, through = np.zeros(len(p), F), np.zeros(len(p), F), np.zeros(len(p), F)
    for i in np.unique(ids):
        m = ids == i
        c, r, me, we, th = paint(i, p[m], n[m])
        colour[m], rough[m], metal[m], wet[m], through[m] = c, r, me, we, th
    # dirt sits in the hollows, an edge is rubbed paler
    colour *= (0.45 + 0.55 * hollow)[:, None]
    colour += (np.clip(edge * 2.4, 0, 0.5) * (1 - wet) * 0.16)[:, None] * v(1.0, 0.93, 0.82)

    see = v(0, 0, 1)
    out = np.zeros((len(p), 3), F)
    f0 = mix(v(0.045, 0.045, 0.045), colour, metal)
    for way, light, block in ((KEY, v(3.6, 3.1, 2.45), shade), (BACK, v(1.0, 1.45, 2.1), np.ones(len(p), F) * hollow)):
        nl = n @ way
        lit = np.clip((nl + through) / (1 + through), 0, 1) * (block * (1 - through * 0.5) + through * 0.5 * np.clip(block + 0.3, 0, 1))
        half = unit((way + see)[None])[0]
        nh = np.clip(n @ half, 0, 1)
        a2 = np.clip(rough, 0.08, 1) ** 4
        spec = a2 / (np.pi * (nh * nh * (a2 - 1) + 1) ** 2) * 0.25 / np.maximum(0.25, 0.5 * (np.clip(nl, 0, 1) + n[:, 2]))
        out += (colour * (1 - metal)[:, None] / np.pi * 1.35 * lit[:, None] + f0 * (np.minimum(spec, 9.0) * np.clip(nl, 0, 1) * block)[:, None]) * light
    fres = np.clip(1 - n[:, 2], 0, 1) ** 5
    bounce = 2 * n[:, 2:3] * n - see
    out += room(bounce, rough) * (f0 + (1 - f0) * (fres * (1 - rough) * 0.8)[:, None]) * hollow[:, None] * (0.55 + 0.45 * wet + 0.6 * metal)[:, None]
    burn = np.maximum(colour - 1, 0)
    out += burn * 0.55
    out += np.minimum(colour, 1) * (1 - metal)[:, None] * (v(0.20, 0.22, 0.27) * (0.6 + 0.4 * n[:, 1:2])) * hollow[:, None]
    out = out * ((0.92 if solid in (heart, lungs, eye, drop) else 0.62) * (0.74 + 0.52 * step(0.30, 0.66, fbm(p + 3, 3.2, 5))))[:, None]  # years of handling
    out = (out * (2.51 * out + 0.03)) / (out * (2.43 * out + 0.59) + 0.14)  # the film curve of the game's own grade
    out = np.clip(out, 0, 1) ** (1 / 2.2)

    full = np.zeros((len(x), 4), F)
    full[at, :3], full[at, 3] = out, 1
    small = full.reshape(tall, SS, wide, SS, 4).mean((1, 3))
    small[..., :3] /= np.maximum(small[..., 3:], 1e-4)
    # the painted pictures are drawn with a dark contour and a crisp grain
    a = Image.fromarray((small[..., 3] * 255).astype(np.uint8))
    inner = np.asarray(a.filter(ImageFilter.GaussianBlur(1.6)), F) / 255
    small[..., :3] *= (0.42 + 0.58 * step(0.50, 0.92, inner))[..., None]
    soft = np.asarray(Image.fromarray((np.clip(small[..., :3], 0, 1) * 255).astype(np.uint8)).filter(ImageFilter.GaussianBlur(1.1)), F) / 255
    small[..., :3] += (small[..., :3] - soft) * 0.75
    if burn.any():
        light = np.zeros((len(x), 3), F)
        light[at] = burn
        light = light.reshape(tall, SS, wide, SS, 3).mean((1, 3))
        halo = np.zeros_like(light)
        for k in range(3):
            chan = Image.fromarray(np.clip(light[..., k] * 56, 0, 255).astype(np.uint8))
            halo[..., k] = sum(np.asarray(chan.filter(ImageFilter.GaussianBlur(r)), F) / 56 * w for r, w in ((5, 0.30), (12, 0.34)))
        halo = 1 - np.exp(-halo * 0.9)
        air = halo.max(-1) * 0.8
        rim = [np.clip(np.minimum(np.arange(k), np.arange(k)[::-1]) / 8, 0, 1) for k in (wide, tall)]
        air = air * rim[0][None] * rim[1][:, None]
        a = np.clip(small[..., 3], 0, 1)
        whole = a + air * (1 - a)
        tint = halo / np.maximum(halo.max(-1, keepdims=True), 1e-4)
        small[..., :3] = (np.clip(small[..., :3], 0, 1) * a[..., None] + tint * (air * (1 - a))[..., None]) / np.maximum(whole, 1e-4)[..., None]
        small[..., :3] += halo * (0.25 * a)[..., None]
        small[..., 3] = whole
    return Image.fromarray((np.clip(small, 0, 1) * 255 + 0.5).astype(np.uint8), "RGBA")


def main() -> int:
    names = [a for a in sys.argv[1:] if a in SHOP] or list(SHOP)
    with ProcessPoolExecutor(max_workers=6) as pool:
        for name, im in zip(names, pool.map(picture, names)):
            im.save(OUT / f"{name}.webp", quality=92, alpha_quality=100, method=6)
            print(name, (OUT / f"{name}.webp").stat().st_size)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
