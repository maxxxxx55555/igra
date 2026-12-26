#!/usr/bin/env python3
"""Draws the touch HUD of Last Streetlight: one atlas of etched line glyphs (scripts/ui/pubg_touch_arc_layout.gd).

Every control is one picture of one texture: a thin ring, a breath of dark matte inside it so the line holds over a lit street, and a glyph cut
as a 2 px line. One atlas means the renderer sends the whole thumb arc in a single batch. White here; the button tints it, bone at rest and
sodium under the thumb.

    python tools/gen_hud_etch.py
"""
import math
from pathlib import Path

from PIL import Image, ImageChops, ImageDraw, ImageFilter

OUT = Path(__file__).resolve().parents[1] / "assets/textures/ui_craft/touch_aaa/hud_etch_atlas.webp"
CELL, SS = 128, 4
COLUMNS = 5
# The order is the index in PubgTouchArcLayout.CELLS.
NAMES = ["attack", "interact", "stealth", "sprint", "flash", "uv", "strobe", "inventory", "pause", "log",
         "melee", "dodge", "reload", "jump", "wheel", "workbench", "map"]
LINE = 2.6  # px of the 128 px cell


class Pen:
    """Strokes in the units of the cell, about its centre, drawn four times too large."""

    def __init__(self, dx: float = 0.0, dy: float = 0.0, scale: float = 1.0) -> None:
        self.im = Image.new("L", (CELL * SS, CELL * SS), 0)
        self.d = ImageDraw.Draw(self.im)
        self.dx, self.dy, self.k = dx, dy, scale

    def at(self, x: float, y: float) -> tuple[float, float]:
        return ((64 + self.dx + x * self.k) * SS, (64 + self.dy + y * self.k) * SS)

    def dot(self, x: float, y: float, r: float, v: int = 255) -> None:
        cx, cy = self.at(x, y)
        r *= SS
        self.d.ellipse((cx - r, cy - r, cx + r, cy + r), fill=v)

    def line(self, pts, w: float = LINE, closed: bool = False, v: int = 255) -> None:
        pts = list(pts) + ([pts[0]] if closed else [])
        px = [self.at(*p) for p in pts]
        self.d.line(px, fill=v, width=round(w * SS), joint="curve")
        for p in pts:
            self.dot(p[0], p[1], w * 0.5, v)

    def arc(self, x: float, y: float, rx: float, ry: float, a0: float, a1: float, w: float = LINE, v: int = 255) -> None:
        n = max(8, int(abs(a1 - a0) / 4))
        self.line([(x + rx * math.cos(math.radians(a0 + (a1 - a0) * i / n)), y + ry * math.sin(math.radians(a0 + (a1 - a0) * i / n)))
                   for i in range(n + 1)], w, v=v)

    def small(self) -> Image.Image:
        return self.im.resize((CELL, CELL), Image.LANCZOS)


def glyph(name: str) -> Image.Image:
    low = name in ("flash", "uv", "strobe")  # their cost is written under the glyph
    p = Pen(0, -13 if low else 0, 0.86 if low else 1.0)
    if name == "attack":
        p.arc(0, 0, 21, 21, 0, 360)
        for a in range(0, 360, 90):
            c, s = math.cos(math.radians(a)), math.sin(math.radians(a))
            p.line([(c * 12, s * 12), (c * 31, s * 31)])
        p.dot(0, 0, 2.6)
    elif name == "interact":
        p.line([(-15, 8), (-20, -2), (-16, -6), (-9, 3), (-9, -20), (-4, -22), (-1, -19), (0, -4), (1, -25), (6, -27), (9, -23), (8, -4), (12, -21),
                (16, -22), (18, -18), (16, -1), (20, -12), (24, -12), (25, -8), (18, 14), (13, 24), (-6, 24)], closed=True)
    elif name == "stealth":
        p.arc(0, 14, 34, 27, 208, 332)
        p.arc(0, -14, 34, 27, 28, 152)
        p.arc(0, 0, 9, 9, 0, 360)
        p.dot(0, 0, 3.0)
    elif name == "sprint":
        p.arc(9, -25, 5.6, 5.6, 0, 360)
        p.line([(4, -14), (-6, 6), (6, 14), (3, 29)], 3.4)
        p.line([(-6, 6), (-13, 19), (-25, 19)], 3.4)
        p.line([(-13, -5), (-7, -15), (4, -14), (11, -4), (21, -6)], 3.4)
        for y, a, b in ((-12, -33, -21), (-1, -36, -22), (10, -33, -24)):
            p.line([(a, y), (b, y)], v=150)
    elif name == "flash":
        p.line([(-34, -6), (-10, -6), (0, -13), (6, -13), (6, 13), (0, 13), (-10, 6), (-34, 6)], closed=True)
        p.line([(-10, -6), (-10, 6)], v=170)
        p.line([(-24, -1), (-18, -1)], 3.4)
        for a in (-24, 0, 24):
            c, s = math.cos(math.radians(a)), math.sin(math.radians(a))
            p.line([(4 + c * 13, s * 17), (4 + c * 29, s * 34)])
    elif name == "uv":
        p.arc(0, 0, 7, 7, 0, 360)
        for r in (17, 27):
            p.arc(0, 0, r, r, -48, 48)
            p.arc(0, 0, r, r, 132, 228)
    elif name == "strobe":
        for a in range(0, 360, 45):
            c, s = math.cos(math.radians(a)), math.sin(math.radians(a))
            far = 28 if a % 90 == 0 else 19
            p.line([(c * 9, s * 9), (c * far, s * far)])
        p.dot(0, 0, 2.6)
    elif name == "inventory":
        p.line([(-19, -8), (-15, -17), (15, -17), (19, -8), (21, 25), (17, 29), (-17, 29), (-21, 25)], closed=True)
        p.line([(-8, -17), (-7, -25), (7, -25), (8, -17)])
        p.line([(-19, -6), (-12, 2), (12, 2), (19, -6)])
        p.line([(-12, 13), (12, 13), (12, 24), (-12, 24)], closed=True, v=190)
        p.line([(0, 2), (0, 7)], 3.4)
    elif name == "pause":
        for x in (-9, 9):
            p.line([(x, -18), (x, 18)], 4.6)
    elif name == "log":
        p.line([(7, -24), (-18, -24), (-18, 24), (18, 24), (18, -13), (7, -24), (7, -13), (18, -13)])
        for y, b in ((-2, 9), (7, 9), (16, 3)):
            p.line([(-9, y), (b, y)], v=200)
    elif name == "melee":
        p.line([(-24, 24), (-13, 13)], 4.6)
        p.line([(-18, 6), (-6, 18)])
        p.line([(-13, 9), (20, -26), (26, -26), (26, -20), (-9, 13)])
    elif name == "dodge":
        for x in (-16, 2, 20):
            p.line([(x - 6, -15), (x + 7, 0), (x - 6, 15)], v=255 if x > 0 else 160)
    elif name == "reload":
        p.arc(0, 0, 21, 21, -40, 250)
        p.line([(15, -26), (17, -13), (4, -14)])
    elif name == "jump":
        for y in (-10, 6):
            p.line([(-19, y + 9), (0, y - 8), (19, y + 9)])
    elif name == "wheel":
        p.arc(0, 0, 24, 24, 0, 360)
        p.arc(0, 0, 9, 9, 0, 360)
        for a in range(45, 360, 90):
            c, s = math.cos(math.radians(a)), math.sin(math.radians(a))
            p.line([(c * 9, s * 9), (c * 24, s * 24)])
    elif name == "workbench":
        p.arc(0, 0, 14, 14, 0, 360)
        p.arc(0, 0, 5, 5, 0, 360)
        for a in range(0, 360, 60):
            c, s = math.cos(math.radians(a)), math.sin(math.radians(a))
            p.line([(c * 14, s * 14), (c * 24, s * 24)], 3.6)
    elif name == "map":
        p.line([(-24, -14), (-8, -20), (8, -14), (24, -20), (24, 14), (8, 20), (-8, 14), (-24, 20)], closed=True)
        p.line([(-8, -20), (-8, 14)], v=180)
        p.line([(8, -14), (8, 20)], v=180)
    return p.small()


def cell(name: str) -> Image.Image:
    line = glyph(name)
    ring = Pen()
    fill = Pen()
    bare = name in ("inventory", "pause", "log", "map")
    if not bare:
        strong = name in ("attack", "interact")
        ring.arc(0, 0, 57, 57, 0, 360, 1.9 if strong else 1.4, 205 if strong else 135)
        if strong:  # four index cuts: the big key is told from the others by touch and by eye
            for a in range(45, 360, 90):
                c, s = math.cos(math.radians(a)), math.sin(math.radians(a))
                ring.line([(c * 50, s * 50), (c * 56, s * 56)], 1.8, v=205)
        fill.dot(0, 0, 57, 92)
    matte = fill.small().filter(ImageFilter.GaussianBlur(2.0))
    ink = ImageChops.lighter(line, ring.small())
    # A soft dark edge round every line keeps it legible over a bright pool of sodium.
    halo = ink.filter(ImageFilter.MaxFilter(3)).filter(ImageFilter.GaussianBlur(2.2)).point(lambda v: int(v * 0.62))
    dark = ImageChops.lighter(matte, halo)
    alpha = Image.new("L", dark.size)
    white = Image.new("L", dark.size)
    a_px, w_px = alpha.load(), white.load()
    i_px, d_px = ink.load(), dark.load()
    for y in range(CELL):
        for x in range(CELL):
            i, d = i_px[x, y] / 255.0, d_px[x, y] / 255.0
            a = i + d * (1.0 - i)
            a_px[x, y] = round(a * 255)
            w_px[x, y] = round(255 * i / a) if a > 0 else 0
    return Image.merge("RGBA", (white, white, white, alpha))


def main() -> int:
    rows = -(-len(NAMES) // COLUMNS)
    atlas = Image.new("RGBA", (CELL * COLUMNS, CELL * rows), (0, 0, 0, 0))
    for i, name in enumerate(NAMES):
        atlas.paste(cell(name), (i % COLUMNS * CELL, i // COLUMNS * CELL))
    atlas.save(OUT, lossless=True, quality=100, method=6, exact=False)
    print(f"{OUT.name}: {atlas.size[0]}x{atlas.size[1]}, {OUT.stat().st_size} bytes")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
