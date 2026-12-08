#!/usr/bin/env python3
"""Crop, grade, and validate artwork before publishing PNGs to a checkout."""

import argparse
import gc
import hashlib
import json
import os
import shutil
from pathlib import Path

from PIL import Image, ImageOps, ImageStat

STYLE_LOCK = {
    "palette": ("#0b0d10", "#14181e", "#d99b38", "#d96b38"),
    "mean_luma_bounds": (12.0, 95.0),
    "mode": "RGB",
    "min_ahash_hamming": 8,
}
FEATURE_GRAPHIC = Path("store/feature_graphic_1024x500.png")
CARDS = Path("content/cards")
ACTIVE_CARDS = Path("assets/textures/cards")
SUBURBS = CARDS / "suburbs.png"
SUBURBS_TWIN = CARDS / "twins/suburbs.png"
SUBURBS_VARIANTS = {
    SUBURBS,
    SUBURBS_TWIN,
    ACTIVE_CARDS / "card_suburbs_512.webp",
    ACTIVE_CARDS / "card_suburbs_locked_512.webp",
}
CARD_EXTENSIONS = {".png", ".jpg", ".jpeg", ".webp"}


def mean_luma(image):
    return ImageStat.Stat(image.convert("L")).mean[0]


def grade(source, size):
    with Image.open(source) as original:
        oriented = ImageOps.exif_transpose(original).convert("RGBA")
        background = Image.new("RGBA", oriented.size, STYLE_LOCK["palette"][0])
        rgb = Image.alpha_composite(background, oriented).convert("RGB")

    cropped = ImageOps.fit(rgb, size, method=Image.Resampling.LANCZOS)
    shadow, midtone, amber, orange = STYLE_LOCK["palette"]
    grayscale = cropped.convert("L")
    tint = ImageOps.colorize(grayscale, shadow, amber, midtone, midpoint=64)
    warm = ImageOps.colorize(grayscale, shadow, orange)
    graded = Image.blend(cropped, Image.blend(tint, warm, 0.25), 0.18)

    lower, upper = STYLE_LOCK["mean_luma_bounds"]
    luma = mean_luma(graded)
    if luma < lower:
        color, target = midtone, lower + 2
    elif luma > upper:
        color, target = shadow, upper - 2
    else:
        return graded
    background = Image.new(STYLE_LOCK["mode"], graded.size, color)
    weight = (target - luma) / (mean_luma(background) - luma)
    return Image.blend(graded, background, weight)


def average_hash(image):
    tiny = image.convert("L").resize((8, 8), Image.Resampling.LANCZOS)
    pixels = tiny.tobytes()
    total = sum(pixels)
    value = 0
    for pixel in pixels:
        value = (value << 1) | (pixel * 64 > total)
    return value


def peer_hashes(repo):
    peers = {}
    for folder in (repo / CARDS, repo / SUBURBS_TWIN.parent, repo / ACTIVE_CARDS):
        if folder.resolve() != folder:
            raise ValueError(f"Peer directory resolves outside its checkout path: {folder}")
        if not folder.exists():
            continue
        for path in sorted(folder.iterdir()):
            relative = path.relative_to(repo)
            if relative in SUBURBS_VARIANTS or path.suffix.lower() not in CARD_EXTENSIONS:
                continue
            if path.resolve() != path or not path.is_file():
                raise ValueError(f"Peer card must be a regular file: {relative}")
            with Image.open(path) as image:
                peers[relative.as_posix()] = average_hash(ImageOps.exif_transpose(image))
    residential = (CARDS / "residential.png", ACTIVE_CARDS / "card_residential_512.webp")
    if not any(path.as_posix() in peers for path in residential):
        raise ValueError("Residential peer card is required for the suburbs comparison")
    return peers


def stage_output(stage, relative, source, size, peers=None):
    # The portrait and twin share a filename, so keep their own staging folders.
    path = stage / relative
    path.parent.mkdir(parents=True, exist_ok=True)
    result = grade(source, size)
    result.save(path, format="PNG", compress_level=9)

    with Image.open(path) as output:
        luma = mean_luma(output)
        lower, upper = STYLE_LOCK["mean_luma_bounds"]
        if (
            output.size != size
            or output.mode != STYLE_LOCK["mode"]
            or "transparency" in output.info
            or not lower <= luma <= upper
        ):
            raise ValueError(f"Output failed the style lock: {relative.as_posix()}")

        metrics = {
            "mode": output.mode,
            "size": output.size,
            "mean_luma": round(luma, 6),
            "sha256": hashlib.sha256(path.read_bytes()).hexdigest(),
        }
        if peers is not None:
            output_hash = average_hash(output)
            distances = {
                name: (output_hash ^ peer_hash).bit_count()
                for name, peer_hash in peers.items()
            }
            minimum = STYLE_LOCK["min_ahash_hamming"]
            for name, distance in distances.items():
                if distance < minimum:
                    raise ValueError(
                        f"{relative.as_posix()} differs from {name} by only "
                        f"{distance} aHash bits (minimum {minimum})"
                    )
            metrics["ahash_hamming"] = distances
    return metrics


def publish(repo, stage, outputs, rollback_errors):
    replaced = []
    created_dirs = []
    try:
        for index, relative in enumerate(outputs):
            target = repo / relative
            if target.resolve() != target:
                raise ValueError(f"Output resolves outside its checkout path: {relative}")
            if not target.parent.exists():
                # Parent creation can span store/ or content/cards/twins/.
                for parent in reversed(target.parents):
                    if not parent.exists():
                        parent.mkdir()
                        created_dirs.append(parent)
            backup = None
            if target.exists():
                backup = stage / f"original-{index}.png"
                shutil.copy2(target, backup)
            os.replace(stage / relative, target)
            replaced.append((target, backup))
    except BaseException:
        for target, backup in reversed(replaced):
            try:
                if backup is None:
                    target.unlink()
                else:
                    os.replace(backup, target)
            except OSError as error:
                rollback_errors.append(str(error))
        for parent in reversed(created_dirs):
            try:
                parent.rmdir()
            except OSError as error:
                rollback_errors.append(str(error))
        raise


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--repo", required=True, type=Path)
    parser.add_argument("--feature-graphic", type=Path)
    parser.add_argument("--suburbs-card", type=Path)
    args = parser.parse_args()
    if args.feature_graphic is None and args.suburbs_card is None:
        parser.error("provide --feature-graphic, --suburbs-card, or both")

    report = {"outputs": {}, "temp_leftovers": 0}
    stage = None
    rollback_errors = []
    try:
        repo = args.repo.resolve(strict=True)
        pending = repo / ".nano-banana-ingest"
        pending.mkdir()
        stage = pending
        if args.feature_graphic is not None:
            report["outputs"][FEATURE_GRAPHIC] = stage_output(
                stage, FEATURE_GRAPHIC, args.feature_graphic, (1024, 500)
            )
        if args.suburbs_card is not None:
            peers = peer_hashes(repo)
            report["outputs"][SUBURBS] = stage_output(
                stage, SUBURBS, args.suburbs_card, (1024, 1536), peers
            )
            report["outputs"][SUBURBS_TWIN] = stage_output(
                stage, SUBURBS_TWIN, args.suburbs_card, (512, 512), peers
            )
        publish(repo, stage, report["outputs"], rollback_errors)
    except (OSError, ValueError, Image.DecompressionBombError) as error:
        report["error"] = str(error)
    finally:
        gc.collect()
        if stage is not None:
            if rollback_errors:
                report["rollback_errors"] = rollback_errors
            else:
                try:
                    shutil.rmtree(stage)
                except OSError as error:
                    report["cleanup_error"] = str(error)
            report["temp_leftovers"] = int(stage.exists())
        report["outputs"] = {
            path.as_posix(): metrics for path, metrics in report["outputs"].items()
        }
        print(json.dumps(report, sort_keys=True))
    return int("error" in report or report["temp_leftovers"] != 0)


if __name__ == "__main__":
    raise SystemExit(main())
