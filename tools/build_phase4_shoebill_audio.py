#!/usr/bin/env python3
"""Reproducible Phase 4 Hollow Shoebill & Ice Rime audio generator (offline earshot + DSP).

Generates 5 stereo 44.1 kHz 16-bit PCM WAV files:
  - assets/audio/ch01/foley/shoebill_bill_clack.wav
  - assets/audio/ch01/psycho/shoebill_sonic_scream.wav
  - assets/audio/ch01/foley/shoebill_wing_sever.wav
  - assets/audio/ch01/foley/shoebill_rubble_rip.wav
  - assets/audio/ch01/foley/ice_crunch_step.wav

Strict offline execution (HF_HUB_OFFLINE=1 TRANSFORMERS_OFFLINE=1).
Never invokes --listen, --ast, or realness. True peak verified <= -1.5 dBTP.
"""
from __future__ import annotations

import json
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
PSYCHO_DIR = ROOT / "assets" / "audio" / "ch01" / "psycho"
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


def _sfx_render(tmp: Path, tag: str, sound_id: str, seed: int, dur: float | None = None, apex: float | None = None) -> np.ndarray:
    out_wav = tmp / f"{tag}.wav"
    args = ["sfx", "render", sound_id, "--seed", str(seed), "--sr", str(TARGET_SR)]
    if dur is not None:
        args += ["--dur", f"{dur:.3f}"]
    if apex is not None:
        args += ["--apex", f"{apex:.3f}"]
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
    """Monotonic pitch/time sweep via cumulative phase warp (rate < 1 lowers pitch)."""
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


def _find_onset(x: np.ndarray, rel_thresh: float = 0.08, pre_ms: float = 4.0) -> int:
    mono = np.max(np.abs(x), axis=1)
    peak = float(np.max(mono))
    if peak <= 1e-8:
        return 0
    idx = int(np.argmax(mono >= peak * rel_thresh))
    pre = int(TARGET_SR * pre_ms / 1000.0)
    return max(0, idx - pre)


def _trim_hit(x: np.ndarray, dur_s: float, pre_ms: float = 4.0, fade_in_ms: float = 3.0, fade_out_ms: float = 35.0) -> np.ndarray:
    n = int(round(dur_s * TARGET_SR))
    start = _find_onset(x, rel_thresh=0.10, pre_ms=pre_ms)
    if x.shape[0] - start < n:
        y = _fit_len(x[start:], n)
    else:
        y = x[start : start + n].copy()
    return _apply_fades(y, fade_in_ms=fade_in_ms, fade_out_ms=fade_out_ms)


def _apply_fades(x: np.ndarray, fade_in_ms: float = 4.0, fade_out_ms: float = 45.0) -> np.ndarray:
    y = x.copy()
    n = y.shape[0]
    fi = min(int(TARGET_SR * fade_in_ms / 1000.0), n // 3)
    fo = min(int(TARGET_SR * fade_out_ms / 1000.0), n // 2)
    if fi > 1:
        y[:fi] *= (0.5 - 0.5 * np.cos(np.linspace(0.0, np.pi, fi)))[:, None]
    if fo > 1:
        y[n - fo :] *= (0.5 + 0.5 * np.cos(np.linspace(0.0, np.pi, fo)))[:, None]
    return y


def _shape_decay(x: np.ndarray, start_frac: float = 0.40, curve: float = 1.6) -> np.ndarray:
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


def _stereo_center(x: np.ndarray, width: float = 0.30) -> np.ndarray:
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


def _write_wav(path: Path, x: np.ndarray) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    y = np.clip(x, -0.9999, 0.9999)
    sf.write(str(path), y, TARGET_SR, subtype="PCM_16")


def build_shoebill_bill_clack(tmp: Path) -> Path:
    """Dry hollow wooden machine-gun bill clack (6 rapid irregular Balaeniceps snaps)."""
    hollow = _make_sound(tmp, "sb_hollow", "knock/hollow", seed=9101, events=1)
    clap = _make_sound(tmp, "sb_clap", "clapperboard/clap", seed=9102, events=1)
    bamboo = _sfx_render(tmp, "sb_bamboo", "fit/hit/bamboo_tok", seed=9103, dur=0.14)
    tick = _make_sound(tmp, "sb_tick", "tick/wood", seed=9104, events=1)

    hollow = _trim_hit(_butter(_dc_remove(hollow), "bandpass", (190.0, 2100.0), order=3), 0.14, pre_ms=2.0, fade_in_ms=1.0, fade_out_ms=32.0)
    clap = _trim_hit(_butter(_dc_remove(clap), "bandpass", (320.0, 3200.0), order=2), 0.11, pre_ms=1.5, fade_in_ms=1.0, fade_out_ms=28.0)
    bamboo = _trim_hit(_butter(_dc_remove(bamboo), "bandpass", (260.0, 2600.0), order=3), 0.11, pre_ms=1.5, fade_in_ms=1.0, fade_out_ms=28.0)
    tick = _trim_hit(_butter(_dc_remove(tick), "bandpass", (520.0, 3600.0), order=2), 0.06, pre_ms=1.0, fade_in_ms=0.8, fade_out_ms=16.0)

    offsets_s = [0.000, 0.108, 0.202, 0.290, 0.392, 0.500]
    pitches = [0.88, 0.96, 1.03, 0.92, 0.99, 0.85]
    gains = [0.88, 0.72, 1.00, 0.80, 0.92, 0.76]

    layers: list[tuple[np.ndarray, float, int]] = []
    for i, (off_s, pr, g) in enumerate(zip(offsets_s, pitches, gains)):
        off = int(round(off_s * TARGET_SR))
        h = _pitch_shift(hollow, pr)
        c = _pitch_shift(clap, pr * (1.03 if i % 2 == 0 else 0.97))
        b = _pitch_shift(bamboo, pr * 0.94)
        tk = _pitch_shift(tick, pr)
        layers.append((h / max(_rms(h), 1e-6), 0.86 * g, off))
        layers.append((c / max(_rms(c), 1e-6), 0.52 * g, off))
        layers.append((b / max(_rms(b), 1e-6), 0.44 * g, off + int(0.002 * TARGET_SR)))
        layers.append((tk / max(_rms(tk), 1e-6), 0.24 * g, off))

    out = _mix_aligned(layers, 0.78)
    out = _butter(_dc_remove(out), "bandpass", (130.0, 3600.0), order=2)
    out = _shape_decay(out, 0.72, 1.8)
    out = _apply_fades(_stereo_center(out, 0.36), fade_in_ms=2.0, fade_out_ms=65.0)
    out = _norm_peak(out, -2.0)
    dst = FOLEY_DIR / "shoebill_bill_clack.wav"
    _write_wav(dst, out)
    return dst


def build_shoebill_sonic_scream(tmp: Path) -> Path:
    """Harsh descending prehistoric supersonic screech + pressure roar, non-clipping."""
    dur_s = 1.90
    n = int(round(dur_s * TARGET_SR))
    t = np.linspace(0.0, dur_s, n, endpoint=False)

    squawk = _make_sound(tmp, "sb_squawk", "parrot/squawk", seed=9201, dur=1.8, events=1)
    roar = _make_sound(tmp, "sb_roar", "lion/roar", seed=9202, dur=1.9, events=1)
    screech = _make_sound(tmp, "sb_screech", "tyres/screech", seed=9203, dur=1.7, events=1)
    blast = _sfx_render(tmp, "sb_blast", "whoosh_big/deep", seed=9204, dur=dur_s, apex=0.18)

    sq_g = _fit_len(_pitch_glide(_butter(_dc_remove(squawk), "bandpass", (380.0, 3600.0), order=3), 1.38, 0.62), n)
    sc_g = _fit_len(_pitch_glide(_butter(_dc_remove(screech), "bandpass", (620.0, 3900.0), order=3), 1.28, 0.56), n)
    ro_g = _fit_len(_pitch_glide(_butter(_dc_remove(roar), "bandpass", (55.0, 1200.0), order=3), 0.96, 0.58), n)
    bl_g = _fit_len(_butter(_dc_remove(blast), "bandpass", (42.0, 950.0), order=2), n)

    # Organic descending pressure-roar harmonic sweep (chirp-modulated broadband air, zero pure beep)
    rng = np.random.default_rng(9209)
    air = rng.standard_normal((n, 2))
    # Two-stage descending band via crossfade of high-to-low bandpass slices
    air_hi = _butter(air, "bandpass", (1350.0, 3400.0), order=3)
    air_mid = _butter(air, "bandpass", (420.0, 1300.0), order=3)
    air_lo = _butter(air, "bandpass", (55.0, 320.0), order=3)
    u = t / dur_s
    w_hi = np.exp(-3.4 * np.maximum(0.0, u - 0.08)) * np.clip(u / 0.04, 0.0, 1.0)
    w_mid = np.sin(np.pi * np.clip((u - 0.05) / 0.85, 0.0, 1.0)) ** 1.1
    w_lo = np.clip(u / 0.14, 0.0, 1.0) * np.exp(-1.9 * np.maximum(0.0, u - 0.22))
    pressure = (
        air_hi * (w_hi * 0.42)[:, None]
        + air_mid * (w_mid * 0.55)[:, None]
        + air_lo * (w_lo * 0.78)[:, None]
    )

    # Prehistoric amplitude envelope: sharp supersonic tear -> roaring pressure hold -> taper
    env = np.clip(t / 0.045, 0.0, 1.0) * np.exp(-1.25 * np.maximum(0.0, u - 0.22))
    raw = _mix_aligned([
        (sq_g / max(_rms(sq_g), 1e-6), 0.62, 0),
        (sc_g / max(_rms(sc_g), 1e-6), 0.36, 0),
        (ro_g / max(_rms(ro_g), 1e-6), 0.86, int(0.02 * TARGET_SR)),
        (bl_g / max(_rms(bl_g), 1e-6), 0.58, 0),
        (pressure / max(_rms(pressure), 1e-6), 0.48, 0),
    ], dur_s)
    # Subtle analog saturation for prehistoric pressure weight (never hard-clips)
    out = np.tanh(raw * env[:, None] * 1.15)
    out = _butter(_dc_remove(out), "bandpass", (42.0, 4800.0), order=3)
    out = _shape_decay(out, 0.58, 1.7)
    out = _apply_fades(_stereo_center(out, 0.55), fade_in_ms=14.0, fade_out_ms=260.0)
    out = _norm_rms_capped(out, -13.5, -2.0)
    dst = PSYCHO_DIR / "shoebill_sonic_scream.wav"
    _write_wav(dst, out)
    return dst


def build_shoebill_wing_sever(tmp: Path) -> Path:
    """Heavy wet bone-snap + tendon tear finisher."""
    slice_s = _make_sound(tmp, "ws_slice", "knife/slice", seed=9301, events=1)
    twig = _make_sound(tmp, "ws_twig", "twigs/snap", seed=9302, events=1)
    crack = _make_sound(tmp, "ws_bone", "ice/crack", seed=9303, events=1)
    tear = _make_sound(tmp, "ws_tear", "cloth/tear", seed=9304, events=1)
    mud = _make_sound(tmp, "ws_wet", "step/mud", seed=9305, events=1)
    thud = _sfx_render(tmp, "ws_thud", "cut_hit/punch", seed=9306, dur=0.32)

    slice_s = _trim_hit(_butter(_dc_remove(slice_s), "bandpass", (320.0, 4600.0), order=2), 0.30, pre_ms=4.0, fade_in_ms=2.0, fade_out_ms=60.0)
    twig = _trim_hit(_butter(_pitch_shift(_dc_remove(twig), 0.72), "bandpass", (180.0, 3800.0), order=3), 0.42, pre_ms=3.0, fade_in_ms=1.5, fade_out_ms=90.0)
    crack = _trim_hit(_butter(_pitch_shift(_dc_remove(crack), 0.80), "bandpass", (260.0, 4200.0), order=3), 0.55, pre_ms=3.0, fade_in_ms=1.5, fade_out_ms=110.0)
    tear = _trim_hit(_butter(_pitch_shift(_dc_remove(tear), 0.78), "bandpass", (140.0, 2900.0), order=2), 0.82, pre_ms=6.0, fade_in_ms=8.0, fade_out_ms=180.0)
    mud = _trim_hit(_butter(_pitch_shift(_dc_remove(mud), 0.70), "bandpass", (65.0, 1800.0), order=2), 0.58, pre_ms=5.0, fade_in_ms=5.0, fade_out_ms=130.0)
    thud = _butter(_dc_remove(thud), "lowpass", 420.0, order=3)

    out = _mix_aligned([
        (slice_s / max(_rms(slice_s), 1e-6), 0.65, 0),
        (thud / max(_rms(thud), 1e-6), 0.88, int(0.035 * TARGET_SR)),
        (twig / max(_rms(twig), 1e-6), 0.85, int(0.045 * TARGET_SR)),
        (crack / max(_rms(crack), 1e-6), 0.70, int(0.055 * TARGET_SR)),
        (mud / max(_rms(mud), 1e-6), 0.62, int(0.080 * TARGET_SR)),
        (tear / max(_rms(tear), 1e-6), 0.78, int(0.115 * TARGET_SR)),
    ], 1.15)
    out = _butter(_dc_remove(out), "bandpass", (42.0, 4600.0), order=2)
    out = _shape_decay(out, 0.56, 1.8)
    out = _apply_fades(_stereo_center(out, 0.42), fade_in_ms=2.5, fade_out_ms=160.0)
    out = _norm_peak(out, -2.0)
    dst = FOLEY_DIR / "shoebill_wing_sever.wav"
    _write_wav(dst, out)
    return dst


def build_shoebill_rubble_rip(tmp: Path) -> Path:
    """Heavy underground concrete crack + gravel scatter + rock scrape lift."""
    conc = _make_sound(tmp, "rr_conc", "land/concrete", seed=9401, events=1)
    crack = _make_sound(tmp, "rr_crack", "ice/crack", seed=9402, events=1)
    pebbles = _make_sound(tmp, "rr_peb", "step/pebbles", seed=9403, dur=1.1, events=2)
    scrape = _make_sound(tmp, "rr_scrape", "drawer/wood", seed=9404, dur=1.0, events=1)
    rumble = _sfx_render(tmp, "rr_rumble", "cut_hit/rumble", seed=9405, dur=1.20)

    conc = _trim_hit(_butter(_pitch_shift(_dc_remove(conc), 0.68), "bandpass", (38.0, 2200.0), order=2), 0.58, pre_ms=4.0, fade_in_ms=2.0, fade_out_ms=120.0)
    crack = _trim_hit(_butter(_pitch_shift(_dc_remove(crack), 0.56), "bandpass", (75.0, 2800.0), order=3), 0.80, pre_ms=3.0, fade_in_ms=2.0, fade_out_ms=140.0)
    pebbles = _trim_hit(_butter(_pitch_shift(_dc_remove(pebbles), 0.78), "bandpass", (180.0, 3200.0), order=2), 0.95, pre_ms=5.0, fade_in_ms=12.0, fade_out_ms=180.0)
    scrape = _trim_hit(_butter(_pitch_shift(_dc_remove(scrape), 0.48), "bandpass", (85.0, 1400.0), order=3), 1.00, pre_ms=6.0, fade_in_ms=25.0, fade_out_ms=180.0)
    rumble = _butter(_dc_remove(rumble), "lowpass", 360.0, order=3)

    out = _mix_aligned([
        (conc / max(_rms(conc), 1e-6), 0.82, 0),
        (crack / max(_rms(crack), 1e-6), 0.90, int(0.015 * TARGET_SR)),
        (rumble / max(_rms(rumble), 1e-6), 0.78, 0),
        (scrape / max(_rms(scrape), 1e-6), 0.68, int(0.140 * TARGET_SR)),
        (pebbles / max(_rms(pebbles), 1e-6), 0.54, int(0.090 * TARGET_SR)),
    ], 1.25)
    out = _butter(_dc_remove(out), "bandpass", (38.0, 3400.0), order=2)
    out = _shape_decay(out, 0.58, 1.7)
    out = _apply_fades(_stereo_center(out, 0.44), fade_in_ms=3.0, fade_out_ms=170.0)
    out = _norm_peak(out, -2.0)
    dst = FOLEY_DIR / "shoebill_rubble_rip.wav"
    _write_wav(dst, out)
    return dst


def build_ice_crunch_step(tmp: Path) -> Path:
    """Crisp quiet frozen rime footstep crunch."""
    powder = _make_sound(tmp, "ic_pow", "step/powder", seed=9501, events=1)
    pebbles = _make_sound(tmp, "ic_peb", "step/pebbles", seed=9502, events=1)
    crack = _make_sound(tmp, "ic_crk", "ice/crack", seed=9503, events=1)

    powder = _trim_hit(_butter(_dc_remove(powder), "bandpass", (90.0, 4600.0), order=2), 0.23, pre_ms=4.0, fade_in_ms=3.0, fade_out_ms=55.0)
    pebbles = _trim_hit(_butter(_dc_remove(pebbles), "bandpass", (650.0, 4800.0), order=2), 0.20, pre_ms=4.0, fade_in_ms=3.5, fade_out_ms=50.0)
    crack = _trim_hit(_butter(_dc_remove(crack), "bandpass", (1200.0, 5200.0), order=3), 0.12, pre_ms=3.0, fade_in_ms=2.0, fade_out_ms=38.0)

    out = _mix_aligned([
        (powder / max(_rms(powder), 1e-6), 0.84, 0),
        (pebbles / max(_rms(pebbles), 1e-6), 0.34, int(0.008 * TARGET_SR)),
        (crack / max(_rms(crack), 1e-6), 0.22, int(0.012 * TARGET_SR)),
    ], 0.24)
    out = _shape_decay(out, 0.36, 1.8)
    out = _apply_fades(_stereo_center(out, 0.20), fade_in_ms=3.0, fade_out_ms=58.0)
    out = _norm_rms_capped(out, -20.5, -3.0)
    dst = FOLEY_DIR / "ice_crunch_step.wav"
    _write_wav(dst, out)
    return dst


def verify_wavs(paths: list[Path]) -> None:
    failures: list[str] = []
    print(f"{'FILE':<36} {'SR':>6} {'CH':>3} {'DUR':>5} {'PK_dB':>7} {'TP_dBTP':>8} {'RMS_dB':>7} {'DC':>7} {'CHECK'}")
    print("-" * 102)
    for p in paths:
        data, sr = sf.read(str(p), dtype="float64", always_2d=True)
        info = sf.info(str(p))
        dur = data.shape[0] / float(sr)
        pk_db = 20.0 * np.log10(max(float(np.max(np.abs(data))), 1e-12))
        tp_db = _true_peak_db(data)
        rms_db = 20.0 * np.log10(max(_rms(data), 1e-12))
        dc = float(np.max(np.abs(np.mean(data, axis=0))))

        ok = True
        if sr != TARGET_SR or data.shape[1] != 2 or info.subtype != "PCM_16":
            failures.append(f"{p.name}: bad format {sr}Hz/{data.shape[1]}ch/{info.subtype}")
            ok = False
        if tp_db > TRUE_PEAK_LIMIT_DB:
            failures.append(f"{p.name}: true peak {tp_db:.2f} > {TRUE_PEAK_LIMIT_DB:.2f} dBTP")
            ok = False
        if rms_db < -42.0:
            failures.append(f"{p.name}: too quiet rms {rms_db:.2f} dBFS")
            ok = False
        if dc >= 0.005:
            failures.append(f"{p.name}: high DC offset {dc:.5f}")
            ok = False

        # Offline earshot measure --light (safe, never downloads HF models)
        res = subprocess.run(
            [str(EARSHOT), "measure", "--light", str(p)],
            env=_env(),
            capture_output=True,
            text=True,
        )
        m_status = "earshot_ok" if res.returncode == 0 else f"earshot_rc={res.returncode}"
        print(f"{p.name:<36} {sr:>6} {data.shape[1]:>3} {dur:5.2f} {pk_db:7.2f} {tp_db:8.2f} {rms_db:7.2f} {dc:7.5f} {'OK' if ok else 'FAIL'} ({m_status})")

    print("-" * 102)
    if failures:
        for f in failures:
            print("FAIL:", f, file=sys.stderr)
        sys.exit(1)
    print(f"PHASE4_AUDIO_OK: {len(paths)} WAVs calibrated (true peak <= {TRUE_PEAK_LIMIT_DB:.1f} dBTP)")


def main() -> None:
    if not EARSHOT.exists():
        print(f"ERROR: earshot binary not found at {EARSHOT}", file=sys.stderr)
        sys.exit(1)
    FOLEY_DIR.mkdir(parents=True, exist_ok=True)
    PSYCHO_DIR.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(prefix="phase4_shoebill_audio_") as td:
        tmp = Path(td)
        paths = [
            build_shoebill_bill_clack(tmp),
            build_shoebill_sonic_scream(tmp),
            build_shoebill_wing_sever(tmp),
            build_shoebill_rubble_rip(tmp),
            build_ice_crunch_step(tmp),
        ]
    verify_wavs(paths)


if __name__ == "__main__":
    main()
