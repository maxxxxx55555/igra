#!/usr/bin/env python3
"""Generate the district PBR tiles. Packed maps use R=AO, G=roughness, B=metal."""
import gc
import hashlib
import math
from pathlib import Path
import random
import struct
import tempfile
import zlib

SIZE = 512
SEED = 0xE6A14A
SIGNATURE = b"\x89PNG\r\n\x1a\n"
OUTPUT = Path(__file__).resolve().parents[1] / "assets/textures/showcase"


def tile_noise(rng, cells):
    """Sample a periodic, smooth lattice at texel centers."""
    lattice = [rng.random() for _ in range(cells * cells)]
    axis = []
    for texel in range(SIZE):
        p = (texel + 0.5) * cells / SIZE
        i = int(p)
        t = p - i
        axis.append((i, (i + 1) % cells, t * t * (3.0 - 2.0 * t)))
    result = []
    for row, next_row, v in axis:
        for col, next_col, u in axis:
            a = lattice[row * cells + col]
            b = lattice[row * cells + next_col]
            c = lattice[next_row * cells + col]
            d = lattice[next_row * cells + next_col]
            result.append((a + (b - a) * u) * (1.0 - v) + (c + (d - c) * u) * v)
    return result


def byte(value):
    return round(max(0.0, min(255.0, value)))


def build_tiles(material, seed):
    rng = random.Random(seed)
    broad = tile_noise(rng, 8)
    medium = tile_noise(rng, 32)
    fine = tile_noise(rng, 128)
    height = []
    albedo = bytearray()
    orm = bytearray()
    for b, m, f in zip(broad, medium, fine):
        if material == "wet_asphalt":
            aggregate = max(0.0, (f - 0.47) * 2.0)
            color = 69 + 27 * b + 28 * aggregate + 11 * m
            rgb = (color * 0.96, color * 0.99, color)
            relief = 0.32 * m + 0.50 * aggregate
            ao, rough, metal = 216 + 34 * aggregate, 173 + 50 * m + 25 * aggregate, 0
        elif material == "rusted_cast_iron":
            oxide = max(0.0, min(1.0, (0.70 * b + 0.30 * m - 0.32) * 3.6))
            shade = 14 * (f - 0.5)
            rgb = (92 + 65 * oxide + shade, 90 - 25 * oxide + shade, 87 - 46 * oxide + shade)
            relief = 0.32 * m + 0.36 * f + 0.20 * oxide
            ao, rough, metal = 222 + 25 * f, 105 + 123 * oxide + 24 * f, 215 * (1.0 - oxide)
        else:
            pit = max(0.0, (0.43 - f) * 2.0)
            stain = 24 * b + 22 * m
            color = 143 + stain - 37 * pit
            rgb = (color, color * 0.99, color * 0.96)
            relief = 0.28 * m - 0.42 * pit
            ao, rough, metal = 250 - 67 * pit, 212 + 25 * m + 12 * pit, 0
        height.append(relief)
        albedo.extend(byte(channel) for channel in rgb)
        orm.extend((byte(ao), byte(rough), byte(metal)))
    normal = bytearray()
    for y in range(SIZE):
        for x in range(SIZE):
            dx = height[y * SIZE + (x - 1) % SIZE] - height[y * SIZE + (x + 1) % SIZE]
            dy = height[((y - 1) % SIZE) * SIZE + x] - height[((y + 1) % SIZE) * SIZE + x]
            length = math.sqrt(dx * dx + dy * dy + 1.0)
            normal.extend(byte(127.5 * (component / length + 1.0)) for component in (dx, dy, 1.0))
    return {"albedo": albedo, "normal": normal, "orm": orm}


def chunk(kind, data):
    return struct.pack(">I", len(data)) + kind + data + struct.pack(">I", zlib.crc32(kind + data))


def scanlines(pixels):
    stride = SIZE * 3
    return b"".join(b"\0" + pixels[i:i + stride] for i in range(0, len(pixels), stride))


def encode_png(pixels):
    header = struct.pack(">IIBBBBB", SIZE, SIZE, 8, 2, 0, 0, 0)
    return SIGNATURE + chunk(b"IHDR", header) + chunk(b"IDAT", zlib.compress(scanlines(pixels), 9)) + chunk(b"IEND", b"")


def verify_png(path, pixels):
    data = path.read_bytes()
    if not data.startswith(SIGNATURE) or len(pixels) != SIZE * SIZE * 3:
        raise ValueError(f"{path.name}: invalid PNG signature or pixel count")
    offset = len(SIGNATURE)
    records = []
    for expected in (b"IHDR", b"IDAT", b"IEND"):
        length, kind = struct.unpack_from(">I4s", data, offset)
        start = offset + 8
        end = start + length
        body = data[start:end]
        crc, = struct.unpack_from(">I", data, end)
        if kind != expected or crc != zlib.crc32(kind + body):
            raise ValueError(f"{path.name}: invalid {expected.decode()} chunk")
        records.append(body)
        offset = end + 4
    if (struct.unpack(">IIBBBBB", records[0]) != (SIZE, SIZE, 8, 2, 0, 0, 0)
            or zlib.decompress(records[1]) != scanlines(pixels)
            or records[2] or offset != len(data)):
        raise ValueError(f"{path.name}: decoded image does not match generated pixels")
    return hashlib.sha256(data).hexdigest()


def main():
    OUTPUT.mkdir(parents=True, exist_ok=True)
    staging = tempfile.TemporaryDirectory(prefix=".showcase-", dir=OUTPUT)
    try:
        staged = Path(staging.name)
        hashes = {}
        for index, material in enumerate(("wet_asphalt", "rusted_cast_iron", "weathered_concrete")):
            for channel, pixels in build_tiles(material, SEED + index).items():
                path = staged / f"{material}_{channel}.png"
                path.write_bytes(encode_png(pixels))
                hashes[path.name] = verify_png(path, pixels)
        for name, digest in sorted(hashes.items()):
            (staged / name).replace(OUTPUT / name)
            print(f"{digest}  {OUTPUT.relative_to(OUTPUT.parents[2]) / name}")
    finally:
        try:
            staging.cleanup()
        finally:
            gc.collect()


if __name__ == "__main__":
    main()
