import copy
import unittest

from perf_gate import BUDGETS, check_report, extract_capture


SHA = "a" * 40


def report(profile):
    limits = BUDGETS[profile]
    metrics = dict(limits, samples=300)
    return {
        "schema": 1,
        "commit": SHA,
        "source_commit": SHA,
        "profile": profile,
        "os": "Android" if profile == "mobile" else "Linux",
        "gpu": "Adreno 740" if profile == "mobile" else "Intel UHD Graphics 630",
        "renderer": "gl_compatibility",
        "godot": "4.7-stable",
        "districts": {"suburbs": metrics, "power_station": copy.deepcopy(metrics)},
    }


class PerfGateTest(unittest.TestCase):
    def test_exact_limits_pass_and_faster_mobile_also_passes(self):
        for profile in BUDGETS:
            self.assertEqual(check_report(report(profile), profile, SHA), [])
        capture = report("mobile")
        capture["districts"]["suburbs"]["fps"] = 90
        self.assertEqual(check_report(capture, "mobile", SHA), [])

    def test_each_regression_fails_even_in_last_district(self):
        for profile, limits in BUDGETS.items():
            for metric, limit in limits.items():
                with self.subTest(profile=profile, metric=metric):
                    capture = report(profile)
                    delta = -1 if metric == "fps" else 1
                    capture["districts"]["power_station"][metric] = limit + delta
                    self.assertTrue(check_report(capture, profile, SHA))

    def test_bad_or_unmeasured_metrics_fail_closed(self):
        for value in (None, True, "2", 0, -1, float("nan"), float("inf"), 1.5):
            with self.subTest(value=value):
                capture = report("mobile")
                capture["districts"]["suburbs"]["draw_calls"] = value
                self.assertTrue(check_report(capture, "mobile", SHA))
        capture = report("mobile")
        capture["districts"]["suburbs"]["samples"] = 299
        self.assertTrue(check_report(capture, "mobile", SHA))
        del capture["districts"]["power_station"]
        self.assertTrue(check_report(capture, "mobile", SHA))

    def test_wrong_build_or_software_rendering_fails_closed(self):
        for key, value in (("commit", "b" * 40), ("os", "Linux"), ("godot", "4.7.1"),
                           ("gpu", "llvmpipe"), ("renderer", "mobile"), ("schema", True)):
            with self.subTest(key=key):
                capture = report("mobile")
                capture[key] = value
                self.assertTrue(check_report(capture, "mobile", SHA))

    def test_capture_requires_one_complete_report_and_no_engine_error(self):
        line = 'I godot: [block11] {"schema":1}\n'
        self.assertEqual(extract_capture(line), {"schema": 1})
        for log in ("", line * 2, line + "SCRIPT ERROR: unexpected\n",
                    '[block11] {"schema": 1, "schema": 2}'):
            with self.assertRaises(ValueError):
                extract_capture(log)


if __name__ == "__main__":
    unittest.main()
