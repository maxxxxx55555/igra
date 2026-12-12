#!/usr/bin/env python3
"""Audit Vorbis assets or replace validated encodes with --repo . --apply.

Requires numpy, soundfile and ffmpeg with libvorbis. Use a fixed toolchain
for byte reproducibility. Run before Godot import and integrity generation.
"""
import argparse
import io
import os
import re
from pathlib import Path
import struct
import subprocess
import tempfile

import numpy as np
import soundfile as sf

PEAK = 10 ** (-1.8 / 20)
SEAM = 0.032
TAG = "android-footprint-v1"


def profile(relative):
    """Return channels, Vorbis quality and loop policy."""
    group = relative.parts[0]
    if "district_details" in relative.parts:
        return 1, 2.5, True
    if group in {"music", "ending_music", "jingles"} or relative.stem.startswith("mus_"):
        return 2, 3.2, True
    if group in {"ambience", "ambient"} or relative.stem.startswith("amb_"):
        return 2, 3.0, True
    return 1, 3.0, "loop" in relative.stem


def levels(samples):
    if not len(samples) or not np.isfinite(samples).all():
        raise ValueError("Invalid audio samples")
    return float(np.abs(samples).max()), float(np.abs(samples[0] - samples[-1]).max())


def playback_levels(raw, samples):
    # Check both native channels and the release gate's 48 kHz mono render.
    pcm = subprocess.run([
        "ffmpeg", "-v", "error", "-i", "pipe:0", "-ac", "1", "-ar", "48000",
        "-f", "f32le", "pipe:1",
    ], input=raw, stdout=subprocess.PIPE, check=True).stdout
    mono = np.frombuffer(pcm, dtype="<f4")
    peak, seam = levels(samples)
    mono_peak, mono_seam = levels(mono)
    return max(peak, mono_peak), max(seam, mono_seam)


def bed_gain(raw):
    result = subprocess.run([
        "ffmpeg", "-hide_banner", "-nostats", "-i", "pipe:0",
        "-af", "ebur128=peak=true", "-f", "null", "-",
    ], input=raw, stderr=subprocess.PIPE, check=True)
    loudness = float(re.findall(rb"I:\s*(-?[0-9.]+)\s*LUFS", result.stderr)[-1])
    return 10 ** ((-22 - loudness) / 20) if loudness > -20.5 else 1.0


def smooth_wrap(samples, rate):
    # Pair samples equidistant from the wrap. Both ends meet at pi/4,
    # keeping the sample count and all existing loop timing intact.
    n = min(round(rate * 0.060), len(samples) // 2)
    if not n:
        return
    head = samples[:n]
    tail = samples[:-n-1:-1]
    angle = np.linspace(np.pi / 4, 0, n, dtype=np.float32)[:, None]
    a, b = np.cos(angle), np.sin(angle)
    head[:], tail[:] = a * head + b * tail, b * head + a * tail
    taper = np.linspace(0, 1, min(n, round(rate * 0.008)), dtype=np.float32)[:, None]
    head[:len(taper)] *= taper
    tail[:len(taper)] *= taper


def encode(samples, rate, quality):
    return subprocess.run([
        "ffmpeg", "-v", "error", "-f", "f32le", "-ar", str(rate),
        "-ac", str(samples.shape[1]), "-i", "pipe:0", "-map_metadata", "-1",
        "-c:a", "libvorbis", "-q:a", str(quality), "-bitexact",
        "-metadata", f"comment={TAG}", "-f", "ogg", "pipe:1",
    ], input=samples.astype("<f4", copy=False).tobytes(),
        stdout=subprocess.PIPE, check=True).stdout


def optimize(path, root):
    channels, quality, loop = profile(path.relative_to(root))
    sidecar = path.with_suffix(".ogg.import")
    if sidecar.exists() and "loop=true" in sidecar.read_text().splitlines():
        loop = True
    raw = path.read_bytes()
    samples, rate = sf.read(io.BytesIO(raw), dtype="float32", always_2d=True)
    peak, seam = playback_levels(raw, samples)
    gain = bed_gain(raw) if path.parent.name in {"districts", "weather"} else 1.0
    repair = gain < 1 or peak > PEAK or (loop and seam > SEAM)

    # Ignore header overhead on short effects. Many shipped tracks are
    # already low-rate mono masters. Upmixing those would only add bytes.
    header = raw.index(b"\x01vorbis")
    nominal = struct.unpack_from("<i", raw, header + 20)[0]
    budget = {2.5: 74000, 3.0: 80000, 3.2: 83000}[quality]
    if channels == 2 and samples.shape[1] == 2:
        budget = 112000 if quality == 3.0 else 116000
    if not repair and (TAG.encode() in raw or 0 < nominal <= budget):
        return None

    if channels == 1:
        samples = samples.mean(axis=1, keepdims=True)
    elif samples.shape[1] == 1:
        samples = samples.repeat(2, axis=1)
    elif samples.shape[1] != channels:
        raise ValueError(f"Unsupported channel layout in {path}")

    samples *= gain
    smoothed = False
    for _ in range(5):
        if loop and seam > SEAM and not smoothed:
            smooth_wrap(samples, rate)
            smoothed = True
            peak, _ = levels(samples)
        if peak > PEAK:
            samples *= 0.98 * PEAK / peak
        candidate = encode(samples, rate, quality)
        decoded, hz = sf.read(io.BytesIO(candidate), dtype="float32", always_2d=True)
        if hz != rate or decoded.shape != samples.shape:
            raise ValueError(f"Stream timing or layout changed in {path}")
        peak, seam = playback_levels(candidate, decoded)
        if peak <= PEAK and (not loop or seam <= SEAM):
            if repair or len(candidate) < len(raw) * 0.95:
                return candidate
            return None
    raise ValueError(f"Unsafe encode for {path}: peak={peak}, seam={seam}")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--repo", type=Path, default=Path("."))
    parser.add_argument("--apply", action="store_true")
    args = parser.parse_args()
    root = args.repo.resolve(strict=True) / "assets/audio"
    if not root.is_dir():
        parser.error(f"Missing {root}")
    changes = {}
    saved = 0
    checked = 0
    for path in sorted(root.rglob("*.ogg")):
        if any(part.startswith(("_", ".")) for part in path.relative_to(root).parts):
            continue
        if path.resolve() != path:
            raise ValueError(f"Unexpected audio symlink: {path}")
        checked += 1
        candidate = optimize(path, root)
        if candidate is not None:
            changes[path] = candidate
            saved += path.stat().st_size - len(candidate)

    # Validate the entire batch before replacing any source.
    if args.apply:
        for path, data in changes.items():
            with tempfile.TemporaryDirectory(dir=path.parent) as tmp:
                staged = Path(tmp) / path.name
                staged.write_bytes(data)
                staged.chmod(path.stat().st_mode & 0o777)
                os.replace(staged, path)
    print(f"apply={args.apply} checked={checked} changes={len(changes)} saved_MiB={saved / 2**20:.4f}")


if __name__ == "__main__":
    main()
