#!/usr/bin/env python3
"""Reproducible Phase 1 foley generator using local offline earshot bank + DSP.

Generates/overwrites 25 stereo 44.1 kHz 16-bit PCM WAV files in assets/audio/ch01/foley/.
Strict offline execution (HF_HUB_OFFLINE=1); never invokes --listen, --ast, or realness.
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
OUT_DIR = ROOT / "assets" / "audio" / "ch01" / "foley"
PSYCHO_DIR = ROOT / "assets" / "audio" / "ch01" / "psycho"
EARSHOT = Path("/home/dharmishthantal/.local/bin/earshot")
TARGET_SR = 44100
PEAK_CEIL_DB = -2.0  # Leave headroom so oversampled true peak stays <= -1.5 dBTP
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


def _sfx_render(tmp: Path, tag: str, sound_id: str, seed: int, dur: float | None = None, apex: float | None = None) -> np.ndarray:
    out_wav = tmp / f"{tag}.wav"
    args = ["sfx", "render", sound_id, "--seed", str(seed), "--sr", str(TARGET_SR)]
    if dur is not None:
        args += ["--dur", f"{dur:.3f}"]
    if apex is not None:
        args += ["--apex", f"{apex:.3f}"]
    return _run_earshot(args, out_wav)


def _make_sound(tmp: Path, tag: str, sound_id: str, seed: int, dur: float | None = None, events: int | None = 1) -> np.ndarray:
    out_wav = tmp / f"{tag}.wav"
    args = ["make", "--sound", sound_id, "--seed", str(seed)]
    if events is not None:
        args += ["--events", str(events)]
    if dur is not None:
        args += ["--dur", f"{dur:.3f}"]
    return _run_earshot(args, out_wav)


def _butter(x: np.ndarray, kind: str, freq: float | tuple[float, float], order: int = 4) -> np.ndarray:
    nyq = TARGET_SR * 0.5
    if isinstance(freq, tuple):
        wn = [max(20.0, freq[0]) / nyq, min(nyq * 0.96, freq[1]) / nyq]
    else:
        wn = max(20.0, min(nyq * 0.96, freq)) / nyq
    sos = signal.butter(order, wn, btype=kind, output="sos")
    if x.shape[0] < 32:
        return x
    return signal.sosfiltfilt(sos, x, axis=0)


def _dc_remove(x: np.ndarray) -> np.ndarray:
    return x - np.mean(x, axis=0, keepdims=True)


def _pitch_shift_resample(x: np.ndarray, rate: float) -> np.ndarray:
    """Rate < 1.0 pitches down and lengthens."""
    n_out = max(64, int(round(x.shape[0] / rate)))
    return signal.resample(x, n_out, axis=0)


def _find_onset(x: np.ndarray, rel_thresh: float = 0.08, pre_ms: float = 6.0) -> int:
    mono = np.max(np.abs(x), axis=1)
    peak = float(np.max(mono))
    if peak <= 1e-8:
        return 0
    idx = int(np.argmax(mono >= peak * rel_thresh))
    pre = int(TARGET_SR * pre_ms / 1000.0)
    return max(0, idx - pre)


def _find_active_window(x: np.ndarray, dur_s: float, pre_ms: float = 8.0) -> np.ndarray:
    """Extract dur_s around the highest-energy window starting near onset."""
    n = int(round(dur_s * TARGET_SR))
    if x.shape[0] <= n:
        pad = np.zeros((n - x.shape[0], 2), dtype=np.float64)
        return np.vstack([x, pad])
    mono_sq = np.mean(x * x, axis=1)
    peak_idx = int(np.argmax(np.sqrt(mono_sq)))
    win_start = _find_onset(x, rel_thresh=0.10, pre_ms=pre_ms)
    if peak_idx - win_start > int(n * 0.65):
        win_start = max(0, peak_idx - int(n * 0.22))
    win_start = min(win_start, x.shape[0] - n)
    return x[win_start : win_start + n].copy()


def _trim_single_hit(x: np.ndarray, dur_s: float, pre_ms: float = 5.0, fade_in_ms: float = 4.0, fade_out_ms: float = 45.0) -> np.ndarray:
    y = _find_active_window(x, dur_s, pre_ms=pre_ms)
    y = _apply_fades(y, fade_in_ms=fade_in_ms, fade_out_ms=fade_out_ms)
    return y


def _apply_fades(x: np.ndarray, fade_in_ms: float = 5.0, fade_out_ms: float = 40.0) -> np.ndarray:
    y = x.copy()
    n = y.shape[0]
    fi = min(int(TARGET_SR * fade_in_ms / 1000.0), n // 3)
    fo = min(int(TARGET_SR * fade_out_ms / 1000.0), n // 2)
    if fi > 1:
        ramp = 0.5 - 0.5 * np.cos(np.linspace(0.0, np.pi, fi))
        y[:fi] *= ramp[:, None]
    if fo > 1:
        ramp = 0.5 + 0.5 * np.cos(np.linspace(0.0, np.pi, fo))
        y[n - fo :] *= ramp[:, None]
    return y


def _shape_tail_decay(x: np.ndarray, decay_start_frac: float = 0.45, curve: float = 1.8) -> np.ndarray:
    """Gentle monotonic taper after transient so earshot doesn't flag a rising tail."""
    y = x.copy()
    n = y.shape[0]
    s = int(n * decay_start_frac)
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


def _normalize_rms_capped(x: np.ndarray, target_rms_db: float, peak_ceil_db: float = PEAK_CEIL_DB) -> np.ndarray:
    y = _dc_remove(x)
    cur = _active_rms(y)
    if cur > 1e-8:
        target = 10.0 ** (target_rms_db / 20.0)
        y = y * (target / cur)
    # Soft knee compression only if peaks exceed ceiling to preserve consistent RMS across takes.
    ceil_lin = 10.0 ** (peak_ceil_db / 20.0)
    pk = float(np.max(np.abs(y)))
    if pk > ceil_lin:
        knee = ceil_lin * 0.72
        mag = np.abs(y)
        over = mag > knee
        if np.any(over):
            y[over] = np.sign(y[over]) * (knee + (ceil_lin - knee) * np.tanh((mag[over] - knee) / (ceil_lin - knee)))
    return _soft_limit(y, peak_ceil_db)


def _normalize_peak(x: np.ndarray, target_peak_db: float = PEAK_CEIL_DB) -> np.ndarray:
    y = _dc_remove(x)
    pk = float(np.max(np.abs(y)))
    if pk > 1e-8:
        y = y * ((10.0 ** (target_peak_db / 20.0)) / pk)
    return _soft_limit(y, target_peak_db)


def _to_mono_centered(x: np.ndarray, width: float = 0.25) -> np.ndarray:
    """Keep player foley anchored near center with subtle natural stereo spread."""
    mid = np.mean(x, axis=1, keepdims=True)
    side = (x[:, :1] - x[:, 1:2]) * 0.5 * width
    return np.hstack([mid + side, mid - side])


def _write_wav(path: Path, x: np.ndarray) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    y = np.clip(x, -0.9999, 0.9999)
    sf.write(str(path), y, TARGET_SR, subtype="PCM_16")


def build_all() -> None:
    OUT_DIR.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(prefix="phase1_audio_") as td:
        tmp = Path(td)

        # 1. jump_swish.wav (~0.30s): weighted dark wool cloak + air whoosh, zero pitch glide/beep.
        cloth = _sfx_render(tmp, "jump_cloth", "swipe/cloth", seed=7101, dur=0.30, apex=0.078)
        airy = _make_sound(tmp, "jump_airy", "whoosh/airy", seed=7102, dur=0.32, events=1)
        cape = _sfx_render(tmp, "jump_cape", "whoosh_big/cape", seed=7103, dur=0.30, apex=0.082)
        cloth = _butter(_dc_remove(cloth), "bandpass", (110.0, 2600.0), order=2)
        airy = _trim_single_hit(_butter(_dc_remove(airy), "bandpass", (140.0, 2200.0), order=2), 0.30, pre_ms=10.0, fade_in_ms=14.0, fade_out_ms=80.0)
        cape = _butter(_dc_remove(cape), "bandpass", (65.0, 780.0), order=2)
        # Re-envelope airy so its apex aligns with cloth around ~0.078s (prevents stacked double peak).
        t = np.linspace(0.0, 1.0, cloth.shape[0])
        env_whoosh = np.sin(np.pi * np.clip(t / 0.26, 0.0, 0.5)) * np.exp(-3.8 * np.maximum(0.0, t - 0.26))
        airy *= env_whoosh[:, None]
        jump = _mix_aligned([
            (cloth / max(_rms(cloth), 1e-6), 0.72, 0),
            (airy / max(_rms(airy), 1e-6), 0.42, 0),
            (cape / max(_rms(cape), 1e-6), 0.30, 0),
        ], 0.30)
        jump = _shape_tail_decay(jump, 0.35, 1.7)
        jump = _apply_fades(_to_mono_centered(jump, 0.35), fade_in_ms=12.0, fade_out_ms=72.0)
        jump = _normalize_peak(jump, -2.0)
        _write_wav(OUT_DIR / "jump_swish.wav", jump)

        # 2. wall_kick_swish.wav (~0.24s): crisp muffled boot push-off + short cloak snap.
        wk_boot = _make_sound(tmp, "wk_boot", "step/concrete", seed=7201, events=1)
        wk_boot = _trim_single_hit(_butter(_dc_remove(wk_boot), "bandpass", (55.0, 2400.0), order=2), 0.17, pre_ms=5.0, fade_in_ms=3.0, fade_out_ms=50.0)
        wk_boot = _shape_tail_decay(wk_boot, 0.35, 1.8)
        wk_cloth = _sfx_render(tmp, "wk_cloth", "swipe/cloth", seed=7202, dur=0.22, apex=0.048)
        wk_cloth = _butter(_dc_remove(wk_cloth), "bandpass", (160.0, 3000.0), order=2)
        wk = _mix_aligned([
            (wk_boot / max(_rms(wk_boot), 1e-6), 0.80, 0),
            (wk_cloth / max(_rms(wk_cloth), 1e-6), 0.46, int(0.008 * TARGET_SR)),
        ], 0.24)
        wk = _shape_tail_decay(wk, 0.38, 1.9)
        wk = _apply_fades(_to_mono_centered(wk, 0.28), fade_in_ms=4.0, fade_out_ms=60.0)
        wk = _normalize_peak(wk, -2.0)
        _write_wav(OUT_DIR / "wall_kick_swish.wav", wk)

        # 3. turn_whip.wav (~0.18s): subtle dark cloak hem flick + faint sole scuff.
        tw_cloth = _make_sound(tmp, "tw_cloth", "cloth/rustle", seed=7301, events=1)
        tw_cloth = _trim_single_hit(_butter(_dc_remove(tw_cloth), "bandpass", (170.0, 3200.0), order=2), 0.18, pre_ms=8.0, fade_in_ms=10.0, fade_out_ms=55.0)
        tw_scuff = _make_sound(tmp, "tw_scuff", "step/concrete", seed=7302, events=1)
        tw_scuff = _trim_single_hit(_butter(_dc_remove(tw_scuff), "bandpass", (280.0, 2200.0), order=2), 0.14, pre_ms=5.0, fade_in_ms=8.0, fade_out_ms=45.0)
        tw = _mix_aligned([
            (tw_cloth / max(_rms(tw_cloth), 1e-6), 0.78, 0),
            (tw_scuff / max(_rms(tw_scuff), 1e-6), 0.26, int(0.006 * TARGET_SR)),
        ], 0.18)
        tw = _shape_tail_decay(tw, 0.40, 1.8)
        tw = _apply_fades(_to_mono_centered(tw, 0.25), fade_in_ms=9.0, fade_out_ms=55.0)
        tw = _normalize_peak(tw, -3.0)
        _write_wav(OUT_DIR / "turn_whip.wav", tw)

        # 4. 5 surfaces x 4 takes = 20 footsteps (consistent active RMS ~ -19.0 dBFS).
        step_durs_stone = [0.21, 0.19, 0.22, 0.20]
        for i, dur in enumerate(step_durs_stone, start=1):
            raw = _make_sound(tmp, f"stone_{i}", "step/concrete", seed=1100 + i * 7, events=1)
            y = _butter(_dc_remove(raw), "bandpass", (48.0, 3200.0), order=2)
            y = _trim_single_hit(y, dur, pre_ms=5.0, fade_in_ms=3.5, fade_out_ms=55.0)
            y = _shape_tail_decay(y, 0.35, 1.8)
            y = _normalize_rms_capped(_to_mono_centered(y, 0.18), -19.0, -2.0)
            _write_wav(OUT_DIR / f"step_stone_{i:02d}.wav", y)

        step_durs_tile = [0.18, 0.17, 0.19, 0.18]
        for i, dur in enumerate(step_durs_tile, start=1):
            raw = _make_sound(tmp, f"tile_{i}", "step/tile", seed=1200 + i * 11, events=1)
            y = _butter(_dc_remove(raw), "bandpass", (58.0, 4500.0), order=2)
            y = _trim_single_hit(y, dur, pre_ms=4.5, fade_in_ms=3.0, fade_out_ms=48.0)
            y = _shape_tail_decay(y, 0.34, 1.9)
            y = _normalize_rms_capped(_to_mono_centered(y, 0.18), -19.0, -2.0)
            _write_wav(OUT_DIR / f"step_tile_{i:02d}.wav", y)

        step_durs_metal = [0.22, 0.21, 0.23, 0.20]
        for i, dur in enumerate(step_durs_metal, start=1):
            base = _make_sound(tmp, f"metal_{i}", "step/metal", seed=1300 + i * 13, events=1)
            ring = _make_sound(tmp, f"metal_res_{i}", "tick/metal", seed=1350 + i * 17, events=1)
            base = _trim_single_hit(_butter(_dc_remove(base), "bandpass", (55.0, 3800.0), order=2), dur, pre_ms=4.5, fade_in_ms=3.0, fade_out_ms=55.0)
            ring = _trim_single_hit(_butter(_dc_remove(ring), "bandpass", (600.0, 2400.0), order=3), dur, pre_ms=4.0, fade_in_ms=3.0, fade_out_ms=70.0)
            y = _mix_aligned([
                (base / max(_rms(base), 1e-6), 0.90, 0),
                (ring / max(_rms(ring), 1e-6), 0.16, 0),
            ], dur)
            y = _shape_tail_decay(y, 0.32, 1.7)
            y = _apply_fades(y, fade_in_ms=3.0, fade_out_ms=55.0)
            y = _normalize_rms_capped(_to_mono_centered(y, 0.20), -19.0, -2.0)
            _write_wav(OUT_DIR / f"step_metal_{i:02d}.wav", y)

        step_durs_wet = [0.25, 0.24, 0.26, 0.23]
        for i, dur in enumerate(step_durs_wet, start=1):
            mud = _make_sound(tmp, f"wet_mud_{i}", "step/mud", seed=1400 + i * 19, events=1)
            pud = _make_sound(tmp, f"wet_pud_{i}", "step/puddle", seed=1450 + i * 23, events=1)
            mud = _trim_single_hit(_butter(_dc_remove(mud), "bandpass", (48.0, 3000.0), order=2), dur, pre_ms=6.0, fade_in_ms=4.0, fade_out_ms=65.0)
            pud = _trim_single_hit(_butter(_dc_remove(pud), "bandpass", (140.0, 3400.0), order=2), dur, pre_ms=6.0, fade_in_ms=5.0, fade_out_ms=70.0)
            y = _mix_aligned([
                (mud / max(_rms(mud), 1e-6), 0.88, 0),
                (pud / max(_rms(pud), 1e-6), 0.22, 0),
            ], dur)
            y = _shape_tail_decay(y, 0.38, 1.7)
            y = _apply_fades(y, fade_in_ms=4.0, fade_out_ms=65.0)
            y = _normalize_rms_capped(_to_mono_centered(y, 0.20), -19.5, -2.0)
            _write_wav(OUT_DIR / f"step_wet_{i:02d}.wav", y)

        step_durs_rot = [0.26, 0.25, 0.27, 0.24]
        rot_rates = [0.85, 0.82, 0.88, 0.84]
        for i, (dur, rate) in enumerate(zip(step_durs_rot, rot_rates), start=1):
            mud = _make_sound(tmp, f"rot_mud_{i}", "step/mud", seed=1500 + i * 29, events=1)
            mud = _pitch_shift_resample(_dc_remove(mud), rate)
            mud = _trim_single_hit(_butter(mud, "bandpass", (42.0, 1900.0), order=2), dur, pre_ms=7.0, fade_in_ms=6.0, fade_out_ms=72.0)
            body = _make_sound(tmp, f"rot_body_{i}", "punch/body", seed=1550 + i * 31, events=1)
            body = _trim_single_hit(_butter(_dc_remove(body), "bandpass", (42.0, 480.0), order=2), dur, pre_ms=5.0, fade_in_ms=5.0, fade_out_ms=72.0)
            fib = _make_sound(tmp, f"rot_fib_{i}", "step/leaves", seed=1580 + i * 37, events=1)
            fib = _trim_single_hit(_butter(_dc_remove(fib), "bandpass", (380.0, 1950.0), order=2), dur, pre_ms=6.0, fade_in_ms=6.0, fade_out_ms=65.0)
            y = _mix_aligned([
                (mud / max(_rms(mud), 1e-6), 0.72, 0),
                (body / max(_rms(body), 1e-6), 0.42, 0),
                (fib / max(_rms(fib), 1e-6), 0.16, 0),
            ], dur)
            y = _shape_tail_decay(y, 0.36, 1.8)
            y = _apply_fades(y, fade_in_ms=6.0, fade_out_ms=72.0)
            y = _normalize_rms_capped(_to_mono_centered(y, 0.22), -20.0, -2.5)
            _write_wav(OUT_DIR / f"step_rot_{i:02d}.wav", y)

        # 5. land_soft.wav (~0.24s) and land_heavy.wav (~0.36s).
        ls_dirt = _make_sound(tmp, "ls_dirt", "land/dirt", seed=7401, events=1)
        ls_dirt = _trim_single_hit(_butter(_dc_remove(ls_dirt), "bandpass", (42.0, 2200.0), order=2), 0.24, pre_ms=5.0, fade_in_ms=4.0, fade_out_ms=68.0)
        ls_cloth = _make_sound(tmp, "ls_cloth", "cloth/rustle", seed=7402, events=1)
        ls_cloth = _trim_single_hit(_butter(_dc_remove(ls_cloth), "bandpass", (200.0, 2600.0), order=2), 0.20, pre_ms=6.0, fade_in_ms=8.0, fade_out_ms=65.0)
        ls = _mix_aligned([
            (ls_dirt / max(_rms(ls_dirt), 1e-6), 0.90, 0),
            (ls_cloth / max(_rms(ls_cloth), 1e-6), 0.18, int(0.008 * TARGET_SR)),
        ], 0.24)
        ls = _shape_tail_decay(ls, 0.35, 1.8)
        ls = _apply_fades(_to_mono_centered(ls, 0.22), fade_in_ms=4.0, fade_out_ms=68.0)
        ls = _normalize_peak(ls, -2.0)
        _write_wav(OUT_DIR / "land_soft.wav", ls)

        lh_conc = _make_sound(tmp, "lh_conc", "land/concrete", seed=7501, events=1)
        lh_conc = _trim_single_hit(_butter(_dc_remove(lh_conc), "bandpass", (38.0, 2500.0), order=2), 0.36, pre_ms=5.0, fade_in_ms=3.5, fade_out_ms=95.0)
        lh_sub = _make_sound(tmp, "lh_sub", "land/dirt", seed=7502, events=1)
        lh_sub = _trim_single_hit(_butter(_dc_remove(lh_sub), "bandpass", (38.0, 420.0), order=2), 0.34, pre_ms=5.0, fade_in_ms=4.0, fade_out_ms=95.0)
        lh_cloth = _make_sound(tmp, "lh_cloth", "cloth/rustle", seed=7503, events=1)
        lh_cloth = _trim_single_hit(_butter(_dc_remove(lh_cloth), "bandpass", (190.0, 2500.0), order=2), 0.28, pre_ms=6.0, fade_in_ms=10.0, fade_out_ms=80.0)
        lh = _mix_aligned([
            (lh_conc / max(_rms(lh_conc), 1e-6), 0.85, 0),
            (lh_sub / max(_rms(lh_sub), 1e-6), 0.45, 0),
            (lh_cloth / max(_rms(lh_cloth), 1e-6), 0.20, int(0.012 * TARGET_SR)),
        ], 0.36)
        lh = _shape_tail_decay(lh, 0.36, 1.7)
        lh = _apply_fades(_to_mono_centered(lh, 0.24), fade_in_ms=3.5, fade_out_ms=95.0)
        lh = _normalize_peak(lh, -2.0)
        _write_wav(OUT_DIR / "land_heavy.wav", lh)

        # 6. psycho/uncomfortable_beep_pulse.wav (~2.2s): organic hollow exhale + damp structural creak (zero sine beep).
        PSYCHO_DIR.mkdir(parents=True, exist_ok=True)
        dread_dur = 2.2
        sigh = _make_sound(tmp, "dread_sigh", "sigh/person", seed=8101, dur=dread_dur, events=1)
        airy_d = _make_sound(tmp, "dread_airy", "whoosh/airy", seed=8102, dur=dread_dur, events=1)
        creak = _make_sound(tmp, "dread_creak", "floor/creak", seed=8103, dur=1.6, events=1)
        sigh = _butter(_dc_remove(sigh), "bandpass", (120.0, 950.0), order=3)
        airy_d = _butter(_dc_remove(airy_d), "bandpass", (120.0, 950.0), order=3)
        creak = _pitch_shift_resample(_dc_remove(creak), 0.72)
        creak = _butter(creak, "bandpass", (75.0, 520.0), order=3)
        n_d = int(round(dread_dur * TARGET_SR))
        td_vec = np.linspace(0.0, 1.0, n_d)
        # Slow claustrophobic breath swell: 0.35s fade-in, gentle mid peak, soft natural tail.
        env_d = np.sin(np.pi * np.clip(td_vec / 0.32, 0.0, 0.5)) * np.exp(-2.15 * np.maximum(0.0, td_vec - 0.32))
        def _fit_len(arr: np.ndarray, target_n: int) -> np.ndarray:
            if arr.shape[0] >= target_n:
                return arr[:target_n].copy()
            return np.vstack([arr, np.zeros((target_n - arr.shape[0], 2), dtype=np.float64)])
        sigh_f = _fit_len(sigh, n_d) * env_d[:, None]
        airy_f = _fit_len(airy_d, n_d) * env_d[:, None]
        creak_f = _fit_len(creak, n_d)
        dread = _mix_aligned([
            (sigh_f / max(_rms(sigh_f), 1e-6), 0.72, 0),
            (airy_f / max(_rms(airy_f), 1e-6), 0.50, 0),
            (creak_f / max(_rms(creak_f), 1e-6), 0.24, int(0.18 * TARGET_SR)),
        ], dread_dur)
        dread = _butter(_dc_remove(dread), "lowpass", 1750.0, order=5)
        dread = _apply_fades(dread, fade_in_ms=350.0, fade_out_ms=420.0)
        dread = _normalize_rms_capped(dread, -21.0, -2.5)
        _write_wav(PSYCHO_DIR / "uncomfortable_beep_pulse.wav", dread)

    print("Generated 25 phase1 foley WAVs + organic dread swell")


if __name__ == "__main__":
    if not EARSHOT.exists():
        print(f"ERROR: earshot binary not found at {EARSHOT}", file=sys.stderr)
        sys.exit(1)
    build_all()
