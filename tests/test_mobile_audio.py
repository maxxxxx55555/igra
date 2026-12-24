"""Offline checks for the Cycle 37 delivery. Run with python tests/test_mobile_audio.py."""
import hashlib
import json
from pathlib import Path
import unittest

ROOT = Path(__file__).resolve().parents[1]
# All 235 OGGs at cycle37/base 6f59cc690, before any mobile mixdowns.
BASE_AUDIO_BYTES = 16_041_168


class MobileAudioTest(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.manifest = json.loads((ROOT / "MEDIA_OPTIMIZATION_MANIFEST.json").read_text(encoding="utf-8"))
        cls.credits = json.loads((ROOT / "assets/real_asset_credits.json").read_text(encoding="utf-8"))
        cls.paths = {p.relative_to(ROOT).as_posix(): p for p in (ROOT / "assets/audio").rglob("*.ogg")}

    def test_budget_and_inventory(self):
        self.assertGreaterEqual(len(self.paths), 235)
        savings = BASE_AUDIO_BYTES - sum(p.stat().st_size for p in self.paths.values())
        self.assertGreaterEqual(savings, 3 * 1024**2)

    def test_manifest_and_credits(self):
        rows = self.manifest["audio"]
        self.assertTrue(self.manifest["gate_pass"])
        self.assertEqual(self.manifest["summary"]["audio_total"], len(rows))
        self.assertEqual(self.manifest["summary"]["audio_failed"], 0)
        total = sum(r["after_kb"] for r in rows + self.manifest["textures"])
        self.assertEqual(self.manifest["summary"]["total_media_mb"], round(total / 1024, 2))
        self.assertCountEqual((r["file"] for r in rows), list(self.paths))
        for row in rows:
            key = row["file"]
            with self.subTest(path=key):
                raw = self.paths[key].read_bytes()
                digest = hashlib.sha256(raw).hexdigest()
                self.assertEqual(row["sha256"], digest)
                self.assertEqual(self.credits[key]["sha256"], digest)
                self.assertEqual(row["after_kb"], round(len(raw) / 1024, 1))
                self.assertTrue(row["pass"] and row["metrics"]["ok"])
                self.assertLessEqual(row["metrics"]["true_peak_dbtp"], -1.8)
                self.assertLessEqual(row["metrics"]["seam_delta"], 0.032)
                self.assertEqual(raw[28:35], b"\x01vorbis")
                if (key.startswith(("assets/audio/music/cue_", "assets/audio/ending_music/"))
                        or key == "assets/audio/ambience/weather/rain_loop.ogg"):
                    self.assertEqual(raw[39], 2, "Preserve stereo delivery")


if __name__ == "__main__":
    unittest.main()
