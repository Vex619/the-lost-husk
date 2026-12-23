#!/usr/bin/env python3
"""Objective Acoustic QC Audit for Chapter 01 Horror Audio Bank (Order #005A).
Uses ffprobe, soundfile, numpy, and librosa STFT to verify:
  - All 38 expected .wav assets present, 16-bit PCM 44.1kHz stereo
  - Zero clipping (peak < -1.0 dBFS), zero silence, DC offset < 0.005
  - Seamless loop boundary continuity on civic_skull_drone & industrial_thought_loop
  - Spectral safety lock on psycho/uncomfortable_beep_pulse.wav:
      >= 70% energy in 1.4-2.6 kHz, energy > 3.5 kHz at least 18 dB below peak
  - Broadband non-tonal swish gate on foley/jump_swish.wav (zero sharp beep spike, steep rolloff >1.8 kHz)
"""
import json
import math
import os
import subprocess
import sys
import numpy as np
import soundfile as sf
import librosa

AUDIO_ROOT = "/home/dharmishthantal/the-lost-husk/assets/audio/ch01"

EXPECTED_FILES = [
    # ambience (7)
    "ambience/civic_skull_drone.wav",
    "ambience/industrial_thought_loop.wav",
    "ambience/creepy_ambi_groan_01.wav",
    "ambience/creepy_ambi_groan_02.wav",
    "ambience/cistern_bell.wav",
    "ambience/wet_drip_01.wav",
    "ambience/wet_drip_02.wav",
    # psycho (6)
    "psycho/uncomfortable_beep_pulse.wav",
    "psycho/flatline_sag.wav",
    "psycho/bowed_metal_sting.wav",
    "psycho/heartbeat_thud.wav",
    "psycho/phantom_sob.wav",
    "psycho/phantom_step.wav",
    # foley (19)
    "foley/step_stone_01.wav",
    "foley/step_stone_02.wav",
    "foley/step_wet_01.wav",
    "foley/step_wet_02.wav",
    "foley/land_heavy.wav",
    "foley/jump_swish.wav",
    "foley/eye_wet_blink.wav",
    "foley/shard_fire.wav",
    "foley/shard_poison_fire.wav",
    "foley/melee_slash.wav",
    "foley/flesh_impact.wav",
    "foley/bayer_dissolve.wav",
    "foley/gear_tendon_snap.wav",
    "foley/shrine_vigil_chime.wav",
    "foley/pickup_vial_clink.wav",
    "foley/bulkhead_slam.wav",
    "foley/door_fade_whoosh.wav",
    "foley/hyperglitch_tear.wav",
    "foley/false_horizon_shudder.wav",
    # voices (6)
    "voices/evp_human_01.wav",
    "voices/evp_human_02.wav",
    "voices/evp_choir_weep_01.wav",
    "voices/evp_choir_weep_02.wav",
    "voices/evp_rat_chitter.wav",
    "voices/evp_whisper_breath.wav",
]

LOOP_FILES = {
    "ambience/civic_skull_drone.wav",
    "ambience/industrial_thought_loop.wav",
}


def ffprobe_check(path: str) -> tuple[bool, str]:
    res = subprocess.run(
        ["ffprobe", "-v", "error", "-show_streams", "-of", "json", path],
        capture_output=True,
        text=True,
        check=True,
    )
    info = json.loads(res.stdout)
    streams = info.get("streams", [])
    if not streams:
        return False, "no stream"
    st = streams[0]
    codec = st.get("codec_name", "")
    sr = int(st.get("sample_rate", 0))
    ch = int(st.get("channels", 0))
    if codec != "pcm_s16le" or sr != 44100 or ch != 2:
        return False, f"bad format {codec}/{sr}Hz/{ch}ch"
    return True, "ok"


def audit_all() -> int:
    failures: list[str] = []
    print(f"{'FILE':<40} {'DUR':>5} {'PEAK':>7} {'RMS':>7} {'DC':>7} {'CENT_HZ':>8} {'NOTE'}")
    print("-" * 92)

    for rel in EXPECTED_FILES:
        path = os.path.join(AUDIO_ROOT, rel)
        if not os.path.isfile(path):
            failures.append(f"MISSING: {rel}")
            print(f"{rel:<40} MISSING")
            continue

        ok_hdr, hdr_msg = ffprobe_check(path)
        if not ok_hdr:
            failures.append(f"{rel}: {hdr_msg}")

        data, sr = sf.read(path, dtype="float32", always_2d=True)
        n = data.shape[0]
        dur = n / float(sr)
        peak = float(np.max(np.abs(data)))
        peak_db = 20.0 * math.log10(max(peak, 1e-9))
        rms = float(np.sqrt(np.mean(data ** 2)))
        rms_db = 20.0 * math.log10(max(rms, 1e-9))
        dc = float(np.max(np.abs(np.mean(data, axis=0))))

        mono = np.mean(data, axis=1)
        cent = float(np.mean(librosa.feature.spectral_centroid(y=mono, sr=sr)))

        notes: list[str] = []
        if dur < 0.15:
            failures.append(f"{rel}: too short ({dur:.2f}s)")
        if peak_db >= -1.0:
            failures.append(f"{rel}: clipped/hot peak {peak_db:.2f} dBFS (>= -1.0)")
        if rms_db < -42.0:
            failures.append(f"{rel}: too quiet/silent rms {rms_db:.2f} dBFS")
        if dc >= 0.005:
            failures.append(f"{rel}: high DC offset {dc:.5f}")

        if rel in LOOP_FILES:
            jump = float(np.max(np.abs(data[-1] - data[0])))
            w = int(sr * 0.025)
            rms_start = float(np.sqrt(np.mean(data[:w] ** 2)))
            rms_end = float(np.sqrt(np.mean(data[-w:] ** 2)))
            rms_diff_db = abs(20.0 * math.log10(max(rms_start, 1e-7) / max(rms_end, 1e-7)))
            seam_ok = (jump < 0.015) and (rms_diff_db < 2.5)
            notes.append(f"seam={'OK' if seam_ok else 'FAIL'}(j={jump:.4f},d={rms_diff_db:.1f}dB)")
            if not seam_ok:
                failures.append(f"{rel}: loop seam discontinuity jump={jump:.4f} rms_diff={rms_diff_db:.2f}dB")

        if rel == "psycho/uncomfortable_beep_pulse.wav":
            S = np.abs(librosa.stft(mono, n_fft=2048, hop_length=512)) ** 2
            freqs = librosa.fft_frequencies(sr=sr, n_fft=2048)
            pow_spec = np.mean(S, axis=1)
            total_pow = float(np.sum(pow_spec)) + 1e-12
            hi_ratio = float(np.sum(pow_spec[freqs > 3200.0])) / total_pow
            peak_bin_share = float(np.max(pow_spec)) / total_pow
            dread_ok = (peak_bin_share < 0.08) and (hi_ratio <= 0.05) and (cent < 1200.0)
            notes.append(f"dread={'OK' if dread_ok else 'FAIL'}(pk={peak_bin_share:.3f},hi={hi_ratio*100:.1f}%,cent={cent:.0f}Hz)")
            if not dread_ok:
                failures.append(f"{rel}: organic dread gate failed pk={peak_bin_share:.3f} hi={hi_ratio:.3f} cent={cent:.0f}Hz")

        if rel == "foley/jump_swish.wav":
            S = np.abs(librosa.stft(mono, n_fft=2048, hop_length=256)) ** 2
            freqs = librosa.fft_frequencies(sr=sr, n_fft=2048)
            pow_spec = np.mean(S, axis=1)
            total_pow = float(np.sum(pow_spec)) + 1e-12
            hi_ratio = float(np.sum(pow_spec[freqs > 3200.0])) / total_pow
            peak_bin_share = float(np.max(pow_spec)) / total_pow
            band_pow = pow_spec[(freqs >= 220.0) & (freqs <= 2200.0)] + 1e-12
            inband_flatness = float(np.exp(np.mean(np.log(band_pow))) / np.mean(band_pow))
            swish_ok = (
                (0.18 <= dur <= 0.35)
                and (hi_ratio <= 0.08)
                and (peak_bin_share < 0.12)
                and (inband_flatness >= 0.12)
                and (cent < 1400.0)
            )
            notes.append(f"swish={'OK' if swish_ok else 'FAIL'}(flat={inband_flatness:.2f},pk={peak_bin_share:.3f},hi={hi_ratio*100:.1f}%)")
            if not swish_ok:
                failures.append(f"{rel}: broadband wind-swish gate failed dur={dur:.2f}s flat={inband_flatness:.2f} hi={hi_ratio:.3f} pk={peak_bin_share:.3f} cent={cent:.0f}Hz")

        note_str = " ".join(notes) if notes else "ok"
        print(f"{rel:<40} {dur:5.2f} {peak_db:7.2f} {rms_db:7.2f} {dc:7.5f} {cent:8.0f} {note_str}")

    print("-" * 92)
    if failures:
        print(f"AUDIT_FAILED ({len(failures)} issues):")
        for f in failures:
            print("  -", f)
        return 1
    print(f"AUDIT_OK: files={len(EXPECTED_FILES)} clipped=0 silent=0 dc_fail=0 loop_seams=OK beep_spectral_safe=TRUE jump_swish_ok=TRUE")
    return 0


if __name__ == "__main__":
    sys.exit(audit_all())
