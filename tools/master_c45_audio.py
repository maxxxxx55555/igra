#!/usr/bin/env python3
"""Cycle 45 audio master: music passages of a minute, guns with a thump and a crack, footsteps and creatures a phone can play.

  python tools/master_c45_audio.py music DIR_OF_FULL_TRACKS   cut the sixteen short beds again from the full recordings
  python tools/master_c45_audio.py sfx                        master the effects named in SFX
  python tools/master_c45_audio.py recode                     encode the other long files again from their first encodes in git
  python tools/master_c45_audio.py ledger                     refresh the hashes in the manifest and the credits

Every source is a recording already credited in assets/real_asset_credits.json. Effects are read from the commit BASE, never from the
working tree, so a second run gives the same files instead of processing them twice.
"""
import hashlib
import io
import json
import pathlib
import re
import subprocess
import sys
from concurrent.futures import ProcessPoolExecutor

import numpy as np
import soundfile as sf
from scipy import signal

ROOT = pathlib.Path(__file__).resolve().parents[1]
AUDIO = ROOT / "assets" / "audio"
BASE = "e34b2caa5"
FLOOR_DB = -7.0  # sample peak; the media gate wants an effect to reach -7.5 dBFS
CEILING_DB = -3.0  # sample peak; a lossy encode adds up to a decibel of true peak and the ledger allows -1.8 dBTP
MUSIC_LUFS = -18.6
MUSIC_RATE = 32000
LOOP_S = range(61, 64)
MUSIC_BITS = "30k"  # sixteen minutes of music in 3.4 MB: the repository cap decides this
CROSS_S = 2.0
# track -> (recording, wanted energy: 0 the quiet passages, 1 the full ones, BPM row or None)
MUSIC = {
    "gas_station": ("petrichor", 0.35, None), "hospital": ("in-this-moment", 0.3, None), "layer_action": ("the-fury", 0.9, None),
    "layer_dark": ("decoherence", 0.3, None), "layer_lit": ("aurora", 0.4, None), "layer_threat_high": ("hour-of-the-witch", 0.8, None),
    "layer_threat_low": ("sanctuary", 0.35, None), "music_battle": ("machina", 0.85, (90, 110)), "music_combat": ("unraveling", 0.8, (90, 110)),
    "music_tension": ("the-encounter", 0.4, (70, 85)), "police": ("signal-to-noise", 0.35, None), "power_station": ("emergent", 0.45, None),
    "school": ("midvinter", 0.3, None), "substation": ("in-search-of-solitude", 0.35, None), "suburbs": ("the-long-way-home", 0.3, None),
    "warehouses": ("nightfall", 0.4, None),
}


# ---- helpers -----------------------------------------------------------------------------------------------------------------------
def db(value):
    return 10.0 ** (value / 20.0)


def band(x, rate, low=None, high=None, order=2):
    nyquist = rate * 0.5
    if low and high:
        sos = signal.butter(order, [low / nyquist, min(high / nyquist, 0.98)], "band", output="sos")
    elif low:
        sos = signal.butter(order, low / nyquist, "high", output="sos")
    else:
        sos = signal.butter(order, min(high / nyquist, 0.98), "low", output="sos")
    return signal.sosfilt(sos, x)


def share(x, rate, low=300.0, high=6000.0):
    """The part of the energy that a phone speaker can play."""
    power = np.abs(np.fft.rfft(x * np.hanning(len(x)))) ** 2
    freq = np.fft.rfftfreq(len(x), 1.0 / rate)
    return float(power[(freq > low) & (freq < high)].sum() / (power.sum() + 1e-15))


def weighted(x, rate):
    """Loudness by ear: a K-like weighting, then the energy of the loudest 100 ms."""
    y = band(x, rate, 60.0) + 0.58 * band(x, rate, 1500.0)
    n = max(1, int(rate * 0.1))
    return float(np.sqrt(np.convolve(y ** 2, np.ones(n) / n, "same").max()) + 1e-12)


def limit(x, rate, ceiling_db=CEILING_DB):
    ceiling = db(ceiling_db)
    need = np.maximum(np.abs(x) / ceiling, 1.0)
    look = max(1, int(rate * 0.0015))
    peak = np.array([1.0]) if not len(need) else signal.lfilter(np.ones(1), 1, need)
    peak = np.maximum.reduce([np.roll(np.pad(peak, look), k)[look:-look] for k in range(-look, look + 1, max(1, look // 12))])
    release = np.exp(-1.0 / (rate * 0.05))
    gain = np.empty_like(peak)
    level = 1.0
    for i, value in enumerate(peak):
        level = value if value > level else max(value, 1.0 + (level - 1.0) * release)
        gain[i] = level
    return np.clip(x / gain, -ceiling, ceiling)


# The game plays these two from an offset inside the file, so their heads stay where they are.
SLICED = ("sfx/monster_destroyer_hum", "sfx/architect_sting")


def tidy(x, rate, head=True, tail_db=-62.0):
    """No dead air before the sound, no silence after it, no click at either end."""
    level = np.abs(x)
    top = level.max() + 1e-12
    live = np.flatnonzero(level > top * db(tail_db))
    first = int(np.flatnonzero(level > top * 0.03)[0]) if head else 0
    first = max(0, first - int(rate * 0.004))
    x = x[first:min(len(x), live[-1] + int(rate * 0.02))].copy()
    x -= x.mean()
    rise, fall = int(rate * 0.0008), min(int(rate * 0.03), len(x) // 4)
    x[:rise] *= np.linspace(0.0, 1.0, rise)
    x[-fall:] *= np.cos(np.linspace(0.0, np.pi / 2.0, fall)) ** 2
    return x


def shift(x, factor):
    """Tape speed: over 1 is higher and shorter."""
    count = max(2, int(len(x) / factor))
    return np.interp(np.linspace(0.0, len(x) - 1.0, count), np.arange(len(x)), x)


def add(x, layer, gain, at=0):
    out = np.zeros(max(len(x), at + len(layer)))
    out[:len(x)] = x
    out[at:at + len(layer)] += layer * gain
    return out


def excite(x, rate, target):
    """Overtones of the low body, as a small speaker needs them: the ear hears the missing fundamental. Stops at the wanted share."""
    low = band(x, rate, 45.0, 420.0)
    low /= np.abs(low).max() + 1e-12
    rough = np.tanh(5.0 * low + 0.35) - np.tanh(0.35)
    tone = band(band(rough, rate, 280.0), rate, None, 3200.0, 1)
    tone *= np.sqrt(np.mean(x ** 2) / (np.mean(tone ** 2) + 1e-12))
    best = x
    for mix in np.linspace(0.0, 1.6, 33):
        best = x * (1.0 - 0.35 * min(mix, 1.0)) + tone * mix
        if share(best, rate) >= target:
            break
    return best


# ---- effects -----------------------------------------------------------------------------------------------------------------------
def load(name):
    raw = subprocess.run(["git", "show", "%s:assets/audio/%s.ogg" % (BASE, name)], cwd=ROOT, capture_output=True, check=True).stdout
    data, rate = sf.read(io.BytesIO(raw), always_2d=True)
    return data.mean(axis=1), rate


def borrow(name, rate):
    data, own = load(name)
    return signal.resample_poly(data, rate, own) if own != rate else data


def gun(name, x, rate, sub, crack, seed):
    """sub = (Hz start, Hz end, seconds, gain), crack = (low Hz, high Hz, seconds, gain) around the recorded shot."""
    rng = np.random.default_rng(seed)
    x = np.tanh(1.7 * x / np.abs(x).max()) * 0.8
    hit = int(np.argmax(np.abs(x) > 0.25))
    t = np.arange(int(rate * sub[2] * 5.0)) / rate
    pitch = sub[1] + (sub[0] - sub[1]) * np.exp(-t / (sub[2] * 0.45))
    thump = np.sin(2.0 * np.pi * np.cumsum(pitch) / rate) * np.exp(-t / sub[2]) * (1.0 - np.exp(-t / 0.0012))
    t = np.arange(int(rate * crack[2] * 9.0)) / rate
    snap = band(rng.standard_normal(len(t)), rate, crack[0], crack[1]) * np.exp(-t / crack[2])
    snap /= np.abs(snap).max()
    # The street answers in the highs too: dark noise that follows the recorded tail.
    envelope = np.sqrt(np.maximum(band(x ** 2, rate, None, 30.0, 1), 0.0))
    air = band(rng.standard_normal(len(x)), rate, 1800.0, 6500.0) * envelope
    out = add(add(x, thump, sub[3], hit), snap, crack[3], max(0, hit - int(rate * 0.0006)))
    return add(out, air / (np.abs(air).max() + 1e-12), 0.10)


def step(x, rate, slap, wet, pitch, body):
    out = body * excite(x, rate, 0.10)
    dry, splash = borrow("sfx/footstep_concrete", rate), borrow("sfx/step_asphalt_wet", rate)
    out = add(out, shift(dry, pitch) / np.abs(dry).max(), slap)
    return add(out, shift(splash, pitch * 1.04) / np.abs(splash).max(), wet, int(rate * 0.006))[:int(len(x) * 1.05)]


def flesh(x, rate, target, gain):
    """A wet slap on the front of a blow."""
    wet = shift(borrow("sfx/step_puddle", rate), 0.78)[:int(rate * 0.16)]
    wet = wet * np.exp(-np.arange(len(wet)) / (rate * 0.05))
    return add(excite(x, rate, target), wet / (np.abs(wet).max() + 1e-12), gain * np.abs(x).max())


SFX = {
    "sfx/weapons/pistol_fire": lambda x, r: gun("pistol", x, r, (150, 62, 0.045, 0.55), (2200, 9000, 0.0045, 0.62), 1),
    "sfx/weapons/rifle_fire": lambda x, r: gun("rifle", x, r, (125, 52, 0.060, 0.62), (2600, 10000, 0.0060, 0.70), 2),
    "sfx/weapons/shotgun_fire": lambda x, r: gun("shotgun", x, r, (100, 40, 0.110, 0.85), (1300, 7000, 0.0110, 0.58), 3),
    "sfx/sfx_shoot": lambda x, r: gun("shoot", x, r, (130, 55, 0.055, 0.58), (2400, 9500, 0.0055, 0.62), 4),
    "sfx/shot_light": lambda x, r: gun("light", x, r, (150, 62, 0.045, 0.50), (2200, 9000, 0.0045, 0.58), 5),
    "sfx/shot_heavy": lambda x, r: gun("heavy", x, r, (100, 40, 0.110, 0.82), (1300, 7000, 0.0110, 0.55), 6),
    "sfx/weapons/pistol_distant": lambda x, r: excite(x, r, 0.42),
    "sfx/weapons/rifle_distant": lambda x, r: excite(x, r, 0.42),
    "sfx/weapons/shotgun_distant": lambda x, r: excite(x, r, 0.36),
    "sfx/footsteps/concrete_walk": lambda x, r: step(x, r, 0.62, 0.20, 0.96, 0.50),
    "sfx/footsteps/concrete_jog": lambda x, r: step(x, r, 0.72, 0.30, 1.05, 0.50),
    "sfx/footsteps/concrete_sprint": lambda x, r: step(x, r, 0.85, 0.42, 1.13, 0.55),
    "sfx/step_concrete": lambda x, r: step(x, r, 0.62, 0.22, 1.00, 0.50),
    "sfx/footsteps/tile_walk": lambda x, r: step(x, r, 0.34, 0.06, 1.22, 0.85),
    "sfx/footsteps/tile_jog": lambda x, r: step(x, r, 0.40, 0.08, 1.30, 0.85),
    "sfx/footsteps/tile_sprint": lambda x, r: step(x, r, 0.46, 0.10, 1.38, 0.85),
    "sfx/mon_brute_step": lambda x, r: step(x, r, 0.42, 0.16, 0.62, 0.85),
    "sfx/mon_tvar_step": lambda x, r: step(x, r, 0.40, 0.26, 0.80, 0.80),
    "sfx/mon_brute_hit": lambda x, r: flesh(x, r, 0.30, 0.50),
    "sfx/mon_tvar_hit": lambda x, r: flesh(x, r, 0.30, 0.55),
    "sfx/mon_sniper_hit": lambda x, r: flesh(x, r, 0.32, 0.45),
    "sfx/mon_rotter_hit": lambda x, r: flesh(x, r, 0.32, 0.60),
    "sfx/sfx_hit": lambda x, r: flesh(x, r, 0.30, 0.50),
    "sfx/mon_brute_attack": lambda x, r: excite(x, r, 0.30),
    "sfx/mon_brute_death": lambda x, r: excite(x, r, 0.28),
    "sfx/mon_burner_attack": lambda x, r: excite(x, r, 0.42),
    "sfx/mon_burner_death": lambda x, r: excite(x, r, 0.34),
    "sfx/mon_rotter_attack": lambda x, r: excite(x, r, 0.36),
    "sfx/mon_sniper_attack": lambda x, r: excite(x, r, 0.42),
    "sfx/mon_tvar_attack": lambda x, r: excite(x, r, 0.36),
    "sfx/monster_destroyer_hum": lambda x, r: excite(x, r, 0.22),
    "sfx/architect_sting": lambda x, r: excite(x, r, 0.32),
    "sfx/tvar_sting": lambda x, r: excite(x, r, 0.36),
    "sfx/sfx_enemy_warn": lambda x, r: excite(x, r, 0.40),
    "sfx/sfx_hurt": lambda x, r: excite(x, r, 0.36),
    "sfx/interact/item_drop": lambda x, r: excite(x, r, 0.36),
    "ui/ui_boss_sting": lambda x, r: excite(x, r, 0.24),
    # Only trimmed: a late start reads as lag on a touch screen, a silent end is bytes and a held voice.
    "sfx/sfx_click": lambda x, r: x, "sfx/mon_hound_death": lambda x, r: x, "sfx/interact/loot_pickup_rare": lambda x, r: x,
    "sfx/interact/cabinet_close": lambda x, r: x, "sfx/interact/fuse_insert": lambda x, r: x,
    "sfx/interact/sfx_manhole_burst_open": lambda x, r: x, "sfx/interact/sfx_manhole_knock_metal": lambda x, r: x,
    "sfx/interact/workbench_open": lambda x, r: x, "ui/sfx_speedrun_medal_unlock": lambda x, r: x,
    "jingles/ach_unlock": lambda x, r: x, "menu_canon/sfx_lamp_relay_ignite": lambda x, r: x,
}


def ogg(x, rate, path, quality, out_rate=None):
    command = ["ffmpeg", "-v", "error", "-y", "-f", "f32le", "-ar", str(rate), "-ac", "1", "-i", "-", "-map_metadata", "-1",
               "-fflags", "+bitexact", "-flags:a", "+bitexact", "-c:a", "libvorbis"] + (["-b:a", quality] if isinstance(quality, str) else ["-q:a", str(quality)])
    if out_rate:
        command += ["-ar", str(out_rate)]
    subprocess.run(command + [str(path)], input=x.astype(np.float32).tobytes(), check=True)


def one_effect(name):
    x, rate = load(name)
    before = (len(x) / rate, share(x, rate), weighted(x, rate))
    y = tidy(SFX[name](x, rate), rate, name not in SLICED)
    y *= before[2] / weighted(y, rate)
    peak = np.abs(y).max()
    if peak > db(CEILING_DB):
        y = limit(y, rate)
    y *= max(1.0, db(FLOOR_DB) / np.abs(y).max())
    path = AUDIO / (name + ".ogg")
    ogg(y, rate, path, 3.0)
    check, _ = sf.read(path)
    return "%-38s %.2f>%.2fs  phone %.2f>%.2f  level %+.1f dB  peak %.1f" % (
        name, before[0], len(check) / rate, before[1], share(check, rate), 20 * np.log10(weighted(check, rate) / before[2]),
        20 * np.log10(np.abs(check).max()))


# ---- music -------------------------------------------------------------------------------------------------------------------------
def render(x, rate, chosen, stretch, path, mp):
    """Cut, join, level and encode one passage; returns what the file measures."""
    _, start, length = chosen
    cross = int(CROSS_S * rate)
    piece = x[start * rate:(start + length) * rate + cross].copy()
    if abs(stretch - 1.0) > 0.002:
        raw = subprocess.run(["ffmpeg", "-v", "error", "-f", "f32le", "-ar", str(rate), "-ac", "1", "-i", "-", "-af", "rubberband=tempo=%.5f" % stretch,
                              "-f", "f32le", "-"], input=piece.astype(np.float32).tobytes(), capture_output=True, check=True).stdout
        piece = np.frombuffer(raw, np.float32).astype(np.float64)
    body = piece[:-cross].copy()
    ramp = np.linspace(0.0, np.pi / 2.0, cross)
    body[:cross] = body[:cross] * np.sin(ramp) + piece[-cross:] * np.cos(ramp)
    body -= body.mean()
    # The loop has no seam in its middle, so its file may begin anywhere: at a zero crossing of the quietest moment.
    quiet = np.convolve(np.r_[body[-rate // 40:], body, body[:rate // 40]] ** 2, np.ones(rate // 20) / (rate // 20), "valid")[:len(body)]
    cross_at = np.flatnonzero((body[:-1] <= 0.0) & (body[1:] > 0.0)) + 1
    slope = np.abs(body[cross_at] - body[cross_at - 1])
    body = np.roll(body, -int(cross_at[np.argmin(np.sqrt(quiet[cross_at]) + slope * 4.0)]))
    aim = MUSIC_LUFS
    top = -2.9
    for _ in range(5):
        ring = body * db(aim - loud(body, mp, path))
        lead = rate * 2  # the limiter meets the start of the loop with the gain it had at the end
        ogg(limit(np.r_[ring[-lead:], ring], rate, top)[lead:], rate, path, MUSIC_BITS, MUSIC_RATE)
        got = mp.measure(path)
        if abs(got[0] - MUSIC_LUFS) < 0.2 and got[1] <= -2.0:
            break
        aim += MUSIC_LUFS - got[0]
        top -= max(0.0, got[1] + 2.1)
    return got


def one_track(job):
    name, folder = job
    sys.path.insert(0, str(ROOT / "tools" / "qa_sim"))
    import music_audit
    import music_post as mp
    slug, energy, tempo = MUSIC[name]
    x = mp.decode(pathlib.Path(folder) / ("sb_%s.mp3" % slug)).astype(np.float64)
    rate = mp.SR
    x = band(x, rate, 28.0)  # below that a phone only loses headroom
    seconds = len(x) // rate
    rms = np.array([20 * np.log10(np.sqrt(np.mean(x[i * rate:(i + 1) * rate] ** 2)) + 1e-6) for i in range(seconds)])
    colour = []
    for i in range(seconds):
        power = np.abs(np.fft.rfft(x[i * rate:(i + 1) * rate] * np.hanning(rate))) ** 2
        edge = np.geomspace(40, 9000, 25)
        freq = np.fft.rfftfreq(rate, 1.0 / rate)
        colour.append([10 * np.log10(power[(freq >= a) & (freq < b)].sum() + 1e-3) for a, b in zip(edge, edge[1:])])
    colour = np.array(colour)
    want = np.quantile(rms[4:-6], energy)
    picks = []
    for start in range(3, seconds - LOOP_S[0] - 5):
        for length in LOOP_S:
            end = start + length
            if end + 3 > seconds - 2:
                continue
            inside = rms[start:end]
            join = np.abs(colour[start:start + 2].mean(0) - colour[end:end + 2].mean(0)).mean()
            picks.append((abs(np.median(inside) - want) * 0.8 + inside.std() * 1.2 + max(0.0, want - 16.0 - inside.min()) + join * 0.9, start, length))
    picks.sort()
    options = [(0.0, 1.0, picks[0])]
    if tempo:
        # Passages near the row by their own pulse first; the pulse is moved the rest of the way without touching the pitch. The finished
        # file decides, because its pulse is what the audit reads.
        options = []
        for pick in picks[:200:3]:
            bpm, _ = music_audit.pulse(x[pick[1] * rate:(pick[1] + pick[2]) * rate])
            for value in (bpm, bpm / 2, bpm * 2) if bpm else ():
                aim = float(np.clip(value, tempo[0] + 1, tempo[1] - 1))
                options.append((round(abs(np.log(aim / value)), 3), aim / value, pick))
        options = sorted(options)[:12]
    path = AUDIO / "music" / (name + ".ogg")
    for _, stretch, chosen in options:
        got = render(x, rate, chosen, stretch, path, mp)
        bpm, _ = music_audit.pulse(mp.decode(path))
        if not tempo or bpm is None or any(tempo[0] <= v <= tempo[1] for v in (bpm, bpm / 2, bpm * 2)):
            break
    start = chosen[1]
    y = mp.decode(path)
    bpm, _ = music_audit.pulse(y)
    return "%-18s %s from %d s, %.1f s, x%.3f  %.1f LUFS  %.1f dBTP  seam %.4f  %s BPM  %d KB" % (
        name, slug, start, got[2], stretch, got[0], got[1], abs(float(y[0] - y[-1])), "%.0f" % bpm if bpm else "-", path.stat().st_size // 1024)


def loud(x, mp, path):
    probe = path.with_name("_" + path.stem + "_probe.wav")
    sf.write(probe, x / max(1.0, np.abs(x).max()), mp.SR, subtype="FLOAT")
    try:
        return mp.measure(probe)[0] + 20 * np.log10(max(1.0, np.abs(x).max()))
    finally:
        probe.unlink()


# ---- long files --------------------------------------------------------------------------------------------------------------------
# These had been encoded two or three times over. The first encode is still in git, so it is the source, at the bitrate of the music.
FIRST = "336cdf147"
RECODE = {"music/scott_buckley_hymn": ("f5e9274b7", "30k"), "music/scott_buckley_moonlight": ("f5e9274b7", "30k")}
RECODE.update({"music/music_boss_dark_p%d" % n: (FIRST, "30k") for n in (1, 2, 3)})
RECODE.update({"music/cue_" + n: (FIRST, "46k") for n in ("death", "first_light", "grid_cascade", "victory")})
RECODE.update({"ending_music/ending_%s_full" % n: (FIRST, "46k") for n in ("dark", "light")})
RECODE.update({"ambience/districts/" + n: (FIRST, "30k") for n in (
    "gas_station_dark", "hospital_dark", "industrial_dark", "industrial_lit", "park_dark", "park_lit", "police_dark", "power_station_dark",
    "residential_dark", "residential_lit", "school_dark", "substation_dark", "suburbs_dark", "warehouses_dark")})


def one_recode(name):
    """Same cut, same loudness and same channels as the shipped file; only the encode is new."""
    commit, bits = RECODE[name]
    path = AUDIO / (name + ".ogg")
    read = lambda at: subprocess.run(["git", "show", "%s:assets/audio/%s.ogg" % (at, name)], cwd=ROOT, capture_output=True, check=True).stdout
    shipped, _ = sf.read(io.BytesIO(read(BASE)), always_2d=True)
    path.write_bytes(read(BASE))
    want = meter(path)["lufs"]
    x, rate = sf.read(io.BytesIO(read(commit)), always_2d=True)
    if shipped.shape[1] == 1:
        x = x.mean(axis=1, keepdims=True)
    starts = []
    probe = path.with_name("_" + path.stem + "_probe.wav")
    sf.write(probe, x, rate, subtype="FLOAT")
    gain = want - meter(probe)["lufs"]
    if "/cue_" not in name and "ending" not in name:  # a loop may begin at the calmest zero crossing of its first 60 ms
        head = x[:int(rate * 0.06)].mean(axis=1)
        zero = np.flatnonzero((head[:-1] <= 0.0) & (head[1:] > 0.0)) + 1
        starts = [int(z) for z in zero[np.argsort(np.abs(head[zero] - head[zero - 1]))]]
    probe.unlink()
    if not starts:  # played once: it has to end in silence, not on a click
        tail = int(rate * 0.02)
        x[-tail:] *= np.linspace(1.0, 0.0, tail)[:, None] ** 2
        x[:rate // 500] *= np.linspace(0.0, 1.0, rate // 500)[:, None]
    top = -2.9
    original = x
    for _ in range(9):
        y = x * db(gain)
        if np.abs(y).max() > db(top):
            lead = min(rate * 2, len(y))
            y = np.stack([limit(np.r_[c[-lead:], c], rate, top)[lead:] for c in y.T], axis=1)
        subprocess.run(["ffmpeg", "-v", "error", "-y", "-f", "f32le", "-ar", str(rate), "-ac", str(y.shape[1]), "-i", "-", "-map_metadata", "-1",
                        "-fflags", "+bitexact", "-flags:a", "+bitexact", "-c:a", "libvorbis", "-b:a", bits, "-ar", str(MUSIC_RATE), str(path)],
                       input=y.astype(np.float32).tobytes(), check=True)
        got = meter(path)
        if abs(got["lufs"] - want) <= 0.2 and got["true_peak_dbtp"] <= -2.0 and (got["seam_delta"] <= 0.012 or not starts):
            break
        if got["seam_delta"] > 0.012 and starts:
            x = np.roll(original, -starts.pop(0), axis=0)
        gain += want - got["lufs"]
        top -= max(0.0, got["true_peak_dbtp"] + 2.1)
    return "%-38s %.1f>%.1f LUFS  %.1f dBTP  seam %.4f  %d KB" % (name, want, got["lufs"], got["true_peak_dbtp"], got["seam_delta"], path.stat().st_size // 1024)


# ---- records -----------------------------------------------------------------------------------------------------------------------
def meter(path):
    text = subprocess.run(["ffmpeg", "-hide_banner", "-nostats", "-i", str(path), "-af", "ebur128=peak=true", "-f", "null", "-"],
                          capture_output=True, text=True, encoding="utf-8", errors="replace").stderr
    tail = text[text.rfind("Summary:"):]
    lufs, peak = re.search(r"I:\s+(-?[\d.]+) LUFS", tail), re.search(r"Peak:\s+(-?[\d.]+) dBFS", tail)
    data, _ = sf.read(path, always_2d=True)
    mono = data.mean(axis=1)
    return {"ok": True, "lufs": float(lufs.group(1)), "true_peak_dbtp": float(peak.group(1)),
            "sample_peak_dbfs": round(float(20 * np.log10(np.abs(data).max() + 1e-9)), 2), "dc_offset": round(abs(float(mono.mean())), 6),
            "seam_delta": round(abs(float(mono[0] - mono[-1])), 4)}


def ledger():
    manifest_path, credits_path = ROOT / "MEDIA_OPTIMIZATION_MANIFEST.json", ROOT / "assets" / "real_asset_credits.json"
    manifest = json.loads(manifest_path.read_text(encoding="utf-8"))
    credit_text = credits_path.read_text(encoding="utf-8")
    changed = 0
    for row in manifest["audio"]:
        path = ROOT / row["file"]
        raw = path.read_bytes()
        digest = hashlib.sha256(raw).hexdigest()
        if digest == row["sha256"]:
            continue
        credit_text = credit_text.replace(row["sha256"], digest)
        row["before_kb"], row["after_kb"], row["sha256"] = row["after_kb"], round(len(raw) / 1024, 1), digest
        row["metrics"] = meter(path)
        assert row["metrics"]["true_peak_dbtp"] <= -1.8, (row["file"], row["metrics"])
        changed += 1
    total = sum(r["after_kb"] for r in manifest["audio"] + manifest["textures"])
    manifest["summary"]["total_media_mb"] = round(total / 1024, 2)
    dump = json.dumps(manifest, ensure_ascii=False, indent=2)
    manifest_path.write_text(dump + "\n", encoding="utf-8", newline="\r\n")
    credits_path.write_text(credit_text, encoding="utf-8", newline="\r\n")  # as git holds it
    print("ledger: %d file(s) refreshed, media %.2f MB" % (changed, manifest["summary"]["total_media_mb"]))


def main(argv):
    if argv[:1] == ["ledger"]:
        ledger()
        return 0
    if argv[:1] == ["sfx"]:
        work, jobs = one_effect, [n for n in SFX if not argv[1:] or any(a in n for a in argv[1:])]
    elif argv[:1] == ["recode"]:
        work, jobs = one_recode, list(RECODE)
    elif argv[:1] == ["music"] and len(argv) > 1:
        work, jobs = one_track, [(n, argv[1]) for n in MUSIC if not argv[2:] or n in argv[2:]]
    else:
        print(__doc__)
        return 2
    with ProcessPoolExecutor(6) as pool:
        for line in pool.map(work, jobs):
            print(line, flush=True)
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
