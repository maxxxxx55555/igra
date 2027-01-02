"""Check combined or split Godot closeout logs without counting repeated checks."""

import re
import sys
from pathlib import Path


def closeout_total_659(logs):
    unique_checks = set()
    fails = 0
    for log in logs:
        part = ""
        completed = False
        for line in log.splitlines():
            header = re.match(r"--- closeout_(rc16a|rc16b|core|final|combat) ", line)
            if header:
                if part and not completed:
                    return False
                part = header[1]
                completed = False
            elif line.startswith("[closeout] ok "):
                # Each part boots its own player and checks that spawn independently.
                unique_checks.add((part, line.removeprefix("[closeout] ok ").strip()))
            elif line.startswith("[closeout] FAIL "):
                return False
            elif summary := re.fullmatch(r"\[closeout\] DONE checks=\d+ fails=(\d+)", line):
                fails += int(summary[1])
                completed = True
        if not completed:
            return False
    return fails == 0 and len(unique_checks) >= 659


if __name__ == "__main__":
    logs = (Path(name).read_text(encoding="utf-8-sig") for name in sys.argv[1:])
    passed = closeout_total_659(logs)
    print("closeout_total_659", "PASS" if passed else "FAIL")
    sys.exit(0 if passed else 1)
