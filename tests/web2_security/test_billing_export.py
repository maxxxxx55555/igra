"""Offline regression for the effective Android template, not just its input files."""
from pathlib import Path
import re
import subprocess
import sys
import tempfile
import unittest
from zipfile import ZipFile


ROOT = Path(__file__).resolve().parents[2]


class BillingExportTest(unittest.TestCase):
    def test_effective_billing_dependency_and_api(self):
        with tempfile.TemporaryDirectory() as tmp:
            source, output = (Path(tmp) / name for name in ("base.zip", "prepared.zip"))
            with ZipFile(source, "w") as template:
                template.writestr("build.gradle", "plugins {}\n")
                template.writestr("src/main/AndroidManifest.xml",
                                  '<manifest xmlns:android="http://schemas.android.com/apk/res/android" '
                                  'xmlns:tools="http://schemas.android.com/tools">\n'
                                  "    <application>\n    </application>\n</manifest>\n")
            subprocess.run([sys.executable, str(ROOT / "tools/release/prepare_rewarded_android.py"),
                            str(source), "--output", str(output)], check=True)
            with ZipFile(output) as prepared:
                app = prepared.read("build.gradle").decode()
                applied = re.findall(r"(?m)^apply from: '([^']+)'$", app)
                self.assertCountEqual(applied, ["rewarded-dependencies.gradle", "billing-dependencies.gradle"])
                graph = "\n".join(prepared.read(name).decode() for name in applied)
                self.assertEqual(re.findall(r"com\.android\.billingclient:[\w-]+:([^'\")\s]+)", graph),
                                 ["8.3.0"])
                self.assertRegex(graph, r"com\.android\.billingclient:billing:8\.3\.0\b")
                self.assertNotRegex(graph, r"\b7\.1\.1\b")
                self.assertIn("play-services-ads:", graph)
                self.assertIn("user-messaging-platform:", graph)
                bridge_name, = [name for name in prepared.namelist() if name.endswith("/PlayStoreBilling.java")]
                java = prepared.read(bridge_name).decode()
                self.assertRegex(java, r"enableOneTimeProducts\(\)")
                self.assertRegex(java, r"enableAutoServiceReconnection\(\)")
                self.assertRegex(java, r"getProductDetailsList\(\)")
                self.assertRegex(java, r"getUnfetchedProductList\(\)")
                self.assertNotRegex(java, r"\b(?:queryPurchaseHistory|querySkuDetails)Async\s*\(")
                self.assertNotRegex(java, r"\benablePendingPurchases\(\s*\)")


if __name__ == "__main__":
    unittest.main()
