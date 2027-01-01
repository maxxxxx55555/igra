#!/usr/bin/env python3
"""Synthesises the three voices of the starukha: mono 48 kHz Ogg, peak at or under -1.5 dBFS, credited with their hashes.

python tools/audio/build_starukha_sfx.py            writes the cues, real_asset_credits.json and LICENSES_REAL_AUDIO.md
python tools/audio/build_starukha_sfx.py --check    measures what is on disk
"""
import json
import re
import subprocess
import sys

import numpy as np
from scipy.signal import butter, lfilter, sosfilt

from build_c55_analog_sfx import CREDITS_PATH, LICENSES_MD, OUT_DIR, REPO, SR, encode_sfx, sha256_file

MARKER = "## Cycle 57 — Starukha"


def band(sig, low, high, order=2):
    return sosfilt(butter(order, [low, high], "bandpass", fs=SR, output="sos"), sig)


def formant(sig, freq, width):
    """One resonance of a throat."""
    r = np.exp(-np.pi * width / SR)
    return lfilter([1.0 - r], [1.0, -2.0 * r * np.cos(2 * np.pi * freq / SR), r * r], sig)


def curve(points, n):
    """Straight lines between (second, level)."""
    return np.interp(np.arange(n) / SR, *zip(*points))


def drag(rng):
    """Wet wool hauled over asphalt, and the nails of the hand that hauls it."""
    n = int(1.05 * SR)
    t = np.arange(n) / SR
    noise = rng.standard_normal(n)
    grain = np.clip(band(rng.standard_normal(n), 9, 38), -1, None)
    grain = 0.55 + 0.45 * grain / np.abs(grain).max()
    cloth = band(noise, 130, 760) * curve([(0, 0), (0.10, 0.8), (0.38, 1.0), (0.70, 0.45), (1.05, 0)], n) * grain
    slop = formant(noise, 310, 60) * np.clip(np.sin(2 * np.pi * 3.1 * t + 0.6), 0, 1) ** 3 * curve([(0, 0), (0.2, 1), (0.9, 0)], n)
    out = cloth / np.abs(cloth).max() + 0.5 * slop / np.abs(slop).max()
    for start, pitch in ((0.06, 2350), (0.085, 2900), (0.118, 3350), (0.15, 2600)):  # four nails, one after the other
        m = int(0.34 * SR)
        k = np.arange(m) / SR
        stick = np.sign(np.sin(2 * np.pi * np.cumsum(118 - 90 * k + 9 * rng.standard_normal(m)) / SR))
        nail = formant(np.diff(stick, prepend=0) + 0.05 * rng.standard_normal(m), pitch, 170) * np.exp(-k * 8.5) * np.minimum(1, k / 0.012)
        at = int(start * SR)
        out[at:at + m] += 0.34 * nail / np.abs(nail).max()
    return out


def tell(rng):
    """A dry whisper with a rattle under it, three syllables that are no word, and the teeth closing."""
    n = int(0.86 * SR)
    k = np.arange(n) / SR
    rate = np.interp(k, [0, 0.35, 0.86], [34, 47, 23]) * (1 + 0.10 * band(rng.standard_normal(n), 4, 14))
    beat = np.diff(np.floor(np.cumsum(rate) / SR), prepend=0) * rng.uniform(0.6, 1.0, n)
    air = rng.standard_normal(n)
    out = np.zeros(n)
    for freq, width, level, glide in ((520, 90, 1.0, 1.0), (1480, 140, 0.8, 1.2), (2750, 230, 0.55, 0.9), (4300, 420, 0.25, 1.0)):
        early, late = formant(air * 0.16 + beat * 5.0, freq, width), formant(air * 0.16 + beat * 5.0, freq * glide, width)
        voice = early * (1 - k / k[-1]) + late * k / k[-1]
        out += level * voice / np.abs(voice).max()
    out *= curve([(0, 0), (0.03, 0.9), (0.17, 0.75), (0.21, 0.15), (0.26, 1.0), (0.43, 0.8), (0.47, 0.2), (0.52, 0.9), (0.72, 0.35), (0.86, 0)], n)
    for at in (0.735, 0.775, 0.805):
        i, m = int(at * SR), int(0.018 * SR)
        click = formant(rng.standard_normal(m) * np.exp(-np.arange(m) / 60.0), 2100, 260)
        out[i:i + m] += 0.9 * click / np.abs(click).max()
    return out


def hurt(rng):
    """Breath let out between the teeth, with the throat closing behind it."""
    n = int(0.58 * SR)
    air = rng.standard_normal(n)
    hiss = band(air, 2300, 7200) * curve([(0, 0), (0.008, 1), (0.10, 0.75), (0.34, 0.32), (0.58, 0)], n)
    throat = formant(air, 760, 120) + formant(air, 1250, 150)
    throat *= curve([(0, 0), (0.02, 1), (0.16, 0.5), (0.40, 0)], n) * (0.6 + 0.4 * np.sin(2 * np.pi * np.cumsum(np.linspace(63, 31, n)) / SR))
    return hiss / np.abs(hiss).max() + 0.85 * throat / np.abs(throat).max()


CUES = {
    "mon_starukha_drag": (drag, "wet fabric dragged over asphalt with a fingernail scrape"),
    "mon_starukha_tell": (tell, "dry rasping whisper and chatter, the warning before the chase"),
    "mon_starukha_hit": (hurt, "pained hiss"),
}


def check():
    credits = json.loads(CREDITS_PATH.read_text(encoding="utf-8"))
    for name in CUES:
        path = OUT_DIR / (name + ".ogg")
        raw = subprocess.run(["ffmpeg", "-hide_banner", "-loglevel", "error", "-i", str(path), "-f", "f32le", "-"], capture_output=True, check=True).stdout
        info = subprocess.run(["ffprobe", "-v", "error", "-show_entries", "stream=channels,sample_rate", "-of", "csv=p=0", str(path)], capture_output=True, check=True, text=True).stdout.strip()
        peak = 20 * np.log10(np.abs(np.frombuffer(raw, np.float32)).max())
        print(f"{name}: {info}, {len(raw) / 4 / SR:.2f} s, peak {peak:.2f} dBFS, {path.stat().st_size} B")
        assert info == "48000,1" and peak <= -1.5
        assert credits[path.relative_to(REPO).as_posix()]["sha256"] == sha256_file(path), "credited under another hash"
        assert name != "mon_starukha_tell" or len(raw) / 4 / SR >= 0.4, "too short for a warning"


def rewrite(path, text):
    """In the line ends the file already has."""
    ends = "\r\n" if b"\r\n" in path.read_bytes() else "\n"
    path.write_text(text, encoding="utf-8", newline=ends)


def main():
    credits = json.loads(CREDITS_PATH.read_text(encoding="utf-8"))
    lines = []
    for seed, (name, (make, what)) in enumerate(CUES.items()):
        path = OUT_DIR / (name + ".ogg")
        encode_sfx(make(np.random.default_rng(1957 + seed)), path)
        rel, digest = path.relative_to(REPO).as_posix(), sha256_file(path)
        credits[rel] = {
            "author": "Last Streetlight project",
            "license": "Project original procedural SFX (100% cleared)",
            "modifications": f"Cycle 57 starukha: {what}; synthesised, mono 48 kHz Ogg Vorbis 64k (-3.5 dBFS peak).",
            "sha256": digest,
            "source": "tools/audio/build_starukha_sfx.py",
        }
        lines.append(f"- `{rel}` — Last Streetlight project (project-original synthesis, `tools/audio/build_starukha_sfx.py`) — {what} (`sha256:{digest}`)")
    rewrite(CREDITS_PATH, json.dumps(dict(sorted(credits.items())), indent=2, ensure_ascii=False) + "\n")
    text = re.sub(rf"\n*{MARKER}\n.*?(?=\n## |\Z)", "", LICENSES_MD.read_text(encoding="utf-8"), flags=re.S).rstrip()
    rewrite(LICENSES_MD, text + f"\n\n{MARKER}\n\n" + "\n".join(lines) + "\n")


if __name__ == "__main__":
    if "--check" not in sys.argv:
        main()
    check()
