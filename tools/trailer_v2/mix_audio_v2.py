#!/usr/bin/env python3
"""4-bus telemetry-locked 96.000s 48kHz stereo trailer audio mixer & 2-pass master for The Lost Husk v2.

Buses:
  1. score_bus:        /var/tmp/tlh_trailer_v2/score_v2_raw.wav (with hard silence gates at Zero-Light & Wing-Sever)
  2. ambience_bus:     room/biome beds, moment swells, Grief Lantern false beacon
  3. diegetic_sfx_bus: real game WAVs from assets/audio/ch01/ locked to exact Phase 2 telemetry frames
  4. impact_riser_bus: synthesized reverse risers, sub-drops, cut thumps, and hitstop reinforcements

Voiceover policy: read from director_blueprint.json (zero_tts_narration, max_pa_lines=0 -> zero VO).

Outputs:
  - /var/tmp/tlh_trailer_v2/mix_premaster_48k.wav (48kHz, stereo, float32)
  - /var/tmp/tlh_trailer_v2/master_audio_48k.wav  (48kHz, stereo, pcm_s16le, 4,608,000 samples exact)
  - /var/tmp/tlh_trailer_v2/audio_cues_v2.json    (complete cue lock manifest)
"""

from __future__ import annotations

import json
import math
import os
import re
import subprocess
import wave
from typing import Dict, List, Optional, Tuple

import numpy as np
from scipy.io import wavfile
from scipy.signal import resample_poly

SAMPLE_RATE = 48000
FPS = 60
DURATION_SEC = 96.0
TOTAL_SAMPLES = int(round(SAMPLE_RATE * DURATION_SEC))  # 4,608,000 exact

REPO_ROOT = "/home/dharmishthantal/the-lost-husk"
BLUEPRINT_JSON = os.path.join(REPO_ROOT, "tools/trailer_v2/director_blueprint.json")
AUDIO_ROOT = os.path.join(REPO_ROOT, "assets/audio/ch01")
WORK_DIR = "/var/tmp/tlh_trailer_v2"
TELEMETRY_DIR = os.path.join(WORK_DIR, "telemetry")
SCORE_WAV = os.path.join(WORK_DIR, "score_v2_raw.wav")
PREMASTER_WAV = os.path.join(WORK_DIR, "mix_premaster_48k.wav")
MASTER_WAV = os.path.join(WORK_DIR, "master_audio_48k.wav")
CUES_JSON = os.path.join(WORK_DIR, "audio_cues_v2.json")

# Mastering parameters (broadcast / YouTube -14.0 LUFS, <= -1.9 dBTP PCM so AAC 320k & 160k stay <= -1.4 dBTP)
TARGET_I = -14.6
TARGET_TP = -2.0
TARGET_LRA = 11.0
LIMITER_CEIL_DB = -1.9
PREMASTER_LIMIT_DB = -2.4


def db_to_lin(val_db: float) -> float:
    return float(10.0 ** (val_db / 20.0))


def lin_to_db(val: float) -> float:
    return float(20.0 * np.log10(max(val, 1e-12)))


def load_wav_abs(path: str) -> np.ndarray:
    """Load PCM/IEEE-float WAV (mono/stereo) into float32 stereo [N, 2] at 48 kHz."""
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


def pitch_shift_var(src: np.ndarray, semitones: float) -> np.ndarray:
    """Lightweight deterministic pitch variation via polyphase resampling."""
    if abs(semitones) < 1e-4 or len(src) < 16:
        return src
    ratio = 2.0 ** (semitones / 12.0)
    # To raise pitch by `ratio`, shorten buffer by resampling down by ratio (round to small fraction)
    denom = 100
    numer = max(1, int(round(denom / ratio)))
    g = math.gcd(numer, denom)
    up, down = numer // g, denom // g
    left = resample_poly(src[:, 0], up, down).astype(np.float32)
    right = resample_poly(src[:, 1], up, down).astype(np.float32)
    return np.stack([left, right], axis=1)


def apply_fade(buf: np.ndarray, fade_in_s: float = 0.0, fade_out_s: float = 0.0) -> np.ndarray:
    out = buf.copy()
    n = len(out)
    fi = min(n, max(0, int(round(SAMPLE_RATE * fade_in_s))))
    fo = min(n, max(0, int(round(SAMPLE_RATE * fade_out_s))))
    if fi > 1:
        out[:fi] *= np.sin(np.linspace(0.0, 0.5 * np.pi, fi, dtype=np.float32))[:, None]
    if fo > 1:
        out[-fo:] *= np.cos(np.linspace(0.0, 0.5 * np.pi, fo, dtype=np.float32))[:, None]
    return out


def loop_fill(src: np.ndarray, duration_s: float) -> np.ndarray:
    need = int(round(duration_s * SAMPLE_RATE))
    if len(src) == 0 or need <= 0:
        return np.zeros((max(need, 0), 2), dtype=np.float32)
    reps = int(np.ceil(need / len(src)))
    return np.tile(src, (reps, 1))[:need].copy()


def make_sub_drop(
    start_freq: float = 96.0, end_freq: float = 26.0, dur_s: float = 1.2, decay: float = 2.6
) -> np.ndarray:
    n = int(round(dur_s * SAMPLE_RATE))
    t = np.linspace(0.0, dur_s, n, endpoint=False, dtype=np.float32)
    # Exponential pitch glide feels punchier and cleaner than linear
    u = t / max(dur_s, 1e-6)
    freq = start_freq * ((end_freq / start_freq) ** u)
    phase = 2.0 * np.pi * np.cumsum(freq) / SAMPLE_RATE
    env = np.exp(-t * decay) * np.minimum(t / 0.008, 1.0)
    tail_f = min(n, int(0.04 * SAMPLE_RATE))
    if tail_f > 1:
        env[-tail_f:] *= np.cos(np.linspace(0.0, 0.5 * np.pi, tail_f, dtype=np.float32))
    sig = (np.sin(phase) * 0.85 + np.sin(phase * 0.5) * 0.22 + np.tanh(np.sin(phase) * 1.6) * 0.14) * env
    return np.stack([sig, sig], axis=1).astype(np.float32)


def make_cut_thump(start_freq: float = 92.0, end_freq: float = 30.0, dur_s: float = 0.26) -> np.ndarray:
    n = int(round(dur_s * SAMPLE_RATE))
    t = np.linspace(0.0, dur_s, n, endpoint=False, dtype=np.float32)
    freq = np.linspace(start_freq, end_freq, n, dtype=np.float32)
    phase = 2.0 * np.pi * np.cumsum(freq) / SAMPLE_RATE
    env = np.exp(-t * 11.5) * np.minimum(t / 0.003, 1.0)
    click = np.exp(-t * 150.0) * 0.20
    sig = (np.sin(phase) * 0.88 + click) * env
    return np.stack([sig, sig], axis=1).astype(np.float32)


def make_riser(
    start_freq: float = 55.0,
    end_freq: float = 280.0,
    dur_s: float = 0.85,
    noise_amt: float = 0.28,
    seed: int = 777,
) -> np.ndarray:
    """Clean tension riser (harmonic sweep + subtle band-rising air hiss) stopping crisp before hit."""
    n = int(round(dur_s * SAMPLE_RATE))
    t = np.linspace(0.0, dur_s, n, endpoint=False, dtype=np.float32)
    u = t / max(dur_s, 1e-6)
    freq = start_freq * ((end_freq / start_freq) ** (u ** 1.35))
    phase = 2.0 * np.pi * np.cumsum(freq) / SAMPLE_RATE
    rng = np.random.default_rng(seed)
    noise_l = rng.standard_normal(n).astype(np.float32)
    noise_r = rng.standard_normal(n).astype(np.float32)
    # Simple moving-difference brightening ramp for stereo air
    hiss_l = noise_l * 0.3 + np.diff(noise_l, prepend=0.0) * (0.25 + 0.55 * u)
    hiss_r = noise_r * 0.3 + np.diff(noise_r, prepend=0.0) * (0.25 + 0.55 * u)
    env = (u ** 2.2) * np.minimum((1.0 - u) / 0.025, 1.0)
    tone = np.sin(phase) * 0.58 + np.sin(phase * 1.498) * 0.22 + np.sin(phase * 2.0) * 0.16
    left = (tone + hiss_l * noise_amt * 0.35) * env
    right = (tone + hiss_r * noise_amt * 0.35) * env
    return np.stack([left, right], axis=1).astype(np.float32)


def make_reverse_swell(src: np.ndarray, dur_s: float = 0.70) -> np.ndarray:
    """Create a haunting reversed cymbal/chime swell ending sharp at peak."""
    n = min(len(src), int(round(dur_s * SAMPLE_RATE)))
    if n < 16:
        return np.zeros((max(n, 0), 2), dtype=np.float32)
    rev = src[:n][::-1].copy()
    pk = float(np.max(np.abs(rev)))
    if pk > 1e-6:
        rev /= pk
    u = np.linspace(0.0, 1.0, n, dtype=np.float32)
    env = (u ** 2.4) * np.minimum((1.0 - u) / 0.02, 1.0)
    return (rev * env[:, None]).astype(np.float32)


def set_envelope_segment(
    env: np.ndarray, t0: float, t1: float, v0: float, v1: float, curve: str = "cos"
) -> None:
    i0 = max(0, min(len(env), int(round(t0 * SAMPLE_RATE))))
    i1 = max(i0, min(len(env), int(round(t1 * SAMPLE_RATE))))
    n = i1 - i0
    if n <= 0:
        return
    if n == 1:
        env[i0] = v1
        return
    u = np.linspace(0.0, 1.0, n, dtype=np.float32)
    if curve == "cos":
        w = 0.5 - 0.5 * np.cos(np.pi * u)
    else:
        w = u
    env[i0:i1] = v0 + (v1 - v0) * w


def soft_knee_limit(mix: np.ndarray, ceil_db: float, knee_db: float = -3.0) -> np.ndarray:
    ceil = db_to_lin(ceil_db)
    knee = db_to_lin(knee_db)
    out = mix.copy()
    abs_x = np.abs(out)
    over = abs_x > knee
    if np.any(over):
        head = max(ceil - knee, 1e-6)
        excess = (abs_x[over] - knee) / head
        out[over] = np.sign(out[over]) * (knee + head * np.tanh(excess))
    peak = float(np.max(np.abs(out)))
    if peak > ceil:
        out *= ceil / peak
    return out


def rms_db(buf: np.ndarray, t0: float, t1: float) -> float:
    i0 = max(0, int(round(t0 * SAMPLE_RATE)))
    i1 = min(len(buf), int(round(t1 * SAMPLE_RATE)))
    if i1 <= i0:
        return -120.0
    seg = buf[i0:i1].astype(np.float64)
    return lin_to_db(float(np.sqrt(np.mean(seg * seg))))


def write_wav_pcm16(path: str, data: np.ndarray) -> None:
    pcm16 = np.clip(np.rint(data * 32767.0), -32768.0, 32767.0).astype(np.int16)
    with wave.open(path, "wb") as wf:
        wf.setnchannels(2)
        wf.setsampwidth(2)
        wf.setframerate(SAMPLE_RATE)
        wf.writeframes(pcm16.tobytes())


def main() -> None:
    os.makedirs(WORK_DIR, exist_ok=True)
    with open(BLUEPRINT_JSON, "r", encoding="utf-8") as f:
        bp = json.load(f)

    assert bp["fps"] == FPS, f"Expected fps={FPS}, got {bp['fps']}"
    assert bp["total_frames"] == 5760, f"Expected 5760 frames, got {bp['total_frames']}"
    assert abs(float(bp["total_duration_sec"]) - DURATION_SEC) < 1e-6
    assert bp["voiceover_policy"]["max_pa_lines"] == 0, "Blueprint specifies zero voiceover"

    shots_by_id: Dict[str, dict] = {s["id"]: s for s in bp["shots"]}
    telemetry: Dict[str, dict] = {}
    for s in bp["shots"]:
        if s["kind"] == "room":
            tp = os.path.join(TELEMETRY_DIR, f"{s['id']}.json")
            if not os.path.isfile(tp):
                raise FileNotFoundError(f"Missing telemetry JSON: {tp}")
            with open(tp, "r", encoding="utf-8") as f:
                td = json.load(f)
            assert int(td["keep_frames"]) == int(s["keep_frames"]), (
                f"Telemetry frame mismatch on {s['id']}: {td['keep_frames']} != {s['keep_frames']}"
            )
            telemetry[s["id"]] = td

    def gsec(shot_id: str, local_f: float) -> float:
        return (float(shots_by_id[shot_id]["start_frame"]) + float(local_f)) / float(FPS)

    # Cache real WAV stems
    stem_cache: Dict[str, np.ndarray] = {}

    def stem(rel: str) -> np.ndarray:
        if rel not in stem_cache:
            full = os.path.join(AUDIO_ROOT, rel)
            stem_cache[rel] = load_wav_abs(full)
        return stem_cache[rel]

    # Allocate 4 exact buses
    score_bus = np.zeros((TOTAL_SAMPLES, 2), dtype=np.float32)
    amb_bus = np.zeros((TOTAL_SAMPLES, 2), dtype=np.float32)
    sfx_bus = np.zeros((TOTAL_SAMPLES, 2), dtype=np.float32)
    imp_bus = np.zeros((TOTAL_SAMPLES, 2), dtype=np.float32)

    buses: Dict[str, np.ndarray] = {
        "score_bus": score_bus,
        "ambience_bus": amb_bus,
        "diegetic_sfx_bus": sfx_bus,
        "impact_riser_bus": imp_bus,
    }
    cue_log: List[dict] = []

    def place(
        bus_name: str,
        src: np.ndarray,
        start_s: float,
        gain_db: float = 0.0,
        pan: float = 0.0,
        fade_in_s: float = 0.008,
        fade_out_s: float = 0.035,
        max_dur_s: Optional[float] = None,
        shot_id: str = "",
        local_f: Optional[float] = None,
        label: str = "",
        telemetry_locked: bool = False,
        semitones: float = 0.0,
    ) -> None:
        if start_s < 0.0 or start_s >= DURATION_SEC or len(src) == 0:
            return
        s0 = int(round(start_s * SAMPLE_RATE))
        clip = pitch_shift_var(src, semitones) if abs(semitones) >= 1e-4 else src
        if max_dur_s is not None:
            clip = clip[: max(1, int(round(max_dur_s * SAMPLE_RATE)))]
        avail = TOTAL_SAMPLES - s0
        if avail <= 0:
            return
        if len(clip) > avail:
            clip = clip[:avail]
        clip = apply_fade(clip, fade_in_s, fade_out_s) * db_to_lin(gain_db)

        pan_c = float(np.clip(pan, -1.0, 1.0))
        angle = (pan_c + 1.0) * 0.25 * np.pi
        gl = float(np.cos(angle) * np.sqrt(2.0))
        gr = float(np.sin(angle) * np.sqrt(2.0))
        clip[:, 0] *= gl
        clip[:, 1] *= gr
        buses[bus_name][s0 : s0 + len(clip)] += clip

        cue_log.append({
            "bus": bus_name,
            "shot_id": shot_id,
            "local_frame": local_f,
            "global_sec": round(start_s, 4),
            "telemetry_locked": telemetry_locked,
            "stem": label,
            "gain_db": round(gain_db, 2),
            "pan": round(pan_c, 2),
        })

    # =========================================================================
    # BUS 1: SCORE (precision telemetry-locked automation envelope)
    # =========================================================================
    score_raw = load_wav_abs(SCORE_WAV)
    n_sc = min(TOTAL_SAMPLES, len(score_raw))
    score_bus[:n_sc] = score_raw[:n_sc]

    t_xdim_flip = gsec("shot_17_zero_light_collapse", telemetry["shot_17_zero_light_collapse"]["xdim_flip_frame"])
    t_portal_spawn = gsec("shot_21_unlit_choir_portal_escape", telemetry["shot_21_unlit_choir_portal_escape"]["portal_spawn_frame"])
    t_portal_enter = gsec("shot_21_unlit_choir_portal_escape", telemetry["shot_21_unlit_choir_portal_escape"]["portal_frame"])
    t_wing_sever = gsec("shot_26_shoebill_sever_p2", telemetry["shot_26_shoebill_sever_p2"]["wing_sever_frame"])

    score_env = np.ones(TOTAL_SAMPLES, dtype=np.float32)
    # Act I (0.0-18.0s): breathing dread, sits clearly beneath Act II while keeping LRA <= 12.0 LU
    set_envelope_segment(score_env, 0.00, 18.00, db_to_lin(0.6), db_to_lin(1.2), "lin")
    # Act II (18.0-42.0s): taut kinetic momentum -> gentle push into Blood-Moon choke
    set_envelope_segment(score_env, 18.00, 39.50, db_to_lin(-1.0), db_to_lin(0.0), "lin")
    set_envelope_segment(score_env, 39.50, t_xdim_flip - 0.015, db_to_lin(0.0), db_to_lin(0.5), "lin")
    # HARD ZERO-LIGHT VACUUM GATE at exact telemetry xdim_flip_frame (42.300s)
    set_envelope_segment(score_env, t_xdim_flip - 0.015, t_xdim_flip, db_to_lin(0.5), 0.0, "cos")
    set_envelope_segment(score_env, t_xdim_flip, 44.30, 0.0, 0.0, "lin")
    # Zero-Light Drop stays razor-stark (42.30-45.50s), then stalks upward through X-Dim combat (46.5-55.6s)
    set_envelope_segment(score_env, 44.30, 45.60, 0.0, db_to_lin(-14.0), "cos")
    set_envelope_segment(score_env, 45.60, 47.50, db_to_lin(-14.0), db_to_lin(-4.0), "lin")
    set_envelope_segment(score_env, 47.50, t_portal_spawn - 0.08, db_to_lin(-4.0), db_to_lin(2.0), "lin")
    # Portal spawn swell (55.650s) -> harmonic-minor burst at exact telemetry portal_frame (56.750s)
    set_envelope_segment(score_env, t_portal_spawn - 0.08, t_portal_enter - 0.02, db_to_lin(2.0), db_to_lin(-1.0), "cos")
    set_envelope_segment(score_env, t_portal_enter - 0.02, 60.00, db_to_lin(-1.0), db_to_lin(-0.5), "lin")
    # Act IV Boss Montage (60.0-76.0s): tight controlled energy leaving room for Phase 2 peak
    set_envelope_segment(score_env, 60.00, t_wing_sever - 0.015, db_to_lin(-0.5), db_to_lin(0.2), "lin")
    # HARD WING-SEVER VACUUM GATE at exact telemetry wing_sever_frame (76.000s)
    set_envelope_segment(score_env, t_wing_sever - 0.015, t_wing_sever, db_to_lin(0.2), 0.0, "cos")
    set_envelope_segment(score_env, t_wing_sever, 78.47, 0.0, 0.0, "lin")
    # Phase 2 MAXIMUM CLIMAX RE-ENTRY (78.50-84.00s) — undisputed loudest section!
    set_envelope_segment(score_env, 78.47, 78.50, 0.0, db_to_lin(2.8), "cos")
    set_envelope_segment(score_env, 78.50, 83.96, db_to_lin(2.8), db_to_lin(3.0), "lin")
    # Smash cut to Title Slam (84.000s) -> decays cleanly to exact 0.0 by 91.000s
    set_envelope_segment(score_env, 83.96, 84.00, db_to_lin(3.0), db_to_lin(2.5), "cos")
    set_envelope_segment(score_env, 84.00, 89.00, db_to_lin(2.5), db_to_lin(1.5), "lin")
    set_envelope_segment(score_env, 89.00, 90.98, db_to_lin(1.5), 0.0, "cos")
    set_envelope_segment(score_env, 90.98, 91.50, 0.0, 0.0, "lin")
    # Whisper-thin Dread Coda shimmer (91.50-94.30s) -> dead silence before hard black cut
    set_envelope_segment(score_env, 91.50, 91.80, 0.0, db_to_lin(-7.0), "cos")
    set_envelope_segment(score_env, 91.80, 94.30, db_to_lin(-7.0), 0.0, "cos")
    set_envelope_segment(score_env, 94.30, DURATION_SEC, 0.0, 0.0, "lin")

    score_bus *= score_env[:, None]

    # =========================================================================
    # BUS 2 & 3: TELEMETRY-LOCKED DIEGETIC SFX + AMBIENCE (Acts I-IV)
    # =========================================================================

    # --- ACT I: BREATH & HOOK (0.000-18.000s) ---
    # shot_01_cold_wake (0.000-4.500s)
    place("diegetic_sfx_bus", stem("ambience/cistern_bell.wav"), gsec("shot_01_cold_wake", 6),
          gain_db=-9.5, fade_in_s=0.008, fade_out_s=0.8, shot_id="shot_01_cold_wake", local_f=6, label="ambience/cistern_bell.wav")
    place("ambience_bus", stem("moments/moment_awakening.wav"), gsec("shot_01_cold_wake", 18),
          gain_db=-13.0, fade_in_s=0.2, fade_out_s=0.8, max_dur_s=4.2, shot_id="shot_01_cold_wake", local_f=18, label="moments/moment_awakening.wav")
    place("diegetic_sfx_bus", stem("ambience/wet_drip_01.wav"), 1.25,
          gain_db=-16.0, pan=-0.38, shot_id="shot_01_cold_wake", local_f=75, label="ambience/wet_drip_01.wav")
    place("diegetic_sfx_bus", stem("ambience/wet_drip_02.wav"), 2.85,
          gain_db=-16.5, pan=0.40, shot_id="shot_01_cold_wake", local_f=171, label="ambience/wet_drip_02.wav")
    for idx, f_step in enumerate([56, 86, 118, 150, 182, 214]):
        st_name = f"foley/step_stone_0{(idx % 4) + 1}.wav"
        place("diegetic_sfx_bus", stem(st_name), gsec("shot_01_cold_wake", f_step),
              gain_db=-16.5 + (idx % 3 - 1) * 0.8, pan=-0.10 + 0.04 * (idx % 5),
              semitones=(idx % 3 - 1) * 0.45, shot_id="shot_01_cold_wake", local_f=f_step, label=st_name)
    place("diegetic_sfx_bus", stem("foley/jump_swish.wav"), gsec("shot_01_cold_wake", 238),
          gain_db=-11.5, shot_id="shot_01_cold_wake", local_f=238, label="foley/jump_swish.wav")

    # shot_02_lantern_boundary (4.500-9.000s)
    place("diegetic_sfx_bus", stem("foley/land_soft.wav"), gsec("shot_02_lantern_boundary", 3),
          gain_db=-12.5, shot_id="shot_02_lantern_boundary", local_f=3, label="foley/land_soft.wav")
    place("diegetic_sfx_bus", stem("xdim/stone_scrape.wav"), gsec("shot_02_lantern_boundary", 42),
          gain_db=-10.5, pan=0.35, shot_id="shot_02_lantern_boundary", local_f=42, label="xdim/stone_scrape.wav")
    place("ambience_bus", stem("ambience/creepy_ambi_groan_01.wav"), gsec("shot_02_lantern_boundary", 120),
          gain_db=-14.5, pan=-0.20, fade_in_s=0.4, fade_out_s=0.8, max_dur_s=3.4, shot_id="shot_02_lantern_boundary", local_f=120, label="ambience/creepy_ambi_groan_01.wav")
    place("diegetic_sfx_bus", stem("foley/melee_slash.wav"), gsec("shot_02_lantern_boundary", 238),
          gain_db=-10.0, shot_id="shot_02_lantern_boundary", local_f=238, label="foley/melee_slash.wav")

    # shot_03_passive_choir_preview (9.000-13.500s)
    place("diegetic_sfx_bus", stem("foley/shard_fire.wav"), gsec("shot_03_passive_choir_preview", 48),
          gain_db=-10.0, pan=-0.10, shot_id="shot_03_passive_choir_preview", local_f=48, label="foley/shard_fire.wav")
    place("diegetic_sfx_bus", stem("xdim/segment_rattle.wav"), gsec("shot_03_passive_choir_preview", 69),
          gain_db=-9.5, pan=0.36, shot_id="shot_03_passive_choir_preview", local_f=69, label="xdim/segment_rattle.wav")
    place("diegetic_sfx_bus", stem("foley/shard_fire.wav"), gsec("shot_03_passive_choir_preview", 136),
          gain_db=-11.0, pan=-0.10, semitones=0.5, shot_id="shot_03_passive_choir_preview", local_f=136, label="foley/shard_fire.wav")
    place("diegetic_sfx_bus", stem("xdim/segment_rattle.wav"), gsec("shot_03_passive_choir_preview", 156),
          gain_db=-10.5, pan=0.36, semitones=-0.4, shot_id="shot_03_passive_choir_preview", local_f=156, label="xdim/segment_rattle.wav")
    place("ambience_bus", stem("moments/moment_vista_hollow.wav"), gsec("shot_03_passive_choir_preview", 160),
          gain_db=-12.0, fade_in_s=0.3, fade_out_s=0.6, max_dur_s=1.8, shot_id="shot_03_passive_choir_preview", local_f=160, label="moments/moment_vista_hollow.wav")

    # shot_04_card_light_is_safety (13.500-15.500s)
    place("diegetic_sfx_bus", stem("foley/shrine_vigil_chime.wav"), gsec("shot_04_card_light_is_safety", 0),
          gain_db=-12.0, fade_in_s=0.01, fade_out_s=0.8, max_dur_s=2.0, shot_id="shot_04_card_light_is_safety", local_f=0, label="foley/shrine_vigil_chime.wav")

    # shot_05_corpse_consume_hook (15.500-18.000s) — telemetry hitstop f=7
    hs05 = telemetry["shot_05_corpse_consume_hook"]["hitstop_frames"][0]
    place("diegetic_sfx_bus", stem("foley/melee_slash.wav"), gsec("shot_05_corpse_consume_hook", hs05 - 2),
          gain_db=-9.0, shot_id="shot_05_corpse_consume_hook", local_f=hs05 - 2, label="foley/melee_slash.wav")
    place("diegetic_sfx_bus", stem("foley/flesh_impact.wav"), gsec("shot_05_corpse_consume_hook", hs05),
          gain_db=-7.5, telemetry_locked=True, shot_id="shot_05_corpse_consume_hook", local_f=hs05, label="foley/flesh_impact.wav")
    place("diegetic_sfx_bus", stem("foley/bayer_dissolve.wav"), gsec("shot_05_corpse_consume_hook", 44),
          gain_db=-9.5, shot_id="shot_05_corpse_consume_hook", local_f=44, label="foley/bayer_dissolve.wav")
    place("diegetic_sfx_bus", stem("foley/mv_shapeshift_morph.wav"), gsec("shot_05_corpse_consume_hook", 126),
          gain_db=-6.8, shot_id="shot_05_corpse_consume_hook", local_f=126, label="foley/mv_shapeshift_morph.wav")
    # Act II transition riser
    place("impact_riser_bus", make_riser(60.0, 260.0, 0.58, noise_amt=0.25, seed=101), 17.41,
          gain_db=-12.0, fade_in_s=0.02, fade_out_s=0.015, shot_id="shot_05_corpse_consume_hook", label="synth/riser_act2")

    # --- ACT II: KINETIC MOMENTUM & 4 BIOMES (18.000-42.000s) ---
    # shot_06_roach_360_crawl (18.000-20.500s)
    place("diegetic_sfx_bus", stem("foley/bulkhead_slam.wav"), 18.00,
          gain_db=-7.5, fade_in_s=0.002, shot_id="shot_06_roach_360_crawl", local_f=0, label="foley/bulkhead_slam.wav")
    place("impact_riser_bus", make_sub_drop(82.0, 32.0, 0.65, decay=4.2), 18.00,
          gain_db=-10.0, fade_in_s=0.004, shot_id="shot_06_roach_360_crawl", local_f=0, label="synth/sub_drop_act2")
    for idx, f_step in enumerate([36, 52, 68, 84]):
        place("diegetic_sfx_bus", stem(f"foley/step_stone_0{(idx % 4) + 1}.wav"), gsec("shot_06_roach_360_crawl", f_step),
              gain_db=-15.5, pan=0.14, semitones=1.8 + idx * 0.25, shot_id="shot_06_roach_360_crawl", local_f=f_step, label="foley/step_stone_roach")
    place("diegetic_sfx_bus", stem("foley/turn_whip.wav"), gsec("shot_06_roach_360_crawl", 88),
          gain_db=-11.0, shot_id="shot_06_roach_360_crawl", local_f=88, label="foley/turn_whip.wav")

    # shot_07_bat_sonar_cavern (20.500-23.000s)
    place("diegetic_sfx_bus", stem("foley/mv_shapeshift_morph.wav"), gsec("shot_07_bat_sonar_cavern", 2),
          gain_db=-8.5, shot_id="shot_07_bat_sonar_cavern", local_f=2, label="foley/mv_shapeshift_morph.wav")
    place("ambience_bus", stem("foley/mv_updraft_gust.wav"), gsec("shot_07_bat_sonar_cavern", 10),
          gain_db=-14.0, fade_in_s=0.1, fade_out_s=0.4, max_dur_s=2.2, shot_id="shot_07_bat_sonar_cavern", local_f=10, label="foley/mv_updraft_gust.wav")
    place("diegetic_sfx_bus", stem("foley/mv_sonar_echo.wav"), gsec("shot_07_bat_sonar_cavern", 38),
          gain_db=-8.0, pan=-0.25, max_dur_s=1.5, shot_id="shot_07_bat_sonar_cavern", local_f=38, label="foley/mv_sonar_echo.wav")
    place("diegetic_sfx_bus", stem("foley/mv_sonar_echo.wav"), gsec("shot_07_bat_sonar_cavern", 92),
          gain_db=-10.0, pan=0.25, semitones=1.0, max_dur_s=0.95, shot_id="shot_07_bat_sonar_cavern", local_f=92, label="foley/mv_sonar_echo.wav")

    # shot_08_card_consume_wear (23.000-24.500s)
    place("diegetic_sfx_bus", stem("foley/bulkhead_slam.wav"), gsec("shot_08_card_consume_wear", 0),
          gain_db=-7.5, fade_in_s=0.002, shot_id="shot_08_card_consume_wear", local_f=0, label="foley/bulkhead_slam.wav")
    place("impact_riser_bus", make_cut_thump(88.0, 32.0, 0.24), gsec("shot_08_card_consume_wear", 0),
          gain_db=-11.5, fade_in_s=0.002, shot_id="shot_08_card_consume_wear", local_f=0, label="synth/cut_thump_card2")
    place("diegetic_sfx_bus", stem("foley/gear_tendon_snap.wav"), gsec("shot_08_card_consume_wear", 45),
          gain_db=-7.5, max_dur_s=0.72, shot_id="shot_08_card_consume_wear", local_f=45, label="foley/gear_tendon_snap.wav")

    # shot_09_mole_seam_burst (24.500-27.000s)
    place("diegetic_sfx_bus", stem("foley/mv_shapeshift_morph.wav"), gsec("shot_09_mole_seam_burst", 4),
          gain_db=-8.5, semitones=-1.5, shot_id="shot_09_mole_seam_burst", local_f=4, label="foley/mv_shapeshift_morph.wav")
    place("diegetic_sfx_bus", stem("foley/mv_burrow_breach.wav"), gsec("shot_09_mole_seam_burst", 112),
          gain_db=-6.2, max_dur_s=0.80, shot_id="shot_09_mole_seam_burst", local_f=112, label="foley/mv_burrow_breach.wav")
    place("impact_riser_bus", make_cut_thump(80.0, 28.0, 0.30), gsec("shot_09_mole_seam_burst", 112),
          gain_db=-10.5, fade_in_s=0.002, shot_id="shot_09_mole_seam_burst", local_f=112, label="synth/cut_thump_breach")

    # shot_10_rat_predator_sprint (27.000-29.500s)
    place("ambience_bus", stem("voices/evp_rat_chitter.wav"), gsec("shot_10_rat_predator_sprint", 6),
          gain_db=-12.5, pan=0.22, max_dur_s=1.45, shot_id="shot_10_rat_predator_sprint", local_f=6, label="voices/evp_rat_chitter.wav")
    place("diegetic_sfx_bus", stem("foley/jump_swish.wav"), gsec("shot_10_rat_predator_sprint", 12),
          gain_db=-11.0, shot_id="shot_10_rat_predator_sprint", local_f=12, label="foley/jump_swish.wav")
    place("diegetic_sfx_bus", stem("foley/jump_swish.wav"), gsec("shot_10_rat_predator_sprint", 64),
          gain_db=-10.5, semitones=0.8, shot_id="shot_10_rat_predator_sprint", local_f=64, label="foley/jump_swish.wav")
    place("diegetic_sfx_bus", stem("foley/mv_shapeshift_morph.wav"), gsec("shot_10_rat_predator_sprint", 118),
          gain_db=-9.5, max_dur_s=0.52, shot_id="shot_10_rat_predator_sprint", local_f=118, label="foley/mv_shapeshift_morph.wav")

    # shot_11_p10_cyan_parry_plate (29.500-32.500s) — LIVE TELEMETRY PARRY f=46, hitstop f=127
    p10_parry = telemetry["shot_11_p10_cyan_parry_plate"]["parry_frames"][0]
    p10_rip = telemetry["shot_11_p10_cyan_parry_plate"]["hitstop_frames"][1]
    place("diegetic_sfx_bus", stem("foley/parry_glint_cue.wav"), gsec("shot_11_p10_cyan_parry_plate", p10_parry - 14),
          gain_db=-6.5, shot_id="shot_11_p10_cyan_parry_plate", local_f=p10_parry - 14, label="foley/parry_glint_cue.wav")
    place("diegetic_sfx_bus", stem("foley/parry_clang_impact.wav"), gsec("shot_11_p10_cyan_parry_plate", p10_parry),
          gain_db=-3.5, telemetry_locked=True, shot_id="shot_11_p10_cyan_parry_plate", local_f=p10_parry, label="foley/parry_clang_impact.wav")
    place("impact_riser_bus", make_sub_drop(88.0, 34.0, 0.48, decay=5.5), gsec("shot_11_p10_cyan_parry_plate", p10_parry),
          gain_db=-9.5, telemetry_locked=True, shot_id="shot_11_p10_cyan_parry_plate", local_f=p10_parry, label="synth/sub_parry_p10")
    place("diegetic_sfx_bus", stem("foley/mv_cache_unlock.wav"), gsec("shot_11_p10_cyan_parry_plate", p10_parry + 12),
          gain_db=-8.5, pan=-0.22, shot_id="shot_11_p10_cyan_parry_plate", local_f=p10_parry + 12, label="foley/mv_cache_unlock.wav")
    place("diegetic_sfx_bus", stem("foley/melee_slash.wav"), gsec("shot_11_p10_cyan_parry_plate", p10_rip - 2),
          gain_db=-8.0, shot_id="shot_11_p10_cyan_parry_plate", local_f=p10_rip - 2, label="foley/melee_slash.wav")
    place("diegetic_sfx_bus", stem("foley/flesh_impact.wav"), gsec("shot_11_p10_cyan_parry_plate", p10_rip),
          gain_db=-7.0, telemetry_locked=True, shot_id="shot_11_p10_cyan_parry_plate", local_f=p10_rip, label="foley/flesh_impact.wav")

    # shot_12_biome_black_lake (32.500-34.500s)
    place("ambience_bus", loop_fill(stem("ambience/biome_lake_ambience.wav"), 2.0), 32.50,
          gain_db=-12.0, fade_in_s=0.08, fade_out_s=0.18, shot_id="shot_12_biome_black_lake", local_f=0, label="ambience/biome_lake_ambience.wav")
    place("diegetic_sfx_bus", stem("foley/mv_hazard_undertow.wav"), gsec("shot_12_biome_black_lake", 30),
          gain_db=-9.5, max_dur_s=1.3, shot_id="shot_12_biome_black_lake", local_f=30, label="foley/mv_hazard_undertow.wav")
    place("diegetic_sfx_bus", stem("foley/jump_swish.wav"), gsec("shot_12_biome_black_lake", 60),
          gain_db=-10.0, shot_id="shot_12_biome_black_lake", local_f=60, label="foley/jump_swish.wav")
    place("diegetic_sfx_bus", stem("foley/melee_slash.wav"), gsec("shot_12_biome_black_lake", 82),
          gain_db=-8.5, shot_id="shot_12_biome_black_lake", local_f=82, label="foley/melee_slash.wav")

    # shot_13_biome_rot_forest (34.500-36.000s) — LIVE TELEMETRY hitstops f=23, f=61
    place("impact_riser_bus", make_cut_thump(86.0, 32.0, 0.22), 34.50,
          gain_db=-11.0, fade_in_s=0.002, shot_id="shot_13_biome_rot_forest", local_f=0, label="synth/cut_thump_forest")
    place("ambience_bus", loop_fill(stem("ambience/biome_forest_ambience.wav"), 1.5), 34.50,
          gain_db=-12.0, fade_in_s=0.06, fade_out_s=0.14, shot_id="shot_13_biome_rot_forest", local_f=0, label="ambience/biome_forest_ambience.wav")
    for idx, hs in enumerate(telemetry["shot_13_biome_rot_forest"]["hitstop_frames"]):
        place("diegetic_sfx_bus", stem("foley/flesh_impact.wav"), gsec("shot_13_biome_rot_forest", hs),
              gain_db=-7.5, telemetry_locked=True, semitones=idx * 0.4, shot_id="shot_13_biome_rot_forest", local_f=hs, label="foley/flesh_impact.wav")
        place("diegetic_sfx_bus", stem("foley/mv_hazard_spore.wav"), gsec("shot_13_biome_rot_forest", hs),
              gain_db=-10.0, max_dur_s=0.65, telemetry_locked=True, shot_id="shot_13_biome_rot_forest", local_f=hs, label="foley/mv_hazard_spore.wav")

    # shot_14_biome_black_ice (36.000-37.500s)
    place("ambience_bus", loop_fill(stem("ambience/biome_ice_ambience.wav"), 1.5), 36.00,
          gain_db=-12.0, fade_in_s=0.06, fade_out_s=0.14, shot_id="shot_14_biome_black_ice", local_f=0, label="ambience/biome_ice_ambience.wav")
    place("diegetic_sfx_bus", stem("foley/ice_crunch_step.wav"), gsec("shot_14_biome_black_ice", 8),
          gain_db=-10.5, shot_id="shot_14_biome_black_ice", local_f=8, label="foley/ice_crunch_step.wav")
    place("diegetic_sfx_bus", stem("foley/mv_hazard_frost.wav"), gsec("shot_14_biome_black_ice", 26),
          gain_db=-9.5, max_dur_s=0.95, shot_id="shot_14_biome_black_ice", local_f=26, label="foley/mv_hazard_frost.wav")
    place("diegetic_sfx_bus", stem("foley/mv_bridge_crumble.wav"), gsec("shot_14_biome_black_ice", 42),
          gain_db=-7.5, max_dur_s=0.78, shot_id="shot_14_biome_black_ice", local_f=42, label="foley/mv_bridge_crumble.wav")

    # shot_15_p23_sonar_shaft (37.500-39.500s)
    place("diegetic_sfx_bus", stem("foley/mv_updraft_gust.wav"), gsec("shot_15_p23_sonar_shaft", 12),
          gain_db=-10.0, max_dur_s=1.2, shot_id="shot_15_p23_sonar_shaft", local_f=12, label="foley/mv_updraft_gust.wav")
    place("diegetic_sfx_bus", stem("foley/mv_sonar_echo.wav"), gsec("shot_15_p23_sonar_shaft", 28),
          gain_db=-7.5, max_dur_s=1.5, shot_id="shot_15_p23_sonar_shaft", local_f=28, label="foley/mv_sonar_echo.wav")

    # shot_16_biome_blood_moon (39.500-42.000s) — pre-collapse choke at f=144 (41.900s)
    bm_flip_f = telemetry["shot_16_biome_blood_moon"].get("xdim_flip_frame")
    bm_choke_f = int(bm_flip_f) if bm_flip_f is not None else 144
    bm_choke = gsec("shot_16_biome_blood_moon", bm_choke_f)
    place("ambience_bus", loop_fill(stem("ambience/biome_bloodmoon_wind.wav"), t_xdim_flip - 39.50), 39.50,
          gain_db=-9.5, fade_in_s=0.08, fade_out_s=0.04, shot_id="shot_16_biome_blood_moon", local_f=0, label="ambience/biome_bloodmoon_wind.wav")
    place("diegetic_sfx_bus", stem("foley/mv_hazard_eclipse.wav"), gsec("shot_16_biome_blood_moon", 44),
          gain_db=-8.5, max_dur_s=1.4, shot_id="shot_16_biome_blood_moon", local_f=44, label="foley/mv_hazard_eclipse.wav")
    place("diegetic_sfx_bus", stem("foley/hyperglitch_tear.wav"), bm_choke,
          gain_db=-9.0, max_dur_s=0.24, telemetry_locked=(bm_flip_f is not None), shot_id="shot_16_biome_blood_moon", local_f=bm_choke_f, label="foley/hyperglitch_tear.wav")
    # Choking tension riser ending razor-clean 18ms before the Zero-Light snap at 42.300s!
    place("impact_riser_bus", make_riser(55.0, 320.0, 1.15, noise_amt=0.35, seed=202), t_xdim_flip - 1.17,
          gain_db=-9.5, fade_in_s=0.03, fade_out_s=0.015, shot_id="shot_16_biome_blood_moon", label="synth/riser_pre_collapse")

    # --- ACT III: ZERO-LIGHT COLLAPSE (42.000-60.000s) ---
    # shot_17_zero_light_collapse (42.000-45.500s) — HARD SILENCE DROP at xdim_flip_frame=18 (42.300s)
    place("diegetic_sfx_bus", stem("xdim/short_silence.wav"), t_xdim_flip,
          gain_db=-10.0, fade_in_s=0.004, fade_out_s=0.12, max_dur_s=0.85,
          telemetry_locked=True, shot_id="shot_17_zero_light_collapse",
          local_f=telemetry["shot_17_zero_light_collapse"]["xdim_flip_frame"], label="xdim/short_silence.wav")
    # Subtle reaching-hands inhale (whisper-faint so Zero-Light drop stays >= 20 dB below Act IV climax!)
    place("diegetic_sfx_bus", stem("xdim/low_inhale.wav"), gsec("shot_17_zero_light_collapse", 51),
          gain_db=-20.0, pan=0.0, max_dur_s=0.78, shot_id="shot_17_zero_light_collapse", local_f=51, label="xdim/low_inhale.wav")
    place("diegetic_sfx_bus", stem("xdim/dry_click.wav"), gsec("shot_17_zero_light_collapse", 96),
          gain_db=-12.0, pan=0.38, shot_id="shot_17_zero_light_collapse", local_f=96, label="xdim/dry_click.wav")
    place("diegetic_sfx_bus", stem("psycho/heartbeat_thud.wav"), gsec("shot_17_zero_light_collapse", 132),
          gain_db=-20.0, max_dur_s=1.1, shot_id="shot_17_zero_light_collapse", local_f=132, label="psycho/heartbeat_thud.wav")

    # shot_18_card_when_light_dies (45.500-47.500s) — "IT WAKES." slams in at f=36 (46.10s)
    place("diegetic_sfx_bus", stem("psycho/heartbeat_thud.wav"), gsec("shot_18_card_when_light_dies", 0),
          gain_db=-12.5, max_dur_s=0.95, shot_id="shot_18_card_when_light_dies", local_f=0, label="psycho/heartbeat_thud.wav")
    place("diegetic_sfx_bus", stem("psycho/bowed_metal_sting.wav"), gsec("shot_18_card_when_light_dies", 36),
          gain_db=-10.0, fade_in_s=0.03, fade_out_s=0.45, max_dur_s=1.4, shot_id="shot_18_card_when_light_dies", local_f=36, label="psycho/bowed_metal_sting.wav")

    # shot_19_null_hound_pebble_decoy (47.500-50.500s)
    hs19_list = telemetry["shot_19_null_hound_pebble_decoy"].get("hitstop_frames", [])
    hs19 = hs19_list[-1] if hs19_list else 129
    place("ambience_bus", loop_fill(stem("ambience/civic_skull_drone.wav"), 8.0), 47.50,
          gain_db=-13.5, fade_in_s=0.6, fade_out_s=0.6, shot_id="shot_19_null_hound_pebble_decoy", local_f=0, label="ambience/civic_skull_drone.wav")
    place("diegetic_sfx_bus", stem("foley/pickup_vial_clink.wav"), gsec("shot_19_null_hound_pebble_decoy", 42),
          gain_db=-8.5, pan=-0.45, shot_id="shot_19_null_hound_pebble_decoy", local_f=42, label="foley/pickup_vial_clink.wav")
    place("diegetic_sfx_bus", stem("xdim/dry_click.wav"), gsec("shot_19_null_hound_pebble_decoy", 48),
          gain_db=-5.0, pan=0.42, shot_id="shot_19_null_hound_pebble_decoy", local_f=48, label="xdim/dry_click.wav")
    place("diegetic_sfx_bus", stem("foley/jump_swish.wav"), gsec("shot_19_null_hound_pebble_decoy", 84),
          gain_db=-8.5, shot_id="shot_19_null_hound_pebble_decoy", local_f=84, label="foley/jump_swish.wav")
    place("diegetic_sfx_bus", stem("foley/flesh_impact.wav"), gsec("shot_19_null_hound_pebble_decoy", hs19),
          gain_db=-6.5, telemetry_locked=True, shot_id="shot_19_null_hound_pebble_decoy", local_f=hs19, label="foley/flesh_impact.wav")

    # shot_20_wick_leech_spike_chain (50.500-54.500s) — LIVE TELEMETRY hitstops f=[1, 53, 111]
    for hs in telemetry["shot_20_wick_leech_spike_chain"]["hitstop_frames"]:
        place("diegetic_sfx_bus", stem("foley/melee_slash.wav"), gsec("shot_20_wick_leech_spike_chain", hs),
              gain_db=-7.5, telemetry_locked=True, shot_id="shot_20_wick_leech_spike_chain", local_f=hs, label="foley/melee_slash.wav")
    place("diegetic_sfx_bus", stem("xdim/stone_scrape.wav"), gsec("shot_20_wick_leech_spike_chain", 24),
          gain_db=-8.5, pan=0.32, shot_id="shot_20_wick_leech_spike_chain", local_f=24, label="xdim/stone_scrape.wav")
    place("diegetic_sfx_bus", stem("xdim/low_inhale.wav"), gsec("shot_20_wick_leech_spike_chain", 62),
          gain_db=-10.0, pan=0.25, max_dur_s=0.78, shot_id="shot_20_wick_leech_spike_chain", local_f=62, label="xdim/low_inhale.wav")
    place("diegetic_sfx_bus", stem("xdim/death_rattle.wav"), gsec("shot_20_wick_leech_spike_chain", 111),
          gain_db=-3.5, telemetry_locked=True, shot_id="shot_20_wick_leech_spike_chain", local_f=111, label="xdim/death_rattle.wav")
    place("diegetic_sfx_bus", stem("foley/bulkhead_slam.wav"), gsec("shot_20_wick_leech_spike_chain", 174),
          gain_db=-6.0, shot_id="shot_20_wick_leech_spike_chain", local_f=174, label="foley/bulkhead_slam.wav")

    # shot_21_unlit_choir_portal_escape (54.500-60.000s) — LIVE TELEMETRY portal_spawn=69, portal=135
    p_spawn_f = telemetry["shot_21_unlit_choir_portal_escape"]["portal_spawn_frame"]
    p_enter_f = telemetry["shot_21_unlit_choir_portal_escape"]["portal_frame"]
    place("diegetic_sfx_bus", stem("xdim/segment_rattle.wav"), gsec("shot_21_unlit_choir_portal_escape", 12),
          gain_db=-8.0, pan=0.22, shot_id="shot_21_unlit_choir_portal_escape", local_f=12, label="xdim/segment_rattle.wav")
    place("ambience_bus", stem("voices/evp_choir_weep_01.wav"), gsec("shot_21_unlit_choir_portal_escape", 24),
          gain_db=-17.5, max_dur_s=1.0, fade_out_s=0.3, shot_id="shot_21_unlit_choir_portal_escape", local_f=24, label="voices/evp_choir_weep_01.wav")
    # Portal spawn @ 55.650s
    place("diegetic_sfx_bus", stem("foley/hyperglitch_tear.wav"), t_portal_spawn,
          gain_db=-8.0, telemetry_locked=True, shot_id="shot_21_unlit_choir_portal_escape", local_f=p_spawn_f, label="foley/hyperglitch_tear.wav")
    place("diegetic_sfx_bus", stem("foley/shrine_vigil_chime.wav"), t_portal_spawn,
          gain_db=-9.5, max_dur_s=1.8, telemetry_locked=True, shot_id="shot_21_unlit_choir_portal_escape", local_f=p_spawn_f, label="foley/shrine_vigil_chime.wav")
    place("impact_riser_bus", make_riser(65.0, 420.0, max(0.3, t_portal_enter - t_portal_spawn), noise_amt=0.32, seed=303), t_portal_spawn,
          gain_db=-9.5, fade_in_s=0.03, fade_out_s=0.015, telemetry_locked=True, shot_id="shot_21_unlit_choir_portal_escape", local_f=p_spawn_f, label="synth/riser_portal")
    # Portal escape explosion @ exact 56.750s -> 100% Full-Color E Harmonic Minor surge!
    place("diegetic_sfx_bus", stem("foley/door_fade_whoosh.wav"), t_portal_enter - 0.08,
          gain_db=-4.5, max_dur_s=1.2, telemetry_locked=True, shot_id="shot_21_unlit_choir_portal_escape", local_f=p_enter_f, label="foley/door_fade_whoosh.wav")
    place("impact_riser_bus", make_sub_drop(96.0, 32.0, 1.05, decay=2.8), t_portal_enter,
          gain_db=-6.5, telemetry_locked=True, shot_id="shot_21_unlit_choir_portal_escape", local_f=p_enter_f, label="synth/sub_portal_burst")
    place("impact_riser_bus", make_reverse_swell(stem("ambience/cistern_bell.wav"), 0.62), 59.37,
          gain_db=-10.0, fade_in_s=0.04, fade_out_s=0.01, shot_id="shot_21_unlit_choir_portal_escape", label="synth/rev_bell_act4")

    # --- ACT IV: BOSS MONTAGE, WING-SEVER, TITLE SLAM & DREAD CODA (60.000-96.000s) ---
    # shot_22_boss_matriarch_tide (60.000-64.000s) — LIVE TELEMETRY hitstops [48, 137, 234]
    place("diegetic_sfx_bus", stem("foley/bulkhead_slam.wav"), 60.00,
          gain_db=-4.0, fade_in_s=0.002, shot_id="shot_22_boss_matriarch_tide", local_f=0, label="foley/bulkhead_slam.wav")
    place("impact_riser_bus", make_sub_drop(94.0, 28.0, 0.95, decay=2.8), 60.00,
          gain_db=-7.5, fade_in_s=0.004, shot_id="shot_22_boss_matriarch_tide", local_f=0, label="synth/sub_act4_open")
    place("ambience_bus", stem("moments/moment_boss_matriarch.wav"), 60.05,
          gain_db=-13.0, max_dur_s=3.4, fade_out_s=0.45, shot_id="shot_22_boss_matriarch_tide", local_f=3, label="moments/moment_boss_matriarch.wav")
    for idx, hs in enumerate(telemetry["shot_22_boss_matriarch_tide"]["hitstop_frames"]):
        place("diegetic_sfx_bus", stem("foley/melee_slash.wav"), gsec("shot_22_boss_matriarch_tide", hs - 2),
              gain_db=-6.5, shot_id="shot_22_boss_matriarch_tide", local_f=hs - 2, label="foley/melee_slash.wav")
        place("diegetic_sfx_bus", stem("foley/flesh_impact.wav"), gsec("shot_22_boss_matriarch_tide", hs),
              gain_db=-5.0, telemetry_locked=True, semitones=idx * 0.3, shot_id="shot_22_boss_matriarch_tide", local_f=hs, label="foley/flesh_impact.wav")

    # shot_23_boss_ratking_rupture (64.000-68.000s) — LIVE TELEMETRY hitstop [134]
    place("impact_riser_bus", make_cut_thump(92.0, 30.0, 0.25), 64.00,
          gain_db=-8.5, fade_in_s=0.002, shot_id="shot_23_boss_ratking_rupture", local_f=0, label="synth/cut_thump_ratking")
    place("ambience_bus", stem("moments/moment_boss_ratking.wav"), 64.00,
          gain_db=-13.0, max_dur_s=3.4, fade_out_s=0.45, shot_id="shot_23_boss_ratking_rupture", local_f=0, label="moments/moment_boss_ratking.wav")
    place("ambience_bus", stem("voices/evp_rat_chitter.wav"), gsec("shot_23_boss_ratking_rupture", 18),
          gain_db=-12.0, pan=0.25, max_dur_s=1.4, shot_id="shot_23_boss_ratking_rupture", local_f=18, label="voices/evp_rat_chitter.wav")
    place("diegetic_sfx_bus", stem("foley/hyperglitch_tear.wav"), gsec("shot_23_boss_ratking_rupture", 60),
          gain_db=-7.5, shot_id="shot_23_boss_ratking_rupture", local_f=60, label="foley/hyperglitch_tear.wav")
    place("diegetic_sfx_bus", stem("foley/bulkhead_slam.wav"), gsec("shot_23_boss_ratking_rupture", 69),
          gain_db=-4.5, shot_id="shot_23_boss_ratking_rupture", local_f=69, label="foley/bulkhead_slam.wav")
    place("impact_riser_bus", make_sub_drop(96.0, 28.0, 0.85, decay=3.1), gsec("shot_23_boss_ratking_rupture", 69),
          gain_db=-7.5, shot_id="shot_23_boss_ratking_rupture", local_f=69, label="synth/sub_rupture")
    hs23 = telemetry["shot_23_boss_ratking_rupture"]["hitstop_frames"][0]
    place("diegetic_sfx_bus", stem("foley/flesh_impact.wav"), gsec("shot_23_boss_ratking_rupture", hs23),
          gain_db=-5.0, telemetry_locked=True, shot_id="shot_23_boss_ratking_rupture", local_f=hs23, label="foley/flesh_impact.wav")

    # shot_24_boss_choir_cyan_parry (68.000-71.000s) — LIVE TELEMETRY parry f=95, hitstop f=147
    p24 = telemetry["shot_24_boss_choir_cyan_parry"]["parry_frames"][0]
    hs24 = telemetry["shot_24_boss_choir_cyan_parry"]["hitstop_frames"][1]
    place("diegetic_sfx_bus", stem("xdim/segment_rattle.wav"), gsec("shot_24_boss_choir_cyan_parry", 12),
          gain_db=-7.0, shot_id="shot_24_boss_choir_cyan_parry", local_f=12, label="xdim/segment_rattle.wav")
    place("diegetic_sfx_bus", stem("foley/parry_glint_cue.wav"), gsec("shot_24_boss_choir_cyan_parry", p24 - 14),
          gain_db=-5.5, shot_id="shot_24_boss_choir_cyan_parry", local_f=p24 - 14, label="foley/parry_glint_cue.wav")
    place("diegetic_sfx_bus", stem("foley/parry_clang_impact.wav"), gsec("shot_24_boss_choir_cyan_parry", p24),
          gain_db=-2.8, telemetry_locked=True, shot_id="shot_24_boss_choir_cyan_parry", local_f=p24, label="foley/parry_clang_impact.wav")
    place("impact_riser_bus", make_sub_drop(90.0, 32.0, 0.55, decay=4.5), gsec("shot_24_boss_choir_cyan_parry", p24),
          gain_db=-8.5, telemetry_locked=True, shot_id="shot_24_boss_choir_cyan_parry", local_f=p24, label="synth/sub_parry_choir")
    place("diegetic_sfx_bus", stem("foley/flesh_impact.wav"), gsec("shot_24_boss_choir_cyan_parry", hs24),
          gain_db=-5.5, telemetry_locked=True, shot_id="shot_24_boss_choir_cyan_parry", local_f=hs24, label="foley/flesh_impact.wav")

    # shot_25_shoebill_p1_parry (71.000-75.000s) — LIVE TELEMETRY parry f=215
    p25 = telemetry["shot_25_shoebill_p1_parry"]["parry_frames"][0]
    place("ambience_bus", stem("moments/moment_boss_shoebill.wav"), 71.00,
          gain_db=-12.0, max_dur_s=4.5, fade_out_s=0.45, shot_id="shot_25_shoebill_p1_parry", local_f=0, label="moments/moment_boss_shoebill.wav")
    place("diegetic_sfx_bus", stem("psycho/shoebill_sonic_scream.wav"), gsec("shot_25_shoebill_p1_parry", 12),
          gain_db=-6.0, max_dur_s=1.8, shot_id="shot_25_shoebill_p1_parry", local_f=12, label="psycho/shoebill_sonic_scream.wav")
    place("diegetic_sfx_bus", stem("foley/mv_updraft_gust.wav"), gsec("shot_25_shoebill_p1_parry", 100),
          gain_db=-9.5, max_dur_s=1.2, shot_id="shot_25_shoebill_p1_parry", local_f=100, label="foley/mv_updraft_gust.wav")
    place("diegetic_sfx_bus", stem("foley/parry_glint_cue.wav"), gsec("shot_25_shoebill_p1_parry", p25 - 14),
          gain_db=-5.5, shot_id="shot_25_shoebill_p1_parry", local_f=p25 - 14, label="foley/parry_glint_cue.wav")
    place("diegetic_sfx_bus", stem("foley/parry_clang_impact.wav"), gsec("shot_25_shoebill_p1_parry", p25),
          gain_db=-2.8, telemetry_locked=True, shot_id="shot_25_shoebill_p1_parry", local_f=p25, label="foley/parry_clang_impact.wav")
    place("impact_riser_bus", make_sub_drop(92.0, 32.0, 0.50, decay=4.8), gsec("shot_25_shoebill_p1_parry", p25),
          gain_db=-8.5, telemetry_locked=True, shot_id="shot_25_shoebill_p1_parry", local_f=p25, label="synth/sub_parry_shoebill")
    place("diegetic_sfx_bus", stem("foley/jump_swish.wav"), gsec("shot_25_shoebill_p1_parry", 220),
          gain_db=-8.5, max_dur_s=0.31, shot_id="shot_25_shoebill_p1_parry", local_f=220, label="foley/jump_swish.wav")

    # shot_26_shoebill_sever_p2 (75.000-84.000s) — LIVE TELEMETRY wing_sever=60 (76.000s)
    ws_f = telemetry["shot_26_shoebill_sever_p2"]["wing_sever_frame"]
    hs26_list = telemetry["shot_26_shoebill_sever_p2"].get("hitstop_frames", [])
    pre_slash_f = next((f for f in hs26_list if f < ws_f), max(0, ws_f - 6))
    land_wing_f = next((f for f in hs26_list if ws_f < f < 160), 98)
    p2_hits = [f for f in hs26_list if f >= 240]
    # Pre-sever riser choking razor-clean 18ms before 76.000s
    place("impact_riser_bus", make_riser(50.0, 340.0, 0.65, noise_amt=0.34, seed=404), t_wing_sever - 0.67,
          gain_db=-9.0, fade_in_s=0.03, fade_out_s=0.015, shot_id="shot_26_shoebill_sever_p2", label="synth/riser_pre_sever")
    place("diegetic_sfx_bus", stem("foley/melee_slash.wav"), gsec("shot_26_shoebill_sever_p2", pre_slash_f),
          gain_db=-6.0, telemetry_locked=True, shot_id="shot_26_shoebill_sever_p2", local_f=pre_slash_f, label="foley/melee_slash.wav")
    # === THE WING-SEVER HITSTOP (SCORE IS COMPLETELY MUTED 76.000-78.470s) ===
    place("diegetic_sfx_bus", stem("foley/shoebill_wing_sever.wav"), t_wing_sever,
          gain_db=-1.5, fade_in_s=0.003, fade_out_s=0.18, telemetry_locked=True,
          shot_id="shot_26_shoebill_sever_p2", local_f=ws_f, label="foley/shoebill_wing_sever.wav")
    place("ambience_bus", stem("moments/moment_wing_sever.wav"), t_wing_sever + 0.02,
          gain_db=-12.5, max_dur_s=2.35, fade_in_s=0.05, fade_out_s=0.55, telemetry_locked=True,
          shot_id="shot_26_shoebill_sever_p2", local_f=ws_f + 1, label="moments/moment_wing_sever.wav")
    place("impact_riser_bus", make_sub_drop(108.0, 25.0, 1.45, decay=2.4), t_wing_sever,
          gain_db=-5.0, fade_in_s=0.003, telemetry_locked=True,
          shot_id="shot_26_shoebill_sever_p2", local_f=ws_f, label="synth/sub_drop_wing_sever")
    # Severed wing slam
    place("diegetic_sfx_bus", stem("foley/land_heavy.wav"), gsec("shot_26_shoebill_sever_p2", land_wing_f),
          gain_db=-5.0, telemetry_locked=True, shot_id="shot_26_shoebill_sever_p2", local_f=land_wing_f, label="foley/land_heavy.wav")

    # === PHASE 2 CLIMAX RE-ENTRY @ 78.500s ===
    place("impact_riser_bus", make_sub_drop(104.0, 26.0, 1.25, decay=2.3), 78.50,
          gain_db=-3.5, fade_in_s=0.004, shot_id="shot_26_shoebill_sever_p2", local_f=210, label="synth/sub_phase2_reentry")
    place("diegetic_sfx_bus", stem("foley/bulkhead_slam.wav"), 78.50,
          gain_db=-3.0, fade_in_s=0.002, shot_id="shot_26_shoebill_sever_p2", local_f=210, label="foley/bulkhead_slam.wav")
    place("diegetic_sfx_bus", stem("foley/shoebill_rubble_rip.wav"), gsec("shot_26_shoebill_sever_p2", 240),
          gain_db=-2.8, shot_id="shot_26_shoebill_sever_p2", local_f=240, label="foley/shoebill_rubble_rip.wav")
    place("diegetic_sfx_bus", stem("foley/mv_bridge_crumble.wav"), gsec("shot_26_shoebill_sever_p2", 248),
          gain_db=-6.5, shot_id="shot_26_shoebill_sever_p2", local_f=248, label="foley/mv_bridge_crumble.wav")
    for idx, hs in enumerate(p2_hits[:4]):
        place("diegetic_sfx_bus", stem("foley/parry_clang_impact.wav" if idx == 0 else "foley/flesh_impact.wav"),
              gsec("shot_26_shoebill_sever_p2", hs), gain_db=-3.5, telemetry_locked=True,
              shot_id="shot_26_shoebill_sever_p2", local_f=hs,
              label="foley/parry_clang_impact.wav" if idx == 0 else "foley/flesh_impact.wav")
    place("diegetic_sfx_bus", stem("foley/shoebill_bill_clack.wav"), gsec("shot_26_shoebill_sever_p2", 486),
          gain_db=-3.2, max_dur_s=0.78, shot_id="shot_26_shoebill_sever_p2", local_f=486, label="foley/shoebill_bill_clack.wav")
    place("impact_riser_bus", make_riser(68.0, 380.0, 0.55, noise_amt=0.35, seed=505), 83.43,
          gain_db=-8.5, fade_in_s=0.02, fade_out_s=0.015, shot_id="shot_26_shoebill_sever_p2", label="synth/riser_title_slam")

    # shot_27_title_slam (84.000-91.500s) — "THE LOST HUSK"
    place("diegetic_sfx_bus", stem("foley/melee_slash.wav"), 84.00,
          gain_db=-4.5, pan=-0.38, shot_id="shot_27_title_slam", local_f=0, label="foley/melee_slash.wav")
    place("diegetic_sfx_bus", stem("foley/melee_slash.wav"), 84.11,
          gain_db=-5.0, pan=0.38, semitones=0.5, shot_id="shot_27_title_slam", local_f=7, label="foley/melee_slash.wav")
    place("impact_riser_bus", make_sub_drop(84.0, 24.0, 2.30, decay=1.9), 84.00,
          gain_db=-4.0, fade_in_s=0.004, shot_id="shot_27_title_slam", local_f=0, label="synth/sub_title_slam")
    place("diegetic_sfx_bus", stem("ambience/cistern_bell.wav"), 84.13,
          gain_db=-4.0, max_dur_s=3.6, fade_out_s=1.2, shot_id="shot_27_title_slam", local_f=8, label="ambience/cistern_bell.wav")
    place("diegetic_sfx_bus", stem("foley/hyperglitch_tear.wav"), 84.17,
          gain_db=-10.0, shot_id="shot_27_title_slam", local_f=10, label="foley/hyperglitch_tear.wav")
    place("diegetic_sfx_bus", stem("moments/death_toll.wav"), 84.40,
          gain_db=-4.5, max_dur_s=4.2, fade_out_s=1.4, shot_id="shot_27_title_slam", local_f=24, label="moments/death_toll.wav")

    # shot_28_dread_coda_grief_lantern (91.500-96.000s) — false-beacon betrayal -> HARD BLACK 95.500s
    place("ambience_bus", stem("psycho/uncomfortable_beep_pulse.wav"), gsec("shot_28_dread_coda_grief_lantern", 12),
          gain_db=-16.5, max_dur_s=2.2, fade_out_s=0.35, shot_id="shot_28_dread_coda_grief_lantern", local_f=12, label="psycho/uncomfortable_beep_pulse.wav")
    place("diegetic_sfx_bus", stem("foley/step_stone_03.wav"), gsec("shot_28_dread_coda_grief_lantern", 66),
          gain_db=-16.0, pan=-0.06, shot_id="shot_28_dread_coda_grief_lantern", local_f=66, label="foley/step_stone_03.wav")
    place("diegetic_sfx_bus", stem("foley/step_stone_04.wav"), gsec("shot_28_dread_coda_grief_lantern", 114),
          gain_db=-16.0, pan=0.06, shot_id="shot_28_dread_coda_grief_lantern", local_f=114, label="foley/step_stone_04.wav")
    place("ambience_bus", stem("psycho/flatline_sag.wav"), gsec("shot_28_dread_coda_grief_lantern", 176),
          gain_db=-11.5, max_dur_s=1.05, fade_out_s=0.08, shot_id="shot_28_dread_coda_grief_lantern", local_f=176, label="psycho/flatline_sag.wav")
    place("diegetic_sfx_bus", stem("xdim/dry_click.wav"), gsec("shot_28_dread_coda_grief_lantern", 228),
          gain_db=-5.0, pan=0.0, shot_id="shot_28_dread_coda_grief_lantern", local_f=228, label="xdim/dry_click.wav")
    place("diegetic_sfx_bus", stem("xdim/short_silence.wav"), gsec("shot_28_dread_coda_grief_lantern", 240),
          gain_db=-10.0, max_dur_s=0.14, fade_in_s=0.002, fade_out_s=0.04,
          shot_id="shot_28_dread_coda_grief_lantern", local_f=240, label="xdim/short_silence.wav")

    # =========================================================================
    # HARD SILENCE WINDOWS (prevent any bleed/tail across blackout boundaries)
    # =========================================================================
    def mute_bus_window(bus: np.ndarray, t0: float, t1: float, edge_ms: float = 10.0) -> None:
        i0 = max(0, int(round(t0 * SAMPLE_RATE)))
        i1 = min(TOTAL_SAMPLES, int(round(t1 * SAMPLE_RATE)))
        fade_n = min(i1 - i0, max(1, int(round((edge_ms / 1000.0) * SAMPLE_RATE))))
        if i1 <= i0:
            return
        if i0 > fade_n:
            bus[i0 - fade_n : i0] *= np.cos(np.linspace(0.0, 0.5 * np.pi, fade_n, dtype=np.float32))[:, None]
        bus[i0:i1] = 0.0

    # Zero-Light vacuum on ambience bus (42.30-44.15s)
    mute_bus_window(amb_bus, t_xdim_flip, 44.15, edge_ms=12.0)
    # Pre-coda pure black silence (91.00-91.50s)
    mute_bus_window(amb_bus, 90.95, 91.52, edge_ms=25.0)
    mute_bus_window(sfx_bus, 90.95, 91.52, edge_ms=25.0)
    mute_bus_window(imp_bus, 90.95, 91.52, edge_ms=25.0)
    # Final hard black end (95.66-96.00s)
    mute_bus_window(amb_bus, 95.50, DURATION_SEC, edge_ms=8.0)
    mute_bus_window(sfx_bus, 95.65, DURATION_SEC, edge_ms=20.0)
    mute_bus_window(imp_bus, 95.50, DURATION_SEC, edge_ms=8.0)

    # Sum 4 buses
    premaster = score_bus + amb_bus + sfx_bus + imp_bus
    pre_peak = float(np.max(np.abs(premaster)))
    premaster = soft_knee_limit(premaster, PREMASTER_LIMIT_DB, knee_db=-3.2)

    # Tiny fade-in at sample 0 to guarantee zero DC click
    fi = int(round(0.008 * SAMPLE_RATE))
    premaster[:fi] *= np.sin(np.linspace(0.0, 0.5 * np.pi, fi, dtype=np.float32))[:, None]

    # Save premaster (float32 IEEE WAV preserves full dynamic precision for loudnorm)
    wavfile.write(PREMASTER_WAV, SAMPLE_RATE, premaster.astype(np.float32))

    # Save cue manifest
    with open(CUES_JSON, "w", encoding="utf-8") as f:
        json.dump(
            {
                "duration_sec": DURATION_SEC,
                "sample_rate": SAMPLE_RATE,
                "total_samples": TOTAL_SAMPLES,
                "cue_count": len(cue_log),
                "telemetry_locks": {
                    "xdim_flip_sec": round(t_xdim_flip, 4),
                    "portal_spawn_sec": round(t_portal_spawn, 4),
                    "portal_enter_sec": round(t_portal_enter, 4),
                    "p10_parry_sec": round(gsec("shot_11_p10_cyan_parry_plate", p10_parry), 4),
                    "choir_parry_sec": round(gsec("shot_24_boss_choir_cyan_parry", p24), 4),
                    "shoebill_parry_sec": round(gsec("shot_25_shoebill_p1_parry", p25), 4),
                    "wing_sever_sec": round(t_wing_sever, 4),
                },
                "cues": cue_log,
            },
            f,
            indent=2,
        )

    # Print premaster bus diagnostics
    print(f"PREMASTER_OK wav={PREMASTER_WAV} cues={len(cue_log)} pre_peak={lin_to_db(pre_peak):+.2f}dBFS")
    for label, a, b in [
        ("Act I Breath", 0.0, 18.0),
        ("Act II Kinetic", 18.0, 42.0),
        ("Act III Drop", 42.3, 45.5),
        ("Act III Void", 42.3, 55.65),
        ("Act III Surge", 56.75, 60.0),
        ("Act IV Bosses", 60.0, 75.95),
        ("Wing-Sever Notch", 76.15, 78.40),
        ("Act IV Climax P2", 78.5, 84.0),
        ("Title Slam", 84.0, 91.0),
        ("Dread Coda", 91.5, 95.5),
    ]:
        print(f"  premaster {label:18s} ({a:5.2f}-{b:5.2f}s): {rms_db(premaster, a, b):+6.2f} dBFS RMS")

    # =========================================================================
    # 2-PASS FFMPEG LOUDNORM MASTERING (strictly linear mode when possible)
    # =========================================================================
    p1_cmd = [
        "ffmpeg", "-hide_banner", "-nostats", "-i", PREMASTER_WAV,
        "-af", f"loudnorm=I={TARGET_I}:TP={TARGET_TP}:LRA={TARGET_LRA}:print_format=json",
        "-f", "null", "-",
    ]
    p1 = subprocess.run(p1_cmd, capture_output=True, text=True, check=True)
    m = re.search(r'\{\s*"input_i"[\s\S]*?\}', p1.stderr)
    if not m:
        raise RuntimeError(f"Could not parse loudnorm pass 1 JSON:\n{p1.stderr}")
    ln = json.loads(m.group(0))
    print("LOUDNORM_PASS1:", json.dumps(ln))

    # Build linear pass 2 filter chain (transparent true-peak limiter <= -1.5 dBTP)
    af = (
        f"loudnorm=I={TARGET_I}:TP={TARGET_TP}:LRA={TARGET_LRA}:linear=true:"
        f"measured_I={ln['input_i']}:measured_TP={ln['input_tp']}:"
        f"measured_LRA={ln['input_lra']}:measured_thresh={ln['input_thresh']}:"
        f"offset={ln['target_offset']}:print_format=json,"
        f"aresample={SAMPLE_RATE},"
        f"alimiter=limit={LIMITER_CEIL_DB}dB:attack=2:release=40:level=disabled,"
        f"atrim=0:{DURATION_SEC},asetpts=PTS-STARTPTS"
    )
    p2_cmd = [
        "ffmpeg", "-hide_banner", "-nostats", "-y", "-i", PREMASTER_WAV,
        "-af", af, "-c:a", "pcm_s16le", "-ar", str(SAMPLE_RATE), "-ac", "2", MASTER_WAV,
    ]
    p2 = subprocess.run(p2_cmd, capture_output=True, text=True, check=True)
    m2 = re.search(r'\{\s*"input_i"[\s\S]*?\}', p2.stderr)
    if m2:
        print("LOUDNORM_PASS2:", json.dumps(json.loads(m2.group(0))))

    # Read back final master for exact sample count & hygiene check
    sr_out, out_i16 = wavfile.read(MASTER_WAV)
    assert sr_out == SAMPLE_RATE, f"Expected {SAMPLE_RATE}Hz, got {sr_out}"
    if len(out_i16) != TOTAL_SAMPLES:
        raise RuntimeError(f"Master sample count {len(out_i16)} != {TOTAL_SAMPLES}")
    out_f = out_i16.astype(np.float32) / 32768.0
    clipped = int(np.sum(np.abs(out_f) >= 0.9999))
    pk_db = lin_to_db(float(np.max(np.abs(out_f))))
    print(f"MASTER_AUDIO_OK wav={MASTER_WAV} samples={len(out_i16)} dur={len(out_i16)/sr_out:.3f}s peak={pk_db:+.2f}dBFS clipped={clipped}")
    if clipped > 0:
        raise RuntimeError(f"Detected {clipped} clipped samples in master")


if __name__ == "__main__":
    main()
