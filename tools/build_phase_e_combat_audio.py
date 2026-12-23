#!/usr/bin/env python3
"""Reproducible Phase E combat parry/telegraph audio generator (offline earshot + DSP).

Generates 3 stereo 44.1 kHz 16-bit PCM WAV files:
  - assets/audio/ch01/foley/parry_glint_cue.wav        (~0.24 s)
  - assets/audio/ch01/foley/unparryable_warn_cue.wav   (~0.32 s)
  - assets/audio/ch01/foley/parry_clang_impact.wav     (~0.42 s)

Strict offline execution (HF_HUB_OFFLINE=1 TRANSFORMERS_OFFLINE=1).
Zero harsh electronic sine-beeps; true peak verified <= -1.5 dBTP.
"""
from __future__ import annotations

import os
import subprocess
import sys
import tempfile
from pathlib import Path

import numpy as np
import soundfile as sf
from scipy import signal

ROOT = Path(__file__).resolve().parent.parent
FOLEY_DIR = ROOT / "assets" / "audio" / "ch01" / "foley"
EARSHOT = Path("/home/dharmishthantal/.local/bin/earshot")
TARGET_SR = 44100
PEAK_CEIL_DB = -2.0
TRUE_PEAK_LIMIT_DB = -1.5


def _env() -> dict[str, str]:
    env = os.environ.copy()
    env["HF_HUB_OFFLINE"] = "1"
    env["TRANSFORMERS_OFFLINE"] = "1"
    return env


def _run_earshot(args: list[str], out_wav: Path) -> np.ndarray:
    cmd = [str(EARSHOT), *args, "-o", str(out_wav)]
    res = subprocess.run(cmd, env=_env(), capture_output=True, text=True)
    if res.returncode != 0:
        raise RuntimeError(f"earshot failed ({res.returncode}): {' '.join(cmd)}\n{res.stderr}\n{res.stdout}")
    data, sr = sf.read(str(out_wav), dtype="float64", always_2d=True)
    if data.shape[1] == 1:
        data = np.repeat(data, 2, axis=1)
    elif data.shape[1] > 2:
        data = data[:, :2]
    if sr != TARGET_SR:
        g = int(np.gcd(sr, TARGET_SR))
        data = signal.resample_poly(data, TARGET_SR // g, sr // g, axis=0)
    return data


def _make_sound(tmp: Path, tag: str, sound_id: str, seed: int, dur: float | None = None, events: int | None = 1) -> np.ndarray:
    out_wav = tmp / f"{tag}.wav"
    args = ["make", "--sound", sound_id, "--seed", str(seed)]
    if events is not None:
        args += ["--events", str(events)]
    if dur is not None:
        args += ["--dur", f"{dur:.3f}"]
    return _run_earshot(args, out_wav)


def _sfx_render(tmp: Path, tag: str, sound_id: str, seed: int, dur: float | None = None) -> np.ndarray:
    out_wav = tmp / f"{tag}.wav"
    args = ["sfx", "render", sound_id, "--seed", str(seed), "--sr", str(TARGET_SR)]
    if dur is not None:
        args += ["--dur", f"{dur:.3f}"]
    return _run_earshot(args, out_wav)


def _dc_remove(x: np.ndarray) -> np.ndarray:
    return x - np.mean(x, axis=0, keepdims=True)


def _butter(x: np.ndarray, kind: str, freq: float | tuple[float, float], order: int = 3) -> np.ndarray:
    nyq = TARGET_SR * 0.5
    if isinstance(freq, tuple):
        wn = [max(20.0, freq[0]) / nyq, min(nyq * 0.96, freq[1]) / nyq]
    else:
        wn = max(20.0, min(nyq * 0.96, freq)) / nyq
    sos = signal.butter(order, wn, btype=kind, output="sos")
    if x.shape[0] < 32:
        return x
    return signal.sosfiltfilt(sos, x, axis=0)


def _pitch_shift(x: np.ndarray, rate: float) -> np.ndarray:
    n_out = max(64, int(round(x.shape[0] / rate)))
    return signal.resample(x, n_out, axis=0)


def _pitch_glide(x: np.ndarray, rate_start: float, rate_end: float) -> np.ndarray:
    n_in = x.shape[0]
    if n_in < 16:
        return x
    avg_rate = 0.5 * (rate_start + rate_end)
    n_out = max(64, int(round(n_in / max(avg_rate, 0.2))))
    u = np.linspace(0.0, 1.0, n_out)
    rates = rate_start + (rate_end - rate_start) * (u ** 0.85)
    pos = np.cumsum(rates)
    pos = (pos - pos[0]) / max(pos[-1] - pos[0], 1e-9) * (n_in - 1)
    idx_in = np.arange(n_in, dtype=np.float64)
    out = np.empty((n_out, x.shape[1]), dtype=np.float64)
    for ch in range(x.shape[1]):
        out[:, ch] = np.interp(pos, idx_in, x[:, ch])
    return out


def _fit_len(arr: np.ndarray, target_n: int) -> np.ndarray:
    if arr.shape[0] >= target_n:
        return arr[:target_n].copy()
    return np.vstack([arr, np.zeros((target_n - arr.shape[0], arr.shape[1]), dtype=np.float64)])


def _rms(x: np.ndarray) -> float:
    return float(np.sqrt(np.mean(x * x) + 1e-18))


def _active_rms(x: np.ndarray, thresh_db: float = -35.0) -> float:
    mono = np.sqrt(np.mean(x * x, axis=1) + 1e-18)
    peak = float(np.max(mono))
    if peak < 1e-8:
        return 0.0
    mask = mono >= peak * (10.0 ** (thresh_db / 20.0))
    if not np.any(mask):
        return _rms(x)
    return float(np.sqrt(np.mean(x[mask] ** 2) + 1e-18))


def _find_onset(x: np.ndarray, rel_thresh: float = 0.08, pre_ms: float = 2.0) -> int:
    mono = np.max(np.abs(x), axis=1)
    peak = float(np.max(mono))
    if peak <= 1e-8:
        return 0
    idx = int(np.argmax(mono >= peak * rel_thresh))
    pre = int(TARGET_SR * pre_ms / 1000.0)
    return max(0, idx - pre)


def _trim_hit(x: np.ndarray, dur_s: float, pre_ms: float = 2.0, fade_in_ms: float = 1.5, fade_out_ms: float = 35.0) -> np.ndarray:
    n = int(round(dur_s * TARGET_SR))
    start = _find_onset(x, rel_thresh=0.10, pre_ms=pre_ms)
    if x.shape[0] - start < n:
        y = _fit_len(x[start:], n)
    else:
        y = x[start : start + n].copy()
    return _apply_fades(y, fade_in_ms=fade_in_ms, fade_out_ms=fade_out_ms)


def _apply_fades(x: np.ndarray, fade_in_ms: float = 2.0, fade_out_ms: float = 35.0) -> np.ndarray:
    y = x.copy()
    n = y.shape[0]
    fi = min(int(TARGET_SR * fade_in_ms / 1000.0), n // 3)
    fo = min(int(TARGET_SR * fade_out_ms / 1000.0), n // 2)
    if fi > 1:
        y[:fi] *= (0.5 - 0.5 * np.cos(np.linspace(0.0, np.pi, fi)))[:, None]
    if fo > 1:
        y[n - fo :] *= (0.5 + 0.5 * np.cos(np.linspace(0.0, np.pi, fo)))[:, None]
    return y


def _shape_decay(x: np.ndarray, start_frac: float = 0.35, curve: float = 1.8) -> np.ndarray:
    y = x.copy()
    n = y.shape[0]
    s = int(n * start_frac)
    if s < n - 1:
        t = np.linspace(0.0, 1.0, n - s)
        y[s:] *= (np.cos(t * np.pi * 0.5) ** curve)[:, None]
    return y


def _mix_aligned(layers: list[tuple[np.ndarray, float, int]], total_s: float) -> np.ndarray:
    n = int(round(total_s * TARGET_SR))
    out = np.zeros((n, 2), dtype=np.float64)
    for arr, gain, offset_samples in layers:
        start = max(0, offset_samples)
        src_start = max(0, -offset_samples)
        count = min(n - start, arr.shape[0] - src_start)
        if count > 0:
            out[start : start + count] += arr[src_start : src_start + count] * gain
    return out


def _stereo_center(x: np.ndarray, width: float = 0.40) -> np.ndarray:
    mid = np.mean(x, axis=1, keepdims=True)
    side = (x[:, :1] - x[:, 1:2]) * 0.5 * width
    return np.hstack([mid + side, mid - side])


def _true_peak_db(x: np.ndarray) -> float:
    up = signal.resample_poly(x, 4, 1, axis=0)
    pk = float(np.max(np.abs(up)))
    return 20.0 * np.log10(max(pk, 1e-12))


def _soft_limit(x: np.ndarray, ceil_db: float = PEAK_CEIL_DB) -> np.ndarray:
    ceil_lin = 10.0 ** (ceil_db / 20.0)
    pk = float(np.max(np.abs(x)))
    if pk > ceil_lin:
        x = x * (ceil_lin / pk)
    tp = _true_peak_db(x)
    if tp > TRUE_PEAK_LIMIT_DB:
        x = x * (10.0 ** ((TRUE_PEAK_LIMIT_DB - tp - 0.15) / 20.0))
    return x


def _norm_peak(x: np.ndarray, target_db: float = PEAK_CEIL_DB) -> np.ndarray:
    y = _dc_remove(x)
    pk = float(np.max(np.abs(y)))
    if pk > 1e-8:
        y = y * ((10.0 ** (target_db / 20.0)) / pk)
    return _soft_limit(y, target_db)


def _norm_rms_capped(x: np.ndarray, target_rms_db: float, ceil_db: float = PEAK_CEIL_DB) -> np.ndarray:
    y = _dc_remove(x)
    cur = _active_rms(y)
    if cur > 1e-8:
        y = y * ((10.0 ** (target_rms_db / 20.0)) / cur)
    ceil_lin = 10.0 ** (ceil_db / 20.0)
    pk = float(np.max(np.abs(y)))
    if pk > ceil_lin:
        knee = ceil_lin * 0.72
        mag = np.abs(y)
        over = mag > knee
        if np.any(over):
            y[over] = np.sign(y[over]) * (knee + (ceil_lin - knee) * np.tanh((mag[over] - knee) / (ceil_lin - knee)))
    return _soft_limit(y, ceil_db)


def _modal_steel_bank(
    n: int,
    modes_hz: list[float],
    decays_s: list[float],
    amps: list[float],
    seed: int,
    stereo_detune_hz: float = 11.0,
    drift_hz: float = 18.0,
) -> np.ndarray:
    """Inharmonic damped metallic modes with micro-pitch drift and noise-excited spread."""
    rng = np.random.default_rng(seed)
    t = np.arange(n, dtype=np.float64) / float(TARGET_SR)
    out = np.zeros((n, 2), dtype=np.float64)
    for idx, (f0, tau, amp) in enumerate(zip(modes_hz, decays_s, amps)):
        # Subtle downward tension relaxation + micro FM shimmer to avoid static electronic sine tone
        fm = rng.uniform(0.0, 2.0 * np.pi)
        wobble = np.sin(2.0 * np.pi * (9.0 + idx * 3.7) * t + fm) * (f0 * 0.004)
        glide = -drift_hz * (1.0 - np.exp(-t / max(tau * 0.5, 0.03)))
        phase_l = 2.0 * np.pi * np.cumsum((f0 - stereo_detune_hz * 0.5 + glide + wobble) / TARGET_SR)
        phase_r = 2.0 * np.pi * np.cumsum((f0 + stereo_detune_hz * 0.5 + glide - wobble) / TARGET_SR)
        ph0 = rng.uniform(0.0, 2.0 * np.pi)
        env = np.clip(t / 0.0016, 0.0, 1.0) * np.exp(-t / tau)
        out[:, 0] += amp * env * np.sin(phase_l + ph0)
        out[:, 1] += amp * env * np.sin(phase_r + ph0 + rng.uniform(-0.35, 0.35))
    return out


def _filtered_spark_burst(n: int, band: tuple[float, float], tau_s: float, seed: int, delay_s: float = 0.0) -> np.ndarray:
    rng = np.random.default_rng(seed)
    t = np.arange(n, dtype=np.float64) / float(TARGET_SR)
    noise = rng.standard_normal((n, 2))
    # Amplitude-modulated grit gives realistic jagged blade/spark texture
    grit = 0.55 + 0.45 * np.abs(rng.standard_normal((n, 1)))
    td = np.maximum(0.0, t - delay_s)
    env = np.where(t >= delay_s, np.clip(td / 0.0012, 0.0, 1.0) * np.exp(-td / tau_s), 0.0)
    shaped = _butter(noise * grit, "bandpass", band, order=3) * env[:, None]
    return shaped


def _write_wav(path: Path, x: np.ndarray) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    y = np.clip(x, -0.9999, 0.9999)
    sf.write(str(path), y, TARGET_SR, subtype="PCM_16")


def build_parry_glint_cue(tmp: Path) -> Path:
    """Razor-crisp high-Q cold surgical steel shimmer / hollow metallic warning (~0.24 s)."""
    dur_s = 0.24
    n = int(round(dur_s * TARGET_SR))

    draw = _make_sound(tmp, "pg_draw", "sword/draw", seed=7101, events=1)
    tick = _make_sound(tmp, "pg_tick", "tick/metal", seed=7102, events=1)
    anvil = _make_sound(tmp, "pg_anvil", "anvil/strike", seed=7103, events=1)
    glass = _make_sound(tmp, "pg_glass", "glass/tap", seed=7104, events=1)

    draw_s = _trim_hit(_butter(_pitch_shift(_dc_remove(draw), 1.62), "bandpass", (1950.0, 8600.0), order=3), 0.22, pre_ms=1.5, fade_in_ms=1.0, fade_out_ms=48.0)
    tick_s = _trim_hit(_butter(_pitch_shift(_dc_remove(tick), 1.24), "bandpass", (2100.0, 9200.0), order=3), 0.14, pre_ms=1.0, fade_in_ms=0.8, fade_out_ms=34.0)
    anvil_s = _trim_hit(_butter(_pitch_shift(_dc_remove(anvil), 1.48), "bandpass", (2350.0, 9400.0), order=3), 0.23, pre_ms=1.0, fade_in_ms=1.0, fade_out_ms=56.0)
    glass_s = _trim_hit(_butter(_pitch_shift(_dc_remove(glass), 1.18), "bandpass", (3000.0, 9600.0), order=2), 0.16, pre_ms=1.0, fade_in_ms=0.8, fade_out_ms=42.0)

    # Rich inharmonic cold surgical-steel modes spread wide so no single FFT bin dominates
    modes = _modal_steel_bank(
        n,
        modes_hz=[1920.0, 2480.0, 3070.0, 3690.0, 4410.0, 5260.0, 6190.0, 7280.0],
        decays_s=[0.095, 0.088, 0.080, 0.072, 0.064, 0.052, 0.044, 0.036],
        amps=[0.36, 0.38, 0.34, 0.30, 0.24, 0.20, 0.14, 0.10],
        seed=7111,
        stereo_detune_hz=30.0,
        drift_hz=38.0,
    )
    modes = _butter(modes, "bandpass", (1650.0, 7800.0), order=2)
    air = _filtered_spark_burst(n, (2400.0, 7600.0), tau_s=0.016, seed=7112)
    shimmer = _filtered_spark_burst(n, (3200.0, 8200.0), tau_s=0.048, seed=7113, delay_s=0.005)

    t = np.arange(n, dtype=np.float64) / float(TARGET_SR)
    # Sharp blade-glint transient crest into crisp audible hollow steel decay (mix-matched RMS)
    glint_env = np.clip(t / 0.0014, 0.0, 1.0) * (0.42 * np.exp(-t / 0.045) + 0.58 * np.exp(-t / 0.130))

    raw = _mix_aligned([
        (draw_s / max(_rms(draw_s), 1e-6), 0.78, 0),
        (tick_s / max(_rms(tick_s), 1e-6), 0.74, 0),
        (anvil_s / max(_rms(anvil_s), 1e-6), 0.88, int(0.002 * TARGET_SR)),
        (glass_s / max(_rms(glass_s), 1e-6), 0.44, int(0.001 * TARGET_SR)),
        (modes / max(_rms(modes), 1e-6), 0.82, 0),
        (air / max(_rms(air), 1e-6), 0.44, 0),
        (shimmer / max(_rms(shimmer), 1e-6), 0.28, 0),
    ], dur_s)

    out = np.tanh(raw * glint_env[:, None] * 1.18)
    out = _butter(_dc_remove(out), "bandpass", (1450.0, 8400.0), order=3)
    out = _shape_decay(out, 0.52, 1.75)
    out = _apply_fades(_stereo_center(out, 0.50), fade_in_ms=1.0, fade_out_ms=42.0)
    out = _norm_rms_capped(out, -16.8, -2.5)
    dst = FOLEY_DIR / "parry_glint_cue.wav"
    _write_wav(dst, out)
    return dst


def build_unparryable_warn_cue(tmp: Path) -> Path:
    """Ominous low bowed-iron / cracking tendon sub-roar (~0.32 s, 120-450 Hz weight)."""
    dur_s = 0.32
    n = int(round(dur_s * TARGET_SR))

    gong_sw = _make_sound(tmp, "uw_gong", "swell/gong", seed=7201, dur=0.8, events=1)
    roar = _make_sound(tmp, "uw_roar", "lion/roar", seed=7202, dur=0.9, events=1)
    creak = _make_sound(tmp, "uw_creak", "door/creak", seed=7203, dur=0.8, events=1)
    tear = _make_sound(tmp, "uw_tear", "cloth/tear", seed=7204, events=1)
    crack = _make_sound(tmp, "uw_crack", "ice/crack", seed=7205, events=1)
    sub = _sfx_render(tmp, "uw_sub", "cut_hit/sub", seed=7206, dur=0.30)

    gong_s = _fit_len(_pitch_glide(_butter(_dc_remove(gong_sw), "bandpass", (75.0, 620.0), order=3), 0.72, 0.44), n)
    roar_s = _fit_len(_pitch_glide(_butter(_dc_remove(roar), "bandpass", (85.0, 560.0), order=3), 0.68, 0.44), n)
    creak_s = _trim_hit(_butter(_pitch_shift(_dc_remove(creak), 0.62), "bandpass", (120.0, 740.0), order=3), 0.28, pre_ms=2.0, fade_in_ms=4.0, fade_out_ms=65.0)
    tear_s = _trim_hit(_butter(_pitch_shift(_dc_remove(tear), 0.72), "bandpass", (180.0, 980.0), order=3), 0.24, pre_ms=2.0, fade_in_ms=3.0, fade_out_ms=58.0)
    crack_s = _trim_hit(_butter(_pitch_shift(_dc_remove(crack), 0.58), "bandpass", (160.0, 1080.0), order=3), 0.20, pre_ms=1.5, fade_in_ms=1.5, fade_out_ms=50.0)
    sub_s = _fit_len(_butter(_dc_remove(sub), "lowpass", 310.0, order=3), n)

    # Low bowed-iron groan body: thick detuned inharmonic cluster sweeping down (prevents single-bin spike)
    iron = _modal_steel_bank(
        n,
        modes_hz=[142.0, 194.0, 253.0, 318.0, 389.0, 468.0],
        decays_s=[0.24, 0.22, 0.20, 0.17, 0.15, 0.13],
        amps=[0.30, 0.34, 0.32, 0.28, 0.24, 0.20],
        seed=7211,
        stereo_detune_hz=12.0,
        drift_hz=58.0,
    )
    grit = _filtered_spark_burst(n, (160.0, 880.0), tau_s=0.11, seed=7212)
    sub_s = _fit_len(_butter(_dc_remove(sub), "bandpass", (85.0, 340.0), order=3), n)

    t = np.arange(n, dtype=np.float64) / float(TARGET_SR)
    env = np.clip(t / 0.012, 0.0, 1.0) * np.exp(-np.maximum(0.0, t - 0.10) / 0.14)

    raw = _mix_aligned([
        (gong_s / max(_rms(gong_s), 1e-6), 0.72, 0),
        (roar_s / max(_rms(roar_s), 1e-6), 0.86, 0),
        (sub_s / max(_rms(sub_s), 1e-6), 0.42, 0),
        (creak_s / max(_rms(creak_s), 1e-6), 0.62, int(0.008 * TARGET_SR)),
        (tear_s / max(_rms(tear_s), 1e-6), 0.76, int(0.008 * TARGET_SR)),
        (crack_s / max(_rms(crack_s), 1e-6), 0.68, int(0.004 * TARGET_SR)),
        (iron / max(_rms(iron), 1e-6), 0.30, 0),
        (grit / max(_rms(grit), 1e-6), 0.72, 0),
    ], dur_s)

    out = np.tanh(raw * env[:, None] * 1.28)
    out = _butter(_dc_remove(out), "bandpass", (80.0, 1380.0), order=4)
    out = _shape_decay(out, 0.50, 1.75)
    out = _apply_fades(_stereo_center(out, 0.38), fade_in_ms=4.0, fade_out_ms=62.0)
    out = _norm_rms_capped(out, -14.2, -2.2)
    dst = FOLEY_DIR / "unparryable_warn_cue.wav"
    _write_wav(dst, out)
    return dst


def build_parry_clang_impact(tmp: Path) -> Path:
    """Souls/Sekiro-grade metallic-on-bone parry clang + body thud + ring tail + spark (~0.42 s)."""
    dur_s = 0.42
    n = int(round(dur_s * TARGET_SR))

    anvil = _make_sound(tmp, "pc_anvil", "anvil/strike", seed=7301, events=1)
    brake = _make_sound(tmp, "pc_brake", "brake_drum/hit", seed=7302, events=1)
    metal_drop = _make_sound(tmp, "pc_drop", "metal/drop", seed=7303, events=1)
    crack = _make_sound(tmp, "pc_crack", "ice/crack", seed=7304, events=1)
    punch = _sfx_render(tmp, "pc_punch", "cut_hit/punch", seed=7305, dur=0.28)
    wood_bone = _make_sound(tmp, "pc_bone", "knock/hollow", seed=7306, events=1)

    anvil_s = _trim_hit(_butter(_pitch_shift(_dc_remove(anvil), 1.06), "bandpass", (480.0, 8800.0), order=3), 0.41, pre_ms=1.0, fade_in_ms=0.8, fade_out_ms=92.0)
    brake_s = _trim_hit(_butter(_pitch_shift(_dc_remove(brake), 0.94), "bandpass", (240.0, 4900.0), order=3), 0.40, pre_ms=1.0, fade_in_ms=1.0, fade_out_ms=90.0)
    drop_s = _trim_hit(_butter(_pitch_shift(_dc_remove(metal_drop), 1.18), "bandpass", (1300.0, 8800.0), order=2), 0.32, pre_ms=1.0, fade_in_ms=1.5, fade_out_ms=78.0)
    crack_s = _trim_hit(_butter(_pitch_shift(_dc_remove(crack), 1.12), "bandpass", (1600.0, 9600.0), order=2), 0.14, pre_ms=1.0, fade_in_ms=0.6, fade_out_ms=34.0)
    punch_s = _fit_len(_butter(_dc_remove(punch), "lowpass", 360.0, order=3), n)
    bone_s = _trim_hit(_butter(_pitch_shift(_dc_remove(wood_bone), 0.86), "bandpass", (160.0, 1450.0), order=3), 0.16, pre_ms=1.0, fade_in_ms=0.8, fade_out_ms=36.0)

    # Rich Sekiro-style ringing steel tail (detuned clusters prevent single-bin beep spike)
    punch_s = _fit_len(_butter(_dc_remove(punch), "bandpass", (62.0, 440.0), order=3), n)
    ring = _modal_steel_bank(
        n,
        modes_hz=[840.0, 1110.0, 1465.0, 1850.0, 2290.0, 2810.0, 3440.0, 4190.0, 5180.0],
        decays_s=[0.20, 0.19, 0.18, 0.17, 0.16, 0.14, 0.12, 0.095, 0.075],
        amps=[0.24, 0.28, 0.30, 0.32, 0.28, 0.26, 0.22, 0.18, 0.14],
        seed=7311,
        stereo_detune_hz=28.0,
        drift_hz=34.0,
    )
    spark = _filtered_spark_burst(n, (2800.0, 9600.0), tau_s=0.020, seed=7312)
    tail_air = _filtered_spark_burst(n, (1900.0, 7800.0), tau_s=0.082, seed=7313, delay_s=0.004)

    raw = _mix_aligned([
        (punch_s / max(_rms(punch_s), 1e-6), 0.64, 0),
        (bone_s / max(_rms(bone_s), 1e-6), 0.62, 0),
        (anvil_s / max(_rms(anvil_s), 1e-6), 0.86, 0),
        (brake_s / max(_rms(brake_s), 1e-6), 0.72, 0),
        (drop_s / max(_rms(drop_s), 1e-6), 0.56, int(0.015 * TARGET_SR)),
        (crack_s / max(_rms(crack_s), 1e-6), 0.70, 0),
        (ring / max(_rms(ring), 1e-6), 0.42, int(0.002 * TARGET_SR)),
        (spark / max(_rms(spark), 1e-6), 0.72, 0),
        (tail_air / max(_rms(tail_air), 1e-6), 0.42, 0),
    ], dur_s)

    out = np.tanh(raw * 1.18)
    out = _butter(_dc_remove(out), "bandpass", (55.0, 9800.0), order=2)
    out = _shape_decay(out, 0.42, 1.8)
    out = _apply_fades(_stereo_center(out, 0.48), fade_in_ms=1.0, fade_out_ms=85.0)
    out = _norm_rms_capped(out, -13.8, -2.2)
    dst = FOLEY_DIR / "parry_clang_impact.wav"
    _write_wav(dst, out)
    return dst


def _spectral_metrics(mono: np.ndarray, sr: int) -> tuple[float, float, float, float, float]:
    n_fft = 2048
    hop = 256
    freqs, _, Z = signal.stft(mono, fs=sr, nperseg=n_fft, noverlap=n_fft - hop)
    pow_spec = np.mean(np.abs(Z) ** 2, axis=1)
    total = float(np.sum(pow_spec)) + 1e-18
    centroid_hz = float(np.sum(freqs * pow_spec) / total)
    pk_idx = int(np.argmax(pow_spec))
    peak_bin_share = float(pow_spec[pk_idx] / total)
    peak_hz = float(freqs[pk_idx])
    hi_share = float(np.sum(pow_spec[freqs > 2500.0]) / total)
    low_mid_share = float(np.sum(pow_spec[(freqs >= 60.0) & (freqs <= 400.0)]) / total)
    return centroid_hz, peak_bin_share, hi_share, low_mid_share, peak_hz


def verify_wavs(paths: list[Path]) -> None:
    failures: list[str] = []
    print(f"{'FILE':<30} {'DUR':>5} {'PK_dBFS':>8} {'TP_dBTP':>8} {'RMS_dB':>7} {'DC':>8} {'CENT_HZ':>8} {'PK_BIN':>7} {'PK_HZ':>6} {'CHECK'}")
    print("-" * 109)
    metrics_by_name: dict[str, tuple[float, float, float, float, float]] = {}

    for p in paths:
        data, sr = sf.read(str(p), dtype="float64", always_2d=True)
        info = sf.info(str(p))
        dur = data.shape[0] / float(sr)
        pk_db = 20.0 * np.log10(max(float(np.max(np.abs(data))), 1e-12))
        tp_db = _true_peak_db(data)
        rms_db = 20.0 * np.log10(max(_rms(data), 1e-12))
        dc = float(np.max(np.abs(np.mean(data, axis=0))))
        mono = np.mean(data, axis=1)
        cent_hz, pk_bin, hi_share, lo_share, pk_hz = _spectral_metrics(mono, sr)
        metrics_by_name[p.name] = (cent_hz, pk_bin, hi_share, lo_share, pk_hz)

        ok = True
        if sr != TARGET_SR or data.shape[1] != 2 or info.subtype != "PCM_16":
            failures.append(f"{p.name}: bad format {sr}Hz/{data.shape[1]}ch/{info.subtype}")
            ok = False
        if pk_db >= TRUE_PEAK_LIMIT_DB or tp_db > TRUE_PEAK_LIMIT_DB:
            failures.append(f"{p.name}: peak {pk_db:.2f} dBFS / TP {tp_db:.2f} dBTP exceeds {TRUE_PEAK_LIMIT_DB:.2f}")
            ok = False
        if rms_db < -38.0:
            failures.append(f"{p.name}: too quiet/silent rms {rms_db:.2f} dBFS")
            ok = False
        if dc >= 0.005:
            failures.append(f"{p.name}: high DC offset {dc:.5f}")
            ok = False
        if pk_bin >= 0.12:
            failures.append(f"{p.name}: tonal sine-beep risk pk_bin={pk_bin:.3f} (>= 0.12)")
            ok = False

        if p.name == "parry_glint_cue.wav":
            if not (0.20 <= dur <= 0.28):
                failures.append(f"{p.name}: dur {dur:.2f}s outside 0.20..0.28")
                ok = False
            if cent_hz < 2200.0:
                failures.append(f"{p.name}: centroid {cent_hz:.0f} Hz too dull for steel glint")
                ok = False
        elif p.name == "unparryable_warn_cue.wav":
            if not (0.28 <= dur <= 0.36):
                failures.append(f"{p.name}: dur {dur:.2f}s outside 0.28..0.36")
                ok = False
            if cent_hz > 650.0 or hi_share > 0.04:
                failures.append(f"{p.name}: too bright/shrill cent={cent_hz:.0f}Hz hi={hi_share*100:.1f}%")
                ok = False
            if lo_share < 0.35:
                failures.append(f"{p.name}: lacks low bowed-iron weight lo_share={lo_share*100:.1f}%")
                ok = False
        elif p.name == "parry_clang_impact.wav":
            if not (0.38 <= dur <= 0.46):
                failures.append(f"{p.name}: dur {dur:.2f}s outside 0.38..0.46")
                ok = False
            if not (1000.0 <= cent_hz <= 4200.0):
                failures.append(f"{p.name}: centroid {cent_hz:.0f} Hz outside clang band 1000..4200")
                ok = False
            if lo_share < 0.08:
                failures.append(f"{p.name}: lacks low-mid thud lo_share={lo_share*100:.1f}%")
                ok = False

        res = subprocess.run(
            [str(EARSHOT), "measure", "--light", str(p)],
            env=_env(),
            capture_output=True,
            text=True,
        )
        es = "es_ok" if res.returncode == 0 else f"es_rc={res.returncode}"
        print(f"{p.name:<30} {dur:5.2f} {pk_db:8.2f} {tp_db:8.2f} {rms_db:7.2f} {dc:8.5f} {cent_hz:8.0f} {pk_bin:7.3f} {pk_hz:6.0f} {'OK' if ok else 'FAIL'} ({es})")

    print("-" * 109)
    for name, (_, _, hi_s, lo_s, _) in metrics_by_name.items():
        print(f"  band {name:<28} low(60-400Hz)={lo_s*100:5.1f}%  high(>2.5kHz)={hi_s*100:5.1f}%")
    if failures:
        for f in failures:
            print("FAIL:", f, file=sys.stderr)
        sys.exit(1)
    print(f"PHASE_E_AUDIO_OK: {len(paths)} WAVs calibrated (peak/TP <= {TRUE_PEAK_LIMIT_DB:.1f} dBTP, zero sine-beeps)")


def main() -> None:
    if not EARSHOT.exists():
        print(f"ERROR: earshot binary not found at {EARSHOT}", file=sys.stderr)
        sys.exit(1)
    FOLEY_DIR.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(prefix="phase_e_combat_audio_") as td:
        tmp = Path(td)
        paths = [
            build_parry_glint_cue(tmp),
            build_unparryable_warn_cue(tmp),
            build_parry_clang_impact(tmp),
        ]
    verify_wavs(paths)


if __name__ == "__main__":
    main()
