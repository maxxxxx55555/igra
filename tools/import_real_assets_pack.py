#!/usr/bin/env python3
# Offline pack importer. Authorship must be attested by the rights holder.
import argparse
import difflib
import hashlib
import json
import math
import os
from pathlib import Path
import re
import shutil
import struct
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[1]
MODELS = Path("assets/models/world_glb")
AUDIO = Path("assets/audio")
CAP = 75 * 1024**2
KEYS = (
    "tree_pine tree_oak tree_dead bench_park bench_wood car_sedan car_van "
    "crate_wood barrel_metal trash_bin hydrant fence_wood fence_iron container_cargo "
    "gas_pump transformer pipe_rack lamp_park lamp_industrial house_suburb shed_suburb"
).split()
# Release masters (assets/audio/README.md). Synth arrangements may contain
# licensed samples. Never infer human authorship from a new filename.
BASELINE = {
    "cue_death": "25f3bdc4c495cc9e26c546a7637153a508805e1c9d27c24ce157c674c3398b20",
    "cue_first_light": "9c081023efedfed5e9f8132806399a438cd6c1bf3e4fc2979e11601dbf66b4eb",
    "cue_grid_cascade": "5bf112bab117d42eb21c6ee2ddb35ce40d84626f310373680092322a622db968",
    "cue_victory": "d2819e37fe131b593e36d33d1d15f924a6a423b08e52e845cfa5ef44ac6fc02f",
    "gas_station": "449e03af75dae6476150fa6a741e585fe6d458bf97e6b866f05e64052b9c31ad",
    "hospital": "f261ce82b2e2d1bb490dd01228d05e474714d7706ede3970e8cc82d833bf9e88",
    "layer_action": "cee766763cfefe98a72d35b78be0d0587b0e6bc021a0aa7ebff45fa5f930363c",
    "layer_dark": "12ba45e0d88e08083f088f0ef0bb7f63dd726e56c476f59e3599a1e203fbf5f2",
    "layer_lit": "4e8917833bcb3bffb7bee8153d07b7464f87271be69c8d0b607c65059cdcdb0c",
    "layer_threat_high": "00339767547bd4f047c203c2e03e830b9a3d91d89940a46d62bbda0cb9faa413",
    "layer_threat_low": "40e2777b402deb766041eef289a4f7f0c20f6887a45133c2e47f58cc4c43002e",
    "music_battle": "0b33d88f6c264a397a529e7370739f41041647f67b0c1aae0dd3564bde832267",
    "music_boss_dark_p1": "4e8ba86210b41b9ce98255998df227850ecc4d8354f3fab4f1cc9ab070ad711e",
    "music_boss_dark_p2": "b2b6c7d478b405c8bd50d3588f8045866354d55fbf42f91f595469fea35611a8",
    "music_boss_dark_p3": "3f28b8b4ce8037289e2e5e395c4c939af8133b6d925f49a2618302d539f76072",
    "music_combat": "2007b885d374a5ad436dd223307b68a03e76526466fd5bc1864c460bfa51b223",
    "music_tension": "a48a2ec0d4bf687d1ad12a1e51fd4160741ba6e36561542d167285d61ddfdaba",
    "music_victory": "a8d5a974e21fd16e0abec2e1f2c1b94ad59e8fb39efecc8e881cb69abb6f0e5f",
    "police": "97c0c9c4e3b62c74fd93573611ae6f41e3c9cfc8a7831af898ba0331b59ad08d",
    "power_station": "30fcbab3a69c314375f75bf40cbdcf10ba264d0133031b10c51af715c52e0920",
    "school": "5d9df5faa079461ac08ab8b63c3e80cc515700ac9f111292d4d6e4e97d9cc524",
    "scott_buckley_hymn": "b163291277ff49a0d71aeb2d1f54e77b7929dd2c4c09ac0657fcbfbb1ce5719f",
    "scott_buckley_moonlight": "a73c165ce31b9660bfb2f3647736b9f1308fb73ea62e9e6a2a06ac653b10c78e",
    "substation": "2982c8681cdefd61d91fc49ca860d567b4e8162137007356c1459ea69921c4d7",
    "suburbs": "402b8c7d4ad562dcab08b4b5d6810e5d250be5ad1213d3859275d7362a5f6e06",
    "warehouses": "3b75c74529fb969f6735b43f35761db8a49ec4f6a445a4e1e37c46b816de1bf4",
    "gas_station_dark": "578c1d98d6ad6af5a69a47db874847da20d01308c64a687ede880e90cbbd7d7c",
    "hospital_dark": "e58feb00d9413aac11f21e2e2dd68a7a659b1aab65efa53fe39c4de9066301e1",
    "industrial_dark": "d917a4ab55f1c93c63723b8f78363058c9e7534df19b3817b136e5326f0cbe13",
    "industrial_lit": "7124a6aee91c884978613708b1b1ddebeb5b4e2306bfe9b878b3463dd7d6218e",
    "park_dark": "cb1188d1dcf29826418df7ef2724d39f32fba2e1024c143e5c999a47fb860692",
    "park_lit": "1ad5db923039788553ce6901e681197ad211b9541bde1e92c1c99b9dba2520e1",
    "police_dark": "10a6c61fc5326fe1baf44151f151776759e346710c9f9a5c1de035f9419bd738",
    "power_station_dark": "55e00f77063837995b8d2952a5f4da8c52ab5719f85205e3b2f92812740034ea",
    "residential_dark": "3f5f71f88b4ef6feb70c7ca05675f4e0b9f75df1d0a3c4f2b1b4ecf03ff1ff98",
    "residential_lit": "a9ac84d72bd3df3a4e7617180385f893139d314d23922bc9970f952ab27296b4",
    "school_dark": "de683c6edad222429f6deecddeca9d54c434e72e88fe5473e6b63fc962ec7c39",
    "substation_dark": "85c2fc600a18ebf0e1df1095424dd4488e2d70f60892b759f4e11fbbcc909e7c",
    "suburbs_dark": "acca8a7f3fd3ab5ba1d6dcb059465d82d59ecd9432edbdf1c17ba87744e6e62a",
    "warehouses_dark": "ce0833103337ad3de747ab14decc25408dfb8b761996ef63cfa4fead65dfefdd",
}
# Additional release recordings outside the original 38-track synth audit.
SUPPLEMENTAL = {
    "ending_dark_full": "004b28d5f6b4b9bcdc973b0939e85de3fd16e73b3e38754cb0f2e5c79182d107",
    "ending_light_full": "b16bdc426c580e96b52e6b88dfd6b302f04fbfa5d8fbeb34748bc909ace1bad2",
    "rain_loop": "b0ec4d4d380d223020657a4e3a5c099a97c2afd83e665ce6c5d23339feea5c4f",
    "wind_loop": "9b34799f97958e55e094c94724dcec8a1313bae5c9526166bb2a29cbd7a8d369",
}
AUDIO_DIRS = ("music", "ambience/districts", "ambience/weather", "ending_music")
LICENSES = AUDIO / "LICENSES_REAL_AUDIO.md"
CREDITS = Path("assets/real_asset_credits.json")


def digest(path):
    with path.open("rb") as stream:
        return hashlib.file_digest(stream, "sha256").hexdigest()


def read_json(path):
    def unique(items):
        result = dict(items)
        if len(result) != len(items):
            raise ValueError(f"Duplicate entry in {path}")
        return result

    data = json.loads(path.read_text(encoding="utf-8"), object_pairs_hook=unique)
    if not isinstance(data, dict):
        raise ValueError(f"Expected JSON object in {path}")
    return data


def validate_credit(row, music, field=False):
    if not isinstance(row, dict) or not all(
        isinstance(row.get(k), str) and row[k].strip() for k in ("author", "source", "license")
    ):
        raise ValueError("Missing author, source or license in licenses.json")
    allowed = {"CC0-1.0", "CC0"}
    if music:
        allowed.add("CC-BY-4.0")
        if field:
            if row.get("field_recording") is not True:
                raise ValueError("Missing explicit field_recording attestation")
        elif row.get("human_composed") is not True:
            raise ValueError("Missing explicit human_composed attestation")
    if row["license"] not in allowed or row.get("ai_generated", False) is not False:
        raise ValueError("Unsupported license or AI-generated input")


def validate_glb(path):
    size = path.stat().st_size
    if not 28 <= size <= CAP:
        raise ValueError(f"Invalid GLB size: {path}")
    with path.open("rb") as stream:
        magic, version, length, count, tag = struct.unpack("<4sIII4s", stream.read(20))
        if (magic, version, length, tag) != (b"glTF", 2, size, b"JSON") or count % 4 or count > size - 28:
            raise ValueError(f"Invalid GLB header: {path}")
        doc = json.loads(stream.read(count).decode("utf-8"))
        binary, kind = struct.unpack("<I4s", stream.read(8))
        payload = stream.read()
    buffers = doc.get("buffers", [])
    if (kind != b"BIN\x00" or binary % 4 or binary + count + 28 != size
            or doc["asset"]["version"] != "2.0" or len(buffers) != 1
            or not 0 < buffers[0]["byteLength"] <= binary < buffers[0]["byteLength"] + 4
            or any("uri" in item for item in buffers + doc.get("images", []))):
        raise ValueError(f"Expected self-contained GLB 2.0: {path}")
    primitives = [p for mesh in doc["meshes"] for p in mesh["primitives"]]
    if (not primitives or not doc.get("scenes") or not doc.get("nodes") or doc.get("skins")
            or not any("mesh" in node for node in doc["nodes"])):
        raise ValueError(f"Expected a static scene: {path}")
    for view in doc["bufferViews"]:
        if (view["buffer"] != 0 or view.get("byteOffset", 0) < 0 or view["byteLength"] <= 0
                or view.get("byteOffset", 0) + view["byteLength"] > buffers[0]["byteLength"]):
            raise ValueError(f"Invalid buffer view: {path}")

    def attribute(index, shape, formats):
        if not isinstance(index, int) or index < 0:
            raise ValueError(f"Invalid accessor: {path}")
        accessor = doc["accessors"][index]
        fmt = struct.Struct("<" + formats[accessor["componentType"]])
        if accessor["type"] != shape or accessor["bufferView"] < 0 or "sparse" in accessor:
            raise ValueError(f"Unsupported accessor: {path}")
        view = doc["bufferViews"][accessor["bufferView"]]
        stride = view.get("byteStride", fmt.size)
        offset = accessor.get("byteOffset", 0)
        length = accessor["count"]
        end = offset + (length - 1) * stride + fmt.size
        if length < 3 or offset < 0 or stride < fmt.size or end > view["byteLength"]:
            raise ValueError(f"Accessor outside buffer view: {path}")
        start = view.get("byteOffset", 0) + offset
        return length, (fmt.unpack_from(payload, start + i * stride) for i in range(length))

    for primitive in primitives:
        pos = primitive["attributes"]["POSITION"]
        if pos < 0 or primitive.get("mode", 4) != 4:
            raise ValueError(f"Expected triangles: {path}")
        vertices, points = attribute(pos, "VEC3", {5126: "3f"})
        if any(not all(map(math.isfinite, point)) for point in points):
            raise ValueError(f"Non-finite position: {path}")
        count = vertices
        if "indices" in primitive:
            count, indices = attribute(primitive["indices"], "SCALAR", {5121: "B", 5123: "H", 5125: "I"})
            if any(index >= vertices for index, in indices):
                raise ValueError(f"Index outside vertex array: {path}")
        if count % 3:
            raise ValueError(f"Incomplete triangle: {path}")


def ffmpeg(src, *args, input_args=()):
    result = subprocess.run(
        ["ffmpeg", "-nostdin", "-hide_banner", "-nostats", "-xerror",
         "-protocol_whitelist", "file,pipe", "-f", src.suffix[1:].lower(), *input_args, "-i", str(src), "-map", "0:a:0", *args],
        capture_output=True, timeout=600,
    )
    log = result.stderr.decode(errors="replace")
    if result.returncode:
        raise ValueError(f"{src}: {log[-600:]}")
    return log


def measure(src):
    log = ffmpeg(src, "-af", "loudnorm=I=-18.5:TP=-3:LRA=11:print_format=json", "-f", "null", "-")
    stats, _ = json.JSONDecoder().raw_decode(log[log.rindex("{"):])
    values = [float(stats[k]) for k in ("input_i", "input_tp", "input_lra", "input_thresh", "target_offset")]
    if not all(map(math.isfinite, values)):
        raise ValueError(f"Silent or unmeasurable audio: {src}")
    return values


def verify_audio(src, scratch, stats=None):
    with src.open("rb") as stream:
        header = stream.read(64)
    if (not header.startswith(b"OggS") or header[28:35] != b"\x01vorbis"
            or header[39] not in (1, 2) or int.from_bytes(header[40:44], "little") != 48000):
        raise ValueError(f"Expected mono/stereo 48 kHz Vorbis: {src}")
    loudness, peak, *_ = stats or measure(src)
    raw = scratch / "decoded.pcm"
    ffmpeg(src, "-f", "f32le", "-y", str(raw))
    import numpy as np
    from qa_sim import hum_scan

    samples = np.fromfile(raw, dtype="<f4").reshape(-1, header[39])
    seam = float(np.max(np.abs(samples[0] - samples[-1])))
    mono = samples.mean(axis=1)
    if len(mono) < hum_scan.FFT:
        mono = np.resize(mono, hum_scan.FFT)
    if hum_scan.is_hum(*hum_scan.probe(mono, 48000)):
        raise ValueError(f"Steady hum in {src}")
    print(f"{src.name} {loudness} LUFS {peak} dBTP seam={seam:.6f}")
    if abs(loudness + 18.5) > 0.2 or peak > -1.8 or not seam <= 0.025:
        raise ValueError(f"Encoded audio outside delivery limits: {src}")


def normalize(src, dst, scratch):
    import numpy as np
    import wave

    raw = scratch / "source.pcm"
    ffmpeg(src, "-af", "highpass=f=35", "-ac", "2", "-ar", "48000", "-f", "f32le", "-y", str(raw))
    pcm = np.fromfile(raw, dtype="<f4").reshape(-1, 2)
    if len(pcm) < 24000:
        raise ValueError(f"Need at least half a second: {src}")
    # Overlap the tail with the head, then put the wrap inside that blend.
    n = min(48000, len(pcm) // 8)
    angle = np.linspace(0, np.pi / 2, n, dtype=np.float32)[:, None]
    blend = pcm[-n:] * np.cos(angle) + pcm[:n] * np.sin(angle)
    loop = np.concatenate((blend[n//2:], pcm[n:-n], blend[:n//2]))
    # Short guards suppress Vorbis edge transients on the decoded wrap.
    ramp = np.linspace(0, 1, 144)[:, None]
    loop[:144] *= ramp
    loop[-144:] *= ramp[::-1]
    loop *= 30000 / max(1.0, float(np.abs(loop).max()))
    master = scratch / "loop.wav"
    with wave.open(str(master), "wb") as wav:
        wav.setparams((2, 2, 48000, 0, "NONE", ""))
        wav.writeframes(loop.round().astype("<i2").tobytes())
    level, peak, spread, threshold, offset = measure(master)
    filters = (
        f"loudnorm=I=-18.5:TP=-3:LRA=11:measured_I={level}:measured_TP={peak}:"
        f"measured_LRA={spread}:measured_thresh={threshold}:offset={offset}:linear=true,"
        "aresample=48000"
    )
    # Lossy coding can shift integrated loudness. Correct against decoded
    # measurements, always re-encoding from the lossless loop.
    gain = 0.0
    ceiling = -2.8
    for _ in range(3):
        limit = 10 ** (ceiling / 20)
        chain = f"{filters},volume={gain}dB,alimiter=limit={limit}:level=false:latency=true"
        ffmpeg(master, "-af", chain, "-ar", "48000", "-c:a", "libvorbis", "-q:a", "4",
               "-fflags", "+bitexact", "-map_metadata", "-1", "-y", str(dst))
        stats = measure(dst)
        if abs(stats[0] + 18.5) <= 0.2 and stats[1] <= -1.8:
            break
        gain += -18.5 - stats[0]
        ceiling -= max(0, stats[1] + 1.8)
    verify_audio(dst, scratch, stats)


SFX_DIRS = ("sfx", "ui", "jingles", "one_shots", "craft")
SFX_RATE = 48000
SFX_CEILING = -2.5
# Generic pack names only. Never spread one recording across monster variants.
SFX_ALIASES = {
    "monster_growl": "mon_hunter_roar", "monster_scream": "mon_watcher_scream",
    "monster_hit": "sfx_hit", "footstep": "sfx_step", "gunshot": "sfx_shoot",
    "metal_door": "door_open_metal", "wood_door": "door_open_wood",
    "switch": "fuse_box_close", "switch_on": "sfx_flashlight_on",
    "switch_off": "sfx_flashlight_off", "ui_mechanical_click": "sfx_ui_confirm_click",
    "ui_mechanical_hover": "sfx_ui_hover_tick", "thunder": "thunder_far",
    "heartbeat": "heartbeat_low_loop", "breath": "breath_low_loop",
}


def sfx_targets(comfort):
    for folder in SFX_DIRS:
        for path in sorted((ROOT / AUDIO / folder).rglob("*.ogg")):
            yield path.relative_to(ROOT)
    if comfort:
        for path in sorted((ROOT / AUDIO / "menu_canon").glob("sfx_*.ogg")):
            yield path.relative_to(ROOT)


def sfx_key(name):
    words = re.findall(r"[a-z]+|[0-9]+", name.lower())
    aliases = {"mon": "monster", "monsters": "monster", "footsteps": "footstep",
               "gunshots": "gunshot", "doors": "door", "switches": "switch"}
    return sorted(aliases.get(w, w) for w in words if w != "sfx")


def match_sfx(src, mapping, targets):
    name = src.as_posix()
    # Explicit mappings are exact and can only name an existing allowed target.
    explicit = name in mapping
    stem = mapping.pop(name, src.stem.lower())
    matches = [p for p in targets if stem in (p.stem, p.relative_to(AUDIO).as_posix(), p.as_posix())]
    if not matches and not explicit:
        for key in (sfx_key(src.with_suffix("").as_posix()), sfx_key(stem)):
            matches = [p for p in targets if sfx_key(p.stem) == key]
            if not matches:
                aliases = {v for k, v in SFX_ALIASES.items() if sfx_key(k) == key}
                matches = [p for p in targets if p.stem in aliases]
            if matches:
                break
    if len(matches) != 1:
        raise ValueError(f"Unknown or ambiguous SFX destination for {name}, use --map")
    return matches[0]


def validate_sfx_credit(row):
    validate_credit(row, False)
    if row.get("field_recording") is not True:
        raise ValueError("SFX require field_recording: true in licenses.json")


def is_sfx_loop(path):
    return path.stem.endswith("_loop") or path.stem == "amb_wind"


def vorbis_loop_frames(src):
    # Short, single-page Vorbis inputs can lose 128 frames to decoder
    # padding. The final Ogg page's granule position gives the exact end.
    with src.open("rb") as handle:
        if handle.read(35)[28:] != b"\x01vorbis":
            return None
        handle.seek(max(0, src.stat().st_size - 65536))
        tail = handle.read()
    page = tail.rfind(b"OggS")
    if page < 0 or len(tail) - page < 27 or not tail[page + 5] & 4:
        raise ValueError(f"Missing final Vorbis page: {src}")
    return struct.unpack_from("<Q", tail, page + 6)[0]


def sfx_pcm(src, scratch, filters, input_args=()):
    import numpy as np

    raw = scratch / "decoded.f32le"
    log = ffmpeg(src, "-af", filters + ",aformat=channel_layouts=mono|stereo,ebur128=peak=true",
                 "-f", "f32le", "-y", str(raw), input_args=input_args)
    layout = re.search(r"Audio: pcm_f32le, 48000 Hz, (mono|stereo)", log)
    summary = log.rpartition("Summary:")[2]
    peak = re.search(r"Peak:\s+(-?[\d.]+) dBFS", summary)
    level = re.search(r"I:\s+(-?[\d.]+) LUFS", summary)
    if not layout or not peak or not level:
        raise ValueError(f"Cannot measure SFX: {src}")
    pcm = np.fromfile(raw, dtype="<f4").reshape(-1, 1 if layout[1] == "mono" else 2)
    if not len(pcm) or not np.isfinite(pcm).all() or np.max(np.abs(pcm)) < 1e-7:
        raise ValueError(f"Empty or silent SFX: {src}")
    # R128 gates clips shorter than 400 ms. Use their actual RMS instead.
    loudness = float(level[1])
    if loudness <= -70:
        loudness = 10 * math.log10(float(np.mean(pcm ** 2, dtype=np.float64)))
    return pcm, loudness, float(peak[1])


def check_sfx(src, scratch, *, correct_dc=False):
    import numpy as np

    with src.open("rb") as handle:
        header = handle.read(44)
    if (len(header) != 44 or not header.startswith(b"OggS") or header[28:35] != b"\x01vorbis" or header[39] not in (1, 2)
            or int.from_bytes(header[40:44], "little") != SFX_RATE):
        raise ValueError(f"Expected mono/stereo 48 kHz Vorbis: {src}")
    pcm, _, peak = sfx_pcm(src, scratch, "anull")
    dc = pcm.mean(axis=0, dtype=np.float64)
    seam = float(np.max(np.abs(pcm[0] - pcm[-1])))
    loop = is_sfx_loop(src)
    if not correct_dc and np.max(np.abs(dc)) >= 0.001:
        raise ValueError(f"SFX DC offset: {src} {dc}")
    if (loop and seam > 0.037) or (not loop and np.max(np.abs(pcm[[0, -1]])) > 0.05):
        raise ValueError(f"SFX boundary failure: {src} seam={seam:.6f}")
    return peak, seam, dc


def sfx_target(rel):
    if rel.stem.startswith(("ui_", "sfx_ui_")) or "ui" in rel.parts:
        return -25.0
    if "footsteps" in rel.parts or "step" in rel.stem:
        return -23.0
    if is_sfx_loop(rel):
        return -24.0
    if "weapons" in rel.parts or rel.stem.startswith(("mon_", "monster_", "shot_")):
        return -20.0
    return -22.0


def master_sfx(src, rel, scratch, ingest, comfort):
    import numpy as np

    chain = "aresample=48000,highpass=f=35"
    if comfort:
        chain += ",equalizer=f=3800:t=q:w=1:g=-3,lowpass=f=11500"
    input_args = ()
    if is_sfx_loop(rel) and src.suffix.lower() == ".ogg":
        frames = vorbis_loop_frames(src)
        if frames is not None:
            chain = f"atrim=end_sample={frames},asetpts=PTS-STARTPTS," + chain
            input_args = ("-flags2", "+skip_manual")
    pcm, level, peak = sfx_pcm(src, scratch, chain, input_args)
    # Keep every loop frame. Both ends meet at zero with zero slope.
    n = SFX_RATE * 5 // 1000
    if len(pcm) < 2 * n:
        raise ValueError(f"SFX too short: {src}")
    envelope = np.ones((len(pcm), 1), dtype=np.float32)
    ramp = np.sin(np.linspace(0, math.pi / 2, n)) ** 2
    envelope[:n, 0], envelope[-n:, 0] = ramp, ramp[::-1]
    pcm -= np.average(pcm, axis=0, weights=envelope[:, 0])
    pcm *= envelope
    raw = scratch / "master.f32le"
    dst = scratch / rel
    dst.parent.mkdir(parents=True, exist_ok=True)
    gain = min(sfx_target(rel) - level if ingest else 0.0, SFX_CEILING - 0.5 - peak)
    # Keep more than one audio page even for clicks. On a single-page
    # Vorbis stream FFmpeg may discard 128 tail frames on the next decode.
    page_us = min(1_000_000, len(pcm) * 250_000 // SFX_RATE)
    # Correct codec overshoot from the lossless master, never a previous encode.
    for _ in range(4):
        pcm.tofile(raw)
        ffmpeg(raw, "-af", f"volume={gain:.6f}dB", "-c:a", "libvorbis", "-q:a", "4",
               "-fflags", "+bitexact", "-map_metadata", "-1", "-page_duration", str(page_us), "-y", str(dst),
               input_args=("-ar", str(SFX_RATE), "-ac", str(pcm.shape[1])))
        if is_sfx_loop(rel) and vorbis_loop_frames(dst) != len(pcm):
            raise ValueError(f"Loop length changed during encoding: {rel}")
        encoded_peak, seam, dc = check_sfx(dst, scratch, correct_dc=True)
        if encoded_peak <= SFX_CEILING - 0.1 and np.max(np.abs(dc)) < 0.001:
            print(f"{src.name} -> {rel.as_posix()} peak={encoded_peak:.1f} dBTP seam={seam:.6f}")
            return dst
        pcm -= envelope * dc / (envelope.mean() * 10 ** (gain / 20))
        if encoded_peak > SFX_CEILING - 0.1:
            gain -= encoded_peak - SFX_CEILING + 0.5
    raise ValueError(f"Encoded SFX outside peak/DC limits: {rel} {encoded_peak} dBTP {dc}")


def stage_sfx(folder, comfort, mapping, credits, pending, scratch):
    sources = {}
    if folder:
        licenses = read_json(folder / "licenses.json")
        targets = list(sfx_targets(False))
        for src in sorted(folder.rglob("*")):
            if not src.is_file() or src.suffix.lower() not in (".wav", ".ogg", ".flac", ".mp3"):
                continue
            if not src.resolve().is_relative_to(folder.resolve()):
                raise ValueError(f"Source outside pack: {src}")
            name = src.relative_to(folder)
            rel = match_sfx(name, mapping, targets)
            if rel in sources:
                raise ValueError(f"Multiple sources for {rel}")
            row = licenses.get(name.as_posix(), licenses.get("*"))
            validate_sfx_credit(row)
            sources[rel] = src
            credits[rel.as_posix()] = dict(row, source_sha256=digest(src))
        if not sources:
            raise ValueError(f"No SFX inputs in {folder}")
    # Combined modes process each destination just once, including replacements.
    destinations = sorted(sfx_targets(True) if comfort else sources)
    if not destinations:
        raise ValueError("No installed SFX found")
    for rel in destinations:
        installed = ROOT / rel
        if installed.resolve() != installed or not installed.is_file():
            raise ValueError(f"Invalid SFX path: {rel}")
        row = credits.get(rel.as_posix())
        if row is not None and rel not in sources:
            validate_sfx_credit(row)
            if row["sha256"] != digest(installed):
                raise ValueError(f"Changed SFX master: {rel}")
        pending[rel] = master_sfx(sources.get(rel, installed), rel, scratch, rel in sources, comfort)
        if row is not None:
            row["sha256"] = digest(pending[rel])


def tokens(name):
    split = re.sub(r"([a-z])([A-Z])", r"\1 \2", name)
    return sorted(re.findall("[a-z]+", split.lower()))


def match_model(stem):
    words = tokens(stem)
    scores = []
    for key in KEYS:
        target = tokens(key)
        score = difflib.SequenceMatcher(None, "".join(words), "".join(target)).ratio()
        if set(target) <= set(words):
            score = 1.0
        scores.append((score, key))
    scores.sort(reverse=True)
    if scores[0][0] >= 0.8 and scores[0][0] - scores[1][0] >= 0.08:
        return scores[0][1]
    return None


def inventory(credits, audit, verify):
    targets = {}
    for folder in AUDIO_DIRS:
        for path in sorted((ROOT / AUDIO / folder).glob("*.ogg")):
            rel = path.relative_to(ROOT)
            checksum = digest(path)
            row = credits.get(rel.as_posix())
            kind = "UNKNOWN"
            if row is not None:
                validate_credit(row, True, folder.startswith("ambience/") and "field_recording" in row)
                if checksum != row["sha256"]:
                    raise ValueError(f"Changed master: {rel}")
                kind = "HUMAN"
            elif BASELINE.get(path.stem) == checksum:
                kind = "HUMAN" if path.stem.startswith("scott_buckley_") else "SYNTH"
            elif SUPPLEMENTAL.get(path.stem) == checksum:
                kind = "SUPPLEMENTAL"
            if verify and kind == "UNKNOWN":
                raise ValueError(f"Missing or unverified audio credit: {rel}")
            if audit:
                print(kind, rel.as_posix())
            if kind in ("SYNTH", "SUPPLEMENTAL"):
                targets[path.stem] = rel
    return targets


def verify_installed(credits, scratch):
    sfx = set(sfx_targets(False))
    for rel, row in credits.items():
        path = ROOT / rel
        if path.is_symlink() or path.resolve() != path or not path.is_file():
            raise ValueError(f"Invalid installed path: {rel}")
        model = path.parent == ROOT / MODELS and path.suffix == ".glb" and path.stem in KEYS
        if path.relative_to(ROOT) in sfx:
            validate_sfx_credit(row)
            if digest(path) != row["sha256"] or check_sfx(path, scratch)[0] > SFX_CEILING:
                raise ValueError(f"Invalid SFX master: {rel}")
            continue
        if not model and (path.parent not in {ROOT / AUDIO / d for d in AUDIO_DIRS}
                          or path.suffix != ".ogg"):
            raise ValueError(f"Unexpected destination: {rel}")
        validate_credit(row, not model, "ambience" in path.parts and "field_recording" in row)
        if digest(path) != row["sha256"]:
            raise ValueError(f"Checksum mismatch: {rel}")
        if model:
            validate_glb(path)
        else:
            verify_audio(path, scratch)
    for path in (ROOT / MODELS).glob("*.glb"):
        if path.relative_to(ROOT).as_posix() not in credits:
            raise ValueError(f"Missing license record: {path}")


def stage(folder, music, mapping, targets, credits, pending, scratch, field=False):
    if not folder.is_dir():
        raise ValueError(f"Missing pack directory: {folder}")
    licenses = read_json(folder / "licenses.json")
    extensions = {".ogg", ".mp3", ".wav", ".flac"} if music else {".glb"}
    before = len(pending)
    for src in sorted(folder.rglob("*")):
        if not src.is_file() or src.suffix.lower() not in extensions:
            continue
        name = src.relative_to(folder).as_posix()
        if not src.resolve().is_relative_to(folder.resolve()):
            raise ValueError(f"Source outside pack: {src}")
        if name in mapping:
            key = mapping.pop(name)
        elif music:
            key = src.stem.lower()
        else:
            key = match_model(src.stem)
            if not key:
                print("UNMATCHED", name)
                continue
        if music:
            if key not in targets:
                raise ValueError(f"Expected an existing synth track stem for {name}: {key}")
            rel = targets[key]
            if field and "ambience" not in rel.parts:
                raise ValueError(f"Expected district or weather recording: {name}")
        else:
            if key not in KEYS:
                raise ValueError(f"Unknown model key: {key}")
            rel = MODELS / (key + ".glb")
        if rel in pending:
            raise ValueError(f"Multiple sources for {rel}")
        row = licenses.get(name, licenses.get("*"))
        validate_credit(row, music, field)
        dest = scratch / rel.name
        print(f"{src} -> {rel.as_posix()}")
        if music:
            checksum = digest(src)
            if checksum in (BASELINE | SUPPLEMENTAL).values():
                raise ValueError(f"Refusing known synth master: {src}")
            normalize(src, dest, scratch)
        else:
            if src.stat().st_size > CAP:
                raise ValueError(f"GLB exceeds budget: {src}")
            shutil.copyfile(src, dest)
            validate_glb(dest)
            checksum = digest(dest)
        pending[rel] = dest
        credits[rel.as_posix()] = dict(row, source_sha256=checksum, sha256=digest(dest))
    if len(pending) == before:
        raise ValueError(f"No matched inputs in {folder}")


TEXTURES = Path("assets/textures")
# Pack stem -> shipped PBR stem, mean roughness.
SURFACES = {
    "asphalt_wet": ("wet_asphalt", 0.33),
    "facade_concrete": ("panel_facade", 0.79),
    "brick_wall": ("painted_brick", 0.76),
    "rusted_metal": ("rusted_metal", 0.63),
    "park_ground": ("dead_grass", 0.91),
    "monster_hide": ("organic_wet", 0.42),
    "wood_planks": ("plywood", 0.69),
    "ceramic_tile": ("ceramic_tile", 0.36),
    "sidewalk_slabs": ("cracked_concrete", 0.84),
}
SCREENS = ("loading_bg", "death_bg", "ending_light_bg", "ending_dark_bg",
           "ending_survivor_bg", "workbench_bg")
ICON = Path("assets/store/play_icon_512.png")
SKY = TEXTURES / "sky/night_sky_panorama_4096x2048.webp"


def tile_edges(rgb, axes):
    import numpy as np

    # Feather opposite borders together with zero slope at both ends.
    for axis in axes:
        rows = rgb.swapaxes(axis, 0)
        n = len(rows) // 12
        weight = (0.25 * (1 + np.cos(np.linspace(0, np.pi, n))))[:, None, None]
        left, right = rows[:n], rows[:-n-1:-1]
        change = (right - left) * weight
        left += change
        right -= change


def surface_maps(rgb, roughness):
    import numpy as np
    from PIL import Image

    tile_edges(rgb, (0, 1))
    height = rgb @ np.array([0.2126, 0.7152, 0.0722], dtype=np.float32) / 255

    def sobel(axis):
        smooth = 2 * height + np.roll(height, 1, 1-axis) + np.roll(height, -1, 1-axis)
        return (np.roll(smooth, -1, axis) - np.roll(smooth, 1, axis)) / 8

    # Image rows point down, OpenGL tangent +Y points up.
    normal = np.stack((-3 * sobel(1), 3 * sobel(0), np.ones_like(height)), axis=-1)
    normal /= np.linalg.norm(normal, axis=-1, keepdims=True)
    rough = np.clip(roughness + 0.38 * (height.mean() - height), 0.12, 0.98)
    return {
        "albedo": Image.fromarray(rgb.round().astype("uint8")),
        "normal": Image.fromarray(((normal + 1) * 127.5).round().astype("uint8")),
        "roughness": Image.fromarray((rough * 255).round().astype("uint8")),
    }


def stage_images(folder, screens, pending, scratch):
    import numpy as np
    from PIL import Image, ImageOps

    def save(image, rel):
        if rel in pending:
            raise ValueError(f"Duplicate destination: {rel}")
        dst = scratch / rel
        dst.parent.mkdir(parents=True, exist_ok=True)
        image.save(dst, quality=92, method=5)
        pending[rel] = dst
        print(f"{src} -> {rel.as_posix()}")

    allowed = (*SCREENS, "app_icon_1024") if screens else (*SURFACES, "night_sky")
    before = len(pending)
    for src in sorted(folder.rglob("*")):
        key = src.stem.lower()
        if key not in allowed or src.suffix.lower() not in {".png", ".jpg", ".jpeg", ".webp"}:
            continue
        if not src.is_file() or not src.resolve().is_relative_to(folder.resolve()):
            raise ValueError(f"Invalid image source: {src}")
        size = (1280, 720) if screens else (1024, 1024)
        if key == "app_icon_1024":
            size = (512, 512)
        elif key == "night_sky":
            size = (2048, 1024)
        with Image.open(src) as original:
            image = ImageOps.fit(ImageOps.exif_transpose(original).convert("RGB"), size, Image.Resampling.LANCZOS)
        if screens:
            if key == "app_icon_1024":
                for rel in (Path("icon.png"), ICON, ICON.with_suffix(".webp")):
                    save(image, rel)
            else:
                save(image, TEXTURES / "screens" / (key + ".webp"))
            continue
        rgb = np.array(image, dtype=np.float32)
        if key == "night_sky":
            tile_edges(rgb, (1,))
            mean = float(rgb.mean(axis=(0, 1)) @ [0.2126, 0.7152, 0.0722])
            rgb *= 16 / max(mean, 16)
            save(Image.fromarray(rgb.astype("uint8")), SKY)
            with Image.open(pending[SKY]) as encoded:
                if np.asarray(encoded.convert("L")).mean() > 18:
                    raise ValueError("Encoded night sky too bright")
            continue
        stem, roughness = SURFACES[key]
        for channel, layer in surface_maps(rgb, roughness).items():
            suffix = "rough" if channel == "roughness" else channel
            save(layer, TEXTURES / "pbr" / f"{stem}_{suffix}.webp")
            if key in ("asphalt_wet", "facade_concrete"):
                save(layer, TEXTURES / "visual_v2" / f"{key}_{channel}_v2.webp")
                save(layer, TEXTURES / "world_craft" / f"{key}_{channel}.webp")
    if len(pending) == before:
        raise ValueError(f"No matched images in {folder}")


def license_report(credits):
    lines = ["# Real audio credits", "", "Edited, crossfaded and normalized to 48 kHz Vorbis.", ""]
    for rel, row in sorted(credits.items()):
        if rel.endswith(".ogg"):
            lines.append(f"- `{rel}` — {row['author']} ({row['license']}) — {row['source']}")
    return "\n".join(lines) + "\n"


def check_budget(pending):
    excluded = {".git", ".godot", "_backup_raw_media", "build"}
    size = sum(p.stat().st_size for p in ROOT.rglob("*")
               if not excluded.intersection(p.relative_to(ROOT).parts) and p.is_file())
    for rel, src in pending.items():
        path = ROOT / rel
        if path.resolve() != path or path.is_symlink():
            raise ValueError(f"Refusing redirected output: {path}")
        size += src.stat().st_size - (path.stat().st_size if path.exists() else 0)
    print(f"Projected active repo: {size / 1024**2:.3f} / 75 MiB")
    if size > CAP:
        raise ValueError("Active repo exceeds 75 MiB")


def install(pending, scratch):
    backups = {}
    try:
        for rel, staged in pending.items():
            path = ROOT / rel
            path.parent.mkdir(parents=True, exist_ok=True)
            backup = scratch / f"{len(backups)}.bak"
            if path.exists():
                shutil.copy2(path, backup)
            with tempfile.NamedTemporaryFile(dir=path.parent, delete=False) as temp:
                local = Path(temp.name)
            try:
                shutil.copyfile(staged, local)
                os.replace(local, path)
                backups[path] = backup
            finally:
                local.unlink(missing_ok=True)
    except BaseException:
        for path, backup in backups.items():
            if backup.exists():
                shutil.copy2(backup, path)
            else:
                path.unlink(missing_ok=True)
        raise


def main():
    parser = argparse.ArgumentParser(
        description="Import GLBs, textures, screens and real audio. Images need Pillow and NumPy. Audio needs FFmpeg and NumPy.",
        epilog=(
            'Each model or audio pack needs licenses.json keyed by relative filename or "*", e.g. '
            '{"*":{"author":"Composer","source":"https://example.org/album",'
            '"license":"CC-BY-4.0","human_composed":true}}. Models require CC0 or CC0-1.0. '
            'Music and ambience also accept CC-BY-4.0. For ambience replace human_composed with field_recording. Verify provenance and attribution manually. '
            'Example map: {"Pine A.glb":"tree_pine","Track.wav":"park_dark"}. '
            'Unmatched models are skipped. Music names must match synth stems or be mapped. '
            'SFX require CC0 or CC0-1.0 and "field_recording":true. Match existing stems or '
            'category names (e.g. monster/growl.wav, metal_door_open.wav), or map a filename '
            'to a stem or audio-relative path, e.g. {"take.wav":"sfx/weapons/rifle_fire.ogg"}.'
        ),
    )
    parser.add_argument("--models-dir", type=Path)
    parser.add_argument("--music-dir", type=Path)
    parser.add_argument("--ambience-dir", type=Path, help="District and weather recordings by target stem")
    parser.add_argument("--sfx-dir", type=Path, help="Import CC0 field recordings (WAV, FLAC, OGG, MP3)")
    parser.add_argument("--comfort-master-sfx", action="store_true",
                        help="Soften existing SFX including only sfx_*.ogg in menu_canon")
    parser.add_argument("--textures-dir", type=Path, help="PNG/JPEG/WebP: " + ", ".join((*SURFACES, "night_sky")))
    parser.add_argument("--screens-dir", type=Path, help="PNG/JPEG/WebP: " + ", ".join((*SCREENS, "app_icon_1024")))
    parser.add_argument("--map", type=Path, help="JSON mapping relative filenames to canonical stems")
    parser.add_argument("--dry-run", action="store_true", help="Stage and validate without installing")
    parser.add_argument("--verify-only", action="store_true", help="Check installed and supplied packs without writing")
    parser.add_argument("--audit-synth-audio", action="store_true", help="List release and imported masters without writing")
    args = parser.parse_args()
    if not any((args.models_dir, args.music_dir, args.ambience_dir, args.sfx_dir, args.comfort_master_sfx,
                args.textures_dir, args.screens_dir, args.verify_only, args.audit_synth_audio, args.dry_run)):
        parser.error("Supply a pack directory or a read-only mode")
    credits = read_json(ROOT / CREDITS) if (ROOT / CREDITS).exists() else {}
    targets = inventory(credits, args.audit_synth_audio, args.verify_only)
    mapping = read_json(args.map) if args.map else {}
    pending = {}
    with tempfile.TemporaryDirectory(prefix="real-assets-") as temp:
        scratch = Path(temp)
        if args.verify_only:
            verify_installed(credits, scratch)
        for folder, music in ((args.models_dir, False), (args.music_dir, True)):
            if folder:
                stage(folder, music, mapping, targets, credits, pending, scratch)
        if args.ambience_dir:
            stage(args.ambience_dir, True, mapping, targets, credits, pending, scratch, field=True)
        if args.sfx_dir or args.comfort_master_sfx:
            stage_sfx(args.sfx_dir, args.comfort_master_sfx, mapping, credits, pending, scratch)
        if mapping:
            raise ValueError(f"Unused mappings: {sorted(mapping)}")
        if any(rel.as_posix() in credits for rel in pending):
            manifest = scratch / CREDITS.name
            manifest.write_text(json.dumps(credits, sort_keys=True, indent=2) + "\n", encoding="utf-8")
            pending[CREDITS] = manifest
        if args.music_dir or args.ambience_dir or args.sfx_dir:
            report = scratch / LICENSES.name
            report.write_text(license_report(credits), encoding="utf-8")
            pending[LICENSES] = report
        for folder, screens in ((args.textures_dir, False), (args.screens_dir, True)):
            if folder:
                stage_images(folder, screens, pending, scratch)
        check_budget(pending)
        if pending and not (args.verify_only or args.dry_run or args.audit_synth_audio):
            install(pending, scratch)
            print(f"Installed {len(pending)} files")


if __name__ == "__main__":
    try:
        main()
    except (OSError, ValueError, TypeError, AttributeError, LookupError, struct.error, subprocess.SubprocessError) as exc:
        raise SystemExit(f"Import failed: {exc}") from exc
