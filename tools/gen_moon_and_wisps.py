#!/usr/bin/env python3
"""The moon disc and the tileable cirrus of the night sky (assets/shaders/night_sky.gdshader), drawn from scratch: no photograph is used.
The maria stand where they are on the near side, north up; the phase is a waxing gibbous. usage: gen_moon_and_wisps.py"""
import pathlib
import numpy as np
from PIL import Image

SKY = pathlib.Path(__file__).resolve().parents[1] / "assets" / "textures" / "sky"
# x and y of the centre, the two half axes, the tilt in degrees and the depth, in radii of the disc
MARIA = [(-0.56, 0.12, 0.24, 0.50, 8, 0.80), (-0.23, 0.52, 0.32, 0.27, 0, 1.00), (0.25, 0.44, 0.19, 0.17, 0, 1.00), (0.42, 0.12, 0.25, 0.18, -20, 1.05),
         (0.80, 0.28, 0.065, 0.105, 0, 1.00), (0.70, -0.10, 0.11, 0.20, 10, 0.85), (0.49, -0.26, 0.10, 0.10, 0, 0.80), (-0.18, -0.34, 0.24, 0.16, 15, 0.80),
         (-0.56, -0.40, 0.11, 0.11, 0, 0.95), (-0.32, -0.12, 0.26, 0.17, 0, 0.62), (0.02, 0.82, 0.50, 0.045, 0, 0.55), (0.04, 0.20, 0.10, 0.10, 0, 0.55)]
CRATERS = [(-0.12, -0.70, 0.045, 0.62), (-0.33, 0.17, 0.040, 0.42), (-0.60, 0.13, 0.022, 0.40), (-0.66, 0.41, 0.022, 0.55), (0.06, -0.12, 0.030, 0.10), (0.52, -0.44, 0.030, 0.12)]


def noise(size, slope, rng, low=1.0, across=1.0):
    """Spectral noise from 0 to 1, its power falling with the frequency. It is periodic by nature: no seam on any side."""
    fy, fx = np.meshgrid(np.fft.fftfreq(size) * size, np.fft.fftfreq(size) * size, indexing="ij")
    f = np.hypot(fy, fx * across)
    power = np.where(f < low, 0, 1 / np.maximum(f, 1e-6) ** slope)
    field = np.fft.ifft2(np.fft.fft2(rng.standard_normal((size, size))) * power).real
    return np.clip(0.5 + field / (field.std() * 5.0), 0, 1)


def moon(size=256, over=3):
    n = size * over
    rng = np.random.default_rng(1969)
    axis = (np.arange(n) + 0.5) / n * 2 - 1
    x, y = np.meshgrid(axis * 1.04, -axis * 1.04)
    r = np.hypot(x, y)
    z = np.sqrt(np.clip(1 - r * r, 0, 1))
    wx, wy = x + (noise(n, 1.7, rng, 3) - 0.5) * 0.42, y + (noise(n, 1.7, rng, 3) - 0.5) * 0.42
    clear = np.ones_like(x)
    for cx, cy, a, b, tilt, depth in MARIA:
        t = np.radians(tilt)
        u, v = (wx - cx) * np.cos(t) + (wy - cy) * np.sin(t), -(wx - cx) * np.sin(t) + (wy - cy) * np.cos(t)
        e = np.hypot(u / a, v / b)
        clear *= 1 - min(depth, 1.0) * 0.86 / (1 + np.exp((e - 1.0) * 9.0))
    sea, soil = 1 - clear, noise(n, 1.15, rng, 6)
    albedo = 0.84 + (soil - 0.5) * 0.30 - sea * (0.40 + (noise(n, 1.4, rng, 4) - 0.5) * 0.30)
    for cx, cy, size_, power in CRATERS:
        dx, dy = x - cx, y - cy
        d = np.hypot(dx, dy)
        rays = 0.5 + 0.5 * np.cos(np.arctan2(dy, dx) * 9 + cx * 40 + (soil - 0.5) * 7)
        albedo += power * (0.24 * np.exp(-(d / size_) ** 2) + 0.15 * rays ** 3 * np.exp(-d / (size_ * 7)))
    sun = np.array([0.56, 0.10, 0.82])
    sun /= np.linalg.norm(sun)
    # Dust scatters straight back: the full side is flat to the limb, only the terminator falls away.
    lit = x * sun[0] + y * sun[1] + z * sun[2]
    relief = (noise(n, 1.2, rng, 9) - 0.5) * 0.16
    shade = np.clip((lit + relief * np.exp(-np.clip(lit, 0, 1) * 6) + 0.02) * 2.3, 0, 1) ** 0.9 * (0.88 + 0.12 * z)
    alpha = np.clip((1 - r) * n / 2 / over / 1.6 + 0.5, 0, 1)
    grey = np.clip(albedo * shade, 0, 1) ** (1 / 2.2)
    rgb = np.stack([grey, grey * 0.985, grey * 0.950], -1)
    picture = np.concatenate([rgb * (alpha > 0)[..., None], alpha[..., None]], -1)
    return Image.fromarray((picture * 255 + 0.5).astype(np.uint8), "RGBA").resize((size, size), Image.LANCZOS)


def wisps(size=512):
    rng = np.random.default_rng(45)
    veil = noise(size, 1.9, rng, 2, 1.6)
    streak = noise(size, 1.75, rng, 3, 2.6)
    cover = 1 / (1 + np.exp(-(veil - 0.52) * 11))
    thread = np.clip((streak - 0.22) / 0.62, 0, 1) ** 1.5
    return Image.fromarray((np.clip(cover * thread * 1.35, 0, 1) * 255).astype(np.uint8), "L")


if __name__ == "__main__":
    moon().save(SKY / "moon_disc_256.webp", quality=88, method=6, exact=True)
    wisps().save(SKY / "night_wisps_512.webp", quality=78, method=6)
    for name in ("moon_disc_256.webp", "night_wisps_512.webp"):
        print(name, (SKY / name).stat().st_size)
