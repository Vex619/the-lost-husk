#!/usr/bin/env python3
"""Quantitative audio QA verifier for /var/tmp/tlh_trailer_v2/master_audio_48k.wav.

Checks:
  1. ffprobe format, sample rate (48kHz), channels (2), duration (within +/-16 ms of blueprint).
  2. ffmpeg ebur128 integrated loudness (-14.5..-13.5 LUFS), true peak (<= -1.2 dBTP), LRA (8.0..12.0 LU).
  3. ffmpeg astats & numpy clipping/NaN/Inf/phase/mono-fold checks.
  4. Dynamic contrast: Act III Zero-Light drop dips >= 18.0 dB below Act IV climax RMS.
  5. Telemetry transient lock audit on exact rendered Phase 2 frames.
  6. librosa spectral & rhythmic feature extraction (daw-master:audio-analyzer style).
"""

from __future__ import annotations

import json
import os
import re
import subprocess
import sys

import librosa
import numpy as np
from scipy.io import wavfile

MASTER_WAV = "/var/tmp/tlh_trailer_v2/master_audio_48k.wav"
BLUEPRINT_JSON = "/home/dharmishthantal/the-lost-husk/tools/trailer_v2/director_blueprint.json"
TELEMETRY_DIR = "/var/tmp/tlh_trailer_v2/telemetry"
OUT_SUMMARY_JSON = "/var/tmp/tlh_trailer_v2/audio_qa_metrics.json"


def lin_to_db(val: float) -> float:
    return float(20.0 * np.log10(max(val, 1e-12)))


def seg_rms_db(x: np.ndarray, sr: int, t0: float, t1: float) -> float:
    i0 = max(0, int(round(t0 * sr)))
    i1 = min(len(x), int(round(t1 * sr)))
    if i1 <= i0:
        return -120.0
    s = x[i0:i1].astype(np.float64)
    return lin_to_db(float(np.sqrt(np.mean(s * s))))


def seg_peak_db(x: np.ndarray, sr: int, t0: float, t1: float) -> float:
    i0 = max(0, int(round(t0 * sr)))
    i1 = min(len(x), int(round(t1 * sr)))
    if i1 <= i0:
        return -120.0
    return lin_to_db(float(np.max(np.abs(x[i0:i1]))))


def main() -> None:
    if not os.path.isfile(MASTER_WAV):
        raise FileNotFoundError(f"Missing master WAV: {MASTER_WAV}")

    with open(BLUEPRINT_JSON, "r", encoding="utf-8") as f:
        bp = json.load(f)
    expected_dur = float(bp["total_frames"]) / float(bp["fps"])
    shots_by_id = {s["id"]: s for s in bp["shots"]}

    # 1. ffprobe check
    probe_raw = subprocess.check_output(
        [
            "ffprobe", "-v", "error", "-print_format", "json",
            "-show_format", "-show_streams", MASTER_WAV,
        ],
        text=True,
    )
    probe = json.loads(probe_raw)
    st = probe["streams"][0]
    sr = int(st["sample_rate"])
    ch = int(st["channels"])
    codec = st["codec_name"]
    dur = float(probe["format"]["duration"])
    dur_err_ms = (dur - expected_dur) * 1000.0
    print("=== FFPROBE ===")
    print(f"codec={codec} sample_rate={sr} channels={ch} duration={dur:.6f}s expected={expected_dur:.6f}s diff={dur_err_ms:+.3f}ms")

    # 2. ffmpeg ebur128
    ebu_p = subprocess.run(
        ["ffmpeg", "-hide_banner", "-nostats", "-i", MASTER_WAV, "-vn", "-af", "ebur128=peak=true", "-f", "null", "-"],
        capture_output=True, text=True, check=True,
    )
    ebu_sum = ebu_p.stderr[ebu_p.stderr.rfind("Summary:") :]
    print("\n=== FFMPEG EBUR128 SUMMARY ===")
    print(ebu_sum.strip())
    i_m = re.search(r"I:\s+(-?[\d.]+)\s+LUFS", ebu_sum)
    lra_m = re.search(r"LRA:\s+(-?[\d.]+)\s+LU", ebu_sum)
    tp_m = re.search(r"Peak:\s+(-?[\d.]+)\s+dBFS", ebu_sum)
    lufs_i = float(i_m.group(1)) if i_m else float("nan")
    lra = float(lra_m.group(1)) if lra_m else float("nan")
    tp_db = float(tp_m.group(1)) if tp_m else float("nan")

    # 3. ffmpeg astats
    ast_p = subprocess.run(
        ["ffmpeg", "-hide_banner", "-nostats", "-i", MASTER_WAV, "-vn", "-af", "astats=metadata=0:reset=0", "-f", "null", "-"],
        capture_output=True, text=True, check=True,
    )
    ast_tail = ast_p.stderr[ast_p.stderr.find("Overall") :]
    print("\n=== FFMPEG ASTATS OVERALL ===")
    print(ast_tail.strip())

    # 4. Numpy exact sample / phase / dynamic contrast checks
    sr_w, data = wavfile.read(MASTER_WAV)
    x = data.astype(np.float32) / 32768.0
    n_samples = len(x)
    clipped = int(np.sum(np.abs(x) >= 0.9999))
    nans = int(np.sum(~np.isfinite(x)))
    stereo_rms = float(np.sqrt(np.mean(x.astype(np.float64) ** 2)))
    mono = 0.5 * (x[:, 0].astype(np.float64) + x[:, 1].astype(np.float64))
    mono_rms = float(np.sqrt(np.mean(mono * mono)))
    mono_drop_db = lin_to_db(stereo_rms) - lin_to_db(mono_rms)
    corr = float(np.corrcoef(x[:, 0].astype(np.float64), x[:, 1].astype(np.float64))[0, 1])

    windows = [
        ("Act I Breath", 0.00, 18.00),
        ("Act II Kinetic", 18.00, 42.00),
        ("Act III Drop", 42.30, 45.50),
        ("Act III Void", 42.30, 55.65),
        ("Act III Portal Surge", 56.75, 60.00),
        ("Act IV Boss Run", 60.00, 75.95),
        ("Wing-Sever Notch", 76.15, 78.40),
        ("Act IV Climax P2", 78.50, 84.00),
        ("Title Slam", 84.00, 91.00),
        ("Pre-Coda Black", 91.00, 91.48),
        ("Dread Coda", 91.50, 95.50),
        ("Final Black", 95.68, 96.00),
    ]
    act_rms = {}
    print("\n=== PER-SECTION RMS & PEAK ===")
    for name, a, b in windows:
        r = seg_rms_db(x, sr_w, a, b)
        p = seg_peak_db(x, sr_w, a, b)
        act_rms[name] = {"start_s": a, "end_s": b, "rms_db": round(r, 2), "peak_db": round(p, 2)}
        print(f"  {name:22s} ({a:5.2f}-{b:5.2f}s): RMS={r:+7.2f} dBFS | Peak={p:+7.2f} dBFS")

    drop_vs_climax = act_rms["Act IV Climax P2"]["rms_db"] - act_rms["Act III Drop"]["rms_db"]
    void_vs_climax = act_rms["Act IV Climax P2"]["rms_db"] - act_rms["Act III Void"]["rms_db"]
    drop_vs_bosses = act_rms["Act IV Boss Run"]["rms_db"] - act_rms["Act III Drop"]["rms_db"]
    sever_notch_vs_climax = act_rms["Act IV Climax P2"]["rms_db"] - act_rms["Wing-Sever Notch"]["rms_db"]

    print("\n=== DYNAMIC CONTRAST ===")
    print(f"  Act IV Climax - Act III Drop  = {drop_vs_climax:+.2f} dB (gate: >= 18.0 dB)")
    print(f"  Act IV Climax - Act III Void  = {void_vs_climax:+.2f} dB")
    print(f"  Act IV Bosses - Act III Drop  = {drop_vs_bosses:+.2f} dB")
    print(f"  Act IV Climax - Sever Notch   = {sever_notch_vs_climax:+.2f} dB")
    print(f"  stereo_rms={lin_to_db(stereo_rms):+.2f} dBFS | mono_drop={mono_drop_db:.2f} dB | L/R corr={corr:.3f} | clipped={clipped} | nonfinite={nans}")

    # 5. Telemetry transient lock audit
    def gsec(sid: str, lf: int) -> float:
        return (shots_by_id[sid]["start_frame"] + lf) / 60.0

    anchors = []
    for sid, label, key in [
        ("shot_11_p10_cyan_parry_plate", "P10 Cyan Parry", "parry_frames"),
        ("shot_17_zero_light_collapse", "Zero-Light Collapse", "xdim_flip_frame"),
        ("shot_21_unlit_choir_portal_escape", "Portal Spawn", "portal_spawn_frame"),
        ("shot_21_unlit_choir_portal_escape", "Portal Escape", "portal_frame"),
        ("shot_24_boss_choir_cyan_parry", "Choir Cyan Parry", "parry_frames"),
        ("shot_25_shoebill_p1_parry", "Shoebill Cyan Parry", "parry_frames"),
        ("shot_26_shoebill_sever_p2", "Wing-Sever Hitstop", "wing_sever_frame"),
    ]:
        td = json.load(open(os.path.join(TELEMETRY_DIR, f"{sid}.json")))
        val = td[key]
        lf = val[0] if isinstance(val, list) else val
        t = gsec(sid, int(lf))
        pre_pk = seg_peak_db(x, sr_w, max(0.0, t - 0.060), max(0.0, t - 0.005))
        hit_pk = seg_peak_db(x, sr_w, t - 0.005, min(dur, t + 0.045))
        anchors.append((label, sid, lf, t, pre_pk, hit_pk))

    print("\n=== TELEMETRY TRANSIENT LOCK AUDIT (+/-20-45ms window) ===")
    for label, sid, lf, t, pre_pk, hit_pk in anchors:
        print(f"  {label:22s} ({sid} f={lf:3d}, {t:6.3f}s): pre={pre_pk:+6.2f} dBFS | hit={hit_pk:+6.2f} dBFS | delta={hit_pk - pre_pk:+6.2f} dB")

    # 6. librosa (daw-master:audio-analyzer) feature extraction
    y_mono = mono.astype(np.float32)
    tempo_est, beats = librosa.beat.beat_track(y=y_mono, sr=sr_w)
    tempo_val = float(np.atleast_1d(tempo_est)[0])
    centroid = float(np.mean(librosa.feature.spectral_centroid(y=y_mono, sr=sr_w)))
    rolloff = float(np.mean(librosa.feature.spectral_rolloff(y=y_mono, sr=sr_w)))
    flatness = float(np.mean(librosa.feature.spectral_flatness(y=y_mono)))
    zcr = float(np.mean(librosa.feature.zero_crossing_rate(y=y_mono)))
    y_harm, y_perc = librosa.effects.hpss(y_mono)
    e_h = float(np.sum(y_harm ** 2))
    e_p = float(np.sum(y_perc ** 2))
    harm_ratio = e_h / max(e_h + e_p, 1e-12)
    perc_ratio = e_p / max(e_h + e_p, 1e-12)
    onsets = librosa.onset.onset_detect(y=y_mono, sr=sr_w, units="time")
    print("\n=== LIBROSA AUDIO ANALYZER ===")
    print(
        f"  tempo_est={tempo_val:.1f} BPM | beats={len(beats)} | onsets={len(onsets)} ({len(onsets)/dur:.2f}/s)\n"
        f"  centroid={centroid:.1f} Hz | rolloff={rolloff:.1f} Hz | flatness={flatness:.4f} | zcr={zcr:.4f}\n"
        f"  harmonic_ratio={harm_ratio:.3f} | percussive_ratio={perc_ratio:.3f}"
    )

    # Gate evaluation
    gates = {
        "duration_within_16ms": abs(dur_err_ms) <= 16.0,
        "format_48k_stereo_pcm16": (sr == 48000 and ch == 2 and codec == "pcm_s16le"),
        "lufs_in_target_range": (-14.5 <= lufs_i <= -13.5),
        "true_peak_le_minus_1_2": (tp_db <= -1.2),
        "lra_8_to_12": (8.0 <= lra <= 12.0),
        "zero_clipped_samples": (clipped == 0 and nans == 0),
        "mono_drop_lt_4db": (mono_drop_db < 4.0),
        "xdim_drop_ge_18db_below_climax": (drop_vs_climax >= 18.0),
    }
    print("\n=== VERIFICATION GATES ===")
    all_pass = True
    for k, ok in gates.items():
        print(f"  [{'PASS' if ok else 'FAIL'}] {k}")
        if not ok:
            all_pass = False

    summary = {
        "file": MASTER_WAV,
        "samples": n_samples,
        "sample_rate": sr,
        "channels": ch,
        "codec": codec,
        "duration_sec": dur,
        "duration_diff_ms": round(dur_err_ms, 3),
        "lufs_i": lufs_i,
        "lra_lu": lra,
        "true_peak_dbtp": tp_db,
        "clipped_samples": clipped,
        "nonfinite_samples": nans,
        "stereo_rms_dbfs": round(lin_to_db(stereo_rms), 2),
        "mono_drop_db": round(mono_drop_db, 2),
        "lr_correlation": round(corr, 3),
        "act_rms": act_rms,
        "dynamic_contrast": {
            "climax_minus_xdim_drop_db": round(drop_vs_climax, 2),
            "climax_minus_xdim_void_db": round(void_vs_climax, 2),
            "bosses_minus_xdim_drop_db": round(drop_vs_bosses, 2),
            "climax_minus_sever_notch_db": round(sever_notch_vs_climax, 2),
        },
        "librosa": {
            "tempo_bpm": round(tempo_val, 1),
            "onset_count": int(len(onsets)),
            "onsets_per_sec": round(len(onsets) / dur, 2),
            "spectral_centroid_hz": round(centroid, 1),
            "spectral_rolloff_hz": round(rolloff, 1),
            "spectral_flatness": round(flatness, 4),
            "zero_crossing_rate": round(zcr, 4),
            "harmonic_ratio": round(harm_ratio, 3),
            "percussive_ratio": round(perc_ratio, 3),
        },
        "telemetry_anchors": [
            {"label": a[0], "shot_id": a[1], "local_frame": a[2], "global_sec": round(a[3], 4), "pre_pk_dbfs": round(a[4], 2), "hit_pk_dbfs": round(a[5], 2)}
            for a in anchors
        ],
        "gates": gates,
        "all_pass": all_pass,
    }
    with open(OUT_SUMMARY_JSON, "w", encoding="utf-8") as f:
        json.dump(summary, f, indent=2)

    print(f"\nAUDIO_QA_RESULT={'PASS' if all_pass else 'FAIL'} summary={OUT_SUMMARY_JSON}")
    if not all_pass:
        sys.exit(1)


if __name__ == "__main__":
    main()
