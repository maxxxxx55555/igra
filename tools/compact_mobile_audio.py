"""Repack long mobile beds at 48 kHz, retaining the stereo stings and finale.

Run python tools/compact_mobile_audio.py [--apply] before the Godot import.
Uses the real asset importer's attribution, delivery and transactional install
checks and the mobile optimizer's decoded metrics. Never shorten a track.
"""
import argparse
from concurrent.futures import ThreadPoolExecutor
import json
from pathlib import Path
import tempfile

import import_real_assets_pack as pack
import optimize_mobile_media as media


def encode(job):
    rel, scratch = job
    src = pack.ROOT / rel
    dst = scratch / rel
    dst.parent.mkdir(parents=True, exist_ok=True)
    folder = dst.with_suffix("")
    folder.mkdir()
    # Fold before computing gain. Channels in these ambient recordings have
    # different phase relationships, so a fixed compensation clips some beds.
    # The 48 kHz source beds have <0.06% of their power above 12 kHz.
    # Keep the original sample clock and spend the bits below that band.
    gain, ceiling = 0.0, -3.0
    for _ in range(5):
        filters = ("aformat=channel_layouts=mono,areverse,afade=d=0.012:curve=qsin,"
                   f"areverse,afade=d=0.012:curve=qsin,volume={gain}dB,"
                   f"alimiter=limit={10 ** (ceiling / 20)}:level=false:latency=true,asetpts=N/SR/TB")
        pack.ffmpeg(src, "-af", filters, "-c:a", "libvorbis", "-q:a", "0", "-cutoff", "12000",
                    "-fflags", "+bitexact", "-map_metadata", "-1", "-y", str(dst))
        stats = pack.measure(dst)
        if abs(stats[0] + 18.5) <= .15 and stats[1] <= -1.9:
            break
        gain += -18.5 - stats[0]
        ceiling -= max(0, stats[1] + 2.2)
    pack.verify_audio(dst, folder, stats)
    if pack.vorbis_loop_frames(src) != pack.vorbis_loop_frames(dst):
        raise ValueError(f"Timing changed for {rel}")
    row = media.optimize_audio_file(scratch, dst, apply_changes=False, rename_map={})
    if not row["pass"]:
        raise ValueError(row)
    return rel, dst, row


def stage(scratch):
    credits = pack.read_json(pack.ROOT / pack.CREDITS)
    manifest = pack.read_json(pack.ROOT / pack.MEDIA_MANIFEST)
    rows = {row["file"]: row for row in manifest["audio"]}
    jobs = []
    for group in ("music", "ambience/districts", "ambience/weather"):
        for src in sorted((pack.ROOT / pack.AUDIO / group).glob("*.ogg")):
            rel = src.relative_to(pack.ROOT)
            key = rel.as_posix()
            if (src.resolve() != src or pack.digest(src) != credits[key]["sha256"]
                    or rows[key]["sha256"] != credits[key]["sha256"]):
                raise ValueError(f"Unverified master {rel}")
            if src.stem.startswith("cue_") or src.stem == "rain_loop":
                continue
            seconds, _ = pack._ogg_duration_seconds(src)
            if 15 <= seconds <= 95 and src.stat().st_size > seconds * 7400:
                jobs.append((rel, scratch))

    pending = {}
    saved = 0
    with ThreadPoolExecutor(max_workers=3) as pool:
        for rel, dst, row in pool.map(encode, jobs):
            delta = (pack.ROOT / rel).stat().st_size - dst.stat().st_size
            if delta > 0:
                pending[rel] = dst
                saved += delta
                credits[row["file"]]["sha256"] = row["sha256"]
                rows[row["file"]].update(row)

    print(f"Tracks: {len(pending)}, savings: {saved:,} B ({saved / 2**20:.3f} MiB)")
    if pending:
        total = sum(r["after_kb"] for r in manifest["audio"] + manifest["textures"])
        manifest["summary"]["total_media_mb"] = round(total / 1024, 2)
        for rel, obj in ((pack.CREDITS, credits), (pack.MEDIA_MANIFEST, manifest)):
            staged = scratch / rel.name
            staged.write_text(json.dumps(obj, indent=2, ensure_ascii=rel == pack.CREDITS) + "\n", encoding="utf-8")
            pending[rel] = staged
    return pending


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--apply", action="store_true")
    args = parser.parse_args()
    cache = pack.ROOT / ".godot"
    cache.mkdir(exist_ok=True)
    with tempfile.TemporaryDirectory(dir=cache) as temp:
        changes = stage(Path(temp))
        pack.check_budget(changes)
        if args.apply:
            pack.install(changes, Path(temp))
