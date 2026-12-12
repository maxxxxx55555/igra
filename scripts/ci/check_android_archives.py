#!/usr/bin/env python3
"""Check that both release packages contain the arm64 Godot engine."""

import argparse
from pathlib import Path
import sys
from zipfile import BadZipFile, ZipFile


def verify_arm64_engine(path: Path, member: str) -> None:
    with ZipFile(path) as archive:
        try:
            with archive.open(member) as engine:
                header = engine.read(20)
        except KeyError:
            raise ValueError(f"missing {member}") from None

    elf64_little_endian = b"\x7fELF\x02\x01\x01"
    aarch64_machine = 183
    if (
        len(header) != 20
        or not header.startswith(elf64_little_endian)
        or int.from_bytes(header[18:20], "little") != aarch64_machine
    ):
        raise ValueError(f"{member} is not an AArch64 ELF library")


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("apk", type=Path)
    parser.add_argument("aab", type=Path)
    args = parser.parse_args()

    engine = "lib/arm64-v8a/libgodot_android.so"
    for path, member in ((args.apk, engine), (args.aab, f"base/{engine}")):
        try:
            verify_arm64_engine(path, member)
        except (BadZipFile, OSError, ValueError) as error:
            print(f"{path}: {error}", file=sys.stderr)
            return 1
        print(f"{path}: verified arm64-v8a")
    return 0


if __name__ == "__main__":
    for stream in (sys.stdout, sys.stderr):
        if hasattr(stream, "reconfigure"):
            stream.reconfigure(encoding="utf-8", errors="replace")
    sys.exit(main())
