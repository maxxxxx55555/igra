#!/usr/bin/env python3
# Real asset pack importer. Authorship must be attested by the rights holder.
import argparse
import difflib
import hashlib
import io
import json
import math
import os
from pathlib import Path
import re
import shutil
import struct
import subprocess
import tempfile
import zipfile
from typing import NamedTuple
from urllib.parse import quote, urljoin, urlsplit
from urllib.request import HTTPRedirectHandler, Request, build_opener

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
PROJECT_AUDIO_DIRS = frozenset({
    AUDIO / "ambience",
    AUDIO / "ambience/district_details",
    AUDIO / "menu_canon",
})
PROJECT_AUDIO_LICENSES = frozenset({
    "Project original (no separate license documented)",
    "Project arrangement with CC-BY-4.0 excerpts (Hymn / Moonlight)",
})
PROJECT_AUDIO_RATES = frozenset({16000, 22050, 32000, 44100, 48000})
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
    return dict(ok=True, lufs=loudness, true_peak_dbtp=peak, seam_delta=round(seam, 6),
                sample_peak_dbfs=round(20 * math.log10(float(abs(samples).max())), 2),
                dc_offset=round(float(abs(samples.mean(axis=0)).max()), 7))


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


# Only named members are read. The upstream ZIP names are versioned on Kenney's
# asset pages. Pin individual CC0 mirrors for offline publisher outages.
CC0_ARCHIVE = "https://raw.githubusercontent.com/lavenderdotpet/CC0-Public-Domain-Sounds/f2b6264f9ab89fabc266914c3654685d68c5a39b/"
KENNEY = {
    "impact-sounds": ("kenney_impactsounds", (
        "footstep_concrete_000 footstep_concrete_001 footstep_concrete_002 footstep_concrete_003 "
        "footstep_grass_000 footstep_grass_001 footstep_grass_002 "
        "footstep_wood_000 footstep_wood_001 footstep_wood_002 impactPunch_heavy_000 "
        "impactGlass_light_000 impactMetal_heavy_000 impactMetal_light_000 impactWood_heavy_000 "
        "impactPlate_light_000 impactBell_heavy_000 impactSoft_heavy_000"
    )),
    "interface-sounds": ("kenney_interfacesounds", "click_001 scratch_001 switch_002"),
    "rpg-audio": ("kenney_rpgaudio", (
        "metalClick metalLatch beltHandle1 cloth1 clothBelt drawKnife1 dropLeather "
        "doorOpen_1 doorClose_1 handleCoins creak1 bookClose"
    )),
    "sci-fi-sounds": ("sci-fi-sounds", "impactMetal_000"),
    "ui-audio": ("kenney_uiaudio", "mouseclick1 switch1 switch2"),
}
FIREARMS = "https://raw.githubusercontent.com/petroulacl/fps-asset-kit/a19b7458a593598211c95ec46ef4eb4b6d1f94d7/sfx/firearm_sfx/Prepared%20SFX%20Library/"
HORROR = "https://raw.githubusercontent.com/chunkymusk/nightfall-horror-pack/eb62e94f8d2606f780ae36dd8e095bfa3641f3ce/sources/sounds/raw/"


def cc0_sources():
    # Local names are stable recipe identifiers, independent of archive layout.
    for slug, (directory, names) in KENNEY.items():
        for name in names.split():
            yield name, "Kenney", CC0_ARCHIVE + directory + "/Audio/" + name + ".ogg", slug
    for folder, names in {
        "warfork-cc0/sounds/world": "ft_step_met1 ft_step_met2 ft_step_met3",
        "100-cc0-sfx-2": "sfx100v2_thunder_01 sfx100v2_footstep_wet_01 sfx100v2_footstep_wet_02 sfx100v2_footstep_wet_03",
        "75-cc0-breaking-falling-hit-sfx": "bfh1_rock_falling_01 bfh1_rock_falling_02 bfh1_rock_falling_03",
        "40-cc0-water-splash-slime-sfx": "splash_03 slime_04",
        "80-CC0-creature-SFX": "breath howl grunt_01 roar_02 barking_01 hurt_01 bug_01",
        "100-CC0-wood-metal-SFX": "metal_open_01 metal_close_01 metal_slam_01 hammer_01 wood_cracking_01",
        "30-cc0-sfx-loops": "machine_02 rain",
    }.items():
        for name in names.split():
            yield name, folder + " (CC0 archive)", CC0_ARCHIVE + folder + "/" + name + ".ogg", None
    for name, path in {
        "growl": "beast_or_animal/Growl 1.wav", "rasp": "beast_or_animal/Growl 2.wav",
        "scrape": "Micro Pack - Kitchen Knives/Big Knife - Scrape 1.wav",
        "pluck": "bb - Novice Cello (Nov 2021)/D3 - Pluck 1.wav",
        "bow": "bb - Novice Cello (Nov 2021)/C2 - Sforzando 1.wav",
    }.items():
        yield name, path.split("/")[0] + " (CC0 archive)", CC0_ARCHIVE + quote(path), None
    for name, path in {"pistol": "1911/A_34P.wav", "rifle": "AK-47/C_27P.wav", "shotgun": "Mossberg/N_26P.wav"}.items():
        yield name, "The Free Firearm Sound Library", FIREARMS + path, None
    yield "heartbeat", "bart (OpenGameArt)", HORROR + "oga_heartbeat.wav", None
    yield "hinge", "Creaky Door Hinge Spooky (OpenGameArt)", HORROR + "oga_door_creak.wav", None
    yield "scream", "Vinrax (OpenGameArt)", HORROR.replace("sources/sounds/raw/", "assets/nightfall/sounds/scare/") + "scream.ogg", None
    yield "wind", "Red Eclipse ambience", "https://raw.githubusercontent.com/Robj1925/free-sfx-library/813cc8a0956de622a273504a2d173e1462894e3b/sounds/redeclipse-ambience/eerie_wind.ogg", None


# SHA-256 over the ordered hex digests of the selected files (sorted by local
# filename). Reject substitutions even when they decode or include new credits.
PACK_DIGESTS = {
    "impact-sounds": "f9d13111013935d0db0151d96bb8a69516a495d7012cad067f3001b3e5946417",
    "interface-sounds": "601ca8683a1442df0412e83eec7aca083b9561ae6d01106179175aacab45769b",
    "rpg-audio": "d01f65218e875ebec7552b8ad98a8c9bb1473d84ea837bc98722755a35b3facd",
    "sci-fi-sounds": "9729206fea43bff8045fae0664136b218eed8946f34128e9995415ca5a9f5309",
    "ui-audio": "fa810d82dfb661ede3d9060e685513c1fd4180eec07b03a1c1b52eeedf9c9fd6",
    None: "d1d89583ecb778c52d38e8732aad5b477b1b737160cbfc74074dbcdeb1bd74bb",
}


def check_pack_digest(slug, hashes):
    joined = "".join(hashes[k] for k in sorted(hashes))
    if hashlib.sha256(joined.encode("ascii")).hexdigest() != PACK_DIGESTS[slug]:
        raise ValueError(f"Unexpected CC0 recordings in {slug or 'supplemental pack'}")


def check_pack_manifest(licenses):
    groups = {slug: {} for slug in PACK_DIGESTS}
    for key, _, url, slug in cc0_sources():
        name = key + Path(url).suffix
        groups[slug][name] = licenses[name]["source_sha256"]
    if len(licenses) != sum(map(len, groups.values())):
        raise ValueError("Unexpected CC0 pack entries")
    for slug, hashes in groups.items():
        check_pack_digest(slug, hashes)


class NoRedirect(HTTPRedirectHandler):
    def redirect_request(self, req, fp, code, msg, headers, newurl):
        return None


def download(url, limit, page=False):
    if urlsplit(url).netloc not in {"kenney.nl", "www.kenney.nl", "raw.githubusercontent.com"} or not url.startswith("https://"):
        raise ValueError(f"Unexpected CC0 source: {url}")
    request = Request(url, headers={"User-Agent": "RealAssetsImporter/1.0"})
    with build_opener(NoRedirect).open(request, timeout=35) as response:
        mime = response.headers.get_content_type()
        if response.status != 200 or (mime == "text/html") != page:
            raise ValueError(f"Unexpected HTTP {response.status} {mime}: {url}")
        data = response.read(limit + 1)
        if not data or len(data) > limit or len(data) != int(response.headers.get("Content-Length", len(data))):
            raise ValueError(f"Empty, oversized or truncated download: {url}")
        return data


def kenney_pack(slug):
    page = "https://kenney.nl/assets/" + slug
    html = download(page, 2 << 20, page=True).decode()
    for link in re.findall(r"""(?:href|data-url)=["']([^"']+\.zip)["']""", html):
        url = urljoin(page, link)
        if f"/assets/{slug}/" not in url or urlsplit(url).hostname not in {"kenney.nl", "www.kenney.nl"}:
            continue
        with zipfile.ZipFile(io.BytesIO(download(url, 48 << 20))) as archive:
            files = {}
            for info in archive.infolist():
                path = Path(info.filename.replace("\\", "/"))
                if path.name == "License.txt" or (path.parent.name == "Audio" and path.suffix == ".ogg"):
                    if path.name in files or info.file_size > 16 << 20 or info.file_size + sum(map(len, files.values())) > 64 << 20:
                        raise ValueError(f"Unsafe pack member: {path}")
                    if path.name == "License.txt" or path.stem in KENNEY[slug][1].split():
                        files[path.name] = archive.read(info)
            if b"creativecommons.org/publicdomain/zero/1.0" not in files.get("License.txt", b"").lower():
                raise ValueError(f"No CC0 1.0 license in {url}")
            files.pop("License.txt")
            check_pack_digest(slug, {name: hashlib.sha256(blob).hexdigest() for name, blob in files.items()})
            return url, files
    raise ValueError(f"No direct ZIP link at {page}")


def probe_sfx(path):
    with path.open("rb") as file:
        header = file.read(12)
    ogg = path.suffix == ".ogg"
    if not (header.startswith(b"OggS") if ogg else header[:4] == b"RIFF" and header[8:] == b"WAVE"):
        raise ValueError(f"Invalid audio signature: {path}")
    if ogg and vorbis_loop_frames(path) is None:
        raise ValueError(f"Missing Vorbis header: {path}")
    result = subprocess.run([
        "ffprobe", "-v", "error", "-protocol_whitelist", "file", "-f", path.suffix[1:],
        "-show_entries", "stream=codec_name,channels,sample_rate,duration", "-of", "json", str(path)
    ], capture_output=True, timeout=30)
    if result.returncode or result.stderr:
        raise ValueError(f"ffprobe rejected {path}")
    stream, = json.loads(result.stdout)["streams"]
    if (not stream["codec_name"].startswith("vorbis" if ogg else "pcm_")
            or stream["channels"] not in (1, 2) or not 8000 <= int(stream["sample_rate"]) <= 192000
            or not 0.01 <= float(stream["duration"]) <= 90):
        raise ValueError(f"Unsupported audio: {path} {stream}")
    # Probe alone can accept broken packets after an intact header.
    log = ffmpeg(path, "-v", "error", "-f", "null", "-")
    if log.strip():
        raise ValueError(f"Decode error in {path}: {log[-300:]}")


def fetch_cc0(folder):
    folder = folder.resolve()
    if folder.is_relative_to(ROOT / "assets") or (folder.exists() and any(folder.iterdir())):
        raise ValueError("Use a new or empty CC0 download directory outside assets")
    folder.parent.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(dir=folder.parent, prefix=".cc0-") as temp:
        stage = Path(temp)
        packs = {}
        for slug in KENNEY:
            try:
                packs[slug] = kenney_pack(slug)
            except (OSError, ValueError, zipfile.BadZipFile) as exc:
                print(f"{slug}: {exc}, using pinned CC0 mirror")
        licenses = {}
        for key, author, url, slug in cc0_sources():
            name = Path(url).name
            dst = stage / (key + Path(name).suffix)
            if slug in packs and name in packs[slug][1]:
                archive, files = packs[slug]
                data = files[name]
                url = archive + "#Audio/" + name
            else:
                data = download(url, 16 << 20)
            dst.write_bytes(data)
            probe_sfx(dst)
            licenses[dst.name] = dict(author=author, source=url, license="CC0-1.0",
                                      source_sha256=digest(dst), pack="cc0-foley-v1")
        check_pack_manifest(licenses)
        (stage / "licenses.json").write_text(json.dumps(licenses, indent=2) + "\n", encoding="utf-8")
        if folder.exists():
            folder.rmdir()
        stage.rename(folder)
        print(f"Verified {len(licenses)} CC0 sources in {folder}")


# Body, accent, playback rate, maximum length (s), accent offset (ms), accent dB.
# All layers come from recordings. Offsets are in the final output timebase.
class Take(NamedTuple):
    body: str
    accent: str
    rate: float
    seconds: float
    delay: int = 12
    trim: float = -9


THUD = "impactSoft_heavy_000"
BONE = "wood_cracking_01"
IRON = "impactMetal_heavy_000"
TICK = "impactMetal_light_000"
BELL = "impactBell_heavy_000"
WET = "sfx100v2_footstep_wet_0"
STONE = "footstep_concrete_00"
GRIT = "bfh1_rock_falling_0"
THUNDER = "sfx100v2_thunder_01"
CREATURES = {
    # Voice, texture, weight, formant shift.
    "brute": ("growl", "impactPunch_heavy_000", THUD, .64),
    "tvar": ("roar_02", BONE, THUD, .71),
    "destroyer": ("growl", "impactMetal_000", THUD, .54),
    "burner": ("rasp", "scrape", GRIT + "2", .91),
    "hound": ("barking_01", "howl", "footstep_grass_002", .81),
    "hunter": ("roar_02", "growl", IRON, .78),
    "rotter": ("grunt_01", "slime_04", WET + "1", .76),
    "sniper": ("rasp", "metalLatch", "ft_step_met2", 1.08),
    "shadow": ("bug_01", "slime_04", WET + "2", 1.19),
    "crawler": ("scrape", "slime_04", WET + "3", 1.13),
    "watcher": ("scream", "scrape", TICK, 1.06),
}
EVENTS = {
    "sfx_step": Take(STONE + "3", "cloth1", .97, .28),
    "footstep_concrete": Take(STONE + "1", GRIT + "2", .91, .34),
    "footstep_metal": Take("ft_step_met1", TICK, .96, .42),
    "footstep_wood": Take("footstep_wood_002", "creak1", .93, .42),
    "step_asphalt_dry": Take(STONE + "0", GRIT + "3", .95, .32, 21, -6),
    "step_asphalt_wet": Take(WET + "2", STONE + "1", .91, .39, 4, -5),
    "step_puddle": Take(WET + "3", "splash_03", .96, .54, 25, -5),
    "step_concrete": Take(STONE + "2", THUD, .99, .28),
    "step_clank": Take(IRON, "handleCoins", .82, .38),
    "step_glass": Take("impactGlass_light_000", STONE + "0", .91, .27),
    "sfx_lamp_relay_ignite": Take("metalLatch", "switch1", .82, .44, 86),
    "cabinet_close": Take("bookClose", "metalLatch", .90, .51, 102),
    "cabinet_open": Take("metalLatch", "creak1", 1.12, .62, 70),
    "cable_connect": Take("metalClick", "switch_002", 1.09, .32, 53),
    "door_close_metal": Take("metal_close_01", "metal_slam_01", .81, 1.23, 320),
    "door_open_metal": Take("metal_open_01", "hinge", .86, 1.48, 90),
    "door_close_wood": Take("doorClose_1", "impactWood_heavy_000", .89, .92, 190),
    "door_open_wood": Take("doorOpen_1", "creak1", .95, 1.17, 103, -5),
    "fuse_box_close": Take("metal_close_01", "metalClick", 1.11, .55, 170),
    "fuse_insert": Take("metalLatch", "switch2", 1.04, .41, 65),
    "generator_run_loop": Take("machine_02", "rain", .82, 6, 0, -18),
    "generator_start": Take("metalLatch", "machine_02", .87, 1.1, 180, -3),
    "generator_stop": Take("machine_02", "metal_close_01", .69, 1.2, 460),
    "item_drop": Take("dropLeather", TICK, .92, .54),
    "loot_pickup_generic": Take("beltHandle1", "cloth1", 1.03, .39),
    "loot_pickup_rare": Take("handleCoins", "pluck", 1.12, .83, 60),
    "save_fail": Take("switch2", "bookClose", .72, .48, 97),
    "save_success": Take("pluck", "cloth1", 1.19, .62, 62),
    "sfx_manhole_burst_open": Take("metal_slam_01", "impactMetal_000", .68, 1.3, 78, -4),
    "sfx_manhole_knock_metal": Take("hammer_01", IRON, .76, .62),
    "sfx_rag_wipe_glass": Take("cloth1", "scratch_001", .91, .68, 60, -16),
    "sfx_well_climb_ladder": Take("ft_step_met3", "metalLatch", .95, .78, 295),
    "sfx_well_splash_fall": Take("splash_03", THUD, .75, 1.12, 0),
    "workbench_craft_fail": Take("hammer_01", "metal_close_01", .80, .76, 140),
    "workbench_craft_success": Take("hammer_01", BELL, 1.06, 1.28, 205),
    "workbench_open": Take("impactWood_heavy_000", "metalLatch", .92, .54, 81),
    "sfx_flashlight_on": Take("switch1", "metalClick", 1.08, .24),
    "sfx_flashlight_off": Take("switch2", "mouseclick1", .89, .21),
    "sfx_hit": Take("impactPunch_heavy_000", BONE, .91, .55),
    "sfx_hurt": Take(THUD, "cloth1", .95, .56),
    "sfx_enemy_warn": Take("rasp", "scrape", .95, .93, 45),
    "amb_wind": Take("wind", "rain", .96, 12, 0, -22),
    "amb_sodium_hum_loop": Take("rain", "machine_02", .77, 5, 0, -13),
    "rain_on_metal_loop": Take("rain", "impactPlate_light_000", 1, 4, 740, -16),
    "heartbeat_low_loop": Take("heartbeat", "breath", .94, 1.92, 340, -19),
    "breath_low_loop": Take("breath", "breath", .71, 2.25, 1110, -4),
    "thunder_far": Take(THUNDER, "wind", .79, 5.6, 0, -14),
    "thunder_near": Take(THUNDER, "metal_slam_01", 1.03, 4.7, 15, -7),
    "ui_achievement": Take(BELL, "pluck", 1.21, 1.1, 120),
    "ui_back": Take("switch2", "cloth1", .88, .17),
    "ui_error": Take("metalLatch", "bookClose", .76, .32, 86, -5),
    "ui_heal_soft": Take("pluck", "cloth1", 1.14, .30),
    "ui_save": Take("bookClose", "metalClick", 1.10, .29, 82),
    "ui_tab": Take("switch1", TICK, 1.09, .13),
    "ui_xp_tick": Take("mouseclick1", TICK, 1.16, .06, 4),
    "ui_click": Take("click_001", "metalClick", .92, .15),
    "sfx_click": Take("mouseclick1", "metalClick", 1.04, .12),
    "ui_hover": Take("mouseclick1", "cloth1", 1.14, .075),
    "ui_menu_click": Take("metalClick", "click_001", .93, .16),
    "sfx_ui_brass_click": Take("metalClick", "impactPlate_light_000", .85, .17, 8, -12),
    "sfx_ui_brass_hover": Take("mouseclick1", TICK, .94, .08, 3, -13),
    "sfx_ui_confirm_click": Take("switch1", TICK, .97, .18, 9, -12),
    "sfx_ui_hover_tick": Take("mouseclick1", "metalClick", 1.18, .085, 5, -10),
    "architect_sting": Take("bow", "impactMetal_000", .74, 1.6),
    "tvar_sting": Take("growl", "bow", .81, 1.86),
    "sfx_death_cue": Take("bow", THUD, .71, 4),
    "sfx_district_restored_sting": Take("pluck", BELL, .80, 6, 476, -6),
    "ach_unlock": Take("handleCoins", "pluck", 1.09, 1.4, 160, -3),
    "ending_dark_sting": Take("bow", "wind", .64, 4.25),
    "ending_hope_sting": Take("pluck", BELL, 1.13, 3.68, 504),
    "ending_light_sting": Take(BELL, "pluck", 1.26, 3.45, 263, -3),
    "ending_survivor_sting": Take("pluck", "breath", .97, 3.75, 208),
    "ending_truth_sting": Take("bow", BELL, .98, 4.2, 475, -6),
    "quest_complete": Take("bookClose", "pluck", 1.18, 1.65, 130, -3),
    "skill_unlock": Take("metalLatch", BELL, 1.23, 1.24, 127),
    "sfx_speedrun_medal_unlock": Take("handleCoins", BELL, 1.27, 1.4, 157, -4),
    "ui_achievement_sting": Take("pluck", "handleCoins", 1.17, 1.67, 194),
    "ui_boss_sting": Take("bow", "roar_02", .69, 2.4, 160),
    "ui_daily_complete_sting": Take("pluck", "bookClose", 1.27, 1.35),
    "ui_district_restored_sting": Take(BELL, "pluck", .94, 2.85, 332),
    "ui_ending_sting": Take("bow", "pluck", .92, 2.49, 406, -4),
    "ui_secret_discovery_sting": Take("pluck", "wind", .84, 2.25),
    "ui_streak_milestone_sting": Take(BELL, "handleCoins", 1.14, 1.64, 78),
}


def recipe(rel):
    key = rel.stem
    if key in EVENTS:
        return EVENTS[key]
    if rel.parent.name == "footsteps":
        surface, gait = key.split("_")
        index = ("walk", "jog", "sprint").index(gait)
        n = str(index + 1)
        body, accent = {
            "concrete": (STONE + str(index), THUD),
            "grass": ("footstep_grass_00" + str(index), "cloth1"),
            "gravel": (STONE + str(index), GRIT + n),
            "metal": ("ft_step_met" + n, IRON),
            "tile": (STONE + str(index), "impactPlate_light_000"),
            "wood": ("footstep_wood_00" + str(index), "creak1"),
        }[surface]
        return Take(body, accent, (.94, 1, 1.08)[index], (.46, .35, .27)[index],
                    16, -5 if surface == "gravel" else -12)
    if key.startswith("sfx_step_wet_asphalt_"):
        return Take(WET + key[-1], STONE + key[-1], .90 + int(key[-1]) * .05, .41, 6, -6)
    if key.startswith(("mon_", "monster_")):
        _, kind, action = key.split("_")
        voice, texture, weight, rate = CREATURES[kind]
        return {
            "attack": Take(voice, texture, rate, 1.04, 36, -5),
            "hit": Take("impactPunch_heavy_000", texture, rate * 1.14, .52, 27, -4),
            "death": Take(voice, weight, rate * .83, 1.8, 379, -4),
            "step": Take(weight, texture, rate, .55, 41, -6),
            "roar": Take(voice, texture, rate, 2.1, 68, -5),
            "scream": Take(voice, texture, rate, 1.85, 52, -4),
            "breath": Take("breath", texture, .83, .84, 79, -14),
            "click": Take(texture, voice, rate, .29, 54, -5),
            "teleport": Take(voice, texture, rate * .77, .73, 99, -4),
            "scrape": Take(voice, texture, rate, .8, 67, -4),
            "hum": Take(voice, weight, rate, 2.5, 26, -2),
        }[action]
    gun, action = {"sfx_shoot": "rifle_fire", "sfx_reload": "rifle_reload",
                   "shot_light": "pistol_fire", "shot_heavy": "shotgun_fire"}.get(key, key).split("_")
    rate, rack = {"pistol": (1.06, "metalClick"), "rifle": (.96, "metalLatch"),
                  "shotgun": (.84, "metal_open_01")}[gun]
    if rel.parent.name != "weapons":
        rate *= .94
    return {
        "fire": Take(gun, THUD, rate, 1.27, 8, -6),
        "distant": Take(gun, THUNDER, rate * .92, 1.86, 64, -10),
        "reload": Take(rack, "metal_close_01", rate, .97, 240, -4),
        "draw": {
            "pistol": Take("beltHandle1", rack, rate, .38, 88, -8),
            "rifle": Take("drawKnife1", rack, rate, .51, 163, -6),
            "shotgun": Take("clothBelt", rack, rate, .62, 242, -4),
        }[gun],
        "empty": Take("mouseclick1", rack, rate, .15, 14, -6),
        "holster": Take("clothBelt", rack, rate, .52, 203),
    }[action]


def load_take(path, scratch):
    import numpy as np

    raw = scratch / "take.f32le"
    ffmpeg(path, "-ac", "1", "-ar", str(SFX_RATE), "-f", "f32le", "-y", str(raw))
    samples = np.fromfile(raw, dtype="<f4")
    peak = float(np.max(np.abs(samples)))
    if not math.isfinite(peak) or peak < 1e-6:
        raise ValueError(f"Invalid or silent take: {path}")
    samples /= peak
    # Remove pre-roll, retaining the attack even for near-instant transients.
    if path.stem not in {"rain", "wind", "machine_02", "heartbeat"}:
        first = int(np.argmax(np.abs(samples) >= .035))
        samples = np.pad(samples[max(0, first - 96):], (336, 0))
    return samples


def mix_take(take, bank, rel, scratch):
    import numpy as np

    rate = round(SFX_RATE * take.rate)
    size = round(rate * take.seconds)
    pcm = np.zeros(size, dtype="<f4")
    for name, delay, gain in [(take.body, 0, 1), (take.accent, take.delay, 10 ** (take.trim / 20))]:
        offset = round(delay * rate / 1000)
        layer = bank[name]
        if name in {"rain", "machine_02"} and is_sfx_loop(rel):
            # Overlap the loop ends before repeating a short motor/rain take.
            n = min(round(.03 * rate), len(layer) // 4)
            angle = np.linspace(0, math.pi / 2, n)
            joint = layer[-n:] * np.cos(angle) + layer[:n] * np.sin(angle)
            layer = np.resize(np.concatenate((joint, layer[n:-n])), size)
        count = min(len(layer), size - offset)
        pcm[offset:offset + count] += layer[:count] * gain
    # Give sustained vocals a breath and let the pitched reward ring decay.
    if rel.stem.startswith(("mon_", "monster_", "tvar_")) and take.seconds > 1.4:
        pcm *= np.exp(-np.linspace(0, 2.7, size))
    if rel.stem in {"ach_unlock", "quest_complete"} or ("ui" in rel.parts and take.seconds > 1.4):
        pcm *= np.exp(-np.linspace(0, 3, size))
    # A short release before the final click guard keeps truncated tails soft.
    if not is_sfx_loop(rel):
        n = min(size // 4, round(.095 * rate))
        pcm[-n:] *= np.linspace(1, 0, n)
    path = scratch / "layers.f32le"
    pcm.tofile(path)
    filters = f"asetrate={rate},aresample=48000"
    key = rel.stem
    if key.startswith(("mon_", "monster_")):
        heavy = any(kind in key for kind in ("brute", "tvar", "destroyer"))
        body = 88 if heavy else 215
        filters += f",equalizer=f={body}:t=q:w=1:g=4,equalizer=f=970:t=q:w=1:g=1.5"
        filters += ",aecho=0.74:0.82:37|83:0.18|0.09"
    elif key in {"generator_run_loop", "amb_sodium_hum_loop"}:
        # Suppress the motor's 100 Hz fundamental after transposition.
        filters += f",equalizer=f={100 * take.rate}:t=q:w=3:g=-15,highpass=f=106"
    elif key.endswith("_distant") or key == "thunder_far":
        filters += ",lowpass=f=1850,aecho=0.78:0.8:85|176:0.28|0.12"
    elif "ui_" in key or "click" in key:
        filters += ",lowpass=f=8400"
    elif "shot" in key or key.endswith("_fire"):
        filters += ",equalizer=f=125:t=q:w=1:g=3"
    if key in PRESENCE_CUT:
        filters += f",equalizer=f=4200:t=q:w=.8:g={PRESENCE_CUT[key][0]},equalizer=f=900:t=q:w=.7:g=2.5"
    return path, filters


def cc0_bank(folder, licenses, scratch):
    check_pack_manifest(licenses)
    bank = {}
    rows = {}
    for key, author, url, slug in cc0_sources():
        src = folder / (key + Path(url).suffix)
        row = licenses[src.name]
        validate_credit(row, False)
        source = urlsplit(row["source"])
        direct = (slug and source.scheme == "https" and source.netloc in {"kenney.nl", "www.kenney.nl"}
                  and f"/assets/{slug}/" in source.path and source.fragment == "Audio/" + Path(url).name)
        if (src.resolve() != src or row.get("pack") != "cc0-foley-v1" or row["author"] != author
                or (row["source"] != url and not direct) or row["source_sha256"] != digest(src)):
            raise ValueError(f"Invalid CC0 source or checksum: {src}")
        bank[key] = load_take(src, scratch)
        rows[key] = row
    return bank, rows


def audit_sfx(credits):
    real = 0
    targets = list(sfx_targets(True))
    for rel in targets:
        row = credits.get(rel.as_posix())
        if row is not None:
            validate_sfx_credit(row)
            if row["sha256"] != digest(ROOT / rel):
                raise ValueError(f"Changed SFX master: {rel}")
            real += 1
        print("REAL_SFX" if row else "SYNTH_SFX", rel.as_posix())
    print(f"REAL_SFX={real} SYNTH_SFX={len(targets) - real} TOTAL_SFX={len(targets)}")


def sfx_targets(include_menu):
    for folder in SFX_DIRS:
        for path in sorted((ROOT / AUDIO / folder).rglob("*.ogg")):
            yield path.relative_to(ROOT)
    if include_menu:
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
    if row.get("pack") == "cc0-foley-v1" and "accent" in row:
        validate_credit(row["accent"], False)
        for layer in [row, row["accent"]]:
            if not re.fullmatch("[0-9a-f]{64}", layer["source_sha256"]):
                raise ValueError("Invalid CC0 source digest")
        return
    if row.get("field_recording") is not True:
        raise ValueError("SFX require field_recording: true in licenses.json")


MACHINERY = {"industrial_pipe_hiss", "power_station_hv_whine"}
DETAILS = {AUDIO / "ambience/district_details" / f"{name}.ogg" for name in MACHINERY}
DRAWS = {"pistol_draw", "rifle_draw", "shotgun_draw"}
VOICE_PRESENCE = {"mon_tvar_attack": 1150, "mon_tvar_death": 900, "mon_hunter_roar": 1390,
                  "mon_burner_death": 1720, "mon_sniper_death": 1950}
# Wide 4.2 kHz cut and make-up gain (dB) for repeated cues above 45% at 2.8-6.5 kHz.
PRESENCE_CUT = {
    "ui_tab": (-5.5, 0.8),
    "sfx_lamp_relay_ignite": (-5, 0.5),
    "ui_xp_tick": (-2.5, 0.7),
    "sfx_flashlight_off": (-2, -1.1),
    "sfx_flashlight_on": (-5, 3.4),
    "sfx_ui_brass_hover": (-1.5, 0.4),
    "sfx_ui_confirm_click": (-2.5, 0.6),
    "fuse_insert": (-4.5, 0.0),
    "sfx_manhole_knock_metal": (-5.5, 0.0),
    "workbench_craft_fail": (-4, 0.4),
    "rifle_reload": (-2.5, 0.0),
    "shotgun_empty": (-3, 0.0),
    "pistol_holster": (-1, 1.1),
    "rifle_holster": (-1, 1.3),
}


def is_sfx_loop(path):
    return path.stem.endswith("_loop") or path.stem == "amb_wind" or path.stem in MACHINERY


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
    pcm, level, peak = sfx_pcm(src, scratch, "anull")
    dc = pcm.mean(axis=0, dtype=np.float64)
    seam = float(np.max(np.abs(pcm[0] - pcm[-1])))
    loop = is_sfx_loop(src)
    if not correct_dc and np.max(np.abs(dc)) >= 0.001:
        raise ValueError(f"SFX DC offset: {src} {dc}")
    if seam > 0.037 or (not loop and np.max(np.abs(pcm[[0, -1]])) > 0.05):
        raise ValueError(f"SFX boundary failure: {src} seam={seam:.6f}")
    from qa_sim import hum_scan
    if len(pcm) >= hum_scan.FFT and hum_scan.is_hum(*hum_scan.probe(pcm.mean(axis=1), SFX_RATE)):
        raise ValueError(f"Steady hum in {src}")
    if src.stem in MACHINERY | DRAWS:
        power = (abs(np.fft.rfft(pcm, axis=0)) ** 2).sum(axis=1)
        freq = np.fft.rfftfreq(len(pcm), 1 / SFX_RATE)
        harsh = power[(freq >= 2800) & (freq <= 6500)].sum() / power.sum()
        if harsh > .30:
            raise ValueError(f"Excess 2.8–6.5 kHz energy in {src}: {harsh:.1%}")
    return peak, seam, dc, level, 20 * math.log10(float(np.max(np.abs(pcm))))


def sfx_target(rel):
    if rel.stem in MACHINERY:
        # Match optimize_mobile_media.py district_details (-20.0 +/- 1.5 LUFS);
        # AtmosphereAudioRig already ducks tonal machinery to -26..-23 dB at runtime.
        return -20.0
    if "one_shots" in rel.parts:
        return -15.0
    if is_sfx_loop(rel):
        return -20.0 if rel.stem.startswith("amb_") else -18.5
    if rel.stem.startswith(("ui_", "sfx_ui_")) or "ui" in rel.parts:
        return -25.0
    if "footsteps" in rel.parts or "step" in rel.stem:
        return -23.0
    if "weapons" in rel.parts or rel.stem.startswith(("mon_", "monster_", "shot_")):
        return -20.0
    return -22.0


def shape_foley(pcm, key):
    import numpy as np

    if key in VOICE_PRESENCE:
        # Lift the actual growl's formants, retaining the low fundamental.
        # Smooth band edges avoid the ringing of a rectangular FFT boost.
        freq = np.fft.rfftfreq(len(pcm), 1 / SFX_RATE)
        curve = np.exp(-.5 * ((freq - VOICE_PRESENCE[key]) / 470) ** 2)
        curve *= np.clip((freq - 420) / 350, 0, 1)
        mids = np.fft.irfft(np.fft.rfft(pcm, axis=0) * curve[:, None], n=len(pcm), axis=0)
        ratio = np.std(pcm) / max(np.std(mids), 1e-9)
        pcm += mids * np.clip(.38 * ratio - 1, 0, 60)
    # A rising fifth for hope, descending fourth for survivor. Draws get a
    # single quieter mechanical follow-through at weapon-specific intervals.
    contours = {
        "ending_hope_sting": (.48, 1.5, .34), "ending_survivor_sting": (.78, .75, .28),
        "pistol_draw": (.063, 1.08, .16), "rifle_draw": (.13, .93, .23),
        "shotgun_draw": (.21, .79, .32),
    }
    if key in contours:
        delay, rate, gain = contours[key]
        offset = round(delay * SFX_RATE)
        time = np.arange(max(0, len(pcm) - offset)) * rate
        for channel in pcm.T:
            echo = np.interp(time, np.arange(len(channel)), channel, right=0)
            edge = np.minimum(time, len(channel) - time)
            channel[offset:] += gain * echo * np.clip(edge / 480, 0, 1)


def master_sfx(src, rel, scratch, ingest, comfort, profile=""):
    import numpy as np

    chain = "aresample=48000,highpass=f=35"
    input_args = ()
    if profile:
        input_args = ("-ar", "48000", "-ac", "1")
        chain = profile + ",highpass=f=35"
    if ingest or comfort:
        chain += ",highshelf=f=3800:g=-2.5"
    if comfort:
        chain += ",lowpass=f=11500"
    if rel.stem in MACHINERY | DRAWS:
        chain += ",highshelf=f=2400:g=-10,lowpass=f=2600,lowpass=f=3200"
    if rel.stem in VOICE_PRESENCE:
        chain += ",lowshelf=f=280:g=-5"
    if is_sfx_loop(rel) and src.suffix.lower() == ".ogg" and rel.stem not in MACHINERY:
        frames = vorbis_loop_frames(src)
        if frames is not None:
            chain = f"atrim=end_sample={frames},asetpts=PTS-STARTPTS," + chain
            input_args = ("-flags2", "+skip_manual")
    pcm, level, peak = sfx_pcm(src, scratch, chain, input_args)
    shape_foley(pcm, rel.stem)
    if rel.stem in VOICE_PRESENCE or rel.stem in MACHINERY | DRAWS:
        ingest = True
    # Keep every loop frame. Both ends meet at zero with zero slope.
    n = SFX_RATE * (10 if is_sfx_loop(rel) else 5) // 1000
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
    # The mobile optimizer measures loop loudness and short-clip sample peaks.
    # Limit before encoding and correct against the decoded Vorbis, including
    # the lower peak bound for short, quiet effects.
    measured = is_sfx_loop(rel) or "one_shots" in rel.parts
    target = sfx_target(rel)
    if ingest:
        gain = target - level if measured else max(gain, -5.5 - peak)
        gain += PRESENCE_CUT.get(rel.stem, (0, 0))[1]
        if measured and len(pcm) < SFX_RATE * .4:
            raise ValueError(f"Too short for R128 measurement: {rel}")
    ceiling = -2.8 if rel.stem in PRESENCE_CUT else -3.5
    # Keep more than one audio page even for clicks. On a single-page
    # Vorbis stream FFmpeg may discard 128 tail frames on the next decode.
    page_us = min(1_000_000, len(pcm) * 250_000 // SFX_RATE)
    # Correct codec overshoot from the lossless master, never a previous encode.
    for _ in range(6):
        pcm.tofile(raw)
        filters = f"volume={gain:.6f}dB"
        if ingest:
            filters += f",alimiter=limit={10 ** (ceiling / 20)}:level=false:latency=true"
            if rel.stem in PRESENCE_CUT:
                filters += ":attack=.1:release=5"
        ffmpeg(raw, "-af", filters, "-c:a", "libvorbis", "-q:a", "4",
               "-fflags", "+bitexact", "-map_metadata", "-1", "-page_duration", str(page_us), "-y", str(dst),
               input_args=("-ar", str(SFX_RATE), "-ac", str(pcm.shape[1])))
        if is_sfx_loop(rel) and vorbis_loop_frames(dst) != len(pcm):
            raise ValueError(f"Loop length changed during encoding: {rel}")
        encoded_peak, seam, dc, loudness, sample_peak = check_sfx(dst, scratch, correct_dc=True)
        correction = 0.0
        if ingest and measured and abs(loudness - target) > 1.3:
            correction = target - loudness
        elif ingest and not is_sfx_loop(rel) and sample_peak < -7.3:
            correction = -5.5 - sample_peak
        if not correction and encoded_peak <= SFX_CEILING - 0.1 and np.max(np.abs(dc)) < 0.001:
            print(f"{src.name} -> {rel.as_posix()} level={loudness:.1f} peak={encoded_peak:.1f} dBTP seam={seam:.6f}")
            return dst
        pcm -= envelope * dc / (envelope.mean() * 10 ** (gain / 20))
        gain += correction
        if encoded_peak > SFX_CEILING - 0.1:
            if ingest:
                ceiling -= encoded_peak - SFX_CEILING + 0.5
            else:
                gain -= encoded_peak - SFX_CEILING + 0.5
    raise ValueError(f"Encoded SFX outside peak/DC limits: {rel} {encoded_peak} dBTP {dc}")


def stage_sfx(folder, comfort, mapping, credits, pending, scratch):
    sources = {}
    if folder:
        licenses = read_json(folder / "licenses.json")
        if any(isinstance(row, dict) and row.get("pack") == "cc0-foley-v1" for row in licenses.values()):
            bank, rows = cc0_bank(folder.resolve(), licenses, scratch)
            targets = list(sfx_targets(True))
            if len(targets) != 157:
                raise ValueError(f"Expected 157 installed SFX destinations, found {len(targets)}")
            plans = {rel: recipe(rel) for rel in targets}
            for rel, take in plans.items():
                if (ROOT / rel).resolve() != ROOT / rel:
                    raise ValueError(f"Redirected SFX target: {rel}")
                src, profile = mix_take(take, bank, rel, scratch)
                dst = master_sfx(src, rel, scratch, True, comfort, profile)
                pending[rel] = dst
                credits[rel.as_posix()] = dict(rows[take.body], accent=rows[take.accent], sha256=digest(dst))
            print(f"Mapped {len(plans)}/{len(targets)} SFX targets")
            for rel in sorted(DETAILS):
                pending[rel] = master_sfx(ROOT / rel, rel, scratch, False, comfort)
            return
        targets = [*sfx_targets(False), *sorted(DETAILS)]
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
    destinations = sorted(set(sfx_targets(True)) | DETAILS if comfort else sources)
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


def validate_project_audio(path, row):
    if path.parent not in {ROOT / d for d in PROJECT_AUDIO_DIRS} or path.suffix != ".ogg":
        raise ValueError(f"Unexpected project audio path: {path}")
    if (row.get("author") != "Last Streetlight project"
            or not (isinstance(row.get("source"), str) and row["source"].strip())
            or row.get("license") not in PROJECT_AUDIO_LICENSES
            or row.get("ai_generated", False) is not False):
        raise ValueError(f"Invalid project audio credit: {path}")
    if not isinstance(row.get("sha256"), str) or not re.fullmatch(r"[0-9a-f]{64}", row["sha256"]):
        raise ValueError(f"Invalid project audio digest: {path}")
    if digest(path) != row["sha256"]:
        raise ValueError(f"Checksum mismatch: {path}")
    with path.open("rb") as stream:
        header = stream.read(64)
    if (len(header) < 44 or not header.startswith(b"OggS") or header[28:35] != b"\x01vorbis"
            or header[39] not in (1, 2)
            or int.from_bytes(header[40:44], "little") not in PROJECT_AUDIO_RATES):
        raise ValueError(f"Expected mono/stereo Vorbis at standard rate: {path}")


def verify_installed(credits, scratch):
    sfx = set(sfx_targets(True)) | DETAILS
    for rel, row in credits.items():
        path = ROOT / rel
        if path.is_symlink() or path.resolve() != path or not path.is_file():
            raise ValueError(f"Invalid installed path: {rel}")
        model = path.parent == ROOT / MODELS and path.suffix == ".glb" and path.stem in KEYS
        if path.relative_to(ROOT) in sfx:
            if path.relative_to(ROOT) in DETAILS and row.get("license") in PROJECT_AUDIO_LICENSES:
                validate_project_audio(path, row)
                if check_sfx(path, scratch)[0] > SFX_CEILING:
                    raise ValueError(f"Invalid SFX master: {rel}")
                continue
            validate_sfx_credit(row)
            if digest(path) != row["sha256"] or check_sfx(path, scratch)[0] > SFX_CEILING:
                raise ValueError(f"Invalid SFX master: {rel}")
            continue
        if (not model and path.parent in {ROOT / d for d in PROJECT_AUDIO_DIRS}
                and row.get("license") in PROJECT_AUDIO_LICENSES):
            validate_project_audio(path, row)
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
            for layer in [row] + ([row["accent"]] if "accent" in row else []):
                lines.append(f"- `{rel}` — {layer['author']} ({layer['license']}) — {layer['source']}")
    return "\n".join(lines) + "\n"


MEDIA_MANIFEST = Path("MEDIA_OPTIMIZATION_MANIFEST.json")
SOURCE_TARGET = int(43.5 * 1024**2)
SOURCE_ACCEPTANCE = 44 * 1024**2
SOURCE_LIMIT = 45 * 1024**2
SACRED_MENU_FILES = frozenset({
    "scenes/ui/main_menu.tscn",
    "scripts/ui/main_menu.gd",
    "scripts/ui/theme_provider.gd",
    "assets/ui/menu_city.png",
    "assets/ui/boot_splash_1920x1080.png",
    "assets/ui/menu_city.svg",
})
LEGACY_SCOTT_BUCKLEY = {
    "assets/audio/music/scott_buckley_hymn.ogg": (
        "Hymn", "https://www.scottbuckley.com.au/library/hymn/"
    ),
    "assets/audio/music/scott_buckley_moonlight.ogg": (
        "Moonlight", "https://www.scottbuckley.com.au/library/moonlight/"
    ),
}
CHECKER_SCRIPTS = (
    "tools/qa_sim/export_refs_check.py",
    "tools/qa_sim/b10_asset_check.py",
    "tools/qa_sim/production_asset_check.py",
)
IMAGE_EXTS = {".webp", ".png", ".jpg", ".jpeg"}
TEXT_REF_EXTS = {".gd", ".tscn", ".tres", ".gdshader", ".cfg", ".godot", ".json"}
EXCLUDED_REF_FILES = frozenset({
    MEDIA_MANIFEST.as_posix(),
    CREDITS.as_posix(),
    "export_presets.cfg",
    "RELEASE_GATE_REPORT.json",
    "MOBILE_AUDIT_REPORT.json",
    "WAVE2_GATE_REPORT.json",
    "tools/import_real_assets_pack.py",
})
LEGACY_EXCLUDED_TEXTURE_DIRS = (
    Path("assets/textures/surfaces"),
    Path("assets/textures/tiles"),
    Path("assets/textures/overlays_v2"),
    Path("assets/textures/maps"),
    Path("assets/textures/docs_v2"),
    Path("assets/textures/loading"),
)
FORMAT_RES_RE = re.compile(r'res://([^"\'\s)\]},]*%[-+0-9.]*[sdif][^"\'\s)\]},]*)')


def source_paths():
    # Match project_gate.source_paths, including non-ignored new files on Windows.
    output = subprocess.check_output(
        ["git", "ls-files", "-z", "--cached", "--others", "--exclude-standard"], cwd=ROOT)
    return {Path(p) for p in output.decode().split("\0") if p and (ROOT / p).is_file()}


def _build_reference_corpus(tracked):
    text_files = {}
    corpus_parts = []
    checker_parts = []
    format_patterns = []
    for rel in sorted(tracked):
        posix = rel.as_posix()
        if posix in EXCLUDED_REF_FILES or posix.startswith(("docs/", "reports/")):
            continue
        is_checker = posix in CHECKER_SCRIPTS
        is_sacred = posix in SACRED_MENU_FILES
        if not is_checker and rel.suffix.lower() not in TEXT_REF_EXTS:
            continue
        if posix.startswith("tools/") and not is_checker:
            continue
        text = (ROOT / rel).read_text(encoding="utf-8", errors="replace")
        if is_checker:
            checker_parts.append(text)
            continue
        text_files[rel] = text
        if is_sacred or not posix.startswith("assets/textures/") or rel.suffix.lower() in (".tres", ".tscn", ".gdshader"):
            corpus_parts.append(text)
        if rel.suffix.lower() == ".gd" and not posix.startswith("tests/"):
            for match in FORMAT_RES_RE.finditer(text):
                format_patterns.append(re.sub(r"%[-+0-9.]*[sdif]", "*", match.group(1)))
    return text_files, "\n".join(corpus_parts), "\n".join(checker_parts), format_patterns


def _glb_dir_is_self_contained(glb_dir):
    glbs = sorted(glb_dir.glob("*.glb"))
    if not glbs:
        return False, ""
    import_text_parts = []
    for glb in glbs:
        validate_glb(glb)
        imp = glb.with_name(glb.name + ".import")
        if imp.is_file():
            import_text_parts.append(imp.read_text(encoding="utf-8", errors="replace"))
    return True, "\n".join(import_text_parts)


def referenced_uid(rel, corpus):
    sidecar = ROOT / (rel.as_posix() + ".import")
    if not sidecar.is_file():
        return False
    match = re.search(r'(?m)^uid="([^"]+)"', sidecar.read_text(encoding="utf-8"))
    return bool(match and match[1] in corpus)


def plan_texture_dedup(tracked, text_files, checker_text, format_patterns=()):
    import fnmatch

    corpus = "\n".join(text_files.values())
    pbr_dir = ROOT / "assets/textures/pbr"
    if not pbr_dir.is_dir():
        return {}, set(), {}
    canon_by_hash = {}
    for rel in sorted(tracked):
        if rel.parent == Path("assets/textures/pbr") and rel.suffix.lower() in IMAGE_EXTS:
            canon_by_hash[digest(ROOT / rel)] = rel
    dedup_map = {}
    deletes = set()
    rewrites = {}
    for folder in (Path("assets/textures/visual_v2"), Path("assets/textures/world_craft")):
        for rel in sorted(tracked):
            if rel.parent != folder or rel.suffix.lower() not in IMAGE_EXTS:
                continue
            posix = rel.as_posix()
            if posix in SACRED_MENU_FILES or posix.startswith(("assets/audio/menu_canon/", "assets/textures/menu_canon_pbr/", "assets/ui/", "assets/textures/screens/")):
                continue
            canon = canon_by_hash.get(digest(ROOT / rel))
            if canon is None:
                continue
            if (posix in checker_text or rel.name in checker_text or referenced_uid(rel, corpus)
                    or any(fnmatch.fnmatchcase(posix, pattern) for pattern in format_patterns)):
                continue
            sacred_hit = any(
                (src_rel.as_posix() in SACRED_MENU_FILES) and (posix in body or rel.name in body)
                for src_rel, body in text_files.items()
            )
            if sacred_hit:
                continue
            dedup_map[rel] = canon
            deletes.add(rel)
            imp = rel.with_name(rel.name + ".import")
            if imp in tracked:
                deletes.add(imp)
    for src_rel, original in text_files.items():
        updated = original
        for dup_rel, canon_rel in sorted(dedup_map.items()):
            dup_posix = dup_rel.as_posix()
            canon_posix = canon_rel.as_posix()
            updated = updated.replace(f"res://{dup_posix}", f"res://{canon_posix}")
            updated = updated.replace(dup_posix, canon_posix)
            if src_rel.suffix.lower() == ".json" and dup_rel.parent == src_rel.parent:
                updated = updated.replace(f'"{dup_rel.name}"', f'"../pbr/{canon_rel.name}"')
        if updated != original:
            rewrites[src_rel] = updated
    # Confirm no non-manifest code/scene file still names a deleted duplicate.
    for dup_rel in sorted(dedup_map):
        for src_rel, body in text_files.items():
            if src_rel.suffix.lower() == ".json":
                continue
            check_body = rewrites.get(src_rel, body)
            if dup_rel.as_posix() in check_body or dup_rel.name in check_body:
                raise ValueError(f"Unrewired duplicate reference remains in {src_rel}: {dup_rel}")
    return dedup_map, deletes, rewrites


def _android_exclude_patterns():
    cfg = ROOT / "export_presets.cfg"
    if not cfg.is_file():
        return []
    text = cfg.read_text(encoding="utf-8", errors="replace")
    for section in re.split(r"(?m)^\[preset\.\d+\]\s*$", text):
        if re.search(r'(?m)^name="Android"$', section):
            match = re.search(r'(?m)^exclude_filter="([^"]*)"', section)
            return [p.strip() for p in match.group(1).split(",") if p.strip()] if match else []
    return []


def plan_legacy_prune(tracked, already_deleted, credits, corpus, checker_text, format_patterns):
    import fnmatch

    pruned = set()
    glb_rel_dir = Path("assets/models/world_glb")
    glb_ok, glb_import_text = _glb_dir_is_self_contained(ROOT / glb_rel_dir)
    exclude_pats = _android_exclude_patterns()
    for rel in sorted(tracked):
        if rel in already_deleted or rel.suffix.lower() not in IMAGE_EXTS:
            continue
        posix = rel.as_posix()
        if posix in credits or posix in SACRED_MENU_FILES or posix.startswith(("assets/audio/menu_canon/", "assets/textures/menu_canon_pbr/", "assets/ui/", "assets/textures/screens/")):
            continue
        is_glb_orphan = (glb_ok and rel.parent == glb_rel_dir and rel.name not in glb_import_text)
        is_excluded_legacy = (
            rel.parent in LEGACY_EXCLUDED_TEXTURE_DIRS
            and any(fnmatch.fnmatchcase(posix, pat) for pat in exclude_pats)
        )
        if not (is_glb_orphan or is_excluded_legacy):
            continue
        if posix in checker_text or rel.name in checker_text or rel.stem in checker_text:
            continue
        if posix in corpus or rel.name in corpus or rel.stem in corpus or referenced_uid(rel, corpus):
            continue
        if any(fnmatch.fnmatchcase(posix, pat) for pat in format_patterns):
            continue
        pruned.add(rel)
        imp = rel.with_name(rel.name + ".import")
        if imp in tracked:
            pruned.add(imp)
    return pruned


def _ogg_duration_seconds(src):
    info = src.read_bytes()[:44]
    if len(info) < 44 or not info.startswith(b"OggS") or info[28:35] != b"\x01vorbis":
        raise ValueError(f"Expected Ogg Vorbis audio: {src}")
    return vorbis_loop_frames(src) / int.from_bytes(info[40:44], "little"), info[39]


def budget_audio(rel, scratch, *, compact_stereo=False):
    from qa_sim import music_post

    src = ROOT / rel
    dst = scratch / rel
    dst.parent.mkdir(parents=True, exist_ok=True)
    folder = scratch / rel.parent / rel.stem
    folder.mkdir(parents=True, exist_ok=True)
    seconds, channels = _ogg_duration_seconds(src)
    if compact_stereo:
        if channels != 2 or not 15 <= seconds <= 95:
            raise ValueError(f"Expected a short stereo master: {rel}")
        # Preserve every frame, both channels and the original playback rate.
        # Taper only the outer 8 ms with quarter-sine ramps to protect the decoded Vorbis wrap.
        args = ()
        rate = ("-b:a", "80k")
        edges = "areverse,afade=t=in:d=0.008:curve=qsin,areverse,afade=t=in:d=0.008:curve=qsin,"
    else:
        if seconds <= 95 or channels != 1:
            raise ValueError(f"Expected a legacy mono loop longer than 95 s: {rel}")
        pcm = music_post.decode(src)
        seconds = 76
        start = music_post.steadiest_start(pcm, seconds, False)
        loop = music_post.edge_fade(music_post.cut(pcm, start, seconds, False), 4)
        src = folder / "cut.f32le"
        loop.tofile(src)
        args = ("-ar", str(music_post.SR), "-ac", "1")
        rate = ("-b:a", "86k", "-minrate:a", "80k", "-maxrate:a", "94k")
        edges = ""
    gain, ceiling = 0.0, -2.9
    for _ in range(4):
        filters = f"{edges}aresample=48000,volume={gain}dB,alimiter=limit={10 ** (ceiling / 20)}:level=false:latency=true"
        ffmpeg(src, "-af", filters, "-c:a", "libvorbis", *rate, "-fflags", "+bitexact",
               "-map_metadata", "-1", "-y", str(dst), input_args=args)
        stats = measure(dst)
        if abs(stats[0] + 18.5) <= .2 and stats[1] <= -1.8:
            break
        gain += -18.5 - stats[0]
        ceiling -= max(0, stats[1] + 2)
    duration = vorbis_loop_frames(dst) / 48000
    kbps = dst.stat().st_size * .008 / duration
    if not compact_stereo and (abs(duration - seconds) > .01 or not 80 <= kbps <= 96):
        raise ValueError(f"Unexpected delivery format: {rel} {duration}s {kbps} kbps")
    metrics = verify_audio(dst, folder, stats)
    if compact_stereo:
        # Vorbis granules can include encoder priming. Measure decoded frames.
        duration = (folder / "decoded.pcm").stat().st_size / (channels * 4 * 48000)
        if _ogg_duration_seconds(dst)[1] != channels or abs(duration - seconds) > .003:
            raise ValueError(f"Stereo duration or channel count changed: {rel}")
        kbps = dst.stat().st_size * .008 / duration
    metrics.update(seconds=round(duration, 3), kbps=round(kbps, 2))
    return rel, dst, metrics


def compact_material(rel, scratch):
    """Keep native resolution and reject large decoded RGB changes."""
    import numpy as np
    from PIL import Image

    src = ROOT / rel
    dst = scratch / rel
    dst.parent.mkdir(parents=True, exist_ok=True)
    with Image.open(src) as original:
        if original.mode != "RGB" or original.size != (1024, 1024):
            return None
        original.save(dst, quality=81, method=5)
        if dst.stat().st_size >= src.stat().st_size:
            return None
        with Image.open(dst) as decoded:
            if decoded.size != original.size or decoded.mode != original.mode:
                raise ValueError(f"Texture format changed: {rel}")
            delta = np.asarray(original, dtype=np.float32) - np.asarray(decoded)
            # Require >= 33 dB PSNR. Normal maps with large angular errors
            # or high-frequency chroma are better left as supplied.
            if np.mean(delta ** 2) > 255**2 * 10**(-3.3):
                return None
    return dst


def compact_delivery(tracked, credits, pending, audio_metrics, scratch):
    from concurrent.futures import ThreadPoolExecutor

    stereo = []
    materials = []
    for rel in sorted(tracked):
        if rel in pending or rel.as_posix() in SACRED_MENU_FILES:
            continue
        if rel.parent in (TEXTURES / "pbr", TEXTURES / "pbr_trillion") and rel.suffix == ".webp":
            materials.append(rel)
        row = credits.get(rel.as_posix(), {})
        if (rel.suffix == ".ogg" and rel.parent in {AUDIO / folder for folder in AUDIO_DIRS}
                and row.get("author") == "Scott Buckley" and row.get("human_composed")):
            duration, channels = _ogg_duration_seconds(ROOT / rel)
            if channels == 2 and 15 <= duration <= 95 and (ROOT / rel).stat().st_size > duration * 12000:
                stereo.append(rel)

    def encode(rel):
        return budget_audio(rel, scratch, compact_stereo=True)

    with ThreadPoolExecutor(max_workers=3) as pool:
        for rel, dst, metrics in pool.map(encode, stereo):
            pending[rel] = dst
            audio_metrics[rel] = metrics
            credits[rel.as_posix()]["sha256"] = digest(dst)
        for rel, dst in zip(materials, pool.map(lambda p: compact_material(p, scratch), materials)):
            if dst:
                pending[rel] = dst
    for label, files in (("full-length stereo", stereo), ("native-size WebP", materials)):
        changed = [p for p in files if p in pending]
        saved = sum((ROOT / p).stat().st_size - pending[p].stat().st_size for p in changed)
        print(f"  {label}: {len(changed)} files, saved {saved:,} B")


def update_media_manifest(manifest_path, deletes, pending, audio_metrics, refs_updated):
    if not manifest_path.is_file():
        return None
    manifest = json.loads(manifest_path.read_text(encoding="utf-8"))
    deleted_posix = {rel.as_posix() for rel in deletes}
    audio_rows = []
    for row in manifest.get("audio", []):
        posix = row.get("file", "")
        if posix in deleted_posix:
            continue
        rel = Path(posix)
        if rel in pending:
            metrics = dict(audio_metrics[rel])
            seconds = metrics.pop("seconds", None)
            kbps = metrics.pop("kbps", None)
            row = dict(row, after_kb=round(pending[rel].stat().st_size / 1024.0, 1),
                       metrics=metrics, sha256=digest(pending[rel]))
            row["pass"] = True
            row["errors"] = []
            if seconds is not None:
                row["seconds"] = seconds
            if kbps is not None:
                row["kbps"] = kbps
        audio_rows.append(row)
    tex_rows = []
    for row in manifest.get("textures", []):
        posix = row.get("file", "")
        if posix in deleted_posix:
            continue
        rel = Path(posix)
        if rel in pending:
            row = dict(row, after_kb=round(pending[rel].stat().st_size / 1024.0, 1),
                       sha256=digest(pending[rel]), errors=[])
            row["pass"] = True
        tex_rows.append(row)
    manifest["audio"] = audio_rows
    manifest["textures"] = tex_rows
    failed_audio = sum(1 for r in audio_rows if not r.get("pass"))
    failed_tex = sum(1 for r in tex_rows if not r.get("pass"))
    total_kb = sum(float(r.get("after_kb", 0.0)) for r in audio_rows) + sum(float(r.get("after_kb", 0.0)) for r in tex_rows)
    manifest["gate_pass"] = (failed_audio == 0 and failed_tex == 0)
    manifest["summary"] = dict(
        audio_total=len(audio_rows),
        audio_failed=failed_audio,
        audio_refs_updated_files=refs_updated,
        textures_total=len(tex_rows),
        textures_failed=failed_tex,
        total_media_mb=round(total_kb / 1024.0, 2),
    )
    return json.dumps(manifest, indent=2, ensure_ascii=False) + "\n"


def stage_source_budget_45mb(credits, pending, deletes, scratch, *, preview=False, compact=False):
    tracked = source_paths()
    baseline_bytes = sum((ROOT / rel).stat().st_size for rel in tracked)
    text_files, corpus, checker_text, format_patterns = _build_reference_corpus(tracked)
    # Count untracked files and scan them for consumers, but never select
    # untracked or locally modified media as a cleanup candidate.
    status = subprocess.check_output(
        ["git", "ls-files", "-z", "--others", "--modified", "--exclude-standard"], cwd=ROOT)
    protected = {Path(p) for p in status.decode().split("\0") if p}
    protected.update(p.with_suffix("") for p in list(protected) if p.suffix == ".import")
    eligible = tracked - protected

    # (a) Hash & rewire byte-identical duplicates in visual_v2/ and world_craft/.
    dedup_map, dedup_deletes, rewrites = plan_texture_dedup(eligible, text_files, checker_text, format_patterns)
    dedup_saved = sum((ROOT / rel).stat().st_size for rel in dedup_deletes)
    deletes.update(dedup_deletes)
    for rel, body in rewrites.items():
        if rel in protected:
            raise ValueError(f"Cannot safely update local references in {rel}")
        staged = scratch / "rewrites" / rel
        staged.parent.mkdir(parents=True, exist_ok=True)
        staged.write_text(body, encoding="utf-8", newline="\n")
        pending[rel] = staged

    # (b) Prune strictly verified unreferenced legacy media.
    pruned = plan_legacy_prune(eligible, deletes, credits, corpus, checker_text, format_patterns)
    prune_saved = sum((ROOT / rel).stat().st_size for rel in pruned)
    deletes.update(pruned)

    # (c) Only the long legacy masters are shortened.
    audio_metrics = {}
    music_long_saved = 0
    long_candidates = []
    candidate_pool = sorted(
        {Path(p) for p in LEGACY_SCOTT_BUCKLEY}
        | {
            Path(p) for p, row in credits.items()
            if isinstance(row, dict) and row.get("author") == "Scott Buckley"
            and Path(p).suffix.lower() == ".ogg"
        }
    )
    for rel in candidate_pool:
        if rel not in eligible or rel in deletes or rel.parent not in {AUDIO / d for d in AUDIO_DIRS}:
            continue
        seconds, _ = _ogg_duration_seconds(ROOT / rel)
        if seconds > 95:
            long_candidates.append(rel)
    for rel in long_candidates:
        old_size = (ROOT / rel).stat().st_size
        old_sha = digest(ROOT / rel)
        _, dst, metrics = budget_audio(rel, scratch / "budget_audio")
        new_size = dst.stat().st_size
        pending[rel] = dst
        audio_metrics[rel] = metrics
        music_long_saved += old_size - new_size
        posix = rel.as_posix()
        existing = dict(credits.get(posix, {}))
        if posix in LEGACY_SCOTT_BUCKLEY:
            title, url = LEGACY_SCOTT_BUCKLEY[posix]
            credits[posix] = dict(
                existing,
                ai_generated=False,
                author="Scott Buckley",
                human_composed=True,
                license="CC-BY-4.0",
                source=url,
                source_sha256=existing.get("source_sha256", old_sha),
                sha256=digest(dst),
                title=title,
            )
        else:
            credits[posix]["sha256"] = digest(dst)

    remaining = baseline_bytes - dedup_saved - prune_saved - music_long_saved
    if remaining > SOURCE_TARGET and (preview or compact):
        print(f"After deduplication, pruning and loop edits: {remaining / 1024**2:.3f} MiB before metadata.")
        print("Additional lossy compression (apply with --compact-delivery):")
        compact_delivery(eligible, credits, pending, audio_metrics, scratch / "delivery")
    # Stage updated credits, license report, and media manifest before final byte accounting.
    if audio_metrics:
        credits_staged = scratch / CREDITS.name
        credits_staged.write_text(json.dumps(credits, sort_keys=True, indent=2) + "\n", encoding="utf-8")
        pending[CREDITS] = credits_staged
        report_staged = scratch / LICENSES.name
        report_staged.write_text(license_report(credits), encoding="utf-8")
        pending[LICENSES] = report_staged
    manifest_text = update_media_manifest(ROOT / MEDIA_MANIFEST, deletes, pending, audio_metrics, len(rewrites))
    if manifest_text is not None:
        manifest_staged = scratch / MEDIA_MANIFEST.name
        manifest_staged.write_text(manifest_text, encoding="utf-8")
        pending[MEDIA_MANIFEST] = manifest_staged

    projected = baseline_bytes - sum((ROOT / rel).stat().st_size for rel in deletes)
    for rel, staged in pending.items():
        old = (ROOT / rel).stat().st_size if rel in tracked else 0
        projected += staged.stat().st_size - old

    print(
        f"Budget breakdown:\n"
        f"  baseline tracked:      {baseline_bytes:>10,} B ({baseline_bytes / 1024**2:.3f} MiB)\n"
        f"  (a) dedup textures:   -{dedup_saved:>10,} B ({dedup_saved / 1024**2:.3f} MiB) "
        f"[{len(dedup_map)} images / {len(dedup_deletes)} files incl. .import, {len(rewrites)} rewrites]\n"
        f"  (b) pruned orphans:   -{prune_saved:>10,} B ({prune_saved / 1024**2:.3f} MiB) [{len(pruned)} files incl. .import]\n"
        f"  (c) >95s SB loops:    {-music_long_saved:>+11,} B ({-music_long_saved / 1024**2:+.3f} MiB) "
        f"[{len(long_candidates)} shortened]\n"
        f"  projected tracked:     {projected:>10,} B ({projected / 1024**2:.3f} MiB) "
        f"/ target {SOURCE_TARGET / 1024**2:.1f} MiB / acceptance {SOURCE_ACCEPTANCE / 1024**2:.1f} MiB "
        f"/ project_gate {SOURCE_LIMIT / 1024**2:.1f} MiB\n"
        f"  gap vs 44 MiB gate:    {projected - SOURCE_ACCEPTANCE:>+10,} B ({(projected - SOURCE_ACCEPTANCE) / 1024**2:+.3f} MiB)\n"
        f"  gap vs 45 MiB gate:    {projected - SOURCE_LIMIT:>+10,} B ({(projected - SOURCE_LIMIT) / 1024**2:+.3f} MiB)"
    )
    if projected > SOURCE_ACCEPTANCE:
        raise ValueError(
            f"Projected source tree exceeds 44.0 MiB acceptance gate: {projected:,} > {SOURCE_ACCEPTANCE:,} B. "
            f"Use --compact-delivery to include the additional stereo and texture compression. "
            f"(+{((projected - SOURCE_ACCEPTANCE) / 1024**2):.3f} MiB over 44.0 MiB acceptance gate; "
            f"+{((projected - SOURCE_LIMIT) / 1024**2):.3f} MiB over 45.0 MiB project_gate; "
            f"+{((projected - SOURCE_TARGET) / 1024**2):.3f} MiB over 43.5 MiB target)"
        )
    return projected


def check_budget(pending, deletes=()):
    excluded = {".git", ".godot", "_backup_raw_media", "build"}
    size = sum(p.stat().st_size for p in ROOT.rglob("*")
               if not excluded.intersection(p.relative_to(ROOT).parts) and p.is_file())
    for rel in deletes:
        path = ROOT / rel
        if path.resolve() != path or path.is_symlink():
            raise ValueError(f"Refusing redirected deletion: {path}")
        if path.is_file():
            size -= path.stat().st_size
    for rel, src in pending.items():
        path = ROOT / rel
        if path.resolve() != path or path.is_symlink():
            raise ValueError(f"Refusing redirected output: {path}")
        size += src.stat().st_size - (path.stat().st_size if path.exists() else 0)
    print(f"Projected active repo: {size / 1024**2:.3f} / 75 MiB")
    if size > CAP:
        raise ValueError("Active repo exceeds 75 MiB")


def install(pending, scratch, deletes=()):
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
        for rel in sorted(deletes):
            path = ROOT / rel
            if rel in pending or not path.exists():
                continue
            if path.resolve() != path or path.is_symlink():
                raise ValueError(f"Refusing redirected deletion: {path}")
            backup = scratch / f"{len(backups)}.bak"
            shutil.copy2(path, backup)
            path.unlink()
            backups[path] = backup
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
            'For all 157 effects, run --fetch-cc0-sfx ../foley then --sfx-dir ../foley --dry-run. '
            'Remove --dry-run to install, including only the six menu_canon/sfx_* effects. '
            'Custom SFX require CC0 or CC0-1.0 and "field_recording":true. Match existing stems or '
            'category names (e.g. monster/growl.wav, metal_door_open.wav), or map a filename '
            'to a stem or audio-relative path, e.g. {"take.wav":"sfx/weapons/rifle_fire.ogg"}.'
        ),
    )
    parser.add_argument("--models-dir", type=Path)
    parser.add_argument("--music-dir", type=Path)
    parser.add_argument("--ambience-dir", type=Path, help="District and weather recordings by target stem")
    parser.add_argument("--fetch-cc0-sfx", type=Path, help="Download validated CC0 takes into a new or empty folder for --sfx-dir")
    parser.add_argument("--audit-all-sfx", action="store_true", help="Count credited and unverified SFX including menu sound effects")
    parser.add_argument("--sfx-dir", type=Path, help="Map the fetched pack or import credited recordings (WAV, FLAC, OGG, MP3)")
    parser.add_argument("--comfort-master-sfx", action="store_true",
                        help="Soften existing SFX including only sfx_*.ogg in menu_canon")
    parser.add_argument("--fit-source-budget-45mb", action="store_true",
                        help="Deduplicate textures, prune orphans and shorten >95s Buckley loops. Dry-run also previews compact delivery if needed.")
    parser.add_argument("--compact-delivery", action="store_true",
                        help="Permit additional lossy stereo Vorbis and native-resolution WebP compression to meet the source budget")
    parser.add_argument("--textures-dir", type=Path, help="PNG/JPEG/WebP: " + ", ".join((*SURFACES, "night_sky")))
    parser.add_argument("--screens-dir", type=Path, help="PNG/JPEG/WebP: " + ", ".join((*SCREENS, "app_icon_1024")))
    parser.add_argument("--map", type=Path, help="JSON mapping relative filenames to canonical stems")
    parser.add_argument("--dry-run", action="store_true", help="Stage and validate without installing")
    parser.add_argument("--verify-only", action="store_true", help="Check installed and supplied packs without writing")
    parser.add_argument("--audit-synth-audio", action="store_true", help="List release and imported masters without writing")
    args = parser.parse_args()
    if args.compact_delivery and not args.fit_source_budget_45mb:
        parser.error("--compact-delivery requires --fit-source-budget-45mb")
    if args.fit_source_budget_45mb and any((args.sfx_dir, args.music_dir, args.ambience_dir, args.models_dir,
                                          args.textures_dir, args.screens_dir, args.comfort_master_sfx)):
        parser.error("Run --fit-source-budget-45mb separately after importing assets")
    if args.fetch_cc0_sfx:
        if any(value for key, value in vars(args).items() if key != "fetch_cc0_sfx"):
            parser.error("Run --fetch-cc0-sfx separately before importing")
        fetch_cc0(args.fetch_cc0_sfx)
        return
    if not any((args.audit_all_sfx, args.models_dir, args.music_dir, args.ambience_dir, args.sfx_dir,
                args.comfort_master_sfx, args.fit_source_budget_45mb, args.textures_dir, args.screens_dir,
                args.verify_only, args.audit_synth_audio, args.dry_run)):
        parser.error("Supply a pack directory or a read-only mode")
    credits = read_json(ROOT / CREDITS) if (ROOT / CREDITS).exists() else {}
    if args.audit_all_sfx:
        audit_sfx(credits)
    targets = inventory(credits, args.audit_synth_audio, args.verify_only)
    mapping = read_json(args.map) if args.map else {}
    pending = {}
    deletes = set()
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
        if args.fit_source_budget_45mb:
            stage_source_budget_45mb(credits, pending, deletes, scratch, preview=args.dry_run, compact=args.compact_delivery)
        check_budget(pending, deletes)
        if (pending or deletes) and not (args.verify_only or args.dry_run or args.audit_synth_audio or args.audit_all_sfx):
            install(pending, scratch, deletes)
            print(f"Installed {len(pending)} files, removed {len(deletes)} files")


if __name__ == "__main__":
    try:
        main()
    except (OSError, ValueError, TypeError, AttributeError, LookupError, struct.error, subprocess.SubprocessError) as exc:
        raise SystemExit(f"Import failed: {exc}") from exc
