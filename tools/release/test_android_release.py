"""Exercise the release template and bundle checks without signing credentials."""
import os
from pathlib import Path
import shutil
import struct
import subprocess
from tempfile import TemporaryDirectory
from unittest import TestCase
from unittest.mock import patch
from zipfile import ZipFile

from tools.release import OwnerReleaseConsole as console
from tools.release import check_16kb_alignment as elf16
from tools.release import check_live_privacy as live_privacy
from tools.release import prepare_rewarded_android as android
from tools.release import prod_ads_preflight as preflight
from tools.release import verify_release_chain as chain


class AndroidSourceTests(TestCase):
    def setUp(self):
        directory = TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        self.templates = Path(directory.name)
        for mock in (patch.object(os, "environ", dict(os.environ, GODOT_ANDROID_SOURCE="")),
                     patch.object(console, "_export_templates_dir", return_value=self.templates)):
            mock.start()
            self.addCleanup(mock.stop)
        probe = patch.object(console.subprocess, "check_output", side_effect=FileNotFoundError)
        self.version = probe.start()
        self.addCleanup(probe.stop)

    def install(self, version):
        source = self.templates / version / "android_source.zip"
        source.parent.mkdir()
        source.touch()
        return str(source)

    def test_stable_priority(self):
        self.install("4.7.10.stable")
        patched = self.install("4.7.2.stable")
        self.assertEqual(console._detect_android_source_zip(), patched)
        stable = self.install("4.7.stable")
        self.assertEqual(console.gradle_rebuild_command()[-1], stable)

    def test_override(self):
        stable = self.install("4.7.stable")
        override = self.install("custom")
        os.environ["GODOT_ANDROID_SOURCE"] = override
        self.assertEqual(console._detect_android_source_zip(), override)
        self.version.assert_not_called()
        os.environ["GODOT_ANDROID_SOURCE"] = str(self.templates)
        self.assertEqual(console._detect_android_source_zip(), stable)

    def test_quoted_windows_paths(self):
        key = r"C:\Owner Files\keys\my upload.jks"
        self.assertEqual(console.clean_path(f'  "{key}"  '), key)
        source = self.install("Owner Files")
        os.environ["GODOT_ANDROID_SOURCE"] = f'"{source}"'
        self.assertEqual(console.gradle_rebuild_command()[-1], source)

    def test_active_version(self):
        self.install("4.7.stable")
        active = self.install("4.7.2.stable")
        self.version.side_effect = None
        self.version.return_value = "4.7.2.stable.official.ed1daf0bf\n"
        self.assertEqual(console._detect_android_source_zip(), active)

    def test_template_version_matches_active_binary(self):
        self.version.side_effect = None
        self.version.return_value = "4.7.stable.official.5b4e0cb0f"
        binary = "C:/Program Files/Godot Engine/godot.exe"
        self.assertEqual(console.godot_template_version(binary), "4.7.stable")
        self.assertEqual(self.version.call_args.args[0], [binary, "--version"])

    def test_newest_patch(self):
        newest = self.install("4.7.10.stable")
        self.install("4.7.9.stable")
        (self.templates / "4.7.11.stable").mkdir()
        self.assertEqual(console._detect_android_source_zip(), newest)

    def test_fallback(self):
        self.install("4.8.stable")
        self.install("4.70.stable")
        expected = self.templates / "4.7.stable/android_source.zip"
        self.assertEqual(console._detect_android_source_zip(), str(expected))


class AndroidReleaseTests(TestCase):
    def test_billing_constraint(self):
        pin = android.billing_dependencies()
        with TemporaryDirectory() as tmp:
            folder = Path(tmp)
            for invalid in (pin.replace(b"8.3.0", b"8.2.0", 1),
                            pin.replace(b"strictly", b"prefer"),
                            pin + pin, b"/*" + pin + b"*/"):
                (folder / "dependencies.gradle").write_bytes(invalid)
                with self.assertRaisesRegex(ValueError, "8.3.0"):
                    android.billing_dependencies(folder)

    def test_unsigned_apk_rejected_before_export(self):
        with TemporaryDirectory() as tmp:
            root = Path(tmp)
            (root / "store").mkdir()
            manifest = "store/release-manifest.json"
            (root / manifest).write_bytes((console.ROOT / manifest).read_bytes())
            cfg = (console.ROOT / "export_presets.cfg").read_text(encoding="utf-8")
            before, apk = cfg.split('name="Release APK"')
            (root / "export_presets.cfg").write_text(
                before + 'name="Release APK"' + apk.replace("package/signed=true", "package/signed=false"),
                encoding="utf-8")
            with self.assertRaisesRegex(ValueError, "package/signed"):
                console.release_code(root)

    def test_template(self):
        with TemporaryDirectory() as directory:
            source = Path(directory) / "source.zip"
            output = Path(directory) / "output.zip"
            with ZipFile(source, "w") as files:
                files.writestr(android.GRADLE, "android {}")
                files.writestr(android.MANIFEST, "<manifest xmlns:android='http://schemas.android.com/apk/res/android' "
                               "xmlns:tools='http://schemas.android.com/tools'>\n    <application>\n    </application>\n</manifest>")
                files.writestr("gradle.properties", "org.gradle.daemon = true\norg.gradle.jvmargs=-Xmx4g -Dfoo=bar")
                files.writestr("gradlew", 'org.gradle.wrapper.GradleWrapperMain \\\n    "$@"')
                files.writestr("gradlew.bat", 'java -jar "%APP_HOME%\\gradle\\wrapper\\gradle-wrapper.jar" %*\r\n')
            android.prepare(source, output)
            with ZipFile(output) as files:
                self.assertEqual(files.read("gradle.properties").splitlines(),
                                 [b"org.gradle.jvmargs=-Xmx2048m -Dfoo=bar", b"org.gradle.daemon=false"])
                for name in ("gradlew", "gradlew.bat"):
                    self.assertEqual(files.read(name).count(b"--no-daemon"), 1)
                self.assertIn(android.config()["android_app_id"].encode(), files.read(android.MANIFEST))
                self.assertNotIn(b"billingclient:", files.read("rewarded-dependencies.gradle"))
                self.assertIn(b"billingclient:billing:8.3.0", files.read("billing-dependencies.gradle"))

    def test_missing_properties(self):
        self.assertEqual(android.release_properties(""), "org.gradle.jvmargs=-Xmx2048m\norg.gradle.daemon=false\n")

    def test_manifest(self):
        xml = """<manifest xmlns:android="http://schemas.android.com/apk/res/android"
          package="com.maxsimkasky.laststreetlight" android:versionCode="21" android:versionName="2.0.0">
          <uses-sdk android:minSdkVersion="29" android:targetSdkVersion="36"/>
          <uses-permission android:name="android.permission.INTERNET"/>
          <uses-permission android:name="android.permission.ACCESS_NETWORK_STATE"/>
          <uses-permission android:name="android.permission.VIBRATE"/>
          <uses-permission android:name="com.android.vending.BILLING"/>
          <application>
            <meta-data android:name="com.google.android.play.billingclient.version" android:value="8.3.0"/>
            <meta-data android:name="com.google.android.gms.ads.APPLICATION_ID" android:value="expected"/>
          </application>
        </manifest>"""
        console.verify_manifest(xml, 21, "expected")
        for old, new in (("36", "35"), ("29", "30"), ("21", "22"), ("8.3.0", "8.2.0"),
                         ("VIBRATE", "CAMERA"), ("expected", "stale"), ("29", "28"),
                         ("2.0.0", "1.0.0"), ("<application>", '<uses-permission-sdk-23 android:name="com.google.android.gms.permission.AD_ID"/><application>')):
            with self.subTest(old=old), self.assertRaises(ValueError):
                console.verify_manifest(xml.replace(old, new), 21, "expected")


def _synthetic_elf64(p_align: int, p_offset: int = 0x4000, p_vaddr: int = 0x4000) -> bytes:
    header = bytearray(64)
    header[0:4] = b"\x7fELF"
    header[4] = 2  # ELF64
    header[5] = 1  # little-endian
    header[6] = 1
    struct.pack_into("<H", header, 18, 183)  # EM_AARCH64
    struct.pack_into("<Q", header, 32, 64)   # e_phoff
    struct.pack_into("<HH", header, 54, 56, 1)  # e_phentsize, e_phnum
    phdr = bytearray(56)
    struct.pack_into("<I", phdr, 0, 1)  # PT_LOAD
    struct.pack_into("<QQQQQQ", phdr, 8, p_offset, p_vaddr, p_vaddr, 0x100, 0x100, p_align)
    return bytes(header + phdr)


class ProdAdsPreflightTests(TestCase):
    LIVE_ENV = {
        "ADMOB_APP_ID": "ca-app-pub-1234567890123456~1111111111",
        "ADMOB_REWARDED_UNIT_ID": "ca-app-pub-1234567890123456/2222222222",
    }

    def test_rejects_missing_and_test_ids(self):
        with self.assertRaisesRegex(ValueError, "Missing"):
            preflight.validate_live_env({})
        with self.assertRaisesRegex(ValueError, "Demo|test"):
            preflight.validate_live_env({
                "ADMOB_APP_ID": console.DEMO_APP,
                "ADMOB_REWARDED_UNIT_ID": console.DEMO_UNIT,
            })
        with self.assertRaisesRegex(ValueError, "same publisher"):
            preflight.validate_live_env({
                "ADMOB_APP_ID": "ca-app-pub-1234567890123456~1111111111",
                "ADMOB_REWARDED_UNIT_ID": "ca-app-pub-9876543210987654/2222222222",
            })

    def test_multi_sha256_normalization(self):
        fp1 = "ab:" * 31 + "cd"
        fp2 = "12" * 32
        raw = f"sha256: {fp1} ; {fp2.lower()} , {fp1.upper()} "
        got = preflight.normalize_signing_pins(raw)
        self.assertEqual(got, f"{'AB' * 31}CD,{'12' * 32}")
        self.assertEqual(preflight.normalize_signing_pins(""), "")
        with self.assertRaisesRegex(ValueError, "TLS_PLAY_SIGNING_SHA256"):
            preflight.normalize_signing_pins("BAD_FINGERPRINT")
        with self.assertRaisesRegex(ValueError, "Missing TLS_PLAY_SIGNING_SHA256"):
            preflight.validate_live_env(self.LIVE_ENV, require_signing_pin=True)

    def test_inject_and_check_roundtrip(self):
        with TemporaryDirectory() as tmp:
            cfg = Path(tmp) / "ads_config.json"
            cfg.write_bytes((android.ROOT / "data/config/ads_config.json").read_bytes())
            with self.assertRaisesRegex(ValueError, "test_mode=true"):
                preflight.check_config_is_live(cfg)
            env_file = Path(tmp) / ".env"
            fp = "aa" * 32
            env_file.write_text(
                f'ADMOB_APP_ID="{self.LIVE_ENV["ADMOB_APP_ID"]}"\n'
                f"ADMOB_REWARDED_UNIT_ID={self.LIVE_ENV['ADMOB_REWARDED_UNIT_ID']}\n"
                f"TLS_PLAY_SIGNING_SHA256={fp}\n",
                encoding="utf-8",
            )
            env = preflight.load_effective_env(env_file, base_env={})
            pins = preflight.inject_live_config(cfg, env, require_signing_pin=True)
            self.assertEqual(pins, fp.upper())
            preflight.check_config_is_live(cfg)
            data = android.json.loads(cfg.read_text(encoding="utf-8"))
            self.assertFalse(data["test_mode"])
            self.assertEqual(data["ad_reward_coins"], 200)


class Elf16KbAlignmentTests(TestCase):
    def test_elf64_16kb_rules(self):
        self.assertEqual(elf16.check_elf64_16kb(_synthetic_elf64(16384), "ok.so"), [])
        self.assertEqual(elf16.check_elf64_16kb(_synthetic_elf64(65536, 0x10000, 0x10000), "ok64.so"), [])
        self.assertTrue(elf16.check_elf64_16kb(_synthetic_elf64(4096), "bad4k.so"))
        self.assertTrue(elf16.check_elf64_16kb(_synthetic_elf64(16384, 0x1000, 0x2000), "badmod.so"))

    def test_archive_checks(self):
        with TemporaryDirectory() as tmp:
            empty = Path(tmp) / "empty.aab"
            with ZipFile(empty, "w") as z:
                z.writestr("base/AndroidManifest.xml", b"<manifest/>")
            _, errs = elf16.verify_archive(empty)
            self.assertTrue(errs)

            good_aab = Path(tmp) / "good.aab"
            with ZipFile(good_aab, "w") as z:
                z.writestr("base/lib/arm64-v8a/libgodot_android.so", _synthetic_elf64(16384))
            count, errs = elf16.verify_archive(good_aab)
            self.assertEqual((count, errs), (1, []))

            bad_apk = Path(tmp) / "bad.apk"
            with ZipFile(bad_apk, "w") as z:
                z.writestr("lib/arm64-v8a/libgodot_android.so", _synthetic_elf64(16384), compress_type=0)
            _, errs = elf16.verify_archive(bad_apk)
            self.assertTrue(any("ZIP data offset" in e for e in errs), errs)


class JavaMultiSignerAllowlistTests(TestCase):
    def test_gradle_allowlist_rules(self):
        gradle = (android.NATIVE / "dependencies.gradle").read_text(encoding="utf-8")
        self.assertIn("split(/[,;]/", gradle)
        self.assertIn("toUpperCase(Locale.ROOT)", gradle)
        self.assertIn("normalizedSigners.join(\",\")", gradle)

    def test_java_helpers_compile_and_pass(self):
        java_home = os.environ.get("JAVA_HOME", "")
        home_bin = Path(java_home) / "bin" if java_home else None
        exe_ext = ".exe" if os.name == "nt" else ""
        javac = str(home_bin / ("javac" + exe_ext)) if (home_bin and (home_bin / ("javac" + exe_ext)).is_file()) else shutil.which("javac")
        if not javac:
            self.skipTest("JDK not installed")
        sibling_java = Path(javac).parent / ("java" + exe_ext)
        java = str(sibling_java) if sibling_java.is_file() else shutil.which("java")
        if not java:
            self.skipTest("Java runtime not installed")
        billing_src = (android.BILLING / "PlayStoreBilling.java").read_text(encoding="utf-8")
        ads_src = (android.NATIVE / "MapRewardAds.java").read_text(encoding="utf-8")
        for label, src in (("PlayStoreBilling", billing_src), ("MapRewardAds", ads_src)):
            with self.subTest(plugin=label):
                self.assertIn("hasMultipleSigners()", src)
                self.assertIn("getSigningCertificateHistory()", src)
                self.assertIn("parseAllowedSigners(", src)
                self.assertIn("matchesAllowedSigner(", src)
        # Extract the pure-Java signer helper methods from both production files and run via javac+java.
        def extract_helpers(src: str) -> str:
            start = src.index("static String normalizeFingerprint(")
            candidates = [
                src.index(marker)
                for marker in (
                    "private static String sha256Hex(",
                    '@SuppressWarnings("deprecation")',
                    "private static String legacyInstaller(",
                    "/** Guard only the active UI.",
                )
                if marker in src and src.index(marker) > start
            ]
            end = min(candidates)
            return src[start:end]

        harness = (
            "import java.util.*;\n"
            "public final class SignerAllowlistHarness {\n"
            "  static final class Billing {\n" + extract_helpers(billing_src) + "\n  }\n"
            "  static final class Ads {\n" + extract_helpers(ads_src) + "\n  }\n"
            "  public static void main(String[] args) {\n"
            "    String upload = \"AA\".repeat(32);\n"
            "    String play = \"BB\".repeat(32);\n"
            "    String other = \"CC\".repeat(32);\n"
            "    String spaced = \"aa:aa:aa:aa:aa:aa:aa:aa:aa:aa:aa:aa:aa:aa:aa:aa:aa:aa:aa:aa:aa:aa:aa:aa:aa:aa:aa:aa:aa:aa:aa:aa\";\n"
            "    String list = \"sha256: \" + spaced + \" ; \" + play.toLowerCase(Locale.ROOT) + \", INVALID\";\n"
            "    if (!Billing.matchesAllowedSigner(\"\", List.of(other))) throw new AssertionError(\"empty pin billing\");\n"
            "    if (!Ads.matchesAllowedSigner(\"sha256:\", List.of(other))) throw new AssertionError(\"empty prefix ads\");\n"
            "    if (!Billing.matchesAllowedSigner(list, List.of(upload))) throw new AssertionError(\"upload billing\");\n"
            "    if (!Billing.matchesAllowedSigner(list, List.of(other, play))) throw new AssertionError(\"history billing\");\n"
            "    if (!Ads.matchesAllowedSigner(list, List.of(spaced))) throw new AssertionError(\"spaced ads\");\n"
            "    if (!Ads.matchesAllowedSigner(list, List.of(other, play))) throw new AssertionError(\"history ads\");\n"
            "    if (Billing.matchesAllowedSigner(list, List.of(other))) throw new AssertionError(\"reject billing\");\n"
            "    if (Ads.matchesAllowedSigner(list, List.of(other))) throw new AssertionError(\"reject ads\");\n"
            "    if (Billing.parseAllowedSigners(list).size() != 2) throw new AssertionError(\"count billing\");\n"
            "    if (Ads.parseAllowedSigners(list).size() != 2) throw new AssertionError(\"count ads\");\n"
            "    System.out.println(\"PASS_MULTI_SIGNER_HARNESS\");\n"
            "  }\n"
            "}\n"
        )
        with TemporaryDirectory() as tmp:
            src_file = Path(tmp) / "SignerAllowlistHarness.java"
            src_file.write_text(harness, encoding="utf-8")
            subprocess.run([javac, "-d", tmp, str(src_file)], check=True)
            out = subprocess.check_output([java, "-cp", tmp, "SignerAllowlistHarness"], text=True)
            self.assertIn("PASS_MULTI_SIGNER_HARNESS", out)


class MapRewardLifecycleTests(TestCase):
    def test_java_lifecycle_and_offline_helpers_pass(self):
        java_home = os.environ.get("JAVA_HOME", "")
        home_bin = Path(java_home) / "bin" if java_home else None
        exe_ext = ".exe" if os.name == "nt" else ""
        javac = str(home_bin / ("javac" + exe_ext)) if (home_bin and (home_bin / ("javac" + exe_ext)).is_file()) else shutil.which("javac")
        if not javac:
            self.skipTest("JDK not installed")
        sibling_java = Path(javac).parent / ("java" + exe_ext)
        java = str(sibling_java) if sibling_java.is_file() else shutil.which("java")
        if not java:
            self.skipTest("Java runtime not installed")
        ads_src = (android.NATIVE / "MapRewardAds.java").read_text(encoding="utf-8")
        self.assertIn("isCacheFresh(", ads_src)
        self.assertIn("shouldRetryLoad(", ads_src)
        self.assertIn("canConsumeReward(", ads_src)
        start = ads_src.index("static boolean isCacheFresh(")
        end = ads_src.index("public MapRewardAds(Godot godot)")
        extracted = ads_src[start:end]
        harness = (
            "public final class RewardLifecycleHarness {\n"
            + extracted + "\n"
            "  public static void main(String[] args) {\n"
            "    long maxAge = 45L * 60_000L;\n"
            "    if (!isCacheFresh(1000L, 1000L + maxAge - 1L, maxAge)) throw new AssertionError(\"fresh cache rejected\");\n"
            "    if (isCacheFresh(1000L, 1000L + maxAge, maxAge)) throw new AssertionError(\"expired cache accepted\");\n"
            "    if (isCacheFresh(2000L, 1000L, maxAge)) throw new AssertionError(\"clock skew cache accepted\");\n"
            "    if (isCacheFresh(-1L, 1000L, maxAge)) throw new AssertionError(\"unset cache accepted\");\n"
            "    if (!shouldRetryLoad(false, false)) throw new AssertionError(\"transient error should retry\");\n"
            "    if (shouldRetryLoad(true, false)) throw new AssertionError(\"invalid request must not retry\");\n"
            "    if (shouldRetryLoad(false, true)) throw new AssertionError(\"showing request must not retry\");\n"
            "    String r1 = \"0123456789abcdef0123456789abcdef\";\n"
            "    String r2 = \"fedcba9876543210fedcba9876543210\";\n"
            "    if (!canConsumeReward(r1, r1)) throw new AssertionError(\"valid receipt rejected\");\n"
            "    if (canConsumeReward(r1, r2)) throw new AssertionError(\"mismatched receipt accepted\");\n"
            "    if (canConsumeReward(null, r1)) throw new AssertionError(\"null stored accepted\");\n"
            "    if (canConsumeReward(\"SHORT\", \"SHORT\")) throw new AssertionError(\"malformed receipt accepted\");\n"
            "    Backoff b = new Backoff();\n"
            "    if (b.nextDelay() != 5000L || b.nextDelay() != 15000L || b.nextDelay() != 45000L || b.nextDelay() != 45000L || b.nextDelay() != 0L) {\n"
            "      throw new AssertionError(\"unexpected backoff sequence\");\n"
            "    }\n"
            "    b.reset();\n"
            "    if (b.nextDelay() != 5000L) throw new AssertionError(\"backoff reset failed\");\n"
            "    Request preload = new Request(null, \"u\");\n"
            "    preload.showing = true; preload.shownAt = 0L; preload.reward(2000L);\n"
            "    if (preload.earned || preload.finish(true)) throw new AssertionError(\"preload earned reward\");\n"
            "    Request r = new Request(r1, \"u\");\n"
            "    r.showing = true; r.shownAt = 1000L;\n"
            "    r.reward(1500L); if (r.earned) throw new AssertionError(\"too short reward accepted\");\n"
            "    r.reward(2500L); if (!r.earned) throw new AssertionError(\"valid reward rejected\");\n"
            "    r.reward(2600L); if (!r.earned) throw new AssertionError(\"duplicate reward broke state\");\n"
            "    if (!r.finish(true)) throw new AssertionError(\"first finish should grant\");\n"
            "    if (r.finish(true)) throw new AssertionError(\"duplicate finish granted twice\");\n"
            "    Request late = new Request(r2, \"u\");\n"
            "    late.showing = true; late.shownAt = 1000L; late.dismissedAt = 4000L;\n"
            "    late.reward(4000L + Request.CALLBACK_GRACE_MS + 1L);\n"
            "    if (late.earned) throw new AssertionError(\"late post-dismiss reward accepted\");\n"
            "    late.reward(4500L);\n"
            "    if (!late.earned) throw new AssertionError(\"grace-window reward rejected\");\n"
            "    System.out.println(\"PASS_REWARD_LIFECYCLE_HARNESS\");\n"
            "  }\n"
            "}\n"
        )
        with TemporaryDirectory() as tmp:
            src_file = Path(tmp) / "RewardLifecycleHarness.java"
            src_file.write_text(harness, encoding="utf-8")
            subprocess.run([javac, "-d", tmp, str(src_file)], check=True)
            out = subprocess.check_output([java, "-cp", tmp, "RewardLifecycleHarness"], text=True)
            self.assertIn("PASS_REWARD_LIFECYCLE_HARNESS", out)


class LivePrivacyAndReleaseChainTests(TestCase):
    def test_privacy_html_checker(self):
        good = " ".join(live_privacy.REQUIRED_SUBSTRINGS)
        self.assertEqual(live_privacy.check_html(good), [])
        stale = good + " " + live_privacy.FORBIDDEN_SUBSTRINGS[0]
        self.assertTrue(live_privacy.check_html(stale))
        self.assertTrue(live_privacy.check_html(good.replace("UMP 4.0.0", "")))

    def test_release_chain_verifier(self):
        self.assertEqual(chain.verify(), [])
