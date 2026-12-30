#!/usr/bin/env python3
"""Build Cycle 55 1980s logo-free WebP PBR texture sets from owner TLS_PHOTO_REFS.

Strict anachronism filter: crops ONLY clean real-world surface patches (wood slats,
birch/alder bark, wet brick pavers, mud threshold, muted sage-green siding, aged cream
plaster, matte red enamel metal, cast iron, planter autumn leaves). Zero modern logos,
zero "GUESS", zero "Аутлет Внуково", zero QR codes, zero "-70", zero "TELEPHONE".

Outputs 1024x1024 seamless WebP PBR maps (_albedo, _normal, _rough, _orm) plus 512x512
RGBA wear decals and logs exact source & output SHA-256 into assets/real_asset_credits.json.
"""

from __future__ import annotations

import hashlib
import json
from pathlib import Path
from typing import Dict, List, Tuple

import numpy as np
from PIL import Image, ImageDraw, ImageFilter, ImageFont

REPO = Path(__file__).resolve().parents[2]
REFS = Path(r"C:\Users\Maxsim\Desktop\TLS_PHOTO_REFS")
OUT_DIR = REPO / "assets" / "textures" / "pbr"
CREDITS_PATH = REPO / "assets" / "real_asset_credits.json"
PREVIEW_PATH = Path(r"C:\Users\Maxsim\Desktop\TLS_v2_release_out\C55_pbr_sheet.jpg")

SIZE = 1024
DECAL_SIZE = 512


def sha256_file(path: Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as f:
        for chunk in iter(lambda: f.read(65536), b""):
            h.update(chunk)
    return h.hexdigest()


def load_rgb(name: str) -> np.ndarray:
    img = Image.open(REFS / name).convert("RGB")
    return np.asarray(img, dtype=np.float32) / 255.0


def crop_patch(arr: np.ndarray, box: Tuple[int, int, int, int]) -> np.ndarray:
    x0, y0, x1, y1 = box
    h, w, _ = arr.shape
    return arr[max(0, y0):min(h, y1), max(0, x0):min(w, x1)].copy()


def resize_np(arr: np.ndarray, w: int, h: int) -> np.ndarray:
    u8 = np.clip(arr * 255.0, 0, 255).astype(np.uint8)
    img = Image.fromarray(u8).resize((w, h), Image.Resampling.LANCZOS)
    return np.asarray(img, dtype=np.float32) / 255.0


def blur_np(arr: np.ndarray, radius: float) -> np.ndarray:
    u8 = np.clip(arr * 255.0, 0, 255).astype(np.uint8)
    img = Image.fromarray(u8).filter(ImageFilter.GaussianBlur(radius=radius))
    return np.asarray(img, dtype=np.float32) / 255.0


def make_seamless_offset(arr: np.ndarray, blend: float = 0.22) -> np.ndarray:
    """Periodic cross-fade seam removal using half-shift blending."""
    h, w = arr.shape[:2]
    # Remove broad uneven lighting first via high-pass blend
    if arr.ndim == 3:
        low = blur_np(arr, min(h, w) * 0.14)
        mean = arr.mean(axis=(0, 1), keepdims=True)
        arr = np.clip(arr - 0.65 * (low - mean), 0.0, 1.0)
    shifted_x = np.roll(arr, w // 2, axis=1)
    wx = np.abs(np.linspace(-1.0, 1.0, w, dtype=np.float32))
    mx = np.clip((wx - (1.0 - blend * 2.0)) / (blend * 2.0), 0.0, 1.0)
    mx = mx * mx * (3.0 - 2.0 * mx)
    if arr.ndim == 3:
        mx = mx[None, :, None]
    else:
        mx = mx[None, :]
    mid = arr * (1.0 - mx) + shifted_x * mx

    shifted_y = np.roll(mid, h // 2, axis=0)
    wy = np.abs(np.linspace(-1.0, 1.0, h, dtype=np.float32))
    my = np.clip((wy - (1.0 - blend * 2.0)) / (blend * 2.0), 0.0, 1.0)
    my = my * my * (3.0 - 2.0 * my)
    if arr.ndim == 3:
        my = my[:, None, None]
    else:
        my = my[:, None]
    return np.clip(mid * (1.0 - my) + shifted_y * my, 0.0, 1.0)


def fbm_periodic(h: int, w: int, seed: int, octaves: int = 4) -> np.ndarray:
    rng = np.random.default_rng(seed)
    acc = np.zeros((h, w), dtype=np.float32)
    amp = 0.5
    norm = 0.0
    for i in range(octaves):
        freq = 4 * (2 ** i)
        grid = rng.random((freq, freq), dtype=np.float32)
        tile = Image.fromarray((grid * 255.0).astype(np.uint8)).resize((w, h), Image.Resampling.BICUBIC)
        acc += (np.asarray(tile, dtype=np.float32) / 255.0) * amp
        norm += amp
        amp *= 0.5
    acc /= max(norm, 1e-6)
    acc = (acc - acc.min()) / max(acc.max() - acc.min(), 1e-6)
    return make_seamless_offset(acc, 0.20)


def luma(rgb: np.ndarray) -> np.ndarray:
    return 0.2126 * rgb[..., 0] + 0.7152 * rgb[..., 1] + 0.0722 * rgb[..., 2]


def height_to_normal(height: np.ndarray, strength: float = 3.0) -> np.ndarray:
    # Periodic central-difference Sobel-like gradient for seamless tiling.
    dx = (
        np.roll(height, -1, axis=1) - np.roll(height, 1, axis=1)
        + 0.5 * (np.roll(np.roll(height, -1, axis=1), -1, axis=0) - np.roll(np.roll(height, 1, axis=1), -1, axis=0))
        + 0.5 * (np.roll(np.roll(height, -1, axis=1), 1, axis=0) - np.roll(np.roll(height, 1, axis=1), 1, axis=0))
    ) * strength
    dy = (
        np.roll(height, -1, axis=0) - np.roll(height, 1, axis=0)
        + 0.5 * (np.roll(np.roll(height, -1, axis=0), -1, axis=1) - np.roll(np.roll(height, 1, axis=0), -1, axis=1))
        + 0.5 * (np.roll(np.roll(height, -1, axis=0), 1, axis=1) - np.roll(np.roll(height, 1, axis=0), 1, axis=1))
    ) * strength
    nx = -dx
    ny = dy  # OpenGL tangent-space normal convention used by Godot
    nz = np.ones_like(height)
    length = np.sqrt(nx * nx + ny * ny + nz * nz) + 1e-6
    n = np.stack([nx / length, ny / length, nz / length], axis=-1)
    return np.clip(n * 0.5 + 0.5, 0.0, 1.0)


def desnow_tint(rgb: np.ndarray, snow_thresh: float, replace_color: Tuple[float, float, float], strength: float = 0.85) -> Tuple[np.ndarray, np.ndarray]:
    """Replace bright grey/white snow pixels with damp late-autumn surface color and return wetness mask."""
    lum = luma(rgb)
    sat = rgb.max(axis=-1) - rgb.min(axis=-1)
    snow_mask = np.clip((lum - snow_thresh) / 0.18, 0.0, 1.0) * np.clip(1.0 - sat / 0.22, 0.0, 1.0)
    snow_mask = np.clip(blur_np(np.stack([snow_mask] * 3, axis=-1), 1.5)[..., 0], 0.0, 1.0)
    rep = np.array(replace_color, dtype=np.float32)[None, None, :]
    out = rgb * (1.0 - snow_mask[..., None] * strength) + rep * (snow_mask[..., None] * strength)
    return np.clip(out, 0.0, 1.0), snow_mask


def save_webp(arr: np.ndarray, path: Path, quality: int = 80, is_rgba: bool = False) -> None:
    u8 = np.clip(arr * 255.0, 0, 255).astype(np.uint8)
    mode = "RGBA" if is_rgba else ("L" if u8.ndim == 2 else "RGB")
    img = Image.fromarray(u8, mode=mode)
    path.parent.mkdir(parents=True, exist_ok=True)
    img.save(path, format="WEBP", quality=quality, method=6)


def grade_1980s(rgb: np.ndarray, exposure: float = 0.82, sat_mult: float = 0.78) -> np.ndarray:
    lum = luma(rgb)[..., None]
    out = lum + (rgb - lum) * sat_mult
    out *= exposure
    return np.clip(out, 0.0, 1.0)


def write_pbr_set(
    set_name: str,
    albedo: np.ndarray,
    height: np.ndarray,
    rough: np.ndarray,
    metallic: np.ndarray,
    ao: np.ndarray,
    normal_strength: float,
    source_files: List[str],
    desc: str,
    credits_updates: Dict[str, dict],
) -> Image.Image:
    alb_p = OUT_DIR / f"{set_name}_albedo.webp"
    nrm_p = OUT_DIR / f"{set_name}_normal.webp"
    rgh_p = OUT_DIR / f"{set_name}_rough.webp"
    orm_p = OUT_DIR / f"{set_name}_orm.webp"

    normal = height_to_normal(height, strength=normal_strength)
    target_shape = height.shape
    ao_b = np.broadcast_to(np.clip(ao, 0.0, 1.0), target_shape)
    rough_b = np.broadcast_to(np.clip(rough, 0.0, 1.0), target_shape)
    metal_b = np.broadcast_to(np.clip(metallic, 0.0, 1.0), target_shape)
    orm = np.stack([ao_b, rough_b, metal_b], axis=-1)

    save_webp(albedo, alb_p, quality=80)
    save_webp(normal, nrm_p, quality=82)
    save_webp(rough_b, rgh_p, quality=76)
    save_webp(orm, orm_p, quality=78)

    src_hashes = {s: sha256_file(REFS / s) for s in source_files}
    src_label = ", ".join(f"{s} (sha256:{h[:12]})" for s, h in src_hashes.items())
    for p, role in [(alb_p, "albedo"), (nrm_p, "normal"), (rgh_p, "roughness"), (orm_p, "ORM (AO/Rough/Metal)")]:
        rel = p.relative_to(REPO).as_posix()
        credits_updates[rel] = {
            "author": "Last Streetlight project owner (original photography)",
            "license": "Owner-shot original photo (0 copyright risk; logos/modern signage excluded)",
            "modifications": f"Cycle 55 logo-free 1024x1024 seamless {role} map ({desc}) generated by tools/art/build_photo_pbr_1980s.py.",
            "sha256": sha256_file(p),
            "source": src_label,
        }
    return Image.fromarray(np.clip(albedo * 255.0, 0, 255).astype(np.uint8)).resize((256, 256), Image.Resampling.LANCZOS)


def concat_smooth(patches: List[np.ndarray], axis: int = 1, overlap_frac: float = 0.25) -> np.ndarray:
    """Stitch patches along axis with cosine-feathered overlap to eliminate strip seams."""
    out = patches[0].copy()
    for nxt in patches[1:]:
        n = int(min(out.shape[axis], nxt.shape[axis]) * overlap_frac)
        n = max(8, n)
        t = np.linspace(0.0, 1.0, n, dtype=np.float32)
        w = t * t * (3.0 - 2.0 * t)
        if axis == 1:
            w = w[None, :, None] if out.ndim == 3 else w[None, :]
            blend = out[:, -n:] * (1.0 - w) + nxt[:, :n] * w
            out = np.concatenate([out[:, :-n], blend, nxt[:, n:]], axis=1)
        else:
            w = w[:, None, None] if out.ndim == 3 else w[:, None]
            blend = out[-n:, :] * (1.0 - w) + nxt[:n, :] * w
            out = np.concatenate([out[:-n, :], blend, nxt[n:, :]], axis=0)
    return out


def build_wood_slats(credits: Dict[str, dict]) -> Image.Image:
    p10 = load_rgb("10_wooden_booth_mud_threshold.jpg")
    p02 = load_rgb("02_planter_thuja_siding.jpg")
    # Pure vertical timber slats strictly from booth RIGHT flank (x: 564..606) & planter center planks (no window, no bin!)
    slat_a = resize_np(crop_patch(p10, (574, 385, 606, 560)), 320, SIZE)
    planter_l = resize_np(crop_patch(p02, (356, 795, 434, 920)), 440, SIZE)
    planter_r = resize_np(crop_patch(p02, (466, 770, 520, 895)), 380, SIZE)
    canvas = concat_smooth([slat_a, planter_l, np.fliplr(planter_r)], axis=1, overlap_frac=0.22)
    alb = make_seamless_offset(resize_np(canvas, SIZE, SIZE), blend=0.22)
    # Crisp 16-batten vertical timber slat relief & AO grooves
    xs = np.linspace(0.0, 16.0, SIZE, endpoint=False, dtype=np.float32)
    frac = np.mod(xs, 1.0)
    groove = np.exp(-((frac - 0.0) / 0.055) ** 2) + np.exp(-((frac - 1.0) / 0.055) ** 2)
    groove = np.clip(groove, 0.0, 1.0)
    grime = fbm_periodic(SIZE, SIZE, 101, 4)
    alb = grade_1980s(alb, exposure=0.80, sat_mult=0.72)
    alb *= (0.86 + 0.24 * grime)[..., None]
    alb *= (1.0 - 0.52 * groove[None, :, None])
    height = np.clip(0.55 * luma(alb) + 0.45 * (1.0 - groove[None, :]), 0.0, 1.0)
    rough = np.clip(0.82 + 0.12 * (0.55 * grime + 0.45 * groove[None, :]), 0.82, 0.94)
    ao = np.clip(1.0 - 0.55 * groove[None, :] - 0.12 * (1.0 - grime), 0.32, 1.0)
    metal = np.zeros((SIZE, SIZE), dtype=np.float32)
    return write_pbr_set(
        "photo_wood_slats", alb, height, rough, metal, ao, 4.2,
        ["10_wooden_booth_mud_threshold.jpg", "02_planter_thuja_siding.jpg"],
        "weathered dark vertical timber slats", credits,
    )


def build_birch_bark(credits: Dict[str, dict]) -> Image.Image:
    p01 = load_rgb("01_birch_forest.jpg")
    # Pure birch bark interiors blended with smooth cosine overlap (ZERO vertical strip seams!)
    s1 = resize_np(crop_patch(p01, (150, 560, 174, 810)), 320, SIZE)
    s2 = resize_np(crop_patch(p01, (438, 560, 460, 820)), 320, SIZE)
    s3 = resize_np(crop_patch(p01, (530, 620, 548, 860)), 320, SIZE)
    s4 = resize_np(crop_patch(p01, (706, 560, 726, 820)), 320, SIZE)
    raw = concat_smooth([s1, np.fliplr(s2), s3, np.fliplr(s4)], axis=1, overlap_frac=0.35)
    alb = make_seamless_offset(resize_np(raw, SIZE, SIZE), blend=0.25)
    lm = luma(alb)
    lenticel = np.clip((0.36 - lm) / 0.22, 0.0, 1.0)
    noise = fbm_periodic(SIZE, SIZE, 202, 5)
    rng = np.random.default_rng(209)
    scars = np.zeros((SIZE, SIZE), dtype=np.float32)
    for _ in range(210):
        ry = int(rng.integers(0, SIZE))
        rx = int(rng.integers(0, SIZE))
        rw = int(rng.integers(28, 175))
        rh = int(rng.integers(3, 10))
        for dy in range(rh):
            yy = (ry + dy) % SIZE
            for dx in range(rw):
                xx = (rx + dx) % SIZE
                t = np.sin(np.pi * dx / max(rw - 1, 1))
                scars[yy, xx] = max(scars[yy, xx], 0.58 * t)
    bark_w = np.clip(0.56 + 0.34 * lm + 0.10 * noise, 0.0, 0.86)
    base_rgb = np.stack([bark_w * 0.94, bark_w * 0.92, bark_w * 0.87], axis=-1)
    dark_rgb = np.array([0.070, 0.066, 0.062], dtype=np.float32)[None, None, :]
    dark_mask = np.clip(lenticel * 0.78 + scars * 0.70, 0.0, 0.94)
    alb = np.clip(base_rgb * (1.0 - dark_mask[..., None]) + dark_rgb * dark_mask[..., None], 0.0, 1.0)
    alb = grade_1980s(alb, exposure=0.80, sat_mult=0.55)
    height = np.clip(1.0 - 0.75 * dark_mask + 0.20 * noise, 0.0, 1.0)
    rough = np.clip(0.84 + 0.11 * dark_mask + 0.04 * (1.0 - noise), 0.80, 0.96)
    ao = np.clip(1.0 - 0.45 * dark_mask, 0.42, 1.0)
    metal = np.zeros((SIZE, SIZE), dtype=np.float32)
    return write_pbr_set(
        "photo_birch_bark", alb, height, rough, metal, ao, 5.2,
        ["01_birch_forest.jpg"],
        "real birch bark with dark horizontal lenticels", credits,
    )


def build_alder_bark(credits: Dict[str, dict]) -> Image.Image:
    p09 = load_rgb("09_park_bench_bin_trees.jpg")
    # Strictly INSIDE thick dark bark trunks (measured columns 214..274 and 370..415 — ZERO background!)
    t1 = resize_np(crop_patch(p09, (220, 30, 266, 335)), 420, SIZE)
    t2 = resize_np(crop_patch(p09, (376, 30, 408, 320)), 420, SIZE)
    t3 = resize_np(crop_patch(p09, (224, 150, 268, 390)), 420, SIZE)
    raw = concat_smooth([t1, np.fliplr(t2), t3], axis=1, overlap_frac=0.35)
    alb = make_seamless_offset(resize_np(raw, SIZE, SIZE), blend=0.25)
    furrow = fbm_periodic(SIZE, SIZE, 303, 5)
    furrow_v = resize_np(np.stack([furrow] * 3, axis=-1), SIZE // 3, SIZE)
    furrow_v = resize_np(furrow_v, SIZE, SIZE)[..., 0]
    alb = grade_1980s(alb, exposure=0.72, sat_mult=0.75)
    brown = np.array([0.16, 0.135, 0.11], dtype=np.float32)[None, None, :]
    alb = np.clip(alb * 0.65 + brown * 0.35, 0.0, 1.0)
    alb = np.clip(alb * (0.72 + 0.48 * furrow_v[..., None]), 0.0, 1.0)
    height = np.clip(0.50 * luma(alb) + 0.50 * furrow_v, 0.0, 1.0)
    rough = np.clip(0.84 + 0.12 * (1.0 - furrow_v), 0.78, 0.96)
    ao = np.clip(0.58 + 0.42 * furrow_v, 0.40, 1.0)
    metal = np.zeros((SIZE, SIZE), dtype=np.float32)
    return write_pbr_set(
        "photo_alder_bark", alb, height, rough, metal, ao, 5.6,
        ["09_park_bench_bin_trees.jpg"],
        "wet dark furrowed winter alder bark", credits,
    )


def build_wet_brick(credits: Dict[str, dict]) -> Image.Image:
    p03 = load_rgb("03_wet_brick_tricycle_spruce.jpg")
    p07 = load_rgb("07_archway_garlands_brick.jpg")
    # Clean bottom brick pavers (ZERO white snow/tricycle/snowman)
    b03 = crop_patch(p03, (345, 860, 735, 995))
    b07 = crop_patch(p07, (175, 855, 585, 995))
    b03_clean, _ = desnow_tint(b03, 0.44, (0.19, 0.12, 0.10), strength=0.95)
    b07_clean, _ = desnow_tint(b07, 0.44, (0.17, 0.11, 0.09), strength=0.95)
    r1 = resize_np(b03_clean, SIZE, 620)
    r2 = resize_np(b07_clean, SIZE, 620)
    raw = concat_smooth([r1, r2], axis=0, overlap_frac=0.30)
    alb = make_seamless_offset(resize_np(raw, SIZE, SIZE), blend=0.22)
    ys = np.linspace(0.0, 12.0, SIZE, endpoint=False, dtype=np.float32)
    row_id = np.floor(ys).astype(np.int32)
    fy = np.mod(ys, 1.0)
    xs = np.linspace(0.0, 6.0, SIZE, endpoint=False, dtype=np.float32)
    fx = np.mod(xs[None, :] + 0.5 * (row_id[:, None] % 2), 1.0)
    mortar_y = np.exp(-((fy[:, None] - 0.0) / 0.055) ** 2) + np.exp(-((fy[:, None] - 1.0) / 0.055) ** 2)
    mortar_x = np.exp(-((fx - 0.0) / 0.032) ** 2) + np.exp(-((fx - 1.0) / 0.032) ** 2)
    mortar = np.clip(np.maximum(mortar_x, mortar_y), 0.0, 1.0)
    wet_fbm = fbm_periodic(SIZE, SIZE, 404, 4)
    damp = np.clip((wet_fbm - 0.42) / 0.34, 0.0, 1.0)
    alb = grade_1980s(alb, exposure=0.84, sat_mult=0.78)
    clay = np.array([0.33, 0.21, 0.17], dtype=np.float32)[None, None, :]
    alb = np.clip(alb * 0.56 + clay * 0.44, 0.0, 1.0)
    alb *= (1.0 - 0.45 * mortar[..., None]) * (1.0 - 0.32 * damp[..., None])
    height = np.clip(0.55 * luma(alb) + 0.45 * (1.0 - mortar), 0.0, 1.0)
    rough = np.clip((0.76 + 0.12 * mortar) * (1.0 - 0.74 * damp), 0.16, 0.90)
    ao = np.clip(1.0 - 0.48 * mortar, 0.45, 1.0)
    metal = np.zeros((SIZE, SIZE), dtype=np.float32)
    return write_pbr_set(
        "photo_wet_brick", alb, height, rough, metal, ao, 4.4,
        ["03_wet_brick_tricycle_spruce.jpg", "07_archway_garlands_brick.jpg"],
        "wet trampled red-brown brick pavers with mortar & damp breakup", credits,
    )


def build_mud_earth(credits: Dict[str, dict]) -> Image.Image:
    p10 = load_rgb("10_wooden_booth_mud_threshold.jpg")
    # Pure muddy brown threshold strictly below door frame
    mud = crop_patch(p10, (325, 594, 488, 626))
    mud_clean, _ = desnow_tint(mud, 0.46, (0.14, 0.10, 0.075), strength=0.92)
    alb = make_seamless_offset(resize_np(mud_clean, SIZE, SIZE), blend=0.25)
    n1 = fbm_periodic(SIZE, SIZE, 505, 5)
    n2 = fbm_periodic(SIZE, SIZE, 509, 4)
    soil = np.array([0.145, 0.108, 0.078], dtype=np.float32)[None, None, :]
    alb = np.clip(alb * 0.58 + soil * 0.42, 0.0, 1.0)
    alb *= (0.72 + 0.48 * n1[..., None])
    wet = np.clip((n2 - 0.50) / 0.28, 0.0, 1.0)
    alb *= (1.0 - 0.28 * wet[..., None])
    height = np.clip(0.55 * n1 + 0.45 * luma(alb), 0.0, 1.0)
    rough = np.clip(0.88 - 0.60 * wet, 0.24, 0.94)
    ao = np.clip(0.62 + 0.38 * n1, 0.45, 1.0)
    metal = np.zeros((SIZE, SIZE), dtype=np.float32)
    return write_pbr_set(
        "photo_mud_earth", alb, height, rough, metal, ao, 5.0,
        ["10_wooden_booth_mud_threshold.jpg"],
        "trampled wet forest mud and damp peat", credits,
    )


def build_sage_siding(credits: Dict[str, dict]) -> Image.Image:
    p02 = load_rgb("02_planter_thuja_siding.jpg")
    # Pure dead-horizontal sage-green painted clapboard patch (right edge of 02, ZERO diagonal trim, ZERO corner!)
    s02 = resize_np(crop_patch(p02, (588, 170, 742, 540)), SIZE, SIZE)
    s02, _ = desnow_tint(s02, 0.68, (0.28, 0.33, 0.27), strength=0.72)
    alb = make_seamless_offset(s02, blend=0.22)
    grime = fbm_periodic(SIZE, SIZE, 606, 4)
    ys = np.linspace(0.0, 10.0, SIZE, endpoint=False, dtype=np.float32)
    lap = np.mod(ys, 1.0)
    shadow = np.exp(-((lap - 0.0) / 0.06) ** 2)
    alb = grade_1980s(alb, exposure=0.72, sat_mult=0.70)
    sage = np.array([0.23, 0.29, 0.23], dtype=np.float32)[None, None, :]
    alb = np.clip(alb * 0.68 + sage * 0.32, 0.0, 1.0)
    alb *= (0.84 + 0.26 * grime[..., None]) * (1.0 - 0.38 * shadow[:, None, None])
    height = np.clip(0.35 * luma(alb) + 0.65 * lap[:, None], 0.0, 1.0)
    rough = np.clip(0.80 + 0.13 * (1.0 - grime), 0.76, 0.94)
    ao = np.clip(1.0 - 0.42 * shadow[:, None], 0.50, 1.0)
    metal = np.zeros((SIZE, SIZE), dtype=np.float32)
    return write_pbr_set(
        "photo_sage_siding", alb, height, rough, metal, ao, 3.8,
        ["02_planter_thuja_siding.jpg"],
        "muted sage-green painted wood clapboard siding", credits,
    )


def build_cream_plaster(credits: Dict[str, dict]) -> Image.Image:
    p12 = load_rgb("12_red_phonebooth_lamppost.jpg")
    pl = crop_patch(p12, (235, 35, 445, 145))
    alb = make_seamless_offset(resize_np(pl, SIZE, SIZE), blend=0.24)
    grime = fbm_periodic(SIZE, SIZE, 707, 5)
    streak = resize_np(np.stack([fbm_periodic(128, SIZE, 711, 3)] * 3, axis=-1), SIZE, SIZE)[..., 0]
    alb = grade_1980s(alb, exposure=0.70, sat_mult=0.68)
    ochre = np.array([0.44, 0.40, 0.33], dtype=np.float32)[None, None, :]
    alb = np.clip(alb * 0.68 + ochre * 0.32, 0.0, 1.0)
    alb *= (0.78 + 0.30 * grime[..., None]) * (0.86 + 0.18 * streak[..., None])
    height = np.clip(0.65 * grime + 0.35 * luma(alb), 0.0, 1.0)
    rough = np.clip(0.84 + 0.11 * (1.0 - grime), 0.80, 0.95)
    ao = np.clip(0.76 + 0.24 * grime, 0.60, 1.0)
    metal = np.zeros((SIZE, SIZE), dtype=np.float32)
    return write_pbr_set(
        "photo_cream_plaster", alb, height, rough, metal, ao, 2.8,
        ["12_red_phonebooth_lamppost.jpg"],
        "aged cream-ochre weathered exterior plaster", credits,
    )


def build_red_enamel_metal(credits: Dict[str, dict]) -> Image.Image:
    p12 = load_rgb("12_red_phonebooth_lamppost.jpg")
    # Pure red painted booth kickplate & left stile — ZERO "TELEPHONE" text, smooth vertical blend!
    m1 = resize_np(crop_patch(p12, (250, 795, 438, 860)), SIZE, 620)
    m2 = resize_np(crop_patch(p12, (236, 440, 266, 720)), SIZE, 620)
    raw = concat_smooth([m1, m2], axis=0, overlap_frac=0.35)
    alb = make_seamless_offset(resize_np(raw, SIZE, SIZE), blend=0.25)
    wear = fbm_periodic(SIZE, SIZE, 808, 5)
    chips = np.clip((wear - 0.72) / 0.14, 0.0, 1.0)
    alb = grade_1980s(alb, exposure=0.66, sat_mult=0.72)
    rust = np.array([0.16, 0.095, 0.075], dtype=np.float32)[None, None, :]
    alb = np.clip(alb * (1.0 - 0.72 * chips[..., None]) + rust * (0.72 * chips[..., None]), 0.0, 1.0)
    height = np.clip(0.80 - 0.50 * chips + 0.15 * wear, 0.0, 1.0)
    rough = np.clip(0.46 + 0.24 * (1.0 - wear) + 0.22 * chips, 0.38, 0.88)
    metal = np.clip(0.28 + 0.45 * chips, 0.20, 0.75)
    ao = np.clip(0.84 + 0.16 * (1.0 - chips), 0.65, 1.0)
    return write_pbr_set(
        "photo_red_enamel_metal", alb, height, rough, metal, ao, 2.9,
        ["12_red_phonebooth_lamppost.jpg"],
        "worn matte oxidized red enamel metal (no English text)", credits,
    )


def build_cast_iron(credits: Dict[str, dict]) -> Image.Image:
    p10 = load_rgb("10_wooden_booth_mud_threshold.jpg")
    p12 = load_rgb("12_red_phonebooth_lamppost.jpg")
    # Smooth matte dark steel door + smooth cast-iron shaft (ZERO hard seam, ZERO molding rings!)
    iron_a = resize_np(crop_patch(p10, (326, 375, 400, 545)), 620, SIZE)
    iron_b = resize_np(crop_patch(p12, (142, 545, 174, 710)), 620, SIZE)
    raw = concat_smooth([iron_a, iron_b], axis=1, overlap_frac=0.35)
    raw, _ = desnow_tint(raw, 0.36, (0.09, 0.095, 0.10), strength=0.85)
    alb = make_seamless_offset(resize_np(raw, SIZE, SIZE), blend=0.25)
    wear = fbm_periodic(SIZE, SIZE, 909, 5)
    ox = np.clip((wear - 0.65) / 0.25, 0.0, 1.0)
    alb = grade_1980s(alb, exposure=0.76, sat_mult=0.65)
    rust = np.array([0.14, 0.10, 0.08], dtype=np.float32)[None, None, :]
    alb = np.clip(alb * (1.0 - 0.35 * ox[..., None]) + rust * (0.35 * ox[..., None]), 0.0, 1.0)
    height = np.clip(0.55 * wear + 0.45 * luma(alb), 0.0, 1.0)
    rough = np.clip(0.48 + 0.28 * wear, 0.40, 0.84)
    metal = np.clip(0.68 - 0.32 * ox, 0.30, 0.78)
    ao = np.clip(0.80 + 0.20 * wear, 0.60, 1.0)
    return write_pbr_set(
        "photo_cast_iron", alb, height, rough, metal, ao, 3.0,
        ["12_red_phonebooth_lamppost.jpg", "10_wooden_booth_mud_threshold.jpg"],
        "matte weathered cast iron and painted steel door", credits,
    )


def build_decals(credits: Dict[str, dict]) -> List[Image.Image]:
    previews: List[Image.Image] = []
    p10 = load_rgb("10_wooden_booth_mud_threshold.jpg")
    p02 = load_rgb("02_planter_thuja_siding.jpg")
    src10 = sha256_file(REFS / "10_wooden_booth_mud_threshold.jpg")
    src02 = sha256_file(REFS / "02_planter_thuja_siding.jpg")

    # 1. Threshold mud & footprint wear decal — strictly inside pure mud zone (y: 598..624, x: 326..472!)
    mud = crop_patch(p10, (326, 598, 472, 624))
    mud_c, _ = desnow_tint(mud, 0.42, (0.14, 0.10, 0.072), strength=0.95)
    mud_c = resize_np(mud_c, DECAL_SIZE, DECAL_SIZE)
    yy, xx = np.mgrid[0:DECAL_SIZE, 0:DECAL_SIZE].astype(np.float32) / DECAL_SIZE
    dist = np.sqrt(((xx - 0.5) / 0.46) ** 2 + ((yy - 0.5) / 0.42) ** 2)
    noise = fbm_periodic(DECAL_SIZE, DECAL_SIZE, 1101, 4)
    alpha = np.clip(1.0 - dist + 0.35 * (noise - 0.5), 0.0, 1.0)
    alpha = np.clip((alpha - 0.18) / 0.45, 0.0, 1.0)
    rng = np.random.default_rng(1111)
    for _ in range(12):
        px = rng.uniform(0.24, 0.76)
        py = rng.uniform(0.24, 0.76)
        ang = rng.uniform(-0.8, 0.8)
        ca, sa = np.cos(ang), np.sin(ang)
        dx = (xx - px) * ca + (yy - py) * sa
        dy = -(xx - px) * sa + (yy - py) * ca
        sole = np.exp(-((dx / 0.030) ** 2 + (dy / 0.068) ** 2) * 2.6)
        mud_c *= (1.0 - 0.40 * sole[..., None])
        alpha = np.maximum(alpha, 0.82 * sole)
    rgba = np.concatenate([grade_1980s(mud_c, 0.85, 0.78), alpha[..., None]], axis=-1)
    out = OUT_DIR / "photo_decal_mud_threshold.webp"
    save_webp(rgba, out, quality=80, is_rgba=True)
    credits[out.relative_to(REPO).as_posix()] = {
        "author": "Last Streetlight project owner (original photography)",
        "license": "Owner-shot original photo (0 copyright risk)",
        "modifications": "Cycle 55 threshold wet mud & bootprint wear decal (512x512 RGBA).",
        "sha256": sha256_file(out),
        "source": f"10_wooden_booth_mud_threshold.jpg (sha256:{src10[:12]})",
    }
    previews.append(Image.fromarray(np.clip(rgba[..., :3] * 255.0, 0, 255).astype(np.uint8)).resize((256, 256)))

    # 2. Wet fallen autumn leaves cluster decal (dense natural overlapping leaf mats)
    leaves_patch = crop_patch(p02, (285, 600, 490, 668))
    leaves_c, _ = desnow_tint(leaves_patch, 0.46, (0.14, 0.10, 0.06), strength=0.95)
    mean_leaf = np.array([0.23, 0.145, 0.08], dtype=np.float32)
    leaf_tex = resize_np(leaves_c, DECAL_SIZE, DECAL_SIZE) * 0.45 + mean_leaf[None, None, :] * 0.55
    img_draw = Image.new("RGBA", (DECAL_SIZE, DECAL_SIZE), (0, 0, 0, 0))
    draw = ImageDraw.Draw(img_draw)
    rng2 = np.random.default_rng(1202)
    palette = [(58, 39, 22), (76, 48, 24), (44, 32, 19), (86, 56, 27), (52, 41, 22), (68, 43, 22)]
    for _ in range(210):
        rad = float(rng2.uniform(0.0, 1.0)) ** 0.65 * 205.0
        th = float(rng2.uniform(0.0, np.pi * 2))
        cx = DECAL_SIZE * 0.5 + np.cos(th) * rad
        cy = DECAL_SIZE * 0.5 + np.sin(th) * rad
        ang = float(rng2.uniform(0, np.pi * 2))
        lr = float(rng2.uniform(10, 25))
        wr = lr * float(rng2.uniform(0.45, 0.72))
        pts = []
        for s in range(9):
            t = s / 9.0 * np.pi * 2
            lobe = 1.0 + 0.22 * np.sin(t * 3.0) + 0.14 * np.cos(t * 5.0)
            rx = np.cos(t) * lr * lobe
            ry = np.sin(t) * wr * lobe
            pts.append((cx + rx * np.cos(ang) - ry * np.sin(ang), cy + rx * np.sin(ang) + ry * np.cos(ang)))
        col = palette[int(rng2.integers(0, len(palette)))]
        draw.polygon(pts, fill=(col[0], col[1], col[2], int(rng2.integers(195, 250))))
    canvas_u8 = np.asarray(img_draw, dtype=np.float32) / 255.0
    canvas = np.zeros((DECAL_SIZE, DECAL_SIZE, 4), dtype=np.float32)
    canvas[..., :3] = np.clip(canvas_u8[..., :3] * 0.68 + grade_1980s(leaf_tex, 0.85, 0.75) * 0.32, 0.0, 1.0)
    canvas[..., 3] = canvas_u8[..., 3]
    out2 = OUT_DIR / "photo_decal_wet_leaves.webp"
    save_webp(canvas, out2, quality=80, is_rgba=True)
    credits[out2.relative_to(REPO).as_posix()] = {
        "author": "Last Streetlight project owner (original photography)",
        "license": "Owner-shot original photo (0 copyright risk)",
        "modifications": "Cycle 55 wet fallen autumn leaves cluster decal (512x512 RGBA).",
        "sha256": sha256_file(out2),
        "source": f"02_planter_thuja_siding.jpg (sha256:{src02[:12]})",
    }
    previews.append(Image.fromarray(np.clip(canvas[..., :3] * 255.0, 0, 255).astype(np.uint8)).resize((256, 256)))

    # 3. Damp wall-base wick & rain grime decal
    n_wick = fbm_periodic(DECAL_SIZE, DECAL_SIZE, 1303, 5)
    v_grad = np.clip((yy - 0.12) / 0.88, 0.0, 1.0) ** 1.65
    wick_a = np.clip(v_grad * (0.42 + 0.72 * n_wick), 0.0, 0.88)
    edge_x = np.clip(1.0 - np.abs(xx - 0.5) / 0.49, 0.0, 1.0)
    edge_x = np.clip(edge_x / 0.18, 0.0, 1.0)
    wick_rgb = np.stack([0.075 + 0.05 * n_wick, 0.080 + 0.04 * n_wick, 0.068 + 0.03 * n_wick], axis=-1)
    wick_rgba = np.concatenate([wick_rgb, (wick_a * edge_x)[..., None]], axis=-1)
    out3 = OUT_DIR / "photo_decal_wall_wick.webp"
    save_webp(wick_rgba, out3, quality=78, is_rgba=True)
    credits[out3.relative_to(REPO).as_posix()] = {
        "author": "Last Streetlight project",
        "license": "Project original procedural decal",
        "modifications": "Cycle 55 damp capillary wall-base grime/rain-wick decal (512x512 RGBA).",
        "sha256": sha256_file(out3),
        "source": "Procedural FBM capillary stain in tools/art/build_photo_pbr_1980s.py",
    }
    previews.append(Image.fromarray(np.clip(wick_rgba[..., :3] * 255.0, 0, 255).astype(np.uint8)).resize((256, 256)))

    # 4. Peeling 1980s Cyrillic paper posters / notice flyers (clean margins, ZERO QR/logos!)
    poster = Image.new("RGBA", (DECAL_SIZE, DECAL_SIZE), (0, 0, 0, 0))
    pd = ImageDraw.Draw(poster)
    try:
        font_lg = ImageFont.truetype("C:/Windows/Fonts/arialbd.ttf", 26)
        font_sm = ImageFont.truetype("C:/Windows/Fonts/arial.ttf", 16)
    except OSError:
        font_lg = ImageFont.load_default()
        font_sm = ImageFont.load_default()
    flyers = [
        ((24, 30, 246, 256), (176, 166, 138, 242), "ОБЪЯВЛЕНИЕ", ["РЕМОНТ ЛИНИИ", "С 21:00 ДО 06:00", "ГОРСВЕТ • 1984"]),
        ((264, 48, 488, 244), (168, 152, 126, 238), "ВНИМАНИЕ", ["ПРОСЬБА НЕ", "ОСТАВЛЯТЬ СВЕТ", "У ТАКСОФОНА"]),
        ((40, 282, 278, 474), (156, 148, 132, 230), "ДЕПО № 3", ["СМЕНА ПОСТОВ", "22:00 — ОБХОД", "ДИСПЕТЧЕР"]),
        ((296, 270, 486, 470), (164, 158, 142, 236), "ТАКСОФОН", ["ОПЛАТА 2 КОП.", "СВЯЗЬ — 09", "ПОЧТА СССР"]),
    ]
    for rect, bg, head, lines in flyers:
        pd.rectangle(rect, fill=bg, outline=(72, 62, 50, 240), width=3)
        x0, y0, x1, _ = rect
        pd.text((x0 + 14, y0 + 16), head, fill=(44, 34, 28, 255), font=font_lg)
        pd.line([(x0 + 12, y0 + 54), (x1 - 12, y0 + 54)], fill=(86, 40, 32, 220), width=2)
        for li, line in enumerate(lines):
            pd.text((x0 + 14, y0 + 70 + li * 30), line, fill=(52, 44, 36, 235), font=font_sm)
    parr = np.asarray(poster, dtype=np.float32) / 255.0
    pn = fbm_periodic(DECAL_SIZE, DECAL_SIZE, 1404, 4)
    parr[..., :3] *= (0.76 + 0.30 * pn[..., None])
    peel = (pn < 0.16)
    parr[..., 3] = np.where(peel, parr[..., 3] * 0.25, parr[..., 3])
    out4 = OUT_DIR / "photo_decal_poster_1980s.webp"
    save_webp(parr, out4, quality=80, is_rgba=True)
    credits[out4.relative_to(REPO).as_posix()] = {
        "author": "Last Streetlight project",
        "license": "Project original 1980s Cyrillic flyers (no QR, no brands)",
        "modifications": "Cycle 55 weathered peeling Soviet notice board flyers (512x512 RGBA).",
        "sha256": sha256_file(out4),
        "source": "Generated Cyrillic typography in tools/art/build_photo_pbr_1980s.py",
    }
    previews.append(Image.fromarray(np.clip(parr[..., :3] * 255.0, 0, 255).astype(np.uint8)).resize((256, 256)))
    return previews


def main() -> None:
    OUT_DIR.mkdir(parents=True, exist_ok=True)
    credits_updates: Dict[str, dict] = {}
    tiles: List[Image.Image] = [
        build_wood_slats(credits_updates),
        build_birch_bark(credits_updates),
        build_alder_bark(credits_updates),
        build_wet_brick(credits_updates),
        build_mud_earth(credits_updates),
        build_sage_siding(credits_updates),
        build_cream_plaster(credits_updates),
        build_red_enamel_metal(credits_updates),
        build_cast_iron(credits_updates),
    ]
    tiles.extend(build_decals(credits_updates))

    # Merge into assets/real_asset_credits.json preserving all existing verified entries.
    credits = json.loads(CREDITS_PATH.read_text(encoding="utf-8"))
    credits.update(credits_updates)
    credits_sorted = dict(sorted(credits.items(), key=lambda kv: kv[0]))
    CREDITS_PATH.write_text(json.dumps(credits_sorted, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")

    # Build preview contact sheet outside repo for visual inspection.
    PREVIEW_PATH.parent.mkdir(parents=True, exist_ok=True)
    cols = 5
    rows = (len(tiles) + cols - 1) // cols
    sheet = Image.new("RGB", (cols * 260, rows * 280), (18, 20, 24))
    labels = [
        "wood_slats", "birch_bark", "alder_bark", "wet_brick", "mud_earth",
        "sage_siding", "cream_plaster", "red_enamel", "cast_iron",
        "decal_mud", "decal_leaves", "decal_wick", "decal_posters",
    ]
    draw = ImageDraw.Draw(sheet)
    for i, tile in enumerate(tiles):
        cx = (i % cols) * 260 + 2
        cy = (i // cols) * 280 + 2
        sheet.paste(tile, (cx, cy))
        draw.text((cx + 6, cy + 258), labels[i], fill=(230, 224, 204))
    sheet.save(PREVIEW_PATH, format="JPEG", quality=92)
    print(f"Generated {len(credits_updates)} photo-derived WebP assets; preview={PREVIEW_PATH}")


if __name__ == "__main__":
    main()
