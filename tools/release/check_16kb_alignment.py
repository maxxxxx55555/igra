#!/usr/bin/env python3
"""Verify 16 KB ELF page-size alignment for arm64-v8a/x86_64 native libs in APK/AAB archives."""
from __future__ import annotations

import argparse
from pathlib import Path
import struct
import sys
from zipfile import BadZipFile, ZipFile, ZipInfo

PAGE_16KB = 16384
PT_LOAD = 1
TARGET_PREFIXES = (
    "lib/arm64-v8a/",
    "lib/x86_64/",
    "base/lib/arm64-v8a/",
    "base/lib/x86_64/",
)


def _zip_data_offset(handle, info: ZipInfo) -> int:
    handle.seek(info.header_offset)
    header = handle.read(30)
    if len(header) != 30 or header[:4] != b"PK\x03\x04":
        raise ValueError(f"{info.filename}: invalid local zip header")
    fname_len, extra_len = struct.unpack_from("<HH", header, 26)
    return info.header_offset + 30 + fname_len + extra_len


def check_elf64_16kb(data: bytes, member: str) -> list[str]:
    errors: list[str] = []
    if len(data) < 64:
        return [f"{member}: truncated ELF64 header ({len(data)} bytes)"]
    if data[:4] != b"\x7fELF":
        return [f"{member}: not an ELF binary"]
    ei_class, ei_data = data[4], data[5]
    if ei_class != 2 or ei_data != 1:
        return [f"{member}: expected ELF64 little-endian (got class={ei_class}, data={ei_data})"]
    e_phoff = struct.unpack_from("<Q", data, 32)[0]
    e_phentsize, e_phnum = struct.unpack_from("<HH", data, 54)
    if e_phentsize < 56 or e_phnum == 0:
        return [f"{member}: invalid program header table (entsize={e_phentsize}, num={e_phnum})"]
    end = e_phoff + e_phentsize * e_phnum
    if end > len(data):
        return [f"{member}: program header table out of bounds"]
    loads = 0
    for idx in range(e_phnum):
        off = e_phoff + idx * e_phentsize
        p_type = struct.unpack_from("<I", data, off)[0]
        if p_type != PT_LOAD:
            continue
        loads += 1
        p_offset, p_vaddr, _p_paddr, _p_filesz, _p_memsz, p_align = struct.unpack_from("<QQQQQQ", data, off + 8)
        if p_align < PAGE_16KB or (p_align % PAGE_16KB) != 0:
            errors.append(f"{member}: PT_LOAD[{idx}] p_align={p_align} (< 16384 or not multiple of 16 KB)")
        if (p_offset % PAGE_16KB) != (p_vaddr % PAGE_16KB):
            errors.append(
                f"{member}: PT_LOAD[{idx}] offset/vaddr mod 16KB mismatch "
                f"(p_offset=0x{p_offset:x}, p_vaddr=0x{p_vaddr:x})"
            )
    if loads == 0:
        errors.append(f"{member}: no PT_LOAD segments found")
    return errors


def verify_archive(path: Path) -> tuple[int, list[str]]:
    errors: list[str] = []
    checked = 0
    is_apk = path.suffix.lower() == ".apk"
    with path.open("rb") as raw, ZipFile(raw) as archive:
        libs = [info for info in archive.infolist() if info.filename.endswith(".so") and info.filename.startswith(TARGET_PREFIXES)]
        if not libs:
            return 0, [f"{path.name}: no arm64-v8a or x86_64 .so libraries found"]
        for info in libs:
            checked += 1
            data = archive.read(info)
            errors.extend(check_elf64_16kb(data, f"{path.name}:{info.filename}"))
            if is_apk and info.compress_type == 0:
                offset = _zip_data_offset(raw, info)
                if offset % PAGE_16KB != 0:
                    errors.append(
                        f"{path.name}:{info.filename}: uncompressed ZIP data offset {offset} not 16 KB aligned"
                    )
    return checked, errors


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("archives", nargs="+", type=Path)
    args = parser.parse_args(argv)
    total_failed = 0
    for archive_path in args.archives:
        try:
            count, errors = verify_archive(archive_path)
        except (BadZipFile, OSError, ValueError) as exc:
            print(f"16KB_CHECK FAIL {archive_path}: {exc}", file=sys.stderr)
            total_failed += 1
            continue
        if errors:
            for err in errors:
                print(f"16KB_CHECK FAIL {err}", file=sys.stderr)
            total_failed += len(errors)
        else:
            print(f"16KB_CHECK PASS {archive_path.name}: {count} lib(s) aligned to 16 KB")
    return 1 if total_failed else 0


if __name__ == "__main__":
    sys.exit(main())
