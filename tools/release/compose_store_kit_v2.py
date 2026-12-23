"""Build paired Play galleries from ordered, locale-specific gameplay captures."""
import argparse
import hashlib
from pathlib import Path
import re
import shutil
import subprocess
import tempfile

from PIL import Image, ImageDraw, ImageFont, ImageOps

ROOT = Path(__file__).resolve().parents[2]
DESKTOP = Path.home() / "Desktop/TLS_v2_release_out"
ART = DESKTOP / "store_art_final"
MUSIC = ROOT / "assets/audio/menu_canon/mus_nocturnal_lantern_loop.ogg"
HEADER = 140
FRAME = (136, 147, 1784, 1074)  # exclusive right/bottom, exactly 16:9
BRASS = "#d99b38"
TITLE = "LAST STREETLIGHT"
COPY = {
    "ru": ("Верните свет городу", "Найдите детали реле. Почините щиток. Зажгите фонари."),
    "en": ("Bring back the light", "Find the relay parts. Repair the panel. Relight the streets."),
}
SLIDE_ORDER = [
    "gameplay_twilight_flashlight_on",
    "gameplay_lit",
    "map_city",
    "shop_upgrades",
    "map_district",
    "gameplay_twilight_flashlight_off",
    "onboarding",
    "main_menu",
    "settings_graphics",
]
SLIDE_COPY = {
    "gameplay_twilight_flashlight_on": {
        "ru": ("Луч в темноте", "Фонарик держит монстров на расстоянии и раскрывает путь."),
        "en": ("Beam in the dark", "Your flashlight keeps creatures at bay and lights the way."),
    },
    "gameplay_lit": {
        "ru": ("Верните свет городу", "Найдите детали реле, почините щиток и зажгите квартал."),
        "en": ("Bring back the light", "Find relay parts, repair the panel, and relight the block."),
    },
    "map_city": {
        "ru": ("11 округов города", "Соединяйте подстанции и оживляйте квартал за кварталом."),
        "en": ("11 city districts", "Reconnect substations and restore neighbourhoods one by one."),
    },
    "shop_upgrades": {
        "ru": ("Тактическая экипировка", "Усиливайте луч, аккумулятор и вместимость рюкзака."),
        "en": ("Tactical gear upgrades", "Upgrade beam power, battery life, and pack capacity."),
    },
    "map_district": {
        "ru": ("Чертёж в реальном времени", "На карте видны только освещённые вами улицы и здания."),
        "en": ("Fog-of-war blueprint", "Only the streets and blocks you relight appear on the survey."),
    },
    "gameplay_twilight_flashlight_off": {
        "ru": ("Затаитесь во тьме", "Гасите свет, чтобы сэкономить заряд и не выдать себя."),
        "en": ("Hide in the darkness", "Cut your beam to save battery and slip past patrols."),
    },
    "onboarding": {
        "ru": ("Первые шаги в темноте", "Освойте управление и научитесь пользоваться фонариком."),
        "en": ("First steps in the dark", "Learn to move, aim your flashlight, and find your way."),
    },
    "main_menu": {
        "ru": ("Ежедневные задания и серии", "5 концовок, Новая игра+ и ежедневные испытания."),
        "en": ("Daily challenges & streaks", "5 endings, New Game+, and curated daily objectives."),
    },
    "settings_graphics": {
        "ru": ("Настройте игру под себя", "Выберите качество графики, масштаб рендера и параметры доступности."),
        "en": ("Play your way", "Choose a graphics profile, adjust render scale, and explore accessibility settings."),
    },
}


def has_cyrillic(font):
    masks = [font.getmask(c, mode="L") for c in "АЯаяЁё"]
    missing = font.getmask("\U0010ffff", mode="L")
    bitmaps = {(m.size, bytes(m)) for m in masks if m.getbbox()}
    return len(bitmaps) == 6 and (missing.size, bytes(missing)) not in bitmaps


def font_path():
    fonts = ROOT / "assets/fonts"
    candidates = sorted(p for p in fonts.rglob("*") if p.suffix.lower() in {".ttf", ".otf"})
    candidates.extend(Path(r"C:\Windows\Fonts") / name for name in
                      ("segoeuib.ttf", "segoeui.ttf", "arialbd.ttf", "bahnschrift.ttf", "calibri.ttf"))
    candidates.append(Path("/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf"))
    for path in candidates:
        if path.is_file():
            try:
                if has_cyrillic(ImageFont.truetype(str(path), 48)):
                    return path
            except OSError:
                continue
    raise RuntimeError("Install a Cyrillic TrueType/OpenType font (АЯаяЁё failed).")


def line(draw, path, text, bounds, size, color, weight=400):
    """Fit the ink, including overhangs and Cyrillic accents, inside an exclusive box."""
    x, y, right, bottom = bounds
    for points in range(size, 11, -1):
        font = ImageFont.truetype(str(path), points)
        if Path(path).name == "RobotoCondensed-Full-VF.ttf":
            font.set_variation_by_axes([weight])
        l, t, r, b = draw.textbbox((0, 0), text, font=font, anchor="lt")
        if r - l <= right - x and b - t <= bottom - y:
            draw.text((x - l, y - t), text, font=font, fill=color, anchor="lt")
            return x + r - l
    raise ValueError(f"Text does not fit {bounds}: {text}")


def slide(shot, lang, font, caption=None, page=None):
    canvas = Image.new("RGB", (1920, 1080), "#05070a")
    draw = ImageDraw.Draw(canvas)
    # Let the sodium wash fall away down the rails, outside the capture.
    for y in range(HEADER, canvas.height):
        glow = (1 - (y - HEADER) / (canvas.height - HEADER)) ** 3
        draw.line((0, y, canvas.width - 1, y), fill=(5 + round(34 * glow), 7 + round(17 * glow), 10 + round(5 * glow)))
    for x in range(canvas.width):
        warm = max(0.0, 1.0 - abs(x - 110) / 1420) ** 2
        draw.line((x, 0, x, HEADER - 1), fill=(8 + round(48 * warm), 12 + round(20 * warm), 17))
    draw.rectangle((108, 20, 113, 115), fill=BRASS)
    draw.rectangle((108, 20, 113, 48), fill="#ffda91")
    x, y, right, bottom = FRAME
    heading, subtitle = caption if caption is not None else COPY[lang]
    end = right - 172 if page else right
    line(draw, font, heading.upper(), (x, 17, end, 74), 58, "#fff3dc", 740)
    line(draw, font, subtitle, (x, 84, end, 123), 35, "#f6ce92", 460)
    if page:
        number, total = page
        draw.line((right - 146, 27, right - 146, 109), fill="#725338", width=2)
        line(draw, font, f"{number:02d} / {total:02d}", (right - 118, 34, right, 73), 38, "#ffda91", 640)
        for i in range(total):
            start = right - 118 + i * 118 // total
            stop = right - 118 + (i + 1) * 118 // total
            draw.line((start, 94, max(start, stop - 4), 94), fill=BRASS if i < number else "#514436", width=4)
    for i in range(1920):
        weight = min(1, i / 280, (1919 - i) / 280)
        draw.point((i, HEADER - 2), tuple(round(a + (b-a)*weight)
                                         for a, b in zip((8, 11, 16), (217, 155, 56))))
    draw.rectangle((x-1, y-1, right, bottom), outline="#705437")
    for u, dx in ((x-3, 1), (right+2, -1)):
        for v, dy in ((y-3, 1), (bottom+2, -1)):
            draw.line([(u+dx*46, v), (u, v), (u, v+dy*24)], fill=BRASS, width=2)
    # Paste last. Wider phone captures retain both edges, including HUD controls.
    fitted = ImageOps.contain(shot, (right-x, bottom-y), Image.Resampling.LANCZOS)
    canvas.paste(fitted, ((right+x-fitted.width)//2, (bottom+y-fitted.height)//2))
    return canvas


def feature(master, lang, font):
    image = ImageOps.fit(master, (1024, 500), Image.Resampling.LANCZOS, centering=(1, .5))
    draw = ImageDraw.Draw(image, "RGBA")
    # Keep the right third of the master untouched. A smooth shoulder prevents
    # a visible seam and gives both localized titles contrast on bright masters.
    for x in range(680):
        t = min(1.0, (680 - x) / 285)
        warm = max(0, 1 - x / 400) ** 2
        draw.line((x, 0, x, 499), fill=(8 + round(37 * warm), 12 + round(14 * warm), 17,
                                        round(230 * t * t * (3 - 2 * t))))
    display = ROOT / "assets/fonts/BebasNeue-Regular.ttf"
    display = display if display.is_file() else font
    draw.rectangle((58, 102, 64, 120), fill=BRASS)
    line(draw, font, "SURVIVAL HORROR" if lang == "en" else "ХОРРОР НА ВЫЖИВАНИЕ",
         (77, 100, 447, 126), 24, "#f0bd77", 670)
    first, last = TITLE.split(" ", 1)
    end = line(draw, display, first, (54, 147, 435, 220), 96, "#fff2db", 780)
    if end < 405:
        draw.line((end + 14, 211, 435, 211), fill=BRASS, width=2)
    line(draw, display, last, (54, 227, 448, 301), 99, "#fff2db", 780)
    line(draw, font, COPY[lang][0], (58, 332, 450, 385), 38, "#ffd491", 550)
    return image


def read(path):
    with Image.open(path) as image:
        return ImageOps.exif_transpose(image).convert("RGB")


def captures(folder, lang):
    rank = {stem: index for index, stem in enumerate(SLIDE_ORDER)}
    files = sorted(
        (p for p in folder.iterdir() if p.is_file()
         and p.suffix.lower() in {".png", ".jpg", ".jpeg", ".webp"}),
        key=lambda p: (rank.get(p.stem.casefold(), len(SLIDE_ORDER)), p.name.lower()),
    )
    other = "en" if lang == "ru" else "ru"
    for path in files:
        if re.search(rf"(^|[_. -]){other}([_. -]|$)", path.stem, re.I):
            raise ValueError(f"Wrong locale for {lang}: {path}")
    if not files:
        raise ValueError(f"No {lang} captures in {folder}")
    return files


def trailer(ffmpeg, folder, output, count):
    duration = 4 * count
    subprocess.run([
        ffmpeg, "-hide_banner", "-loglevel", "error", "-y",
        "-framerate", "1/4", "-start_number", "1", "-i", str(folder / "%02d.png"),
        "-stream_loop", "-1", "-i", str(MUSIC), "-t", str(duration),
        "-vf", "fps=30", "-c:v", "libx264", "-tune", "stillimage", "-pix_fmt", "yuv420p",
        "-af", f"afade=t=in:d=1,afade=t=out:st={duration-1.5}:d=1.5",
        "-c:a", "aac", "-b:a", "192k", "-movflags", "+faststart", str(output),
    ], check=True)


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__)
    for lang in COPY:
        parser.add_argument(f"--shots-{lang}", type=Path, required=True)
    parser.add_argument("--icon-master", type=Path, default=ART / "play_icon_master.jpg")
    parser.add_argument("--feature-master", type=Path, default=ART / "feature_graphic_master.jpg")
    output = parser.add_mutually_exclusive_group()
    output.add_argument("--out-dir", type=Path, help="Play upload kit (2–8 matching capture pairs)")
    output.add_argument("--out", type=Path, default=DESKTOP / "marketing_kit_v2")
    args = parser.parse_args(argv)
    if args.out_dir is not None:
        args.out = args.out_dir
    sources = {args.shots_ru.resolve(), args.shots_en.resolve()}
    if args.out.resolve() in sources:
        parser.error("Output must be separate from input captures")
    for lang in COPY:
        destination = (args.out / f"screenshots_{lang}").resolve()
        if destination in sources:
            parser.error("Output folders must be separate from input captures")
    if args.shots_ru.samefile(args.shots_en):
        parser.error("Supply separate RU and EN capture folders")
    ru, en = captures(args.shots_ru, "ru"), captures(args.shots_en, "en")
    if len(ru) != len(en):
        parser.error("RU and EN capture counts must match")
    if args.out_dir is not None:
        if not 2 <= len(ru) <= 8:
            parser.error("Play requires 2–8 capture pairs")
        if any(a.stem.casefold() != b.stem.casefold() for a, b in zip(ru, en)):
            parser.error("Use matching capture names in the RU and EN folders")
    font = font_path()
    ffmpeg = shutil.which("ffmpeg")
    args.out.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(dir=args.out) as tmp:
        stage = Path(tmp)
        icon = ImageOps.fit(read(args.icon_master), (512, 512), Image.Resampling.LANCZOS)
        icon.save(stage / "play_icon_512.png")
        webp = stage / "play_icon_512.webp"
        icon.save(webp, lossless=False, quality=90, method=6)
        if webp.stat().st_size > 60_000:
            raise ValueError("play_icon_512.webp exceeds 60,000 bytes at quality 90")
        master = read(args.feature_master)
        if master.width < 1024 or master.height < 500:
            parser.error("Feature master must be at least 1024×500")
        for lang in COPY:
            (stage / f"screenshots_{lang}").mkdir()
            feature(master, lang, font).save(stage / f"feature_graphic_{lang}_1024x500.png")
        seen = {}
        for number, pair in enumerate(zip(ru, en), 1):
            shots = [read(path) for path in pair]
            for lang, shot, source in zip(COPY, shots, pair):
                key = (shot.size, hashlib.sha256(shot.tobytes()).digest())
                if seen.setdefault(key, lang) != lang:
                    raise ValueError(f"Duplicate RU/EN capture: {source}")
                slide(shot, lang, font, SLIDE_COPY.get(source.stem.casefold(), {}).get(lang), (number, len(ru))).save(
                    stage / f"screenshots_{lang}/{number:02d}.png")
        for lang in COPY:
            folder = stage / f"screenshots_{lang}"
            movie = f"play_store_trailer_1080p_{lang}.mp4"
            if ffmpeg:
                trailer(ffmpeg, folder, stage / movie, len(ru))
        # Never mix a shorter gallery or a still-only build with stale exports.
        for lang in COPY:
            existing = list((args.out / f"screenshots_{lang}").glob("*.png"))
            existing.append(args.out / f"play_store_trailer_1080p_{lang}.mp4")
            for path in existing:
                if path.exists() and not (stage / path.relative_to(args.out)).exists():
                    raise ValueError(f"Move stale export or choose a fresh --out: {path}")
        for path in stage.rglob("*"):
            if path.is_file():
                target = args.out / path.relative_to(stage)
                target.parent.mkdir(exist_ok=True)
                path.replace(target)
    print(f"{args.out} | {font} | 1024×500 RGB | {len(ru)} pairs at 1920×1080 | " +
          ("2 trailers" if ffmpeg else "trailers skipped (ffmpeg missing)"))


if __name__ == "__main__":
    main()
