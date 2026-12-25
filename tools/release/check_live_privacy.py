#!/usr/bin/env python3
"""Verify the live GitHub Pages privacy policy URL matches the Cycle 42 disclosures."""
from __future__ import annotations

import argparse
import sys
import time
import urllib.error
import urllib.request

DEFAULT_URL = "https://maxxxxx55555.github.io/igra/privacy-policy.html"
REQUIRED_SUBSTRINGS = (
    "2026-12-25",
    "Google Play Billing 8.3.0",
    "AdMob 24.9.0",
    "UMP 4.0.0",
    "In-App Review 2.0.2",
    "tls_supporter_lantern",
    "tls_remove_ad_prompts",
    "tls_supply_drop_small",
    "tls_supply_drop_large",
    "maxzimkasky@gmail.com",
    "Политика конфиденциальности Last Streetlight",
    "неперсонализированную рекламу",
)
FORBIDDEN_SUBSTRINGS = (
    "2026-12-02",
    "It does not request INTERNET",
    "has no accounts, ads, advertising SDKs",
)


def check_html(html: str) -> list[str]:
    problems: list[str] = []
    for needle in REQUIRED_SUBSTRINGS:
        if needle not in html:
            problems.append(f"missing required disclosure: {needle}")
    for bad in FORBIDDEN_SUBSTRINGS:
        if bad in html:
            problems.append(f"stale Dec-2 text still live: {bad}")
    return problems


def fetch(url: str, timeout: float = 15.0) -> str:
    req = urllib.request.Request(url, headers={"Cache-Control": "no-cache", "User-Agent": "TLS-Release-Check/2.0"})
    with urllib.request.urlopen(req, timeout=timeout) as resp:
        return resp.read().decode("utf-8", errors="replace")


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--url", default=DEFAULT_URL)
    parser.add_argument("--wait-seconds", type=int, default=0)
    args = parser.parse_args()
    deadline = time.monotonic() + max(0, args.wait_seconds)
    last_err = ""
    while True:
        try:
            html = fetch(args.url)
            problems = check_html(html)
            if not problems:
                print(f"LIVE_PRIVACY_OK url={args.url} bytes={len(html)}")
                return 0
            last_err = "; ".join(problems)
        except (OSError, urllib.error.URLError) as exc:
            last_err = str(exc)
        if time.monotonic() >= deadline:
            break
        time.sleep(10)
    print(f"LIVE_PRIVACY_FAIL url={args.url} reason={last_err}", file=sys.stderr)
    return 1


if __name__ == "__main__":
    raise SystemExit(main())
