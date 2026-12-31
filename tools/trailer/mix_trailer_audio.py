#!/usr/bin/env python3
"""4-bus 104.00s 48kHz stereo trailer audio master for The Lost Husk.

Buses:
  1. score_bus:   /tmp/tlh_4k_trailer/score_master.wav (trimmed for narration headroom)
  2. voice_bus:   11 takes from /tmp/tlh_4k_trailer/narration_manifest.json at exact start_s
  3. sfx_amb_bus: room/biome beds, drones, groans, whispers, choir (ducked with score)
  4. sfx_imp_bus: spot foley, footsteps, slashes, morphs, boss & title impacts (unducked)

Sidechain ducking keyed from voice_bus on (score_bus + sfx_amb_bus):
  -8.5 dB depth, 40 ms pre-dip lookahead, 450 ms smooth release.

Writes:
  - /tmp/tlh_4k_trailer/trailer_master_audio.wav (48kHz, stereo, pcm_s16le, 4992000 samples)
  - /home/dharmishthantal/the-lost-husk/tools/trailer/trailer_cues.json (plain JSON float array)
"""

from __future__ import annotations

import json
import math
import os
import wave
from typing import Dict, List

import numpy as np
from scipy.io import wavfile
from scipy.signal import resample_poly

SAMPLE_RATE = 48000
DURATION_SEC = 104.0
TOTAL_SAMPLES = int(round(SAMPLE_RATE * DURATION_SEC))  # 4,992,000 exact

AUDIO_ROOT = "/home/dharmishthantal/the-lost-husk/assets/audio/ch01"
SCORE_WAV = "/tmp/tlh_4k_trailer/score_master.wav"
MANIFEST_JSON = "/tmp/tlh_4k_trailer/narration_manifest.json"
OUT_WAV = "/tmp/tlh_4k_trailer/trailer_master_audio.wav"
CUES_JSON = "/home/dharmishthantal/the-lost-husk/tools/trailer/trailer_cues.json"

SCORE_GAIN_DB = -3.0
DUCK_DEPTH_DB = -8.5
DUCK_LOOKAHEAD_S = 0.040
DUCK_ATTACK_S = 0.025
DUCK_RELEASE_S = 0.450
LIMITER_CEIL_DB = -1.5  # Keep true peak <= -1.5 dBFS before 2-pass loudnorm

# Exact cut & hero action timestamps (seconds) aligned to record_trailer_clip.gd @ 60fps
TRAILER_CUES: List[float] = [
    4.0,
    10.0,
    16.0,
    21.0,
    23.0,
    26.0,
    27.1,
    32.0,
    36.0,
    40.0,
    42.0,
    44.0,
    46.0,
    50.0,
    56.0,
    58.47,
    62.0,
    65.0,
    69.0,
    70.0,
    73.0,
    74.67,
    78.0,
    83.0,
    86.0,
    94.0,
    103.35,
]


def db_to_lin(val_db: float) -> float:
    return float(10.0 ** (val_db / 20.0))


def lin_to_db(val: float) -> float:
    return float(20.0 * np.log10(max(val, 1e-12)))


def load_wav_abs(path: str) -> np.ndarray:
    """Load PCM/IEEE-float WAV (8/16/24/32-bit mono/stereo) into float32 stereo [N, 2] at 48kHz."""
    if not os.path.isfile(path):
        raise FileNotFoundError(f"Missing audio file: {path}")
    sr, raw = wavfile.read(path)
    if raw.dtype == np.uint8:
        data = (raw.astype(np.float32) - 128.0) / 128.0
    elif raw.dtype == np.int16:
        data = raw.astype(np.float32) / 32768.0
    elif raw.dtype == np.int32:
        data = raw.astype(np.float32) / 2147483648.0
    elif raw.dtype in (np.float32, np.float64):
        data = raw.astype(np.float32)
    else:
        raise ValueError(f"Unsupported WAV dtype {raw.dtype} in {path}")

    if data.ndim == 1:
        stereo = np.stack([data, data], axis=1)
    elif data.shape[1] == 1:
        stereo = np.concatenate([data, data], axis=1)
    else:
        stereo = data[:, :2].copy()

    if sr != SAMPLE_RATE and len(stereo) > 1:
        g = math.gcd(SAMPLE_RATE, sr)
        up = SAMPLE_RATE // g
        down = sr // g
        left = resample_poly(stereo[:, 0], up, down).astype(np.float32)
        right = resample_poly(stereo[:, 1], up, down).astype(np.float32)
        stereo = np.stack([left, right], axis=1)

    return stereo.astype(np.float32, copy=False)


def load_stem(rel_path: str, cache: Dict[str, np.ndarray]) -> np.ndarray:
    if rel_path not in cache:
        full = os.path.join(AUDIO_ROOT, rel_path)
        cache[rel_path] = load_wav_abs(full)
    return cache[rel_path]


def apply_fade(
    buf: np.ndarray, fade_in_s: float = 0.0, fade_out_s: float = 0.0
) -> np.ndarray:
    out = buf.copy()
    n = len(out)
    fi = min(n, max(0, int(round(SAMPLE_RATE * fade_in_s))))
    fo = min(n, max(0, int(round(SAMPLE_RATE * fade_out_s))))
    if fi > 1:
        ramp = np.sin(np.linspace(0.0, 0.5 * np.pi, fi, dtype=np.float32))
        out[:fi] *= ramp[:, None]
    if fo > 1:
        ramp = np.cos(np.linspace(0.0, 0.5 * np.pi, fo, dtype=np.float32))
        out[-fo:] *= ramp[:, None]
    return out


def loop_fill(src: np.ndarray, duration_s: float) -> np.ndarray:
    need = int(round(duration_s * SAMPLE_RATE))
    if len(src) == 0 or need <= 0:
        return np.zeros((max(need, 0), 2), dtype=np.float32)
    reps = int(np.ceil(need / len(src)))
    return np.tile(src, (reps, 1))[:need].copy()


def place(
    bus: np.ndarray,
    src: np.ndarray,
    start_s: float,
    gain_db: float = 0.0,
    pan: float = 0.0,
    fade_in_s: float = 0.015,
    fade_out_s: float = 0.04,
    max_dur_s: float | None = None,
) -> None:
    s0 = int(round(start_s * SAMPLE_RATE))
    if s0 < 0 or s0 >= TOTAL_SAMPLES or len(src) == 0:
        return
    clip = src
    if max_dur_s is not None:
        max_n = max(1, int(round(max_dur_s * SAMPLE_RATE)))
        clip = clip[:max_n]
    # Keep clip cleanly inside timeline bounds before fade-out so tails never cut harshly
    avail = TOTAL_SAMPLES - s0
    if len(clip) > avail:
        clip = clip[:avail]
    clip = apply_fade(clip, fade_in_s, fade_out_s) * db_to_lin(gain_db)

    pan_c = float(np.clip(pan, -1.0, 1.0))
    angle = (pan_c + 1.0) * 0.25 * np.pi
    # Equal-power pan normalized so center (0.0) is unity (1.0, 1.0)
    gl = float(np.cos(angle) * np.sqrt(2.0))
    gr = float(np.sin(angle) * np.sqrt(2.0))
    clip[:, 0] *= gl
    clip[:, 1] *= gr
    bus[s0 : s0 + len(clip)] += clip


def make_sub_boom(
    start_freq: float = 78.0, end_freq: float = 28.0, dur_s: float = 1.1
) -> np.ndarray:
    n = int(round(dur_s * SAMPLE_RATE))
    t = np.linspace(0.0, dur_s, n, endpoint=False, dtype=np.float32)
    freq = np.linspace(start_freq, end_freq, n, dtype=np.float32)
    phase = 2.0 * np.pi * np.cumsum(freq) / SAMPLE_RATE
    env = np.exp(-t * 2.9) * np.minimum(t / 0.014, 1.0)
    wave_s = (np.sin(phase) * 0.85 + np.sin(phase * 0.5) * 0.25) * env
    return np.stack([wave_s, wave_s], axis=1).astype(np.float32)


def make_cut_thump(
    start_freq: float = 95.0, end_freq: float = 32.0, dur_s: float = 0.28
) -> np.ndarray:
    """Fast-attack restrained sub transient so scene-cut onsets lock within +/-20ms."""
    n = int(round(dur_s * SAMPLE_RATE))
    t = np.linspace(0.0, dur_s, n, endpoint=False, dtype=np.float32)
    freq = np.linspace(start_freq, end_freq, n, dtype=np.float32)
    phase = 2.0 * np.pi * np.cumsum(freq) / SAMPLE_RATE
    env = np.exp(-t * 10.5) * np.minimum(t / 0.003, 1.0)
    click = np.exp(-t * 140.0) * 0.18
    wave_s = (np.sin(phase) * 0.90 + click) * env
    return np.stack([wave_s, wave_s], axis=1).astype(np.float32)


def make_anticipation_swell(
    start_freq: float = 42.0, end_freq: float = 110.0, dur_s: float = 0.42
) -> np.ndarray:
    """Subtle rising pre-impact swell to build tension and prevent >6 dB startle jumps."""
    n = int(round(dur_s * SAMPLE_RATE))
    t = np.linspace(0.0, dur_s, n, endpoint=False, dtype=np.float32)
    u = t / max(dur_s, 1e-6)
    freq = np.linspace(start_freq, end_freq, n, dtype=np.float32)
    phase = 2.0 * np.pi * np.cumsum(freq) / SAMPLE_RATE
    env = (u ** 1.8) * np.minimum((1.0 - u) / 0.05, 1.0)
    wave_s = (np.sin(phase) * 0.72 + np.sin(phase * 2.0) * 0.22) * env
    return np.stack([wave_s, wave_s], axis=1).astype(np.float32)


def compute_voice_duck_gain(voice_bus: np.ndarray) -> tuple[np.ndarray, float]:
    """Compute smooth per-sample ducking gain envelope keyed from voice_bus.

    Uses a 1 kHz control envelope with 20 ms RMS detection, 40 ms pre-dip
    lookahead, 25 ms smooth attack, and 450 ms smooth release.
    """
    ctrl_step = 48  # 48000 / 48 = 1000 Hz (1 ms per frame)
    n_ctrl = TOTAL_SAMPLES // ctrl_step
    trimmed = voice_bus[: n_ctrl * ctrl_step]
    mono_sq = np.mean(trimmed.astype(np.float64) ** 2, axis=1)
    block_sq = mono_sq.reshape(n_ctrl, ctrl_step).mean(axis=1)

    # 20 ms moving RMS window
    win = 20
    kernel = np.ones(win, dtype=np.float64) / win
    rms_ctrl = np.sqrt(np.convolve(block_sq, kernel, mode="same"))

    # Soft speech detector: active speech sits ~ -22 dBFS RMS; threshold -44..-31 dBFS
    lo = db_to_lin(-44.0)
    hi = db_to_lin(-31.0)
    raw_det = np.clip((rms_ctrl - lo) / (hi - lo), 0.0, 1.0)

    # 40 ms lookahead shift (move detector earlier in time so music dips ahead of speech)
    shift = int(round(DUCK_LOOKAHEAD_S * 1000.0))
    if shift > 0:
        shifted = np.zeros_like(raw_det)
        shifted[:-shift] = raw_det[shift:]
    else:
        shifted = raw_det

    # Asymmetric one-pole smoothing (fast smooth attack, slow 450 ms release)
    atk_coef = float(np.exp(-1.0 / max(DUCK_ATTACK_S * 1000.0, 1.0)))
    rel_coef = float(np.exp(-1.0 / max(DUCK_RELEASE_S * 1000.0, 1.0)))
    env = np.zeros(n_ctrl, dtype=np.float64)
    cur = 0.0
    for i in range(n_ctrl):
        target = float(shifted[i])
        if target > cur:
            cur = atk_coef * cur + (1.0 - atk_coef) * target
        else:
            cur = rel_coef * cur + (1.0 - rel_coef) * target
        env[i] = cur

    gain_ctrl = (10.0 ** ((DUCK_DEPTH_DB * env) / 20.0)).astype(np.float32)
    x_ctrl = (np.arange(n_ctrl, dtype=np.float64) + 0.5) * ctrl_step
    x_full = np.arange(TOTAL_SAMPLES, dtype=np.float64)
    gain_full = np.interp(x_full, x_ctrl, gain_ctrl).astype(np.float32)
    active_frac = float(np.mean(env > 0.25))
    return gain_full, active_frac


def soft_knee_limit(mix: np.ndarray, ceil_db: float) -> np.ndarray:
    """Keep signals below -2.5 dBFS strictly linear; smoothly limit peaks to ceil_db."""
    ceil = db_to_lin(ceil_db)
    knee = db_to_lin(-2.5)
    out = mix.copy()
    abs_x = np.abs(out)
    over = abs_x > knee
    if np.any(over):
        head = max(ceil - knee, 1e-6)
        excess = (abs_x[over] - knee) / head
        compressed = knee + head * np.tanh(excess)
        out[over] = np.sign(out[over]) * compressed
    # Hard safety guard strictly below ceiling
    peak = float(np.max(np.abs(out)))
    if peak > ceil:
        out *= ceil / peak
    return out


def main() -> None:
    os.makedirs(os.path.dirname(OUT_WAV), exist_ok=True)
    os.makedirs(os.path.dirname(CUES_JSON), exist_ok=True)

    # 1. Score bus (exact 104.000s)
    score_raw = load_wav_abs(SCORE_WAV)
    score_bus = np.zeros((TOTAL_SAMPLES, 2), dtype=np.float32)
    n_sc = min(TOTAL_SAMPLES, len(score_raw))
    score_bus[:n_sc] = score_raw[:n_sc] * db_to_lin(SCORE_GAIN_DB)

    # 2. Voice bus from narration_manifest.json (11 takes)
    with open(MANIFEST_JSON, "r", encoding="utf-8") as f:
        manifest = json.load(f)
    lines = manifest["lines"]
    voice_bus = np.zeros((TOTAL_SAMPLES, 2), dtype=np.float32)
    for entry in lines:
        wav_path = entry["wav_path"]
        start_s = float(entry["start_s"])
        v = load_wav_abs(wav_path)
        place(voice_bus, v, start_s, gain_db=0.0, pan=0.0, fade_in_s=0.006, fade_out_s=0.015)

    # 3. SFX / Ambience (ducked) & SFX / Impact (unducked) buses
    sfx_amb = np.zeros((TOTAL_SAMPLES, 2), dtype=np.float32)
    sfx_imp = np.zeros((TOTAL_SAMPLES, 2), dtype=np.float32)
    cache: Dict[str, np.ndarray] = {}

    def s(rel: str) -> np.ndarray:
        return load_stem(rel, cache)

    # --- 0.00-4.00s (shot_01_cold_open) ---
    place(sfx_imp, s("ambience/cistern_bell.wav"), 0.15, gain_db=-10.5, fade_in_s=0.01, fade_out_s=0.7)
    place(sfx_imp, s("ambience/wet_drip_01.wav"), 1.20, gain_db=-14.5, pan=-0.35)
    place(sfx_imp, s("ambience/wet_drip_02.wav"), 2.65, gain_db=-14.0, pan=0.38)
    place(sfx_amb, s("voices/evp_whisper_breath.wav"), 1.85, gain_db=-20.0, pan=0.14, fade_in_s=0.15, fade_out_s=0.35)
    place(sfx_imp, s("foley/door_fade_whoosh.wav"), 3.45, gain_db=-12.0, fade_in_s=0.12, fade_out_s=0.20, max_dur_s=1.05)

    # --- 4.00-10.00s (shot_02_r1_wake: idle f0..90, walk 5.50..8.33, jump 8.33..8.67) ---
    place(sfx_amb, s("ambience/creepy_ambi_groan_01.wav"), 4.40, gain_db=-21.5, pan=-0.22, fade_in_s=0.4, fade_out_s=0.8)
    steps = [s(f"foley/step_stone_0{i}.wav") for i in range(1, 5)]
    for i, t_s in enumerate([5.65, 6.02, 6.39, 6.76, 7.13, 7.50, 7.87, 8.20, 9.15, 9.52]):
        place(sfx_imp, steps[i % 4], t_s, gain_db=-16.0, pan=-0.12 + 0.04 * (i % 5))
    place(sfx_imp, s("foley/jump_swish.wav"), 8.33, gain_db=-11.5)
    place(sfx_imp, s("foley/land_soft.wav"), 8.85, gain_db=-13.0)

    # --- 10.00-16.00s (shot_03_rsci_encounter: slow snared walk 10.00..11.75) ---
    place(sfx_imp, make_cut_thump(78.0, 30.0, 0.24), 10.00, gain_db=-10.5, fade_in_s=0.002)
    for i, t_s in enumerate([10.30, 10.85, 11.40]):
        place(sfx_imp, steps[(i + 1) % 4], t_s, gain_db=-16.5, pan=-0.06 + 0.04 * i)
    place(sfx_amb, s("voices/evp_whisper_breath.wav"), 12.10, gain_db=-20.5, pan=-0.16, fade_in_s=0.2, fade_out_s=0.4)
    place(sfx_amb, s("ambience/creepy_ambi_groan_02.wav"), 13.40, gain_db=-22.0, pan=0.20, fade_in_s=0.5, fade_out_s=0.9)

    # --- 16.00-21.00s (shot_04_p2_dark_stalk: atk 17.53, 18.10, jump 18.90, atk 19.63) ---
    for t_s, g_db in [(16.20, -10.5), (17.30, -9.5), (18.60, -9.0), (20.00, -10.0)]:
        place(sfx_amb, s("psycho/heartbeat_thud.wav"), t_s, gain_db=g_db, fade_in_s=0.02, fade_out_s=0.12)
    for t_s in [17.53, 18.10, 19.63]:
        place(sfx_imp, s("foley/melee_slash.wav"), t_s, gain_db=-9.5)
        place(sfx_imp, s("foley/flesh_impact.wav"), t_s + 0.10, gain_db=-8.5)
    place(sfx_imp, s("foley/jump_swish.wav"), 18.90, gain_db=-11.0)

    # --- 21.00-26.00s (shot_05_world_map: map reveal f120 = 23.00s) ---
    place(sfx_imp, s("foley/door_fade_whoosh.wav"), 21.00, gain_db=-12.5, fade_in_s=0.05, fade_out_s=0.35)
    place(sfx_imp, s("foley/shrine_vigil_chime.wav"), 23.00, gain_db=-17.0, fade_in_s=0.02, fade_out_s=1.0, max_dur_s=2.8)
    place(sfx_imp, make_sub_boom(68.0, 30.0, 0.90), 23.00, gain_db=-14.0)
    place(sfx_imp, s("foley/pickup_vial_clink.wav"), 23.12, gain_db=-16.0, pan=0.15)

    # --- 26.00-32.00s (shot_06_p10_pulse_rat: pulse 27.10, atk 28.20, rat morph 29.27) ---
    place(sfx_imp, s("foley/hyperglitch_tear.wav"), 27.10, gain_db=-16.0)
    place(sfx_amb, s("psycho/bowed_metal_sting.wav"), 27.12, gain_db=-17.0, fade_in_s=0.05, fade_out_s=0.7)
    place(sfx_imp, s("foley/melee_slash.wav"), 28.20, gain_db=-8.5)
    place(sfx_imp, s("foley/flesh_impact.wav"), 28.30, gain_db=-7.5)
    place(sfx_imp, s("foley/mv_shapeshift_morph.wav"), 29.27, gain_db=-7.5)
    place(sfx_amb, s("voices/evp_rat_chitter.wav"), 29.45, gain_db=-14.5, pan=0.28, fade_in_s=0.02, fade_out_s=0.25)
    for i, t_s in enumerate([30.35, 30.65, 30.95, 31.25]):
        place(sfx_imp, steps[i % 4], t_s, gain_db=-17.5, pan=0.10)

    # --- 32.00-36.00s (shot_07_p5_bat_ascent: bat morph 32.03) ---
    place(sfx_imp, s("foley/mv_shapeshift_morph.wav"), 32.03, gain_db=-7.0)
    place(sfx_amb, s("foley/mv_updraft_gust.wav"), 32.25, gain_db=-14.5, fade_in_s=0.1, fade_out_s=0.4)
    place(sfx_imp, s("foley/mv_sonar_echo.wav"), 32.60, gain_db=-9.5, pan=-0.28)
    place(sfx_amb, s("foley/mv_sonar_echo.wav"), 34.10, gain_db=-12.0, pan=0.28, fade_out_s=0.35)

    # --- 36.00-40.00s (shot_08_p11_prison: atks 36.57, 37.43, 38.80, jump 38.43) ---
    place(sfx_imp, s("foley/bulkhead_slam.wav"), 36.00, gain_db=-8.5)
    place(sfx_imp, make_sub_boom(82.0, 29.0, 0.80), 36.00, gain_db=-11.0)
    for t_s in [36.57, 37.43, 38.80]:
        place(sfx_imp, s("foley/melee_slash.wav"), t_s, gain_db=-9.0)
        place(sfx_imp, s("foley/flesh_impact.wav"), t_s + 0.10, gain_db=-8.0)
    place(sfx_imp, s("foley/jump_swish.wav"), 38.43, gain_db=-10.5)

    # --- 40.00-42.00s (shot_09_p16_lake: atk 40.40, jump 41.13) ---
    place(sfx_amb, loop_fill(s("ambience/biome_lake_ambience.wav"), 2.15), 40.00, gain_db=-11.0, fade_in_s=0.10, fade_out_s=0.22)
    place(sfx_imp, s("foley/melee_slash.wav"), 40.40, gain_db=-8.0)
    place(sfx_imp, s("foley/jump_swish.wav"), 41.13, gain_db=-9.5)

    # --- 42.00-44.00s (shot_10_p19_forest: atks 42.47, 43.23) ---
    place(sfx_imp, make_cut_thump(86.0, 32.0, 0.22), 42.00, gain_db=-10.5, fade_in_s=0.002)
    place(sfx_amb, loop_fill(s("ambience/biome_forest_ambience.wav"), 2.15), 42.00, gain_db=-11.0, fade_in_s=0.10, fade_out_s=0.22)
    for t_s in [42.47, 43.23]:
        place(sfx_imp, s("foley/melee_slash.wav"), t_s, gain_db=-10.5)
        place(sfx_imp, s("foley/flesh_impact.wav"), t_s + 0.10, gain_db=-9.5)

    # --- 44.00-46.00s (shot_11_p22_ice: lightning 44.40, atks 44.67, 45.30) ---
    place(sfx_amb, loop_fill(s("ambience/biome_ice_ambience.wav"), 2.15), 44.00, gain_db=-11.0, fade_in_s=0.10, fade_out_s=0.22)
    place(sfx_imp, s("foley/ice_crunch_step.wav"), 44.15, gain_db=-11.5)
    place(sfx_imp, s("foley/ice_crunch_step.wav"), 44.95, gain_db=-12.0)
    place(sfx_imp, s("foley/hyperglitch_tear.wav"), 44.40, gain_db=-18.0)
    place(sfx_amb, s("foley/mv_hazard_frost.wav"), 44.42, gain_db=-13.0, fade_out_s=0.25)
    place(sfx_imp, s("foley/melee_slash.wav"), 44.67, gain_db=-10.5)
    place(sfx_imp, s("foley/melee_slash.wav"), 45.30, gain_db=-10.5)

    # --- 46.00-50.00s (shot_12_p25_bloodmoon: lightning 46.60 & 48.20) ---
    place(sfx_amb, loop_fill(s("ambience/biome_bloodmoon_wind.wav"), 4.15), 46.00, gain_db=-9.5, fade_in_s=0.12, fade_out_s=0.30)
    place(sfx_imp, s("foley/hyperglitch_tear.wav"), 46.60, gain_db=-16.5)
    place(sfx_imp, s("foley/hyperglitch_tear.wav"), 48.20, gain_db=-15.5)
    place(sfx_amb, s("psycho/bowed_metal_sting.wav"), 46.62, gain_db=-15.5, fade_in_s=0.05, fade_out_s=0.7)
    place(sfx_imp, s("foley/jump_swish.wav"), 47.07, gain_db=-11.0)
    place(sfx_imp, s("foley/melee_slash.wav"), 47.90, gain_db=-10.0)
    place(sfx_imp, s("foley/jump_swish.wav"), 48.93, gain_db=-9.5)
    place(sfx_amb, s("voices/evp_choir_weep_01.wav"), 48.72, gain_db=-17.0, pan=-0.18, fade_in_s=0.25, fade_out_s=0.5)

    # --- 50.00-56.00s (shot_13_r16_matriarch: atks 50.73, 52.80, 54.67; jumps 51.53, 53.80) ---
    place(sfx_imp, s("foley/bulkhead_slam.wav"), 50.00, gain_db=-5.5)
    place(sfx_imp, make_sub_boom(90.0, 28.0, 1.00), 50.00, gain_db=-9.5)
    for t_s, g_off in [(50.73, 0.0), (52.80, -2.0), (54.67, -1.0)]:
        place(sfx_imp, s("foley/melee_slash.wav"), t_s, gain_db=-7.5 + g_off)
        place(sfx_imp, s("foley/flesh_impact.wav"), t_s + 0.10, gain_db=-6.5 + g_off)
    place(sfx_imp, s("foley/jump_swish.wav"), 51.53, gain_db=-11.0)
    place(sfx_imp, s("foley/jump_swish.wav"), 53.80, gain_db=-11.0)

    # --- 56.00-62.00s (shot_14_r15_ratking: volatile_rupture cast 58.13, burst ~58.47) ---
    place(sfx_imp, make_cut_thump(96.0, 32.0, 0.26), 56.00, gain_db=-9.0, fade_in_s=0.002)
    place(sfx_imp, s("foley/bulkhead_slam.wav"), 56.00, gain_db=-6.5, fade_in_s=0.002)
    place(sfx_amb, s("voices/evp_rat_chitter.wav"), 56.25, gain_db=-13.0, pan=0.25)
    place(sfx_imp, s("foley/jump_swish.wav"), 57.13, gain_db=-9.5)
    place(sfx_imp, s("foley/hyperglitch_tear.wav"), 58.13, gain_db=-14.0)
    place(sfx_imp, s("foley/hyperglitch_tear.wav"), 58.47, gain_db=-12.5)
    place(sfx_imp, make_sub_boom(96.0, 28.0, 0.90), 58.47, gain_db=-9.0)
    for t_s in [58.93, 60.60]:
        place(sfx_imp, s("foley/melee_slash.wav"), t_s, gain_db=-7.0)
        place(sfx_imp, s("foley/flesh_impact.wav"), t_s + 0.10, gain_db=-6.0)
    place(sfx_imp, s("foley/jump_swish.wav"), 59.80, gain_db=-9.5)

    # --- 62.00-69.00s (shot_15_r12_watch_scream: pebble 63.50, scream 65.00, dive 67.00) ---
    place(sfx_imp, s("foley/bulkhead_slam.wav"), 62.00, gain_db=-6.0)
    place(sfx_imp, s("foley/shoebill_bill_clack.wav"), 62.12, gain_db=-6.5)
    place(sfx_imp, s("foley/pickup_vial_clink.wav"), 63.50, gain_db=-12.5, pan=-0.12)
    place(sfx_imp, s("foley/shoebill_bill_clack.wav"), 64.45, gain_db=-11.0, pan=0.14)
    # Scream peaks right in the comma break of line_08 (65.16..65.19s); restrained gain keeps PA crisp
    place(sfx_imp, s("psycho/shoebill_sonic_scream.wav"), 65.00, gain_db=-11.5, fade_in_s=0.02, fade_out_s=0.35)
    place(sfx_imp, s("foley/mv_updraft_gust.wav"), 67.00, gain_db=-9.0, fade_in_s=0.05, fade_out_s=0.3)
    place(sfx_imp, s("foley/land_heavy.wav"), 67.62, gain_db=-5.5)
    place(sfx_imp, make_sub_boom(86.0, 26.0, 0.90), 67.62, gain_db=-9.0)

    # --- 69.00-78.00s (shot_16_r12_sever_p2: sever 70.00, rubble 73.00, parry 74.67) ---
    place(sfx_imp, make_cut_thump(90.0, 30.0, 0.28), 69.00, gain_db=-7.5, fade_in_s=0.002)
    place(sfx_imp, s("foley/bulkhead_slam.wav"), 69.00, gain_db=-12.0, fade_in_s=0.002, max_dur_s=0.22)
    place(sfx_imp, make_anticipation_swell(42.0, 108.0, 0.42), 69.58, gain_db=-10.0, fade_in_s=0.04, fade_out_s=0.02)
    place(sfx_imp, s("foley/jump_swish.wav"), 69.80, gain_db=-8.5)
    place(sfx_imp, s("foley/melee_slash.wav"), 69.92, gain_db=-6.5)
    # Unducked climax hero impact at exact Bar 35 wing sever (f60), trimmed to avoid >6 dB startle spike
    place(sfx_imp, s("foley/shoebill_wing_sever.wav"), 70.00, gain_db=-3.8, fade_in_s=0.005, fade_out_s=0.12)
    place(sfx_imp, make_sub_boom(100.0, 26.0, 1.35), 70.00, gain_db=-7.6)
    place(sfx_imp, s("foley/hyperglitch_tear.wav"), 70.02, gain_db=-15.5)
    place(sfx_imp, s("foley/land_heavy.wav"), 70.75, gain_db=-6.0)
    place(sfx_imp, s("foley/bulkhead_slam.wav"), 70.75, gain_db=-6.5)
    place(sfx_imp, make_cut_thump(92.0, 32.0, 0.25), 73.00, gain_db=-7.5, fade_in_s=0.002)
    place(sfx_imp, s("foley/shoebill_rubble_rip.wav"), 73.00, gain_db=-3.5, fade_in_s=0.002)
    place(sfx_imp, s("foley/mv_bridge_crumble.wav"), 73.12, gain_db=-8.0)
    place(sfx_imp, s("foley/parry_clang_impact.wav"), 74.67, gain_db=-3.5)
    place(sfx_imp, make_sub_boom(82.0, 32.0, 0.45), 74.67, gain_db=-11.0)
    place(sfx_imp, s("foley/melee_slash.wav"), 75.57, gain_db=-6.5)
    place(sfx_imp, s("foley/flesh_impact.wav"), 75.67, gain_db=-5.5)
    place(sfx_imp, s("foley/parry_clang_impact.wav"), 76.62, gain_db=-5.0)
    place(sfx_imp, s("foley/melee_slash.wav"), 77.40, gain_db=-7.0)
    place(sfx_imp, s("foley/flesh_impact.wav"), 77.50, gain_db=-6.0)

    # --- 78.00-83.00s (shot_17_p13_funeral) ---
    place(sfx_amb, s("foley/false_horizon_shudder.wav"), 78.05, gain_db=-17.0, fade_in_s=0.35, fade_out_s=0.7)
    place(sfx_amb, s("psycho/phantom_sob.wav"), 81.85, gain_db=-18.5, pan=0.22, fade_in_s=0.25, fade_out_s=0.6, max_dur_s=1.45)

    # --- 83.00-86.00s (shot_18_r17_truth: clean breathless dip 85.00..86.00 before title slam) ---
    place(sfx_imp, make_cut_thump(78.0, 28.0, 0.24), 83.00, gain_db=-15.0, fade_in_s=0.002)
    place(sfx_amb, s("psycho/flatline_sag.wav"), 83.00, gain_db=-18.5, fade_in_s=0.02, fade_out_s=0.65, max_dur_s=2.05)

    # --- 86.00-94.00s (shot_19_title_slam: twin slashes 86.00..87.92, flare peak 87.12) ---
    place(sfx_imp, s("foley/melee_slash.wav"), 86.00, gain_db=-6.5, pan=-0.35)
    place(sfx_imp, s("foley/melee_slash.wav"), 86.18, gain_db=-7.0, pan=0.35)
    place(sfx_imp, s("foley/hyperglitch_tear.wav"), 86.00, gain_db=-16.0)
    place(sfx_imp, make_sub_boom(74.0, 24.0, 2.20), 86.00, gain_db=-6.8)
    place(sfx_imp, s("ambience/cistern_bell.wav"), 86.08, gain_db=-7.5, fade_in_s=0.01, fade_out_s=1.6, max_dur_s=3.4)
    place(sfx_imp, s("foley/hyperglitch_tear.wav"), 87.12, gain_db=-18.0)
    place(sfx_imp, make_sub_boom(60.0, 26.0, 1.40), 87.12, gain_db=-9.5)

    # --- 94.00-104.00s (shot_20_mist_coda: pure black from 103.00s; lone bill-clack rattle at 103.35s) ---
    place(sfx_amb, s("voices/evp_whisper_breath.wav"), 94.20, gain_db=-21.0, fade_in_s=0.30, fade_out_s=0.55)
    place(sfx_amb, loop_fill(s("ambience/biome_ice_ambience.wav"), 7.60), 94.00, gain_db=-24.0, fade_in_s=0.80, fade_out_s=2.60)
    # Authentic shoebill 6-clack rattle in dead silence at 103.35s (peak @ +0.212s -> 103.56s, tail ends by 103.99s)
    place(sfx_imp, s("foley/shoebill_bill_clack.wav"), 103.35, gain_db=-8.2, pan=0.0, fade_in_s=0.004, fade_out_s=0.06, max_dur_s=0.64)

    # --- Grand-moment atmospheric bed overlays (subtle, ducked under narration with score) ---
    place(sfx_amb, s("moments/moment_awakening.wav"), 4.00, gain_db=-16.0, fade_in_s=0.18, fade_out_s=0.70)
    place(sfx_amb, s("moments/moment_vista_hollow.wav"), 21.00, gain_db=-16.5, fade_in_s=0.18, fade_out_s=0.55, max_dur_s=2.20)
    place(sfx_amb, s("moments/moment_vista_hollow.wav"), 46.00, gain_db=-16.0, fade_in_s=0.18, fade_out_s=0.65, max_dur_s=3.00)
    place(sfx_amb, s("moments/moment_boss_matriarch.wav"), 50.00, gain_db=-15.5, fade_in_s=0.15, fade_out_s=0.65, max_dur_s=3.00)
    place(sfx_amb, s("moments/moment_boss_ratking.wav"), 56.00, gain_db=-15.5, fade_in_s=0.15, fade_out_s=0.65, max_dur_s=3.00)
    place(sfx_amb, s("moments/moment_boss_shoebill.wav"), 62.00, gain_db=-15.0, fade_in_s=0.15, fade_out_s=0.70, max_dur_s=3.20)
    place(sfx_amb, s("moments/moment_wing_sever.wav"), 70.00, gain_db=-15.0, fade_in_s=0.06, fade_out_s=0.65, max_dur_s=3.00)
    place(sfx_amb, s("moments/moment_funeral_requiem.wav"), 78.00, gain_db=-15.5, fade_in_s=0.22, fade_out_s=0.85, max_dur_s=4.80)

    # Ensure pure black silence in 102.95..103.35s on score & ambience beds
    fade_start = int(round(101.60 * SAMPLE_RATE))
    fade_end = int(round(102.95 * SAMPLE_RATE))
    ramp = np.cos(np.linspace(0.0, 0.5 * np.pi, fade_end - fade_start, dtype=np.float32))[:, None]
    score_bus[fade_start:fade_end] *= ramp
    score_bus[fade_end:] = 0.0
    sfx_amb[fade_start:fade_end] *= ramp
    sfx_amb[fade_end:] = 0.0

    # 4. Sidechain ducking keyed from voice_bus on (score_bus + sfx_amb)
    duck_gain, active_frac = compute_voice_duck_gain(voice_bus)
    ducked_bed = (score_bus + sfx_amb) * duck_gain[:, None]

    # Sum all 4 buses
    mix = ducked_bed + voice_bus + sfx_imp
    pre_peak = float(np.max(np.abs(mix)))
    mix = soft_knee_limit(mix, LIMITER_CEIL_DB)

    # Gentle safety fade-in only at t=0 (do NOT fade out tail past 103.99s beyond bill clack's own fade)
    fi = int(round(0.015 * SAMPLE_RATE))
    mix[:fi] *= np.sin(np.linspace(0.0, 0.5 * np.pi, fi, dtype=np.float32))[:, None]

    # Diagnostics
    clipped_samples = int(np.sum(np.abs(mix) >= 0.9999))
    peak = float(np.max(np.abs(mix)))
    stereo_rms = float(np.sqrt(np.mean(mix.astype(np.float64) ** 2)))
    mono = 0.5 * (mix[:, 0].astype(np.float64) + mix[:, 1].astype(np.float64))
    mono_rms = float(np.sqrt(np.mean(mono * mono)))
    mono_drop_db = lin_to_db(stereo_rms) - lin_to_db(mono_rms)

    # Silence window check (103.00..103.30s)
    sil = mix[int(103.00 * SAMPLE_RATE) : int(103.30 * SAMPLE_RATE)]
    sil_rms_db = lin_to_db(float(np.sqrt(np.mean(sil.astype(np.float64) ** 2))))

    # Write stereo 48kHz pcm_s16le WAV
    pcm16 = np.clip(np.rint(mix * 32767.0), -32768.0, 32767.0).astype(np.int16)
    with wave.open(OUT_WAV, "wb") as wf:
        wf.setnchannels(2)
        wf.setsampwidth(2)
        wf.setframerate(SAMPLE_RATE)
        wf.writeframes(pcm16.tobytes())

    # Write plain JSON array of numeric cue timestamps
    with open(CUES_JSON, "w", encoding="utf-8") as f:
        json.dump(TRAILER_CUES, f)
        f.write("\n")

    print(
        f"TRAILER_MIX_OK wav={OUT_WAV} cues={CUES_JSON} cue_count={len(TRAILER_CUES)} "
        f"samples={len(mix)} dur={len(mix)/SAMPLE_RATE:.3f}s "
        f"pre_peak={lin_to_db(pre_peak):+.2f}dBFS peak={lin_to_db(peak):+.2f}dBFS "
        f"stereo_rms={lin_to_db(stereo_rms):+.2f}dBFS mono_rms={lin_to_db(mono_rms):+.2f}dBFS "
        f"mono_drop={mono_drop_db:.2f}dB clipped={clipped_samples} "
        f"duck_active={active_frac*100:.1f}% pre_clack_sil={sil_rms_db:+.1f}dBFS"
    )
    if mono_drop_db >= 4.0:
        raise RuntimeError(f"Mono fold-down drop too large: {mono_drop_db:.2f} dB >= 4.0 dB")
    if clipped_samples > 0:
        raise RuntimeError(f"Detected {clipped_samples} clipped samples")


if __name__ == "__main__":
    main()
