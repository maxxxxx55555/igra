import json
import unittest
from unittest.mock import patch

from tools.release import OwnerReleaseConsole as console
from tools.release import prepare_rewarded_android as template


class MonetizationConfigTests(unittest.TestCase):
    def test_wrong_grants(self):
        self.assertTrue(console.validate_skus([]))
        config = console.load_json(console.IAP_CONFIG)
        self.assertEqual(console.validate_skus(config), [])
        for index, product in enumerate(config["products"]):
            field = "grants_coins" if "grants_coins" in product else "grants_coins_once"
            other = "grants_coins_once" if field == "grants_coins" else "grants_coins"
            for change in ({field: product[field] + 1}, {field: False}, {other: 1},
                           {"entitlements": ["patron_badge"]}, {"sku": []}):
                with self.subTest(index=index, change=change), patch.dict(product, change):
                    self.assertTrue(console.validate_skus(config))

    def test_malformed_ids(self):
        for bad in (None, [], 123):
            self.assertTrue(console.validate_ids(bad, console.DEMO_UNIT, True))
            with patch.object(template, "CONFIG") as config:
                config.read_text.return_value = json.dumps(dict(
                    android_app_id=bad, android_rewarded_unit_id=console.DEMO_UNIT, test_mode=False))
                with self.assertRaises(ValueError):
                    template.config()

    def test_live_ids(self):
        for publisher, app, unit in (
            ("3940256099942544", "1111111111", "2222222222"),
            ("0000000000000000", "1111111111", "2222222222"),
            ("1234567890123456", "0000000000", "2222222222"),
            ("1234567890123456", "1111111111", "0000000000"),
            ("1234567890123456", "1111111111", "２２２２２２２２２２"),
        ):
            prefix = "ca-app-pub-" + publisher
            app_id, unit_id = prefix + "~" + app, prefix + "/" + unit
            self.assertTrue(console.validate_ids(app_id, unit_id, True))
            with patch.object(template, "CONFIG") as config:
                config.read_text.return_value = json.dumps(dict(
                    android_app_id=app_id, android_rewarded_unit_id=unit_id, test_mode=False))
                with self.assertRaises(ValueError):
                    template.config()
