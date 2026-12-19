"""Exercise release decisions with in-memory entries and no export toolchain."""
from io import BytesIO
import json
import os
from pathlib import Path
from tempfile import TemporaryDirectory
from unittest import TestCase
from unittest.mock import patch
from zipfile import ZipFile

from tools.release import OwnerReleaseConsole as console
from tools.release import play_guard, prepare_rewarded_android as template
from tools.qa_sim import bundle_signature_check

LIVE = dict(test_mode=False, android_app_id="ca-app-pub-1234567890123456~1111111111",
            android_rewarded_unit_id="ca-app-pub-1234567890123456/2222222222")
DEMO = dict(test_mode=True, android_app_id=console.DEMO_APP, android_rewarded_unit_id=console.DEMO_UNIT)
ENGINE = b"\x7fELF\x02\x01\x01" + bytes(11) + b"\xb7\x00"


def inspect(ads=LIVE, engine=ENGINE, extra=b"", expected=None):
    with ZipFile(BytesIO(), "w") as entries:
        if engine:
            entries.writestr("base/lib/arm64-v8a/libgodot_android.so", engine)
        entries.writestr("assetPackInstallTime/assets/data/config/ads_config.json", json.dumps(ads))
        entries.writestr("base/dex/classes2.dex", extra)
        return play_guard.check_archive(entries, expected)


class PlayGuardTests(TestCase):
    def test_live_archive(self):
        self.assertEqual(inspect(expected=LIVE), LIVE["android_app_id"])
        for settings in (DEMO, dict(LIVE, test_mode=True), dict(LIVE, test_mode=0),
                         dict(LIVE, android_rewarded_unit_id=console.DEMO_UNIT)):
            with self.subTest(settings=settings), self.assertRaises(ValueError):
                inspect(ads=settings)
        with self.assertRaisesRegex(ValueError, "matching"):
            inspect(expected=dict(LIVE, android_rewarded_unit_id=LIVE["android_rewarded_unit_id"][:-1]+"3"))

    def test_dex_demo_even_across_chunk_boundary(self):
        for encoding in ("ascii", "utf-16le", "utf-16be"):
            with self.subTest(encoding=encoding), self.assertRaisesRegex(ValueError, "Demo AdMob"):
                inspect(extra=bytes(1024 * 1024 - 6) + "3940256099942544".encode(encoding))

    def test_arm64_engine(self):
        for engine in (None, b"invalid", ENGINE[:-2] + b"\x03\x00"):
            with self.assertRaisesRegex(ValueError, "arm64-v8a"):
                inspect(engine=engine)

    def test_template_specialization(self):
        self.assertIn(console.DEMO_UNIT.encode(), template.bridge_source(DEMO))
        self.assertNotIn(b"3940256099942544", template.bridge_source(LIVE))

    def test_permission_removal(self):
        with self.assertRaisesRegex(ValueError, "AD_ID"):
            template.validate_removals("<manifest/>")

    def test_signing_record(self):
        self.assertTrue(bundle_signature_check.findings("DEBUG-SIGNED do not upload but shippable"))
        self.assertFalse(bundle_signature_check.findings("DEBUG-SIGNED do not upload"))

    def test_windows_preflight(self):
        with patch.object(console.shutil, "which", return_value=None), self.assertRaisesRegex(ValueError, "JAVA_HOME"):
            console.android_tools({}, True)
        with TemporaryDirectory() as tmp, patch.object(console.shutil, "which", return_value="tool"):
            env = {"ANDROID_HOME": tmp, "GODOT_ANDROID_KEYSTORE_RELEASE_PATH": "private", "TLS_KEY_PASS": "private"}
            with self.assertRaisesRegex(ValueError, "ANDROID_HOME"):
                console.android_tools(env, True)
            platform = Path(tmp) / "platforms/android-36"
            platform.mkdir(parents=True)
            (platform / "android.jar").touch()
            tools = Path(tmp) / "build-tools/36.1.0"
            tools.mkdir(parents=True)
            (tools / ("aapt.exe" if os.name == "nt" else "aapt")).touch()
            console.android_tools(env, True)
            self.assertEqual(env, {"ANDROID_HOME": tmp})

    def test_wrong_mode_stops_before_tools(self):
        with patch.object(console, "android_tools") as tools:
            for function, settings in ((console.build_test_apk, LIVE), (console.build_signed_aab, DEMO)):
                with patch.object(console, "load_json", side_effect=[{"android_version_code": 21},
                                  json.loads(console.IAP_CONFIG.read_text(encoding="utf-8")), settings]):
                    with self.assertRaisesRegex(ValueError, "test_mode"):
                        function()
            tools.assert_not_called()

    def test_missing_upload_key(self):
        with patch.dict(os.environ, {}, clear=True), patch.object(console, "load_json", side_effect=[
                {"android_version_code": 21}, json.loads(console.IAP_CONFIG.read_text(encoding="utf-8")), LIVE]):
            with self.assertRaisesRegex(ValueError, "GODOT_ANDROID_KEYSTORE_RELEASE_PATH"):
                console.build_signed_aab()
