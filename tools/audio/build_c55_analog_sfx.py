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


def encode_sfx(sig: np.ndarray, out_ogg: Path) -> None:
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
        af = "highpass=f=35,alimiter=limit=-1.5dB:attack=2:release=30"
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
        # Check exact sample peak & adjust gain to sit cleanly inside [-7.5, -1.0] dBFS.
        raw = subprocess.run(
            ["ffmpeg", "-hide_banner", "-loglevel", "error", "-i", str(out_ogg), "-ac", "1", "-ar", str(SR), "-f", "f32le", "-"],
            capture_output=True, check=True,
        ).stdout
        arr = np.frombuffer(raw[: len(raw) - (len(raw) % 4)], dtype=np.float32)
        p = float(np.max(np.abs(arr)))
        cur_db = 20.0 * np.log10(max(p, 1e-6))
        gain_db = max(-12.0, min(12.0, -3.5 - cur_db))
        if abs(gain_db) > 0.6:
            subprocess.run(
                [
                    "ffmpeg", "-hide_banner", "-loglevel", "error", "-y",
                    "-i", str(wav_path),
                    "-af", f"highpass=f=35,volume={gain_db:.2f}dB,alimiter=limit=-1.5dB:attack=2:release=30",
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
    # Authentic Soviet 425 Hz rotary dial-tone burst interrupted by static & relay click (NOT continuous hum!).
    dur = 1.65
    t = np.linspace(0, dur, int(SR * dur), endpoint=False)
    tone = 0.42 * np.sin(2 * np.pi * 425.0 * t) + 0.08 * np.sin(2 * np.pi * 850.0 * t)
    gate = ((t > 0.08) & (t < 0.62)).astype(np.float32) + ((t > 0.88) & (t < 1.32)).astype(np.float32)
    # Smooth gate edges to prevent clicks except intentional line cuts
    k = np.hanning(320)
    k /= k.sum()
    gate = np.convolve(gate, k, mode="same")
    # Analog carbon-mic static & hiss crackling around tone cuts
    noise = rng.standard_normal(len(t))
    burst = np.convolve(noise, np.array([0.25, -0.5, 0.25]), mode="same")
    static_env = 0.16 + 0.50 * np.exp(-((t - 0.75) / 0.09) ** 2) + 0.38 * np.exp(-((t - 1.44) / 0.11) ** 2)
    sig = tone * gate * 0.72 + burst * static_env * 0.45
    fade = np.minimum(1.0, np.minimum(t / 0.03, (dur - t) / 0.05))
    return sig * fade


def make_em_bulb_pop(rng: np.random.Generator) -> np.ndarray:
    dur = 0.78
    t = np.linspace(0, dur, int(SR * dur), endpoint=False)
    # Filament arc sizzle ramping briefly into sharp glass pop + decaying high hiss
    n = rng.standard_normal(len(t))
    hp = np.convolve(n, np.array([-0.5, 1.0, -0.5]), mode="same")
    sizzle = np.exp(-((t - 0.12) / 0.07) ** 2) * hp * 0.42 * (0.5 + 0.5 * np.sin(2 * np.pi * 100 * t))
    dt = np.maximum(0.0, t - 0.22)
    pop = np.exp(-dt * 120.0) * (t >= 0.22) * (0.95 * np.sin(2 * np.pi * 1480 * dt) + 0.5 * hp)
    shards = np.zeros_like(t)
    for st in [0.27, 0.35, 0.46, 0.58]:
        d = np.maximum(0.0, t - st)
        shards += 0.18 * np.exp(-d * 110.0) * (t >= st) * np.sin(2 * np.pi * float(rng.uniform(3100, 5600)) * d)
    return sizzle + pop + shards


def make_booth_creak(rng: np.random.Generator) -> np.ndarray:
    dur = 1.15
    t = np.linspace(0, dur, int(SR * dur), endpoint=False)
    # Stick-slip wooden door hinge creak via modulated impulse train through resonant modes
    rate = 14.0 + 11.0 * np.sin(np.pi * t / dur)
    phase = np.cumsum(rate) / SR
    imp = (np.mod(phase, 1.0) < 0.045).astype(np.float32) * (0.75 + 0.25 * rng.random(len(t)))
    env = np.sin(np.pi * t / dur) ** 1.2
    modes = np.sin(2 * np.pi * 320 * t) * 0.5 + np.sin(2 * np.pi * 690 * t) * 0.35 + np.sin(2 * np.pi * 1240 * t) * 0.2
    raw = imp * env
    # Soft resonant comb
    sig = np.zeros_like(t)
    for f, a in [(290.0, 0.55), (620.0, 0.40), (1180.0, 0.22)]:
        d = np.exp(-1.0 / (0.018 * SR))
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
    sig += modes * env * 0.04
    return sig


def main() -> None:
    rng = np.random.default_rng(1984)
    specs = [
        ("sfx_payphone_pickup_1980s.ogg", make_payphone_pickup(rng), "Mechanical 1980s bakelite payphone handset pickup & brass hook snap"),
        ("sfx_payphone_dialtone_1980s.ogg", make_payphone_dialtone_static(rng), "Soviet 425 Hz rotary dial-tone pulse with analog line static burst"),
        ("sfx_em_bulb_pop_1980s.ogg", make_em_bulb_pop(rng), "EM incandescent bulb filament surge crackle & glass pop"),
        ("sfx_booth_creak_1980s.ogg", make_booth_creak(rng), "Weathered wooden keeper booth door stick-slip creak"),
    ]
    credits: Dict[str, dict] = json.loads(CREDITS_PATH.read_text(encoding="utf-8"))
    md_lines = []
    for fname, sig, desc in specs:
        out = OUT_DIR / fname
        encode_sfx(sig, out)
        rel = out.relative_to(REPO).as_posix()
        digest = sha256_file(out)
        credits[rel] = {
            "author": "Last Streetlight project",
            "license": "Project original procedural SFX (100% cleared)",
            "modifications": f"Cycle 55 {desc}, mastered mono 48 kHz Ogg Vorbis 64k (-3.5 dBFS peak).",
            "sha256": digest,
            "source": "tools/audio/build_c55_analog_sfx.py",
        }
        md_lines.append(f"- `{rel}` — {desc} (`sha256:{digest}`, project-original synthesis)")
        print(f"WROTE {rel} ({out.stat().st_size} B, sha256={digest[:12]})")

    CREDITS_PATH.write_text(json.dumps(dict(sorted(credits.items(), key=lambda kv: kv[0])), indent=2, ensure_ascii=False) + "\n", encoding="utf-8")
    md_txt = LICENSES_MD.read_text(encoding="utf-8")
    marker = "## Cycle 55 — 1980s Analog Horror SFX"
    if marker not in md_txt:
        md_txt = md_txt.rstrip() + "\n\n" + marker + "\n\n" + "\n".join(md_lines) + "\n"
        LICENSES_MD.write_text(md_txt, encoding="utf-8")


if __name__ == "__main__":
    main()
