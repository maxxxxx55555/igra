#!/usr/bin/env python3
"""Cycle 49 Antigravity forensic audit of assets/audio and assets/textures."""
import hashlib
import json
import pathlib
import subprocess
import sys

import numpy as np
import soundfile as sf
from PIL import Image
from scipy.signal import welch

ROOT = pathlib.Path(__file__).resolve().parents[1]
AUDIO_DIR = ROOT / "assets" / "audio"
TEX_DIR = ROOT / "assets" / "textures"
OUT_DIR = pathlib.Path(r"C:\Users\Maxsim\Desktop\TLS_v2_release_out")
OUT_DIR.mkdir(parents=True, exist_ok=True)


def audit_audio():
    rows = []
    files = sorted(f for f in AUDIO_DIR.rglob("*") if f.is_file() and f.suffix.lower() in (".ogg", ".wav", ".mp3"))
    for f in files:
        rel = f.relative_to(ROOT).as_posix()
        try:
            x, sr = sf.read(f, dtype="float32", always_2d=True)
        except Exception as exc:
            rows.append({"path": rel, "error": str(exc)})
            continue
        mono = x.mean(axis=1)
        dur = len(mono) / sr
        rms = float(np.sqrt(np.mean(mono ** 2)) + 1e-12)
        rms_db = float(20 * np.log10(rms))
        peak = float(np.max(np.abs(x)) + 1e-12)
        peak_db = float(20 * np.log10(peak))
        crest_db = peak_db - rms_db
        dc = float(np.max(np.abs(x.mean(axis=0))))
        edge_seam = float(np.max(np.abs(x[0] - x[-1])))
        edge_abs = float(np.max(np.abs(x[[0, -1]])))

        nper = min(4096, max(256, len(mono)))
        if len(mono) >= 128:
            freq, psd = welch(mono, sr, nperseg=min(nper, len(mono)))
            total = float(psd.sum() + 1e-20)
            centroid = float((freq * psd).sum() / total)
            sub_100 = float(psd[freq < 100].sum() / total)
            low_300 = float(psd[freq < 300].sum() / total)
            mid_1_2k = float(psd[(freq >= 1000) & (freq < 2000)].sum() / total)
            harsh_2_6k = float(psd[(freq >= 2000) & (freq < 6000)].sum() / total)
            harsh_2_5_5k = float(psd[(freq >= 2500) & (freq < 5000)].sum() / total)
            high_6k = float(psd[freq >= 6000].sum() / total)
            hiss_8_5k = float(psd[freq >= 8500].sum() / total)
            # Spectral flatness (high = noise-like, very low = pure sine/beep)
            geo = float(np.exp(np.mean(np.log(psd + 1e-20))))
            arith = float(np.mean(psd) + 1e-20)
            flatness = geo / arith
            # Narrowband tonal spike ratio (max bin vs median in 200..6000 Hz)
            band = psd[(freq >= 200) & (freq <= 6000)]
            if band.size > 4:
                tonal_spike_db = float(10 * np.log10((band.max() + 1e-20) / (np.median(band) + 1e-20)))
                peak_idx = int(np.argmax(band))
                peak_hz = float(freq[(freq >= 200) & (freq <= 6000)][peak_idx])
            else:
                tonal_spike_db, peak_hz = 0.0, 0.0
            # Zero crossing rate
            zcr = float(np.mean(np.abs(np.diff(np.signbit(mono).astype(np.float32)))))
        else:
            centroid = sub_100 = low_300 = mid_1_2k = harsh_2_6k = harsh_2_5_5k = high_6k = hiss_8_5k = flatness = tonal_spike_db = peak_hz = zcr = 0.0

        # Flag suspicious AI/harsh/synth characteristics
        flags = []
        if harsh_2_6k > 0.30:
            flags.append(f"HARSH_2_6K={harsh_2_6k:.2f}")
        if harsh_2_5_5k > 0.22:
            flags.append(f"HARSH_2.5_5K={harsh_2_5_5k:.2f}")
        if hiss_8_5k > 0.08:
            flags.append(f"HISS_8.5K={hiss_8_5k:.2f}")
        if high_6k > 0.16:
            flags.append(f"BRIGHT_6K={high_6k:.2f}")
        if tonal_spike_db > 22.0 and peak_hz > 600:
            flags.append(f"TONAL_BEEP@{peak_hz:.0f}Hz({tonal_spike_db:.1f}dB)")
        if centroid > 2600:
            flags.append(f"CENTROID={centroid:.0f}Hz")
        if flatness < 0.015 and dur < 2.0 and peak_hz > 400:
            flags.append(f"SYNTH_FLAT={flatness:.4f}")
        if crest_db < 6.0 and dur > 1.0:
            flags.append(f"FLAT_COMP={crest_db:.1f}dB")

        rows.append({
            "path": rel,
            "bytes": f.stat().st_size,
            "sr": sr,
            "ch": x.shape[1],
            "dur": round(dur, 3),
            "rms_db": round(rms_db, 2),
            "peak_db": round(peak_db, 2),
            "crest_db": round(crest_db, 2),
            "dc": round(dc, 6),
            "seam": round(edge_seam, 5),
            "edge": round(edge_abs, 5),
            "centroid": round(centroid, 1),
            "harsh_2_6k": round(harsh_2_6k, 3),
            "harsh_2_5_5k": round(harsh_2_5_5k, 3),
            "high_6k": round(high_6k, 3),
            "hiss_8_5k": round(hiss_8_5k, 3),
            "flatness": round(flatness, 5),
            "tonal_spike_db": round(tonal_spike_db, 1),
            "peak_hz": round(peak_hz, 1),
            "flags": flags,
        })
    return rows


def audit_textures():
    rows = []
    files = sorted(f for f in TEX_DIR.rglob("*") if f.is_file() and f.suffix.lower() in (".png", ".jpg", ".jpeg", ".webp"))
    for f in files:
        rel = f.relative_to(ROOT).as_posix()
        with Image.open(f) as im:
            mode = im.mode
            w, h = im.size
            arr = np.asarray(im.convert("RGB"), dtype=np.float32) / 255.0
        gray = 0.299 * arr[..., 0] + 0.587 * arr[..., 1] + 0.114 * arr[..., 2]
        mean_luma = float(gray.mean())
        std_luma = float(gray.std())
        # Saturation
        mx = arr.max(axis=-1)
        mn = arr.min(axis=-1)
        sat = float(np.where(mx > 1e-4, (mx - mn) / (mx + 1e-4), 0.0).mean())
        # Edge / micro-detail energy via Laplacian variance
        lap = (
            -4 * gray[1:-1, 1:-1]
            + gray[:-2, 1:-1] + gray[2:, 1:-1]
            + gray[1:-1, :-2] + gray[1:-1, 2:]
        )
        lap_var = float(lap.var())
        # Tile seam error (horizontal & vertical wrap difference vs interior neighbor diff)
        h_seam = float(np.abs(arr[:, 0, :] - arr[:, -1, :]).mean())
        v_seam = float(np.abs(arr[0, :, :] - arr[-1, :, :]).mean())
        h_int = float(np.abs(arr[:, 1:, :] - arr[:, :-1, :]).mean() + 1e-6)
        v_int = float(np.abs(arr[1:, :, :] - arr[:-1, :, :]).mean() + 1e-6)
        h_ratio = h_seam / h_int
        v_ratio = v_seam / v_int
        # Check color gradient smoothness / plastic look
        gx = np.abs(gray[:, 1:] - gray[:, :-1])
        gy = np.abs(gray[1:, :] - gray[:-1, :])
        hf_detail = float((gx.mean() + gy.mean()) * 0.5)

        flags = []
        if lap_var < 0.0012 and "_n." not in rel and "normal" not in rel and "rough" not in rel and "orm" not in rel:
            flags.append(f"SMOOTH_PLASTIC(lap={lap_var:.5f})")
        if sat > 0.35 and "_n" not in rel and "normal" not in rel and "ui" not in rel and "icon" not in rel:
            flags.append(f"OVERSAT={sat:.2f}")
        if max(h_ratio, v_ratio) > 2.2 and w >= 128 and h >= 128:
            flags.append(f"SEAM(h={h_ratio:.2f},v={v_ratio:.2f})")
        if w > 1024 or h > 1024:
            flags.append(f"HIGHRES={w}x{h}")

        rows.append({
            "path": rel,
            "bytes": f.stat().st_size,
            "size": f"{w}x{h}",
            "mode": mode,
            "luma": round(mean_luma, 3),
            "std": round(std_luma, 3),
            "sat": round(sat, 3),
            "lap_var": round(lap_var, 5),
            "hf_detail": round(hf_detail, 4),
            "h_seam_r": round(h_ratio, 2),
            "v_seam_r": round(v_ratio, 2),
            "flags": flags,
        })
    return rows


def main():
    audio_rows = audit_audio()
    tex_rows = audit_textures()
    (OUT_DIR / "c49_ag_audio_audit.json").write_text(json.dumps(audio_rows, indent=2), encoding="utf-8")
    (OUT_DIR / "c49_ag_tex_audit.json").write_text(json.dumps(tex_rows, indent=2), encoding="utf-8")

    print(f"=== AUDIO AUDIT SUMMARY: {len(audio_rows)} files, {sum(r.get('bytes',0) for r in audio_rows)} bytes ===")
    flagged_a = [r for r in audio_rows if r.get("flags")]
    print(f"Flagged audio files: {len(flagged_a)} / {len(audio_rows)}")
    for r in sorted(flagged_a, key=lambda z: -z.get("harsh_2_6k", 0)):
        print(f"  {r['path']} ({r['dur']}s {r['sr']}Hz {r['ch']}ch c={r['centroid']}Hz h26={r['harsh_2_6k']} h6={r['high_6k']}): {' '.join(r['flags'])}")

    print("\n=== ALL SFX/UI/CRAFT/MENU/JINGLE AUDIO METRICS (non-music) ===")
    for r in audio_rows:
        if "/music/" not in r["path"] and "/district_details/" not in r["path"] and "/districts/" not in r["path"]:
            if "error" in r:
                print(f"  ERR {r['path']}: {r['error']}")
            else:
                print(f"  {r['path']:58s} {r['dur']:5.2f}s {r['sr']:5d}Hz {r['ch']}ch pk={r['peak_db']:6.1f} rms={r['rms_db']:6.1f} c={r['centroid']:6.0f} h26={r['harsh_2_6k']:.2f} h6={r['high_6k']:.2f} ton={r['tonal_spike_db']:4.1f}@{r['peak_hz']:4.0f} flt={r['flatness']:.4f}")

    print(f"\n=== TEXTURES SUMMARY: {len(tex_rows)} files, {sum(r['bytes'] for r in tex_rows)} bytes ===")
    for r in tex_rows:
        fl = ("  [" + " ".join(r["flags"]) + "]") if r["flags"] else ""
        print(f"  {r['path']:58s} {r['bytes']:7d}B {r['size']:9s} {r['mode']:4s} lum={r['luma']:.2f} std={r['std']:.2f} sat={r['sat']:.2f} lap={r['lap_var']:.5f} seam=({r['h_seam_r']:.2f},{r['v_seam_r']:.2f}){fl}")


if __name__ == "__main__":
    main()
