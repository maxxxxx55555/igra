#!/usr/bin/env python3
"""Draws the small marks of the menus in the hand of the touch keys (tools/gen_hud_etch.py): worn ash stamped on dark glass, one colour at most.

The crests of the districts, the marks of the help page, the statistics and the notices, and the five states a hit can leave.

    python tools/gen_menu_marks.py
"""
import math

import numpy as np
from PIL import Image, ImageFilter

from gen_hud_etch import ASH, CELL, LIVE, OUT, STEEL, Pen, item, lit, over

ART = OUT.parents[2]
STATUS = {"bleed": ((214, 104, 92), (146, 50, 46)), "burn": LIVE, "poison": ((176, 190, 122), (108, 124, 66)),
          "slow": ((164, 186, 194), (92, 114, 124)), "stun": ASH}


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


def mark(p: Pen, name: str) -> None:
    if name == "battery":
        item(p, "battery")
    elif name == "controls":  # the stick under a thumb
        p.arc(27, 0, 360, 4)
        p.dot(0, 0, 11)
        for a in range(0, 360, 90):
            c, s = math.cos(math.radians(a)), math.sin(math.radians(a))
            p.poly([(c * 21 - s * 0, s * 21), (c * 15 - s * 5, s * 15 + c * 5), (c * 15 + s * 5, s * 15 - c * 5)], soft=0.8)
    elif name == "puzzle":  # a plug and its cable
        p.turn = 38
        for x in (-7, 7):
            p.box(x - 2.4, -31, x + 2.4, -14, soft=1.2)
        p.poly([(-14, -13), (14, -13), (14, 1), (7, 11), (-7, 11), (-14, 1)], soft=2)
        p.line([(0, 12), (0, 20), (8, 27), (2, 35)], 4.4)
    elif name in ("stealth", "eye"):
        n = 24
        lid = [(-29 + 58 * i / n, -17 * math.sin(math.pi * i / n)) for i in range(n + 1)]
        p.poly(lid + [(x, -y) for x, y in reversed(lid)], soft=1.4)
        p.dot(0, 0, 11.6, 0)
        p.dot(0, 0, 6.4)
        p.cut([(-27, 24), (27, -24)], 9.5)
        p.line([(-24, 21.6), (24, -21.6)], 4.0)
    elif name == "clock":
        p.dot(0, 0, 27)
        p.dot(0, 0, 21.6, 0)
        p.line([(0, -13.6), (0, 0), (10, 6)], 4.4)
    elif name == "skull":
        p.dot(0, -6, 21)
        p.box(-12, 5, 12, 25, soft=3)
        for x in (-8.6, 8.6):
            p.dot(x, -3.4, 5.8, 0)
        p.poly([(0, 4), (3.6, 10.4), (-3.6, 10.4)], 0)
        for x in (-4.4, 4.4):
            p.cut([(x, 17), (x, 27)], 2.2)
    elif name == "document":
        p.poly([(-19, -27), (8, -27), (19, -16), (19, 27), (-19, 27)], soft=2)
        p.poly([(9.4, -28), (20, -17.4), (9.4, -17.4)], 0, 0.6)
        for y, x in ((-8, 11), (1, 11), (10, 3)):
            p.line([(-11, y), (x, y)], 3.2, 0)
    elif name == "district":
        p.dot(0, -8, 18.4)
        p.poly([(-16.6, 0), (16.6, 0), (0, 30)], soft=1)
        p.dot(0, -8, 7.6, 0)
    elif name == "wrench":
        item(p, "repair_kit")
    elif name == "medal":
        for side in (-1, 1):
            p.poly([(side * 4, -30), (side * 17, -30), (side * 9, -6), (side * 0.6, -10)], soft=1)
        p.over(lambda q: q.dot(0, 11, 18), 1.4)
        star = [(math.sin(math.pi * i / 5) * r, 11 - math.cos(math.pi * i / 5) * r) for i, r in enumerate([11.6, 4.8] * 5)]
        p.poly(star, 0)
    elif name == "siren":
        p.poly([(-13, 12), (-13, -4), (-9, -12), (9, -12), (13, -4), (13, 12)], soft=2)
        p.box(-20, 15.6, 20, 24, soft=2)
        for a in (-150, -120, -90, -60, -30):
            c, s = math.cos(math.radians(a)), math.sin(math.radians(a))
            p.line([(c * 21, s * 21 - 2), (c * 29, s * 29 - 2)], 3.6)
    elif name == "breaker":
        p.box(-20, -27, 20, 27, soft=3)
        p.box(-10, -18, 10, 18, 0, 1.4)
        p.box(-6, -14.6, 6, 0, soft=1.4)
    elif name == "bleed":
        p.dot(0, 9, 15.4)
        p.poly([(0, -28), (14.4, 3.4), (-14.4, 3.4)], soft=1.4)
        p.arc(8.6, 20, 80, 3, 0, 0, 9)
    elif name == "burn":
        p.poly([(-2, 27), (-15, 20), (-19, 6), (-13, -6), (-8, 2), (-4, -12), (3, -29), (7, -14), (16, -2), (19, 10), (13, 22)], soft=2.4)
        p.poly([(0, 25), (-7, 17), (-2, 6), (3, 11), (8, 17)], 0, 1.4)
    elif name == "poison":
        for x, y, r in ((-8, 9, 13), (12, -4, 8.6), (-3, -20, 5.6), (15, 17, 4.4)):
            p.dot(x, y, r)
        p.dot(-12, 5, 3.6, 0)
    elif name == "slow":
        for y in (-12, 8):
            p.poly([(0, y + 13), (22, y - 5), (22, y - 12.6), (0, y + 5), (-22, y - 12.6), (-22, y - 5)], soft=0.8)
    elif name == "stun":
        star = [(math.sin(math.pi * i / 4) * r, -math.cos(math.pi * i / 4) * r) for i, r in enumerate([29, 9.4] * 4)]
        p.poly(star, soft=1)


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
    jobs += [(mark, n, f"touch/help_{n}_96.png", 96, 1.45, False, ASH) for n in ("battery", "controls", "puzzle", "stealth")]
    jobs += [(mark, n, f"icons_v2/stat_{n}_64.png", 64, 1.60, False, ASH) for n in ("clock", "district", "document", "skull", "wrench")]
    jobs += [(mark, n, f"icons_v2/event_{n}_48.png", 48, 1.60, False, LIVE) for n in ("siren", "breaker")]
    jobs += [(mark, "medal", "icons_v2/ach_medal_v2_01_96.png", 96, 1.45, False, LIVE)]
    jobs += [(mark, n, f"ui/status_{n}.png", 32, 1.15, True, ink) for n, ink in STATUS.items()]
    for draw, name, path, side, scale, disc, ink in jobs:
        stamp(draw, name, side, scale, disc, ink).save(ART / path, optimize=True)
    print(f"{len(jobs)} marks, {sum((ART / job[2]).stat().st_size for job in jobs)} bytes")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
