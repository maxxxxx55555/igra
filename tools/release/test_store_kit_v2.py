from pathlib import Path
from tempfile import TemporaryDirectory
from unittest import TestCase, mock

from PIL import Image, ImageFont

from tools.release import compose_store_kit_v2 as kit


class StoreKitTests(TestCase):
    def test_cyrillic(self):
        font = ImageFont.truetype(str(kit.font_path()), 48)
        self.assertTrue(kit.has_cyrillic(font))
        with mock.patch.object(font, "getmask", return_value=font.getmask("A")):
            self.assertFalse(kit.has_cyrillic(font))

    def test_capture_order_ignores_case(self):
        with TemporaryDirectory(prefix="Owner Files ") as tmp:
            folder = Path(tmp)
            names = [stem.upper() + ".PNG" for stem in kit.SLIDE_ORDER]
            for name in reversed(names):
                (folder / name).touch()
            self.assertEqual([p.name for p in kit.captures(folder, "en")], names)

    def test_uncovered_frame(self):
        x, y, right, bottom = kit.FRAME
        self.assertGreaterEqual(y, 140)
        self.assertEqual((right-x)*9, (bottom-y)*16)
        shot = Image.new("RGB", (right-x, bottom-y), "navy")
        for point in [(0, 0), (shot.width-1, 0), (0, shot.height-1), (shot.width-1, shot.height-1)]:
            shot.putpixel(point, (255, 255, 255))
        for lang in ("ru", "en"):
            slide = kit.slide(shot, lang, kit.font_path())
            self.assertEqual(slide.size, (1920, 1080))
            self.assertEqual(slide.crop(kit.FRAME), shot)

    @mock.patch.object(kit.shutil, "which", return_value=None)
    def test_paired_outputs(self, _which):
        with TemporaryDirectory() as tmp:
            root = Path(tmp)
            out = root / "out"
            art = root / "art.png"
            master = Image.new("RGB", (1024, 500), "orange")
            master.save(art)
            args = ["--icon-master", str(art), "--feature-master", str(art), "--out", str(out)]
            colors = {"ru": (255, 0, 0), "en": (0, 0, 255)}
            for lang, color in colors.items():
                (root / lang).mkdir()
                Image.new("RGB", (320, 180), color).save(root / lang / "01.png")
                args.extend([f"--shots-{lang}", str(root / lang)])
            kit.main(args)
            webp = (out / "play_icon_512.webp").read_bytes()
            self.assertIn(b"VP8 ", webp[:32])
            self.assertLessEqual(len(webp), 60_000)
            self.assertEqual(kit.read(out / "play_icon_512.png"), Image.new("RGB", (512, 512), "orange"))
            for ext in ("png", "webp"):
                self.assertEqual(kit.read(out / f"play_icon_512.{ext}").size, (512, 512))
            for lang, color in colors.items():
                banner = kit.read(out / f"feature_graphic_{lang}_1024x500.png")
                self.assertEqual(banner.size, (1024, 500))
                lamp = (683, 0, 1024, 500)
                self.assertEqual(banner.crop(lamp), master.crop(lamp))
                self.assertEqual(kit.read(out / f"screenshots_{lang}/01.png").getpixel((960, 540)), color)
            stale = out / "screenshots_en/02.png"
            stale.write_bytes(b"prior export")
            with self.assertRaisesRegex(ValueError, "stale export"):
                kit.main(args)
            self.assertEqual(stale.read_bytes(), b"prior export")
            kit.read(root / "ru/01.png").save(root / "en/01.png")
            with self.assertRaisesRegex(ValueError, "Duplicate"):
                kit.main(args)
