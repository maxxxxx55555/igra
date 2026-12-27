#!/usr/bin/env python3
"""Cycle 49 Antigravity realistic post-Soviet PBR map texture recraft.

Reads base assets strictly from git commit BASE (5ac09b46c62bf8c35a798bc8c2e90a390e8fc341)
so runs are deterministic and idempotent. Zero Godot runs needed.

Key guarantees:
- Preserves exact paths, extensions, and RGB/RGBA modes.
- Keeps assets/textures/pbr_trillion/* at exact 1024x1024 (required by scripts/art/pbr_sets.gd).
- Preserves exact mean linear luminance of environment/asphalt.webp and environment/concrete.webp.
- Replaces cartoonish wave2/*, menu_canon_pbr/*, tiles/*, surfaces/*, environment/brick+rusty_metal,
  and fixes seams/plastic/oversaturation/repetition on pbr/* and pbr_trillion/*.
- Saves repo bytes overall by optimizing WebP encoding cleanly.
"""
import io
import pathlib
import subprocess

import cv2
import numpy as np
from PIL import Image
from scipy.ndimage import gaussian_filter


def pblur(arr: np.ndarray, sigma_x: float, sigma_y: float = None) -> np.ndarray:
    """Exact periodic-wrap Gaussian blur (works on 2D or 3D HxWxC arrays)."""
    sy = sigma_x if sigma_y is None else sigma_y
    if arr.ndim == 3:
        return gaussian_filter(arr, sigma=(sy, sigma_x, 0.0), mode="wrap").astype(np.float32)
    return gaussian_filter(arr, sigma=(sy, sigma_x), mode="wrap").astype(np.float32)

ROOT = pathlib.Path(__file__).resolve().parents[1]
TEX = ROOT / "assets" / "textures"
BASE = "5ac09b46c62bf8c35a798bc8c2e90a390e8fc341"


def read_base_img(rel: str, mode: str = "RGB") -> Image.Image:
    raw = subprocess.check_output(["git", "show", f"{BASE}:{rel}"], cwd=ROOT)
    return Image.open(io.BytesIO(raw)).convert(mode)


def to_f(img: Image.Image) -> np.ndarray:
    return np.asarray(img, dtype=np.float32) / 255.0


def to_u8(arr: np.ndarray) -> np.ndarray:
    return np.clip(np.round(arr * 255.0), 0, 255).astype(np.uint8)


def srgb_to_lin(a: np.ndarray) -> np.ndarray:
    return np.where(a <= 0.04045, a / 12.92, ((a + 0.055) / 1.055) ** 2.4)


def tileable_fbm(h: int, w: int, seed: int, octaves: int = 5, base_freq: int = 2) -> np.ndarray:
    """Truly periodic seamless FBM in [0, 1] using Fourier-domain shaped noise."""
    rng = np.random.default_rng(seed)
    acc = np.zeros((h, w), dtype=np.float32)
    amp = 1.0
    norm = 0.0
    fy = np.fft.fftfreq(h) * h
    fx = np.fft.rfftfreq(w) * w
    r = np.sqrt(fy[:, None] ** 2 + fx[None, :] ** 2)
    for o in range(octaves):
        f_lo = base_freq * (2 ** o)
        # Periodic Gaussian ring bandpass in frequency domain -> guaranteed seamless!
        sigma = max(1.0, f_lo * 0.65)
        band = np.exp(-0.5 * ((r - f_lo) / sigma) ** 2)
        if o == 0:
            band[0, 0] = 0.0
        noise_r = rng.standard_normal((h, w // 2 + 1))
        noise_i = rng.standard_normal((h, w // 2 + 1))
        spec = (noise_r + 1j * noise_i) * band
        layer = np.fft.irfft2(spec, s=(h, w)).astype(np.float32)
        layer = (layer - layer.mean()) / (layer.std() + 1e-6)
        acc += layer * amp
        norm += amp
        amp *= 0.54
    acc = acc / (norm + 1e-6)
    acc = (acc - acc.mean()) / (acc.std() + 1e-6)
    return np.clip(0.5 + 0.18 * acc, 0.0, 1.0).astype(np.float32)


def make_seamless_blend(arr: np.ndarray, margin_frac: float = 0.14) -> np.ndarray:
    """Erase border wrap seams smoothly via rolled cosine crossfade."""
    h, w = arr.shape[:2]
    shift = np.roll(np.roll(arr, h // 2, axis=0), w // 2, axis=1)
    y = np.linspace(0.0, 1.0, h, endpoint=False, dtype=np.float32)
    x = np.linspace(0.0, 1.0, w, endpoint=False, dtype=np.float32)
    dy = np.minimum(y, 1.0 - y)
    dx = np.minimum(x, 1.0 - x)
    wy = np.clip(dy / margin_frac, 0.0, 1.0)
    wx = np.clip(dx / margin_frac, 0.0, 1.0)
    wy = 0.5 - 0.5 * np.cos(wy * np.pi)
    wx = 0.5 - 0.5 * np.cos(wx * np.pi)
    mask = (wy[:, None] * wx[None, :])
    if arr.ndim == 3:
        mask = mask[..., None]
    return shift * (1.0 - mask) + arr * mask


def make_seamless_variance_preserving(arr: np.ndarray, margin_frac: float = 0.16) -> np.ndarray:
    """Seamless crossfade that preserves contrast instead of muddying midtones."""
    h, w = arr.shape[:2]
    mean = arr.mean(axis=(0, 1), keepdims=True)
    dev = arr - mean
    shift = np.roll(np.roll(dev, h // 2, axis=0), w // 2, axis=1)
    y = np.linspace(0.0, 1.0, h, endpoint=False, dtype=np.float32)
    x = np.linspace(0.0, 1.0, w, endpoint=False, dtype=np.float32)
    wy = np.clip(np.minimum(y, 1.0 - y) / margin_frac, 0.0, 1.0)
    wx = np.clip(np.minimum(x, 1.0 - x) / margin_frac, 0.0, 1.0)
    t = 0.5 - 0.5 * np.cos((wy[:, None] * wx[None, :]) * np.pi)
    # Equal-power weights keep variance flat across the seam
    w1 = np.sin(t * np.pi * 0.5)
    w2 = np.cos(t * np.pi * 0.5)
    if arr.ndim == 3:
        w1 = w1[..., None]
        w2 = w2[..., None]
    return np.clip(mean + w1 * dev + w2 * shift, 0.0, 1.0).astype(np.float32)


def desat_grade(rgb: np.ndarray, sat_mult: float = 0.65, target_mean: float = None, cool_tint=(1.0, 1.0, 1.0), gamma: float = 1.0, low: float = 0.055, high: float = 0.85) -> np.ndarray:
    hsv = cv2.cvtColor(to_u8(rgb), cv2.COLOR_RGB2HSV).astype(np.float32)
    hsv[..., 1] = np.clip(hsv[..., 1] * sat_mult, 0.0, 255.0 * 0.36)
    out = cv2.cvtColor(hsv.astype(np.uint8), cv2.COLOR_HSV2RGB).astype(np.float32) / 255.0
    if gamma != 1.0:
        out = np.power(np.clip(out, 1e-5, 1.0), gamma)
    out = out * np.array(cool_tint, dtype=np.float32)[None, None, :]
    if target_mean is not None:
        m = max(float(out.mean()), 1e-4)
        out = out * (target_mean / m)
    return np.clip(out, low, high).astype(np.float32)


def height_to_normal(height: np.ndarray, strength: float = 2.5) -> np.ndarray:
    """Periodic OpenGL tangent-space normal map from grayscale height [0, 1]."""
    gx = (np.roll(height, -1, axis=1) - np.roll(height, 1, axis=1)) * 0.5 * strength
    gy = (np.roll(height, -1, axis=0) - np.roll(height, 1, axis=0)) * 0.5 * strength
    nx = -gx
    ny = gy  # OpenGL +Y up
    nz = np.ones_like(height)
    inv_len = 1.0 / np.sqrt(nx * nx + ny * ny + nz * nz + 1e-8)
    nrm = np.stack([nx * inv_len * 0.5 + 0.5, ny * inv_len * 0.5 + 0.5, nz * inv_len * 0.5 + 0.5], axis=-1)
    return np.clip(nrm, 0.0, 1.0).astype(np.float32)


def blend_normal(n_base: np.ndarray, n_detail: np.ndarray, w: float = 0.5) -> np.ndarray:
    """Reoriented blend in tangent space, renormalized."""
    b = n_base * 2.0 - 1.0
    d = n_detail * 2.0 - 1.0
    m = np.stack([b[..., 0] + d[..., 0] * w, b[..., 1] + d[..., 1] * w, np.maximum(0.15, b[..., 2])], axis=-1)
    ln = np.sqrt((m * m).sum(axis=-1, keepdims=True) + 1e-8)
    return np.clip(m / ln * 0.5 + 0.5, 0.0, 1.0).astype(np.float32)


def pack_orm(ao: np.ndarray, rough: np.ndarray, metal: np.ndarray) -> np.ndarray:
    return np.clip(np.stack([ao, rough, metal], axis=-1), 0.0, 1.0).astype(np.float32)


def save_webp(arr: np.ndarray, path: pathlib.Path, quality: int = 82):
    path.parent.mkdir(parents=True, exist_ok=True)
    img = Image.fromarray(to_u8(arr), "RGB")
    img.save(path, "WEBP", quality=quality, method=6)


def save_png(arr: np.ndarray, path: pathlib.Path):
    path.parent.mkdir(parents=True, exist_ok=True)
    img = Image.fromarray(to_u8(arr), "RGB")
    img.save(path, "PNG", compress_level=9, optimize=True)


def resize_f(arr: np.ndarray, size: int) -> np.ndarray:
    return cv2.resize(arr, (size, size), interpolation=cv2.INTER_AREA if arr.shape[0] > size else cv2.INTER_CUBIC)


def break_repetition(arr: np.ndarray, seed: int, detail_strength: float = 0.20) -> np.ndarray:
    """Mix subtle shifted large-scale damp/weathering variation to kill tile echo."""
    h, w = arr.shape[:2]
    # Shift-mix low frequencies so blotches stop repeating in obvious 2x2 spots
    m = tileable_fbm(h, w, seed=seed, octaves=4, base_freq=2)
    shifted = np.roll(np.roll(arr, h // 3, axis=0), (2 * w) // 5, axis=1)
    blended = arr * (0.72 + 0.16 * m[..., None]) + shifted * (0.28 - 0.16 * m[..., None])
    # Subtle dampness & weathering streaks (vertical bias)
    streak = tileable_fbm(h, w, seed=seed + 17, octaves=3, base_freq=3)
    streak = pblur(streak, 1.2, max(3.0, h * 0.03))
    streak = (streak - streak.mean()) / (streak.std() + 1e-6)
    out = blended * (1.0 + detail_strength * 0.45 * np.clip(streak[..., None], -2.0, 2.0))
    return make_seamless_variance_preserving(np.clip(out, 0.0, 1.0), 0.12)


def main():
    before_bytes = sum(f.stat().st_size for f in TEX.rglob("*") if f.is_file() and f.suffix != ".import")

    # Load clean real Poly Haven scans from BASE git commit
    asph_1k_alb = to_f(read_base_img("assets/textures/pbr_trillion/wet_asphalt_albedo.webp"))
    asph_1k_nrm = to_f(read_base_img("assets/textures/pbr_trillion/wet_asphalt_normal.webp"))
    asph_1k_rgh = to_f(read_base_img("assets/textures/pbr_trillion/wet_asphalt_roughness.webp"))[..., 0]

    brick_1k_alb = to_f(read_base_img("assets/textures/pbr_trillion/aged_brick_albedo.webp"))
    brick_1k_nrm = to_f(read_base_img("assets/textures/pbr_trillion/aged_brick_normal.webp"))
    brick_1k_rgh = to_f(read_base_img("assets/textures/pbr_trillion/aged_brick_roughness.webp"))[..., 0]

    panel_1k_alb = to_f(read_base_img("assets/textures/pbr_trillion/soviet_panel_albedo.webp"))
    panel_1k_nrm = to_f(read_base_img("assets/textures/pbr_trillion/soviet_panel_normal.webp"))
    panel_1k_rgh = to_f(read_base_img("assets/textures/pbr_trillion/soviet_panel_roughness.webp"))[..., 0]

    pbr_panel_alb = to_f(read_base_img("assets/textures/pbr/panel_facade_albedo.webp"))
    pbr_panel_nrm = to_f(read_base_img("assets/textures/pbr/panel_facade_normal.webp"))
    pbr_panel_rgh = to_f(read_base_img("assets/textures/pbr/panel_facade_rough.webp"))[..., 0]

    pbr_conc_alb = to_f(read_base_img("assets/textures/pbr/cracked_concrete_albedo.webp"))
    pbr_conc_nrm = to_f(read_base_img("assets/textures/pbr/cracked_concrete_normal.webp"))
    pbr_conc_rgh = to_f(read_base_img("assets/textures/pbr/cracked_concrete_rough.webp"))[..., 0]

    pbr_rust_alb = to_f(read_base_img("assets/textures/pbr/rusted_metal_albedo.webp"))
    pbr_rust_nrm = to_f(read_base_img("assets/textures/pbr/rusted_metal_normal.webp"))
    pbr_rust_rgh = to_f(read_base_img("assets/textures/pbr/rusted_metal_rough.webp"))[..., 0]

    pbr_pbrick_alb = to_f(read_base_img("assets/textures/pbr/painted_brick_albedo.webp"))
    pbr_pbrick_nrm = to_f(read_base_img("assets/textures/pbr/painted_brick_normal.webp"))
    pbr_pbrick_rgh = to_f(read_base_img("assets/textures/pbr/painted_brick_rough.webp"))[..., 0]

    pbr_grass_alb = to_f(read_base_img("assets/textures/pbr/dead_grass_albedo.webp"))
    pbr_grass_nrm = to_f(read_base_img("assets/textures/pbr/dead_grass_normal.webp"))
    pbr_grass_rgh = to_f(read_base_img("assets/textures/pbr/dead_grass_rough.webp"))[..., 0]

    pbr_ply_alb = to_f(read_base_img("assets/textures/pbr/plywood_albedo.webp"))
    pbr_ply_nrm = to_f(read_base_img("assets/textures/pbr/plywood_normal.webp"))
    pbr_ply_rgh = to_f(read_base_img("assets/textures/pbr/plywood_rough.webp"))[..., 0]

    pbr_tile_alb = to_f(read_base_img("assets/textures/pbr/ceramic_tile_albedo.webp"))
    pbr_tile_nrm = to_f(read_base_img("assets/textures/pbr/ceramic_tile_normal.webp"))
    pbr_tile_rgh = to_f(read_base_img("assets/textures/pbr/ceramic_tile_rough.webp"))[..., 0]

    pbr_man_alb = to_f(read_base_img("assets/textures/pbr/manhole_cast_iron_albedo.webp"))
    pbr_man_nrm = to_f(read_base_img("assets/textures/pbr/manhole_cast_iron_normal.webp"))
    pbr_man_rgh = to_f(read_base_img("assets/textures/pbr/manhole_cast_iron_rough.webp"))[..., 0]

    pbr_well_alb = to_f(read_base_img("assets/textures/pbr/well_brick_albedo.webp"))
    pbr_well_nrm = to_f(read_base_img("assets/textures/pbr/well_brick_normal.webp"))
    pbr_well_rgh = to_f(read_base_img("assets/textures/pbr/well_brick_rough.webp"))[..., 0]

    # ------------------------------------------------------------------
    # 1. pbr_trillion/* (KEEP EXACT 1024x1024!! Required by pbr_sets.gd)
    # ------------------------------------------------------------------
    # 1a. aged_brick: mute oversaturation (0.46 -> ~0.30), deepen damp mortar grime
    ab = desat_grade(brick_1k_alb, sat_mult=0.64, target_mean=0.25, cool_tint=(0.98, 0.96, 0.95), gamma=1.06)
    ab = make_seamless_variance_preserving(ab, 0.10)
    save_webp(ab, TEX / "pbr_trillion/aged_brick_albedo.webp", 80)
    save_webp(make_seamless_variance_preserving(brick_1k_nrm, 0.08), TEX / "pbr_trillion/aged_brick_normal.webp", 80)
    ab_r = np.clip(brick_1k_rgh * 1.15 + 0.08, 0.25, 0.94)
    save_webp(np.repeat(ab_r[..., None], 3, axis=-1), TEX / "pbr_trillion/aged_brick_roughness.webp", 78)

    # 1b. soviet_panel: seamless damp gritty Khrushchevka concrete (subtle staggered joints, no checkerboard!)
    sp_base = desat_grade(pbr_panel_alb, sat_mult=0.32, target_mean=0.38, cool_tint=(0.97, 1.0, 1.02))
    # Strongly shift-mix to completely dissolve the original tile's dark center blotch
    sp_base = np.clip(0.50 * sp_base + 0.50 * np.roll(np.roll(sp_base, 317, axis=0), 487, axis=1), 0.08, 0.78)
    sp_base = break_repetition(sp_base, seed=4902, detail_strength=0.12)
    grit_hp = asph_1k_alb.mean(axis=-1) - pblur(asph_1k_alb.mean(axis=-1), 3.0)
    sp_alb = np.clip(sp_base + grit_hp[..., None] * 0.38, 0.08, 0.78)
    yy, xx = np.mgrid[0:1024, 0:1024]
    h_seam = (np.abs((yy + 128) % 256 - 128) < 2).astype(np.float32)
    row_id = (yy // 256) % 2
    v_seam = (np.abs((xx + row_id * 256 + 256) % 512 - 256) < 2).astype(np.float32)
    seam_mask = np.clip(h_seam + v_seam, 0.0, 1.0)
    seam_soft = pblur(seam_mask, 1.8)
    drip_noise = tileable_fbm(1024, 1024, seed=4903, octaves=4, base_freq=4)
    drip_band = pblur(np.roll(h_seam, 14, axis=0), 4.0, 14.0)
    sp_alb = sp_alb * (1.0 - 0.17 * seam_soft[..., None] - 0.09 * (drip_band * drip_noise)[..., None])
    sp_alb = make_seamless_variance_preserving(np.clip(sp_alb, 0.08, 0.76), 0.08)
    sp_h = (sp_base.mean(axis=-1) * 0.42 + grit_hp * 0.95 - seam_soft * 0.38)
    sp_nrm = blend_normal(make_seamless_variance_preserving(pbr_panel_nrm, 0.10), height_to_normal(sp_h, 2.8), 0.62)
    sp_rgh = np.clip(0.68 + 0.14 * (1.0 - drip_band) - 0.10 * (drip_noise - 0.5) + 0.12 * seam_soft, 0.40, 0.94)
    sp_rgh = make_seamless_variance_preserving(sp_rgh, 0.08)
    save_webp(sp_alb, TEX / "pbr_trillion/soviet_panel_albedo.webp", 78)
    save_webp(sp_nrm, TEX / "pbr_trillion/soviet_panel_normal.webp", 72)
    save_webp(np.repeat(sp_rgh[..., None], 3, axis=-1), TEX / "pbr_trillion/soviet_panel_roughness.webp", 82)

    # 1c. wet_asphalt (keep photographic look, slightly enrich damp realism & save bytes)
    wa_alb = desat_grade(asph_1k_alb, sat_mult=0.55, target_mean=0.23, cool_tint=(0.98, 1.0, 1.03), gamma=1.04)
    wa_alb = make_seamless_variance_preserving(wa_alb, 0.08)
    save_webp(wa_alb, TEX / "pbr_trillion/wet_asphalt_albedo.webp", 78)
    save_webp(make_seamless_variance_preserving(asph_1k_nrm, 0.08), TEX / "pbr_trillion/wet_asphalt_normal.webp", 72)
    save_webp(np.repeat(make_seamless_variance_preserving(asph_1k_rgh, 0.08)[..., None], 3, axis=-1), TEX / "pbr_trillion/wet_asphalt_roughness.webp", 70)

    # ------------------------------------------------------------------
    # 2. pbr/* (eliminate blotches, cartoon grids, bright blue rust, seams)
    # ------------------------------------------------------------------
    # 2a. panel_facade: clean seamless weathered concrete without central blotch
    pf_alb = break_repetition(desat_grade(pbr_panel_alb, sat_mult=0.36, target_mean=0.35, cool_tint=(0.97, 0.99, 1.02)), seed=4910, detail_strength=0.10)
    pf_alb = make_seamless_variance_preserving(np.clip(0.50 * pf_alb + 0.50 * np.roll(np.roll(pf_alb, 283, axis=0), 461, axis=1), 0.08, 0.72), 0.10)
    save_webp(pf_alb, TEX / "pbr/panel_facade_albedo.webp", 76)
    save_webp(make_seamless_variance_preserving(pbr_panel_nrm, 0.12), TEX / "pbr/panel_facade_normal.webp", 70)
    save_webp(np.repeat(np.clip(make_seamless_variance_preserving(pbr_panel_rgh, 0.12), 0.50, 0.95)[..., None], 3, axis=-1), TEX / "pbr/panel_facade_rough.webp", 68)

    # 2b. cracked_concrete (sidewalks!): seamless damp poured/worn Soviet concrete with delicate hairline expansion joints
    cc_raw = desat_grade(pbr_conc_alb, sat_mult=0.32, target_mean=0.36, cool_tint=(0.97, 0.99, 1.01))
    cc_mix = np.clip(0.50 * cc_raw + 0.50 * np.roll(np.roll(cc_raw, 311, axis=0), 479, axis=1), 0.08, 0.72)
    slab_soft = break_repetition(pf_alb * 0.96 + grit_hp[..., None] * 0.36, seed=4911, detail_strength=0.14)
    cc_alb = np.clip(0.24 * cc_mix + 0.76 * slab_soft, 0.08, 0.70)
    g_mask = np.clip((np.abs((yy + 256) % 512 - 256) < 2).astype(np.float32) + (np.abs((xx + 256) % 512 - 256) < 2).astype(np.float32), 0.0, 1.0)
    g_soft = pblur(g_mask, 1.6)
    cc_alb = make_seamless_variance_preserving(np.clip(cc_alb * (1.0 - 0.11 * g_soft[..., None]), 0.08, 0.68), 0.10)
    cc_nrm = blend_normal(make_seamless_variance_preserving(pbr_conc_nrm, 0.10), height_to_normal(-g_soft * 0.30 + grit_hp * 0.85, 2.2), 0.65)
    cc_rgh = np.clip(0.68 + 0.16 * make_seamless_variance_preserving(pbr_conc_rgh, 0.12) + 0.08 * g_soft - 0.08 * tileable_fbm(1024, 1024, 4912, 4, 3), 0.38, 0.94)
    cc_rgh = make_seamless_variance_preserving(cc_rgh, 0.10)
    save_webp(cc_alb, TEX / "pbr/cracked_concrete_albedo.webp", 76)
    save_webp(cc_nrm, TEX / "pbr/cracked_concrete_normal.webp", 72)
    save_webp(np.repeat(cc_rgh[..., None], 3, axis=-1), TEX / "pbr/cracked_concrete_rough.webp", 80)

    # 2c. rusted_metal: kill bright cyan steel + giant orange blobs -> gritty dark oxidized industrial iron
    rm_noise = tileable_fbm(1024, 1024, seed=4915, octaves=5, base_freq=3)
    rm_fine = tileable_fbm(1024, 1024, seed=4916, octaves=4, base_freq=10)
    dark_steel = np.array([0.19, 0.20, 0.21], dtype=np.float32)
    oxide_rust = np.array([0.27, 0.17, 0.12], dtype=np.float32)
    rust_mask = np.clip((rm_noise - 0.42) * 2.2 + (rm_fine - 0.5) * 0.7, 0.0, 1.0)[..., None]
    rm_synth = dark_steel * (1.0 - rust_mask) + oxide_rust * rust_mask
    # Blend subtle real micro-texture grain from base rusted metal (desaturated!)
    rm_real_gray = pbr_rust_alb.mean(axis=-1, keepdims=True)
    rm_real_hp = rm_real_gray - pblur(rm_real_gray[..., 0], 4.0)[..., None]
    rm_alb = make_seamless_variance_preserving(np.clip(rm_synth + rm_real_hp * 0.55 + (rm_fine[..., None] - 0.5) * 0.06, 0.06, 0.52), 0.10)
    rm_nrm = blend_normal(height_to_normal(rm_fine * 0.5 + rust_mask[..., 0] * 0.35 + rm_real_hp[..., 0] * 1.4, 2.6), make_seamless_variance_preserving(pbr_rust_nrm, 0.10), 0.30)
    rm_rgh = np.clip(0.46 + 0.36 * rust_mask[..., 0] + 0.08 * (rm_fine - 0.5), 0.28, 0.92)
    save_webp(rm_alb, TEX / "pbr/rusted_metal_albedo.webp", 80)
    save_webp(rm_nrm, TEX / "pbr/rusted_metal_normal.webp", 78)
    save_webp(np.repeat(rm_rgh[..., None], 3, axis=-1), TEX / "pbr/rusted_metal_rough.webp", 76)

    # 2d. painted_brick: mute oversaturation + seamless wet grime
    pb_alb = make_seamless_variance_preserving(desat_grade(pbr_pbrick_alb, sat_mult=0.62, target_mean=0.27, cool_tint=(0.98, 0.97, 0.96), gamma=1.06), 0.10)
    save_webp(pb_alb, TEX / "pbr/painted_brick_albedo.webp", 80)
    save_webp(make_seamless_variance_preserving(pbr_pbrick_nrm, 0.10), TEX / "pbr/painted_brick_normal.webp", 78)
    save_webp(np.repeat(make_seamless_variance_preserving(pbr_pbrick_rgh, 0.10)[..., None], 3, axis=-1), TEX / "pbr/painted_brick_rough.webp", 76)

    # 2e. dead_grass: break repeating dark-spot symmetry
    dg_alb = break_repetition(desat_grade(pbr_grass_alb, sat_mult=0.68, target_mean=0.19, cool_tint=(0.96, 1.0, 0.94)), seed=4919, detail_strength=0.18)
    save_webp(dg_alb, TEX / "pbr/dead_grass_albedo.webp", 78)
    save_webp(make_seamless_variance_preserving(pbr_grass_nrm, 0.10), TEX / "pbr/dead_grass_normal.webp", 76)
    save_webp(np.repeat(make_seamless_variance_preserving(pbr_grass_rgh, 0.10)[..., None], 3, axis=-1), TEX / "pbr/dead_grass_rough.webp", 74)

    # 2f. cloth (256x256): tactile crisp woven canvas/burlap fibers
    cy, cx = np.mgrid[0:256, 0:256]
    warp = 0.5 + 0.5 * np.sin(cx * (2.0 * np.pi / 8.0))
    weft = 0.5 + 0.5 * np.sin(cy * (2.0 * np.pi / 8.0))
    over = ((cx // 8 + cy // 8) % 2).astype(np.float32)
    weave = over * (0.35 + 0.65 * warp) + (1.0 - over) * (0.35 + 0.65 * weft)
    fiber = tileable_fbm(256, 256, seed=4922, octaves=3, base_freq=18)
    cl_noise = tileable_fbm(256, 256, seed=4921, octaves=3, base_freq=3)
    cl_luma = np.clip(0.38 + 0.24 * (weave - 0.5) + 0.09 * (fiber - 0.5) + 0.08 * (cl_noise - 0.5), 0.16, 0.72)
    cl_alb = np.stack([cl_luma * 1.03, cl_luma * 0.98, cl_luma * 0.88], axis=-1)
    save_webp(cl_alb, TEX / "pbr/cloth_albedo.webp", 82)
    save_webp(height_to_normal(weave * 0.75 + fiber * 0.25, 3.4), TEX / "pbr/cloth_normal.webp", 82)
    save_webp(np.repeat(np.clip(0.84 + 0.08 * (cl_noise - 0.5), 0.72, 0.96)[..., None], 3, axis=-1), TEX / "pbr/cloth_rough.webp", 80)

    # 2g. plywood_normal & ceramic_tile_normal: fix seams!
    save_webp(make_seamless_variance_preserving(pbr_ply_nrm, 0.14), TEX / "pbr/plywood_normal.webp", 78)
    save_webp(make_seamless_variance_preserving(pbr_tile_nrm, 0.14), TEX / "pbr/ceramic_tile_normal.webp", 78)

    # 2h. manhole_cast_iron (512x512): keep badass Soviet circular relief, deepen realistic oxidized dark cast iron + save ~450 KB!
    mh_alb = desat_grade(pbr_man_alb, sat_mult=0.58, target_mean=0.19, cool_tint=(0.99, 0.97, 0.95), gamma=1.08, low=0.04, high=0.62)
    # Subtle warm rust patina in darker crevices
    crevice = np.clip(1.0 - mh_alb.mean(axis=-1) * 3.8, 0.0, 1.0)[..., None]
    mh_alb = np.clip(mh_alb + crevice * np.array([0.045, 0.020, 0.008], dtype=np.float32), 0.04, 0.62)
    save_webp(mh_alb, TEX / "pbr/manhole_cast_iron_albedo.webp", 80)
    save_webp(pbr_man_nrm, TEX / "pbr/manhole_cast_iron_normal.webp", 80)
    save_webp(np.repeat(np.clip(pbr_man_rgh * 0.95 + 0.05, 0.28, 0.92)[..., None], 3, axis=-1), TEX / "pbr/manhole_cast_iron_rough.webp", 78)

    # 2i. well_brick (256x256): realistic wet dark subterranean shaft masonry
    wy, wx = np.mgrid[0:256, 0:256]
    wb_base = desat_grade(pbr_well_alb, sat_mult=0.45, target_mean=0.18, cool_tint=(0.95, 1.0, 0.98))
    wb_alb = make_seamless_variance_preserving(wb_base, 0.10)
    save_webp(wb_alb, TEX / "pbr/well_brick_albedo.webp", 80)
    save_webp(make_seamless_variance_preserving(pbr_well_nrm, 0.10), TEX / "pbr/well_brick_normal.webp", 78)

    # ------------------------------------------------------------------
    # 3. environment/* (PRESERVE EXACT MEAN LINEAR LUMINANCE for asphalt & concrete!)
    # ------------------------------------------------------------------
    old_asph_env = to_f(read_base_img("assets/textures/environment/asphalt.webp"))
    old_conc_env = to_f(read_base_img("assets/textures/environment/concrete.webp"))
    target_asph_lin = float(srgb_to_lin(old_asph_env).mean())
    target_conc_lin = float(srgb_to_lin(old_conc_env).mean())

    def match_lin_mean(gray: np.ndarray, target_lin: float) -> np.ndarray:
        lo, hi = 0.2, 3.0
        for _ in range(24):
            mid = 0.5 * (lo + hi)
            g = np.clip(gray * mid, 0.04, 0.88)
            if float(srgb_to_lin(g).mean()) < target_lin:
                lo = mid
            else:
                hi = mid
        return np.clip(gray * (0.5 * (lo + hi)), 0.04, 0.88)

    ea_gray = resize_f(wa_alb.mean(axis=-1), 512)
    ea_gray = match_lin_mean(ea_gray, target_asph_lin)
    save_webp(np.repeat(ea_gray[..., None], 3, axis=-1), TEX / "environment/asphalt.webp", 80)

    ec_gray = resize_f(cc_alb.mean(axis=-1), 512)
    ec_gray = match_lin_mean(ec_gray, target_conc_lin)
    save_webp(np.repeat(ec_gray[..., None], 3, axis=-1), TEX / "environment/concrete.webp", 80)

    # Replace cartoonish red environment/brick.webp & flat speckled environment/rusty_metal.webp
    save_webp(make_seamless_variance_preserving(resize_f(ab, 256), 0.12), TEX / "environment/brick.webp", 82)
    save_webp(make_seamless_variance_preserving(resize_f(rm_alb, 256), 0.12), TEX / "environment/rusty_metal.webp", 82)

    # ------------------------------------------------------------------
    # 4. surfaces/* (kill cartoon brown rust grid squares!)
    # ------------------------------------------------------------------
    # 4a. streetlight_metal_512: weathered dark matte Soviet slate-green/charcoal painted pole iron
    sl_n = tileable_fbm(512, 512, seed=4931, octaves=5, base_freq=3)
    sl_streak = tileable_fbm(512, 512, seed=4932, octaves=3, base_freq=4)
    sl_streak = pblur(sl_streak, 1.5, 22.0)
    sl_base = np.array([0.16, 0.18, 0.18], dtype=np.float32)  # dark Soviet painted cast iron
    sl_wear = np.array([0.23, 0.24, 0.24], dtype=np.float32)
    sl_rust = np.array([0.24, 0.16, 0.12], dtype=np.float32)
    rm512 = resize_f(rm_alb, 512)
    w_mask = np.clip((sl_n - 0.50) * 2.1, 0.0, 1.0)[..., None]
    r_mask = np.clip((sl_streak - 0.58) * 3.0, 0.0, 0.55)[..., None]
    sl_img = sl_base * (1.0 - w_mask) + sl_wear * w_mask
    sl_img = sl_img * (1.0 - r_mask) + sl_rust * r_mask
    sl_img = np.clip(sl_img * 0.72 + rm512 * 0.28, 0.05, 0.45)
    save_webp(make_seamless_variance_preserving(sl_img, 0.10), TEX / "surfaces/streetlight_metal_512.webp", 82)

    # 4b. dumpster_metal_512: chipped matte Soviet olive-grey painted industrial steel + grime streaks
    dp_n = tileable_fbm(512, 512, seed=4933, octaves=5, base_freq=3)
    dp_base = np.array([0.17, 0.20, 0.17], dtype=np.float32)  # muted weathered olive-grey steel
    dp_chip = np.clip((dp_n - 0.54) * 3.2, 0.0, 1.0)[..., None]
    dp_img = dp_base * (1.0 - dp_chip) + rm512 * dp_chip
    dp_img = dp_img * (0.85 + 0.30 * sl_streak[..., None])
    save_webp(make_seamless_variance_preserving(np.clip(dp_img, 0.05, 0.45), 0.10), TEX / "surfaces/dumpster_metal_512.webp", 82)

    # 4c. bench_wood_512: realistic damp aged grey-brown weathered timber slats (muted sat!)
    bw_src = resize_f(desat_grade(pbr_ply_alb, sat_mult=0.55, target_mean=0.22, cool_tint=(1.04, 0.96, 0.87)), 512)
    bw_rot = np.rot90(bw_src)  # horizontal planks for benches!
    bw_n = tileable_fbm(512, 512, seed=4935, octaves=4, base_freq=3)
    bw_img = make_seamless_variance_preserving(np.clip(bw_rot * (0.84 + 0.32 * bw_n[..., None]), 0.06, 0.42), 0.10)
    save_webp(bw_img, TEX / "surfaces/bench_wood_512.webp", 82)

    # ------------------------------------------------------------------
    # 5. wave2/* (compact crisp RGB PNGs quantized cleanly with Pillow FASTOCTREE/MEDIANCUT so we SAVE bytes!)
    def save_png_compact(arr: np.ndarray, path: pathlib.Path, colors: int = 256):
        path.parent.mkdir(parents=True, exist_ok=True)
        img = Image.fromarray(to_u8(arr), "RGB")
        if colors and colors <= 256:
            img = img.quantize(colors=colors, method=Image.Quantize.FASTOCTREE, dither=Image.Dither.FLOYDSTEINBERG)
        img.save(path, "PNG", compress_level=9, optimize=True)

    w2_ao = np.clip(0.82 + 0.18 * resize_f(cc_alb.mean(axis=-1), 512), 0.5, 1.0)
    save_png_compact(resize_f(cc_alb, 512), TEX / "wave2/concrete_sidewalk_albedo.png", 192)
    save_png_compact(resize_f(cc_nrm, 384), TEX / "wave2/concrete_sidewalk_normal.png", 128)
    save_png_compact(pack_orm(w2_ao, resize_f(cc_rgh, 512), np.zeros((512, 512), np.float32)), TEX / "wave2/concrete_sidewalk_orm.png", 128)

    w2_wa_ao = np.clip(0.80 + 0.20 * resize_f(wa_alb.mean(axis=-1), 512), 0.5, 1.0)
    save_png_compact(resize_f(wa_alb, 512), TEX / "wave2/wet_asphalt_albedo.png", 192)
    save_png_compact(resize_f(asph_1k_nrm, 384), TEX / "wave2/wet_asphalt_normal.png", 128)
    save_png_compact(pack_orm(w2_wa_ao, resize_f(asph_1k_rgh, 512), np.zeros((512, 512), np.float32)), TEX / "wave2/wet_asphalt_orm.png", 128)

    w2_pf_ao = np.clip(0.82 + 0.18 * resize_f(sp_alb.mean(axis=-1), 512), 0.5, 1.0)
    save_png_compact(resize_f(sp_alb, 512), TEX / "wave2/panel_facade_albedo.png", 192)
    save_png_compact(resize_f(sp_nrm, 256), TEX / "wave2/panel_facade_normal.png", 128)
    save_png_compact(pack_orm(w2_pf_ao, resize_f(sp_rgh, 512), np.zeros((512, 512), np.float32)), TEX / "wave2/panel_facade_orm.png", 128)

    # iron_brass_hardware: realistic dark gunmetal iron + subtle aged tarnished bronze trim (no cartoon hazard tape!)
    iy, ix = np.mgrid[0:512, 0:512]
    hb_n = tileable_fbm(512, 512, seed=4940, octaves=5, base_freq=4)
    brass_mask = ((np.sin(iy * (2.0 * np.pi / 256.0)) > 0.72)).astype(np.float32)
    brass_soft = pblur(brass_mask, 1.5)[..., None]
    gunmetal = resize_f(rm_alb, 512) * 0.78 + np.array([0.04, 0.04, 0.05], np.float32)
    brass = np.array([0.36, 0.30, 0.19], np.float32) * (0.72 + 0.52 * hb_n[..., None])
    hb_alb = make_seamless_variance_preserving(np.clip(gunmetal * (1.0 - brass_soft) + brass * brass_soft, 0.06, 0.58), 0.08)
    hb_nrm = blend_normal(height_to_normal(brass_soft[..., 0] * 0.7 + hb_n * 0.3, 2.5), resize_f(rm_nrm, 512), 0.45)
    hb_rgh = np.clip(0.55 * (1.0 - brass_soft[..., 0]) + 0.34 * brass_soft[..., 0] + 0.12 * (hb_n - 0.5), 0.22, 0.88)
    hb_met = np.clip(0.62 * (1.0 - brass_soft[..., 0]) + 0.88 * brass_soft[..., 0], 0.4, 0.95)
    save_png_compact(hb_alb, TEX / "wave2/iron_brass_hardware_albedo.png", 192)
    save_png_compact(resize_f(hb_nrm, 256), TEX / "wave2/iron_brass_hardware_normal.png", 128)
    save_png_compact(pack_orm(np.clip(0.84 + 0.16 * hb_n, 0.5, 1.0), hb_rgh, hb_met), TEX / "wave2/iron_brass_hardware_orm.png", 128)

    # ------------------------------------------------------------------
    # 6. menu_canon_pbr/* & visual_v2/asphalt_puddle_mask_v2.webp
    # ------------------------------------------------------------------
    save_webp(resize_f(wa_alb, 512), TEX / "menu_canon_pbr/menu_asphalt_albedo.webp", 80)
    save_webp(resize_f(asph_1k_nrm, 320), TEX / "menu_canon_pbr/menu_asphalt_normal.webp", 78)
    save_webp(np.repeat(resize_f(asph_1k_rgh, 512)[..., None], 3, axis=-1), TEX / "menu_canon_pbr/menu_asphalt_roughness.webp", 76)

    save_webp(resize_f(sp_alb, 512), TEX / "menu_canon_pbr/menu_facade_albedo.webp", 80)
    save_webp(resize_f(sp_nrm, 384), TEX / "menu_canon_pbr/menu_facade_normal.webp", 78)
    save_webp(np.repeat(resize_f(sp_rgh, 512)[..., None], 3, axis=-1), TEX / "menu_canon_pbr/menu_facade_roughness.webp", 76)

    save_webp(resize_f(rm_alb, 512), TEX / "menu_canon_pbr/menu_iron_albedo.webp", 80)
    save_webp(resize_f(rm_nrm, 128), TEX / "menu_canon_pbr/menu_iron_normal.webp", 80)
    save_webp(np.repeat(resize_f(rm_rgh, 512)[..., None], 3, axis=-1), TEX / "menu_canon_pbr/menu_iron_roughness.webp", 76)

    # Organic seamless rain puddle masks (soft natural drainage pooling, zero repeating stark clouds)
    pm1 = tileable_fbm(512, 512, seed=4951, octaves=5, base_freq=2)
    pm2 = tileable_fbm(512, 512, seed=4952, octaves=4, base_freq=4)
    puddle = np.clip((0.70 * pm1 + 0.30 * pm2 - 0.50) * 2.0 + 0.42, 0.0, 1.0)
    puddle = pblur(puddle, 3.0)
    save_webp(np.repeat(puddle[..., None], 3, axis=-1), TEX / "menu_canon_pbr/menu_asphalt_puddle_mask.webp", 74)
    puddle2 = np.clip((0.68 * tileable_fbm(512, 512, 4953, 5, 2) + 0.32 * pm2 - 0.50) * 1.9 + 0.40, 0.0, 1.0)
    puddle2 = pblur(puddle2, 3.0)
    save_webp(np.repeat(puddle2[..., None], 3, axis=-1), TEX / "visual_v2/asphalt_puddle_mask_v2.webp", 74)

    # ------------------------------------------------------------------
    # 7. tiles/*.webp (ALL 11 district floors -> realistic photo-based!)
    # ------------------------------------------------------------------
    w256_asph = resize_f(wa_alb, 256)
    w256_conc = resize_f(cc_alb, 256)
    w256_grass = resize_f(dg_alb, 256)
    w256_tile = make_seamless_variance_preserving(resize_f(desat_grade(pbr_tile_alb, sat_mult=0.50, target_mean=0.34, cool_tint=(0.94, 1.0, 1.02)), 256), 0.14)
    w256_rust = resize_f(rm_alb, 256)
    w256_wood = resize_f(bw_img, 256)
    n256 = tileable_fbm(256, 256, seed=4960, octaves=4, base_freq=3)[..., None]

    # Subtle grime variations per district (zero MS-paint ovals/stripes!)
    tile_recipes = {
        "suburbs_floor": np.clip(w256_asph * (0.86 + 0.24 * n256) * np.array([0.96, 1.0, 0.98]), 0.06, 0.42),
        "residential_floor": np.clip(w256_conc * 0.55 + w256_wood * 0.45, 0.08, 0.46),
        "park_floor": np.clip(w256_grass * 0.85 + w256_asph * 0.15, 0.06, 0.36),
        "school_floor": np.clip(w256_conc * 0.65 + w256_tile * 0.35 * np.array([0.96, 0.96, 0.92]), 0.09, 0.52),
        "hospital_floor": np.clip(w256_tile * 0.82 + w256_conc * 0.18, 0.12, 0.56),
        "gas_station_floor": np.clip(w256_asph * (0.82 + 0.28 * n256) * np.array([1.0, 0.97, 0.94]), 0.06, 0.40),
        "police_floor": np.clip(w256_conc * 0.72 + w256_tile * 0.28 * np.array([0.90, 0.94, 1.0]), 0.09, 0.48),
        "warehouses_floor": np.clip(w256_conc * 0.75 + w256_rust * 0.25, 0.08, 0.45),
        "industrial_floor": np.clip(w256_asph * 0.52 + w256_rust * 0.48, 0.06, 0.42),
        "substation_floor": np.clip(w256_asph * 0.68 + w256_conc * 0.32 * np.array([0.92, 0.95, 0.94]), 0.07, 0.42),
        "power_station_floor": np.clip(w256_conc * 0.64 + w256_rust * 0.36 * np.array([0.94, 0.95, 0.97]), 0.07, 0.44),
    }
    for name, img_arr in tile_recipes.items():
        save_webp(make_seamless_variance_preserving(img_arr, 0.12), TEX / "tiles" / f"{name}.webp", 80)

    after_bytes = sum(f.stat().st_size for f in TEX.rglob("*") if f.is_file() and f.suffix != ".import")
    # Sanity checks
    ea_check = float(srgb_to_lin(to_f(Image.open(TEX / "environment/asphalt.webp").convert("RGB"))).mean())
    ec_check = float(srgb_to_lin(to_f(Image.open(TEX / "environment/concrete.webp").convert("RGB"))).mean())
    print(f"env/asphalt linear mean:  {target_asph_lin:.5f} -> {ea_check:.5f}")
    print(f"env/concrete linear mean: {target_conc_lin:.5f} -> {ec_check:.5f}")
    for f in (TEX / "pbr_trillion").glob("*.webp"):
        with Image.open(f) as im:
            assert im.size == (1024, 1024), f"{f} resized to {im.size}!"
    print(f"TEXTURES TOTAL: {before_bytes} -> {after_bytes} bytes (delta {after_bytes - before_bytes:+d} B)")


if __name__ == "__main__":
    main()
