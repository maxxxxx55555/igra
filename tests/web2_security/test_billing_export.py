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
                for dependency in ("com.google.android.gms:play-services-ads:24.9.0",
                                   "com.google.android.ump:user-messaging-platform:4.0.0",
                                   "com.google.android.play:review:2.0.2"):
                    self.assertEqual(graph.count(dependency), 1)
                self.assertIn("proguardFile 'godot-plugins.pro'", graph)
                manifest = prepared.read("src/main/AndroidManifest.xml").decode()
                self.assertIn("sha256:${tlsPlaySigner}", manifest)
                self.assertIn('manifestPlaceholders["tlsPlaySigner"]', graph)
                self.assertIn("TLS_PLAY_SIGNING_SHA256", graph)
                rules = prepared.read("godot-plugins.pro").decode()
                self.assertIn("-keepattributes RuntimeVisibleAnnotations", rules)
                for plugin in ("ads.MapRewardAds", "billing.PlayStoreBilling"):
                    self.assertIn("-keep class com.maxsimkasky.laststreetlight." + plugin, rules)
                self.assertEqual(rules.count("@org.godotengine.godot.plugin.UsedByGodot <methods>;"), 2)
                self.assertEqual(rules.count("public <init>(org.godotengine.godot.Godot);"), 2)
                bridge_name, = [name for name in prepared.namelist() if name.endswith("/PlayStoreBilling.java")]
                java = prepared.read(bridge_name).decode()
                self.assertIn("play_signer_match", java)
                self.assertRegex(java, r"enableOneTimeProducts\(\)")
                self.assertRegex(java, r"enableAutoServiceReconnection\(\)")
                self.assertRegex(java, r"getProductDetailsList\(\)")
                self.assertRegex(java, r"getUnfetchedProductList\(\)")
                self.assertNotRegex(java, r"\b(?:queryPurchaseHistory|querySkuDetails)Async\s*\(")
                self.assertNotRegex(java, r"\benablePendingPurchases\(\s*\)")


if __name__ == "__main__":
    unittest.main()
