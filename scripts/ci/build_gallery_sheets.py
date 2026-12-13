"""Build two labeled contact sheets from a full_gallery_capture directory."""
import argparse
from pathlib import Path

from PIL import Image, ImageDraw, ImageFont

DISTRICTS = (
    "suburbs", "residential", "park", "school", "hospital", "gas_station",
    "police", "warehouses", "industrial", "substation", "power_station",
)
SCREENS = ("inventory", "workbench", "codex", "achievements", "death", "ending")


def build(folder: Path, names: list[str], columns: int, target: str) -> None:
    width, height, label = 480, 270, 36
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
            sheet.paste(frame.resize((width, height), Image.Resampling.LANCZOS), (x, y))
        draw.text((x + 12, y + height + 8), name, font=font, fill="#f6efe0")
    sheet.save(folder / target)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("directory", type=Path)
    root = parser.parse_args().directory
    build(root, [f"{i:02d}_{d}.png" for i, d in enumerate(DISTRICTS, 1)],
          4, "sheet_11_districts.png")
    build(root, [f"sec_{s}.png" for s in SCREENS], 3, "sheet_secondary_screens.png")
