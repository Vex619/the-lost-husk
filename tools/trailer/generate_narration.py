#!/usr/bin/env python3
"""Generate, master, and subtitle the 11-line narration for The Lost Husk 4K60 trailer."""

import asyncio
import json
import math
import os
import re
import subprocess
import sys
import tempfile
import zlib
from pathlib import Path
from typing import Any

import edge_tts
import numpy as np
from scipy.signal import butter, fftconvolve, resample_poly, sosfilt

SCRIPT_PATH = Path("/home/dharmishthantal/the-lost-husk/tools/trailer/narration_script.json")
OUT_ROOT = Path("/tmp/tlh_4k_trailer")
VOICE_DIR = OUT_ROOT / "voice"
RAW_DIR = VOICE_DIR / "raw"
MANIFEST_PATH = OUT_ROOT / "narration_manifest.json"
ASS_PATH = OUT_ROOT / "subtitles.ass"
SRT_PATH = Path("/home/dharmishthantal/the-lost-husk/build/trailer/the_lost_husk_trailer.srt")

SR = 48000
TARGET_LUFS = -18.0
MAX_PEAK_DBFS = -1.5
PEAK_LIMIT_LIN = 10.0 ** ((MAX_PEAK_DBFS - 0.12) / 20.0)  # Slight headroom for TP safety
TIMELINE_S = 104.0

NUM_WORD_MAP = {
    "777": ["seven", "seven", "seven"],
    "44": ["forty", "four"],
}


def db_to_lin(db_val: float) -> float:
    return float(10.0 ** (db_val / 20.0))


def lin_to_db(lin_val: float) -> float:
    return float(20.0 * np.log10(max(lin_val, 1e-12)))


def parse_rate_pct(rate_str: str) -> int:
    m = re.fullmatch(r"([+-]?\d+)%", rate_str.strip())
    if not m:
        raise ValueError(f"Invalid rate string: {rate_str!r}")
    return int(m.group(1))


def fmt_rate_pct(val: int) -> str:
    return f"+{val}%" if val >= 0 else f"{val}%"


def clean_ascii_text(text: str) -> str:
    if "\u2014" in text or "\u2013" in text:
        raise ValueError(f"Forbidden em/en-dash in text: {text!r}")
    return text.replace("\u2018", "'").replace("\u2019", "'").replace("\u201c", '"').replace("\u201d", '"')


def tokenize_for_match(text: str) -> list[str]:
    out: list[str] = []
    for raw in re.findall(r"[A-Za-z0-9]+", text.lower()):
        if raw in NUM_WORD_MAP:
            out.extend(NUM_WORD_MAP[raw])
        else:
            out.append(raw)
    return out


async def _synthesize_once(
    text: str,
    voice: str,
    rate: str,
    pitch: str,
    mp3_path: Path,
) -> list[dict[str, Any]]:
    comm = edge_tts.Communicate(
        text=text,
        voice=voice,
        rate=rate,
        pitch=pitch,
        boundary="WordBoundary",
        connect_timeout=15,
        receive_timeout=60,
        max_retries=1,
    )
    audio_chunks: list[bytes] = []
    boundaries: list[dict[str, Any]] = []
    async for chunk in comm.stream():
        ctype = chunk.get("type")
        if ctype == "audio":
            audio_chunks.append(chunk["data"])
        elif ctype == "WordBoundary":
            offset_s = float(chunk.get("offset", 0)) / 10_000_000.0
            dur_s = float(chunk.get("duration", 0)) / 10_000_000.0
            boundaries.append(
                {
                    "text": str(chunk.get("text", "")),
                    "start_s": offset_s,
                    "end_s": offset_s + max(dur_s, 0.01),
                    "duration_s": max(dur_s, 0.01),
                }
            )
    if not audio_chunks:
        raise RuntimeError(f"edge-tts returned zero audio bytes for {mp3_path.name}")
    mp3_path.write_bytes(b"".join(audio_chunks))
    return boundaries


def synthesize_line(
    line_id: str,
    text: str,
    voice: str,
    rate: str,
    pitch: str,
    mp3_path: Path,
) -> list[dict[str, Any]]:
    last_err: Exception | None = None
    for attempt in range(2):
        try:
            return asyncio.run(_synthesize_once(text, voice, rate, pitch, mp3_path))
        except Exception as exc:
            last_err = exc
            if attempt == 0:
                print(f"[warn] {line_id} edge-tts transient error ({exc}); retrying once...", file=sys.stderr)
                asyncio.run(asyncio.sleep(1.5))
    raise RuntimeError(f"edge-tts failed for {line_id} after retry: {last_err}") from last_err


def write_vtt(boundaries: list[dict[str, Any]], vtt_path: Path) -> None:
    lines = ["WEBVTT", ""]
    for idx, b in enumerate(boundaries, start=1):
        lines.append(str(idx))
        lines.append(f"{fmt_ts_vtt(b['start_s'])} --> {fmt_ts_vtt(b['end_s'])}")
        lines.append(b["text"])
        lines.append("")
    vtt_path.write_text("\n".join(lines), encoding="utf-8")


def decode_mp3_to_stereo_f32(mp3_path: Path) -> np.ndarray:
    cmd = [
        "ffmpeg",
        "-y",
        "-v",
        "error",
        "-i",
        str(mp3_path),
        "-ar",
        str(SR),
        "-ac",
        "2",
        "-f",
        "f32le",
        "-",
    ]
    proc = subprocess.run(cmd, check=True, capture_output=True)
    arr = np.frombuffer(proc.stdout, dtype=np.float32)
    if arr.size == 0 or arr.size % 2 != 0:
        raise RuntimeError(f"Unexpected decoded PCM size from {mp3_path}: {arr.size}")
    return arr.reshape(-1, 2).copy()


def write_wav_pcm16(path: Path, stereo: np.ndarray) -> None:
    # Subtle deterministic TPDF dither at 16-bit LSB.
    rng = np.random.default_rng(10400 + (zlib.crc32(path.name.encode("utf-8")) % 997))
    dither = (rng.random(stereo.shape, dtype=np.float32) - rng.random(stereo.shape, dtype=np.float32)) / 32768.0
    clipped = np.clip(stereo + dither, -1.0, 32767.0 / 32768.0)
    pcm = np.round(clipped * 32767.0).astype(np.int16)
    cmd = [
        "ffmpeg",
        "-y",
        "-v",
        "error",
        "-f",
        "s16le",
        "-ar",
        str(SR),
        "-ac",
        "2",
        "-i",
        "-",
        "-c:a",
        "pcm_s16le",
        str(path),
    ]
    subprocess.run(cmd, input=pcm.tobytes(), check=True, capture_output=True)


def trim_silence(
    stereo: np.ndarray,
    lead_pad_s: float = 0.028,
    trail_pad_s: float = 0.085,
) -> tuple[np.ndarray, float, float]:
    mono = np.mean(stereo, axis=1)
    win = int(0.020 * SR)
    hop = int(0.005 * SR)
    if len(mono) <= win:
        return stereo.copy(), 0.0, 0.0
    sq = mono * mono
    csum = np.concatenate([[0.0], np.cumsum(sq, dtype=np.float64)])
    starts = np.arange(0, len(mono) - win + 1, hop)
    rms = np.sqrt(np.maximum((csum[starts + win] - csum[starts]) / win, 0.0))
    peak_rms = float(np.max(rms)) if rms.size else 0.0
    thresh = max(db_to_lin(-50.0), peak_rms * 0.012)
    active = np.where(rms >= thresh)[0]
    if active.size == 0:
        return stereo.copy(), 0.0, 0.0
    first_s = int(starts[active[0]])
    last_s = int(starts[active[-1]] + win)
    i0 = max(0, first_s - int(round(lead_pad_s * SR)))
    i1 = min(len(stereo), last_s + int(round(trail_pad_s * SR)))
    out = stereo[i0:i1].copy()
    # Gentle edge micro-fades to guarantee zero clicks.
    fi = min(len(out), int(0.008 * SR))
    fo = min(len(out), int(0.020 * SR))
    if fi > 1:
        out[:fi] *= np.linspace(0.0, 1.0, fi, dtype=np.float32)[:, None]
    if fo > 1:
        out[-fo:] *= np.linspace(1.0, 0.0, fo, dtype=np.float32)[:, None]
    return out, i0 / SR, (len(stereo) - i1) / SR


def biquad_lowshelf_sos(freq_hz: float, gain_db: float, q: float = 0.7071) -> np.ndarray:
    a = 10.0 ** (gain_db / 40.0)
    w0 = 2.0 * math.pi * freq_hz / SR
    cw = math.cos(w0)
    sw = math.sin(w0)
    alpha = sw / (2.0 * q)
    sa2 = 2.0 * math.sqrt(a) * alpha
    b0 = a * ((a + 1.0) - (a - 1.0) * cw + sa2)
    b1 = 2.0 * a * ((a - 1.0) - (a + 1.0) * cw)
    b2 = a * ((a + 1.0) - (a - 1.0) * cw - sa2)
    a0 = (a + 1.0) + (a - 1.0) * cw + sa2
    a1 = -2.0 * ((a - 1.0) + (a + 1.0) * cw)
    a2 = (a + 1.0) + (a - 1.0) * cw - sa2
    return np.array([[b0 / a0, b1 / a0, b2 / a0, 1.0, a1 / a0, a2 / a0]], dtype=np.float64)


def biquad_peaking_sos(freq_hz: float, gain_db: float, q: float = 1.4) -> np.ndarray:
    a = 10.0 ** (gain_db / 40.0)
    w0 = 2.0 * math.pi * freq_hz / SR
    cw = math.cos(w0)
    sw = math.sin(w0)
    alpha = sw / (2.0 * q)
    b0 = 1.0 + alpha * a
    b1 = -2.0 * cw
    b2 = 1.0 - alpha * a
    a0 = 1.0 + alpha / a
    a1 = -2.0 * cw
    a2 = 1.0 - alpha / a
    return np.array([[b0 / a0, b1 / a0, b2 / a0, 1.0, a1 / a0, a2 / a0]], dtype=np.float64)


def soft_knee_compress(
    stereo: np.ndarray,
    thresh_db: float = -20.0,
    ratio: float = 2.6,
    knee_db: float = 6.0,
    attack_ms: float = 8.0,
    release_ms: float = 115.0,
) -> np.ndarray:
    mono_abs = np.max(np.abs(stereo), axis=1).astype(np.float64)
    atk = math.exp(-1.0 / (SR * attack_ms * 0.001))
    rel = math.exp(-1.0 / (SR * release_ms * 0.001))
    env = np.empty_like(mono_abs)
    state = 0.0
    for i, x in enumerate(mono_abs):
        if x > state:
            state = atk * state + (1.0 - atk) * x
        else:
            state = rel * state + (1.0 - rel) * x
        env[i] = state
    env_db = 20.0 * np.log10(np.maximum(env, 1e-9))
    half_k = knee_db * 0.5
    over = env_db - thresh_db
    gr_db = np.zeros_like(env_db)
    slope = 1.0 - (1.0 / ratio)
    in_knee = (over > -half_k) & (over < half_k)
    above = over >= half_k
    gr_db[in_knee] = -slope * ((over[in_knee] + half_k) ** 2) / (2.0 * knee_db)
    gr_db[above] = -slope * over[above]
    gain = np.power(10.0, gr_db / 20.0).astype(np.float32)
    return stereo * gain[:, None]


def build_stone_room_ir(
    decay_s: float = 0.75,
    predelay_ms: float = 18.0,
    lowpass_hz: float = 4500.0,
    seed: int = 77701,
) -> np.ndarray:
    rng = np.random.default_rng(seed)
    pre_n = int(round(predelay_ms * 0.001 * SR))
    tail_n = int(round(decay_s * SR))
    total_n = pre_n + tail_n
    ir = np.zeros((total_n, 2), dtype=np.float32)

    # Sparse early dark-stone reflections.
    reflections = [
        (0.021, 0.34, -0.35),
        (0.029, 0.27, 0.42),
        (0.041, 0.20, -0.18),
        (0.056, 0.14, 0.30),
        (0.074, 0.09, -0.45),
    ]
    for delay_s, amp, pan in reflections:
        idx = int(round(delay_s * SR))
        if 0 <= idx < total_n:
            gl = math.cos((pan + 1.0) * 0.25 * math.pi)
            gr = math.sin((pan + 1.0) * 0.25 * math.pi)
            ir[idx, 0] += amp * gl
            ir[idx, 1] += amp * gr

    t = np.arange(tail_n, dtype=np.float64) / SR
    # Smooth exponential decay (T60 = decay_s) with soft onset to prevent comb metallic splash.
    env = np.exp(-math.log(1000.0) * t / decay_s) * np.minimum(t / 0.012, 1.0)
    noise = rng.standard_normal((tail_n, 2))
    ir[pre_n:, :] += (noise * env[:, None]).astype(np.float32) * 0.12

    # High-cut at 4.5 kHz and gentle HP at 180 Hz so stone tail stays dark and velvet-clean.
    sos_lp = butter(2, lowpass_hz, btype="lowpass", fs=SR, output="sos")
    sos_hp = butter(2, 180.0, btype="highpass", fs=SR, output="sos")
    for ch in range(2):
        sig = sosfilt(sos_lp, ir[:, ch].astype(np.float64))
        sig = sosfilt(sos_hp, sig)
        ir[:, ch] = sig.astype(np.float32)

    # Normalize IR energy to match dry signal scale before applying wet mix.
    energy = float(np.sqrt(np.mean(np.sum(ir * ir, axis=0))))
    if energy > 1e-8:
        ir /= energy
    return ir


def master_narrator(
    stereo: np.ndarray,
    ir: np.ndarray,
    max_dur_s: float,
    wet_mix: float = 0.14,
) -> tuple[np.ndarray, float]:
    # 1) Highpass 85 Hz -> 2) Low-shelf +1.8 dB @ 160 Hz -> 3) De-harsh -1.5 dB @ 3.6 kHz
    sos_hp = butter(2, 85.0, btype="highpass", fs=SR, output="sos")
    sos_ls = biquad_lowshelf_sos(160.0, 1.8, q=0.7071)
    sos_pk = biquad_peaking_sos(3600.0, -1.5, q=1.4)
    proc = np.empty_like(stereo, dtype=np.float32)
    for ch in range(2):
        s = stereo[:, ch].astype(np.float64)
        s = sosfilt(sos_hp, s)
        s = sosfilt(sos_ls, s)
        s = sosfilt(sos_pk, s)
        proc[:, ch] = s.astype(np.float32)

    # 4) Gentle smooth soft-knee compression
    dry = soft_knee_compress(proc, thresh_db=-20.0, ratio=2.6, knee_db=6.0, attack_ms=8.0, release_ms=115.0)
    dry_len = len(dry)

    # 5) Convolve with deterministic dark stone room IR (14% wet)
    wet_l = fftconvolve(dry[:, 0], ir[:, 0], mode="full")
    wet_r = fftconvolve(dry[:, 1], ir[:, 1], mode="full")
    wet = np.stack([wet_l, wet_r], axis=1).astype(np.float32)

    # Allow tail to ring naturally inside max_dur_s without truncating dry speech.
    target_n = min(len(wet), max(dry_len, int(math.floor(max_dur_s * SR))))
    out = np.zeros((target_n, 2), dtype=np.float32)
    out[:dry_len] += dry * (1.0 - wet_mix)
    out += wet[:target_n] * wet_mix

    # Smooth fade on the very end of the reverb tail so there is no abrupt cut.
    fade_n = min(int(0.18 * SR), max(1, target_n - dry_len + int(0.05 * SR)))
    if fade_n > 1:
        ramp = np.cos(np.linspace(0.0, math.pi * 0.5, fade_n, dtype=np.float32))
        out[-fade_n:] *= ramp[:, None]
    return out, 0.0


def _make_radio_click(dur_s: float, seed: int, amp: float = 0.085) -> np.ndarray:
    rng = np.random.default_rng(seed)
    n = int(round(dur_s * SR))
    t = np.arange(n, dtype=np.float64) / SR
    burst = rng.standard_normal(n) * np.exp(-t / 0.0065)
    thump = np.sin(2.0 * math.pi * 1120.0 * t) * np.exp(-t / 0.009) * 0.45
    raw = burst * 0.75 + thump
    sos = butter(2, [450.0, 2900.0], btype="bandpass", fs=SR, output="sos")
    sig = sosfilt(sos, raw)
    peak = float(np.max(np.abs(sig)))
    if peak > 1e-8:
        sig = sig / peak * amp
    fade = min(n, int(0.003 * SR))
    if fade > 1:
        sig[:fade] *= np.linspace(0.0, 1.0, fade)
        sig[-fade:] *= np.linspace(1.0, 0.0, fade)
    mono = sig.astype(np.float32)
    return np.stack([mono, mono], axis=1)


def master_intercom_pa(
    stereo: np.ndarray,
    max_dur_s: float,
    wet_echo: float = 0.10,
) -> tuple[np.ndarray, float]:
    # 1) Voiceband PA bandpass 350-3400 Hz
    sos_bp = butter(2, [350.0, 3400.0], btype="bandpass", fs=SR, output="sos")
    bp = np.empty_like(stereo, dtype=np.float32)
    for ch in range(2):
        bp[:, ch] = sosfilt(sos_bp, stereo[:, ch].astype(np.float64)).astype(np.float32)

    # 2) Subtle soft saturation
    rms = float(np.sqrt(np.mean(bp * bp)))
    norm = bp / max(rms, 1e-5) * 0.24
    drive = 1.65
    sat = (np.tanh(norm * drive) / np.tanh(drive)).astype(np.float32)
    # Lightly tame peaks before echo.
    dry = soft_knee_compress(sat, thresh_db=-18.0, ratio=3.0, knee_db=5.0, attack_ms=4.0, release_ms=85.0)

    # 3) Opening radio click + small gap before voice, closing click tail
    open_click = _make_radio_click(0.032, seed=4401, amp=0.14)
    close_click = _make_radio_click(0.036, seed=4402, amp=0.11)
    pre_gap_n = int(round(0.055 * SR))
    post_gap_n = int(round(0.045 * SR))
    echo_d1_l = int(round(0.115 * SR))
    echo_d1_r = int(round(0.128 * SR))
    echo_d2 = int(round(0.240 * SR))

    max_n = int(math.floor(max_dur_s * SR))
    body_end = pre_gap_n + len(dry)
    tail_pad = min(int(round(0.38 * SR)), max(0, max_n - body_end))
    total_n = min(max_n, body_end + tail_pad)
    if body_end > max_n:
        total_n = body_end  # Never chop speech; duration gate will report/re-rate.

    out = np.zeros((total_n, 2), dtype=np.float32)
    # Place dry voice after opening click gap.
    out[pre_gap_n : pre_gap_n + len(dry)] += dry * (1.0 - wet_echo)

    # 4) 10% wet corridor echo (low-passed @ 2600 Hz)
    sos_echo_lp = butter(2, 2600.0, btype="lowpass", fs=SR, output="sos")
    echo_src = np.empty_like(dry)
    for ch in range(2):
        echo_src[:, ch] = sosfilt(sos_echo_lp, dry[:, ch].astype(np.float64)).astype(np.float32)

    for delay_l, delay_r, gain in ((echo_d1_l, echo_d1_r, 0.72), (echo_d2, echo_d2 + 240, 0.36)):
        sl = pre_gap_n + delay_l
        sr = pre_gap_n + delay_r
        if sl < total_n:
            n_l = min(len(echo_src), total_n - sl)
            out[sl : sl + n_l, 0] += echo_src[:n_l, 0] * wet_echo * gain
        if sr < total_n:
            n_r = min(len(echo_src), total_n - sr)
            out[sr : sr + n_r, 1] += echo_src[:n_r, 1] * wet_echo * gain

    # 5) Subtle carrier hiss floor (-50 dBFS relative to dry peak)
    dry_peak = float(np.max(np.abs(dry)))
    rng = np.random.default_rng(4403)
    hiss = rng.standard_normal(total_n)
    sos_hiss = butter(2, [650.0, 2600.0], btype="bandpass", fs=SR, output="sos")
    hiss_f = sosfilt(sos_hiss, hiss).astype(np.float32)
    hiss_f = hiss_f / max(float(np.max(np.abs(hiss_f))), 1e-6) * dry_peak * db_to_lin(-38.0)
    hiss_env = np.ones(total_n, dtype=np.float32)
    h_fade = min(int(0.03 * SR), total_n // 4)
    if h_fade > 1:
        hiss_env[:h_fade] = np.linspace(0.0, 1.0, h_fade, dtype=np.float32)
        hiss_env[-h_fade:] = np.linspace(1.0, 0.0, h_fade, dtype=np.float32)
    out += (hiss_f * hiss_env)[:, None]

    # Place opening & closing radio relay clicks scaled gently relative to voice peak.
    oc = open_click * (dry_peak / 0.55)
    cc = close_click * (dry_peak / 0.55)
    out[: min(len(oc), total_n)] += oc[: min(len(oc), total_n)]
    c_pos = body_end + post_gap_n
    if c_pos < total_n:
        nc = min(len(cc), total_n - c_pos)
        out[c_pos : c_pos + nc] += cc[:nc]

    # Gentle end fade
    fade_n = min(int(0.06 * SR), total_n // 6)
    if fade_n > 1:
        out[-fade_n:] *= np.linspace(1.0, 0.0, fade_n, dtype=np.float32)[:, None]

    return out, pre_gap_n / SR


def measure_ebur128(wav_path: Path) -> tuple[float, float]:
    cmd = [
        "ffmpeg",
        "-nostats",
        "-i",
        str(wav_path),
        "-af",
        "ebur128=peak=true",
        "-f",
        "null",
        "-",
    ]
    proc = subprocess.run(cmd, capture_output=True, text=True)
    text = proc.stderr
    lufs = None
    tp = None
    m_i = re.findall(r"I:\s+(-?\d+\.\d+)\s+LUFS", text)
    if m_i:
        val = float(m_i[-1])
        if val > -65.0:
            lufs = val
    m_tp = re.findall(r"Peak:\s+(-?\d+\.\d+)\s+dBFS", text)
    if m_tp:
        tp = float(m_tp[-1])
    if lufs is None:
        m_m = re.findall(r"M:\s+(-?\d+\.\d+)", text)
        vals = [float(v) for v in m_m if float(v) > -65.0]
        if vals:
            lufs = float(np.percentile(vals, 85))
    if lufs is None:
        raise RuntimeError(f"Could not measure LUFS for {wav_path}:\n{text[-500:]}")
    if tp is None:
        raise RuntimeError(f"Could not measure true peak for {wav_path}:\n{text[-500:]}")
    return lufs, tp


def soft_limit_peak(stereo: np.ndarray, limit_lin: float = PEAK_LIMIT_LIN) -> np.ndarray:
    """Gentle 4x-oversampled-aware peak soft limiter using smooth tanh knee above 75% of limit."""
    out = stereo.copy().astype(np.float64)
    knee = limit_lin * 0.72
    mag = np.abs(out)
    over = mag > knee
    if np.any(over):
        span = limit_lin - knee
        excess = (mag[over] - knee) / max(span, 1e-6)
        compressed = knee + span * np.tanh(excess)
        out[over] = np.sign(out[over]) * compressed
    return np.clip(out, -limit_lin, limit_lin).astype(np.float32)


def normalize_lufs_and_peak(stereo: np.ndarray, tmp_dir: Path, line_id: str) -> tuple[np.ndarray, float, float, float]:
    tmp_wav = tmp_dir / f"{line_id}_norm_tmp.wav"
    cur = stereo.copy().astype(np.float32)
    # Initial rough gain so limiter operates sensibly.
    cur_rms = float(np.sqrt(np.mean(cur * cur)))
    if cur_rms > 1e-7:
        cur *= db_to_lin(-20.0) / cur_rms
    cur = soft_limit_peak(cur, PEAK_LIMIT_LIN)

    lufs = -99.0
    tp = 0.0
    for _ in range(5):
        write_wav_pcm16(tmp_wav, cur)
        lufs, tp = measure_ebur128(tmp_wav)
        err = TARGET_LUFS - lufs
        if abs(err) <= 0.12 and tp <= MAX_PEAK_DBFS:
            break
        gain = db_to_lin(err)
        cur = soft_limit_peak(cur * gain, PEAK_LIMIT_LIN)

    # Final true-peak safety trim if 4x oversampled inter-sample peak still sneaks above MAX_PEAK_DBFS.
    write_wav_pcm16(tmp_wav, cur)
    lufs, tp = measure_ebur128(tmp_wav)
    if tp > MAX_PEAK_DBFS:
        cur *= db_to_lin(MAX_PEAK_DBFS - 0.08 - tp)
        write_wav_pcm16(tmp_wav, cur)
        lufs, tp = measure_ebur128(tmp_wav)

    sample_peak_db = lin_to_db(float(np.max(np.abs(cur))))
    # Clean up temp file.
    if tmp_wav.exists():
        tmp_wav.unlink()
    return cur, lufs, sample_peak_db, tp


def tighten_internal_pauses(
    stereo: np.ndarray,
    max_gap_s: float = 0.42,
    target_gap_s: float = 0.34,
    thresh_db: float = -46.0,
) -> tuple[np.ndarray, list[tuple[float, float]]]:
    """Shorten overly long silent gaps strictly between words; returns audio and removed (start_s, dur_s) spans."""
    mono = np.mean(stereo, axis=1)
    win = int(0.015 * SR)
    hop = int(0.005 * SR)
    if len(mono) <= win * 2:
        return stereo, []
    sq = mono * mono
    csum = np.concatenate([[0.0], np.cumsum(sq, dtype=np.float64)])
    starts = np.arange(0, len(mono) - win + 1, hop)
    rms = np.sqrt(np.maximum((csum[starts + win] - csum[starts]) / win, 0.0))
    peak_rms = float(np.max(rms)) if rms.size else 0.0
    thresh = max(db_to_lin(thresh_db), peak_rms * 0.012)
    silent = rms < thresh

    # Find silent runs strictly bounded by active speech on both sides.
    runs: list[tuple[int, int]] = []
    i = 0
    n_f = len(silent)
    while i < n_f:
        if not silent[i]:
            i += 1
            continue
        j = i
        while j < n_f and silent[j]:
            j += 1
        if i > 0 and j < n_f:
            s_idx = int(starts[i])
            e_idx = int(starts[j - 1] + win)
            dur_s = (e_idx - s_idx) / SR
            if dur_s > max_gap_s:
                runs.append((s_idx, e_idx))
        i = j

    if not runs:
        return stereo, []

    keep_each = int(round(target_gap_s * 0.5 * SR))
    xfade = min(int(0.016 * SR), max(2, keep_each // 3))
    chunks: list[np.ndarray] = []
    removed: list[tuple[float, float]] = []
    cursor = 0
    for s_idx, e_idx in runs:
        left_end = s_idx + keep_each
        right_start = e_idx - keep_each
        if right_start <= left_end + xfade:
            continue
        seg_left = stereo[cursor : left_end + xfade].copy()
        seg_right = stereo[right_start : right_start + xfade].copy()
        if chunks:
            chunks.append(seg_left)
        else:
            chunks.append(seg_left)
        # Crossfade the tail of seg_left into the start of seg_right.
        t = np.linspace(0.0, math.pi * 0.5, xfade, dtype=np.float32)[:, None]
        chunks[-1][-xfade:] = chunks[-1][-xfade:] * np.cos(t) + seg_right * np.sin(t)
        cursor = right_start + xfade
        rem_start_s = left_end / SR
        rem_dur_s = (right_start - left_end) / SR
        removed.append((rem_start_s, rem_dur_s))

    if not removed:
        return stereo, []
    chunks.append(stereo[cursor:].copy())
    return np.concatenate(chunks, axis=0), removed


def remap_boundaries(
    boundaries: list[dict[str, Any]],
    removed_spans: list[tuple[float, float]],
) -> list[dict[str, Any]]:
    if not removed_spans:
        return boundaries

    def shift_time(t: float) -> float:
        delta = 0.0
        for rs, rd in removed_spans:
            if t >= rs + rd:
                delta += rd
            elif t > rs:
                delta += t - rs
        return max(0.0, t - delta)

    out: list[dict[str, Any]] = []
    for b in boundaries:
        ns = shift_time(b["start_s"])
        ne = max(ns + 0.01, shift_time(b["end_s"]))
        out.append({"text": b["text"], "start_s": ns, "end_s": ne, "duration_s": ne - ns})
    return out


def build_phrase_cues(
    line_start_s: float,
    speech_dur_s: float,
    total_dur_s: float,
    next_line_start_s: float,
    shift_s: float,
    boundaries: list[dict[str, Any]],
    display_phrases: list[str],
) -> list[dict[str, Any]]:
    # Shift raw WordBoundary timings into final processed take coordinates.
    shifted: list[dict[str, Any]] = []
    for b in boundaries:
        toks = tokenize_for_match(b["text"])
        s = max(0.0, b["start_s"] + shift_s)
        e = max(s + 0.02, b["end_s"] + shift_s)
        if not toks:
            continue
        dt = (e - s) / len(toks)
        for k, tok in enumerate(toks):
            shifted.append(
                {
                    "tok": tok,
                    "start_s": s + k * dt,
                    "end_s": s + (k + 1) * dt,
                }
            )

    phrase_toks = [tokenize_for_match(p) for p in display_phrases]
    total_phrase_toks = sum(len(t) for t in phrase_toks)
    cues: list[dict[str, Any]] = []

    if shifted and total_phrase_toks == len(shifted):
        idx = 0
        for p_text, toks in zip(display_phrases, phrase_toks):
            slice_b = shifted[idx : idx + len(toks)]
            idx += len(toks)
            c_start = line_start_s + slice_b[0]["start_s"]
            c_end = line_start_s + slice_b[-1]["end_s"]
            cues.append({"text": p_text, "start_s": c_start, "end_s": c_end})
    else:
        # Proportional fallback inside active speech span.
        weights = [max(1, len(p)) for p in display_phrases]
        w_sum = sum(weights)
        cursor = line_start_s + max(0.0, shift_s if shift_s > 0 else 0.0)
        usable = max(0.5, speech_dur_s)
        for p_text, w in zip(display_phrases, weights):
            span = usable * (w / w_sum)
            cues.append({"text": p_text, "start_s": cursor, "end_s": cursor + span})
            cursor += span

    # Smooth inter-phrase handoff and enforce reading floor >= max(0.7s, 0.3s * words).
    hard_cap = min(TIMELINE_S - 0.15, next_line_start_s - 0.18)
    # Apply final-cue linger before slack borrowing so earlier cues see full available tail.
    if cues:
        cues[-1]["end_s"] = min(
            hard_cap,
            max(cues[-1]["end_s"] + 0.25, line_start_s + min(total_dur_s, speech_dur_s + 0.45)),
        )
    for i, c in enumerate(cues):
        words = max(1, len(c["text"].split()))
        min_floor = max(0.70, 0.30 * words)
        if i == 0:
            c["start_s"] = max(line_start_s, c["start_s"] - 0.02)
        else:
            c["start_s"] = max(cues[i - 1]["end_s"] + 0.02, c["start_s"])
        if i + 1 < len(cues):
            next_s = cues[i + 1]["start_s"]
            if c["end_s"] < next_s - 0.04:
                c["end_s"] = next_s - 0.04
            elif c["end_s"] > next_s - 0.02:
                c["end_s"] = next_s - 0.02

        if c["end_s"] - c["start_s"] < min_floor:
            desired_end = c["start_s"] + min_floor
            max_end = (cues[i + 1]["start_s"] - 0.02) if (i + 1 < len(cues)) else hard_cap
            if desired_end <= max_end:
                c["end_s"] = desired_end
            elif i + 1 < len(cues):
                # Borrow slack from the following cue while keeping it above its own floor.
                nxt = cues[i + 1]
                nxt_words = max(1, len(nxt["text"].split()))
                nxt_floor = max(0.70, 0.30 * nxt_words)
                need = desired_end - max_end
                nxt_spare = (nxt["end_s"] - nxt["start_s"]) - nxt_floor
                borrow = min(need, max(0.0, nxt_spare))
                if borrow > 0.0:
                    nxt["start_s"] += borrow
                    c["end_s"] = max_end + borrow
            else:
                c["end_s"] = max_end
                min_start = cues[i - 1]["end_s"] + 0.02 if i > 0 else line_start_s
                c["start_s"] = max(min_start, c["end_s"] - min_floor)

        c["start_s"] = round(c["start_s"], 3)
        c["end_s"] = round(min(c["end_s"], hard_cap), 3)
        if c["end_s"] <= c["start_s"]:
            raise RuntimeError(f"Invalid subtitle cue window for {c!r}")
    return cues


def fmt_ts_vtt(sec: float) -> str:
    ms = int(round(max(0.0, sec) * 1000.0))
    h, rem = divmod(ms, 3_600_000)
    m, rem = divmod(rem, 60_000)
    s, rem = divmod(rem, 1000)
    return f"{h:02d}:{m:02d}:{s:02d}.{rem:03d}"


def fmt_ts_srt(sec: float) -> str:
    ms = int(round(max(0.0, sec) * 1000.0))
    h, rem = divmod(ms, 3_600_000)
    m, rem = divmod(rem, 60_000)
    s, rem = divmod(rem, 1000)
    return f"{h:02d}:{m:02d}:{s:02d},{rem:03d}"


def fmt_ts_ass(sec: float) -> str:
    cs = int(round(max(0.0, sec) * 100.0))
    h, rem = divmod(cs, 360_000)
    m, rem = divmod(rem, 6_000)
    s, rem = divmod(rem, 100)
    return f"{h:d}:{m:02d}:{s:02d}.{rem:02d}"


def write_srt(all_cues: list[dict[str, Any]], srt_path: Path) -> None:
    srt_path.parent.mkdir(parents=True, exist_ok=True)
    blocks: list[str] = []
    for idx, cue in enumerate(all_cues, start=1):
        txt = clean_ascii_text(cue["text"])
        if len(txt) > 42:
            raise ValueError(f"Subtitle exceeds 42 chars ({len(txt)}): {txt!r}")
        blocks.append(f"{idx}\n{fmt_ts_srt(cue['start_s'])} --> {fmt_ts_srt(cue['end_s'])}\n{txt}\n")
    srt_path.write_text("\n".join(blocks), encoding="utf-8")


def write_ass(all_cues: list[dict[str, Any]], ass_path: Path) -> None:
    header = """[Script Info]
Title: The Lost Husk - Official 4K60 Trailer Subtitles
ScriptType: v4.00+
PlayResX: 3840
PlayResY: 2160
WrapStyle: 0
ScaledBorderAndShadow: yes
YCbCr Matrix: TV.709

[V4+ Styles]
Format: Name, Fontname, Fontsize, PrimaryColour, SecondaryColour, OutlineColour, BackColour, Bold, Italic, Underline, StrikeOut, ScaleX, ScaleY, Spacing, Angle, BorderStyle, Outline, Shadow, Alignment, MarginL, MarginR, MarginV, Encoding
Style: Narrator,Noto Serif SemiCondensed,76,&H00DEE4D8,&H00DEE4D8,&H00050304,&H00050304,-1,0,0,0,100,100,2,0,1,5,2,2,260,260,120,1
Style: IntercomPA,JetBrainsMono Nerd Font Mono,64,&H00E8E4BC,&H00E8E4BC,&H00050304,&H00050304,-1,0,0,0,100,100,3,0,1,5,2,2,260,260,120,1

[Events]
Format: Layer, Start, End, Style, Name, MarginL, MarginR, MarginV, Effect, Text
"""
    events: list[str] = []
    for cue in all_cues:
        txt = clean_ascii_text(cue["text"])
        is_pa = cue["style"] == "intercom_pa"
        style_name = "IntercomPA" if is_pa else "Narrator"
        fade = "{\\fad(90,140)}" if is_pa else "{\\fad(120,160)}"
        events.append(
            f"Dialogue: 0,{fmt_ts_ass(cue['start_s'])},{fmt_ts_ass(cue['end_s'])},{style_name},,0,0,0,,{fade}{txt}"
        )
    ass_path.write_text(header + "\n".join(events) + "\n", encoding="utf-8")


def main() -> None:
    if not SCRIPT_PATH.exists():
        raise FileNotFoundError(f"Missing narration script: {SCRIPT_PATH}")

    spec = json.loads(SCRIPT_PATH.read_text(encoding="utf-8"))
    lines = spec["lines"]
    if len(lines) != 11:
        raise ValueError(f"Expected 11 lines, got {len(lines)}")

    VOICE_DIR.mkdir(parents=True, exist_ok=True)
    RAW_DIR.mkdir(parents=True, exist_ok=True)
    SRT_PATH.parent.mkdir(parents=True, exist_ok=True)

    stone_ir = build_stone_room_ir(decay_s=0.75, predelay_ms=18.0, lowpass_hz=4500.0, seed=77701)

    manifest_lines: list[dict[str, Any]] = []
    all_cues: list[dict[str, Any]] = []

    with tempfile.TemporaryDirectory(prefix="tlh_norm_") as tmp_s:
        tmp_dir = Path(tmp_s)
        for idx, entry in enumerate(lines):
            line_id = entry["id"]
            start_s = float(entry["at"])
            max_dur_s = float(entry["max_dur"])
            voice = entry["voice"]
            base_rate = entry["rate"]
            pitch = entry["pitch"]
            style = entry["style"]
            spoken = clean_ascii_text(entry["spoken"])
            display_phrases = [clean_ascii_text(p) for p in entry["display_phrases"]]
            next_start_s = float(lines[idx + 1]["at"]) if idx + 1 < len(lines) else TIMELINE_S

            rate_val = parse_rate_pct(base_rate)
            chosen_rate = base_rate
            boundaries: list[dict[str, Any]] = []
            trimmed: np.ndarray | None = None
            lead_trim_s = 0.0
            processed: np.ndarray | None = None
            shift_s = 0.0

            mp3_path = RAW_DIR / f"{line_id}.mp3"
            vtt_path = RAW_DIR / f"{line_id}.vtt"
            bnd_path = RAW_DIR / f"{line_id}.boundaries.json"

            boundaries_adj: list[dict[str, Any]] = []
            for attempt in range(5):
                chosen_rate = fmt_rate_pct(rate_val)
                boundaries = synthesize_line(line_id, spoken, voice, chosen_rate, pitch, mp3_path)
                raw_audio = decode_mp3_to_stereo_f32(mp3_path)
                trimmed, lead_trim_s, _trail_trim_s = trim_silence(
                    raw_audio,
                    lead_pad_s=0.028,
                    trail_pad_s=0.075,
                )
                boundaries_adj = remap_boundaries(
                    [
                        {
                            "text": b["text"],
                            "start_s": max(0.0, b["start_s"] - lead_trim_s),
                            "end_s": max(0.01, b["end_s"] - lead_trim_s),
                            "duration_s": b["duration_s"],
                        }
                        for b in boundaries
                    ],
                    [],
                )
                dry_dur_s = len(trimmed) / SR
                if dry_dur_s > max_dur_s - 0.16 and style == "narrator":
                    # Tighten only excessive synthetic inter-sentence dead air (preserve solemn voice rate!).
                    tightened, removed_spans = tighten_internal_pauses(
                        trimmed,
                        max_gap_s=0.40,
                        target_gap_s=0.32,
                    )
                    if removed_spans:
                        old_dur = dry_dur_s
                        trimmed = tightened
                        dry_dur_s = len(trimmed) / SR
                        boundaries_adj = remap_boundaries(boundaries_adj, removed_spans)
                        print(
                            f"[pause-tighten] {line_id} {old_dur:.3f}s -> {dry_dur_s:.3f}s "
                            f"(removed {sum(r[1] for r in removed_spans):.3f}s dead air across {len(removed_spans)} gaps)",
                            file=sys.stderr,
                        )
                if dry_dur_s > max_dur_s - 0.04 and attempt < 4:
                    overshoot = dry_dur_s / max(0.5, max_dur_s - 0.12)
                    bump = max(3, int(math.ceil((overshoot - 1.0) * 100.0)) + 1)
                    print(
                        f"[rate-adjust] {line_id} dry={dry_dur_s:.3f}s > max={max_dur_s:.2f}s; "
                        f"bumping rate {chosen_rate} -> {fmt_rate_pct(rate_val + bump)}",
                        file=sys.stderr,
                    )
                    rate_val += bump
                    continue

                if style == "intercom_pa":
                    processed, extra_offset_s = master_intercom_pa(trimmed, max_dur_s=max_dur_s, wet_echo=0.10)
                elif style == "narrator":
                    processed, extra_offset_s = master_narrator(trimmed, stone_ir, max_dur_s=max_dur_s, wet_mix=0.14)
                else:
                    raise ValueError(f"Unknown style {style!r} on {line_id}")

                shift_s = extra_offset_s
                if len(processed) / SR <= max_dur_s + 1e-4:
                    break
                if attempt < 4:
                    rate_val += 3
                else:
                    raise RuntimeError(
                        f"{line_id} exceeded max_dur={max_dur_s:.2f}s (got {len(processed)/SR:.3f}s)"
                    )

            assert processed is not None and trimmed is not None
            write_vtt(boundaries, vtt_path)
            bnd_path.write_text(json.dumps(boundaries, indent=2), encoding="utf-8")

            norm_audio, lufs, sample_peak_db, true_peak_db = normalize_lufs_and_peak(processed, tmp_dir, line_id)
            out_wav = VOICE_DIR / f"{line_id}.wav"
            write_wav_pcm16(out_wav, norm_audio)

            # Re-measure final PCM16 file for ground-truth manifest stats.
            final_lufs, final_tp = measure_ebur128(out_wav)
            dur_s = len(norm_audio) / SR
            end_s = start_s + dur_s
            speech_dur_s = len(trimmed) / SR

            if dur_s > max_dur_s + 1e-4:
                raise RuntimeError(f"{line_id} duration {dur_s:.3f}s > max_dur {max_dur_s:.3f}s")
            if final_tp > MAX_PEAK_DBFS + 0.01:
                raise RuntimeError(f"{line_id} true peak {final_tp:.2f} dBFS > {MAX_PEAK_DBFS:.2f} dBFS")

            cues = build_phrase_cues(
                line_start_s=start_s,
                speech_dur_s=speech_dur_s,
                total_dur_s=dur_s,
                next_line_start_s=next_start_s,
                shift_s=shift_s,
                boundaries=boundaries_adj,
                display_phrases=display_phrases,
            )
            for c in cues:
                c["line_id"] = line_id
                c["style"] = style
                all_cues.append(c)

            item = {
                "id": line_id,
                "wav_path": str(out_wav),
                "start_s": round(start_s, 3),
                "end_s": round(end_s, 3),
                "duration_s": round(dur_s, 3),
                "max_dur_s": round(max_dur_s, 3),
                "speech_dur_s": round(speech_dur_s, 3),
                "peak_db": round(sample_peak_db, 2),
                "true_peak_db": round(final_tp, 2),
                "lufs": round(final_lufs, 2),
                "style": style,
                "voice": voice,
                "rate_requested": base_rate,
                "rate_used": chosen_rate,
                "pitch": pitch,
                "spoken": spoken,
                "display_phrases": display_phrases,
                "word_boundary_count": len(boundaries),
                "cues": [
                    {"text": c["text"], "start_s": c["start_s"], "end_s": c["end_s"]}
                    for c in cues
                ],
            }
            manifest_lines.append(item)
            print(
                f"{line_id:8s} | {start_s:5.2f}->{end_s:5.2f}s | dur={dur_s:5.3f}/{max_dur_s:4.2f}s "
                f"| speech={speech_dur_s:4.2f}s | LUFS={final_lufs:6.2f} | peak={sample_peak_db:5.2f} "
                f"| tp={final_tp:5.2f} | rate={chosen_rate:>4s} | wb={len(boundaries):2d}"
            )

    # Zero-overlap verification for audio takes and subtitle cues.
    for i in range(len(manifest_lines) - 1):
        a = manifest_lines[i]
        b = manifest_lines[i + 1]
        gap = b["start_s"] - a["end_s"]
        if gap < 0.0:
            raise RuntimeError(f"Audio overlap between {a['id']} ({a['end_s']}) and {b['id']} ({b['start_s']})")
    for i in range(len(all_cues) - 1):
        if all_cues[i]["end_s"] > all_cues[i + 1]["start_s"] + 1e-4:
            raise RuntimeError(f"Subtitle overlap: {all_cues[i]!r} vs {all_cues[i+1]!r}")

    write_srt(all_cues, SRT_PATH)
    write_ass(all_cues, ASS_PATH)

    manifest = {
        "title": spec["title"],
        "timeline_duration_s": TIMELINE_S,
        "sample_rate": SR,
        "channels": 2,
        "target_lufs": TARGET_LUFS,
        "max_peak_dbfs": MAX_PEAK_DBFS,
        "srt_path": str(SRT_PATH),
        "ass_path": str(ASS_PATH),
        "lines": manifest_lines,
    }
    MANIFEST_PATH.write_text(json.dumps(manifest, indent=2) + "\n", encoding="utf-8")
    print(f"OK: {len(manifest_lines)} WAVs, {len(all_cues)} cues -> {MANIFEST_PATH}, {ASS_PATH}, {SRT_PATH}")


if __name__ == "__main__":
    main()
