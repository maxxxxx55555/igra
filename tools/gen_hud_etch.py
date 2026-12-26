#!/usr/bin/env python3
"""Draws the touch HUD of Last Streetlight: one atlas of sculpted keys (scripts/ui/pubg_touch_arc_layout.gd).

Every control is one picture of one texture, so the renderer sends the whole thumb arc in a single batch: a disc of matte dark glass that
lets the street through, a thin gunmetal bevel lit from the upper left and a solid silhouette in worn ash. Nothing is white, and amber
is kept for what is live: the torch while it burns and the slot in the hands. The last cells are the plates of the quick bar and what
can lie in it. The guns follow the side view of their models (scripts/art/weapon_meshes.gd), thickened for a slot 48 units wide.

    python tools/gen_hud_etch.py
"""
import math
from pathlib import Path

import numpy as np
from PIL import Image, ImageChops, ImageDraw, ImageFilter

OUT = Path(__file__).resolve().parents[1] / "assets/textures/ui_craft/touch_aaa/hud_etch_atlas.webp"
CELL, SS = 128, 4
COLUMNS = 5
ITEMS = ["pistol", "rifle", "shotgun", "flashlight", "battery", "battery_l2", "medkit", "molotov", "firework", "noise_bomb", "serum",
         "lockpick", "makeshift_lamp", "repair_kit"]
# The order is the index in PubgTouchArcLayout.CELLS.
NAMES = ["attack", "interact", "stealth", "sprint", "flash", "uv", "strobe", "inventory", "pause", "log",
         "melee", "dodge", "reload", "jump", "wheel", "workbench", "map", "slot", "slot_held", "flash_on", *ITEMS, "blank"]
COST_BELOW = ("flash", "flash_on", "uv", "strobe")  # their cost is written under the pictogram
STEEL = ((152, 154, 150), (40, 44, 48))
SODIUM = ((240, 190, 108), (132, 78, 26))
ASH = ((222, 215, 201), (150, 145, 134))  # the ink at the top and at the foot of a silhouette, #CFC8BA between them
LIVE = ((250, 208, 138), (214, 142, 62))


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


def spun(pts, degrees: float):
    c, s = math.cos(math.radians(degrees)), math.sin(math.radians(degrees))
    return [(x * c - y * s, x * s + y * c) for x, y in pts]


def soldier(p: Pen, head, chest, hip, pack: float) -> None:
    """The trunk of the two figures: a helmet with its rim, a neck, a vest and the pack on the back."""
    (hx, hy), (cx, cy), (px, py) = head, chest, hip
    lean = math.degrees(math.atan2(cx - px, py - cy))
    p.limb((px, py, 6.6), (cx, cy, 7.4))
    p.limb((cx + 1, cy - 3, 3.4), (hx - 1, hy + 4, 3.2))
    back = [(x + (cx + px) * 0.5, y + (cy + py) * 0.5) for x, y in spun([(-17.5, -11), (-9.5, -13), (-9.0, 5), (-16, 6)], lean)]
    p.over(lambda q: q.poly(back, soft=3.0), pack)
    p.over(lambda q: (q.dot(hx, hy, 6.9), q.poly([(hx - 7.4, hy + 0.4), (hx + 9.6, hy - 0.2), (hx + 9.2, hy + 2.2), (hx - 7.6, hy + 3.2)], soft=1.0)), 1.0)
    p.limb((hx + 2.2, hy + 4.6, 3.3), (hx + 2.6, hy + 5.6, 2.9))


def figure(p: Pen, name: str) -> None:
    if name == "stealth":  # down on one knee behind the sights
        p.limb((-7, 9, 6.0), (-6, 23, 4.4), (-19, 24.6, 3.3), (-23.5, 21.0, 2.4))
        p.over(lambda q: q.limb((-6, 8, 6.4), (12, 7.4, 5.0), (10.6, 22, 3.7), (12, 24.6, 3.0), (20, 25.6, 2.5)))
        soldier(p, (4.6, -21), (0.5, -7), (-6.5, 6), 1.5)
        p.over(lambda q: (q.poly([(1, -10.4), (12, -11.4), (12, -13), (24, -13.4), (24, -11.8), (34, -12.0), (34, -9.6), (24, -9.2), (15, -7.4), (1, -6.0)], soft=0.8),
                          q.poly([(12.6, -8), (17, -8.4), (19.4, -0.6), (15.4, 0.2)], soft=0.8)), 1.3)
        p.over(lambda q: q.limb((0.6, -6.6, 4.2), (8.4, 2.6, 3.4), (19.6, -7.0, 2.9)), 1.3)
    else:  # a dead run with the weight thrown forward
        p.limb((7, -11, 3.8), (18.6, -5.4, 3.3), (24.6, -14.6, 2.8))
        p.limb((-3, 4, 6.0), (-10.4, 15.6, 4.6), (-24.4, 12.4, 3.3), (-28.6, 17.6, 2.5))
        p.over(lambda q: q.limb((-2, 4, 6.3), (13.4, 7.4, 4.9), (9.2, 21.4, 3.5), (10.4, 24.4, 2.8), (17.6, 24.8, 2.4)))
        soldier(p, (13, -22.4), (5.4, -9), (-2.6, 3), 1.5)
        p.over(lambda q: q.limb((4.6, -9.6, 4.1), (-4.4, 0.6, 3.4), (5.6, 5.4, 2.9)), 1.3)
        for y, x0, x1 in ((-17.4, -31, -17), (-6.4, -35, -21), (4.2, -31, -19)):
            p.poly([(x0, y + 0.3), (x1, y - 1.3), (x1, y + 1.5)], 150, 0.5)


def bag(p: Pen) -> None:
    """A patrol pack seen from behind: lid, two straps, side pockets and a roll under it."""
    p.arc(5.6, 180, 360, 3.4, y=-22.5)
    p.poly([(-14.5, -20.5), (14.5, -20.5), (17.5, -15), (18, 12), (-18, 12), (-17.5, -15)], soft=3)
    for side in (-1, 1):
        p.over(lambda q, k=side: q.poly([(k * 18.4, -4), (k * 23.6, -2.4), (k * 23.6, 11), (k * 18.4, 12)], soft=2.4), 1.0)
    p.over(lambda q: q.box(-19.5, 16.0, 19.5, 25.0, soft=6.5), 1.1)
    p.cut([(-19, -6.4), (19, -6.4)], 2.2)
    for x in (-8.6, 8.6):
        p.cut([(x, -4.4), (x, 11.5)], 1.6)
        p.over(lambda q, k=x: q.box(k - 3.0, -9.6, k + 3.0, -2.6, soft=1.2), 0.9)
    for x in (-10.5, 10.5):
        p.cut([(x, 14.5), (x, 27)], 1.8)


def torch(p: Pen, lit_up: bool) -> None:
    """A patrol torch from the side: ribbed grip, collar, a flared head, and what it throws once it burns."""
    p.poly([(-33, -4.6), (-11.4, -4.6), (-11.4, 4.6), (-33, 4.6)], soft=1.8)
    for x in (-28.6, -25.0, -21.4, -17.8):
        p.cut([(x, -6), (x, 6)], 1.35)
    p.poly([(-9.2, -5.6), (-3.8, -6.0), (6.0, -11.4), (6.0, 11.4), (-3.8, 6.0), (-9.2, 5.6)], soft=1.6)
    p.poly([(9.2, -13.0), (13.4, -13.0), (13.4, 13.0), (9.2, 13.0)], soft=1.6)
    p.box(-7.0, -9.8, -1.4, -6.8, soft=1.0)
    for a in (-24, 0, 24):
        c, s = math.cos(math.radians(a)), math.sin(math.radians(a))
        x0, x1 = (18.6, 33.0) if lit_up else (19.4, 24.4)
        p.line([(x0, s * 21), (x0 + (x1 - x0) * c, s * (21 + (x1 - x0) * 1.15))], 3.6, 255 if lit_up else 120)


def cartridge(p: Pen, x: float, y: float, k: float, turn: float) -> None:
    def put(pts, soft=0.7):
        p.poly([(x + u * k, y + v * k) for u, v in spun(pts, turn)], soft=soft)
    put([(-5.2, -4.6), (-5.0, -9.6), (-3.6, -17.4), (-1.5, -23.2), (0, -25.2), (1.5, -23.2), (3.6, -17.4), (5.0, -9.6), (5.2, -4.6)])
    put([(-5.4, -1.8), (5.4, -1.8), (7.4, 3.2), (7.4, 20.0), (-7.4, 20.0), (-7.4, 3.2)])
    put([(-7.4, 23.0), (7.4, 23.0), (7.4, 26.0), (-7.4, 26.0)])


def gun(p: Pen, name: str) -> None:
    """Muzzle to the upper left, as the player holds it."""
    p.turn = 0.0 if name == "pistol" else 24.0
    if name == "pistol":
        p.poly([(-29, -17), (22, -17), (24, -15), (24, -5.6), (-29, -5.6), (-30, -7), (-30, -15.6)], soft=1.6)
        p.box(-26.5, -20.6, -22.5, -17, soft=0.8)
        p.box(17, -20.6, 21.6, -17, soft=0.8)
        for x in (10.5, 13.8, 17.1):
            p.cut([(x + 1.4, -14.6), (x, -8.0)], 1.3)
        p.poly([(-16, -2.8), (27, -2.8), (27.6, 1.2), (24.6, 4.6), (-12, 4.6), (-16, 1.4)], soft=1.2)
        p.poly([(10.6, 4), (22.6, 4), (30.0, 25.0), (17.0, 25.0)], soft=1.6)
        p.line([(-6.6, 5), (-4.0, 13.4), (11, 13.4)], 2.4)
        p.line([(3.4, 5), (4.8, 10)], 2.2)
        for y in (11.0, 15.0, 19.0):
            p.cut([(15.4 + (y - 4) * 0.33, y), (23 + (y - 4) * 0.33, y)], 1.1)
    elif name == "rifle":
        p.poly([(-41, -4.6), (-14, -4.6), (-14, -1.4), (-41, -1.4)], soft=0.8)  # barrel
        p.box(-43.4, -5.6, -38.4, -0.4, soft=1.0)
        p.poly([(-35.6, -5), (-34.2, -10.4), (-32.6, -10.4), (-32.4, -5)], soft=0.6)
        p.poly([(-26, -8.6), (-9, -8.6), (-9, -6.2), (-26, -6.2)], soft=0.8)  # gas tube
        p.poly([(-25, 0.4), (-8, 0.4), (-8, 6.0), (-13, 7.0), (-25, 4.6)], soft=1.4)  # handguard
        p.poly([(-6, -8.0), (20.4, -8.0), (22.6, -5.0), (22.6, 4.2), (-6, 4.2)], soft=1.4)  # receiver
        p.box(-5.4, -11.4, 0.6, -8.0, soft=0.8)
        p.cut([(-4.4, -2.2), (21.4, -2.2)], 1.3)
        p.poly([(1.6, 6.4), (8.8, 6.4), (5.6, 14.0), (-1.6, 21.6), (-7.0, 17.6), (-1.0, 12.0)], soft=1.4)  # magazine
        p.poly([(15.6, 5.6), (21.0, 5.6), (24.6, 15.4), (19.0, 15.4)], soft=1.4)  # grip
        p.line([(10.6, 5), (11.6, 9.6), (16.4, 9.6)], 1.5)
        p.poly([(25.0, -4.6), (43.0, -2.4), (43.0, 9.8), (38.6, 9.4), (25.0, 3.2)], soft=1.6)  # stock
    else:
        p.poly([(-43, -6.6), (-4, -6.6), (-4, -2.0), (-43, -2.0)], soft=1.0)  # barrel
        p.box(-42.6, -9.0, -40.4, -6, soft=0.6)
        p.poly([(-35, 0.8), (-4, 0.8), (-4, 4.4), (-35, 4.4)], soft=0.9)  # tube
        p.box(-33.4, -3, -31.0, 2, soft=0.5)
        p.over(lambda q: q.box(-27.6, -0.6, -9.4, 7.8, soft=2.4), 1.0)  # fore-end
        for x in (-23.4, -20.2, -17.0, -13.8):
            p.cut([(x, 0.8), (x, 6.6)], 1.2)
        p.poly([(-2, -7.6), (17.6, -6.8), (22.4, -3.4), (22.4, 5.2), (-2, 5.2)], soft=1.4)  # receiver
        p.cut([(3.0, -1.6), (13.0, -1.6)], 2.0)
        p.line([(9.6, 6), (11.0, 10.6), (18.0, 10.6), (19.4, 6)], 1.6)
        p.poly([(24.6, -2.2), (29.0, 0.4), (43.4, 0.6), (43.4, 13.2), (39.0, 13.4), (24.0, 6.4)], soft=1.6)  # stock


def item(p: Pen, name: str) -> None:
    if name in ("pistol", "rifle", "shotgun"):
        gun(p, name)
    elif name == "flashlight":
        p.turn = -38.0
        p.k *= 1.05
        torch(p, False)
    elif name == "battery":  # a cell with its charge
        p.turn = 14.0
        p.box(-5.6, -29, 5.6, -24.6, soft=1.2)
        p.poly([(-13, -22.6), (13, -22.6), (13, 27), (-13, 27)], soft=4)
        p.cut([(-16, -13.4), (16, -13.4)], 2.0)
        p.poly([(3.6, -8.6), (-7.6, 7.2), (-0.8, 7.2), (-3.6, 21.4), (7.8, 4.0), (1.0, 4.0)], 0)
    elif name == "battery_l2":  # the accumulator with two poles
        p.box(-22, -13, 22, 24, soft=4)
        for x in (-12, 12):
            p.box(x - 4.6, -21, x + 4.6, -15.4, soft=1.4)
        p.cut([(-25, -6), (25, -6)], 2.2)
        p.line([(-16.4, 8.6), (-7.6, 8.6)], 3.0, 0)
        p.line([(7.6, 8.6), (16.4, 8.6)], 3.0, 0)
        p.line([(12, 4.2), (12, 13.0)], 3.0, 0)
    elif name == "medkit":
        p.line([(-8.4, -16), (-7.0, -23.4), (7.0, -23.4), (8.4, -16)], 3.8)
        p.box(-27, -15.6, 27, 22, soft=5)
        for x in (-18.6, 18.6):
            p.cut([(x, -18), (x, 24)], 1.8)
        p.box(-3.5, -7.4, 3.5, 14.0, 0, 0.8)
        p.box(-10.7, -0.2, 10.7, 6.8, 0, 0.8)
    elif name == "molotov":  # the bottle, the rag and its flame
        p.turn = 16.0
        p.poly([(-4.4, -10), (4.4, -10), (5.0, -4), (12, 4), (12, 27), (-12, 27), (-12, 4), (-5.0, -4)], soft=3)
        p.box(-5.6, -15.4, 5.6, -12.2, soft=1.0)
        p.box(-7.6, 9.4, 7.6, 20.4, 0, 1.0)
        p.box(-4.8, 12.6, 4.8, 17.2, soft=0.8)
        p.poly([(-3.4, -17.6), (-7.6, -24.0), (-4.6, -30.6), (-3.2, -27.4), (1.0, -35.6), (6.6, -26.4), (7.0, -21.8), (3.6, -17.6)], soft=1.0)
    elif name == "firework":
        p.turn = 34.0
        p.poly([(0, -34), (9.4, -20), (-9.4, -20)], soft=1.4)
        p.box(-8, -17.4, 8, 12, soft=1.6)
        for y in (-10.4, -3.0, 4.4):
            p.cut([(-10, y + 3.4), (10, y - 3.4)], 2.0)
        p.line([(3.4, 14.6), (3.4, 34)], 2.8)
        p.line([(-4.4, 14.4), (-7.4, 19.4), (-4.4, 23.6)], 2.0)
    elif name == "noise_bomb":  # a canister with its lever and ring
        p.turn = 12.0
        p.box(-11.4, -12.4, 11.4, 27, soft=3.4)
        p.box(-6.4, -20, 6.4, -14.6, soft=1.2)
        p.line([(5, -21.6), (14.4, -19), (17.4, -7), (16.6, 6)], 3.0)
        p.arc(5.4, 0, 360, 2.4, x=-13.0, y=-21.4)
        for y in (-5.2, 2.4, 17.4):
            for x in (-5.6, 0.0, 5.6):
                p.dot(x, y, 1.75, 0)
        p.cut([(-14, 10.0), (14, 10.0)], 3.4)
    elif name == "serum":  # the ampoule in its syringe
        p.turn = 42.0
        p.box(-7.4, -14, 7.4, 14, soft=2.4)
        p.box(-11, 15.8, 11, 19.0, soft=1.2)
        p.line([(0, 19), (0, 27)], 3.4)
        p.box(-6.6, 27, 6.6, 30.4, soft=1.2)
        p.poly([(-3.4, -16.6), (3.4, -16.6), (1.6, -21.4), (-1.6, -21.4)], soft=0.8)
        p.line([(0, -21), (0, -35)], 1.8)
        for y in (-8, -3, 2):
            p.cut([(0.8, y), (9, y)], 1.5)
        p.cut([(-9, 7), (9, 7)], 1.8)
    elif name == "lockpick":
        p.turn = 45.0
        for x, tip in ((-6.6, 1), (6.6, -1)):
            p.box(x - 3.9, 2, x + 3.9, 31, soft=2.4)
            p.line([(x, 2), (x, -24.6)], 2.8)
            p.line([(x, -24.6), (x + tip * 1.4, -30.4), (x + tip * 6.0, -31.6)], 2.8)
            p.dot(x, 25.4, 1.7, 0)
    elif name == "makeshift_lamp":
        p.arc(9.6, 200, 340, 2.8, y=-19)
        p.poly([(-9, -20.4), (9, -20.4), (13, -13.6), (-13, -13.6)], soft=1.4)
        p.poly([(-13, -10.8), (13, -10.8), (15, 13), (-15, 13)], soft=1.2)
        p.poly([(-8.0, -6.4), (8.0, -6.4), (9.4, 8.6), (-9.4, 8.6)], 0, 1.0)
        p.poly([(0, -5.6), (4.8, 1.8), (3.0, 6.8), (-3.0, 6.8), (-4.8, 1.8)], soft=0.8)
        p.box(-17, 15.8, 17, 25, soft=2.4)
    elif name == "repair_kit":  # a wrench across a driver
        p.turn = 45.0
        p.box(-3.6, -14, 3.6, 24, soft=2.0)
        p.dot(0, -20, 10.2)
        p.poly([(-4.0, -34), (4.0, -34), (4.0, -20.4), (-4.0, -20.4)], 0)
        p.dot(0, 24, 7.0)
        p.dot(0, 24, 3.0, 0)
        p.turn = -45.0
        p.over(lambda q: (q.box(-4.6, 6, 4.6, 31, soft=3.0), q.line([(0, 5), (0, -24)], 3.2), q.poly([(-3.4, -24), (3.4, -24), (2.4, -32), (-2.4, -32)], soft=0.8)), 1.4)
        for x in (-1.7, 1.7):
            p.cut([(x, 11), (x, 27)], 1.1)


def glyph(name: str) -> Image.Image:
    p = Pen(0, -12, 1.0) if name in COST_BELOW else Pen(0, 1, 1.12) if name in ("stealth", "sprint") else Pen()
    if name == "attack":  # one round between the marks of a sight
        cartridge(p, 0.0, 0.0, 1.16, 38)
        for a in (45, 135, 225, 315):
            if a in (135, 315):
                p.arc(37.0, a - 26, a + 26, 3.4)
        for a in (45, 225):
            c, s = math.cos(math.radians(a)), math.sin(math.radians(a))
            p.line([(c * 27.0, s * 27.0), (c * 37.0, s * 37.0)], 3.4)
    elif name == "interact":  # an open hand
        for x, top, w in ((-11.6, -17, 6.6), (-3.4, -25, 6.8), (4.9, -23, 6.8), (12.8, -15.4, 6.2)):
            p.line([(x, top), (x * 0.94, 6)], w)
        p.poly([(-13.6, 1), (15.0, 1), (15.0, 12), (9.6, 23.4), (-6.4, 23.4), (-12.6, 14.6)], soft=3)
        p.limb((-22.6, -1.6, 3.2), (-17.6, 6.4, 3.8), (-8, 16, 5.4))
        p.box(-7.0, 26.8, 10.4, 30.4, soft=1.6)
        for x in (-7.5, 0.8, 8.9):
            p.cut([(x, -9), (x, 2.4)], 1.5)
    elif name in ("stealth", "sprint"):
        figure(p, name)
    elif name in ("flash", "flash_on"):
        torch(p, name == "flash_on")
    elif name == "uv":  # a tube between its caps, and what it throws
        p.box(-23, -6.6, 23, 6.6, soft=2)
        p.line([(-15, 0), (15, 0)], 3.6, 0)
        for x in (-29, 29):
            p.box(x - 3.4, -8.4, x + 3.4, 8.4, soft=1.6)
        for x in (-15, 0, 15):
            for side in (-1, 1):
                p.line([(x, side * 13.4), (x * 1.16, side * 22.4)], 3.4)
    elif name == "strobe":
        star = [(math.cos(math.radians(a)) * r, math.sin(math.radians(a)) * r)
                for a, r in ((22.5 * i, 33 if i % 4 == 0 else 21 if i % 2 == 0 else 9.4) for i in range(16))]
        p.poly(star, soft=1.0)
        p.dot(0, 0, 4.6, 0)
    elif name == "inventory":
        p.k = 1.02
        bag(p)
    elif name == "pause":
        for x in (-7.6, 7.6):
            p.box(x - 3.2, -13.4, x + 3.2, 13.4, soft=1.6)
    elif name == "log":  # a case folder with its tab, a sheet looking out and the band
        p.k = 0.86
        p.poly([(-9, -23), (16, -23), (16, -8), (-9, -8)], 150, 1.0)
        p.over(lambda q: q.poly([(-23, -16), (-8, -16), (-4.6, -11), (23, -11), (23, 18), (-23, 18)], soft=2.6), 1.2)
        p.cut([(-26, -5.4), (26, -5.4)], 1.7)
        p.line([(-15, 3.4), (3, 3.4)], 2.6, 0)
        p.line([(-15, 10.4), (-4, 10.4)], 2.6, 0)
        p.dot(14.4, 8.6, 4.4, 0)
        p.dot(14.4, 8.6, 2.0)
    elif name == "melee":
        p.poly([(-4, 3), (15, -20), (26, -29), (24, -17), (4.6, 11.6)], soft=1.0)
        p.cut([(1.4, 3.6), (20, -19.4)], 1.4)
        p.line([(-13.4, -0.4), (3.4, 16.4)], 4.6)
        p.limb((-9.4, 9.0, 4.0), (-21.6, 22.6, 4.6))
        for k in (0.3, 0.6):
            x, y = -9.4 - 12.2 * k, 9.0 + 13.6 * k
            p.cut([(x - 4.4, y - 4.0), (x + 4.4, y + 4.0)], 1.3)
    elif name == "dodge":
        for x, v in ((-17, 120), (0, 185), (17, 255)):
            p.poly([(x - 9, -16), (x - 2.4, -16), (x + 9, 0), (x - 2.4, 16), (x - 9, 16), (x + 2.2, 0)], v, 0.8)
    elif name == "reload":  # a magazine inside the turn of an arrow
        p.arc(27, -48, 214, 4.6)
        p.poly([(11, -30.4), (26.4, -26.6), (17.6, -13.4)], soft=1.4)
        p.poly([(-7.4, -15), (6.4, -15), (9.0, 13), (-4.8, 15.4)], soft=1.8)
        for y in (-8, -1, 6):
            p.cut([(-4.6, y), (5.6, y - 1.0)], 1.6)
    elif name == "jump":
        for y, v in ((-10, 255), (8, 165)):
            p.poly([(0, y - 12), (22, y + 6), (22, y + 13), (0, y - 4.4), (-22, y + 13), (-22, y + 6)], v, 0.8)
    elif name == "wheel":
        p.dot(0, 0, 27)
        for a in range(45, 360, 90):
            c, s = math.cos(math.radians(a)), math.sin(math.radians(a))
            p.line([(c * 10, s * 10), (c * 29, s * 29)], 3.4, 0)
        p.dot(0, 0, 11.5, 0)
        p.dot(0, 0, 7.0)
    elif name == "workbench":
        item(p, "repair_kit")
    elif name == "map":
        for x, dy in ((-24, 0), (-7.4, -6), (9.2, 0)):
            p.poly([(x, -14 + dy), (x + 14.6, -20 - dy), (x + 14.6, 14 - dy), (x, 20 + dy)], soft=1.6)
    elif name in ITEMS:
        p = Pen(0, -8, 1.0)
        item(p, name)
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
    hot = name == "slot_held"
    calm = name in ("pause", "log")  # the two at the radar: a lighter, smaller disc
    round_r = 38.0 if calm else 57.0
    rgb, a = np.zeros((CELL * 2, CELL * 2, 3)), np.zeros((CELL * 2, CELL * 2))
    if plate:  # the quick bar: 48 x 56 units, or the square of the bag
        half = np.array([39.0, 39.0]) if name == "inventory" else np.array([46.0, 54.0])
        corner = 7.0
        qx, qy = np.abs(x) - half[0] + corner, np.abs(y) - half[1] + corner
        edge = np.hypot(np.maximum(qx, 0), np.maximum(qy, 0)) + np.minimum(np.maximum(qx, qy), 0) - corner
        ux, uy = x / half[0], y / half[1]
    else:
        edge = np.hypot(x, y) - round_r
        ux, uy = x / round_r, y / round_r
    if name not in ("map", "blank", *ITEMS):
        depth = np.clip((1 - ux ** 2) * (1 - uy ** 2), 0.0, 1.0) if plate else np.clip(-edge / round_r, 0.0, 1.0)
        inside = np.clip(0.5 - edge, 0.0, 1.0)
        rgb, a = over(rgb, a, (3, 4, 6), 0.40 * np.exp(-(np.maximum(np.hypot(x, y - 2) - round_r if not plate else edge, 0) / (1.3 if plate or calm else 3.2)) ** 2))
        body = np.array([12, 14, 16]) + depth[..., None] * np.array([15, 17, 19]) - np.clip(uy, -1, 1)[..., None] * np.array([6, 7, 8])
        a = np.where(inside > 0, a * (1 - inside), a)
        rgb, a = over(rgb, a, body, inside * ((0.62 if calm else 0.82) - 0.14 * depth))
        if hot:  # the lamp behind the glass
            rgb, a = over(rgb, a, (206, 126, 44), inside * 0.34 * (1 - depth) ** 4.0)
        rim = 2.4 if hot else 1.7
        groove = np.exp(-((edge + rim + 2.4) / 1.5) ** 2)
        rgb, a = over(rgb, a, (2, 3, 5), inside * groove * 0.66)
        band = np.clip(1.1 - np.abs(edge + rim * 0.5 + 0.6) / (rim * 0.5) * 0.62, 0.0, 1.0) * inside
        rgb, a = over(rgb, a, lit(SODIUM if hot else STEEL, ux, uy), band * (1.0 if hot else 0.70 if calm else 0.86))
        sheen = np.clip(-uy, 0, 1) ** 2 * np.exp(-((edge + rim + 7) / 5.0) ** 2)
        rgb, a = over(rgb, a, (206, 208, 204), inside * sheen * 0.11)
    if name not in ("slot", "slot_held", "blank"):
        drawn = glyph(name)
        for soft, down, strength in ((2.6, 1.6, 0.80), (1.0, 0.8, 0.60)):
            shade = drawn.filter(ImageFilter.MaxFilter(3)).filter(ImageFilter.GaussianBlur(soft)).transform(
                drawn.size, Image.AFFINE, (1, 0, 0, 0, 1, -down)).resize((CELL * 2, CELL * 2), Image.BICUBIC)
            rgb, a = over(rgb, a, (3, 4, 6), np.asarray(shade, float) / 255 * strength)
        mask = np.asarray(drawn.resize((CELL * 2, CELL * 2), Image.BICUBIC), float) / 255
        fall = np.clip((y + 30) / 60, 0, 1)[..., None]
        top, foot = LIVE if name == "flash_on" else ASH
        ink = np.array(top, float) * (1 - fall) + np.array(foot, float) * fall
        # The silhouette is stamped steel: its upper edge catches the lamp, its lower one lies in shadow.
        relief = np.asarray(Image.fromarray((mask * 255).astype(np.uint8)).filter(ImageFilter.GaussianBlur(1.5)), float) / 255
        slope = (np.roll(relief, -1, 0) - np.roll(relief, 1, 0)) * 0.84 + (np.roll(relief, -1, 1) - np.roll(relief, 1, 1)) * 0.54
        ink = np.clip(ink * (1 + np.clip(slope * 0.62, -0.34, 0.12))[..., None], 0, 232)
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
