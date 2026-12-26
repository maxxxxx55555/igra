#!/usr/bin/env python3
"""Draws the touch HUD of Last Streetlight: one atlas of keys and marks (scripts/ui/pubg_touch_arc_layout.gd).

Every control is one picture of one texture, so the renderer sends the whole thumb arc in a single batch. A key is a flat disc of smoked
glass that lets the street through and one hairline of pale metal; what is on it is one family of marks: closed shapes, one weight of
line, round joints, no bevel. All of it is drawn four times too large and brought down once. Amber is kept for what is live: the torch
while it burns and the slot in the hands. The last cells are the plates of the quick bar and what can lie in it, a step quieter than the
keys. The guns follow the side view of their models (scripts/art/weapon_meshes.gd), thickened for a slot 48 units wide.

    python tools/gen_hud_etch.py
"""
import math
from concurrent.futures import ProcessPoolExecutor
from pathlib import Path

import numpy as np
from PIL import Image, ImageChops, ImageDraw, ImageFilter

OUT = Path(__file__).resolve().parents[1] / "assets/textures/ui_craft/touch_aaa/hud_etch_atlas.webp"
CELL, SS = 128, 4
COLUMNS = 5
ITEMS = ["pistol", "rifle", "shotgun", "flashlight", "battery", "battery_l2", "medkit", "molotov", "firework", "noise_bomb", "serum",
         "lockpick", "makeshift_lamp", "repair_kit", "rag_cloth", "scrap"]
# The order is the index in PubgTouchArcLayout.CELLS.
NAMES = ["attack", "interact", "stealth", "sprint", "flash", "uv", "strobe", "inventory", "pause", "log",
         "melee", "dodge", "reload", "jump", "wheel", "workbench", "map", "slot", "slot_held", "flash_on", *ITEMS, "blank"]
COST_BELOW = ("flash", "flash_on", "uv", "strobe")  # their wait or cost is written under the mark
LINE = 5.0  # the one weight of line on the round keys
SLATE = (17, 20, 24)
METAL = (207, 200, 186)  # #CFC8BA
AMBER = (236, 174, 92)
INK = ((236, 231, 220), (208, 202, 190))  # the mark of a key at its top and at its foot
QUIET = ((186, 180, 168), (150, 145, 134))  # the same in the quick bar
LIVE = ((255, 216, 150), (232, 166, 84))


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


def spun(pts, degrees: float):
    c, s = math.cos(math.radians(degrees)), math.sin(math.radians(degrees))
    return [(x * c - y * s, x * s + y * c) for x, y in pts]


def runner(p: Pen) -> None:
    """A dead run, the weight thrown forward: a head, a trunk and four limbs of one weight."""
    p.limb((3, -12, 2.7), (-9.6, -12.4, 2.6), (-14.6, -2.6, 2.3))
    p.limb((-1.6, 5, 3.6), (-8.6, 15.4, 3.2), (-23.6, 16.2, 2.6))
    p.limb((5.0, -11.0, 5.6), (-1.0, 4.4, 4.5))
    p.limb((-0.6, 5, 3.8), (12.4, 8.8, 3.3), (8.8, 25.4, 2.6))
    p.limb((5.6, -12, 2.8), (14.0, -2.4, 2.6), (24.4, -7.0, 2.3))
    p.dot(12.6, -24.4, 6.2)


def croucher(p: Pen) -> None:
    """Low on bent legs, the back rounded, a hand out in front."""
    p.limb((-12.6, 7, 4.0), (0.6, 8.4, 3.6), (-7.4, 23.4, 2.8), (-15.4, 24.4, 2.5))
    p.limb((-1.6, -8.6, 4.8), (-9.4, -4.0, 5.6), (-13.4, 6.4, 4.8))
    p.limb((-12.0, 7.6, 4.0), (10.6, 5.6, 3.5), (9.0, 23.2, 2.8), (17.4, 24.4, 2.5))
    p.limb((-0.6, -8.4, 2.8), (8.4, -1.4, 2.5), (19.6, -5.0, 2.3))
    p.dot(8.4, -18.0, 6.2)


def bag(p: Pen) -> None:
    """A day pack from the front: the loop, the lid and one pocket."""
    p.arc(7.0, 180, 360, 3.6, y=-20.0)
    p.poly([(-12, -18), (12, -18), (18.0, -9), (18.0, 22), (-18.0, 22), (-18.0, -9)], soft=5)
    p.cut([(-21, -3.0), (-5.4, -3.0)], 2.4)
    p.cut([(5.4, -3.0), (21, -3.0)], 2.4)
    p.box(-3.2, -6.4, 3.2, 2.0, 0, 1.4)
    p.box(-10.4, 8.0, 10.4, 17.4, 0, 2.4)
    p.box(-8.0, 10.4, 8.0, 15.0, soft=1.4)


def torch(p: Pen, lit_up: bool) -> None:
    """A torch from the side: the grip, the head, and what it throws once it burns."""
    x = -7.0 if lit_up else 0.0
    p.poly([(x - 25, -4.4), (x + 0.4, -4.4), (x + 0.4, 4.4), (x - 25, 4.4)], soft=3.0)
    p.poly([(x + 3.8, -5.4), (x + 14.6, -11.0), (x + 14.6, 11.0), (x + 3.8, 5.4)], soft=3.0)
    p.box(x + 18.4, -12.6, x + 22.6, 12.6, soft=2.4)
    p.box(x - 15.6, -1.5, x - 8.6, 1.5, 0, 1.4)
    if lit_up:
        for y0, y1 in ((-7.4, -13.4), (0.0, 0.0), (7.4, 13.4)):
            p.line([(x + 28.4, y0), (x + 38.4, y1)], 3.8)


def cartridge(p: Pen, x: float, y: float, k: float, turn: float) -> None:
    """A slim rifle round: the point, the case, the rim."""
    def put(pts, soft=0.8):
        p.poly([(x + u * k, y + v * k) for u, v in spun(pts, turn)], soft=soft)
    put([(-3.9, -10.4), (-3.5, -16.4), (-2.2, -22.6), (0, -27.6), (2.2, -22.6), (3.5, -16.4), (3.9, -10.4)])
    put([(-4.0, -7.4), (4.0, -7.4), (5.6, -2.6), (5.6, 19.4), (-5.6, 19.4), (-5.6, -2.6)])
    put([(-5.6, 22.8), (5.6, 22.8), (5.6, 25.4), (-5.6, 25.4)])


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


    elif name == "rag_cloth":  # a folded cloth with a corner turned back
        p.turn = -8.0
        p.poly([(-22, -16), (8, -16), (22, -4), (22, 20), (-22, 20)], soft=4)
        p.cut([(6.4, -20), (6.4, -2.6)], 2.0)
        p.cut([(5.4, -2.6), (25, -2.6)], 2.0)
        p.cut([(-25, 9.6), (25, 9.6)], 2.0)
        for x in (-14.6, -7.6):
            p.cut([(x, -8.6), (x, 3.4)], 1.7)
    elif name == "scrap":  # a gear with a bite out of it, and a nut
        for a in range(0, 360, 45):
            c, s = math.cos(math.radians(a + 10)), math.sin(math.radians(a + 10))
            p.line([(-5 + c * 13, -4 + s * 13), (-5 + c * 20.4, -4 + s * 20.4)], 6.4)
        p.dot(-5, -4, 16.4)
        p.dot(-5, -4, 6.6, 0)
        p.over(lambda q: q.poly([(15 + 11 * math.cos(math.radians(a)), 16 + 11 * math.sin(math.radians(a))) for a in range(0, 360, 60)], soft=1.6), 2.0)
        p.dot(15, 16, 4.6, 0)


def glyph(name: str) -> Image.Image:
    p = Pen(0, -5, 1.0) if name in COST_BELOW else Pen(0, -1, 1.16) if name in ("stealth", "sprint") else Pen()
    if name == "attack":  # one slim round, up and to the left as the gun points
        cartridge(p, 0.0, 0.0, 1.22, -45)
    elif name == "interact":  # an open hand
        for x, top in ((-11.4, -17.6), (-3.6, -25.0), (4.2, -23.0), (12.0, -15.4)):
            p.line([(x, top), (x, 6)], 6.2)
        p.poly([(-14.5, 2), (15.1, 2), (15.1, 11), (9.4, 24.0), (-5.6, 24.0), (-12.4, 15.0)], soft=0.8)
        p.limb((-23.0, 0.4, 2.9), (-18.4, 6.6, 3.3), (-8.4, 16.4, 4.8))
        p.poly([(9.4, 24.0), (15.1, 11), (15.1, 2), (8, 2), (4, 24)], soft=3)
    elif name == "stealth":
        croucher(p)
    elif name == "sprint":
        runner(p)
    elif name in ("flash", "flash_on"):
        torch(p, name == "flash_on")
    elif name == "uv":  # a tube between its caps, and what it throws
        p.box(-18, -5.4, 18, 5.4, soft=3)
        for x in (-23, 23):
            p.box(x - 2.4, -7.6, x + 2.4, 7.6, soft=1.8)
        for x in (-13, 0, 13):
            for side in (-1, 1):
                p.line([(x, side * 12.4), (x * 1.14, side * 19.0)], 3.6)
    elif name == "strobe":
        star = [(math.cos(math.radians(a)) * r, math.sin(math.radians(a)) * r)
                for a, r in ((22.5 * i, 27 if i % 4 == 0 else 17 if i % 2 == 0 else 8.0) for i in range(16))]
        p.poly(star, soft=1.4)
    elif name == "inventory":
        bag(p)
    elif name == "pause":
        for x in (-7.4, 7.4):
            p.box(x - 2.8, -12.6, x + 2.8, 12.6, soft=2.0)
    elif name == "log":  # a page with its lines
        p.poly([(-13, -17), (6, -17), (14, -9), (14, 17), (-13, 17)], soft=3)
        p.poly([(5.4, -20), (17, -20), (17, -8.0), (5.4, -8.0)], 0)
        p.poly([(8.4, -15.0), (13.0, -10.6), (8.4, -10.6)], soft=1.6)
        for y, x in ((-3.4, 8.0), (3.4, 8.0), (10.2, 1.4)):
            p.line([(-6.6, y), (x, y)], 2.2, 0)
    elif name == "melee":
        p.poly([(-4, 3), (15, -20), (26, -29), (24, -17), (4.6, 11.6)], soft=1.4)
        p.line([(-12.4, 0.4), (2.6, 15.4)], LINE)
        p.limb((-9.4, 9.0, 3.6), (-21.6, 22.6, 3.9))
    elif name == "dodge":
        for x, v in ((-13, 150), (6, 255)):
            p.line([(x - 6, -15), (x + 7, 0), (x - 6, 15)], 5.6, v)
    elif name == "reload":  # a round inside the turn of an arrow
        p.arc(25.4, -52, 208, LINE)
        p.poly([(10.4, -29.6), (25.6, -23.4), (13.0, -12.6)], soft=1.6)
        cartridge(p, 0.0, 1.0, 0.60, 0)
    elif name == "jump":
        for y, v in ((-9, 255), (8, 150)):
            p.line([(-15, y + 7), (0, y - 7), (15, y + 7)], 5.6, v)
    elif name == "wheel":
        p.dot(0, 0, 25)
        for a in range(45, 360, 90):
            c, s = math.cos(math.radians(a)), math.sin(math.radians(a))
            p.line([(c * 10, s * 10), (c * 27, s * 27)], 3.2, 0)
        p.dot(0, 0, 11, 0)
    elif name == "workbench":
        item(p, "repair_kit")
    elif name == "map":
        for x, dy in ((-24, 0), (-7.4, -6), (9.2, 0)):
            p.poly([(x, -14 + dy), (x + 14.6, -20 - dy), (x + 14.6, 14 - dy), (x, 20 + dy)], soft=1.6)
    elif name in ITEMS:
        p = Pen(0, -8, 1.0)
        item(p, name)
    return p.im


def over(rgb: np.ndarray, a: np.ndarray, ink, alpha: np.ndarray) -> tuple[np.ndarray, np.ndarray]:
    alpha = np.clip(alpha, 0.0, 1.0)
    total = alpha + a * (1 - alpha)
    mixed = (np.asarray(ink, float) * alpha[..., None] + rgb * (a * (1 - alpha))[..., None]) / np.maximum(total, 1e-5)[..., None]
    return mixed, total


def cell(name: str) -> Image.Image:
    side = CELL * SS
    axis = (np.arange(side) + 0.5) / SS - CELL / 2
    x, y = np.meshgrid(axis, axis)
    bar = name in ("slot", "slot_held", "inventory")
    hot = name in ("slot_held", "flash_on")
    round_r = 38.0 if name in ("pause", "log") else 57.0  # the two at the radar are smaller
    rgb, a = np.zeros((side, side, 3)), np.zeros((side, side))
    if bar:  # 48 x 56 units, or the square of the bag
        half = np.array([39.0, 39.0]) if name == "inventory" else np.array([46.0, 54.0])
        corner = 9.0
        qx, qy = np.abs(x) - half[0] + corner, np.abs(y) - half[1] + corner
        edge = np.hypot(np.maximum(qx, 0), np.maximum(qy, 0)) + np.minimum(np.maximum(qx, qy), 0) - corner
        height = y / half[1]
    else:
        edge = np.hypot(x, y) - round_r
        height = y / round_r
    if name not in ("map", "blank", *ITEMS):
        inside = np.clip(0.5 - edge * SS, 0.0, 1.0)
        rgb, a = over(rgb, a, SLATE, inside * (0.38 + 0.04 * np.clip(height, -1, 1)))
        if hot:  # the lamp behind the glass
            rgb, a = over(rgb, a, AMBER, inside * (0.16 if name == "slot_held" else 0.20 * np.clip(1.0 + edge / round_r, 0, 1) ** 1.6))
        wide = 2.2 if name == "slot_held" else 1.5  # one pixel of the screen on a key, not a bevel
        rim = np.clip((wide * 0.5 - np.abs(edge + wide * 0.5 + 0.2)) * SS + 0.5, 0.0, 1.0)
        rgb, a = over(rgb, a, AMBER if hot else METAL, rim * (0.86 if name == "slot_held" else 0.62 if hot else 0.34 if bar else 0.46))
    if name not in ("slot", "slot_held", "blank"):
        drawn = glyph(name)
        mask = np.asarray(drawn, float) / 255
        # One soft shadow, so that a pale mark holds over a lit road as well as over the night.
        shade = drawn.filter(ImageFilter.GaussianBlur(1.7 * SS)).transform(drawn.size, Image.AFFINE, (1, 0, 0, 0, 1, -0.8 * SS))
        rgb, a = over(rgb, a, (4, 5, 7), np.clip(np.asarray(shade, float) / 255 * 1.25, 0, 1) * 0.62)
        fall = np.clip((y + 28) / 56, 0, 1)[..., None]
        top, foot = LIVE if name == "flash_on" else QUIET if name in ITEMS or name == "inventory" else INK
        rgb, a = over(rgb, a, np.array(top, float) * (1 - fall) + np.array(foot, float) * fall, mask)
    big = np.dstack([rgb * a[..., None], a * 255])
    small = np.dstack([np.asarray(Image.fromarray(big[..., i].astype(np.float32), "F").resize((CELL, CELL), Image.LANCZOS)) for i in range(4)])
    small[..., 3] = np.clip(small[..., 3], 0, 255)
    small[..., :3] /= np.maximum(small[..., 3:] / 255, 1e-5)
    small[small[..., 3] < 0.5] = 0
    return Image.fromarray(np.clip(np.round(small), 0, 255).astype(np.uint8), "RGBA")


def main() -> int:
    rows = -(-len(NAMES) // COLUMNS)
    atlas = Image.new("RGBA", (CELL * COLUMNS, CELL * rows), (0, 0, 0, 0))
    with ProcessPoolExecutor(max_workers=6) as pool:
        for i, drawn in enumerate(pool.map(cell, NAMES)):
            atlas.paste(drawn, (i % COLUMNS * CELL, i // COLUMNS * CELL))
    atlas.save(OUT, quality=94, alpha_quality=100, method=6)
    print(f"{OUT.name}: {atlas.size[0]}x{atlas.size[1]}, {OUT.stat().st_size} bytes")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
