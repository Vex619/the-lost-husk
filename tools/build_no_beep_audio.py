#!/usr/bin/env python3
"""Offline non-tonal replacement generator for the 7 beep/ringing Chapter 01 WAVs.

Uses local `earshot` foley bank (HF_HUB_OFFLINE=1, zero --listen/--ast/realness)
plus pedalboard.Reverb (ZERO pure sine oscillators, ZERO skull_ir modal ringing).
Writes canonical 16-bit 44.1 kHz stereo PCM WAVs with strict anti-tonality checks.
"""
from __future__ import annotations

import math
import os
import subprocess
import sys
import tempfile
from pathlib import Path

import numpy as np
import pedalboard as pb
import soundfile as sf
from scipy import signal

ROOT = Path(__file__).resolve().parent.parent
CH01_DIR = ROOT / "assets" / "audio" / "ch01"
EARSHOT = Path("/home/dharmishthantal/.local/bin/earshot")
SR = 44100
PEAK_CEIL_DB = -2.0
TRUE_PEAK_LIMIT_DB = -1.5


def _env() -> dict[str, str]:
    env = os.environ.copy()
    env["HF_HUB_OFFLINE"] = "1"
    env["TRANSFORMERS_OFFLINE"] = "1"
    return env


def _make_sound(tmp: Path, tag: str, sound_id: str, seed: int, dur: float | None = None, events: int | None = 1) -> np.ndarray:
    out_wav = tmp / f"{tag}.wav"
    cmd = [str(EARSHOT), "make", "--sound", sound_id, "--seed", str(seed)]
    if events is not None:
        cmd += ["--events", str(events)]
    if dur is not None:
        cmd += ["--dur", f"{dur:.3f}"]
    cmd += ["-o", str(out_wav)]
    res = subprocess.run(cmd, env=_env(), capture_output=True, text=True)
    if res.returncode != 0:
        raise RuntimeError(f"earshot failed ({res.returncode}): {' '.join(cmd)}\n{res.stderr}\n{res.stdout}")
    data, sr = sf.read(str(out_wav), dtype="float64", always_2d=True)
    if data.shape[1] == 1:
        data = np.repeat(data, 2, axis=1)
    elif data.shape[1] > 2:
        data = data[:, :2]
    if sr != SR:
        g = int(np.gcd(sr, SR))
        data = signal.resample_poly(data, SR // g, sr // g, axis=0)
    return data


def _dc_remove(x: np.ndarray) -> np.ndarray:
    return x - np.mean(x, axis=0, keepdims=True)


def _butter(x: np.ndarray, kind: str, freq: float | tuple[float, float], order: int = 4) -> np.ndarray:
    nyq = SR * 0.5
    if isinstance(freq, tuple):
        wn: float | list[float] = [max(20.0, freq[0]) / nyq, min(nyq * 0.96, freq[1]) / nyq]
    else:
        wn = max(20.0, min(nyq * 0.96, freq)) / nyq
    sos = signal.butter(order, wn, btype=kind, output="sos")
    if x.shape[0] < 32:
        return x
    return signal.sosfiltfilt(sos, x, axis=0)


def _pitch_resample(x: np.ndarray, rate: float) -> np.ndarray:
    n_out = max(64, int(round(x.shape[0] / rate)))
    return signal.resample(x, n_out, axis=0)


def _pink_noise_stereo(n: int, rng: np.random.Generator) -> np.ndarray:
    cols = []
    freqs = np.fft.rfftfreq(n, d=1.0 / SR)
    scale = np.where(freqs > 12.0, 1.0 / np.sqrt(np.maximum(freqs, 12.0)), 0.0)
    for _ in range(2):
        w = rng.standard_normal(n)
        spec = np.fft.rfft(w)
        out = np.fft.irfft(spec * scale, n=n)
        out /= max(float(np.max(np.abs(out))), 1e-6)
        cols.append(out)
    return np.stack(cols, axis=1)


def _fit_len(x: np.ndarray, n: int) -> np.ndarray:
    if x.shape[0] >= n:
        return x[:n].copy()
    return np.vstack([x, np.zeros((n - x.shape[0], 2), dtype=np.float64)])


def _rms(x: np.ndarray) -> float:
    return float(np.sqrt(np.mean(x * x) + 1e-18))


def _active_rms(x: np.ndarray, thresh_db: float = -35.0) -> float:
    mono = np.sqrt(np.mean(x * x, axis=1) + 1e-18)
    pk = float(np.max(mono))
    if pk < 1e-8:
        return 0.0
    mask = mono >= pk * (10.0 ** (thresh_db / 20.0))
    return float(np.sqrt(np.mean(x[mask] ** 2) + 1e-18)) if np.any(mask) else _rms(x)


def _mix_layers(layers: list[tuple[np.ndarray, float, float]], total_s: float) -> np.ndarray:
    n = int(round(total_s * SR))
    out = np.zeros((n, 2), dtype=np.float64)
    for arr, gain, offset_s in layers:
        idx = int(round(offset_s * SR))
        start = max(0, idx)
        src_start = max(0, -idx)
        count = min(n - start, arr.shape[0] - src_start)
        if count > 0:
            out[start : start + count] += arr[src_start : src_start + count] * gain
    return out


def _apply_fades(x: np.ndarray, fade_in_ms: float = 12.0, fade_out_ms: float = 60.0) -> np.ndarray:
    y = x.copy()
    n = y.shape[0]
    fi = min(int(SR * fade_in_ms / 1000.0), n // 3)
    fo = min(int(SR * fade_out_ms / 1000.0), n // 2)
    if fi > 1:
        y[:fi] *= (0.5 - 0.5 * np.cos(np.linspace(0.0, np.pi, fi)))[:, None]
    if fo > 1:
        y[n - fo :] *= (0.5 + 0.5 * np.cos(np.linspace(0.0, np.pi, fo)))[:, None]
    return y


def _true_peak_db(x: np.ndarray) -> float:
    up = signal.resample_poly(x, 4, 1, axis=0)
    return 20.0 * math.log10(max(float(np.max(np.abs(up))), 1e-12))


def _reverb(x: np.ndarray, room_size: float, damping: float, wet: float, dry: float, width: float = 0.78) -> np.ndarray:
    board = pb.Pedalboard([
        pb.Reverb(room_size=room_size, damping=damping, wet_level=wet, dry_level=dry, width=width)
    ])
    return board(x.T.astype(np.float32), SR).T.astype(np.float64)


def _master_write(x: np.ndarray, rel: str, target_rms_db: float, fade_in_ms: float, fade_out_ms: float) -> np.ndarray:
    y = _dc_remove(x)
    y = _apply_fades(y, fade_in_ms=fade_in_ms, fade_out_ms=fade_out_ms)
    cur = _active_rms(y)
    if cur > 1e-8:
        y *= (10.0 ** (target_rms_db / 20.0)) / cur
    ceil_lin = 10.0 ** (PEAK_CEIL_DB / 20.0)
    pk = float(np.max(np.abs(y)))
    if pk > ceil_lin:
        knee = ceil_lin * 0.70
        mag = np.abs(y)
        over = mag > knee
        if np.any(over):
            y[over] = np.sign(y[over]) * (knee + (ceil_lin - knee) * np.tanh((mag[over] - knee) / (ceil_lin - knee)))
    y = _dc_remove(y)
    pk = float(np.max(np.abs(y)))
    if pk > ceil_lin:
        y *= ceil_lin / pk
    tp = _true_peak_db(y)
    if tp > TRUE_PEAK_LIMIT_DB:
        y *= 10.0 ** ((TRUE_PEAK_LIMIT_DB - tp - 0.15) / 20.0)
    y = _apply_fades(y, fade_in_ms=min(fade_in_ms, 16.0), fade_out_ms=min(fade_out_ms, 80.0))
    y = _dc_remove(y)

    out_path = CH01_DIR / rel
    out_path.parent.mkdir(parents=True, exist_ok=True)
    tmp_f = out_path.with_suffix(".tmp.wav")
    sf.write(str(tmp_f), np.clip(y, -0.9999, 0.9999), SR, subtype="FLOAT")
    subprocess.run(
        ["ffmpeg", "-y", "-loglevel", "error", "-i", str(tmp_f), "-ar", str(SR), "-ac", "2", "-c:a", "pcm_s16le", str(out_path)],
        check=True,
    )
    tmp_f.unlink()
    return y


def _spectral_check(rel: str, data: np.ndarray) -> tuple[bool, str]:
    mono = np.mean(data, axis=1)
    f, _, Sxx = signal.spectrogram(mono, fs=SR, nperseg=min(2048, len(mono)), noverlap=min(1024, len(mono) // 2))
    mean_spec = np.mean(Sxx, axis=1)
    tot_all = float(np.sum(mean_spec)) + 1e-18
    mask400 = f >= 400.0
    avg_share_400 = float(np.max(mean_spec[mask400])) / tot_all if np.any(mask400) else 0.0
    avg_f_400 = float(f[mask400][int(np.argmax(mean_spec[mask400]))]) if np.any(mask400) else 0.0
    avg_pk_all = float(np.max(mean_spec)) / tot_all
    hi_ratio = float(np.sum(mean_spec[f > 3200.0])) / tot_all

    if Sxx.shape[1] >= 3:
        Sm = (Sxx[:, :-2] + Sxx[:, 1:-1] + Sxx[:, 2:]) / 3.0
    else:
        Sm = Sxx
    fr_rms = np.sqrt(np.mean(Sm, axis=0) + 1e-18)
    pk_rms = float(np.max(fr_rms))
    active = fr_rms >= pk_rms * 0.15
    if not np.any(active):
        return False, "no active frames"
    S_act = Sm[:, active]
    tot_a = np.sum(S_act, axis=0) + 1e-18
    sh = np.max(S_act[mask400, :], axis=0) / tot_a if np.any(mask400) else np.zeros(S_act.shape[1])
    worst_idx = int(np.argmax(sh))
    sust3_share_400 = float(sh[worst_idx])
    worst_f = float(f[mask400][int(np.argmax(S_act[mask400, worst_idx]))]) if np.any(mask400) else 0.0

    peak_db = 20.0 * math.log10(max(float(np.max(np.abs(data))), 1e-12))
    tp_db = _true_peak_db(data)
    rms_db = 20.0 * math.log10(max(_rms(data), 1e-12))
    dc = float(np.max(np.abs(np.mean(data, axis=0))))
    ok = (avg_share_400 < 0.10) and (sust3_share_400 < 0.18) and (peak_db <= -1.9) and (tp_db <= -1.45) and (dc < 0.005)
    if rel == "psycho/uncomfortable_beep_pulse.wav":
        ok = ok and (avg_pk_all < 0.08) and (hi_ratio <= 0.05)
    msg = (
        f"{rel:<40} dur={len(data)/SR:4.2f}s pk={peak_db:5.2f} tp={tp_db:5.2f} "
        f"rms={rms_db:6.2f} dc={dc:.5f} avg400+={avg_share_400*100:4.1f}%@{avg_f_400:4.0f}Hz "
        f"s3={sust3_share_400*100:4.1f}%@{worst_f:4.0f}Hz pkAll={avg_pk_all:.3f}"
    )
    return ok, msg


def _trim_onset(x: np.ndarray, dur_s: float, pre_ms: float = 10.0) -> np.ndarray:
    n = int(round(dur_s * SR))
    mono = np.max(np.abs(x), axis=1)
    pk = float(np.max(mono))
    start = max(0, int(np.argmax(mono >= pk * 0.08)) - int(SR * pre_ms / 1000.0)) if pk > 1e-8 else 0
    return _fit_len(x[start:], n)


def build_all() -> int:
    if not EARSHOT.exists():
        print(f"ERROR: earshot missing at {EARSHOT}", file=sys.stderr)
        return 1
    rng = np.random.default_rng(20261221)
    results: list[tuple[bool, str]] = []

    with tempfile.TemporaryDirectory(prefix="no_beep_audio_") as td:
        tmp = Path(td)

        # 1. foley/eye_wet_blink.wav (~0.36s): soft damp membrane rustle/squelch, 70-900 Hz (zero >1 kHz pop).
        eb_mud = _pitch_resample(_dc_remove(_make_sound(tmp, "eb_mud", "step/mud", 9101, events=1)), 0.78)
        eb_mud = _trim_onset(_butter(eb_mud, "bandpass", (65.0, 680.0), 3), 0.36, pre_ms=14.0)
        eb_cloth = _trim_onset(_butter(_dc_remove(_make_sound(tmp, "eb_cloth", "cloth/rustle", 9102, events=1)), "bandpass", (120.0, 900.0), 3), 0.34, pre_ms=14.0)
        eb_pn = _butter(_pink_noise_stereo(int(round(0.36 * SR)), rng), "bandpass", (90.0, 820.0), 3)
        t_eb = np.linspace(0.0, 1.0, eb_mud.shape[0])
        env_eb = (np.sin(np.pi * np.clip(t_eb / 0.24, 0.0, 0.5)) ** 1.4) * np.exp(-2.8 * np.maximum(0.0, t_eb - 0.24))
        eb = _mix_layers([
            ((eb_mud / max(_rms(eb_mud), 1e-6)) * env_eb[:, None], 0.52, 0.0),
            ((eb_cloth / max(_rms(eb_cloth), 1e-6)) * env_eb[: eb_cloth.shape[0], None], 0.62, 0.015),
            ((eb_pn / max(_rms(eb_pn), 1e-6)) * env_eb[:, None], 0.26, 0.0),
        ], 0.36)
        eb = _butter(eb, "lowpass", 880.0, 5)
        eb_m = _master_write(eb, "foley/eye_wet_blink.wav", target_rms_db=-20.0, fade_in_ms=26.0, fade_out_ms=90.0)
        results.append(_spectral_check("foley/eye_wet_blink.wav", eb_m))

        # 2. ambience/creepy_ambi_groan_01.wav (~4.2s): pitched-down door/creak + boom/heavy + low bunker air (<=560 Hz, NO skull_ir).
        g1_dur = 4.2
        n_g1 = int(SR * g1_dur)
        g1_cr = _pitch_resample(_dc_remove(_make_sound(tmp, "g1_cr", "door/creak", 9201, dur=2.1, events=1)), 0.42)
        g1_cr = _butter(_fit_len(g1_cr, n_g1), "bandpass", (48.0, 380.0), 5)
        g1_bm = _pitch_resample(_dc_remove(_make_sound(tmp, "g1_bm", "boom/heavy", 9202, dur=2.0, events=1)), 0.62)
        g1_bm = _butter(_fit_len(g1_bm, n_g1), "lowpass", 320.0, 4)
        g1_air = _butter(_pink_noise_stereo(n_g1, rng), "bandpass", (42.0, 420.0), 3)
        t_g1 = np.linspace(0.0, 1.0, n_g1)
        env_g1 = (np.sin(np.pi * np.clip(t_g1 / 0.28, 0.0, 0.5)) ** 1.2) * np.exp(-1.55 * np.maximum(0.0, t_g1 - 0.35))
        g1 = _mix_layers([
            (g1_cr / max(_rms(g1_cr), 1e-6), 0.18, 0.12),
            (g1_bm / max(_rms(g1_bm), 1e-6), 0.56, 0.05),
            ((g1_air / max(_rms(g1_air), 1e-6)) * env_g1[:, None], 0.56, 0.0),
        ], g1_dur)
        g1 = _reverb(g1, room_size=0.84, damping=0.78, wet=0.38, dry=0.70)
        g1 = _butter(g1, "lowpass", 520.0, 6)
        g1_m = _master_write(g1, "ambience/creepy_ambi_groan_01.wav", target_rms_db=-20.0, fade_in_ms=140.0, fade_out_ms=420.0)
        results.append(_spectral_check("ambience/creepy_ambi_groan_01.wav", g1_m))

        # 3. ambience/creepy_ambi_groan_02.wav (~4.5s): pitched-down floor/creak + thunder/crack + land/dirt settle (<=520 Hz).
        g2_dur = 4.5
        n_g2 = int(SR * g2_dur)
        g2_cr = _pitch_resample(_dc_remove(_make_sound(tmp, "g2_cr", "floor/creak", 9203, dur=2.0, events=1)), 0.38)
        g2_cr = _butter(_fit_len(g2_cr, n_g2), "bandpass", (46.0, 360.0), 5)
        g2_th = _pitch_resample(_dc_remove(_make_sound(tmp, "g2_th", "thunder/crack", 9204, dur=2.4, events=1)), 0.55)
        g2_th = _butter(_fit_len(g2_th, n_g2), "lowpass", 340.0, 4)
        g2_dr = _dc_remove(_make_sound(tmp, "g2_dr", "land/dirt", 9205, events=1))
        g2_dr = _butter(_fit_len(g2_dr, n_g2), "lowpass", 460.0, 4)
        g2_air = _butter(_pink_noise_stereo(n_g2, rng), "bandpass", (40.0, 420.0), 3)
        t_g2 = np.linspace(0.0, 1.0, n_g2)
        env_g2 = (np.sin(np.pi * np.clip(t_g2 / 0.25, 0.0, 0.5)) ** 1.3) * np.exp(-1.65 * np.maximum(0.0, t_g2 - 0.32))
        g2 = _mix_layers([
            (g2_cr / max(_rms(g2_cr), 1e-6), 0.16, 0.16),
            (g2_th / max(_rms(g2_th), 1e-6), 0.58, 0.04),
            (g2_dr / max(_rms(g2_dr), 1e-6), 0.30, 0.85),
            ((g2_air / max(_rms(g2_air), 1e-6)) * env_g2[:, None], 0.54, 0.0),
        ], g2_dur)
        g2 = _reverb(g2, room_size=0.86, damping=0.80, wet=0.40, dry=0.68)
        g2 = _butter(g2, "lowpass", 500.0, 6)
        g2_m = _master_write(g2, "ambience/creepy_ambi_groan_02.wav", target_rms_db=-20.0, fade_in_ms=160.0, fade_out_ms=460.0)
        results.append(_spectral_check("ambience/creepy_ambi_groan_02.wav", g2_m))

        # 4. ambience/wet_drip_01.wav (~0.95s) & wet_drip_02.wav (~1.05s): water/plop + step/puddle splash (NO sine chirp).
        for idx, (dur_d, s_plop, s_pud, p_rate) in enumerate([(0.95, 9301, 9302, 0.72), (1.05, 9303, 9304, 0.66)], 1):
            plop = _pitch_resample(_dc_remove(_make_sound(tmp, f"wd_plop_{idx}", "water/plop", s_plop, events=1)), p_rate)
            plop = _trim_onset(_butter(plop, "bandpass", (140.0, 1250.0), 4), dur_d * 0.48, pre_ms=6.0)
            pud = _trim_onset(_butter(_dc_remove(_make_sound(tmp, f"wd_pud_{idx}", "step/puddle", s_pud, events=1)), "bandpass", (180.0, 2200.0), 3), dur_d * 0.65, pre_ms=6.0)
            air_d = _butter(_pink_noise_stereo(int(round(dur_d * SR)), rng), "bandpass", (220.0, 1850.0), 3)
            t_d = np.linspace(0.0, 1.0, air_d.shape[0])
            air_d *= (np.exp(-5.4 * t_d))[:, None]
            wd = _mix_layers([
                (plop / max(_rms(plop), 1e-6), 0.16, 0.01),
                (pud / max(_rms(pud), 1e-6), 0.96, 0.004),
                (air_d / max(_rms(air_d), 1e-6), 0.28, 0.0),
            ], dur_d)
            wd = _reverb(wd, room_size=0.62, damping=0.72, wet=0.34, dry=0.80)
            wd = _butter(wd, "bandpass", (160.0, 2100.0), 4)
            rel = f"ambience/wet_drip_0{idx}.wav"
            wd_m = _master_write(wd, rel, target_rms_db=-20.0, fade_in_ms=6.0, fade_out_ms=140.0)
            results.append(_spectral_check(rel, wd_m))

        # 5. psycho/flatline_sag.wav (~3.2s): natural suffocating collapse to silence (replaces 1040 Hz hospital ECG beep).
        fl_dur = 3.2
        n_fl = int(SR * fl_dur)
        fl_bm = _pitch_resample(_dc_remove(_make_sound(tmp, "fl_bm", "boom/heavy", 9401, dur=2.2, events=1)), 0.55)
        fl_bm = _butter(_fit_len(fl_bm, n_fl), "lowpass", 420.0, 4)
        fl_wh = _pitch_resample(_dc_remove(_make_sound(tmp, "fl_wh", "whoosh/low", 9402, dur=2.2, events=1)), 0.72)
        fl_wh = _butter(_fit_len(fl_wh, n_fl), "bandpass", (60.0, 620.0), 3)
        fl_sg = _pitch_resample(_dc_remove(_make_sound(tmp, "fl_sg", "sigh/person", 9403, dur=2.0, events=1)), 0.78)
        fl_sg = _butter(_fit_len(fl_sg, n_fl), "bandpass", (110.0, 720.0), 3)
        fl_air = _butter(_pink_noise_stereo(n_fl, rng), "bandpass", (48.0, 480.0), 3)
        t_fl = np.arange(n_fl, dtype=np.float64) / SR
        collapse = np.ones(n_fl, dtype=np.float64)
        tail_n = int(SR * 1.2)
        collapse[-tail_n:] = (0.5 * (1.0 + np.cos(np.linspace(0.0, np.pi, tail_n)))) ** 1.9
        env_fl = np.clip(t_fl / 0.14, 0.0, 1.0) * collapse
        fl = _mix_layers([
            (fl_bm / max(_rms(fl_bm), 1e-6), 0.78, 0.0),
            (fl_wh / max(_rms(fl_wh), 1e-6), 0.58, 0.08),
            (fl_sg / max(_rms(fl_sg), 1e-6), 0.44, 0.16),
            (fl_air / max(_rms(fl_air), 1e-6), 0.34, 0.0),
        ], fl_dur) * env_fl[:, None]
        fl = _reverb(fl, room_size=0.76, damping=0.80, wet=0.32, dry=0.76)
        fl *= collapse[:, None]
        fl = _butter(fl, "lowpass", 740.0, 5)
        fl_m = _master_write(fl, "psycho/flatline_sag.wav", target_rms_db=-18.5, fade_in_ms=20.0, fade_out_ms=260.0)
        results.append(_spectral_check("psycho/flatline_sag.wav", fl_m))

        # 6. psycho/uncomfortable_beep_pulse.wav (~2.2s): two-layer broadband hollow bunker draft/exhale (zero beep/ring).
        ub_dur = 2.2
        n_ub = int(SR * ub_dur)
        ub_freqs = np.fft.rfftfreq(n_ub, d=1.0 / SR)
        ub_scale = np.where(ub_freqs > 12.0, 1.0 / (np.maximum(ub_freqs, 12.0) ** 0.55), 0.0)
        air_cols = []
        for _ in range(2):
            col = np.fft.irfft(np.fft.rfft(rng.standard_normal(n_ub)) * ub_scale, n=n_ub)
            col /= max(float(np.max(np.abs(col))), 1e-6)
            air_cols.append(col)
        ub_air = _butter(np.stack(air_cols, axis=1), "bandpass", (150.0, 1350.0), 4)
        body_cols = []
        for _ in range(2):
            col = np.fft.irfft(np.fft.rfft(rng.standard_normal(n_ub)) * ub_scale, n=n_ub)
            col /= max(float(np.max(np.abs(col))), 1e-6)
            body_cols.append(col)
        ub_body = _butter(np.stack(body_cols, axis=1), "bandpass", (120.0, 680.0), 4)
        t_ub = np.linspace(0.0, 1.0, n_ub)
        env_a = (np.sin(np.pi * np.clip(t_ub / 0.36, 0.0, 0.5)) ** 1.4) * np.exp(-2.1 * np.maximum(0.0, t_ub - 0.36))
        env_b = (np.sin(np.pi * np.clip(t_ub / 0.28, 0.0, 0.5)) ** 1.3) * np.exp(-2.6 * np.maximum(0.0, t_ub - 0.28))
        ub = (ub_air / max(_rms(ub_air), 1e-6)) * 0.65 * env_a[:, None] + (ub_body / max(_rms(ub_body), 1e-6)) * 0.45 * env_b[:, None]
        ub = _reverb(ub, room_size=0.72, damping=0.82, wet=0.35, dry=0.75, width=0.75)
        ub = _butter(ub, "bandpass", (125.0, 1380.0), 4)
        ub_m = _master_write(ub, "psycho/uncomfortable_beep_pulse.wav", target_rms_db=-21.0, fade_in_ms=380.0, fade_out_ms=480.0)
        results.append(_spectral_check("psycho/uncomfortable_beep_pulse.wav", ub_m))

    all_ok = True
    print("=== NON-TONAL AUDIO REPLACEMENT AUDIT ===")
    for ok, msg in results:
        print(f"[{'OK' if ok else 'FAIL'}] {msg}")
        if not ok:
            all_ok = False
    return 0 if all_ok else 1


if __name__ == "__main__":
    sys.exit(build_all())
