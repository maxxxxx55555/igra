"""Generate and verify the SHA-256 manifests for release packages."""

import argparse
import hashlib
from pathlib import Path
import re
import stat
import sys
from tempfile import NamedTemporaryFile
from zipfile import BadZipFile, ZipFile


PUBLIC_MANIFEST = "SHA256SUMS.txt"
CI_MANIFEST = "SHA256SUMS_LOCAL_ALL.txt"
BLOCKED_COMPONENTS = {
    ".git", ".godot", ".qa_logs", ".ruff_cache", ".signing", ".env",
    "__pycache__", "keys", "staging", "com.android.tools.build.debugsymbols",
}
GODOT_RUNTIME = {"exported", "imported", "global_script_class_cache.cfg", "uid_cache.bin"}
ANDROID_ASSETS = {".apk": ["assets", ".godot"], ".aab": ["base", "assets", ".godot"]}
BLOCKED_SUFFIXES = (
    ".bak", ".debug", ".dmp", ".dump", ".jks", ".keystore", ".log",
    ".pdb", ".pyc", ".pyo", ".sym", ".tmp", "~",
)


def sha256(path):
    with path.open("rb") as stream:
        return hashlib.file_digest(stream, "sha256").hexdigest()


def verify_archive(path, required_members):
    with ZipFile(path) as archive:
        seen = set()
        payload = set()
        android_assets = ANDROID_ASSETS.get(path.suffix)
        for member in archive.infolist():
            name = member.orig_filename
            parts = name.rstrip("/").lower().split("/")
            if (
                name in seen
                or "\\" in name
                or ":" in name
                or any(ord(character) < 32 for character in name)
                or any(part in {"", ".", ".."} for part in parts)
                or stat.S_ISLNK(member.external_attr >> 16)
            ):
                raise ValueError(f"{path.name}: invalid or duplicate archive member {name!r}")
            release_parts = parts
            if android_assets and parts[:len(android_assets)] == android_assets:
                # APK/AAB resources include Godot's compiled imports and runtime caches.
                tail = parts[len(android_assets):]
                if not tail or tail[0] in GODOT_RUNTIME:
                    release_parts = tail
            if any(part in BLOCKED_COMPONENTS or part.endswith(BLOCKED_SUFFIXES) for part in release_parts):
                raise ValueError(f"{path.name}: temporary, signing, or debug archive member {name!r}")
            seen.add(name)
            if not member.is_dir() and member.file_size:
                payload.add(name)
        missing = sorted(set(required_members) - payload)
        if missing:
            raise ValueError(f"{path.name}: missing or empty archive members: {', '.join(missing)}")


def checksum_lists(directory, manifests, *, include_manifests):
    expected = set().union(*manifests.values())
    if include_manifests:
        expected.update(manifests)
    found = {path.name: path for path in directory.iterdir()}
    for label, names in (("unexpected", found.keys() - expected), ("missing", expected - found.keys())):
        if names:
            raise ValueError(f"{label} release outputs: {', '.join(sorted(names))}")
    for name, path in sorted(found.items()):
        if path.is_symlink() or not path.is_file() or not path.stat().st_size:
            raise ValueError(f"release output must be a nonempty regular file: {name}")
    hashes = {name: sha256(path) for name, path in found.items() if name not in manifests}
    return {
        manifest: "".join(f"{hashes[name]}  {name}\n" for name in names).encode("ascii")
        for manifest, names in manifests.items()
    }


def generate_manifests(directory, manifests):
    expected = checksum_lists(directory, manifests, include_manifests=False)
    for name, content in expected.items():
        stream = NamedTemporaryFile(dir=directory, suffix=".tmp", delete=False)
        temporary = Path(stream.name)
        try:
            with stream:
                stream.write(content)
            temporary.replace(directory / name)
        finally:
            temporary.unlink(missing_ok=True)


def verify_manifests(directory, manifests):
    expected = checksum_lists(directory, manifests, include_manifests=True)
    for name, content in expected.items():
        if (directory / name).read_bytes() != content:
            raise ValueError(f"{name}: checksum mismatch or invalid manifest inventory")
        print(f"{name}: sha256={hashlib.sha256(content).hexdigest()}")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("action", choices=("generate", "verify"))
    parser.add_argument("directory", type=Path)
    parser.add_argument("tag")
    parser.add_argument("--android-code", type=int, default=22)
    args = parser.parse_args()
    if not re.fullmatch(r"v[0-9A-Za-z][0-9A-Za-z.+_-]*", args.tag) or args.android_code <= 0:
        parser.error("invalid release tag or Android version code")
    prefix = f"TheLastStreetlight-{args.tag}"
    packages = {
        f"{prefix}-win64.zip": ("LastStreetlight.exe",),
        f"{prefix}-web.zip": ("index.html", "index.js", "index.pck", "index.wasm"),
        f"{prefix}-vc{args.android_code}.apk": ("AndroidManifest.xml",),
        f"{prefix}-vc{args.android_code}.aab": ("base/manifest/AndroidManifest.xml",),
    }
    manifests = {PUBLIC_MANIFEST: tuple(packages)[:-1], CI_MANIFEST: tuple(packages)}
    try:
        for name, members in packages.items():
            path = args.directory / name
            if path.is_symlink():
                raise ValueError(f"release output must be a regular file: {name}")
            verify_archive(path, members)
        if args.action == "generate":
            generate_manifests(args.directory, manifests)
        verify_manifests(args.directory, manifests)
    except (OSError, BadZipFile, ValueError) as error:
        print(f"release artifacts: {error}", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
