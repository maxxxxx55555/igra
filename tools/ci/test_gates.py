import subprocess
import sys
import tempfile
import unittest
from contextlib import redirect_stderr, redirect_stdout
from io import StringIO
from pathlib import Path

from gates import run_steps


GATE = Path(__file__).with_name("gates.py")


class GateTest(unittest.TestCase):
    def test_escaped_shader_include(self):
        scanner = GATE.parents[2] / "scripts/ci/android_bug_shield.py"
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            (root / "project.godot").touch()
            (root / "overlay.gd").write_text(
                r'const CODE = "#include \"res://light.gdshaderinc\"\n"', encoding="utf-8")
            for missing in (1, 0):
                with self.subTest(missing=missing):
                    if not missing:
                        (root / "light.gdshaderinc").touch()
                    result = subprocess.run([sys.executable, str(scanner), "--repo", tmp],
                                            capture_output=True, text=True)
                    self.assertEqual(result.returncode, missing, result.stdout + result.stderr)
                    self.assertIn(f"BLOCKER={missing}", result.stdout)
                    if missing:
                        self.assertIn("missing res://light.gdshaderinc\n", result.stdout)

    def run_gate(self, source):
        return subprocess.run(
            [sys.executable, str(GATE), "run", "--", sys.executable, "-c", source],
            capture_output=True,
            text=True,
        )

    def test_warning_with_zero_child_exit_fails(self):
        for warning in ("WARNING: Godot diagnostic", "tool.py:5: RuntimeWarning: example", "::warning::annotation"):
            with self.subTest(warning=warning):
                result = self.run_gate(f"import sys; print({warning!r}, file=sys.stderr)")
                self.assertEqual(result.returncode, 1)
                self.assertIn(warning, result.stdout)

    def test_nonzero_exit_is_preserved(self):
        result = self.run_gate("raise SystemExit(7)")
        self.assertEqual(result.returncode, 7)

    def test_clean_output_passes(self):
        result = self.run_gate("print('checked 6 files, 0 warnings')")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn("checked 6 files, 0 warnings", result.stdout)

    def test_warning_stops_the_sequence(self):
        output = StringIO()
        with redirect_stdout(output), redirect_stderr(output):
            result = run_steps([
                (sys.executable, "-c", "print('WARNING: first check')"),
                (sys.executable, "-c", "print('second check reached')"),
            ])
        self.assertEqual(result, 1)
        self.assertNotIn("second check reached", output.getvalue())


if __name__ == "__main__":
    unittest.main()
