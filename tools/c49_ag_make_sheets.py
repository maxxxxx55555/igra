#!/usr/bin/env python3
"""Render a 2x2-tiled contact sheet of all map/environment/PBR textures for visual inspection."""
import pathlib
import numpy as np
from PIL import Image, ImageDraw, ImageFont

ROOT = pathlib.Path(__file__).resolve().parents[1]
TEX = ROOT / "assets" / "textures"
OUT = pathlib.Path(r"C:\Users\Maxsim\Desktop\TLS_v2_release_out")


def make_sheet(name, paths, tile_px=256, cols=4):
    if not paths:
        return
    rows = (len(paths) + cols - 1) // cols
    pad = 20
    label_h = 22
    w = cols * (tile_px + pad) + pad
    h = rows * (tile_px + label_h + pad) + pad
    canvas = Image.new("RGB", (w, h), (18, 18, 22))
    draw = ImageDraw.Draw(canvas)
    for i, p in enumerate(paths):
        r, c = divmod(i, cols)
        x = pad + c * (tile_px + pad)
        y = pad + r * (tile_px + label_h + pad)
        with Image.open(p) as im:
            rgb = im.convert("RGB")
            # 2x2 tiled preview to expose seams and repetition
            half = tile_px // 2
            sm = rgb.resize((half, half), Image.LANCZOS)
            tiled = Image.new("RGB", (tile_px, tile_px))
            tiled.paste(sm, (0, 0))
            tiled.paste(sm, (half, 0))
            tiled.paste(sm, (0, half))
            tiled.paste(sm, (half, half))
            canvas.paste(tiled, (x, y + label_h))
        rel = p.relative_to(TEX).as_posix()
        draw.text((x, y + 4), rel[:38], fill=(220, 220, 230))
    out_p = OUT / name
    canvas.save(out_p)
    print(f"wrote {out_p} ({len(paths)} tiles)")


def main():
    group1 = sorted(
        list((TEX / "environment").glob("*.webp"))
        + list((TEX / "pbr").glob("*_albedo.webp"))
        + list((TEX / "pbr_trillion").glob("*_albedo.webp"))
        + list((TEX / "surfaces").glob("*.webp"))
    )
    group2 = sorted(
        list((TEX / "wave2").glob("*.png"))
        + list((TEX / "menu_canon_pbr").glob("*_albedo.webp"))
        + list((TEX / "tiles").glob("*.webp"))
        + [TEX / "visual_v2" / "asphalt_puddle_mask_v2.webp"]
    )
    group2 = [p for p in group2 if p.exists()]
    make_sheet("c49_ag_tex_before_1.png", group1, tile_px=256, cols=4)
    make_sheet("c49_ag_tex_before_2.png", group2, tile_px=256, cols=4)


if __name__ == "__main__":
    main()
