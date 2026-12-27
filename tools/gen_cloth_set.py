#!/usr/bin/env python3
"""The cloth surface of rags and fabric: a coarse weave with soft folds and old stains, tileable, made here and not taken from anywhere.

Writes assets/textures/pbr/cloth_{albedo,normal,rough}.webp. Run without arguments.
"""
import math
from pathlib import Path

import numpy as np
from PIL import Image

SIDE = 256
OUT = Path(__file__).resolve().parents[1] / "assets/textures/pbr"
rng = np.random.default_rng(47)


def waves(count: int, low: int, high: int) -> np.ndarray:
    """Tileable smooth noise, -1 to 1."""
    y, x = np.mgrid[0:SIDE, 0:SIDE] / SIDE * 2 * math.pi
    total = np.zeros((SIDE, SIDE))
    for _ in range(count):
        fx, fy = rng.integers(-high, high + 1, 2)
        if max(abs(fx), abs(fy)) < low:
            fx = low
        total += np.cos(fx * x + fy * y + rng.uniform(0, 2 * math.pi)) / math.hypot(fx, fy) ** 0.8
    return total / np.abs(total).max()


def main() -> None:
    y, x = np.mgrid[0:SIDE, 0:SIDE]
    warp = 0.5 + 0.5 * np.cos(x / 4 * 2 * math.pi)
    weft = 0.5 + 0.5 * np.cos(y / 4 * 2 * math.pi)
    over = (x // 4 + y // 4) % 2 == 0
    thread = np.where(over, warp, weft) * np.where(over, rng.uniform(0.7, 1.0, SIDE // 4)[x // 4], rng.uniform(0.7, 1.0, SIDE // 4)[y // 4])
    folds = waves(14, 1, 4)
    stains = np.clip(waves(20, 1, 5) * 1.6 - 0.35, 0, 1)
    tone = 0.62 + 0.20 * thread + 0.13 * folds + 0.05 * waves(30, 6, 14)
    colour = np.stack([tone * 1.00, tone * 0.955, tone * 0.87], -1)
    colour *= 1 - stains[..., None] * np.array([0.42, 0.50, 0.58])
    height = 0.55 * thread + 5.0 * folds
    dx = (np.roll(height, -1, 1) - np.roll(height, 1, 1)) * 0.9
    dy = (np.roll(height, -1, 0) - np.roll(height, 1, 0)) * 0.9
    normal = np.stack([-dx, dy, np.ones_like(dx)], -1)
    normal = normal / np.linalg.norm(normal, axis=-1, keepdims=True) * 0.5 + 0.5
    rough = np.clip(0.93 - 0.10 * stains, 0, 1)
    for name, data in (("albedo", colour), ("normal", normal), ("rough", np.repeat(rough[..., None], 3, -1))):
        Image.fromarray((np.clip(data, 0, 1) * 255).astype(np.uint8)).save(OUT / f"cloth_{name}.webp", quality=88, method=6)


if __name__ == "__main__":
    main()
