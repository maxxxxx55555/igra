#!/usr/bin/env python3
"""Draws the crests of the districts in the hand of the touch keys (tools/gen_hud_etch.py): worn ash stamped on dark glass, one colour at most.

Every other sign of the menus is a painted still life (tools/gen_item_renders.py).

    python tools/gen_menu_marks.py
"""
import math
from pathlib import Path

import numpy as np
from PIL import Image, ImageChops, ImageDraw, ImageFilter


ART = Path(__file__).resolve().parents[1] / "assets/textures"
CELL, SS = 128, 4
STEEL = ((152, 154, 150), (40, 44, 48))
ASH = ((222, 215, 201), (150, 145, 134))  # the ink at the top and at the foot of a silhouette


class Pen:
    """Solid shapes in the units of the cell, about its centre, drawn four times too large. v=0 cuts a hole."""

    def __init__(self, dx: float = 0.0, dy: float = 0.0, scale: float = 1.0) -> None:
        self.im = Image.new("L", (CELL * SS, CELL * SS), 0)
        self.d = ImageDraw.Draw(self.im)
        self.dx, self.dy, self.k, self.turn = dx, dy, scale, 0.0

    def at(self, x: float, y: float) -> tuple[float, float]:
        c, s = math.cos(math.radians(self.turn)), math.sin(math.radians(self.turn))
        return ((64 + self.dx + (x * c - y * s) * self.k) * SS, (64 + self.dy + (x * s + y * c) * self.k) * SS)

    def dot(self, x: float, y: float, r: float, v: int = 255) -> None:
        cx, cy = self.at(x, y)
        r *= SS * self.k
        self.d.ellipse((cx - r, cy - r, cx + r, cy + r), fill=v)

    def line(self, pts, w: float, v: int = 255, closed: bool = False) -> None:
        pts = list(pts) + ([pts[0]] if closed else [])
        self.d.line([self.at(*p) for p in pts], fill=v, width=round(w * SS * self.k), joint="curve")
        for p in pts:
            self.dot(p[0], p[1], w * 0.5, v)

    def cut(self, pts, w: float) -> None:
        """A dark line with square ends."""
        self.d.line([self.at(*p) for p in pts], fill=0, width=max(1, round(w * SS * self.k)))

    def poly(self, pts, v: int = 255, soft: float = 0.0) -> None:
        self.d.polygon([self.at(*p) for p in pts], fill=v)
        if soft:
            self.line(pts, soft, v, True)

    def box(self, x0: float, y0: float, x1: float, y1: float, v: int = 255, soft: float = 1.0) -> None:
        h = soft * 0.5
        self.poly([(x0 + h, y0 + h), (x1 - h, y0 + h), (x1 - h, y1 - h), (x0 + h, y1 - h)], v, soft)

    def limb(self, *joints) -> None:
        """A tapered limb through (x, y, radius) joints."""
        for (x0, y0, r0), (x1, y1, r1) in zip(joints, joints[1:]):
            n = max(6, int(math.hypot(x1 - x0, y1 - y0) * 2.5))
            for i in range(n + 1):
                t = i / n
                self.dot(x0 + (x1 - x0) * t, y0 + (y1 - y0) * t, r0 + (r1 - r0) * t)

    def arc(self, r: float, a0: float, a1: float, w: float, v: int = 255, x: float = 0.0, y: float = 0.0) -> None:
        n = max(8, int(abs(a1 - a0) / 4))
        turn = [math.radians(a0 + (a1 - a0) * i / n) for i in range(n + 1)]
        self.line([(x + r * math.cos(a), y + r * math.sin(a)) for a in turn], w, v)

    def over(self, draw, gap: float = 1.7) -> None:
        """Lays a part on top of the others with a dark seam round it, so that crossed limbs stay apart at the size of a thumb."""
        top = Pen(self.dx, self.dy, self.k)
        top.turn = self.turn
        draw(top)
        seam = top.im.filter(ImageFilter.GaussianBlur(gap * SS * self.k * 0.62)).point(lambda v: 255 if v > 26 else 0)
        self.im.paste(0, (0, 0), seam.filter(ImageFilter.GaussianBlur(1.0)))
        self.im.paste(ImageChops.lighter(self.im, top.im))

    def small(self) -> Image.Image:
        return self.im.resize((CELL, CELL), Image.LANCZOS)


def over(rgb: np.ndarray, a: np.ndarray, ink, alpha: np.ndarray) -> tuple[np.ndarray, np.ndarray]:
    alpha = np.clip(alpha, 0.0, 1.0)
    total = alpha + a * (1 - alpha)
    mixed = (np.asarray(ink, float) * alpha[..., None] + rgb * (a * (1 - alpha))[..., None]) / np.maximum(total, 1e-5)[..., None]
    return mixed, total


def lit(shades, unit_x: np.ndarray, unit_y: np.ndarray) -> np.ndarray:
    """The colour of a bevel under a lamp up and to the left."""
    t = np.clip(0.5 + 0.5 * (unit_x * 0.55 + unit_y * 0.84), 0.0, 1.0)[..., None]
    return np.asarray(shades[0], float) * (1 - t) + np.asarray(shades[1], float) * t


def crest(p: Pen, name: str) -> None:
    if name == "gas_station":
        p.box(-19, -25, 7, 22, soft=3)
        p.box(-13.4, -19, 1.4, -7, 0, 1)
        p.box(-23, 23.6, 11, 28, soft=1.4)
        p.line([(10, 0), (16, 0), (16, 14), (22.4, 14), (22.4, -11), (14, -20)], 3.6)
    elif name == "hospital":
        p.box(-7.6, -25, 7.6, 25, soft=2)
        p.box(-25, -7.6, 25, 7.6, soft=2)
    elif name == "industrial":
        p.poly([(-27, 24), (-27, 0), (-12, -9), (-12, 0), (3, -9), (3, 0), (15, -6), (15, 24)], soft=1.6)
        p.poly([(18.4, 24), (19.8, -26), (26, -26), (27.4, 24)], soft=1.2)
        for x in (-19, -6, 7):
            p.box(x - 3, 9, x + 3, 15.4, 0, 0.6)
    elif name == "park":
        for y, w in ((-27, 13), (-14, 18), (0, 23)):
            p.poly([(0, y), (w, y + 18), (-w, y + 18)], soft=1.4)
        p.box(-3.6, 19, 3.6, 28, soft=1)
    elif name == "police":
        p.poly([(0, -28), (22, -20), (22, 2), (14, 17), (0, 28), (-14, 17), (-22, 2), (-22, -20)], soft=2)
        star = [(math.sin(math.pi * i / 5) * r, -math.cos(math.pi * i / 5) * r - 1) for i, r in enumerate([13.5, 5.6] * 5)]
        p.poly(star, 0)
    elif name == "power_station":
        p.poly([(6, -29), (-15, 5), (-2.4, 5), (-7, 29), (16, -6), (2.8, -6)], soft=1.6)
    elif name == "residential":
        p.box(-21, -26, 5, 27, soft=1.6)
        p.box(8, -10, 23, 27, soft=1.6)
        for y in (-19, -8, 3, 14):
            for x in (-14.4, -2.6):
                p.box(x - 3, y, x + 3, y + 6, 0, 0.4)
        for y in (-3, 8):
            p.box(12.6, y, 18.6, y + 6, 0, 0.4)
    elif name == "school":
        p.poly([(0, -20), (30, -7), (0, 6), (-30, -7)], soft=1.4)
        p.poly([(-17, 3.4), (0, 10.6), (17, 3.4), (17, 14), (0, 22), (-17, 14)], soft=1.6)
        p.line([(25, -5), (25, 14)], 2.8)
        p.dot(25, 16, 3.6)
    elif name == "substation":
        p.line([(-13, 28), (-3.6, -26), (3.6, -26), (13, 28)], 3.6)
        for y, w in ((-17, 21), (-4, 17)):
            p.line([(-w, y), (w, y)], 3.4)
            for x in (-w + 1, w - 1):
                p.line([(x, y), (x, y + 6)], 2.8)
        p.line([(-7.6, 4), (10.4, 17), (-12, 27)], 2.6)
        p.line([(7.6, 4), (-10.4, 17), (12, 27)], 2.6)
    elif name == "suburbs":
        p.poly([(0, -25), (29, 0), (23, 0), (23, 25), (-23, 25), (-23, 0), (-29, 0)], soft=1.6)
        p.box(12, -23, 18.6, -10, soft=1)
        p.box(-5, 7, 5, 26, 0, 0.6)
    elif name == "warehouses":
        p.poly([(-29, -8), (0, -24), (29, -8), (29, 26), (-29, 26)], soft=1.6)
        p.box(-20, 0, 20, 27, 0, 0.6)
        for y in (5, 12, 19):
            p.line([(-17, y), (17, y)], 3.4)


def stamp(draw, name: str, side: int, scale: float, disc: bool, ink=ASH) -> Image.Image:
    """`disc`: a round of dark glass in a thin rim, for a mark that stands on a map or on the street."""
    n = CELL * 2
    axis = (np.arange(n) + 0.5) / 2 - 64
    x, y = np.meshgrid(axis, axis)
    rgb, a = np.zeros((n, n, 3)), np.zeros((n, n))
    if disc:
        edge = np.hypot(x, y) - 60
        inside = np.clip(0.5 - edge, 0, 1)
        rgb, a = over(rgb, a, np.array([15, 17, 19]) - np.clip(y / 60, -1, 1)[..., None] * np.array([6, 7, 8]), inside * 0.86)
        rgb, a = over(rgb, a, lit(STEEL, x / 60, y / 60), np.clip(1.5 - np.abs(edge + 1.8) * 0.8, 0, 1) * inside * 0.9)
    pen = Pen(scale=scale)
    draw(pen, name)
    drawn = pen.small()
    shade = drawn.filter(ImageFilter.GaussianBlur(2.2)).resize((n, n), Image.BICUBIC)
    rgb, a = over(rgb, a, (3, 4, 6), np.asarray(shade, float) / 255 * 0.75)
    mask = np.asarray(drawn.resize((n, n), Image.BICUBIC), float) / 255
    fall = np.clip((y + 34) / 68, 0, 1)[..., None]
    tone = np.array(ink[0], float) * (1 - fall) + np.array(ink[1], float) * fall
    relief = np.asarray(Image.fromarray((mask * 255).astype(np.uint8)).filter(ImageFilter.GaussianBlur(1.5)), float) / 255
    slope = (np.roll(relief, -1, 0) - np.roll(relief, 1, 0)) * 0.84 + (np.roll(relief, -1, 1) - np.roll(relief, 1, 1)) * 0.54
    rgb, a = over(rgb, a, np.clip(tone * (1 + np.clip(slope * 0.62, -0.34, 0.12))[..., None], 0, 232), mask)
    big = Image.fromarray(np.clip(np.dstack([rgb * a[..., None], a * 255]), 0, 255).astype(np.uint8), "RGBA").resize((side, side), Image.LANCZOS)
    out = np.asarray(big, float).copy()
    out[..., :3] /= np.maximum(out[..., 3:] / 255, 1e-3)
    return Image.fromarray(np.clip(np.round(out), 0, 255).astype(np.uint8), "RGBA")


def main() -> int:
    jobs = [(crest, n, f"crests/crest_{n}_96.png", 96, 1.10, True, ASH) for n in (
        "gas_station", "hospital", "industrial", "park", "police", "power_station", "residential", "school", "substation", "suburbs", "warehouses")]
    for draw, name, path, side, scale, disc, ink in jobs:
        stamp(draw, name, side, scale, disc, ink).save(ART / path, optimize=True)
    print(f"{len(jobs)} marks, {sum((ART / job[2]).stat().st_size for job in jobs)} bytes")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
