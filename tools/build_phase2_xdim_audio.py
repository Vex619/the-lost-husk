#!/usr/bin/env python3
"""Deterministic §10.2 X-Dimension horror audio cue generator.

Generates 6 stereo 44100 Hz 16-bit PCM WAV files into assets/audio/ch01/xdim/:
  - dry_click.wav       (0.34s) Null Hound double hollow bone/mandible click-clack
  - low_inhale.wav      (0.78s) Spike Buster inflate / Wick Leech trail lock
  - stone_scrape.wav    (0.64s) Seam Eater directional crack tell
  - segment_rattle.wav  (0.72s) Segment Choir & distant Zero-Light activation cue
  - short_silence.wav   (0.85s) Zero-Light transition pressure-vacuum drop
  - death_rattle.wav    (0.88s) Spike Buster delayed death fuse

Uses deterministic seeded numpy + scipy DSP and soundfile PCM_16 export.
Zero harsh pure-sine beeps. Peak normalized strictly <= -1.8 dBTP (4x oversampled).
"""

from __future__ import annotations

import math
from pathlib import Path

import numpy as np
import soundfile as sf
from scipy import signal

ROOT = Path(__file__).resolve().parent.parent
OUT_DIR = ROOT / "assets" / "audio" / "ch01" / "xdim"
SR = 44100
TRUE_PEAK_CEIL_DB = -2.0
TRUE_PEAK_LIMIT_DB = -1.5


def _dc_remove(x: np.ndarray) -> np.ndarray:
    return x - np.mean(x, axis=0, keepdims=True)


def _butter(x: np.ndarray, kind: str, freq: float | tuple[float, float], order: int = 3) -> np.ndarray:
    nyq = SR * 0.5
    if isinstance(freq, tuple):
        wn = [max(20.0, freq[0]) / nyq, min(nyq * 0.94, freq[1]) / nyq]
    else:
        wn = max(20.0, min(nyq * 0.94, freq)) / nyq
    sos = signal.butter(order, wn, btype=kind, output="sos")
    return signal.sosfiltfilt(sos, x, axis=0)


def _pan_stereo(mono: np.ndarray, pan: float) -> np.ndarray:
    p = float(np.clip(pan, -1.0, 1.0))
    theta = (p + 1.0) * (math.pi * 0.25)
    return np.stack([mono * math.cos(theta), mono * math.sin(theta)], axis=1)


def _add_early_reflections(
    stereo: np.ndarray,
    taps_ms: list[tuple[float, float, int]],
    lpf_hz: float = 2800.0,
) -> np.ndarray:
    """Dark bunker stereo early reflections: taps = [(delay_ms, gain, out_ch)]."""
    out = stereo.copy()
    n = stereo.shape[0]
    for delay_ms, gain, ch_out in taps_ms:
        d = int(round(delay_ms * 0.001 * SR))
        if d <= 0 or d >= n:
            continue
        ch_in = 1 - ch_out
        ref = 0.65 * stereo[: n - d, ch_out] + 0.35 * stereo[: n - d, ch_in]
        out[d:, ch_out] += ref * gain
    if lpf_hz < SR * 0.45:
        wet = _butter(out - stereo, "lowpass", lpf_hz, order=2)
        out = stereo + wet
    return out


def _apply_fades(x: np.ndarray, fade_in_ms: float = 2.0, fade_out_ms: float = 24.0) -> np.ndarray:
    y = x.copy()
    n = y.shape[0]
    fi = min(int(round(fade_in_ms * 0.001 * SR)), n // 3)
    fo = min(int(round(fade_out_ms * 0.001 * SR)), n // 2)
    if fi > 1:
        y[:fi] *= (0.5 - 0.5 * np.cos(np.linspace(0.0, math.pi, fi)))[:, None]
    if fo > 1:
        y[n - fo :] *= (0.5 + 0.5 * np.cos(np.linspace(0.0, math.pi, fo)))[:, None]
    return y


def _tv_bandpass_noise(rng: np.random.Generator, freqs: np.ndarray, q_vals: np.ndarray) -> np.ndarray:
    """Sample-accurate RBJ bandpass filter driven by white noise for click-free sweeps."""
    n = freqs.shape[0]
    src = rng.standard_normal(n)
    out = np.zeros(n, dtype=np.float64)
    x1 = x2 = y1 = y2 = 0.0
    two_pi_over_sr = 2.0 * math.pi / SR
    for i in range(n):
        f = float(np.clip(freqs[i], 35.0, SR * 0.44))
        q = float(max(q_vals[i], 0.5))
        w0 = f * two_pi_over_sr
        alpha = math.sin(w0) / (2.0 * q)
        cos_w0 = math.cos(w0)
        a0 = 1.0 + alpha
        b0 = alpha / a0
        b2 = -b0
        a1 = (-2.0 * cos_w0) / a0
        a2 = (1.0 - alpha) / a0
        x0 = float(src[i])
        y0 = b0 * x0 + b2 * x2 - a1 * y1 - a2 * y2
        out[i] = y0
        x2, x1 = x1, x0
        y2, y1 = y1, y0
    return out


def _woody_mode_hit(
    rng: np.random.Generator,
    length: int,
    modes_hz: list[tuple[float, float, float]],
    burst_ms: float = 14.0,
) -> np.ndarray:
    """Hollow bone/chitin impulse: filtered micro-burst exciting damped inharmonic modes."""
    burst_n = max(8, int(round(burst_ms * 0.001 * SR)))
    exc = np.zeros(length, dtype=np.float64)
    noise = rng.standard_normal(min(burst_n, length))
    env = np.exp(-np.linspace(0.0, 5.5, noise.shape[0]))
    exc[: noise.shape[0]] = noise * env
    # Filter excitation slightly to keep it woody/tactile, never glassy clicky
    exc_bp = _butter(exc[:, None], "bandpass", (320.0, 5600.0), order=2)[:, 0]
    out = exc_bp * 0.28
    for freq, amp, decay_ms in modes_hz:
        q = max(2.5, math.pi * freq * (decay_ms * 0.001) / 4.6)
        bw = max(40.0, freq / q)
        f_lo = max(60.0, freq - bw * 0.5)
        f_hi = min(SR * 0.45, freq + bw * 0.5)
        b, a = signal.butter(2, [f_lo / (SR * 0.5), f_hi / (SR * 0.5)], btype="bandpass")
        mode_sig = signal.lfilter(b, a, exc)
        # Subtle cavity decay shaping to avoid long artificial ringing
        t_ms = np.arange(length, dtype=np.float64) * (1000.0 / SR)
        out += mode_sig * amp * np.exp(-t_ms / max(decay_ms, 2.0))
    return out


def _true_peak_db(x: np.ndarray) -> float:
    over = signal.resample_poly(x, 4, 1, axis=0)
    pk = float(np.max(np.abs(over)))
    return 20.0 * math.log10(max(pk, 1e-12))


def _normalize_true_peak(x: np.ndarray, target_db: float = TRUE_PEAK_CEIL_DB) -> np.ndarray:
    y = _dc_remove(x)
    cur_tp = _true_peak_db(y)
    if cur_tp > -60.0:
        gain = 10.0 ** ((target_db - cur_tp) / 20.0)
        y *= gain
    # Guarantee ceiling after rounding
    tp_after = _true_peak_db(y)
    if tp_after > TRUE_PEAK_LIMIT_DB - 0.25:
        y *= 10.0 ** ((TRUE_PEAK_CEIL_DB - 0.2 - tp_after) / 20.0)
    return np.clip(y, -0.999, 0.999)


def build_dry_click() -> np.ndarray:
    rng = np.random.default_rng(10201)
    n = int(round(0.34 * SR))
    stereo = np.zeros((n, 2), dtype=np.float64)

    # First hollow jaw-bone click at t=0.015s (lower, slightly darker)
    i1 = int(round(0.015 * SR))
    h1 = _woody_mode_hit(
        rng,
        n - i1,
        [(1680.0, 1.0, 14.0), (2420.0, 0.72, 10.0), (3310.0, 0.45, 7.5), (920.0, 0.36, 16.0)],
        burst_ms=9.0,
    )
    h1 = _butter(h1[:, None], "bandpass", (1300.0, 4200.0), order=2)[:, 0] + h1 * 0.24
    stereo[i1:] += _pan_stereo(h1 * 0.92, -0.18)

    # Second mandible clack at t=0.115s (sharper, slightly brighter double-lock)
    i2 = int(round(0.115 * SR))
    h2 = _woody_mode_hit(
        rng,
        n - i2,
        [(1940.0, 1.0, 13.0), (2860.0, 0.85, 9.5), (3780.0, 0.56, 7.0), (1080.0, 0.30, 14.0)],
        burst_ms=8.0,
    )
    h2 = _butter(h2[:, None], "bandpass", (1450.0, 4300.0), order=2)[:, 0] + h2 * 0.20
    stereo[i2:] += _pan_stereo(h2 * 1.08, 0.20)

    # Dark bunker stereo early reflections
    stereo = _add_early_reflections(
        stereo,
        [(14.0, 0.22, 0), (23.0, 0.19, 1), (37.0, 0.13, 0), (51.0, 0.10, 1)],
        lpf_hz=2600.0,
    )
    stereo = _apply_fades(stereo, fade_in_ms=2.0, fade_out_ms=32.0)
    return _normalize_true_peak(stereo, -2.2)


def build_low_inhale() -> np.ndarray:
    rng = np.random.default_rng(10202)
    n = int(round(0.78 * SR))
    t = np.linspace(0.0, 0.78, n, endpoint=False)
    u = t / 0.78

    # Hollow suction noise sweep 160 -> 580 Hz with sharp glottal stop at t=0.70s
    sweep_f = 160.0 + (580.0 - 160.0) * (np.clip(u / 0.90, 0.0, 1.0) ** 1.35)
    sweep_q = 2.6 + 3.2 * np.clip(u / 0.90, 0.0, 1.0)
    suction_l = _tv_bandpass_noise(rng, sweep_f, sweep_q)
    suction_r = _tv_bandpass_noise(rng, sweep_f * 1.035, sweep_q)
    suction = np.stack([suction_l, suction_r], axis=1)
    # Soft high-breath air edge
    air = _butter(rng.standard_normal((n, 2)), "bandpass", (700.0, 1900.0), order=2) * 0.22

    # Resonant sub-body swell 72 -> 105 Hz (filtered noise + warm textured harmonic, not pure sine)
    sub_f = 72.0 + (105.0 - 72.0) * (np.clip(u / 0.90, 0.0, 1.0) ** 1.15)
    sub_noise_l = _tv_bandpass_noise(rng, sub_f, np.full(n, 4.2))
    sub_noise_r = _tv_bandpass_noise(rng, sub_f * 1.01, np.full(n, 4.2))
    phase = 2.0 * math.pi * np.cumsum(sub_f) / SR
    sub_body_mono = np.tanh(1.6 * (np.sin(phase) * 0.45 + np.sin(phase * 1.503 + 0.4) * 0.16)) * 0.32
    sub_body = np.stack([sub_noise_l * 0.72 + sub_body_mono, sub_noise_r * 0.72 + sub_body_mono], axis=1)

    # Swell envelope collapsing sharply into glottal stop at t=0.69..0.72s
    swell = np.sin(np.clip(t / 0.69, 0.0, 1.0) * (math.pi * 0.5)) ** 1.45
    stop_gate = 1.0 / (1.0 + np.exp((t - 0.695) / 0.008))
    env = swell * stop_gate
    stereo = (suction * 1.15 + air * 0.55 + sub_body * 0.95) * env[:, None]

    # Sharp dry glottal stop snap right as suction seals shut
    ig = int(round(0.692 * SR))
    snap = _woody_mode_hit(
        rng,
        n - ig,
        [(240.0, 0.9, 18.0), (540.0, 0.65, 13.0), (1180.0, 0.40, 8.0)],
        burst_ms=10.0,
    )
    stereo[ig:] += _pan_stereo(snap * 0.48, 0.0)

    stereo = _add_early_reflections(
        stereo,
        [(19.0, 0.14, 0), (29.0, 0.14, 1)],
        lpf_hz=1800.0,
    )
    stereo = _apply_fades(stereo, fade_in_ms=18.0, fade_out_ms=34.0)
    return _normalize_true_peak(stereo, -2.4)


def build_stone_scrape() -> np.ndarray:
    rng = np.random.default_rng(10203)
    n = int(round(0.64 * SR))
    t = np.linspace(0.0, 0.64, n, endpoint=False)
    u = t / 0.64

    # Granular stick-slip flutter modulation (stochastic mineral chatter)
    env_main = np.sin(u * math.pi) ** 0.55
    flutter_base = 0.55 + 0.45 * np.sin(2.0 * math.pi * (28.0 * t + 7.5 * t * t))
    grain_raw = rng.uniform(0.0, 1.0, n)
    grain_mod = _butter(grain_raw[:, None], "lowpass", 65.0, order=2)[:, 0]
    grain_mod = np.clip((grain_mod - np.min(grain_mod)) / max(np.ptp(grain_mod), 1e-6), 0.15, 1.0)
    stick_slip = (0.45 * flutter_base + 0.55 * grain_mod) * env_main

    # Dual resonant mineral shear bands: 600 Hz gritty slate drag + 2.3 kHz quartz edge scrape
    raw_l = rng.standard_normal(n)
    raw_r = rng.standard_normal(n)
    raw = np.stack([raw_l, raw_r], axis=1)
    band_low = _butter(raw, "bandpass", (420.0, 860.0), order=3)
    band_high = _butter(raw, "bandpass", (1750.0, 3050.0), order=3)
    grit_hi = _butter(raw, "bandpass", (3200.0, 5200.0), order=2) * 0.25

    # Directional L -> R slight shear sweep across the crack
    pan_l = np.cos((u * 0.9 - 0.45 + 1.0) * math.pi * 0.25)
    pan_r = np.sin((u * 0.9 - 0.45 + 1.0) * math.pi * 0.25)
    scrape = (band_low * 1.10 + band_high * 0.95 + grit_hi) * stick_slip[:, None]
    stereo = np.stack([scrape[:, 0] * pan_l * 1.15, scrape[:, 1] * pan_r * 1.15], axis=1)

    # Initial stone fissure crack accent at t=0.04s
    ic = int(round(0.04 * SR))
    crack = _woody_mode_hit(
        rng,
        n - ic,
        [(620.0, 0.85, 22.0), (1480.0, 0.60, 12.0), (2350.0, 0.80, 9.0)],
        burst_ms=11.0,
    )
    stereo[ic:] += _pan_stereo(crack * 0.42, -0.25)

    stereo = _add_early_reflections(
        stereo,
        [(16.0, 0.16, 0), (27.0, 0.15, 1), (42.0, 0.10, 0)],
        lpf_hz=3200.0,
    )
    stereo = _apply_fades(stereo, fade_in_ms=6.0, fade_out_ms=42.0)
    return _normalize_true_peak(stereo, -2.4)


def build_segment_rattle() -> np.ndarray:
    rng = np.random.default_rng(10204)
    n = int(round(0.72 * SR))
    stereo = np.zeros((n, 2), dtype=np.float64)

    # 7 staggered dry hollow bone/chitin clacks with decelerating cadence, panning L -> R
    onsets_s = [0.020, 0.082, 0.156, 0.244, 0.348, 0.468, 0.602]
    pans = np.linspace(-0.78, 0.78, len(onsets_s))
    base_freqs = [1480.0, 1380.0, 1260.0, 1180.0, 1090.0, 1010.0, 930.0]
    amps = [0.88, 1.00, 0.94, 0.86, 0.80, 0.74, 0.68]

    for idx, (t_on, pan, f0, amp) in enumerate(zip(onsets_s, pans, base_freqs, amps)):
        pos = int(round(t_on * SR))
        jitter = rng.uniform(0.96, 1.04)
        hit = _woody_mode_hit(
            rng,
            n - pos,
            [
                (f0 * jitter, 1.0, 20.0 + idx * 1.4),
                (f0 * 1.62 * jitter, 0.72, 13.0),
                (f0 * 2.48 * jitter, 0.44, 9.0),
                (f0 * 0.62 * jitter, 0.35, 22.0),
            ],
            burst_ms=10.5,
        )
        stereo[pos:] += _pan_stereo(hit * amp, float(pan))

    # Subtle hollow chitin chamber tail
    stereo = _add_early_reflections(
        stereo,
        [(18.0, 0.18, 0), (26.0, 0.18, 1), (44.0, 0.12, 0), (58.0, 0.11, 1)],
        lpf_hz=2800.0,
    )
    stereo = _apply_fades(stereo, fade_in_ms=2.0, fade_out_ms=48.0)
    return _normalize_true_peak(stereo, -2.4)


def build_short_silence() -> np.ndarray:
    rng = np.random.default_rng(10205)
    n = int(round(0.85 * SR))
    t = np.linspace(0.0, 0.85, n, endpoint=False)

    # 0.00-0.11s: soft muffled sub-pressure transient collapsing inward
    drop_env = np.sin(np.clip(t / 0.022, 0.0, 1.0) * math.pi * 0.5) * np.exp(-np.maximum(0.0, t - 0.015) / 0.028)
    drop_env *= np.where(t <= 0.12, 1.0, 0.0)
    drop_f = 135.0 * np.exp(-t * 9.5) + 42.0
    drop_phase = 2.0 * math.pi * np.cumsum(drop_f) / SR
    sub_thump = np.sin(drop_phase) * 0.55 + _butter(rng.standard_normal((n, 1)), "lowpass", 190.0, order=3)[:, 0] * 0.45
    transient = _pan_stereo(sub_thump * drop_env, 0.0)
    # Set transient peak around -9.5 dBFS (eerie muffled vacuum drop, never harsh)
    tr_pk = float(np.max(np.abs(transient)))
    if tr_pk > 1e-8:
        transient *= (10.0 ** (-9.5 / 20.0)) / tr_pk

    # 0.08-0.85s: eerie near-silent hollow vacuum room tone at ~ -44 dBFS RMS
    vac_l = _butter(rng.standard_normal((n, 1)), "bandpass", (48.0, 310.0), order=2)[:, 0]
    vac_r = _butter(rng.standard_normal((n, 1)), "bandpass", (48.0, 310.0), order=2)[:, 0]
    vacuum = np.stack([vac_l, vac_r], axis=1)
    vac_rms = float(np.sqrt(np.mean(vacuum * vacuum) + 1e-18))
    target_vac_rms = 10.0 ** (-44.0 / 20.0)
    vacuum *= target_vac_rms / vac_rms
    # Subtle stereo air-seal fade-in after drop, smooth seal taper out at end
    seal_in = np.clip((t - 0.04) / 0.08, 0.0, 1.0)
    seal_out_l = np.clip((0.85 - t) / 0.16, 0.0, 1.0)
    seal_out_r = np.clip((0.85 - t) / 0.22, 0.0, 1.0)
    vacuum[:, 0] *= seal_in * seal_out_l
    vacuum[:, 1] *= seal_in * seal_out_r

    stereo = _dc_remove(transient + vacuum)
    stereo = _apply_fades(stereo, fade_in_ms=4.0, fade_out_ms=28.0)
    # Verify true peak <= -1.8 dBTP (without boosting the -44 dBFS vacuum!)
    tp = _true_peak_db(stereo)
    if tp > TRUE_PEAK_CEIL_DB:
        stereo *= 10.0 ** ((TRUE_PEAK_CEIL_DB - tp) / 20.0)
    return np.clip(stereo, -0.999, 0.999)


def build_death_rattle() -> np.ndarray:
    rng = np.random.default_rng(10206)
    n = int(round(0.88 * SR))
    stereo = np.zeros((n, 2), dtype=np.float64)

    # Accelerating dry mineral/bone rattle 9 Hz -> 26 Hz from 0.00s to 0.78s
    onsets_s: list[float] = []
    cur_t = 0.012
    while cur_t < 0.775:
        onsets_s.append(cur_t)
        u = min(1.0, cur_t / 0.78)
        rate_hz = 9.0 + (26.0 - 9.0) * (u ** 1.15)
        cur_t += 1.0 / rate_hz

    for idx, t_on in enumerate(onsets_s):
        u = min(1.0, t_on / 0.78)
        pos = int(round(t_on * SR))
        pan = (-0.28 if idx % 2 == 0 else 0.28) * (1.0 - 0.55 * u)
        bright = 1.0 + 0.55 * u
        amp = 0.34 + 0.50 * (u ** 1.2)
        hit = _woody_mode_hit(
            rng,
            n - pos,
            [
                (920.0 * bright, 0.85, 16.0),
                (1760.0 * bright, 0.72, 11.0),
                (2680.0 * bright, 0.48, 8.0),
            ],
            burst_ms=8.5,
        )
        stereo[pos:] += _pan_stereo(hit * amp, pan)

    # Culminating hollow pressure fracture crack at t=0.80s
    ic = int(round(0.80 * SR))
    snap_n = n - ic
    snap_noise = _butter(rng.standard_normal((snap_n, 2)), "bandpass", (1100.0, 5200.0), order=2)
    snap_env = np.exp(-np.linspace(0.0, 11.5, snap_n))
    crack_body = _woody_mode_hit(
        rng,
        snap_n,
        [(145.0, 1.15, 28.0), (340.0, 0.85, 20.0), (1450.0, 0.78, 12.0), (3120.0, 0.65, 9.0)],
        burst_ms=13.0,
    )
    stereo[ic:] += snap_noise * snap_env[:, None] * 0.72 + _pan_stereo(crack_body * 1.35, 0.0)

    stereo = _add_early_reflections(
        stereo,
        [(12.0, 0.16, 0), (21.0, 0.16, 1), (33.0, 0.10, 0)],
        lpf_hz=3000.0,
    )
    stereo = _apply_fades(stereo, fade_in_ms=2.0, fade_out_ms=22.0)
    return _normalize_true_peak(stereo, -2.0)


def main() -> None:
    OUT_DIR.mkdir(parents=True, exist_ok=True)
    builders = [
        ("dry_click.wav", build_dry_click, 0.34),
        ("low_inhale.wav", build_low_inhale, 0.78),
        ("stone_scrape.wav", build_stone_scrape, 0.64),
        ("segment_rattle.wav", build_segment_rattle, 0.72),
        ("short_silence.wav", build_short_silence, 0.85),
        ("death_rattle.wav", build_death_rattle, 0.88),
    ]
    for fname, fn, exp_dur in builders:
        wav = fn()
        assert wav.shape == (int(round(exp_dur * SR)), 2), f"{fname}: bad shape {wav.shape}"
        out_path = OUT_DIR / fname
        sf.write(str(out_path), wav, SR, subtype="PCM_16")
        # Read back and verify written 16-bit PCM metrics
        rb, sr_rb = sf.read(str(out_path), dtype="float64", always_2d=True)
        assert sr_rb == SR and rb.shape[1] == 2
        pk = float(np.max(np.abs(rb)))
        pk_db = 20.0 * math.log10(max(pk, 1e-12))
        tp_db = _true_peak_db(rb)
        rms_db = 20.0 * math.log10(max(float(np.sqrt(np.mean(rb * rb) + 1e-18)), 1e-12))
        assert tp_db <= TRUE_PEAK_LIMIT_DB, f"{fname}: true peak {tp_db:.2f} > {TRUE_PEAK_LIMIT_DB} dBTP"
        assert rms_db > -50.0, f"{fname}: suspiciously silent RMS {rms_db:.2f} dBFS"
        print(
            f"OK {fname}: dur={rb.shape[0]/sr_rb:.2f}s peak={pk_db:.2f}dBFS "
            f"tp={tp_db:.2f}dBTP rms={rms_db:.2f}dBFS bytes={out_path.stat().st_size}"
        )


if __name__ == "__main__":
    main()
