#!/usr/bin/env python3
"""Deterministic Soulsborne / Sekiro-inspired death toll SFX generator.

Synthesizes assets/audio/ch01/moments/death_toll.wav (4.20s, 44100 Hz, stereo, 16-bit PCM):
  1. Severance transient (sharp metallic-wood biwa/iron impact at 0.00s)
  2. Deep taiko & sub-bass chest-thump membrane drop (108 Hz -> 38.5 Hz)
  3. Inharmonic temple bronze gong / ossuary bell with stereo beating & shimmer bloom
  4. Dark Souls-style bowed contrabass / low brass minor dirge swell
  5. Cold cavern ash-breath tail through damped stereo chamber reverb

Mastered via two-pass ffmpeg EBU R128 loudnorm (-15.5 LUFS, TP <= -1.5 dBFS,
mono fold-down drop < 2.0 dB).
"""

from __future__ import annotations

import array
import json
import math
import re
import shutil
import subprocess
import sys
from pathlib import Path

import numpy as np
import soundfile as sf
from scipy import signal

ROOT = Path(__file__).resolve().parent.parent
OUT_PATH = ROOT / "assets" / "audio" / "ch01" / "moments" / "death_toll.wav"
TMP_RAW = Path("/tmp/tlh_death_toll_raw.wav")

SR = 44100
DUR_S = 4.20
N = int(round(SR * DUR_S))


def _butter(x: np.ndarray, kind: str, freq: float | tuple[float, float], order: int = 3) -> np.ndarray:
    nyq = SR * 0.5
    if isinstance(freq, tuple):
        wn = [max(20.0, freq[0]) / nyq, min(nyq * 0.94, freq[1]) / nyq]
    else:
        wn = max(20.0, min(nyq * 0.94, freq)) / nyq
    sos = signal.butter(order, wn, btype=kind, output="sos")
    return signal.sosfilt(sos, x, axis=0)


def _pan_stereo(mono: np.ndarray, pan: float) -> np.ndarray:
    p = float(np.clip(pan, -1.0, 1.0))
    theta = (p + 1.0) * (math.pi * 0.25)
    return np.stack([mono * math.cos(theta), mono * math.sin(theta)], axis=1)


def _bandlimited_saw(t: np.ndarray, freq_hz: float, max_harmonics: int = 16, phase0: float = 0.0) -> np.ndarray:
    out = np.zeros_like(t)
    nyq_lim = SR * 0.42
    for k in range(1, max_harmonics + 1):
        fk = freq_hz * k
        if fk >= nyq_lim:
            break
        # Soft rolloff for dark bowed/brass timbre
        amp = (1.0 / k) * math.exp(-0.07 * (k - 1))
        out += amp * np.sin(2.0 * math.pi * fk * t + phase0 * k)
    return out * 0.62


def _build_severance_transient(t: np.ndarray, rng: np.random.Generator) -> np.ndarray:
    """Sharp Sekiro-style metallic-wood severance snap at t=0.00s."""
    env_fast = np.exp(-t / 0.022) * (1.0 - np.exp(-t / 0.0012))
    env_mid = np.exp(-t / 0.075) * (1.0 - np.exp(-t / 0.0025))

    # Downward iron-blade / wood-clack pitch sweep
    f_sweep = 420.0 + 1650.0 * np.exp(-t / 0.018)
    phase = 2.0 * math.pi * np.cumsum(f_sweep) / SR
    strike = np.sin(phase) * env_fast * 0.55

    # Resonant wood-body & steel partials
    modes = [
        (248.0, 0.055, 0.42, -0.18),
        (594.0, 0.042, 0.34, 0.22),
        (1340.0, 0.032, 0.26, -0.14),
        (2380.0, 0.020, 0.18, 0.16),
    ]
    stereo = _pan_stereo(strike, 0.0)
    for freq, tau, gain, pan in modes:
        m = np.sin(2.0 * math.pi * freq * t + rng.uniform(0.0, 2.0 * math.pi)) * np.exp(-t / tau)
        stereo += _pan_stereo(m * gain, pan)

    # Filtered crisp impact burst noise
    burst_l = _butter(rng.standard_normal(N), "bandpass", (320.0, 2900.0), order=3) * env_mid
    burst_r = _butter(rng.standard_normal(N), "bandpass", (340.0, 2750.0), order=3) * env_mid
    stereo[:, 0] += burst_l * 0.42
    stereo[:, 1] += burst_r * 0.42

    # Warm asymmetric saturation for weighty bite
    stereo = np.tanh(stereo * 1.45) * 0.65
    return stereo


def _build_taiko_sub_impact(t: np.ndarray, rng: np.random.Generator) -> np.ndarray:
    """Deep taiko / tympani chest-thump with organic membrane pitch sag."""
    t_shift = np.maximum(0.0, t - 0.008)
    gate = (t >= 0.008).astype(np.float64)

    # Pitch drop: 112 Hz -> 43 Hz quickly, then gently settles to 38.5 Hz
    f_mem = 38.5 + 73.5 * np.exp(-t_shift / 0.065) + 6.5 * np.exp(-t_shift / 0.45)
    ph = 2.0 * math.pi * np.cumsum(f_mem) / SR

    attack = 1.0 - np.exp(-t_shift / 0.0045)
    env_body = np.exp(-t_shift / 0.62) * attack * gate
    env_sub = np.exp(-t_shift / 1.15) * (1.0 - np.exp(-t_shift / 0.012)) * gate

    # Circular drum membrane Bessel overtones (1.0, 1.59, 2.14)
    body = (
        np.sin(ph) * env_body * 0.95
        + np.sin(ph * 1.593 + 0.4) * np.exp(-t_shift / 0.24) * attack * gate * 0.34
        + np.sin(ph * 2.136 + 1.1) * np.exp(-t_shift / 0.13) * attack * gate * 0.18
    )
    # Deep sub floor reinforcement
    sub = np.sin(2.0 * math.pi * 36.71 * t_shift) * env_sub * 0.48
    # Skin thump lowpassed noise
    thump_n = _butter(rng.standard_normal(N), "lowpass", 210.0, order=3) * np.exp(-t_shift / 0.085) * attack * gate * 0.45

    mono = np.tanh((body + sub + thump_n) * 1.35) * 0.85
    # Slight stereo width on upper drum resonance while keeping sub dead-center
    upper = _butter(mono, "highpass", 140.0, order=2)
    low = mono - upper
    return np.stack([low + upper * 1.03, low + upper * 0.97], axis=1)


def _build_bronze_gong_bell(t: np.ndarray, rng: np.random.Generator) -> np.ndarray:
    """Inharmonic temple bronze bell & tam-tam shimmer with realistic modal beating."""
    t0 = np.maximum(0.0, t - 0.018)
    gate = (t >= 0.018).astype(np.float64)
    atk = 1.0 - np.exp(-t0 / 0.008)

    # Dark D-minor temple bell + tam-tam inharmonic partials:
    # (freq_hz, decay_tau_s, amp, beat_hz, bloom_s, pan)
    modes = [
        (73.42, 2.85, 0.34, 0.35, 0.00, -0.05),   # D2 hum
        (146.83, 2.35, 0.32, 0.52, 0.00, 0.08),   # D3 prime
        (174.61, 2.05, 0.25, 0.68, 0.02, -0.18),  # F3 dark minor third (iconic bell sadness)
        (207.65, 1.55, 0.12, 0.95, 0.06, 0.26),   # Ab3 eerie tritone shadow
        (220.00, 1.85, 0.21, 0.74, 0.02, -0.22),  # A3 fifth
        (293.66, 1.50, 0.17, 1.12, 0.04, 0.16),   # D4 nominal
        (311.13, 1.25, 0.10, 1.38, 0.10, -0.32),  # Eb4 subtle Souls dissonance
        (352.40, 1.20, 0.11, 1.45, 0.12, 0.30),   # Inharmonic bronze partial
        (438.20, 0.95, 0.09, 1.75, 0.15, -0.28),  # Upper fifth shimmer
        (519.80, 0.80, 0.06, 2.10, 0.18, 0.34),   # Gong mid-shimmer
        (627.50, 0.68, 0.05, 2.40, 0.20, -0.36),  # Gong shimmer
        (784.00, 0.52, 0.04, 2.85, 0.22, 0.38),   # Metallic overtone
        (962.00, 0.42, 0.028, 3.20, 0.20, -0.25),
        (1248.0, 0.32, 0.020, 3.70, 0.16, 0.25),
    ]

    stereo = np.zeros((N, 2), dtype=np.float64)
    for freq, tau, amp, beat_hz, bloom_s, pan in modes:
        ph_l = rng.uniform(0.0, 2.0 * math.pi)
        ph_r = ph_l + rng.uniform(0.25, 1.2)
        # Slight downward thermal/pitch settle on impact
        f_inst = freq * (1.0 + 0.008 * np.exp(-t0 / 0.14))
        phase = 2.0 * math.pi * np.cumsum(f_inst) / SR
        # Gong bloom: higher partials swell slightly after initial strike
        if bloom_s > 0.0:
            bloom = 0.45 + 0.55 * (1.0 - np.exp(-t0 / bloom_s))
        else:
            bloom = 1.0
        env = np.exp(-t0 / tau) * atk * bloom * gate

        sig_l = np.sin(phase + ph_l) + 0.42 * np.sin(phase * (1.0 + beat_hz / freq) + ph_l * 0.7)
        sig_r = np.sin(phase * (1.0 - 0.5 * beat_hz / freq) + ph_r) + 0.42 * np.sin(phase * (1.0 + 0.6 * beat_hz / freq) + ph_r * 0.5)

        p = float(np.clip(pan, -0.6, 0.6))
        gl = math.cos((p + 1.0) * math.pi * 0.25)
        gr = math.sin((p + 1.0) * math.pi * 0.25)
        stereo[:, 0] += sig_l * env * amp * gl
        stereo[:, 1] += sig_r * env * amp * gr

    # Subtle metallic tam-tam wash bloom around 0.18s - 1.1s
    wash_env = (1.0 - np.exp(-t0 / 0.24)) * np.exp(-t0 / 0.95) * gate
    wash_l = _butter(rng.standard_normal(N), "bandpass", (520.0, 1950.0), order=3) * wash_env * 0.075
    wash_r = _butter(rng.standard_normal(N), "bandpass", (540.0, 1880.0), order=3) * wash_env * 0.075
    stereo[:, 0] += wash_l
    stereo[:, 1] += wash_r

    return stereo * 0.68


def _build_dark_dirge_swell(t: np.ndarray, rng: np.random.Generator) -> np.ndarray:
    """Soulsborne low bowed contrabass / dark horn minor cluster swell."""
    t0 = np.maximum(0.0, t - 0.05)
    gate = (t >= 0.05).astype(np.float64)

    # Slow tragic bow-in, held shadow, receding into emptiness
    env_main = (1.0 - np.exp(-t0 / 0.32)) * np.exp(-t0 / 1.55) * gate
    env_tension = (1.0 - np.exp(-t0 / 0.45)) * np.exp(-t0 / 0.92) * gate

    # Subtle slow pitch drift/vibrato for organic acoustic weight
    vib = 1.0 + 0.0022 * np.sin(2.0 * math.pi * 3.6 * t0)
    t_vib = np.cumsum(vib) / SR

    voices = [
        (36.71, 0.34, env_main, 0.00, 10),    # D1 pedal
        (73.42, 0.32, env_main, -0.20, 14),   # D2 contrabass
        (73.68, 0.26, env_main, 0.20, 14),    # Detuned unison pair
        (87.31, 0.22, env_main, -0.32, 12),   # F2 tragic minor third
        (110.00, 0.24, env_main, 0.28, 12),   # A2 fifth
        (77.78, 0.14, env_tension, 0.05, 10), # Eb2 dark Souls minor-second shadow
    ]

    stereo = np.zeros((N, 2), dtype=np.float64)
    for freq, amp, env, pan, harms in voices:
        raw = _bandlimited_saw(t_vib, freq, max_harmonics=harms, phase0=rng.uniform(0.0, 2.0 * math.pi))
        stereo += _pan_stereo(raw * env * amp, pan)

    # Sculpt into dark brass/cello chest resonance (warm lows, hollow dark mids, no harsh fizz)
    body = _butter(stereo, "lowpass", 760.0, order=3)
    formant = _butter(stereo, "bandpass", (160.0, 480.0), order=2) * 0.45
    out = np.tanh((body + formant) * 1.15) * 0.62
    return out


def _build_ash_cavern_tail(t: np.ndarray, rng: np.random.Generator) -> np.ndarray:
    """Desolate low cavern wind / exhaling shadow tail."""
    env = (1.0 - np.exp(-t / 0.28)) * np.exp(-t / 1.45)
    n_l = rng.standard_normal(N)
    n_r = rng.standard_normal(N)
    band1_l = _butter(n_l, "bandpass", (210.0, 560.0), order=3)
    band1_r = _butter(n_r, "bandpass", (220.0, 540.0), order=3)
    band2_l = _butter(n_l, "bandpass", (680.0, 1420.0), order=2) * 0.35
    band2_r = _butter(n_r, "bandpass", (710.0, 1380.0), order=2) * 0.35
    mod_l = 0.85 + 0.15 * np.sin(2.0 * math.pi * 0.42 * t)
    mod_r = 0.85 + 0.15 * np.sin(2.0 * math.pi * 0.37 * t + 1.1)
    return np.stack([(band1_l + band2_l) * env * mod_l, (band1_r + band2_r) * env * mod_r], axis=1) * 0.14


def _apply_ossuary_reverb(stereo: np.ndarray) -> np.ndarray:
    """Dense damped dark stone chamber reverb (early reflections + parallel comb tail)."""
    # Early stone reflections
    taps = [
        (19.0, 0.24, 0), (27.0, 0.22, 1),
        (43.0, 0.18, 1), (58.0, 0.16, 0),
        (81.0, 0.13, 0), (104.0, 0.11, 1),
        (137.0, 0.09, 1), (171.0, 0.07, 0),
    ]
    wet = np.zeros_like(stereo)
    for delay_ms, gain, ch in taps:
        d = int(round(delay_ms * 0.001 * SR))
        if 0 < d < N:
            src = 0.7 * stereo[: N - d, ch] + 0.3 * stereo[: N - d, 1 - ch]
            wet[d:, ch] += src * gain

    # Sparse exponential feedback-style multi-tap diffuse tail (fast deterministic convolution)
    rng = np.random.default_rng(771309)
    ir_len = int(round(2.1 * SR))
    t_ir = np.arange(ir_len, dtype=np.float64) / SR
    ir_env = np.exp(-t_ir / 0.62) * (1.0 - np.exp(-t_ir / 0.025))
    ir_l = _butter(rng.standard_normal(ir_len) * ir_env, "bandpass", (95.0, 2150.0), order=2)
    ir_r = _butter(rng.standard_normal(ir_len) * ir_env, "bandpass", (95.0, 2050.0), order=2)
    ir_l /= max(float(np.sqrt(np.sum(ir_l * ir_l))), 1e-9)
    ir_r /= max(float(np.sqrt(np.sum(ir_r * ir_r))), 1e-9)

    conv_l = signal.fftconvolve(stereo[:, 0], ir_l, mode="full")[:N]
    conv_r = signal.fftconvolve(stereo[:, 1], ir_r, mode="full")[:N]
    tail = np.stack([conv_l * 0.85 + conv_r * 0.15, conv_r * 0.85 + conv_l * 0.15], axis=1)

    wet_total = _butter(wet + tail * 0.42, "lowpass", 2400.0, order=2)
    return stereo * 0.84 + wet_total * 0.52


def _apply_fades(stereo: np.ndarray) -> np.ndarray:
    y = stereo.copy()
    # Micro click-safe fade-in (1.5 ms) to preserve crisp transient
    fi = int(round(0.0015 * SR))
    if fi > 1:
        y[:fi] *= (0.5 - 0.5 * np.cos(np.linspace(0.0, math.pi, fi)))[:, None]
    # Smooth tail fade-out (last 0.65 s)
    fo = int(round(0.65 * SR))
    if fo > 1:
        y[N - fo :] *= (0.5 + 0.5 * np.cos(np.linspace(0.0, math.pi, fo)))[:, None]
    return y


def _run_cmd(cmd: list[str]) -> subprocess.CompletedProcess[str]:
    proc = subprocess.run(cmd, capture_output=True, text=True)
    if proc.returncode != 0:
        raise RuntimeError(f"Command failed ({proc.returncode}): {' '.join(cmd)}\n{proc.stderr[-1000:]}")
    return proc


def _measure_loudnorm(wav_path: Path, af_prefix: str) -> dict[str, str]:
    af = f"{af_prefix},loudnorm=I=-15.5:TP=-1.6:LRA=11:print_format=json"
    proc = subprocess.run(
        ["ffmpeg", "-hide_banner", "-nostats", "-i", str(wav_path), "-af", af, "-f", "null", "-"],
        capture_output=True,
        text=True,
    )
    if proc.returncode != 0:
        raise RuntimeError(f"loudnorm pass 1 failed:\n{proc.stderr[-800:]}")
    m = re.search(r'\{\s*"input_i"[\s\S]*?\}', proc.stderr)
    if not m:
        raise RuntimeError(f"loudnorm JSON missing:\n{proc.stderr[-800:]}")
    return json.loads(m.group(0))


def _measure_ebur128(wav_path: Path) -> tuple[float, float]:
    proc = subprocess.run(
        ["ffmpeg", "-hide_banner", "-nostats", "-i", str(wav_path), "-af", "ebur128=peak=true", "-f", "null", "-"],
        capture_output=True,
        text=True,
    )
    if proc.returncode != 0:
        raise RuntimeError(f"ebur128 failed:\n{proc.stderr[-800:]}")
    m_i = re.findall(r"I:\s*([-0-9.]+)\s*LUFS", proc.stderr)
    m_p = re.findall(r"Peak:\s*([-0-9.]+)\s*dBFS", proc.stderr)
    return float(m_i[-1]), float(m_p[-1])


def _rms_dbfs(wav_path: Path, mono: bool) -> float:
    cmd = ["ffmpeg", "-hide_banner", "-loglevel", "error", "-i", str(wav_path)]
    if mono:
        cmd += ["-af", "pan=mono|c0=0.5*c0+0.5*c1"]
    cmd += ["-f", "s16le", "-acodec", "pcm_s16le", "-"]
    raw = subprocess.check_output(cmd)
    samples = array.array("h")
    samples.frombytes(raw)
    mean_sq = sum(float(x) * float(x) for x in samples) / max(len(samples), 1)
    rms = math.sqrt(mean_sq) / 32768.0
    return 20.0 * math.log10(max(rms, 1e-12))


def main() -> int:
    rng = np.random.default_rng(20261230)
    t = np.arange(N, dtype=np.float64) / SR

    mix = (
        _build_severance_transient(t, rng) * 0.72
        + _build_taiko_sub_impact(t, rng) * 1.05
        + _build_bronze_gong_bell(t, rng) * 0.92
        + _build_dark_dirge_swell(t, rng) * 0.74
        + _build_ash_cavern_tail(t, rng) * 0.55
    )

    mix = _apply_ossuary_reverb(mix)
    mix = mix - np.mean(mix, axis=0, keepdims=True)
    mix = _apply_fades(mix)

    # Pre-normalize raw float WAV cleanly below 0 dBFS before ffmpeg mastering
    peak = float(np.max(np.abs(mix)))
    if peak > 1e-9:
        mix = mix / peak * 0.85

    OUT_PATH.parent.mkdir(parents=True, exist_ok=True)
    sf.write(str(TMP_RAW), mix.astype(np.float32), SR, subtype="FLOAT")

    af_pre = "highpass=f=30:poles=2"
    m = _measure_loudnorm(TMP_RAW, af_pre)
    af_master = (
        f"{af_pre},"
        f"loudnorm=I=-15.5:TP=-1.6:LRA=11:linear=true:"
        f"measured_I={m['input_i']}:measured_TP={m['input_tp']}:"
        f"measured_LRA={m['input_lra']}:measured_thresh={m['input_thresh']}:"
        f"offset={m['target_offset']},"
        f"aresample={SR},"
        f"alimiter=limit=-1.5dB:attack=2:release=45:level=disabled,"
        f"atrim=0:{DUR_S:.3f},asetpts=PTS-STARTPTS"
    )
    _run_cmd([
        "ffmpeg", "-hide_banner", "-loglevel", "warning", "-y",
        "-i", str(TMP_RAW),
        "-af", af_master,
        "-c:a", "pcm_s16le", "-ar", str(SR), "-ac", "2",
        str(OUT_PATH),
    ])
    TMP_RAW.unlink(missing_ok=True)

    probe = json.loads(_run_cmd([
        "ffprobe", "-v", "error",
        "-show_entries", "stream=codec_name,sample_rate,channels",
        "-show_entries", "format=duration",
        "-of", "json",
        str(OUT_PATH),
    ]).stdout)
    st = probe["streams"][0]
    dur = float(probe["format"]["duration"])
    lufs, tp = _measure_ebur128(OUT_PATH)
    st_rms = _rms_dbfs(OUT_PATH, mono=False)
    mo_rms = _rms_dbfs(OUT_PATH, mono=True)
    mono_drop = st_rms - mo_rms

    ok = (
        st["codec_name"] == "pcm_s16le"
        and int(st["sample_rate"]) == SR
        and int(st["channels"]) == 2
        and abs(dur - DUR_S) <= 0.05
        and (-17.0 <= lufs <= -14.0)
        and tp <= -1.45
        and mono_drop < 2.0
    )
    status = "PASS" if ok else "FAIL"
    print(
        f"[{status}] {OUT_PATH.relative_to(ROOT)} | {st['codec_name']} {st['sample_rate']}Hz "
        f"{st['channels']}ch {dur:.3f}s | I={lufs:.2f} LUFS | Peak={tp:.2f} dBFS | "
        f"mono_drop={mono_drop:.2f} dB"
    )
    return 0 if ok else 1


if __name__ == "__main__":
    raise SystemExit(main())
