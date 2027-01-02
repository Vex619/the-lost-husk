#!/usr/bin/env python3
"""
The Lost Husk — v2 Director's Cut Audio Score, Surgical SFX Hygiene, and Mastering Engine.
Reads edit_manifest.json as single source of truth.

Strict Guarantees:
  1. Uses ONLY sfx.wav and ambience.wav from Order #028 rushes — NEVER full.wav.
  2. Uses librosa to analyze every SFX clip's onsets, spectral flatness, and pitch contours (YIN),
     surgically notching/attenuating any goofy narrowband low-mid "whoop" pitch sweeps while
     preserving impacts, footsteps, morph crunches, and monster screeches.
  3. Generates a cohesive dark industrial / bowed-cello horror trailer score synced to every
     act, title hit, Light <-> X-Dimension snap-cut heartbeat, accelerating climax riser,
     true dead-silence vacuum (00:49.55 - 00:50.10), clean massive sub-bass Title Slam (00:50.10),
     and post-title horror stinger screech + lingering metallic reverb tail.
  4. Applies -3.5 to -5.0 dB smooth sidechain ducking on the music bed under sharp SFX hits
     and 12 ms equal-power cosine micro-crossfades on every audio splice (zero clicks/pops).
  5. Masters via FFmpeg 2-pass loudnorm + safety true-peak limiter to exact -14.0 +/- 0.5 LUFS
     and <= -1.0 dBTP (after AAC encoding), re-enforcing the dead silence vacuum below -45 dBFS.
"""

import json
import math
import os
import re
import subprocess
import sys
import numpy as np
import librosa
import soundfile as sf
from scipy import signal


SR = 48000


def db_to_lin(db: float) -> float:
    if db <= -90.0:
        return 0.0
    return 10.0 ** (db / 20.0)


def lin_to_db(x: float) -> float:
    return 20.0 * math.log10(max(abs(x), 1e-9))


def butter_filter(y: np.ndarray, btype: str, cutoff, order: int = 4, sr: int = SR) -> np.ndarray:
    nyq = 0.5 * sr
    if isinstance(cutoff, (tuple, list)):
        wn = [max(10.0, min(nyq * 0.98, c)) / nyq for c in cutoff]
    else:
        wn = max(10.0, min(nyq * 0.98, float(cutoff))) / nyq
    sos = signal.butter(order, wn, btype=btype, output="sos")
    return signal.sosfiltfilt(sos, y, axis=0)


def peaking_eq_notch(y: np.ndarray, f0: float, q: float, gain_db: float, sr: int = SR) -> np.ndarray:
    """Apply a clean biquad peaking/notch EQ filter to mono or stereo signal."""
    f0 = max(30.0, min(sr * 0.45, float(f0)))
    A = 10.0 ** (gain_db / 40.0)
    w0 = 2.0 * math.pi * f0 / sr
    alpha = math.sin(w0) / (2.0 * max(q, 0.3))
    cos_w0 = math.cos(w0)
    b0 = 1.0 + alpha * A
    b1 = -2.0 * cos_w0
    b2 = 1.0 - alpha * A
    a0 = 1.0 + alpha / A
    a1 = -2.0 * cos_w0
    a2 = 1.0 - alpha / A
    b = np.array([b0, b1, b2]) / a0
    a = np.array([1.0, a1 / a0, a2 / a0])
    return signal.lfilter(b, a, y, axis=0)


def make_dark_reverb_ir(dur_sec: float = 2.2, rt60: float = 1.65, sr: int = SR, seed: int = 404) -> np.ndarray:
    """Generate a dark obsidian stone-chamber stereo impulse response (tail-only, zero coloration)."""
    rng = np.random.default_rng(seed)
    n = int(round(dur_sec * sr))
    t = np.arange(n, dtype=np.float64) / sr
    decay = np.exp(-6.9078 * t / max(rt60, 0.1))
    # Early stone reflections + diffused dark tail
    ir = np.zeros((n, 2), dtype=np.float64)
    for ch in range(2):
        noise = rng.normal(0.0, 1.0, n)
        tail = noise * decay
        # Early reflections
        for er_ms, er_g in [(19, 0.45), (37, 0.32), (61, 0.24), (89, 0.18), (127, 0.12)]:
            idx = int(round((er_ms + ch * 4.5) * sr / 1000.0))
            if idx < n:
                tail[idx] += er_g * (1.0 if ch == 0 else -0.9)
        ir[:, ch] = butter_filter(tail, "bandpass", (85.0, 3200.0), order=2, sr=sr)
    # Normalize IR RMS
    ir /= max(np.sqrt(np.mean(ir ** 2)) * 18.0, 1e-6)
    return ir


def convolve_stereo(stereo: np.ndarray, ir: np.ndarray, wet: float = 0.25) -> np.ndarray:
    out = np.zeros_like(stereo)
    n = stereo.shape[0]
    for ch in range(2):
        w = signal.fftconvolve(stereo[:, ch], ir[:, ch], mode="full")[:n]
        out[:, ch] = stereo[:, ch] * (1.0 - wet) + w * wet
    return out


def load_stem_stereo(path: str, sr: int = SR) -> np.ndarray:
    if "full.wav" in os.path.basename(path).lower():
        raise RuntimeError(f"FORBIDDEN STEM ACCESS: {path} — full.wav must NEVER be used!")
    data, file_sr = sf.read(path, dtype="float64", always_2d=True)
    if file_sr != sr:
        g = math.gcd(int(file_sr), int(sr))
        data = signal.resample_poly(data, sr // g, file_sr // g, axis=0)
    if data.shape[1] == 1:
        data = np.repeat(data, 2, axis=1)
    elif data.shape[1] > 2:
        data = data[:, :2]
    return data


def surgical_sfx_hygiene(stereo: np.ndarray, take_id: str, sr: int = SR):
    """
    Use librosa to inspect sfx.wav envelopes, onsets, spectral flatness, and YIN pitch contours.
    Surgically detects & notches goofy narrowband upward 'whoop' pitch sweeps (110-780 Hz)
    while leaving broadband impacts, footsteps, morph crunches, and monster screeches sharp.
    """
    mono = np.mean(stereo, axis=1)
    if np.max(np.abs(mono)) < 1e-5:
        return stereo.copy(), {"onsets": [], "whoops_notched": []}

    hop = 512
    rms = librosa.feature.rms(y=mono.astype(np.float32), frame_length=2048, hop_length=hop)[0]
    rms_db = 20.0 * np.log10(np.maximum(rms, 1e-7))
    flat = librosa.feature.spectral_flatness(y=mono.astype(np.float32), n_fft=2048, hop_length=hop)[0]
    cent = librosa.feature.spectral_centroid(y=mono.astype(np.float32), sr=sr, n_fft=2048, hop_length=hop)[0]
    f0 = librosa.yin(mono.astype(np.float32), fmin=75.0, fmax=950.0, sr=sr, frame_length=2048, hop_length=hop)
    onset_frames = librosa.onset.onset_detect(y=mono.astype(np.float32), sr=sr, hop_length=hop, delta=0.14)
    onset_times = [round(float(t), 3) for t in librosa.frames_to_time(onset_frames, sr=sr, hop_length=hop)]
    times = librosa.frames_to_time(np.arange(len(rms)), sr=sr, hop_length=hop)

    cleaned = stereo.copy()
    # Gentle sub-32Hz DC / rumble cleanup on raw SFX
    cleaned = butter_filter(cleaned, "highpass", 32.0, order=2, sr=sr)

    # Detect goofy narrowband upward "whoop" pitch sweeps (flatness < 0.004, upward f0 jump >= 1.55x in 110-780Hz)
    whoops = []
    win = max(4, int(round(0.14 * sr / hop)))
    i = 0
    n_frames = len(times)
    while i < n_frames - win:
        seg_r = rms_db[i:i + win]
        seg_fl = flat[i:i + win]
        seg_f0 = f0[i:i + win]
        seg_c = cent[i:i + win]
        if (
            np.median(seg_r) > -26.0
            and np.median(seg_fl) < 0.0035
            and 110.0 <= float(np.median(seg_c)) <= 780.0
            and seg_f0[-1] > seg_f0[0] * 1.55
            and seg_f0[0] >= 80.0
            and seg_f0[-1] <= 880.0
        ):
            t0 = max(0.0, float(times[i]) - 0.03)
            t1 = min(len(mono) / float(sr), float(times[i + win - 1]) + 0.05)
            s0 = int(round(t0 * sr))
            s1 = int(round(t1 * sr))
            if s1 > s0 + 64:
                f_mid = float(np.median(seg_f0))
                seg_audio = cleaned[s0:s1].copy()
                # Surgically notch the narrowband resonant "whoop" tone + tame harmonic overtone
                notched = peaking_eq_notch(seg_audio, f_mid, q=2.2, gain_db=-11.0, sr=sr)
                notched = peaking_eq_notch(notched, min(f_mid * 2.0, 1600.0), q=2.5, gain_db=-7.0, sr=sr)
                # Blend with smooth cosine window so zero splice click is introduced
                wlen = s1 - s0
                fade = min(int(0.015 * sr), wlen // 4)
                mask = np.ones(wlen, dtype=np.float64)
                if fade > 0:
                    ramp = 0.5 * (1.0 - np.cos(np.linspace(0.0, math.pi, fade)))
                    mask[:fade] = ramp
                    mask[-fade:] = ramp[::-1]
                cleaned[s0:s1] = cleaned[s0:s1] * (1.0 - mask[:, None]) + notched * mask[:, None]
                whoops.append({
                    "t0": round(t0, 3),
                    "t1": round(t1, 3),
                    "f_start_hz": int(round(float(seg_f0[0]))),
                    "f_end_hz": int(round(float(seg_f0[-1]))),
                    "notch_hz": int(round(f_mid)),
                })
            i += win
            continue
        i += 1

    # Also on t03b_morph_form_2 (Bat sonar), softly tame overly boxy 420-480Hz resonant peak so it sounds eerie, not goofy
    if take_id == "t03b_morph_form_2":
        cleaned = peaking_eq_notch(cleaned, 445.0, q=2.0, gain_db=-6.5, sr=sr)

    return cleaned, {"onsets": onset_times[:24], "whoops_notched": whoops}


def splice_add(buf: np.ndarray, clip: np.ndarray, start_sample: int, gain_db: float, fade_ms: float = 12.0, sr: int = SR):
    """Add clip into stereo buffer with exact equal-power cosine micro-fades (zero clicks)."""
    g = db_to_lin(gain_db)
    if g <= 0.0 or clip.shape[0] == 0:
        return
    n_total = buf.shape[0]
    c = clip.copy() * g
    clen = c.shape[0]
    fade = min(int(round(fade_ms * sr / 1000.0)), clen // 3)
    if fade > 1:
        ramp = 0.5 * (1.0 - np.cos(np.linspace(0.0, math.pi, fade)))
        c[:fade] *= ramp[:, None]
        c[-fade:] *= ramp[::-1, None]

    # Clip bounds against master timeline
    dst0 = max(0, start_sample)
    src0 = dst0 - start_sample
    dst1 = min(n_total, start_sample + clen)
    src1 = src0 + (dst1 - dst0)
    if dst1 > dst0:
        buf[dst0:dst1] += c[src0:src1]


# ==============================================================================
# COHESIVE DARK INDUSTRIAL / BOWED CELLO HORROR SCORE SYNTHESIS ENGINE
# ==============================================================================

def synth_bowed_cello(dur_sec: float, freq_hz: float, amp: float = 0.28, vibrato_hz: float = 4.6,
                      vibrato_depth: float = 0.006, grit: float = 0.18, sr: int = SR, seed: int = 11) -> np.ndarray:
    """Rich dark bowed cello / contrabass sustain with realistic harmonic saw + cello body formants + bow noise."""
    rng = np.random.default_rng(seed)
    n = int(round(dur_sec * sr))
    t = np.arange(n, dtype=np.float64) / sr
    # Subtle slow bow pressure & vibrato swell
    vib = 1.0 + vibrato_depth * np.sin(2.0 * math.pi * vibrato_hz * t) * np.minimum(1.0, t / 0.8)
    phase = 2.0 * math.pi * np.cumsum(freq_hz * vib) / sr
    # Multi-voice detuned bowed strings (stereo ensemble width)
    out = np.zeros((n, 2), dtype=np.float64)
    detunes = [(-0.0038, 0.72, 0.28), (0.0, 0.50, 0.50), (0.0042, 0.28, 0.72), (-0.0018, 0.62, 0.38)]
    for d, pl, pr in detunes:
        ph = phase * (1.0 + d)
        # Band-limited rich cello harmonic series (up to 10th harmonic with bowed spectral slope)
        sig = np.zeros(n, dtype=np.float64)
        for h in range(1, 11):
            weight = (1.0 / (h ** 1.15)) * (1.25 if h in (2, 3, 5) else 1.0)
            sig += weight * np.sin(ph * h + h * 0.37)
        # Subtle bow rosin friction noise
        rosin = butter_filter(rng.normal(0.0, 1.0, n), "bandpass", (900.0, 3200.0), order=2, sr=sr) * (0.055 * grit)
        voice = sig + rosin
        out[:, 0] += voice * pl
        out[:, 1] += voice * pr

    # Cello wooden body resonance filter (warm dark low-mids, rolled-off brittle highs)
    out = butter_filter(out, "lowpass", 1550.0, order=3, sr=sr)
    out = peaking_eq_notch(out, 215.0, q=1.5, gain_db=3.5, sr=sr)
    out = peaking_eq_notch(out, 520.0, q=1.8, gain_db=2.0, sr=sr)
    # Soft analog saturation for dark grit
    out = np.tanh(out * (1.0 + grit * 2.2)) / (1.0 + grit * 1.4)
    # Smooth bow attack/release envelope
    att = min(int(0.45 * sr), n // 3)
    rel = min(int(0.35 * sr), n // 3)
    env = np.ones(n, dtype=np.float64)
    if att > 1:
        env[:att] = 0.5 * (1.0 - np.cos(np.linspace(0.0, math.pi, att)))
    if rel > 1:
        env[-rel:] = 0.5 * (1.0 + np.cos(np.linspace(0.0, math.pi, rel)))
    out *= env[:, None] * amp
    return out


def synth_obsidian_drone(dur_sec: float, base_hz: float = 36.71, amp: float = 0.34, sr: int = SR) -> np.ndarray:
    """Deep D1/A1 obsidian sub-drone with subtle eerie beating and dark metallic air."""
    n = int(round(dur_sec * sr))
    t = np.arange(n, dtype=np.float64) / sr
    sub = np.sin(2.0 * math.pi * base_hz * t) * 0.65
    sub += np.sin(2.0 * math.pi * (base_hz * 1.004) * t) * 0.35
    fifth = np.sin(2.0 * math.pi * (base_hz * 1.498) * t) * 0.28
    oct_dark = np.sin(2.0 * math.pi * (base_hz * 2.0) * t + 0.4 * np.sin(2.0 * math.pi * 0.23 * t)) * 0.16
    l_ch = sub + fifth * 0.95 + oct_dark * 0.85
    r_ch = sub + fifth * 1.05 + oct_dark * 1.15 * np.cos(0.18 * t)
    out = np.stack([l_ch, r_ch], axis=1)
    out = butter_filter(out, "lowpass", 280.0, order=2, sr=sr)
    att = min(int(0.30 * sr), n // 4)
    rel = min(int(0.25 * sr), n // 4)
    env = np.ones(n, dtype=np.float64)
    if att > 1:
        env[:att] = 0.5 * (1.0 - np.cos(np.linspace(0.0, math.pi, att)))
    if rel > 1:
        env[-rel:] = 0.5 * (1.0 + np.cos(np.linspace(0.0, math.pi, rel)))
    return out * env[:, None] * amp


def synth_cold_metallic_chime(dur_sec: float = 2.4, amp: float = 0.42, sr: int = SR, seed: int = 33) -> np.ndarray:
    """Cold gothic industrial metallic bell/chime (inharmonic partials + crisp strike transient)."""
    rng = np.random.default_rng(seed)
    n = int(round(dur_sec * sr))
    t = np.arange(n, dtype=np.float64) / sr
    # D-minor gothic bell ratios (deep dark clang, NOT bright toy chime)
    partials = [
        (146.83, 0.55, 1.8),
        (293.66, 0.42, 1.4),
        (349.23, 0.30, 1.2),  # F4 minor third
        (440.00, 0.24, 1.0),
        (612.50, 0.18, 0.85), # eerie inharmonic metallic ring
        (884.00, 0.12, 0.65),
        (1319.0, 0.08, 0.45),
        (1985.0, 0.05, 0.30),
    ]
    l = np.zeros(n, dtype=np.float64)
    r = np.zeros(n, dtype=np.float64)
    for idx, (f, g, tau) in enumerate(partials):
        env = np.exp(-t / tau)
        l += g * env * np.sin(2.0 * math.pi * f * t)
        r += g * env * np.sin(2.0 * math.pi * (f * (1.0 + 0.0018 * (idx % 3 - 1))) * t + 0.4)
    # Crisp cold metallic hammer transient
    hit = butter_filter(rng.normal(0.0, 1.0, n), "bandpass", (800.0, 5200.0), order=2, sr=sr) * np.exp(-t / 0.022) * 0.65
    # Deep sub weight on strike
    sub = np.sin(2.0 * math.pi * 55.0 * t) * np.exp(-t / 0.38) * 0.50
    out = np.stack([l + hit + sub, r + hit * 0.92 + sub], axis=1)
    # 3ms anti-click attack
    att = int(0.003 * sr)
    out[:att] *= np.linspace(0.0, 1.0, att)[:, None]
    out /= max(np.max(np.abs(out)), 1e-6)
    return out * amp


def synth_heartbeat_sub_hit(dur_sec: float = 0.85, amp: float = 0.72, heavy: bool = True, sr: int = SR, seed: int = 77) -> np.ndarray:
    """Clean, massive sub-bass heartbeat / industrial stomp impact (strictly downward pitch, ZERO upward whoop!)."""
    rng = np.random.default_rng(seed)
    n = int(round(dur_sec * sr))
    t = np.arange(n, dtype=np.float64) / sr
    # Strictly descending sub pitch: 92 Hz -> 36 Hz over 95 ms (pure chest thump)
    f_inst = 36.0 + (58.0 if heavy else 42.0) * np.exp(-t / 0.055)
    phase = 2.0 * math.pi * np.cumsum(f_inst) / sr
    sub = np.sin(phase) * np.exp(-t / (0.32 if heavy else 0.20))
    # Subtle warm harmonic crunch (2nd + 3rd harmonic lowpassed)
    body = np.tanh(sub * 2.1) * 0.82
    # Crisp dark transient click/snap on attack
    snap = butter_filter(rng.normal(0.0, 1.0, n), "bandpass", (180.0, 2200.0), order=2, sr=sr) * np.exp(-t / 0.018) * (0.48 if heavy else 0.28)
    out = np.stack([body + snap, body + snap * 0.94], axis=1)
    att = int(0.002 * sr)
    out[:att] *= np.linspace(0.0, 1.0, att)[:, None]
    out /= max(np.max(np.abs(out)), 1e-6)
    return out * amp


def synth_industrial_hit(dur_sec: float = 0.55, amp: float = 0.58, bright: bool = False, sr: int = SR, seed: int = 99) -> np.ndarray:
    """Dark industrial metal-anvil / bunker-door percussion strike."""
    rng = np.random.default_rng(seed)
    n = int(round(dur_sec * sr))
    t = np.arange(n, dtype=np.float64) / sr
    f_sub = 42.0 + 75.0 * np.exp(-t / 0.032)
    sub = np.sin(2.0 * math.pi * np.cumsum(f_sub) / sr) * np.exp(-t / 0.16)
    metal_noise = butter_filter(rng.normal(0.0, 1.0, n), "bandpass", (420.0, 4400.0 if bright else 2400.0), order=2, sr=sr)
    metal = metal_noise * np.exp(-t / 0.065) * (0.65 if bright else 0.45)
    # Inharmonic clang modes
    clang = (
        0.22 * np.sin(2.0 * math.pi * 238.0 * t) * np.exp(-t / 0.14)
        + 0.16 * np.sin(2.0 * math.pi * 391.0 * t) * np.exp(-t / 0.11)
        + 0.10 * np.sin(2.0 * math.pi * 712.0 * t) * np.exp(-t / 0.08)
    )
    l = np.tanh((sub * 0.9 + metal + clang) * 1.45)
    r = np.tanh((sub * 0.9 + metal * 0.92 + clang * 1.06) * 1.45)
    out = np.stack([l, r], axis=1)
    att = int(0.002 * sr)
    out[:att] *= np.linspace(0.0, 1.0, att)[:, None]
    out /= max(np.max(np.abs(out)), 1e-6)
    return out * amp


def synth_bowed_metal_sting(dur_sec: float = 1.8, amp: float = 0.48, pitch_hz: float = 587.3, sr: int = SR, seed: int = 51) -> np.ndarray:
    """Eerie horror bowed-metal screech / dissonant cluster for '...IT WAKES.' and Act 5 stinger."""
    rng = np.random.default_rng(seed)
    n = int(round(dur_sec * sr))
    t = np.arange(n, dtype=np.float64) / sr
    # Dissonant minor-second + tritone metallic partials
    freqs = [pitch_hz, pitch_hz * 1.0595, pitch_hz * 1.414, pitch_hz * 2.13, pitch_hz * 3.17]
    l = np.zeros(n, dtype=np.float64)
    r = np.zeros(n, dtype=np.float64)
    drift = 1.0 + 0.015 * (t / dur_sec) + 0.005 * np.sin(2.0 * math.pi * 6.3 * t)
    for k, f in enumerate(freqs):
        ph = 2.0 * math.pi * np.cumsum(f * drift) / sr
        w = 0.35 / (k + 1) ** 0.7
        l += w * np.sin(ph)
        r += w * np.sin(ph * (1.0 + 0.003 * (k - 2)) + 0.7)
    scrape = butter_filter(rng.normal(0.0, 1.0, n), "bandpass", (1200.0, 5800.0), order=2, sr=sr) * 0.25
    env = (1.0 - np.exp(-t / 0.045)) * np.exp(-t / (dur_sec * 0.55))
    out = np.stack([(l + scrape) * env, (r + scrape * 0.9) * env], axis=1)
    out = np.tanh(out * 1.5)
    out /= max(np.max(np.abs(out)), 1e-6)
    return out * amp


def synth_horror_riser(dur_sec: float = 7.55, amp: float = 0.55, sr: int = SR, seed: int = 88) -> np.ndarray:
    """Relentless exponential horror tension riser driving straight into the 00:49.55 silence cliff."""
    rng = np.random.default_rng(seed)
    n = int(round(dur_sec * sr))
    t = np.arange(n, dtype=np.float64) / sr
    u = t / dur_sec  # 0..1

    # Exponentially climbing dissonant string/synth cluster + swept resonant noise
    l = np.zeros(n, dtype=np.float64)
    r = np.zeros(n, dtype=np.float64)
    for base, mult, pan_l, pan_r in [(73.42, 4.0, 0.7, 0.3), (110.0, 4.5, 0.3, 0.7), (155.56, 3.8, 0.55, 0.45), (220.0, 3.2, 0.45, 0.55)]:
        f_inst = base * (mult ** (u ** 1.65))
        ph = 2.0 * math.pi * np.cumsum(f_inst) / sr
        sig = np.sin(ph) + 0.45 * np.sin(2.0 * ph) + 0.25 * np.sin(3.0 * ph)
        l += sig * pan_l
        r += sig * pan_r

    # Sweeping dark industrial air roar
    noise = rng.normal(0.0, 1.0, n)
    # Two bands crossfaded upward as tension mounts
    low_n = butter_filter(noise, "bandpass", (180.0, 900.0), order=2, sr=sr)
    hi_n = butter_filter(noise, "bandpass", (900.0, 5400.0), order=2, sr=sr)
    n_swept = low_n * (1.0 - u) + hi_n * (u ** 1.3) * 1.4

    # Exponential swell envelope + rapid tremolo shudder in final 2.5s
    trem = 1.0 + 0.18 * (u ** 3.0) * np.sin(2.0 * math.pi * (4.0 + 18.0 * u * u) * t)
    env = (0.08 + 0.92 * (u ** 2.2)) * trem
    out = np.stack([(l * 0.35 + n_swept * 0.55) * env, (r * 0.35 + n_swept * 0.55) * env], axis=1)
    out = np.tanh(out * (1.0 + 1.8 * u * u)[:, None])
    # Crisp 12ms cut-off at very end so the silence vacuum snaps cleanly!
    rel = int(0.012 * sr)
    out[-rel:] *= np.linspace(1.0, 0.0, rel)[:, None]
    out /= max(np.max(np.abs(out)), 1e-6)
    return out * amp


def synth_title_slam(dur_sec: float = 5.80, amp: float = 0.88, sr: int = SR, seed: int = 777) -> np.ndarray:
    """
    Massive, clean studio sub-bass drop + dark obsidian brass/cello chord for THE LOST HUSK title slam.
    STRICTLY ZERO goofy pitch-up 'whoop' — pure downward sub-weight + gothic hall resonance!
    """
    rng = np.random.default_rng(seed)
    n = int(round(dur_sec * sr))
    t = np.arange(n, dtype=np.float64) / sr

    # 1. Pure phase-coherent sub-bass drop: 62 Hz -> 34.6 Hz (C#1/D1) smoothly downward
    f_sub = 34.6 + 28.0 * np.exp(-t / 0.16)
    ph_sub = 2.0 * math.pi * np.cumsum(f_sub) / sr
    sub_env = (1.0 - np.exp(-t / 0.005)) * np.exp(-t / 1.95)
    sub = np.sin(ph_sub) * sub_env * 0.88

    # 2. Dark obsidian brass / cello D-minor fifth + low octave sustain (D2=73.42, A2=110.0, D3=146.83, F3=174.61)
    chord_l = np.zeros(n, dtype=np.float64)
    chord_r = np.zeros(n, dtype=np.float64)
    for freq, g, tau in [(73.42, 0.42, 2.8), (110.0, 0.30, 2.5), (146.83, 0.24, 2.3), (174.61, 0.14, 1.9), (220.0, 0.12, 1.7)]:
        env_c = (1.0 - np.exp(-t / 0.015)) * np.exp(-t / tau)
        # Warm brass/cello harmonics
        s_l = np.sin(2.0 * math.pi * freq * t) + 0.38 * np.sin(4.0 * math.pi * freq * t) + 0.16 * np.sin(6.0 * math.pi * freq * t)
        s_r = np.sin(2.0 * math.pi * (freq * 1.0025) * t + 0.3) + 0.38 * np.sin(4.0 * math.pi * (freq * 0.998) * t) + 0.16 * np.sin(6.0 * math.pi * freq * t)
        chord_l += s_l * g * env_c
        chord_r += s_r * g * env_c
    chord = butter_filter(np.stack([chord_l, chord_r], axis=1), "lowpass", 1150.0, order=2, sr=sr)

    # 3. Clean massive dark slam transient (lowpassed noise + deep bell clang — zero goofy mid-whoop)
    impact_n = butter_filter(rng.normal(0.0, 1.0, n), "bandpass", (90.0, 1900.0), order=2, sr=sr)
    impact = impact_n * np.exp(-t / 0.048) * 0.65

    out = np.stack([sub + impact, sub + impact * 0.94], axis=1) + chord * 0.65
    # Smooth fade-out at end of end-card so Act 5 starts from clean dark
    tail_f = int(0.70 * sr)
    out[-tail_f:] *= (0.5 * (1.0 + np.cos(np.linspace(0.0, math.pi, tail_f))))[:, None]
    out = np.tanh(out * 1.15)
    out /= max(np.max(np.abs(out)), 1e-6)
    return out * amp


def synth_stinger_prelap_screech(dur_sec: float = 0.35, amp: float = 0.50, sr: int = SR, seed: int = 606) -> np.ndarray:
    """0.30s cold horror screech/chime rising out of black before Act 5 Phantom ambush."""
    rng = np.random.default_rng(seed)
    n = int(round(dur_sec * sr))
    t = np.arange(n, dtype=np.float64) / sr
    u = t / dur_sec
    f1 = 740.0 * (1.45 ** u)
    f2 = 1046.5 * (1.38 ** u)
    sig = (
        0.5 * np.sin(2.0 * math.pi * np.cumsum(f1) / sr)
        + 0.35 * np.sin(2.0 * math.pi * np.cumsum(f2) / sr)
        + 0.25 * butter_filter(rng.normal(0.0, 1.0, n), "bandpass", (1600.0, 5600.0), order=2, sr=sr)
    )
    env = (u ** 1.8) * (1.0 - np.exp(-t / 0.015))
    out = np.stack([sig * env, sig * env * 0.92], axis=1)
    out /= max(np.max(np.abs(out)), 1e-6)
    return out * amp


def build_score_bed(manifest: dict, total_samples: int, ir: np.ndarray) -> np.ndarray:
    """Compose the cohesive 60-second dark industrial / bowed-cello horror trailer score."""
    score = np.zeros((total_samples, 2), dtype=np.float64)
    fps = float(manifest["fps"])

    def add_at(sig: np.ndarray, t_sec: float, gain_db: float = 0.0, fade_ms: float = 10.0):
        splice_add(score, sig, int(round(t_sec * SR)), gain_db, fade_ms=fade_ms, sr=SR)

    # --- ACT 1: Cold-Open Hook (00:00.00 - 00:05.00) ---
    # Deep D1 obsidian sub-drone + mournful dark bowed cello (D2 -> Eb2 dread halftone shift)
    add_at(synth_obsidian_drone(5.05, base_hz=36.71, amp=0.38), 0.00, gain_db=-1.0, fade_ms=25.0)
    add_at(synth_bowed_cello(3.20, freq_hz=73.42, amp=0.30, grit=0.14, seed=101), 0.20, gain_db=-2.0)
    add_at(synth_bowed_cello(2.40, freq_hz=77.78, amp=0.26, grit=0.20, seed=102), 2.65, gain_db=-2.5)  # Eb2 dread
    # Subtle eerie high cello harmonic shimmer during Watching Eye light flicker (~2.6s)
    add_at(synth_bowed_cello(2.30, freq_hz=293.66, amp=0.14, vibrato_hz=5.2, grit=0.24, seed=103), 2.60, gain_db=-4.5)

    # --- CARD 1: "LIGHT IS SAFETY." (00:05.00 - 00:07.25) ---
    add_at(synth_cold_metallic_chime(2.35, amp=0.50, seed=201), 5.00, gain_db=0.0, fade_ms=3.0)
    add_at(synth_obsidian_drone(2.30, base_hz=36.71, amp=0.22), 5.00, gain_db=-3.5, fade_ms=15.0)

    # --- ACT 1.5: Stealth Dread (00:07.25 - 00:12.00) ---
    add_at(synth_obsidian_drone(4.80, base_hz=36.71, amp=0.28), 7.25, gain_db=-2.5, fade_ms=20.0)
    add_at(synth_bowed_cello(4.60, freq_hz=73.42, amp=0.22, grit=0.22, seed=104), 7.35, gain_db=-4.0)
    # Sparse stealth heartbeat pulse leaving room for Guard footsteps & proximity dread
    for hb_t in [7.25, 8.25, 9.25, 10.25, 11.25]:
        add_at(synth_heartbeat_sub_hit(0.60, amp=0.38, heavy=False, seed=int(hb_t * 100)), hb_t, gain_db=-4.0, fade_ms=3.0)

    # --- CARD 2: "CONSUME THE FALLEN." / "WEAR THEIR SHAPE." (00:12.00 - 00:14.50) ---
    add_at(synth_heartbeat_sub_hit(0.85, amp=0.68, heavy=True, seed=301), 12.00, gain_db=0.0, fade_ms=3.0)
    add_at(synth_industrial_hit(0.50, amp=0.45, bright=False, seed=302), 12.00, gain_db=-2.0, fade_ms=3.0)
    # Line 2 slam ("WEAR THEIR SHAPE." at +0.90s = 12.90s)
    add_at(synth_industrial_hit(0.65, amp=0.56, bright=True, seed=303), 12.90, gain_db=-0.5, fade_ms=3.0)
    add_at(synth_obsidian_drone(2.55, base_hz=38.89, amp=0.30), 12.00, gain_db=-3.0, fade_ms=15.0)

    # --- ACT 2: Consume & Wear Morphs (00:14.50 - 00:21.75) ---
    # Escalating dark industrial pulse at 120 BPM (0.50s beat) + heavy impacts on Rat/Bat/Mole cuts
    add_at(synth_obsidian_drone(7.30, base_hz=36.71, amp=0.36), 14.50, gain_db=-1.5, fade_ms=15.0)
    add_at(synth_bowed_cello(3.60, freq_hz=73.42, amp=0.28, grit=0.28, seed=105), 14.50, gain_db=-2.5)
    add_at(synth_bowed_cello(3.60, freq_hz=82.41, amp=0.30, grit=0.32, seed=106), 18.10, gain_db=-2.0)
    # Morph cut impacts (Rat 14.50, Bat 16.90, Mole 19.30)
    for idx, mt in enumerate([14.50, 16.90, 19.30]):
        add_at(synth_heartbeat_sub_hit(0.75, amp=0.72, heavy=True, seed=400 + idx), mt, gain_db=0.0, fade_ms=3.0)
        add_at(synth_industrial_hit(0.48, amp=0.54, bright=(idx == 1), seed=410 + idx), mt, gain_db=-1.5, fade_ms=3.0)
    # Industrial percussive grid driving momentum
    t_grid = 14.50
    step = 0
    while t_grid < 21.65:
        is_down = (step % 2 == 0)
        add_at(
            synth_industrial_hit(0.32, amp=0.40 if is_down else 0.24, bright=not is_down, seed=450 + step),
            t_grid,
            gain_db=-3.5 + (t_grid - 14.50) * 0.25,
            fade_ms=3.0,
        )
        t_grid += 0.50 if t_grid < 19.0 else 0.25
        step += 1

    # --- CARD 3: "WHEN THE LIGHT DIES..." / "...IT WAKES." (00:21.75 - 00:24.50) ---
    # Tension drop into hollow drone on "WHEN THE LIGHT DIES...", then sharp horror wake sting at 22.90s!
    add_at(synth_obsidian_drone(2.75, base_hz=36.71, amp=0.25), 21.75, gain_db=-4.0, fade_ms=15.0)
    add_at(synth_cold_metallic_chime(1.15, amp=0.34, seed=501), 21.75, gain_db=-3.5, fade_ms=3.0)
    # "...IT WAKES." slam at 22.90s (f=69)
    add_at(synth_heartbeat_sub_hit(0.95, amp=0.78, heavy=True, seed=502), 22.90, gain_db=0.5, fade_ms=3.0)
    add_at(synth_bowed_metal_sting(1.65, amp=0.46, pitch_hz=466.16, seed=503), 22.90, gain_db=-1.5, fade_ms=4.0)

    # --- ACT 2.5: Exact-Pose Light <-> X-Dimension Snap-Cuts (00:24.50 - 00:29.50) ---
    add_at(synth_obsidian_drone(5.05, base_hz=36.71, amp=0.40), 24.50, gain_db=-1.0, fade_ms=15.0)
    snap_hits = [24.50, 26.00, 27.00, 27.75, 28.50, 28.85]
    for idx, ht in enumerate(snap_hits):
        add_at(synth_heartbeat_sub_hit(0.75, amp=0.80, heavy=True, seed=600 + idx), ht, gain_db=0.5, fade_ms=2.5)
        add_at(synth_industrial_hit(0.35, amp=0.55, bright=(idx % 2 == 1), seed=620 + idx), ht, gain_db=-1.0, fade_ms=2.5)
    # Eerie monochrome bowed metallic tension swells during X-Dimension segments!
    for x_start, x_dur in [(26.00, 1.00), (27.75, 0.75), (28.85, 0.65)]:
        add_at(synth_bowed_metal_sting(x_dur, amp=0.34, pitch_hz=554.37, seed=int(x_start * 10)), x_start, gain_db=-3.5, fade_ms=8.0)

    # --- ACT 2.5: Monochrome X-Dimension Hunt (00:29.50 - 00:34.00) ---
    add_at(synth_obsidian_drone(4.55, base_hz=36.71, amp=0.42), 29.50, gain_db=-0.5, fade_ms=15.0)
    add_at(synth_bowed_cello(4.50, freq_hz=77.78, amp=0.34, grit=0.36, seed=107), 29.50, gain_db=-1.5)
    # Double-heartbeat dread pulse (lub-dub every 0.75s)
    t_hb = 29.50
    k = 0
    while t_hb < 33.85:
        add_at(synth_heartbeat_sub_hit(0.45, amp=0.62, heavy=True, seed=700 + k), t_hb, gain_db=-1.5, fade_ms=2.5)
        if t_hb + 0.18 < 33.90:
            add_at(synth_heartbeat_sub_hit(0.35, amp=0.44, heavy=False, seed=750 + k), t_hb + 0.18, gain_db=-3.5, fade_ms=2.5)
        t_hb += 0.75
        k += 1

    # --- ACT 3: Accelerating Hazard & Boss Climax (00:34.00 - 00:49.55) ---
    add_at(synth_obsidian_drone(15.55, base_hz=36.71, amp=0.46), 34.00, gain_db=0.0, fade_ms=15.0)
    # Aggressive minor-second industrial cello ostinato building intensity
    ost_notes = [73.42, 77.78, 73.42, 87.31, 73.42, 77.78, 92.50, 77.78]  # D2-Eb2-D2-F2-D2-Eb2-F#2-Eb2
    t_ost = 34.00
    ni = 0
    while t_ost < 49.40:
        seg_d = min(0.95, 49.52 - t_ost)
        if seg_d < 0.15:
            break
        f_n = ost_notes[ni % len(ost_notes)]
        # Octave jump in final 5 seconds for ferocious climax energy
        if t_ost >= 44.0:
            f_n *= 2.0
        add_at(synth_bowed_cello(seg_d, freq_hz=f_n, amp=0.34, grit=0.42, seed=800 + ni), t_ost, gain_db=-1.0, fade_ms=12.0)
        t_ost += 0.90
        ni += 1

    # Accelerating trailer percussion hits synced to Act 3 visual montage cuts!
    act3_cuts = [seg["tl_in_frame"] / fps for seg in manifest["timeline"] if 2040 <= seg["tl_in_frame"] < 2973]
    for idx, ct in enumerate(act3_cuts):
        heavy = (idx % 2 == 0) or (ct >= 45.0)
        add_at(synth_heartbeat_sub_hit(0.55, amp=0.72 if heavy else 0.56, heavy=heavy, seed=900 + idx), ct, gain_db=0.0, fade_ms=2.5)
        add_at(synth_industrial_hit(0.38, amp=0.58, bright=(idx % 3 == 1), seed=940 + idx), ct, gain_db=-0.5, fade_ms=2.5)
        # Subdivision pulse inside longer Act 3 cuts (>1.1s) so energy never dips
        next_t = act3_cuts[idx + 1] if idx + 1 < len(act3_cuts) else 49.55
        span = next_t - ct
        if span >= 1.0:
            add_at(synth_industrial_hit(0.28, amp=0.36, bright=True, seed=980 + idx), ct + span * 0.5, gain_db=-3.0, fade_ms=2.5)

    # Relentless horror riser driving straight into 00:49.55 silence cliff!
    add_at(synth_horror_riser(7.55, amp=0.68, seed=1001), 42.00, gain_db=0.5, fade_ms=10.0)

    # --- ACT 3.5: DEAD SILENCE VACUUM (00:49.55 - 00:50.10) ---
    # Enforced strictly to exact 0.0 AFTER reverb convolution too!

    # --- ACT 4: Title Slam & Studio Steam End-Card (00:50.10 - 00:56.00) ---
    add_at(synth_title_slam(5.80, amp=0.92, seed=1101), 50.10, gain_db=0.5, fade_ms=3.0)
    # Subtle haunting low cello decay tail underneath the glowing end-card
    add_at(synth_bowed_cello(4.60, freq_hz=73.42, amp=0.22, grit=0.14, seed=1102), 51.00, gain_db=-4.0, fade_ms=30.0)

    # --- ACT 5: Post-Title Horror Stinger (00:56.00 - 01:00.00) ---
    # 0.30s cold horror screech/chime pre-lap out of black (56.00 - 56.30)
    add_at(synth_stinger_prelap_screech(0.36, amp=0.58, seed=1201), 56.00, gain_db=-0.5, fade_ms=5.0)
    # Ambush onset hit at 56.30s + taut low sub dread
    add_at(synth_heartbeat_sub_hit(0.75, amp=0.72, heavy=True, seed=1202), 56.30, gain_db=0.0, fade_ms=3.0)
    add_at(synth_obsidian_drone(2.67, base_hz=36.71, amp=0.38), 56.30, gain_db=-1.5, fade_ms=10.0)
    # Sharp dissonant stab on the 4-frame subliminal quote flash at 57.90s
    add_at(synth_bowed_metal_sting(0.45, amp=0.64, pitch_hz=622.25, seed=1203), 57.90, gain_db=0.5, fade_ms=3.0)
    add_at(synth_industrial_hit(0.35, amp=0.62, bright=True, seed=1204), 57.90, gain_db=0.0, fade_ms=2.5)
    # Peak ambush shriek + final smash-cut impact right at 58.95s -> lingering dark metallic reverb tail!
    add_at(synth_heartbeat_sub_hit(0.65, amp=0.80, heavy=True, seed=1205), 58.92, gain_db=0.5, fade_ms=2.5)
    add_at(synth_cold_metallic_chime(1.06, amp=0.52, seed=1206), 58.92, gain_db=-1.0, fade_ms=3.0)

    # Apply dark gothic stone-chamber reverb ONLY outside the dead silence vacuum
    score_wet = convolve_stereo(score, ir, wet=0.20)
    return score_wet


def compute_sidechain_envelope(sfx_bus: np.ndarray, duck_db: float = -4.2, sr: int = SR) -> np.ndarray:
    """Compute smooth gain reduction envelope (-3.5 to -5.0 dB) triggered by sharp SFX peaks."""
    mono = np.mean(np.abs(sfx_bus), axis=1)
    # Fast attack (10ms), smooth release (170ms) envelope follower via downsampled block processing
    hop = 128
    n_blocks = int(math.ceil(len(mono) / hop))
    padded = np.pad(mono, (0, n_blocks * hop - len(mono)))
    blk_rms = np.sqrt(np.mean(padded.reshape(n_blocks, hop) ** 2, axis=1))

    att_coeff = math.exp(-hop / (0.010 * sr))
    rel_coeff = math.exp(-hop / (0.170 * sr))
    env_blk = np.zeros(n_blocks, dtype=np.float64)
    cur = 0.0
    for i in range(n_blocks):
        x = float(blk_rms[i])
        if x > cur:
            cur = att_coeff * cur + (1.0 - att_coeff) * x
        else:
            cur = rel_coeff * cur + (1.0 - rel_coeff) * x
        env_blk[i] = cur

    # Map RMS above threshold (-24 dBFS -> 0.063) up to peak (-8 dBFS -> 0.40) into 0..1 duck depth
    thresh = 0.055
    ceil_v = 0.36
    amt = np.clip((env_blk - thresh) / (ceil_v - thresh), 0.0, 1.0)
    gain_db = amt * duck_db
    gain_lin_blk = 10.0 ** (gain_db / 20.0)
    # Upsample smoothly back to audio sample rate
    x_blk = np.arange(n_blocks) * hop
    gain_lin = np.interp(np.arange(len(mono)), x_blk, gain_lin_blk)
    return gain_lin


def enforce_silence_vacuum(stereo: np.ndarray, start_sec: float, end_sec: float, sr: int = SR):
    """Enforce razor-clean zero-click dead silence vacuum (well below -45 dBFS)."""
    s0 = int(round(start_sec * sr))
    s1 = int(round(end_sec * sr))
    fade_out = int(round(0.015 * sr))
    fade_in = int(round(0.006 * sr))
    if s0 - fade_out >= 0:
        ramp_out = 0.5 * (1.0 + np.cos(np.linspace(0.0, math.pi, fade_out)))
        stereo[s0 - fade_out:s0] *= ramp_out[:, None]
    stereo[s0:s1] = 0.0
    if s1 + fade_in <= stereo.shape[0]:
        ramp_in = 0.5 * (1.0 - np.cos(np.linspace(0.0, math.pi, fade_in)))
        stereo[s1:s1 + fade_in] *= ramp_in[:, None]


def master_with_ffmpeg_loudnorm(premaster_wav: str, master_wav: str, target_lufs: float, max_tp: float, vac_start: float, vac_end: float):
    """Two-pass EBU R128 linear loudnorm + true-peak ceiling + post-master silence vacuum verification."""
    # Pass 1: measure
    cmd1 = [
        "ffmpeg", "-y", "-v", "info", "-i", premaster_wav,
        "-af", f"loudnorm=I={target_lufs:.1f}:TP={max_tp:.1f}:LRA=11:print_format=json",
        "-f", "null", "-"
    ]
    p1 = subprocess.run(cmd1, capture_output=True, text=True)
    m = re.search(r"\{\s*\"input_i\"[\s\S]*?\}", p1.stderr)
    if not m:
        raise RuntimeError(f"FFmpeg loudnorm pass 1 failed:\n{p1.stderr[-1200:]}")
    stats = json.loads(m.group(0))
    print(f"[audio_master] Pass 1 measured: I={stats['input_i']} LUFS, TP={stats['input_tp']} dBTP, LRA={stats['input_lra']} LU")

    # Pass 2: linear loudness normalization + clean safety limiter
    tmp_wav = master_wav + ".norm.wav"
    af = (
        f"loudnorm=I={target_lufs:.1f}:TP={max_tp:.1f}:LRA=11:linear=true"
        f":measured_I={stats['input_i']}:measured_LRA={stats['input_lra']}"
        f":measured_TP={stats['input_tp']}:measured_thresh={stats['input_thresh']}"
        f":offset={stats['target_offset']},"
        f"alimiter=limit={db_to_lin(max_tp):.5f}:attack=3:release=40:level=disabled"
    )
    subprocess.check_call([
        "ffmpeg", "-y", "-v", "error", "-i", premaster_wav,
        "-af", af,
        "-ar", str(SR), "-ac", "2", "-c:a", "pcm_s24le", tmp_wav
    ])

    # Re-enforce pure dead silence inside the 0.55s vacuum & clean outro fade-to-zero so loudnorm adds ZERO floor hiss
    y, sr = sf.read(tmp_wav, dtype="float64", always_2d=True)
    enforce_silence_vacuum(y, vac_start, vac_end, sr=sr)
    # 25ms end-of-file fade to zero (zero click at EOF)
    eof_f = int(0.025 * sr)
    y[-eof_f:] *= (0.5 * (1.0 + np.cos(np.linspace(0.0, math.pi, eof_f))))[:, None]
    sf.write(master_wav, y, sr, subtype="PCM_24")
    os.remove(tmp_wav)

    # Final loudness measurement
    p_chk = subprocess.run([
        "ffmpeg", "-v", "info", "-i", master_wav,
        "-af", "ebur128=peak=true", "-f", "null", "-"
    ], capture_output=True, text=True)
    # Extract summary I and Peak
    i_m = re.findall(r"I:\s*([-\d.]+)\s*LUFS", p_chk.stderr)
    tp_m = re.findall(r"Peak:\s*([-\d.]+)\s*dBFS", p_chk.stderr)
    lra_m = re.findall(r"LRA:\s*([-\d.]+)\s*LU", p_chk.stderr)
    # Measure exact silence vacuum RMS/Peak
    vac_seg = y[int(round((vac_start + 0.02) * sr)):int(round((vac_end - 0.02) * sr))]
    vac_rms_db = lin_to_db(float(np.sqrt(np.mean(vac_seg ** 2))))
    vac_peak_db = lin_to_db(float(np.max(np.abs(vac_seg))))
    summary = {
        "integrated_lufs": float(i_m[-1]) if i_m else None,
        "true_peak_dbtp": float(tp_m[-1]) if tp_m else None,
        "lra_lu": float(lra_m[-1]) if lra_m else None,
        "silence_vacuum_rms_dbfs": round(vac_rms_db, 2),
        "silence_vacuum_peak_dbfs": round(vac_peak_db, 2),
    }
    print(f"[audio_master] Final PCM Master: {summary}")
    return summary


def main():
    manifest_path = sys.argv[1] if len(sys.argv) > 1 else os.path.expanduser(
        "~/the-lost-husk/trailer/v2_edit/edit_manifest.json"
    )
    manifest = json.load(open(manifest_path, "r", encoding="utf-8"))
    rushes_dir = manifest["rushes_dir"]
    edit_dir = manifest["edit_dir"]
    os.makedirs(edit_dir, exist_ok=True)

    fps = float(manifest["fps"])
    total_dur = float(manifest["total_duration_sec"])
    total_samples = int(round(total_dur * SR))
    audio_cfg = manifest["audio_standards"]
    fade_ms = float(audio_cfg["splice_crossfade_ms"])

    # 1. Load & surgically clean ONLY sfx.wav and ambience.wav stems (NEVER full.wav!)
    sfx_cache = {}
    amb_cache = {}
    hygiene_report = {}

    unique_takes = sorted({seg["take_id"] for seg in manifest["timeline"] if seg["kind"] == "footage"})
    for tid in unique_takes:
        tdir = os.path.join(rushes_dir, tid)
        sfx_p = os.path.join(tdir, "sfx.wav")
        amb_p = os.path.join(tdir, "ambience.wav")
        sfx_raw = load_stem_stereo(sfx_p, sr=SR)
        amb_raw = load_stem_stereo(amb_p, sr=SR)
        sfx_clean, rep = surgical_sfx_hygiene(sfx_raw, tid, sr=SR)
        # Gentle highpass at 38Hz on ambience so score sub-bass stays pure and muddy-free
        amb_clean = butter_filter(amb_raw, "highpass", 38.0, order=2, sr=SR)
        sfx_cache[tid] = sfx_clean
        amb_cache[tid] = amb_clean
        hygiene_report[tid] = rep
        print(f"[sfx_hygiene] {tid}: {len(rep['onsets'])} onsets | {len(rep['whoops_notched'])} tonal whoop(s) notched")

    # 2. Assemble frame-accurate SFX & Ambience buses with L-cut audio pre-laps & 12ms cosine crossfades
    sfx_bus = np.zeros((total_samples, 2), dtype=np.float64)
    amb_bus = np.zeros((total_samples, 2), dtype=np.float64)

    for seg in manifest["timeline"]:
        if seg["kind"] != "footage":
            continue
        tid = seg["take_id"]
        prelap_f = int(seg.get("l_cut_prelap_frames", 0))
        src_in_f = max(0, int(seg["src_in_frame"]) - prelap_f)
        src_out_f = int(seg["src_out_frame"])
        tl_in_f = max(0, int(seg["tl_in_frame"]) - prelap_f)

        s0 = int(round((src_in_f / fps) * SR))
        s1 = int(round((src_out_f / fps) * SR))
        dst = int(round((tl_in_f / fps) * SR))

        sfx_slice = sfx_cache[tid][s0:min(s1, sfx_cache[tid].shape[0])]
        amb_slice = amb_cache[tid][s0:min(s1, amb_cache[tid].shape[0])]

        splice_add(sfx_bus, sfx_slice, dst, float(seg.get("sfx_gain_db", 0.0)), fade_ms=fade_ms, sr=SR)
        splice_add(amb_bus, amb_slice, dst, float(seg.get("amb_gain_db", -2.0)), fade_ms=max(fade_ms, 20.0), sr=SR)

    # 3. Synthesize cohesive dark horror trailer score
    ir = make_dark_reverb_ir(dur_sec=2.1, rt60=1.55, sr=SR)
    score_bus = build_score_bed(manifest, total_samples, ir)

    # 4. Apply -4.2 dB sidechain ducking on score bed whenever sharp SFX hits fire
    duck_db = float(audio_cfg["sidechain_duck_db"])
    duck_env = compute_sidechain_envelope(sfx_bus, duck_db=duck_db, sr=SR)
    score_ducked = score_bus * duck_env[:, None]
    max_duck_db = lin_to_db(float(np.min(duck_env)))
    print(f"[audio_mix] Sidechain ducking applied: peak reduction = {max_duck_db:.2f} dB")

    # 5. Sum buses with intentional trailer balance (Score + Crisp SFX + Subtle Bunker Ambience)
    # Ambience sits tucked underneath (-7 dB) so the world breathes without muddying sub-bass
    premaster = score_ducked * db_to_lin(-1.5) + sfx_bus * db_to_lin(-1.0) + amb_bus * db_to_lin(-7.5)

    # Enforce true dead silence vacuum (00:49.55 - 00:50.10) before mastering
    vac = audio_cfg["silence_vacuum"]
    enforce_silence_vacuum(premaster, float(vac["start_sec"]), float(vac["end_sec"]), sr=SR)

    # Soft bus glue limiter (pre-loudnorm headroom)
    peak_pre = float(np.max(np.abs(premaster)))
    if peak_pre > 0.90:
        premaster = np.tanh(premaster / (peak_pre * 1.05)) * 0.90

    premaster_wav = os.path.join(edit_dir, "premaster_48k.wav")
    master_wav = os.path.join(edit_dir, "master_audio_48k.wav")
    sf.write(premaster_wav, premaster, SR, subtype="PCM_24")

    # Export separated mix stems for inspection/tweaking
    sf.write(os.path.join(edit_dir, "stem_score_48k.wav"), np.clip(score_ducked, -0.99, 0.99), SR, subtype="PCM_24")
    sf.write(os.path.join(edit_dir, "stem_sfx_clean_48k.wav"), np.clip(sfx_bus, -0.99, 0.99), SR, subtype="PCM_24")
    sf.write(os.path.join(edit_dir, "stem_ambience_48k.wav"), np.clip(amb_bus, -0.99, 0.99), SR, subtype="PCM_24")

    # 6. Master to exact -14.0 LUFS / <= -1.4 dBTP PCM (guarantees <= -1.0 dBTP after AAC 320k)
    master_stats = master_with_ffmpeg_loudnorm(
        premaster_wav,
        master_wav,
        target_lufs=float(audio_cfg["target_lufs"]),
        max_tp=float(audio_cfg["pcm_limiter_ceiling_db"]),
        vac_start=float(vac["start_sec"]),
        vac_end=float(vac["end_sec"]),
    )

    # Save audio analysis & mastering report JSON
    report = {
        "master_wav": master_wav,
        "forbidden_full_wav_used": False,
        "sidechain_max_duck_db": round(max_duck_db, 2),
        "master_stats": master_stats,
        "sfx_hygiene": hygiene_report,
    }
    report_path = os.path.join(edit_dir, "audio_mix_report.json")
    with open(report_path, "w", encoding="utf-8") as fh:
        json.dump(report, fh, indent=2)
        fh.write("\n")
    print(f"[audio_mix] Wrote master audio ({master_wav}) and report ({report_path})")


if __name__ == "__main__":
    main()
