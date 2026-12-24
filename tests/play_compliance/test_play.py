import json
import os
from pathlib import Path
import shutil
import tempfile
import unittest
from unittest.mock import patch
from zipfile import ZipFile

from tools.release import OwnerReleaseConsole as console
from tools.verify_release_gates import ALLOWED, check_play

APP = "ca-app-pub-1234567890123456~1234567890"
UNIT = "ca-app-pub-1234567890123456/1234567890"


class PlayTests(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.root = Path(temp.name)
        for name in ("export_presets.cfg", "store/privacy-policy.html", "store/privacy-policy-template.md",
                     "store/release-manifest.json", "tools/release/prepare_rewarded_android.py",
                     "data/config/ads_config.json", "data/config/monetization_config.json",
                     "android/billing/dependencies.gradle", "android/rewarded/manifest-entries.xml",
                     "android/rewarded/godot-plugins.pro",
                     "android/rewarded/dependencies.gradle", "assets/textures/onboard_v2/onboard_02_light_256x144.webp",
                     "android/billing/PlayStoreBilling.java", "android/rewarded/MapRewardAds.java"):
            dest = self.root / name
            dest.parent.mkdir(parents=True, exist_ok=True)
            shutil.copyfile(console.ROOT / name, dest)

    def test_gate(self):
        self.assertEqual(check_play(self.root), [])
        with ZipFile(self.root / "android_source.zip", "w") as archive:
            archive.writestr("build.gradle.kts", "com.android.billingclient:billing:7.1.1")
            archive.writestr("Plugin.java", "queryPurchaseHistoryAsync()")
        self.assertEqual(len(check_play(self.root)), 2)

    def test_platform_and_policy(self):
        preset = self.root / "export_presets.cfg"
        original = preset.read_text()
        for old, new in [('min_sdk="29"', 'min_sdk="28"'), ('target_sdk="36"', 'target_sdk="34"'),
                         ('arm64-v8a=true', 'arm64-v8a=false'), ('internet=true', 'camera=true'),
                         ('vibrate=true', 'vibrate=false')]:
            with self.subTest(field=old):
                preset.write_text(original.replace(old, new, 1))
                self.assertTrue(check_play(self.root))
        preset.write_text(original.replace("version/code=21", "version/code=20"))
        with self.assertRaises(ValueError):
            console.release_code(self.root)
        policy = self.root / "store/privacy-policy.html"
        policy.write_text(policy.read_text().replace("Google AdMob", "").replace("Google Play Billing", ""))
        self.assertGreaterEqual(len(check_play(self.root)), 2)

    def test_live_rebuild_and_rollback(self):
        source = self.root / "source.zip"
        config = self.root / "data/config/ads_config.json"
        before = config.read_bytes()
        with patch.dict(os.environ, GODOT_ANDROID_SOURCE=str(source)):
            with ZipFile(source, "w") as z:
                z.writestr("build.gradle", "plugins {}")
            self.assertTrue(console.live_switch_and_rebuild(APP, UNIT, self.root)[0])
            self.assertEqual(before, config.read_bytes())
            with ZipFile(source, "a") as z:
                z.writestr("src/main/AndroidManifest.xml",
                           '<manifest xmlns:android="http://schemas.android.com/apk/res/android" '
                           'xmlns:tools="http://schemas.android.com/tools">\n    <application>\n    </application>\n</manifest>')
            errors, _ = console.live_switch_and_rebuild(APP, UNIT, self.root)
            self.assertEqual(errors, [])
            self.assertFalse(json.loads(config.read_text())["test_mode"])
            with ZipFile(self.root / "build/rewarded_android_source.zip") as z:
                self.assertIn(APP.encode(), z.read("src/main/AndroidManifest.xml"))
                self.assertIn(b"billing:8.3.0", z.read("billing-dependencies.gradle"))
                self.assertIn(b"com.google.android.play:review:2.0.2", z.read("rewarded-dependencies.gradle"))
                bridge = z.read("src/main/java/com/maxsimkasky/laststreetlight/ads/MapRewardAds.java")
                self.assertIn(b"reviews.launchReviewFlow(", bridge)
                self.assertNotIn(console.DEMO_UNIT.encode(), bridge)
            with self.assertRaisesRegex(ValueError, "KEYSTORE"):
                console.build_signed_aab(keystore=str(self.root / "missing"), root=self.root)

    def test_bundle_manifest(self):
        perms = "".join(f'<uses-permission android:name="{p}"/>' for p in ALLOWED)
        xml = f'''<manifest xmlns:android="http://schemas.android.com/apk/res/android"
          package="com.maxsimkasky.laststreetlight" android:versionCode="21" android:versionName="2.0.0">
          <uses-sdk android:minSdkVersion="29" android:targetSdkVersion="36"/>{perms}
          <application>
          <meta-data android:name="com.google.android.play.billingclient.version" android:value="8.3.0"/>
          <meta-data android:name="com.google.android.gms.ads.APPLICATION_ID" android:value="{APP}"/>
          </application></manifest>'''
        console.verify_manifest(xml, 21, APP)
        for old, new in (("2.0.0", "1.9.0"), ("8.3.0", "8.2.0"), ("21", "22"), ("INTERNET", "CAMERA"), (APP, console.DEMO_APP)):
            with self.assertRaises(ValueError):
                console.verify_manifest(xml.replace(old, new), 21, APP)
