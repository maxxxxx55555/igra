#!/usr/bin/env python3
"""Draws the touch HUD of Last Streetlight: one atlas of sculpted keys (scripts/ui/pubg_touch_arc_layout.gd).

Every control is one picture of one texture, so the renderer sends the whole thumb arc in a single batch: a disc of dark obsidian glass that
lets the street through, a bevelled rim lit from the upper left (sodium on the key that fires, gunmetal on the rest) and a solid pictogram.
The last cells are the two plates of the quick bar, idle and in the hands.

    python tools/gen_hud_etch.py
"""
import math
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw, ImageFilter

OUT = Path(__file__).resolve().parents[1] / "assets/textures/ui_craft/touch_aaa/hud_etch_atlas.webp"
CELL, SS = 128, 4
COLUMNS = 5
# The order is the index in PubgTouchArcLayout.CELLS.
NAMES = ["attack", "interact", "stealth", "sprint", "flash", "uv", "strobe", "inventory", "pause", "log",
         "melee", "dodge", "reload", "jump", "wheel", "workbench", "map", "slot", "slot_held", "blank"]
COST_BELOW = ("flash", "uv", "strobe")  # their cost is written under the pictogram
STEEL = ((206, 216, 224), (58, 66, 74))
SODIUM = ((255, 214, 138), (150, 88, 26))


class Pen:
    """Solid shapes in the units of the cell, about its centre, drawn four times too large. v=0 cuts a hole."""

    def __init__(self, dx: float = 0.0, dy: float = 0.0, scale: float = 1.0) -> None:
        self.im = Image.new("L", (CELL * SS, CELL * SS), 0)
        self.d = ImageDraw.Draw(self.im)
        self.dx, self.dy, self.k = dx, dy, scale

    def at(self, x: float, y: float) -> tuple[float, float]:
        return ((64 + self.dx + x * self.k) * SS, (64 + self.dy + y * self.k) * SS)

    def dot(self, x: float, y: float, r: float, v: int = 255) -> None:
        cx, cy = self.at(x, y)
        r *= SS * self.k
        self.d.ellipse((cx - r, cy - r, cx + r, cy + r), fill=v)

    def line(self, pts, w: float, v: int = 255, closed: bool = False) -> None:
        pts = list(pts) + ([pts[0]] if closed else [])
        self.d.line([self.at(*p) for p in pts], fill=v, width=round(w * SS * self.k), joint="curve")
        for p in pts:
            self.dot(p[0], p[1], w * 0.5, v)

    def poly(self, pts, v: int = 255, soft: float = 0.0) -> None:
        self.d.polygon([self.at(*p) for p in pts], fill=v)
        if soft:
            self.line(pts, soft, v, True)

    def arc(self, r: float, a0: float, a1: float, w: float, v: int = 255, x: float = 0.0, y: float = 0.0) -> None:
        n = max(8, int(abs(a1 - a0) / 4))
        turn = [math.radians(a0 + (a1 - a0) * i / n) for i in range(n + 1)]
        self.line([(x + r * math.cos(a), y + r * math.sin(a)) for a in turn], w, v)

    def small(self) -> Image.Image:
        return self.im.resize((CELL, CELL), Image.LANCZOS)


def spun(pts, degrees: float):
    c, s = math.cos(math.radians(degrees)), math.sin(math.radians(degrees))
    return [(x * c - y * s, x * s + y * c) for x, y in pts]


def glyph(name: str) -> Image.Image:
    p = Pen(0, -12, 0.84) if name in COST_BELOW else Pen()
    if name == "attack":  # three rounds, leaning into the shot
        for i in (-1, 0, 1):
            ox, oy = i * 15.5, i * -2.0
            case = spun([(-5.6, -2), (5.6, -2), (5.6, 21), (-5.6, 21)], 14)
            nose = spun([(-5.6, -6), (-4.6, -15), (-2.2, -22), (0, -25), (2.2, -22), (4.6, -15), (5.6, -6)], 14)
            foot = spun([(-6.6, 24.5), (6.6, 24.5), (6.6, 27.5), (-6.6, 27.5)], 14)
            for part in (case, nose, foot):
                p.poly([(x + ox, y + oy) for x, y in part], soft=0.8)
    elif name == "interact":  # an open hand
        for x, top, w in ((-12.5, -17, 7.6), (-3.6, -25, 7.8), (5.4, -23, 7.8), (14, -15, 7.2)):
            p.line([(x, top), (x * 0.92, 6)], w)
        p.poly([(-16, 0), (17.4, 0), (17, 13), (11, 25), (-7, 25), (-14, 15)], soft=3)
        p.line([(-24.5, -1), (-13, 14)], 8)
        for x in (-8.1, 0.9, 9.8):
            p.line([(x, -12), (x, 0)], 1.7, 0)
    elif name == "stealth":  # crouched, a hand to the ground
        p.dot(12, -19, 7.6)
        p.line([(3, -9), (-13, 3)], 13)
        p.line([(3, -8), (15, 3), (22, 13)], 6.4)
        p.line([(-13, 5), (5, 10), (-1, 25), (8, 25)], 7.8)
        p.line([(-13, 6), (-17, 18), (-26, 25)], 7.8)
    elif name == "sprint":
        p.dot(11, -25, 7.0)
        p.line([(4, -12), (-3, 5)], 11.5)
        p.line([(4, -13), (13, -2), (23, -6)], 5.8)
        p.line([(2, -14), (-10, -14), (-16, -4)], 5.8)
        p.line([(-2, 6), (10, 12), (7, 27)], 7.0)
        p.line([(-3, 6), (-11, 17), (-24, 16)], 7.0)
        for y, a, b in ((-20, -29, -17), (-8, -34, -24), (4, -32, -19)):
            p.line([(a, y), (b, y)], 3.2, 170)
    elif name == "flash":
        p.poly([(-34, -7), (-12, -7), (-1, -15), (5, -15), (5, 15), (-1, 15), (-12, 7), (-34, 7)], soft=2.4)
        p.line([(-9.5, -9), (-9.5, 9)], 2.2, 0)
        p.line([(-26, 0), (-19, 0)], 3.6, 0)
        for a in (-26, 0, 26):
            c, s = math.cos(math.radians(a)), math.sin(math.radians(a))
            p.line([(3 + c * 12, s * 17), (3 + c * 30, s * 36)], 5.2)
    elif name == "uv":  # a tube between its caps, and what it throws
        p.poly([(-24, -7), (24, -7), (24, 7), (-24, 7)], soft=2)
        p.line([(-16, 0), (16, 0)], 4.6, 0)
        for x in (-29, 29):
            p.line([(x, -5), (x, 5)], 6)
        for x in (-16, 0, 16):
            for side in (-1, 1):
                p.line([(x, side * 15), (x * 1.18, side * 26)], 4.6)
    elif name == "strobe":
        star = [(math.cos(math.radians(a)) * r, math.sin(math.radians(a)) * r)
                for a, r in ((22.5 * i, 33 if i % 4 == 0 else 23 if i % 2 == 0 else 11) for i in range(16))]
        p.poly(star, soft=1.6)
        p.dot(0, 0, 5.4, 0)
    elif name == "inventory":
        p.arc(8.5, 180, 360, 5, y=-19)
        p.poly([(-19, -12), (-13, -19), (13, -19), (19, -12), (21, 24), (17, 27), (-17, 27), (-21, 24)], soft=4)
        p.line([(-20, -1), (-10, 4), (10, 4), (20, -1)], 2.8, 0)
        p.poly([(-11, 11), (11, 11), (11, 22), (-11, 22)], 0, 2)
        p.poly([(-7.6, 14.4), (7.6, 14.4), (7.6, 19.4), (-7.6, 19.4)], soft=1)
        p.line([(0, 0), (0, 8)], 4.4)
    elif name == "pause":
        for x in (-9.5, 9.5):
            p.line([(x, -16), (x, 16)], 7.6)
    elif name == "log":
        p.poly([(-18, -24), (6, -24), (18, -12), (18, 24), (-18, 24)], soft=3)
        p.poly([(6.5, -23), (6.5, -12.5), (17, -12.5)], 0, 1.6)
        p.poly([(9, -20.5), (9, -15), (14.5, -15)], soft=0.5)
        for y, b in ((-3, 10), (6, 10), (15, 2)):
            p.line([(-10, y), (b, y)], 3.2, 0)
    elif name == "melee":
        p.poly([(-6, 4), (15, -21), (25, -28), (26, -20), (4, 13)], soft=2)
        p.line([(-14, 0), (3, 17)], 5.4)
        p.line([(-9, 9), (-22, 23)], 9)
    elif name == "dodge":
        for x, v in ((-17, 150), (0, 205), (17, 255)):
            p.line([(x - 6, -15), (x + 7, 0), (x - 6, 15)], 7.4, v)
    elif name == "reload":  # a magazine inside the turn of an arrow
        p.arc(27, -48, 210, 6)
        p.poly([(9, -31), (26, -26), (16, -11)], soft=2)
        p.poly([(-7, -14), (6, -14), (8, 12), (-5, 14)], soft=3)
        for y in (-7, 0, 7):
            p.line([(-4, y), (4.5, y - 0.6)], 2.2, 0)
    elif name == "jump":
        for y, v in ((-11, 255), (7, 190)):
            p.line([(-19, y + 9), (0, y - 8), (19, y + 9)], 7.6, v)
    elif name == "wheel":
        p.dot(0, 0, 27)
        for a in range(45, 360, 90):
            c, s = math.cos(math.radians(a)), math.sin(math.radians(a))
            p.line([(c * 10, s * 10), (c * 29, s * 29)], 4, 0)
        p.dot(0, 0, 11.5, 0)
        p.dot(0, 0, 7.4)
    elif name == "workbench":
        p.dot(0, 0, 18)
        for a in range(0, 360, 45):
            c, s = math.cos(math.radians(a)), math.sin(math.radians(a))
            p.line([(c * 16, s * 16), (c * 25, s * 25)], 8)
        p.dot(0, 0, 8, 0)
    elif name == "map":
        for x, dy in ((-24, 0), (-7.4, -6), (9.2, 0)):
            p.poly([(x, -14 + dy), (x + 14.6, -20 - dy), (x + 14.6, 14 - dy), (x, 20 + dy)], soft=1.6)
    return p.small()


def lit(shades, unit_x: np.ndarray, unit_y: np.ndarray) -> np.ndarray:
    """The colour of a bevel under a lamp up and to the left."""
    t = np.clip(0.5 + 0.5 * (unit_x * 0.55 + unit_y * 0.84), 0.0, 1.0)[..., None]
    return np.asarray(shades[0], float) * (1 - t) + np.asarray(shades[1], float) * t


def over(rgb: np.ndarray, a: np.ndarray, ink, alpha: np.ndarray) -> tuple[np.ndarray, np.ndarray]:
    alpha = np.clip(alpha, 0.0, 1.0)
    total = alpha + a * (1 - alpha)
    mixed = (np.asarray(ink, float) * alpha[..., None] + rgb * (a * (1 - alpha))[..., None]) / np.maximum(total, 1e-5)[..., None]
    return mixed, total


def cell(name: str) -> Image.Image:
    axis = (np.arange(CELL * 2) + 0.5) / 2 - 64
    x, y = np.meshgrid(axis, axis)
    plate = name in ("slot", "slot_held", "inventory")
    hot = name in ("attack", "slot_held")
    rgb, a = np.zeros((CELL * 2, CELL * 2, 3)), np.zeros((CELL * 2, CELL * 2))
    if plate:  # the quick bar: 48 x 56 units, or the square of the bag
        half = np.array([40.0, 40.0]) if name == "inventory" else np.array([46.0, 54.0])
        corner = 9.0
        qx, qy = np.abs(x) - half[0] + corner, np.abs(y) - half[1] + corner
        edge = np.hypot(np.maximum(qx, 0), np.maximum(qy, 0)) + np.minimum(np.maximum(qx, qy), 0) - corner
        ux, uy = x / half[0], y / half[1]
    else:
        edge = np.hypot(x, y) - 57.0
        ux, uy = x / 57.0, y / 57.0
    if name not in ("pause", "log", "map", "blank"):
        depth = np.clip((1 - ux ** 2) * (1 - uy ** 2), 0.0, 1.0) if plate else np.clip(-edge / 57.0, 0.0, 1.0)
        inside = np.clip(0.5 - edge, 0.0, 1.0)
        rgb, a = over(rgb, a, (4, 6, 9), 0.42 * np.exp(-(np.maximum(np.hypot(x, y - 2) - 57.0 if not plate else edge, 0) / 3.4) ** 2))
        body = np.array([11, 15, 20]) + depth[..., None] * np.array([25, 31, 38]) - np.clip(uy, -1, 1)[..., None] * np.array([9, 11, 13])
        a = np.where(inside > 0, a * (1 - inside), a)
        rgb, a = over(rgb, a, body, inside * (0.80 - 0.20 * depth))
        if hot:  # the lamp behind the glass
            rgb, a = over(rgb, a, (214, 132, 44), inside * 0.40 * (1 - depth) ** (4.0 if plate else 2.2))
        rim = 2.6 if hot else 2.0
        groove = np.exp(-((edge + rim + 2.4) / 1.5) ** 2)
        rgb, a = over(rgb, a, (3, 5, 8), inside * groove * 0.62)
        band = np.clip(1.1 - np.abs(edge + rim * 0.5 + 0.6) / (rim * 0.5) * 0.62, 0.0, 1.0) * inside
        rgb, a = over(rgb, a, lit(SODIUM if hot else STEEL, ux, uy), band * (1.0 if hot else 0.86))
        sheen = np.clip(-uy, 0, 1) ** 2 * np.exp(-((edge + rim + 7) / 5.0) ** 2)
        rgb, a = over(rgb, a, (220, 232, 242), inside * sheen * 0.20)
    if name not in ("slot", "slot_held", "blank"):
        drawn = glyph(name)
        for soft, down, strength in ((2.6, 1.6, 0.85), (1.0, 0.8, 0.60)):
            shade = drawn.filter(ImageFilter.MaxFilter(3)).filter(ImageFilter.GaussianBlur(soft)).transform(
                drawn.size, Image.AFFINE, (1, 0, 0, 0, 1, -down)).resize((CELL * 2, CELL * 2), Image.BICUBIC)
            rgb, a = over(rgb, a, (3, 5, 8), np.asarray(shade, float) / 255 * strength)
        mask = np.asarray(drawn.resize((CELL * 2, CELL * 2), Image.BICUBIC), float) / 255
        fall = np.clip((y + 28) / 56, 0, 1)[..., None]
        ink = np.array([255, 253, 247]) * (1 - fall) + np.array([203, 210, 216]) * fall
        if name == "attack":
            ink = np.array([255, 244, 220]) * (1 - fall) + np.array([255, 196, 106]) * fall
        rgb, a = over(rgb, a, ink, mask)
    big = np.dstack([rgb * a[..., None], a * 255]).reshape(CELL, 2, CELL, 2, 4).mean(axis=(1, 3))
    alpha = big[..., 3] / 255
    big[..., :3] /= np.maximum(alpha, 1e-5)[..., None]
    return Image.fromarray(np.clip(np.round(big), 0, 255).astype(np.uint8), "RGBA")


def main() -> int:
    rows = -(-len(NAMES) // COLUMNS)
    atlas = Image.new("RGBA", (CELL * COLUMNS, CELL * rows), (0, 0, 0, 0))
    for i, name in enumerate(NAMES):
        atlas.paste(cell(name), (i % COLUMNS * CELL, i // COLUMNS * CELL))
    atlas.save(OUT, quality=92, alpha_quality=100, method=6)
    print(f"{OUT.name}: {atlas.size[0]}x{atlas.size[1]}, {OUT.stat().st_size} bytes")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
