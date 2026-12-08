"""Exercise the release manifest CLI against real archive fixtures."""

import hashlib
from pathlib import Path
import subprocess
import sys
from tempfile import TemporaryDirectory
import unittest
from zipfile import ZipFile

SCRIPT = Path(__file__).with_name("artifact_manifest.py")
PREFIX = "TheLastStreetlight-v2.0.1"
PACKAGES = {
    f"{PREFIX}-win64.zip": ("LastStreetlight.exe",),
    f"{PREFIX}-web.zip": ("index.html", "index.js", "index.pck", "index.wasm"),
    f"{PREFIX}-vc22.apk": ("AndroidManifest.xml", "assets/.godot/imported/asset.ctex"),
    f"{PREFIX}-vc22.aab": ("base/manifest/AndroidManifest.xml", "base/assets/.godot/uid_cache.bin"),
}


class ManifestTests(unittest.TestCase):
    def setUp(self):
        scratch = TemporaryDirectory(prefix="tls-manifest-test-")
        self.addCleanup(scratch.cleanup)
        self.stage = Path(scratch.name)
        for name, members in PACKAGES.items():
            with ZipFile(self.stage / name, "w") as archive:
                for member in members:
                    archive.writestr(member, b"fixture")

    def gate(self, action):
        return subprocess.run(
            [sys.executable, "-B", str(SCRIPT), action, str(self.stage), "v2.0.1"],
            capture_output=True,
            text=True,
            check=False,
        )

    def assert_gate_passes(self, action):
        result = self.gate(action)
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)

    def assert_gate_rejects(self, action, diagnostic):
        result = self.gate(action)
        self.assertEqual(result.returncode, 1, result.stdout + result.stderr)
        self.assertIn(diagnostic, result.stderr)

    def test_records_exact_public_and_ci_hashes(self):
        self.assert_gate_passes("generate")
        lines = [
            f"{hashlib.sha256((self.stage / name).read_bytes()).hexdigest()}  {name}\n"
            for name in PACKAGES
        ]
        public = self.stage / "SHA256SUMS.txt"
        complete = self.stage / "SHA256SUMS_LOCAL_ALL.txt"
        self.assertEqual(public.read_bytes(), "".join(lines[:-1]).encode())
        self.assertEqual(complete.read_bytes(), "".join(lines).encode())
        self.assert_gate_passes("verify")
        self.assert_gate_rejects("generate", "unexpected")

    def test_rejects_changed_artifact(self):
        self.assert_gate_passes("generate")
        with ZipFile(self.stage / f"{PREFIX}-web.zip", "a") as archive:
            archive.writestr("index.icon.png", b"modified")
        self.assert_gate_rejects("verify", "checksum mismatch")

    def test_rejects_extra_file_or_directory_in_stage(self):
        extra = self.stage / "staging"
        extra.mkdir()
        self.assert_gate_rejects("generate", "staging")
        extra.rmdir()
        (self.stage / "extra.tmp").write_text("left over", encoding="ascii")
        self.assert_gate_rejects("generate", "extra.tmp")

    def test_rejects_temporary_archive_member(self):
        with ZipFile(self.stage / f"{PREFIX}-web.zip", "a") as archive:
            archive.writestr("nested/__pycache__/gate.pyc", b"left over")
        self.assert_gate_rejects("generate", "gate.pyc")

    def test_rejects_android_editor_cache(self):
        with ZipFile(self.stage / f"{PREFIX}-vc22.apk", "a") as archive:
            archive.writestr("assets/.godot/editor/editor_layout.cfg", b"editor cache")
        self.assert_gate_rejects("generate", "editor_layout.cfg")

    def test_rejects_bundled_android_debug_symbols(self):
        with ZipFile(self.stage / f"{PREFIX}-vc22.aab", "a") as archive:
            archive.writestr("BUNDLE-METADATA/com.android.tools.build.debugsymbols/arm64-v8a/libgodot.so.sym", b"debug")
        self.assert_gate_rejects("generate", "debugsymbols")

    def test_rejects_missing_web_payload(self):
        with ZipFile(self.stage / f"{PREFIX}-web.zip", "w") as archive:
            archive.writestr("index.html", b"fixture")
        self.assert_gate_rejects("generate", "index.wasm")


if __name__ == "__main__":
    unittest.main()
