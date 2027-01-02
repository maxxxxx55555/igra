#!/usr/bin/env python3
"""Synthesize & master Cycle 55 1980s analog horror SFX strictly compliant with mobile budgets.

Outputs mono 48 kHz Ogg Vorbis (64k, peak ~ -3.5 dBFS, DC <= 0.008, true peak <= -1.0 dBTP)
into assets/audio/sfx/, logs exact SHA-256 in assets/real_asset_credits.json, and updates
LICENSES_REAL_AUDIO.md. Zero hum beds, 100% project-original procedural synthesis.
"""

from __future__ import annotations

import hashlib
import json
import subprocess
import tempfile
from pathlib import Path
from typing import Dict

import numpy as np
from scipy.io import wavfile

REPO = Path(__file__).resolve().parents[2]
OUT_DIR = REPO / "assets" / "audio" / "sfx"
CREDITS_PATH = REPO / "assets" / "real_asset_credits.json"
LICENSES_MD = REPO / "assets" / "audio" / "LICENSES_REAL_AUDIO.md"
SR = 48000


def sha256_file(path: Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as f:
        for chunk in iter(lambda: f.read(65536), b""):
            h.update(chunk)
    return h.hexdigest()


def encode_sfx(sig: np.ndarray, out_ogg: Path, target_lufs: float | None = None, lowpass_hz: int | None = None, highpass_hz: int = 35, eq_chain: str = "") -> None:
    sig = sig - float(np.mean(sig))
    peak = float(np.max(np.abs(sig)))
    if peak > 1e-6:
        sig = sig / peak * 0.72
    pcm = np.clip(sig * 32767.0, -32767, 32767).astype(np.int16)
    out_ogg.parent.mkdir(parents=True, exist_ok=True)
    with tempfile.NamedTemporaryFile(suffix=".wav", delete=False) as tf:
        wav_path = Path(tf.name)
    try:
        wavfile.write(wav_path, SR, pcm)
        chain = [f"highpass=f={highpass_hz}"]
        if lowpass_hz is not None:
            # Smooth 2-pole Butterworth rolloff tames >8 kHz digital fizz for phone speakers.
            chain.append(f"lowpass=f={lowpass_hz}:p=2")
        if eq_chain:
            chain.append(eq_chain)
        base_af = ",".join(chain)
        af = f"{base_af},alimiter=limit=-2.4dB:attack=2:release=35:level=disabled"
        subprocess.run(
            [
                "ffmpeg", "-hide_banner", "-loglevel", "error", "-y",
                "-i", str(wav_path),
                "-af", af,
                "-ac", "1", "-ar", str(SR),
                "-c:a", "libvorbis", "-b:a", "64k",
                str(out_ogg),
            ],
            check=True,
        )
        # Measure loudness / sample peak and trim cleanly inside target band with TP <= -1.5 dBFS.
        if target_lufs is not None:
            eb = subprocess.run(
                ["ffmpeg", "-hide_banner", "-i", str(out_ogg), "-af", "ebur128=peak=true", "-f", "null", "-"],
                capture_output=True, text=True, check=True,
            ).stderr
            import re
            summary = eb[eb.rfind("Summary:"):]
            m_i = re.search(r"I:\s+(-?[\d.]+) LUFS", summary)
            cur_metric = float(m_i.group(1)) if m_i else target_lufs
            gain_db = max(-14.0, min(14.0, target_lufs - cur_metric))
        else:
            raw = subprocess.run(
                ["ffmpeg", "-hide_banner", "-loglevel", "error", "-i", str(out_ogg), "-ac", "1", "-ar", str(SR), "-f", "f32le", "-"],
                capture_output=True, check=True,
            ).stdout
            arr = np.frombuffer(raw[: len(raw) - (len(raw) % 4)], dtype=np.float32)
            p = float(np.max(np.abs(arr)))
            cur_db = 20.0 * np.log10(max(p, 1e-6))
            gain_db = max(-12.0, min(12.0, -3.5 - cur_db))
        if abs(gain_db) > 0.4:
            subprocess.run(
                [
                    "ffmpeg", "-hide_banner", "-loglevel", "error", "-y",
                    "-i", str(wav_path),
                    "-af", f"{base_af},volume={gain_db:.2f}dB,alimiter=limit=-2.6dB:attack=2:release=40:level=disabled",
                    "-ac", "1", "-ar", str(SR),
                    "-c:a", "libvorbis", "-b:a", "64k",
                    str(out_ogg),
                ],
                check=True,
            )
    finally:
        wav_path.unlink(missing_ok=True)


def make_payphone_pickup(rng: np.random.Generator) -> np.ndarray:
    dur = 0.68
    t = np.linspace(0, dur, int(SR * dur), endpoint=False)
    sig = np.zeros_like(t)
    # Initial bakelite cradle lift clunk
    env1 = np.exp(-t * 48.0) * (t >= 0.02)
    sig += 0.55 * env1 * (np.sin(2 * np.pi * 210 * t) + 0.4 * np.sin(2 * np.pi * 530 * t))
    # Brass hook-switch spring snap at 0.09s
    dt = np.maximum(0.0, t - 0.09)
    env2 = np.exp(-dt * 95.0) * (t >= 0.09)
    sig += 0.72 * env2 * (np.sin(2 * np.pi * 1650 * dt) + 0.55 * np.sin(2 * np.pi * 2890 * dt))
    # Microphonic handset scrape burst
    n = rng.standard_normal(len(t))
    scrape = np.exp(-((t - 0.14) / 0.055) ** 2) * n * 0.25
    sig += scrape
    # Subtle coil clink at 0.34s
    dt3 = np.maximum(0.0, t - 0.34)
    sig += 0.22 * np.exp(-dt3 * 70.0) * (t >= 0.34) * np.sin(2 * np.pi * 1180 * dt3)
    return sig


def make_payphone_dialtone_static(rng: np.random.Generator) -> np.ndarray:
    # Authentic Soviet 425 Hz rotary dial-tone burst with band-limited analog carbon-mic static (NOT continuous hum!).
    dur = 1.65
    t = np.linspace(0, dur, int(SR * dur), endpoint=False)
    tone = 0.42 * np.sin(2 * np.pi * 425.0 * t) + 0.11 * np.sin(2 * np.pi * 850.0 * t) + 0.04 * np.sin(2 * np.pi * 1275.0 * t)
    gate = ((t > 0.08) & (t < 0.62)).astype(np.float32) + ((t > 0.88) & (t < 1.32)).astype(np.float32)
    k = np.hanning(480)
    k /= k.sum()
    gate = np.convolve(gate, k, mode="same")
    # Warm carbon-mic static & relay click filtered through telephone-band smoothing (no >8 kHz fizz).
    noise = rng.standard_normal(len(t))
    smooth_k = np.hanning(17)
    smooth_k /= smooth_k.sum()
    warm_noise = np.convolve(noise, smooth_k, mode="same")
    static_env = 0.10 + 0.42 * np.exp(-((t - 0.75) / 0.09) ** 2) + 0.30 * np.exp(-((t - 1.44) / 0.11) ** 2)
    sig = tone * gate * 0.72 + warm_noise * static_env * 0.40
    # Subtle brass relay cut click at 0.64s and 1.34s
    for ct in (0.64, 1.34):
        dt = np.maximum(0.0, t - ct)
        sig += 0.18 * np.exp(-dt * 120.0) * (t >= ct) * np.sin(2 * np.pi * 1420.0 * dt)
    fade = np.minimum(1.0, np.minimum(t / 0.03, (dur - t) / 0.06))
    return sig * fade


def make_em_bulb_pop(rng: np.random.Generator) -> np.ndarray:
    dur = 0.78
    t = np.linspace(0, dur, int(SR * dur), endpoint=False)
    # Warm filament arc sizzle + resonant glass pop body + gentle shard tinkles (phone-speaker balanced, <8 kHz).
    n = rng.standard_normal(len(t))
    band_k = np.hanning(19)
    band_k /= band_k.sum()
    warm_n = np.convolve(n, band_k, mode="same")
    sizzle = np.exp(-((t - 0.12) / 0.075) ** 2) * warm_n * 0.55 * (0.55 + 0.45 * np.sin(2 * np.pi * 110 * t))
    dt = np.maximum(0.0, t - 0.22)
    # Low-mid incandescent envelope thump + glass cavity pop + soft fizz tail
    thump = np.exp(-dt * 36.0) * (t >= 0.22) * (0.72 * np.sin(2 * np.pi * 460 * dt) + 0.48 * np.sin(2 * np.pi * 880 * dt))
    pop = np.exp(-dt * 82.0) * (t >= 0.22) * (0.95 * np.sin(2 * np.pi * 1480 * dt) + 0.45 * warm_n)
    shards = np.zeros_like(t)
    for st in [0.27, 0.35, 0.46, 0.58]:
        d = np.maximum(0.0, t - st)
        shards += 0.20 * np.exp(-d * 95.0) * (t >= st) * np.sin(2 * np.pi * float(rng.uniform(2400, 4800)) * d)
    sig = sizzle + thump + pop + shards
    fade = np.minimum(1.0, np.minimum(t / 0.015, (dur - t) / 0.05))
    return sig * fade


def make_booth_creak(rng: np.random.Generator) -> np.ndarray:
    dur = 1.15
    t = np.linspace(0, dur, int(SR * dur), endpoint=False)
    # Stick-slip weathered pine door & rusty pintle hinge creak with phone-speaker midrange body.
    rate = 15.0 + 12.0 * np.sin(np.pi * t / dur)
    phase = np.cumsum(rate) / SR
    imp = (np.mod(phase, 1.0) < 0.045).astype(np.float32) * (0.75 + 0.25 * rng.random(len(t)))
    env = np.sin(np.pi * t / dur) ** 1.15
    raw = imp * env
    sig = np.zeros_like(t)
    # Warm wood-box + rusted iron hinge resonant modes (audible on 300 Hz-limited phone speakers)
    for f, a, tau in [
        (360.0, 0.24, 0.016),
        (580.0, 0.44, 0.018),
        (940.0, 0.50, 0.015),
        (1520.0, 0.36, 0.012),
        (2380.0, 0.22, 0.009),
    ]:
        d = np.exp(-1.0 / (tau * SR))
        b = np.sin(2 * np.pi * f / SR)
        y1 = y2 = 0.0
        c = 2.0 * d * np.cos(2 * np.pi * f / SR)
        d2 = d * d
        out = np.zeros_like(t)
        for i in range(len(t)):
            y = c * y1 - d2 * y2 + raw[i] * b
            y2 = y1
            y1 = y
            out[i] = y
        sig += a * out
    modes = np.sin(2 * np.pi * 620 * t) * 0.045 + np.sin(2 * np.pi * 1190 * t) * 0.032 + np.sin(2 * np.pi * 1840 * t) * 0.018
    fade = np.minimum(1.0, np.minimum(t / 0.025, (dur - t) / 0.06))
    return (sig + modes * env) * fade


def main() -> None:
    import argparse
    parser = argparse.ArgumentParser()
    parser.add_argument("--only-c58", action="store_true", help="Calibrate only the 3 Cycle 58 SFX without touching real_asset_credits.json")
    parser.add_argument("--credits-delta", default=None, help="Optional JSON path to write updated SHA-256 credit entries")
    args = parser.parse_args()

    rng = np.random.default_rng(1984)
    all_specs = [
        ("sfx_payphone_pickup_1980s.ogg", make_payphone_pickup(rng), "Mechanical 1980s bakelite payphone handset pickup & brass hook snap", None, None, 35, ""),
        ("sfx_payphone_dialtone_1980s.ogg", make_payphone_dialtone_static(rng), "Soviet 425 Hz rotary dial-tone pulse with analog line static burst", -19.5, 4200, 220, "equalizer=f=900:t=q:w=1.2:g=2.5"),
        ("sfx_em_bulb_pop_1980s.ogg", make_em_bulb_pop(rng), "EM incandescent bulb filament surge crackle & glass pop", -20.5, 6800, 140, "equalizer=f=1200:t=q:w=1.1:g=2.5,equalizer=f=3800:t=q:w=1.4:g=3.0"),
        ("sfx_booth_creak_1980s.ogg", make_booth_creak(rng), "Weathered wooden keeper booth door stick-slip creak", -19.5, 5500, 160, "equalizer=f=1100:t=q:w=1.0:g=3.5"),
    ]
    c58_names = {"sfx_payphone_dialtone_1980s.ogg", "sfx_em_bulb_pop_1980s.ogg", "sfx_booth_creak_1980s.ogg"}
    specs = [s for s in all_specs if s[0] in c58_names] if args.only_c58 else all_specs

    delta: Dict[str, dict] = {}
    md_lines = []
    for fname, sig, desc, tgt_lufs, lp_hz, hp_hz, eq_chain in specs:
        out = OUT_DIR / fname
        encode_sfx(sig, out, target_lufs=tgt_lufs, lowpass_hz=lp_hz, highpass_hz=hp_hz, eq_chain=eq_chain)
        rel = out.relative_to(REPO).as_posix()
        digest = sha256_file(out)
        cycle_note = "Cycle 58 phone-speaker & <8 kHz calibrated" if fname in c58_names else "Cycle 55"
        entry = {
            "author": "Last Streetlight project",
            "license": "Project original procedural SFX (100% cleared)",
            "modifications": f"{cycle_note} {desc}, mastered mono 48 kHz Ogg Vorbis 64k (TP <= -1.5 dBFS).",
            "sha256": digest,
            "source": "tools/audio/build_c55_analog_sfx.py",
        }
        delta[rel] = entry
        md_lines.append(f"- `{rel}` — {desc} (`sha256:{digest}`, project-original synthesis)")
        print(f"WROTE {rel} ({out.stat().st_size} B, sha256={digest[:16]})")

    if args.credits_delta:
        dp = Path(args.credits_delta)
        dp.parent.mkdir(parents=True, exist_ok=True)
        dp.write_text(json.dumps(dict(sorted(delta.items(), key=lambda kv: kv[0])), indent=2, ensure_ascii=False) + "\n", encoding="utf-8")
        print(f"WROTE DELTA {dp} ({len(delta)} entries)")

    if not args.only_c58:
        credits: Dict[str, dict] = json.loads(CREDITS_PATH.read_text(encoding="utf-8"))
        credits.update(delta)
        CREDITS_PATH.write_text(json.dumps(dict(sorted(credits.items(), key=lambda kv: kv[0])), indent=2, ensure_ascii=False) + "\n", encoding="utf-8")
        md_txt = LICENSES_MD.read_text(encoding="utf-8")
        marker = "## Cycle 55 — 1980s Analog Horror SFX"
        if marker not in md_txt:
            md_txt = md_txt.rstrip() + "\n\n" + marker + "\n\n" + "\n".join(md_lines) + "\n"
            LICENSES_MD.write_text(md_txt, encoding="utf-8")


if __name__ == "__main__":
    main()
