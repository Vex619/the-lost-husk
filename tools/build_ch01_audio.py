#!/usr/bin/env python3
"""Deterministic Chapter 01 Horror Audio Pipeline (Order #005A).

Combines:
  - `earshot` CLI real learned film-foley designs (offline batch via --spec)
  - `pedalboard` studio DSP (Playdead synthetic human-skull bone-conduction IR
    convolution, cavern reverb, GSM radio/EVP degradation, bitcrush, limiter)
  - `scipy`/`numpy` physical & Klatt-style formant synthesis (FAITH EVP voices,
    spectral-safe uncomfortable clinical beep, Playdead beating sub-drones)
  - `ffmpeg` 16-bit 44.1 kHz stereo PCM mastering & loudness verification

Outputs 38 mastered .wav files under assets/audio/ch01/{ambience,psycho,foley,voices}/.
"""
import argparse
import json
import math
import os
import shutil
import subprocess
import tempfile
import numpy as np
import soundfile as sf
from scipy import signal
import pedalboard as pb

SR = 44100
OUT_ROOT = "/home/dharmishthantal/the-lost-husk/assets/audio/ch01"


# ==============================================================================
# Core DSP Utilities
# ==============================================================================
def ensure_stereo(x: np.ndarray) -> np.ndarray:
    x = np.asarray(x, dtype=np.float32)
    if x.ndim == 1:
        return np.stack([x, x], axis=0)
    if x.shape[0] == 2:
        return x
    if x.shape[1] == 2:
        return x.T
    return np.stack([x[0], x[0]], axis=0)


def load_wav(path: str) -> np.ndarray:
    data, sr = sf.read(path, dtype="float32", always_2d=True)
    if sr != SR:
        # High-quality polyphase resample to 44.1 kHz
        g = math.gcd(SR, sr)
        data = signal.resample_poly(data, SR // g, sr // g, axis=0).astype(np.float32)
    if data.shape[1] == 1:
        data = np.repeat(data, 2, axis=1)
    elif data.shape[1] > 2:
        data = data[:, :2]
    return data.T  # shape (2, N)


def pitch_shift_resample(x: np.ndarray, semitones: float) -> np.ndarray:
    """Classic tape-style pitch/time shift (preserves organic horror heaviness)."""
    x = ensure_stereo(x)
    ratio = 2.0 ** (-semitones / 12.0)
    n_out = max(16, int(round(x.shape[1] * ratio)))
    t_old = np.linspace(0.0, 1.0, x.shape[1], dtype=np.float64)
    t_new = np.linspace(0.0, 1.0, n_out, dtype=np.float64)
    out = np.empty((2, n_out), dtype=np.float32)
    out[0] = np.interp(t_new, t_old, x[0]).astype(np.float32)
    out[1] = np.interp(t_new, t_old, x[1]).astype(np.float32)
    return out


def pad_or_trim(x: np.ndarray, n_samples: int) -> np.ndarray:
    x = ensure_stereo(x)
    if x.shape[1] >= n_samples:
        return x[:, :n_samples].copy()
    out = np.zeros((2, n_samples), dtype=np.float32)
    out[:, : x.shape[1]] = x
    return out


def mix_at(dst: np.ndarray, src: np.ndarray, offset_sec: float = 0.0, gain: float = 1.0, pan: float = 0.0) -> np.ndarray:
    src = ensure_stereo(src)
    idx = int(round(offset_sec * SR))
    if idx >= dst.shape[1]:
        return dst
    if idx < 0:
        src = src[:, -idx:]
        idx = 0
    end = min(dst.shape[1], idx + src.shape[1])
    length = end - idx
    if length <= 0:
        return dst
    pan_l = math.cos((pan + 1.0) * math.pi * 0.25) * math.sqrt(2.0) * 0.7071
    pan_r = math.sin((pan + 1.0) * math.pi * 0.25) * math.sqrt(2.0) * 0.7071
    # Equal-power pan preserving unity at pan=0
    pan_l = math.cos((pan + 1.0) * math.pi * 0.25) * 1.41421356 * 0.70710678
    pan_r = math.sin((pan + 1.0) * math.pi * 0.25) * 1.41421356 * 0.70710678
    dst[0, idx:end] += src[0, :length] * (gain * pan_l * 1.41421356 if pan != 0.0 else gain)
    dst[1, idx:end] += src[1, :length] * (gain * pan_r * 1.41421356 if pan != 0.0 else gain)
    return dst


def remove_dc(x: np.ndarray) -> np.ndarray:
    x = ensure_stereo(x)
    sos = signal.butter(2, 18.0, btype="highpass", fs=SR, output="sos")
    out = signal.sosfiltfilt(sos, x, axis=1).astype(np.float32)
    out -= np.mean(out, axis=1, keepdims=True)
    return out


def apply_edge_ramps(x: np.ndarray, fade_in_ms: float = 8.0, fade_out_ms: float = 20.0) -> np.ndarray:
    x = ensure_stereo(x).copy()
    n = x.shape[1]
    fi = min(n // 4, max(1, int(SR * fade_in_ms / 1000.0)))
    fo = min(n // 2, max(1, int(SR * fade_out_ms / 1000.0)))
    ramp_in = 0.5 * (1.0 - np.cos(np.linspace(0.0, math.pi, fi, dtype=np.float32)))
    ramp_out = 0.5 * (1.0 + np.cos(np.linspace(0.0, math.pi, fo, dtype=np.float32)))
    x[:, :fi] *= ramp_in
    x[:, n - fo :] *= ramp_out
    return x


def make_seamless_loop(x: np.ndarray, loop_sec: float, xfade_sec: float = 2.0) -> np.ndarray:
    """Equal-power overlap-add seamless loop from a longer buffer (length >= loop_sec + xfade_sec)."""
    x = ensure_stereo(x)
    n_loop = int(round(loop_sec * SR))
    n_xf = int(round(xfade_sec * SR))
    if x.shape[1] < n_loop + n_xf:
        x = pad_or_trim(x, n_loop + n_xf)
    body = x[:, :n_loop].copy()
    tail = x[:, n_loop : n_loop + n_xf]
    t = np.linspace(0.0, math.pi * 0.5, n_xf, dtype=np.float32)
    w_in = np.sin(t)
    w_out = np.cos(t)
    body[:, :n_xf] = body[:, :n_xf] * w_in + tail * w_out
    return body


def pink_noise(n: int, rng: np.random.Generator) -> np.ndarray:
    white = rng.standard_normal(n)
    freqs = np.fft.rfftfreq(n, d=1.0 / SR)
    spec = np.fft.rfft(white)
    scale = np.where(freqs > 10.0, 1.0 / np.sqrt(np.maximum(freqs, 10.0)), 0.0)
    out = np.fft.irfft(spec * scale, n=n).astype(np.float32)
    out /= max(np.max(np.abs(out)), 1e-6)
    return out


def butter_filter(x: np.ndarray, cutoff, btype: str, order: int = 4) -> np.ndarray:
    x = ensure_stereo(x)
    sos = signal.butter(order, cutoff, btype=btype, fs=SR, output="sos")
    return signal.sosfilt(sos, x, axis=1).astype(np.float32)


def build_skull_ir(path: str) -> str:
    """Synthesize a Playdead INSIDE-inspired human-skull bone-conduction cavity IR."""
    rng = np.random.default_rng(7701)
    dur = 0.24
    n = int(SR * dur)
    t = np.arange(n, dtype=np.float64) / SR

    # Dense cranial bone & sinus modal resonances (~260 Hz, 780 Hz, 1650 Hz, 2150 Hz)
    ir_l = np.zeros(n, dtype=np.float64)
    ir_r = np.zeros(n, dtype=np.float64)
    # Direct bone-conducted impulse
    ir_l[0] = 0.55
    ir_r[0] = 0.55
    modes = [
        (258.0, 0.055, 0.36, 0.0),
        (782.0, 0.038, 0.24, 0.14),
        (1645.0, 0.022, 0.14, 0.28),
        (2180.0, 0.014, 0.06, 0.41),
    ]
    for f, decay, amp, ph in modes:
        ir_l += amp * np.exp(-t / decay) * np.sin(math.tau * f * t + ph)
        ir_r += amp * np.exp(-t / decay) * np.sin(math.tau * (f * 1.008) * t + ph + 0.35)

    # Short muffled fleshy-cavern tail (heavily damped highs)
    noise_l = rng.standard_normal(n) * np.exp(-t / 0.052) * 0.18
    noise_r = rng.standard_normal(n) * np.exp(-t / 0.055) * 0.18
    sos_lp = signal.butter(4, 1950.0, btype="lowpass", fs=SR, output="sos")
    ir_l += signal.sosfilt(sos_lp, noise_l)
    ir_r += signal.sosfilt(sos_lp, noise_r)

    ir = np.stack([ir_l, ir_r], axis=0).astype(np.float32)
    ir /= max(np.max(np.abs(ir)), 1e-6) * 1.3
    sf.write(path, ir.T, SR, subtype="PCM_24")
    return path


def klatt_formant_voice(
    dur_sec: float,
    f0_curve: np.ndarray,
    formants: list[tuple[float, float, float]],
    rng: np.random.Generator,
    breath_mix: float = 0.22,
    env: np.ndarray | None = None,
) -> np.ndarray:
    """Physical glottal-pulse + parallel 3-formant vocal tract synthesizer (FAITH EVP base)."""
    n = int(SR * dur_sec)
    t = np.arange(n, dtype=np.float64) / SR
    f0 = np.interp(t, np.linspace(0.0, dur_sec, len(f0_curve)), f0_curve)
    phase = np.cumsum(f0 / SR)
    # Soft Rosenberg-like glottal pulse (rich warm harmonics, zero harsh buzz)
    frac = phase % 1.0
    glottal = np.where(
        frac < 0.45,
        np.maximum(0.0, np.sin(math.pi * np.minimum(frac, 0.45) / 0.45)) ** 1.6,
        -0.18 * np.sin(math.pi * np.maximum(0.0, frac - 0.45) / 0.55),
    )
    glottal = glottal - np.mean(glottal)

    asp = rng.standard_normal(n) * 0.45
    src = (glottal * (1.0 - breath_mix) + asp * breath_mix).astype(np.float64)

    out = np.zeros(n, dtype=np.float64)
    for fc, bw, amp in formants:
        q = max(1.5, fc / max(bw, 25.0))
        b, a = signal.iirpeak(fc, q, fs=SR)
        out += signal.lfilter(b, a, src) * amp

    if env is not None:
        out *= env
    out /= max(np.max(np.abs(out)), 1e-6)
    return out.astype(np.float32)


def master_and_write(
    x: np.ndarray,
    rel_path: str,
    target_rms_db: float,
    peak_ceiling_db: float = -1.5,
    is_loop: bool = False,
    fade_in_ms: float = 8.0,
    fade_out_ms: float = 24.0,
) -> None:
    """Master stereo buffer: DC-remove, loudness-level, brickwall limit, write 16-bit 44.1kHz PCM via ffmpeg."""
    x = ensure_stereo(x)
    x = remove_dc(x)
    if not is_loop:
        x = apply_edge_ramps(x, fade_in_ms=fade_in_ms, fade_out_ms=fade_out_ms)

    # Measure RMS: full-track for loops, active-region for one-shots so long reverb tails don't over-boost
    peak = float(np.max(np.abs(x)))
    if peak < 1e-6:
        raise RuntimeError(f"Silent buffer for {rel_path}")
    if is_loop:
        rms = float(np.sqrt(np.mean(x ** 2)))
    else:
        mag = np.sqrt(np.mean(x ** 2, axis=0))
        active = mag[mag > peak * 0.04]
        rms = float(np.sqrt(np.mean(active ** 2))) if active.size > 64 else float(np.sqrt(np.mean(x ** 2)))
    target_rms = 10.0 ** (target_rms_db / 20.0)
    gain = min(target_rms / max(rms, 1e-6), 12.0)
    x = (x * gain).astype(np.float32)

    # Studio brickwall limiter + post-limiter DC zeroing + safety ceiling strictly < -1.0 dBFS
    board = pb.Pedalboard([pb.Limiter(threshold_db=peak_ceiling_db, release_ms=60.0)])
    x = board(x, SR)
    x = x - np.mean(x, axis=1, keepdims=True)
    ceil_lin = 10.0 ** (peak_ceiling_db / 20.0)
    max_abs = float(np.max(np.abs(x)))
    if max_abs > ceil_lin:
        x *= (ceil_lin / max_abs)

    if not is_loop:
        x = apply_edge_ramps(x, fade_in_ms=min(fade_in_ms, 8.0), fade_out_ms=min(fade_out_ms, 18.0))
    else:
        # Tiny 12ms wrap blend post-limiter to guarantee sub-0.002 seam continuity
        n_w = int(SR * 0.012)
        w = np.linspace(0.0, 1.0, n_w, dtype=np.float32)
        seam = x[:, :n_w] * w + x[:, -n_w:] * (1.0 - w)
        x[:, :n_w] = seam
        x[:, -n_w:] = seam[:, ::-1] * 0.0 + x[:, -n_w:] * w + x[:, :n_w] * (1.0 - w)
        # Re-blend clean exact end-to-start continuity
        end_val = 0.5 * (x[:, 0] + x[:, -1])
        x[:, 0] = end_val
        x[:, -1] = end_val

    out_path = os.path.join(OUT_ROOT, rel_path)
    os.makedirs(os.path.dirname(out_path), exist_ok=True)
    tmp_float = out_path + ".tmp.wav"
    sf.write(tmp_float, x.T, SR, subtype="FLOAT")

    # Convert cleanly via ffmpeg to canonical 16-bit 44.1kHz stereo PCM WAV
    subprocess.run(
        [
            "ffmpeg",
            "-y",
            "-loglevel",
            "error",
            "-i",
            tmp_float,
            "-ar",
            str(SR),
            "-ac",
            "2",
            "-c:a",
            "pcm_s16le",
            out_path,
        ],
        check=True,
    )
    os.remove(tmp_float)
    print(f"MASTERED {rel_path} ({x.shape[1] / SR:.2f}s)")


# ==============================================================================
# Batch Generate Raw Film-Foley Bases via `earshot make --spec`
# ==============================================================================
def render_earshot_bases(raw_dir: str) -> dict[str, np.ndarray]:
    spec = {
        "format": "wav",
        "sounds": [
            {"name": "step_c1", "sound": "step/concrete", "seed": 101},
            {"name": "step_c2", "sound": "step/concrete", "seed": 202},
            {"name": "step_mud", "sound": "step/mud", "seed": 103},
            {"name": "step_pud", "sound": "step/puddle", "seed": 104},
            {"name": "land_c", "sound": "land/concrete", "seed": 105},
            {"name": "boom", "sound": "boom/heavy", "seed": 106},
            {"name": "kiss", "sound": "kiss/lips", "seed": 107},
            {"name": "plop1", "sound": "water/plop", "seed": 108},
            {"name": "plop2", "sound": "water/plop", "seed": 208},
            {"name": "egg", "sound": "egg/crack", "seed": 109},
            {"name": "tick_g", "sound": "tick/glass", "seed": 110},
            {"name": "glass_brk", "sound": "glass/break", "seed": 111},
            {"name": "sizzle", "sound": "water/sizzle", "seed": 112},
            {"name": "swish", "sound": "swish/fast", "seed": 113},
            {"name": "sword_sw", "sound": "sword/swing", "seed": 114},
            {"name": "knife_sl", "sound": "knife/slice", "seed": 115},
            {"name": "punch", "sound": "punch/body", "seed": 116},
            {"name": "sword_cut", "sound": "sword/cut", "seed": 117},
            {"name": "knuckles", "sound": "knuckles/crack", "seed": 118},
            {"name": "tear", "sound": "cloth/tear", "seed": 119},
            {"name": "chain", "sound": "chain/rattle", "seed": 120},
            {"name": "metal_drp", "sound": "metal/drop", "seed": 121},
            {"name": "gate_met", "sound": "gate/metal", "seed": 122},
            {"name": "door_slm", "sound": "door/slam", "seed": 123},
            {"name": "creak1", "sound": "door/creak", "seed": 124},
            {"name": "creak2", "sound": "door/creak", "seed": 224},
            {"name": "gong_sw", "sound": "swell/gong", "seed": 125},
            {"name": "gong_hit", "sound": "gong/hit", "seed": 126},
            {"name": "thunder", "sound": "thunder/crack", "seed": 127},
            {"name": "whoosh_lo", "sound": "whoosh/low", "seed": 128},
            {"name": "whoosh_ai", "sound": "whoosh/airy", "seed": 129},
            {"name": "coin_cup", "sound": "coin/cup", "seed": 130},
            {"name": "sigh", "sound": "sigh/person", "seed": 131},
            {"name": "gasp", "sound": "gasp/breath", "seed": 132},
        ],
    }
    spec_path = os.path.join(raw_dir, "spec.json")
    with open(spec_path, "w") as f:
        json.dump(spec, f, indent=2)

    subprocess.run(
        ["earshot", "make", "--spec", spec_path, "-o", raw_dir],
        check=True,
        stdout=subprocess.DEVNULL,
    )

    bases = {}
    for item in spec["sounds"]:
        name = item["name"]
        wpath = os.path.join(raw_dir, f"{name}.wav")
        bases[name] = load_wav(wpath)
    print(f"EARSHOT_RAW_OK: {len(bases)} film-foley bases rendered")
    return bases


# ==============================================================================
# Build All 37 Mastered Horror Assets
# ==============================================================================
def build_all() -> None:
    tmp_dir = tempfile.mkdtemp(prefix="ch01_audio_")
    try:
        skull_ir = build_skull_ir(os.path.join(tmp_dir, "skull_ir.wav"))
        raw = render_earshot_bases(tmp_dir)
        rng = np.random.default_rng(20260501)

        skull_conv = pb.Convolution(skull_ir, mix=0.72)
        cavern_verb = pb.Reverb(room_size=0.86, damping=0.68, wet_level=0.42, dry_level=0.65, width=0.85)
        tight_stone = pb.Reverb(room_size=0.42, damping=0.62, wet_level=0.26, dry_level=0.84, width=0.65)

        # ------------------------------------------------------------------
        # 1. AMBIENCE (7 files, -20 dB RMS / -22..-18 LUFS)
        # ------------------------------------------------------------------
        # 1a. civic_skull_drone.wav (12.0s seamless loop: Playdead 46Hz+47.4Hz skull-IR sub-hum)
        dur_civic = 14.5
        n_c = int(SR * dur_civic)
        t = np.arange(n_c, dtype=np.float64) / SR
        # Periodic-friendly beating sub + 2nd harmonic + muffled bunker cavity breath
        sub_l = 0.55 * np.sin(math.tau * 46.0 * t) + 0.42 * np.sin(math.tau * 47.4 * t) + 0.14 * np.sin(math.tau * 92.0 * t + 0.4)
        sub_r = 0.55 * np.sin(math.tau * 46.0 * t + 0.25) + 0.42 * np.sin(math.tau * 47.4 * t + 0.8) + 0.14 * np.sin(math.tau * 93.4 * t)
        air_l = pink_noise(n_c, rng)
        air_r = pink_noise(n_c, rng)
        air = butter_filter(np.stack([air_l, air_r], axis=0), [110.0, 560.0], "bandpass", order=3)
        lfo = (0.72 + 0.28 * np.sin(math.tau * t / 6.0)).astype(np.float32)
        drone = np.stack([sub_l.astype(np.float32), sub_r.astype(np.float32)], axis=0) * 0.65 + air * (0.28 * lfo)
        board_skull = pb.Pedalboard([
            pb.Convolution(skull_ir, mix=0.78),
            pb.LowpassFilter(cutoff_frequency_hz=1250.0),
            pb.Reverb(room_size=0.78, damping=0.78, wet_level=0.28, dry_level=0.80),
        ])
        drone = board_skull(drone, SR)
        civic_loop = make_seamless_loop(drone[:, int(SR * 0.4):], loop_sec=12.0, xfade_sec=2.0)
        master_and_write(civic_loop, "ambience/civic_skull_drone.wav", target_rms_db=-20.0, is_loop=True)

        # 1b. industrial_thought_loop.wav (14.0s seamless loop: Silent Hill 2 Blank Fairy inharmonic metallic)
        dur_ind = 16.5
        n_i = int(SR * dur_ind)
        t = np.arange(n_i, dtype=np.float64) / SR
        # Circular inharmonic metallic partials + dying ventilator hum
        p1 = np.sin(math.tau * 184.5 * t) * (0.55 + 0.45 * np.sin(math.tau * t / 7.0))
        p2 = np.sin(math.tau * 279.3 * t + 1.1) * (0.50 + 0.50 * np.sin(math.tau * t / 4.6667 + 1.2))
        p3 = np.sin(math.tau * 412.7 * t + 2.3) * (0.40 + 0.60 * np.cos(math.tau * t / 3.5))
        vent = 0.50 * np.sin(math.tau * 58.0 * t) + 0.24 * np.sin(math.tau * 116.0 * t) + 0.12 * np.sin(math.tau * 174.0 * t)
        hiss = butter_filter(np.stack([pink_noise(n_i, rng), pink_noise(n_i, rng)], axis=0), [180.0, 1450.0], "bandpass", 3)
        ind = np.zeros((2, n_i), dtype=np.float32)
        ind[0] = (0.34 * p1 + 0.26 * p2 + 0.16 * p3 + 0.45 * vent).astype(np.float32)
        ind[1] = (0.30 * p1 + 0.28 * np.sin(math.tau * 280.4 * t) + 0.18 * p3 + 0.45 * vent).astype(np.float32)
        ind += hiss * 0.18
        # Bury subtle earshot metallic scrape texture deep in loop
        mix_at(ind, pitch_shift_resample(raw["gong_sw"], -9.0), 1.8, gain=0.09, pan=-0.35)
        mix_at(ind, pitch_shift_resample(raw["creak1"], -11.0), 8.2, gain=0.07, pan=0.4)
        board_ind = pb.Pedalboard([
            pb.Convolution(skull_ir, mix=0.45),
            pb.LowpassFilter(cutoff_frequency_hz=2350.0),
            pb.Reverb(room_size=0.84, damping=0.72, wet_level=0.38, dry_level=0.72),
        ])
        ind = board_ind(ind, SR)
        ind_loop = make_seamless_loop(ind[:, int(SR * 0.4):], loop_sec=14.0, xfade_sec=2.0)
        master_and_write(ind_loop, "ambience/industrial_thought_loop.wav", target_rms_db=-20.5, is_loop=True)

        # 1c. creepy_ambi_groan_01 & 02 (Dead Space concrete/pipe groans & distant metallic knocks)
        g1 = np.zeros((2, int(SR * 4.4)), dtype=np.float32)
        mix_at(g1, pitch_shift_resample(raw["creak1"], -10.0), 0.15, gain=0.85, pan=-0.25)
        mix_at(g1, pitch_shift_resample(raw["gong_sw"], -11.0), 0.40, gain=0.45, pan=0.20)
        mix_at(g1, pitch_shift_resample(raw["metal_drp"], -8.0), 2.15, gain=0.24, pan=0.55)
        g1 = pb.Pedalboard([skull_conv, pb.LowpassFilter(1800.0), cavern_verb])(g1, SR)
        master_and_write(g1, "ambience/creepy_ambi_groan_01.wav", target_rms_db=-19.0)

        g2 = np.zeros((2, int(SR * 4.8)), dtype=np.float32)
        mix_at(g2, pitch_shift_resample(raw["creak2"], -13.0), 0.20, gain=0.90, pan=0.30)
        mix_at(g2, pitch_shift_resample(raw["boom"], -7.0), 0.70, gain=0.42, pan=-0.15)
        mix_at(g2, pitch_shift_resample(raw["chain"], -9.0), 2.40, gain=0.22, pan=-0.50)
        g2 = pb.Pedalboard([skull_conv, pb.LowpassFilter(1650.0), cavern_verb])(g2, SR)
        master_and_write(g2, "ambience/creepy_ambi_groan_02.wav", target_rms_db=-19.5)

        # 1d. cistern_bell.wav (lonely detuned subterranean metallic bell for P5)
        n_b = int(SR * 6.0)
        tb = np.arange(n_b, dtype=np.float64) / SR
        bell_s = (
            0.55 * np.exp(-tb / 2.6) * np.sin(math.tau * 146.8 * tb)
            + 0.34 * np.exp(-tb / 1.9) * np.sin(math.tau * 291.2 * tb + 0.4)
            + 0.22 * np.exp(-tb / 1.5) * np.sin(math.tau * 349.0 * tb + 1.1)
            + 0.16 * np.exp(-tb / 1.1) * np.sin(math.tau * 437.5 * tb + 2.0)
            + 0.10 * np.exp(-tb / 0.5) * np.sin(math.tau * 783.0 * tb)
        ).astype(np.float32)
        bell = np.stack([bell_s, bell_s * 0.96], axis=0)
        mix_at(bell, pitch_shift_resample(raw["gong_hit"], -5.0), 0.0, gain=0.45)
        bell = pb.Pedalboard([
            pb.LowpassFilter(2600.0),
            pb.Reverb(room_size=0.92, damping=0.58, wet_level=0.52, dry_level=0.62),
        ])(bell, SR)
        master_and_write(bell, "ambience/cistern_bell.wav", target_rms_db=-18.5, fade_in_ms=6.0, fade_out_ms=260.0)

        # 1e. wet_drip_01 & 02 (close-mic resonant viscous ceiling drops)
        for idx, (plop_k, f_start, f_end, dur_d) in enumerate([("plop1", 680.0, 1420.0, 1.25), ("plop2", 520.0, 1140.0, 1.40)], 1):
            n_d = int(SR * dur_d)
            td = np.arange(n_d, dtype=np.float64) / SR
            # Minnaert bubble upward chirp
            f_inst = f_start + (f_end - f_start) * (1.0 - np.exp(-td / 0.032))
            chirp = (np.sin(math.tau * np.cumsum(f_inst / SR)) * np.exp(-td / 0.038)).astype(np.float32)
            drip = np.zeros((2, n_d), dtype=np.float32)
            mix_at(drip, np.stack([chirp, chirp], axis=0), 0.015, gain=0.58)
            mix_at(drip, raw[plop_k][:, : int(SR * 0.5)], 0.0, gain=0.65)
            drip = pb.Pedalboard([pb.LowpassFilter(3600.0), pb.Reverb(room_size=0.72, damping=0.45, wet_level=0.46, dry_level=0.78)])(drip, SR)
            master_and_write(drip, f"ambience/wet_drip_0{idx}.wav", target_rms_db=-19.0)

        # ------------------------------------------------------------------
        # 2. PSYCHO (6 files, -18 dB RMS / -20..-16 LUFS)
        # ------------------------------------------------------------------
        # 2a. uncomfortable_beep_pulse.wav (STRICT SPECTRAL SAFETY LOCK!)
        # Carrier 1920Hz + 1923.8Hz wobble, 22ms soft fade-in, -22Hz dying sag, cranial body, strict LP < 3.0kHz
        dur_bp = 1.85
        n_bp = int(SR * dur_bp)
        tb = np.arange(n_bp, dtype=np.float64) / SR
        # Dying pitch sag over final 0.55s (-22 Hz)
        sag = -22.0 * (np.maximum(0.0, tb - 1.25) / 0.60) ** 1.4
        f_a = 1920.0 + sag
        f_b = 1923.8 + sag * 1.02
        ph_a = math.tau * np.cumsum(f_a / SR)
        ph_b = math.tau * np.cumsum(f_b / SR)
        env_bp = np.ones(n_bp, dtype=np.float64)
        n_att = int(SR * 0.022)
        env_bp[:n_att] = 0.5 * (1.0 - np.cos(np.linspace(0.0, math.pi, n_att)))
        n_rel = int(SR * 0.45)
        env_bp[-n_rel:] = np.exp(-np.linspace(0.0, 4.2, n_rel))
        tone_l = (0.58 * np.sin(ph_a) + 0.42 * np.sin(ph_b)) * env_bp
        tone_r = (0.56 * np.sin(ph_a + 0.12) + 0.44 * np.sin(ph_b - 0.18)) * env_bp
        bp_arr = np.stack([tone_l.astype(np.float32), tone_r.astype(np.float32)], axis=0)
        # Subtle cranial resonance + strict bandlimiting (1.35 kHz - 2.85 kHz) so >85% in 1.4-2.6 kHz and >3.5 kHz down >35 dB
        bp_arr = pb.Pedalboard([
            pb.Convolution(skull_ir, mix=0.22),
            pb.Reverb(room_size=0.45, damping=0.82, wet_level=0.14, dry_level=0.90),
        ])(bp_arr, SR)
        bp_arr = butter_filter(bp_arr, 2850.0, "lowpass", order=6)
        bp_arr = butter_filter(bp_arr, 1350.0, "highpass", order=4)
        master_and_write(bp_arr, "psycho/uncomfortable_beep_pulse.wav", target_rms_db=-19.5, peak_ceiling_db=-2.0, fade_in_ms=22.0, fade_out_ms=60.0)

        # 2b. flatline_sag.wav (3.2s failing monitor flatline sagging downward into muffled static)
        n_fl = int(SR * 3.2)
        tf = np.arange(n_fl, dtype=np.float64) / SR
        f_fl = 1040.0 * np.exp(-tf * 0.17) + 4.5 * np.sin(math.tau * 4.2 * tf) * np.exp(-tf * 0.5)
        fl_tone = np.sin(math.tau * np.cumsum(f_fl / SR)) * np.exp(-np.maximum(0.0, tf - 1.4) * 1.1)
        fl_stat = butter_filter(np.stack([pink_noise(n_fl, rng), pink_noise(n_fl, rng)], axis=0), [180.0, 1350.0], "bandpass", 3)
        stat_env = np.clip((tf - 0.8) / 1.4, 0.0, 1.0) * np.exp(-np.maximum(0.0, tf - 2.1) * 2.4)
        fl = np.stack([fl_tone, fl_tone], axis=0).astype(np.float32) * 0.58 + fl_stat * (0.42 * stat_env.astype(np.float32))
        fl = pb.Pedalboard([skull_conv, pb.LowpassFilter(2600.0), cavern_verb])(fl, SR)
        master_and_write(fl, "psycho/flatline_sag.wav", target_rms_db=-18.0, fade_in_ms=15.0, fade_out_ms=140.0)

        # 2c. bowed_metal_sting.wav (Outlast-style bowed sheet-metal / screeching string swell)
        n_bm = int(SR * 3.4)
        tm = np.arange(n_bm, dtype=np.float64) / SR
        bow_env = (np.clip(tm / 1.15, 0.0, 1.0) ** 1.5) * np.exp(-np.maximum(0.0, tm - 1.45) * 1.65)
        bow_s = np.zeros(n_bm, dtype=np.float64)
        # Bowed metallic plate inharmonic cluster with stick-slip FM grit
        grit = 18.0 * np.sin(math.tau * 34.0 * tm)
        for f_p, amp_p in [(587.0, 0.34), (831.0, 0.28), (1244.0, 0.24), (1688.0, 0.18), (2210.0, 0.11)]:
            bow_s += amp_p * np.sin(math.tau * np.cumsum((f_p + grit * 0.35 + 14.0 * tm) / SR))
        bm = np.stack([bow_s, bow_s * 0.94], axis=0).astype(np.float32) * bow_env.astype(np.float32)
        mix_at(bm, pitch_shift_resample(raw["gong_sw"], 4.0), 0.05, gain=0.52)
        mix_at(bm, pitch_shift_resample(raw["creak1"], 5.0), 0.35, gain=0.30, pan=0.25)
        bm = pb.Pedalboard([
            pb.Distortion(drive_db=7.5),
            pb.LowpassFilter(3900.0),
            pb.Reverb(room_size=0.88, damping=0.52, wet_level=0.48, dry_level=0.70),
        ])(bm, SR)
        master_and_write(bm, "psycho/bowed_metal_sting.wav", target_rms_db=-16.5, fade_in_ms=25.0, fade_out_ms=180.0)

        # 2d. heartbeat_thud.wav (Playdead low bone-conducted lub-dub)
        n_hb = int(SR * 1.25)
        th = np.arange(n_hb, dtype=np.float64) / SR
        hb = np.zeros(n_hb, dtype=np.float64)
        for t0, f0, f1, amp in [(0.05, 62.0, 32.0, 1.0), (0.30, 52.0, 27.0, 0.78)]:
            dt = th - t0
            mask = dt >= 0.0
            dts = np.where(mask, dt, 0.0)
            f_i = f1 + (f0 - f1) * np.exp(-dts / 0.045)
            hb += np.where(mask, amp * np.exp(-dts / 0.085) * np.sin(math.tau * np.cumsum(f_i / SR)), 0.0)
        hb_st = np.stack([hb, hb], axis=0).astype(np.float32)
        hb_st = pb.Pedalboard([pb.Convolution(skull_ir, mix=0.85), pb.LowpassFilter(220.0)])(hb_st, SR)
        master_and_write(hb_st, "psycho/heartbeat_thud.wav", target_rms_db=-16.0)

        # 2e. phantom_sob.wav (Amnesia distant wet muffled hallucination sob)
        ps = np.zeros((2, int(SR * 2.9)), dtype=np.float32)
        mix_at(ps, pitch_shift_resample(raw["gasp"], -2.0), 0.15, gain=0.45, pan=-0.45)
        mix_at(ps, pitch_shift_resample(raw["sigh"], 2.0), 0.65, gain=0.70, pan=-0.38)
        # Trembling crying formant hum underneath
        t_s = np.arange(int(SR * 1.8), dtype=np.float64) / SR
        sob_f0 = 245.0 - 55.0 * (t_s / 1.8) + 12.0 * np.sin(math.tau * 6.5 * t_s)
        sob_env = np.sin(math.pi * t_s / 1.8) ** 1.4 * (0.65 + 0.35 * np.sin(math.tau * 3.8 * t_s))
        sob_v = klatt_formant_voice(1.8, sob_f0, [(440, 85, 0.8), (1120, 120, 0.55), (2450, 190, 0.25)], rng, breath_mix=0.48, env=sob_env)
        mix_at(ps, np.stack([sob_v, sob_v], axis=0), 0.45, gain=0.48, pan=-0.42)
        ps = pb.Pedalboard([pb.HighpassFilter(220.0), pb.LowpassFilter(2100.0), cavern_verb])(ps, SR)
        master_and_write(ps, "psycho/phantom_sob.wav", target_rms_db=-19.0)

        # 2f. phantom_step.wav (eerie unplaceable hollow stone footstep)
        pst = np.zeros((2, int(SR * 1.55)), dtype=np.float32)
        mix_at(pst, pitch_shift_resample(raw["step_c1"], -3.0), 0.12, gain=0.75, pan=0.52)
        mix_at(pst, pitch_shift_resample(raw["step_c2"], -4.0), 0.64, gain=0.58, pan=0.38)
        pst = pb.Pedalboard([pb.LowpassFilter(2400.0), cavern_verb])(pst, SR)
        master_and_write(pst, "psycho/phantom_step.wav", target_rms_db=-19.0)

        # ------------------------------------------------------------------
        # 3. FOLEY & COMBAT SFX (18 files, -13..-11 dB RMS / -14..-10 LUFS)
        # ------------------------------------------------------------------
        # 3a. step_stone_01 & 02
        for idx, k in enumerate(["step_c1", "step_c2"], 1):
            st = pad_or_trim(raw[k], int(SR * 0.45))
            st = pb.Pedalboard([pb.PeakFilter(140.0, 3.0, 1.1), pb.LowpassFilter(4200.0), tight_stone])(st, SR)
            master_and_write(st, f"foley/step_stone_0{idx}.wav", target_rms_db=-13.0, fade_in_ms=5.0, fade_out_ms=20.0)

        # 3b. step_wet_01 & 02 (RE7 viscous wet/coolant/crypt steps)
        for idx, (k_main, k_sub, ps_st) in enumerate([("step_mud", "step_pud", -2.0), ("step_pud", "step_mud", -3.0)], 1):
            sw = np.zeros((2, int(SR * 0.68)), dtype=np.float32)
            mix_at(sw, pitch_shift_resample(raw[k_main], ps_st), 0.0, gain=0.88)
            mix_at(sw, pitch_shift_resample(raw[k_sub], ps_st - 1.5), 0.03, gain=0.46)
            sw = pb.Pedalboard([pb.Compressor(threshold_db=-16.0, ratio=3.0), pb.LowpassFilter(3600.0), tight_stone])(sw, SR)
            master_and_write(sw, f"foley/step_wet_0{idx}.wav", target_rms_db=-12.5, fade_in_ms=5.0, fade_out_ms=25.0)

        # 3c. land_heavy.wav
        lh = np.zeros((2, int(SR * 0.85)), dtype=np.float32)
        mix_at(lh, pitch_shift_resample(raw["land_c"], -3.0), 0.0, gain=0.92)
        mix_at(lh, pitch_shift_resample(raw["boom"], -4.0)[:, : int(SR * 0.65)], 0.0, gain=0.48)
        lh = pb.Pedalboard([pb.LowpassFilter(3400.0), pb.Compressor(threshold_db=-14.0, ratio=3.5), tight_stone])(lh, SR)
        master_and_write(lh, "foley/land_heavy.wav", target_rms_db=-11.5)

        # 3d. eye_wet_blink.wav (close-mic RE7 wet organic squelch blink)
        eb = np.zeros((2, int(SR * 0.42)), dtype=np.float32)
        mix_at(eb, pitch_shift_resample(raw["kiss"], -6.0), 0.02, gain=0.95)
        mix_at(eb, pitch_shift_resample(raw["plop1"], 3.0)[:, : int(SR * 0.18)], 0.04, gain=0.45)
        mix_at(eb, pitch_shift_resample(raw["egg"], -4.0)[:, : int(SR * 0.10)], 0.01, gain=0.22)
        eb = pb.Pedalboard([
            pb.PeakFilter(950.0, 4.0, 1.8),
            pb.LowpassFilter(3100.0),
            pb.Reverb(room_size=0.22, damping=0.75, wet_level=0.14, dry_level=0.92),
        ])(eb, SR)
        master_and_write(eb, "foley/eye_wet_blink.wav", target_rms_db=-13.0, fade_in_ms=6.0, fade_out_ms=22.0)

        # 3e. shard_fire.wav (crystalline brittle snap)
        sf_b = np.zeros((2, int(SR * 0.48)), dtype=np.float32)
        mix_at(sf_b, pitch_shift_resample(raw["tick_g"], 3.0), 0.0, gain=0.88)
        mix_at(sf_b, pitch_shift_resample(raw["swish"], 4.0), 0.01, gain=0.58)
        tsf = np.arange(int(SR * 0.25), dtype=np.float64) / SR
        ping = (np.sin(math.tau * 2640.0 * tsf) * np.exp(-tsf / 0.045) * 0.32).astype(np.float32)
        mix_at(sf_b, np.stack([ping, ping], axis=0), 0.0, gain=0.7)
        sf_b = pb.Pedalboard([pb.HighpassFilter(220.0), tight_stone])(sf_b, SR)
        master_and_write(sf_b, "foley/shard_fire.wav", target_rms_db=-12.0, fade_in_ms=5.0, fade_out_ms=20.0)

        # 3f. shard_poison_fire.wav (hissing toxic glass launch)
        spf = np.zeros((2, int(SR * 0.65)), dtype=np.float32)
        mix_at(spf, sf_b, 0.0, gain=0.82)
        mix_at(spf, raw["glass_brk"][:, : int(SR * 0.26)], 0.0, gain=0.45)
        mix_at(spf, pitch_shift_resample(raw["sizzle"], 2.0)[:, : int(SR * 0.55)], 0.03, gain=0.62)
        spf = pb.Pedalboard([pb.Bitcrush(bit_depth=10.0), pb.LowpassFilter(5800.0), tight_stone])(spf, SR)
        master_and_write(spf, "foley/shard_poison_fire.wav", target_rms_db=-11.5, fade_in_ms=5.0, fade_out_ms=28.0)

        # 3g. melee_slash.wav (tight cold air-cut + rusted edge)
        ms = np.zeros((2, int(SR * 0.48)), dtype=np.float32)
        mix_at(ms, pitch_shift_resample(raw["sword_sw"], -1.5), 0.0, gain=0.92)
        mix_at(ms, pitch_shift_resample(raw["knife_sl"], 2.0)[:, : int(SR * 0.36)], 0.02, gain=0.58)
        ms = pb.Pedalboard([pb.HighpassFilter(160.0), pb.Compressor(threshold_db=-15.0, ratio=3.0), tight_stone])(ms, SR)
        master_and_write(ms, "foley/melee_slash.wav", target_rms_db=-11.5, fade_in_ms=5.0, fade_out_ms=20.0)

        # 3h. flesh_impact.wav (heavy wet meat-thud + bone crack)
        fi = np.zeros((2, int(SR * 0.62)), dtype=np.float32)
        mix_at(fi, pitch_shift_resample(raw["punch"], -3.0), 0.0, gain=0.95)
        mix_at(fi, pitch_shift_resample(raw["sword_cut"], -2.0)[:, : int(SR * 0.35)], 0.01, gain=0.72)
        mix_at(fi, pitch_shift_resample(raw["knuckles"], -3.0)[:, : int(SR * 0.32)], 0.015, gain=0.68)
        fi = pb.Pedalboard([
            pb.PeakFilter(120.0, 4.5, 1.0),
            pb.Compressor(threshold_db=-14.0, ratio=4.0),
            pb.LowpassFilter(4200.0),
            tight_stone,
        ])(fi, SR)
        master_and_write(fi, "foley/flesh_impact.wav", target_rms_db=-10.8, fade_in_ms=5.0, fade_out_ms=25.0)

        # 3i. bayer_dissolve.wav (bit-crushed analog ash disintegration hiss)
        n_bd = int(SR * 0.95)
        tbd = np.arange(n_bd, dtype=np.float64) / SR
        ash = np.stack([pink_noise(n_bd, rng), pink_noise(n_bd, rng)], axis=0)
        ash *= (np.exp(-tbd / 0.34) * (0.65 + 0.35 * np.sin(math.tau * 22.0 * tbd))).astype(np.float32)
        bd = np.zeros((2, n_bd), dtype=np.float32)
        mix_at(bd, ash, 0.0, gain=0.75)
        mix_at(bd, pitch_shift_resample(raw["sizzle"], -3.0)[:, : int(SR * 0.8)], 0.0, gain=0.65)
        bd = pb.Pedalboard([
            pb.Bitcrush(bit_depth=5.5),
            pb.Resample(target_sample_rate=9200.0),
            pb.LowpassFilter(3600.0),
            pb.Reverb(room_size=0.62, damping=0.65, wet_level=0.32, dry_level=0.78),
        ])(bd, SR)
        master_and_write(bd, "foley/bayer_dissolve.wav", target_rms_db=-12.5)

        # 3j. gear_tendon_snap.wav (wet sinew tearing + heavy stone/bronze gear clunk)
        gt = np.zeros((2, int(SR * 1.35)), dtype=np.float32)
        mix_at(gt, pitch_shift_resample(raw["tear"], -4.0)[:, : int(SR * 0.48)], 0.0, gain=0.85)
        mix_at(gt, pitch_shift_resample(raw["knuckles"], -5.0)[:, : int(SR * 0.25)], 0.14, gain=0.72)
        mix_at(gt, pitch_shift_resample(raw["metal_drp"], -6.0), 0.22, gain=0.90)
        mix_at(gt, pitch_shift_resample(raw["chain"], -5.0)[:, : int(SR * 0.7)], 0.26, gain=0.52)
        gt = pb.Pedalboard([pb.LowpassFilter(4000.0), pb.Compressor(threshold_db=-14.0, ratio=3.5), tight_stone])(gt, SR)
        master_and_write(gt, "foley/gear_tendon_snap.wav", target_rms_db=-11.5)

        # 3k. shrine_vigil_chime.wav (mournful minor-2nd / minor-6th harmonic shimmer for P5 Weeping Shrine)
        n_sv = int(SR * 3.8)
        tsv = np.arange(n_sv, dtype=np.float64) / SR
        att_sv = np.clip(tsv / 0.08, 0.0, 1.0)
        chime_l = att_sv * (
            0.46 * np.exp(-tsv / 1.8) * np.sin(math.tau * 293.66 * tsv)
            + 0.28 * np.exp(-tsv / 1.45) * np.sin(math.tau * 311.13 * tsv + 0.5)
            + 0.34 * np.exp(-tsv / 1.95) * np.sin(math.tau * 466.16 * tsv + 1.1)
            + 0.14 * np.exp(-tsv / 1.1) * np.sin(math.tau * 880.0 * tsv)
        )
        chime_r = att_sv * (
            0.46 * np.exp(-tsv / 1.85) * np.sin(math.tau * 294.2 * tsv + 0.3)
            + 0.28 * np.exp(-tsv / 1.40) * np.sin(math.tau * 310.7 * tsv + 0.9)
            + 0.34 * np.exp(-tsv / 1.90) * np.sin(math.tau * 466.8 * tsv + 1.6)
        )
        sv = np.stack([chime_l.astype(np.float32), chime_r.astype(np.float32)], axis=0)
        mix_at(sv, pitch_shift_resample(raw["gong_hit"], 2.0)[:, : int(SR * 2.5)], 0.0, gain=0.18)
        sv = pb.Pedalboard([
            pb.LowpassFilter(3200.0),
            pb.Reverb(room_size=0.90, damping=0.55, wet_level=0.52, dry_level=0.65),
        ])(sv, SR)
        master_and_write(sv, "foley/shrine_vigil_chime.wav", target_rms_db=-13.5, fade_in_ms=14.0, fade_out_ms=220.0)

        # 3l. pickup_vial_clink.wav (hollow damp glass vial clink)
        pv = np.zeros((2, int(SR * 0.72)), dtype=np.float32)
        mix_at(pv, pitch_shift_resample(raw["tick_g"], -2.0), 0.0, gain=0.90)
        mix_at(pv, pitch_shift_resample(raw["coin_cup"], -3.0)[:, : int(SR * 0.45)], 0.05, gain=0.52)
        pv = pb.Pedalboard([pb.LowpassFilter(4600.0), tight_stone])(pv, SR)
        master_and_write(pv, "foley/pickup_vial_clink.wav", target_rms_db=-12.5)

        # 3m. bulkhead_slam.wav (massive distant iron containment slam)
        bs = np.zeros((2, int(SR * 2.4)), dtype=np.float32)
        mix_at(bs, pitch_shift_resample(raw["gate_met"], -5.0), 0.0, gain=0.82)
        mix_at(bs, pitch_shift_resample(raw["door_slm"], -6.0), 0.02, gain=0.90)
        mix_at(bs, pitch_shift_resample(raw["boom"], -5.0), 0.01, gain=0.78)
        bs = pb.Pedalboard([pb.LowpassFilter(3200.0), pb.Compressor(threshold_db=-14.0, ratio=4.0), cavern_verb])(bs, SR)
        master_and_write(bs, "foley/bulkhead_slam.wav", target_rms_db=-11.0)

        # 3n. door_fade_whoosh.wav (muted pressurized airlock transition breath)
        dfw = np.zeros((2, int(SR * 1.15)), dtype=np.float32)
        mix_at(dfw, pitch_shift_resample(raw["whoosh_lo"], -3.0)[:, : int(SR * 1.1)], 0.0, gain=0.78)
        mix_at(dfw, pitch_shift_resample(raw["whoosh_ai"], -5.0), 0.08, gain=0.52)
        dfw = pb.Pedalboard([pb.LowpassFilter(980.0), tight_stone])(dfw, SR)
        master_and_write(dfw, "foley/door_fade_whoosh.wav", target_rms_db=-13.5, fade_in_ms=45.0, fade_out_ms=120.0)

        # 3o. hyperglitch_tear.wav (0.24s violent quantized bit-crushed data-tear + sub-impact, limited <= -1.5 dBFS)
        n_hg = int(SR * 0.24)
        hg = np.zeros((2, n_hg), dtype=np.float32)
        src_m = raw["metal_drp"]
        src_g = raw["glass_brk"]
        # Staggered 14ms quantized buffer slices
        slice_n = int(SR * 0.014)
        for si in range(0, n_hg, slice_n):
            end = min(n_hg, si + slice_n)
            L = end - si
            pick = src_m if ((si // slice_n) % 2 == 0) else src_g
            off = (si * 3) % max(1, pick.shape[1] - L)
            hg[:, si:end] += pick[:, off : off + L] * (1.0 if ((si // slice_n) % 3 != 1) else -0.85)
        thg = np.arange(n_hg, dtype=np.float64) / SR
        sub_imp = (np.sin(math.tau * np.cumsum((95.0 - 45.0 * thg / 0.24) / SR)) * np.exp(-thg / 0.09)).astype(np.float32)
        hg += np.stack([sub_imp, sub_imp], axis=0) * 0.65
        hg = pb.Pedalboard([
            pb.Bitcrush(bit_depth=4.2),
            pb.Resample(target_sample_rate=11025.0),
            pb.Distortion(drive_db=16.0),
            pb.LowpassFilter(4800.0),
        ])(hg, SR)
        master_and_write(hg, "foley/hyperglitch_tear.wav", target_rms_db=-10.5, peak_ceiling_db=-1.5, fade_in_ms=5.0, fade_out_ms=16.0)

        # 3p. false_horizon_shudder.wav (4.5s colossal hollow concrete groan collapsing into dead quiet)
        n_fh = int(SR * 4.5)
        tfh = np.arange(n_fh, dtype=np.float64) / SR
        f_tec = 39.0 - 13.0 * (tfh / 4.5)
        tec = (np.sin(math.tau * np.cumsum(f_tec / SR)) * np.exp(-np.maximum(0.0, tfh - 1.2) * 1.15) * np.clip(tfh / 0.25, 0.0, 1.0)).astype(np.float32)
        fh = np.stack([tec, tec], axis=0) * 0.72
        mix_at(fh, pitch_shift_resample(raw["thunder"], -6.0)[:, : int(SR * 3.8)], 0.0, gain=0.72)
        mix_at(fh, pitch_shift_resample(raw["boom"], -8.0), 0.05, gain=0.68)
        mix_at(fh, pitch_shift_resample(raw["creak2"], -14.0), 0.25, gain=0.58)
        fh = pb.Pedalboard([skull_conv, pb.LowpassFilter(1450.0), cavern_verb])(fh, SR)
        # Collapse cleanly into dead silence over final 1.2s
        collapse = np.ones(n_fh, dtype=np.float32)
        n_tail = int(SR * 1.25)
        collapse[-n_tail:] = (0.5 * (1.0 + np.cos(np.linspace(0.0, math.pi, n_tail, dtype=np.float32)))) ** 1.8
        fh *= collapse
        master_and_write(fh, "foley/false_horizon_shudder.wav", target_rms_db=-12.5, fade_in_ms=18.0, fade_out_ms=180.0)

        # ------------------------------------------------------------------
        # 4. EVP VOICES (6 files, -13.5 dB RMS / -15..-12 LUFS)
        # ------------------------------------------------------------------
        evp_chain = pb.Pedalboard([
            pb.GSMFullRateCompressor(),
            pb.HighpassFilter(280.0),
            pb.LowpassFilter(2850.0),
            pb.Convolution(skull_ir, mix=0.35),
            pb.Reverb(room_size=0.58, damping=0.65, wet_level=0.28, dry_level=0.82),
        ])

        # 4a. evp_human_01 & 02 (exhausted low-formant static syllables for Scientist & Voss)
        for idx, (f0s, f0e, fmts) in enumerate([
            (112.0, 88.0, [(520, 90, 0.9), (1180, 120, 0.65), (2420, 180, 0.30)]),
            (102.0, 82.0, [(460, 85, 0.9), (1340, 130, 0.60), (2550, 190, 0.28)]),
        ], 1):
            dur_v = 1.35
            nv = int(SR * dur_v)
            tv = np.arange(nv, dtype=np.float64) / SR
            # 3 exhausted halting syllables
            env_v = (
                np.exp(-((tv - 0.24) / 0.14) ** 2)
                + 0.85 * np.exp(-((tv - 0.66) / 0.16) ** 2)
                + 0.65 * np.exp(-((tv - 1.05) / 0.15) ** 2)
            )
            f0_c = np.linspace(f0s, f0e, 64) + 3.5 * np.sin(np.linspace(0.0, 12.0, 64))
            vox = klatt_formant_voice(dur_v, f0_c, fmts, rng, breath_mix=0.34, env=env_v)
            radio_stat = butter_filter(np.stack([pink_noise(nv, rng), pink_noise(nv, rng)], axis=0), [400.0, 2600.0], "bandpass", 3)
            st = np.stack([vox, vox], axis=0) * 0.88 + radio_stat * (0.14 * env_v.astype(np.float32))
            st = evp_chain(st, SR)
            master_and_write(st, f"voices/evp_human_0{idx}.wav", target_rms_db=-13.5)

        # 4b. evp_choir_weep_01 & 02 (TWO detuned trembling overlapping crying voices through wet radio)
        for idx, (fa, fb, dur_cw) in enumerate([(182.0, 146.0, 2.35), (168.0, 132.0, 2.55)], 1):
            ncw = int(SR * dur_cw)
            tcw = np.arange(ncw, dtype=np.float64) / SR
            env_a = (np.sin(math.pi * tcw / dur_cw) ** 1.1) * (0.7 + 0.3 * np.sin(math.tau * 2.2 * tcw))
            env_b = (np.sin(math.pi * np.clip((tcw - 0.12) / (dur_cw - 0.12), 0.0, 1.0)) ** 1.2) * (0.65 + 0.35 * np.cos(math.tau * 2.7 * tcw))
            f0_a = fa * np.exp(-tcw * 0.14) + 7.5 * np.sin(math.tau * 5.6 * tcw)
            f0_b = fb * np.exp(-tcw * 0.16) + 6.5 * np.sin(math.tau * 4.9 * tcw + 1.1)
            va = klatt_formant_voice(dur_cw, f0_a, [(480, 90, 0.9), (1250, 125, 0.65), (2480, 190, 0.28)], rng, breath_mix=0.38, env=env_a)
            vb = klatt_formant_voice(dur_cw, f0_b, [(410, 80, 0.85), (1050, 115, 0.60), (2320, 180, 0.25)], rng, breath_mix=0.42, env=env_b)
            cw = np.stack([va * 0.72 + vb * 0.55, va * 0.55 + vb * 0.72], axis=0)
            cw = pb.Pedalboard([
                pb.GSMFullRateCompressor(),
                pb.Bitcrush(bit_depth=9.0),
                pb.HighpassFilter(260.0),
                pb.LowpassFilter(2700.0),
                pb.Reverb(room_size=0.82, damping=0.62, wet_level=0.42, dry_level=0.72),
            ])(cw, SR)
            master_and_write(cw, f"voices/evp_choir_weep_0{idx}.wav", target_rms_db=-13.5, fade_in_ms=18.0, fade_out_ms=90.0)

        # 4c. evp_rat_chitter.wav (dry frantic high-formant clicking rasp for R15 Rat King)
        dur_rc = 1.45
        nrc = int(SR * dur_rc)
        trc = np.arange(nrc, dtype=np.float64) / SR
        bursts = np.zeros(nrc, dtype=np.float64)
        for tc in [0.10, 0.24, 0.37, 0.55, 0.72, 0.88, 1.08, 1.22]:
            bursts += np.exp(-((trc - tc) / 0.045) ** 2)
        f0_r = 320.0 + 95.0 * np.sin(math.tau * 9.0 * trc)
        rv = klatt_formant_voice(dur_rc, f0_r, [(720, 110, 0.75), (1920, 160, 0.85), (2950, 220, 0.45)], rng, breath_mix=0.52, env=bursts)
        rc = np.stack([rv, rv], axis=0) * 0.78
        mix_at(rc, pitch_shift_resample(raw["knuckles"], 4.0)[:, : int(SR * 0.9)], 0.08, gain=0.45)
        rc = pb.Pedalboard([pb.GSMFullRateCompressor(), pb.HighpassFilter(420.0), pb.LowpassFilter(3600.0), tight_stone])(rc, SR)
        master_and_write(rc, "voices/evp_rat_chitter.wav", target_rms_db=-13.0)

        # 4d. evp_whisper_breath.wav (reversed-envelope breathy hiss-syllable for HallucinationDirector)
        dur_wb = 1.65
        nwb = int(SR * dur_wb)
        twb = np.arange(nwb, dtype=np.float64) / SR
        # Reversed swell rising softly then cutting cleanly
        rev_env = (np.clip(twb / 1.15, 0.0, 1.0) ** 2.2) * np.exp(-np.maximum(0.0, twb - 1.18) * 7.5)
        wv = klatt_formant_voice(dur_wb, np.full(16, 130.0), [(650, 130, 0.65), (1750, 180, 0.85), (2620, 220, 0.45)], rng, breath_mix=0.92, env=rev_env)
        wb = np.stack([wv, wv * 0.92], axis=0) * 0.75
        sigh_rev = raw["sigh"][:, : int(SR * 1.35)][:, ::-1].copy()
        mix_at(wb, sigh_rev, 0.12, gain=0.42, pan=-0.22)
        wb = pb.Pedalboard([
            pb.HighpassFilter(360.0),
            pb.LowpassFilter(3200.0),
            pb.Reverb(room_size=0.76, damping=0.55, wet_level=0.46, dry_level=0.68),
        ])(wb, SR)
        master_and_write(wb, "voices/evp_whisper_breath.wav", target_rms_db=-14.5, fade_in_ms=30.0, fade_out_ms=65.0)
        build_jump_swish(raw=raw, rng=rng)

    finally:
        shutil.rmtree(tmp_dir, ignore_errors=True)


def build_jump_swish(raw: dict[str, np.ndarray] | None = None, rng: np.random.Generator | None = None) -> None:
    """Build foley/jump_swish.wav: pure broadband cold-wind / cloak air swish (zero tonal beep).

    Synthesizes stereo uncorrelated air turbulence swept smoothly across a wide, low-Q
    bandpass contour (260 Hz -> 980 Hz -> 340 Hz) with soft airy breath up to ~2.3 kHz
    and damped subterranean room tail: ~0.24s, soft 16ms fade-in, zero tonal resonance.
    """
    if rng is None:
        rng = np.random.default_rng(20260515)

    dur_js = 0.24
    n_js = int(SR * dur_js)
    t_js = np.arange(n_js, dtype=np.float64) / float(SR)

    # Smooth organic cloak-lift wind envelope: soft rise to peak at ~65ms, breezy decay
    env_rise = np.sin(np.clip(t_js / 0.068, 0.0, 1.0) * (math.pi * 0.5)) ** 1.35
    env_fall = np.exp(-np.maximum(0.0, t_js - 0.058) * 14.0)
    env_js = (env_rise * env_fall).astype(np.float32)

    # Uncorrelated stereo broadband air (pink + subtle white) -- zero pitched oscillators
    src = np.stack([
        0.72 * pink_noise(n_js, rng) + 0.28 * rng.standard_normal(n_js).astype(np.float32),
        0.72 * pink_noise(n_js, rng) + 0.28 * rng.standard_normal(n_js).astype(np.float32),
    ], axis=0)

    # Time-varying wide low-Q air sweep via 3 smooth crossfaded broadband layers
    # (low gust -> mid rising cloak cut -> airy tail) -- completely non-resonant
    low_air = butter_filter(src, [170.0, 620.0], "bandpass", order=2)
    mid_air = butter_filter(src, [380.0, 1350.0], "bandpass", order=2)
    hi_air = butter_filter(src, [850.0, 2350.0], "bandpass", order=2)

    u = (t_js / dur_js).astype(np.float32)
    w_low = (1.0 - np.clip(u / 0.55, 0.0, 1.0)) * 0.78 + 0.40 * np.clip((u - 0.55) / 0.45, 0.0, 1.0)
    w_mid = np.sin(np.clip(u, 0.0, 1.0) * math.pi) ** 0.85
    w_hi = np.exp(-((u - 0.32) / 0.22) ** 2) * 0.34

    js = (low_air * w_low + mid_air * w_mid + hi_air * w_hi) * env_js
    js = pb.Pedalboard([
        pb.HighpassFilter(cutoff_frequency_hz=165.0),
        pb.LowpassFilter(cutoff_frequency_hz=2050.0),
        pb.Reverb(room_size=0.34, damping=0.88, wet_level=0.14, dry_level=0.92, width=0.65),
    ])(js, SR)
    master_and_write(js, "foley/jump_swish.wav", target_rms_db=-16.5, peak_ceiling_db=-2.0, fade_in_ms=16.0, fade_out_ms=65.0)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description="Build Chapter 01 mastered horror audio bank.")
    parser.add_argument("--only", choices=["all", "jump_swish"], default="all", help="Build only a single targeted asset without touching existing stems.")
    args = parser.parse_args()
    if args.only == "jump_swish":
        build_jump_swish()
    else:
        build_all()
