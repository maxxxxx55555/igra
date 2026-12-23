# Build labeled contact sheets from a full_gallery_capture directory.
import argparse
from pathlib import Path

from PIL import Image, ImageDraw, ImageFont

DISTRICTS = (
    "suburbs", "residential", "park", "school", "hospital", "gas_station",
    "police", "warehouses", "industrial", "substation", "power_station",
)
SCREENS = ("inventory", "workbench", "codex", "achievements", "death", "ending")


def build(folder: Path, names: list[str], columns: int, target: str, *,
          raw: bool = False, lift: bool = False) -> None:
    if raw and lift:
        raise ValueError("Raw captures cannot be lifted")
    width, height = (1280, 720) if raw else (480, 270)
    label = 36
    rows = (len(names) + columns - 1) // columns
    sheet = Image.new("RGB", (columns * width, rows * (height + label)), "#17191e")
    draw = ImageDraw.Draw(sheet)
    for face in ("DejaVuSans.ttf", "arial.ttf"):
        try:
            font = ImageFont.truetype(face, 17)
            break
        except OSError:
            continue
    else:
        font = ImageFont.load_default()
    for index, name in enumerate(names):
        x, y = index % columns * width, index // columns * (height + label)
        with Image.open(folder / name) as frame:
            if frame.size != (1280, 720) or not frame.convert("RGB").getbbox():
                raise ValueError(f"Invalid gallery frame: {name}")
            # Keep raw RGB pixels at native resolution, with labels outside the image.
            thumb = frame if raw else frame.resize((width, height), Image.Resampling.LANCZOS)
            if lift:
                # Use the same shadow lift for every district, preserving black and white.
                thumb = thumb.convert("RGB").point(lambda value: round((255 * value) ** 0.5))
            sheet.paste(thumb, (x, y))
        caption = name + ("  /  LIFTED (gamma 2.0)" if lift else "")
        draw.text((x + 12, y + height + 8), caption, font=font, fill="#f6efe0")
    if lift:
        # Use the spare twelfth cell to distinguish inspection thumbnails from raw captures.
        origin = ((columns - 1) * width + 24, (rows - 1) * (height + label) + 100)
        draw.multiline_text(origin, "STREETS  /  Stage 2\nThumbnail gamma 2.0\nOriginal PNGs retain in-game lighting.",
                            font=font, fill="#f6efe0", spacing=10)
    sheet.save(folder / target)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description="Build gallery contact sheets")
    parser.add_argument("directory", type=Path)
    root = parser.parse_args().directory
    stems = [f"{i:02d}_{d}" for i, d in enumerate(DISTRICTS, 1)]
    build(root, [f"{stem}.png" for stem in stems], 4, "sheet_11_districts.png")
    build(root, [f"sec_{s}.png" for s in SCREENS], 3, "sheet_secondary_screens.png")
    lit = [f"{stem}_lit.png" for stem in stems]
    if any((root / name).exists() for name in lit):
        build(root, lit, 4, "sheet_11_districts_lit_raw.png", raw=True)
        build(root, lit, 4, "sheet_11_districts_lit.png", lift=True)
