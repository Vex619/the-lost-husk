#!/usr/bin/env python3
"""Ruthless AAA/Indie Trailer Finishing QA Audit for The Lost Husk Trailer v2.

Extracts:
  - 1-fps dense overview grids of 4K60 MP4 (3 high-res grids: 0..31s, 32..63s, 64..95s)
  - Exact cut-1 / cut / cut+1 boundary triplets for ALL 27 cuts (+ start/end) in 4K60 MP4
  - 1-fps overview grids + all 6 cut boundary triplets for 9:16 Short MP4
  - Title-safe (5% inset) margin overlay sheets for all 4 title cards (both lines / states)

Runs quantitative audits:
  - Per-MP4 ffmpeg ebur128 (LUFS, LRA, True Peak <= -1.2 dBTP) on actual AAC-encoded MP4s
  - A/V sync & drift verification at 0:15, 0:45, 1:10, and 1:24 (Title Slam) via both
    container PTS/DTS inspection and PCM cross-correlation vs master_audio_48k.wav
  - Spectral/transient pop & click scan at EVERY splice/cut timestamp (4K60 & 9:16 Short)
  - Static dead-air scan (> 0.4s low-motion spans) across every gameplay shot
  - Zero-Light X-Dim luminance/contrast readability audit
  - Exact card text hold durations and pixel bounding-box 5%+ title-safe margin check
"""

from __future__ import annotations

import json
import math
import os
import re
import subprocess
import sys
from pathlib import Path

import librosa
import numpy as np
from PIL import Image, ImageDraw
from scipy.io import wavfile

PROJECT_DIR = Path("/home/dharmishthantal/the-lost-husk")
BLUEPRINT_PATH = PROJECT_DIR / "tools/trailer_v2/director_blueprint.json"
OUT_DIR = PROJECT_DIR / "build/trailer_v2"
MEDIA_DIR = Path("/var/tmp/tlh_trailer_v2")
QA_DIR = MEDIA_DIR / "final_qa"
MASTER_WAV = MEDIA_DIR / "master_audio_48k.wav"

MP4_4K = OUT_DIR / "the_lost_husk_trailer_4k60.mp4"
MP4_1080 = OUT_DIR / "the_lost_husk_trailer_1080p60.mp4"
MP4_SHORT = OUT_DIR / "the_lost_husk_short_9x16_60fps.mp4"

SHORT_CUTS = [240, 450, 570, 900, 1080, 1500]  # 7 segments = 1800f
SHORT_RANGES = [
    ("s1_passive_xdim", 0, 240, 5.0, 9.0),
    ("s2_zero_light", 240, 450, 42.0, 45.5),
    ("s3_it_wakes_card", 450, 570, 45.5, 47.5),
    ("s4_portal_burst", 570, 900, 54.5, 60.0),
    ("s5_choir_parry", 900, 1080, 68.0, 71.0),
    ("s6_wing_sever", 1080, 1500, 75.0, 82.0),
    ("s7_title_slam", 1500, 1800, 84.0, 89.0),
]


def run_cmd(cmd: list[str], capture: bool = True) -> subprocess.CompletedProcess[str]:
    return subprocess.run(cmd, capture_output=capture, text=True, check=True)


def extract_frames_batch(
    video: Path, frame_indices: list[int], out_dir: Path, scale_w: int, scale_h: int
) -> dict[int, Path]:
    """Single-pass ffmpeg frame extraction for small sets (<= 20 frames) using -fps_mode passthrough."""
    unique_frames = sorted(set(f for f in frame_indices if f >= 0))
    out_dir.mkdir(parents=True, exist_ok=True)
    for p in out_dir.glob("*.png"):
        p.unlink()

    expr = "+".join(f"eq(n\\,{f})" for f in unique_frames)
    vf = f"select='{expr}',scale={scale_w}:{scale_h}:flags=lanczos"
    run_cmd([
        "ffmpeg", "-hide_banner", "-loglevel", "error", "-y",
        "-i", str(video),
        "-vf", vf,
        "-fps_mode", "passthrough",
        str(out_dir / "f_%05d.png"),
    ])
    extracted = sorted(out_dir.glob("f_*.png"))
    if len(extracted) != len(unique_frames):
        raise RuntimeError(
            f"Expected {len(unique_frames)} frames from {video.name}, got {len(extracted)}"
        )
    return {fn: path for fn, path in zip(unique_frames, extracted)}


def stream_extract_and_analyze(
    video: Path,
    wanted_frames: set[int],
    scale_w: int,
    scale_h: int,
    bp_shots: list[dict] | None = None,
) -> tuple[dict[int, Image.Image], dict | None]:
    """Single streaming decode pass: extracts exact wanted frames as PIL Images and
    optionally computes exact per-frame motion/luma/black-frame stats for all shots."""
    proc = subprocess.Popen(
        [
            "ffmpeg", "-hide_banner", "-loglevel", "error",
            "-threads", "0", "-i", str(video),
            "-vf", f"scale={scale_w}:{scale_h}:flags=lanczos",
            "-f", "rawvideo", "-pix_fmt", "rgb24", "-",
        ],
        stdout=subprocess.PIPE,
    )
    frame_bytes = scale_w * scale_h * 3
    captured: dict[int, Image.Image] = {}

    # Per-frame stats arrays (computed if bp_shots is provided)
    mean_luma_list: list[float] = []
    p99_luma_list: list[float] = []
    p999_luma_list: list[float] = []
    mad_list: list[float] = []
    p995_diff_list: list[float] = []
    prev_luma: np.ndarray | None = None

    idx = 0
    assert proc.stdout is not None
    while True:
        chunk = proc.stdout.read(frame_bytes)
        if len(chunk) < frame_bytes:
            break
        if idx in wanted_frames:
            captured[idx] = Image.frombytes("RGB", (scale_w, scale_h), chunk)
        if bp_shots is not None:
            # Subsample 2x2 for blazing-fast motion & luminance stats
            arr = np.frombuffer(chunk, dtype=np.uint8).reshape(scale_h, scale_w, 3)[::2, ::2, :]
            luma = (0.299 * arr[:, :, 0] + 0.587 * arr[:, :, 1] + 0.114 * arr[:, :, 2]).astype(np.float32)
            mean_luma_list.append(float(np.mean(luma)))
            p99_luma_list.append(float(np.percentile(luma, 99)))
            p999_luma_list.append(float(np.percentile(luma, 99.9)))
            if prev_luma is not None:
                d = np.abs(luma - prev_luma)
                mad_list.append(float(np.mean(d)))
                p995_diff_list.append(float(np.percentile(d, 99.5)))
            prev_luma = luma
        idx += 1

    proc.stdout.close()
    rc = proc.wait()
    if rc != 0:
        raise RuntimeError(f"ffmpeg stream decode failed rc={rc} on {video}")

    motion_summary = None
    if bp_shots is not None:
        mean_arr = np.array(mean_luma_list, dtype=np.float32)
        p99_arr = np.array(p99_luma_list, dtype=np.float32)
        p999_arr = np.array(p999_luma_list, dtype=np.float32)
        mad_arr = np.array(mad_list, dtype=np.float32)
        p995_arr = np.array(p995_diff_list, dtype=np.float32)

        shot_reports = []
        for s in bp_shots:
            sf = int(s["start_frame"])
            ef = int(s["end_frame"])
            sid = s["id"]
            kind = s["kind"]
            # diff index j represents transition j -> j+1, so inside shot [sf, ef) it's [sf, ef-1)
            diffs = mad_arr[sf : ef - 1]
            max_diffs = p995_arr[sf : ef - 1]
            static_mask = (diffs < 0.25) & (max_diffs < 6.0)
            max_run = 0
            cur = 0
            max_run_start = -1
            for j, is_st in enumerate(static_mask):
                if is_st:
                    cur += 1
                    if cur > max_run:
                        max_run = cur
                        max_run_start = j - cur + 1
                else:
                    cur = 0

            f_mean = mean_arr[sf:ef]
            f_p99 = p99_arr[sf:ef]
            f_p999 = p999_arr[sf:ef]
            black_frames = [int(i) for i in range(len(f_mean)) if f_mean[i] < 1.5 and f_p99[i] < 6.0]
            shot_reports.append({
                "id": sid,
                "kind": kind,
                "start_frame": sf,
                "end_frame": ef,
                "keep_frames": ef - sf,
                "dur_sec": round((ef - sf) / 60.0, 3),
                "mean_motion_mad": round(float(np.mean(diffs)), 3),
                "max_static_run_frames": int(max_run),
                "max_static_run_sec": round(max_run / 60.0, 3),
                "max_static_run_local_f": int(max_run_start),
                "luma_mean": round(float(np.mean(f_mean)), 2),
                "luma_p99_median": round(float(np.median(f_p99)), 2),
                "luma_p999_median": round(float(np.median(f_p999)), 2),
                "first_frame_mean": round(float(f_mean[0]), 2),
                "last_frame_mean": round(float(f_mean[-1]), 2),
                "black_frame_count": len(black_frames),
                "black_frame_head": black_frames[:8],
                "black_frame_tail": black_frames[-8:] if len(black_frames) > 8 else [],
            })
        motion_summary = {"total_decoded_frames": idx, "shots": shot_reports}

    return captured, motion_summary


def draw_label_bar(im: Image.Image, text: str, bg_color=(8, 8, 12)) -> Image.Image:
    out = im.copy()
    draw = ImageDraw.Draw(out)
    draw.rectangle([0, 0, out.width, 22], fill=bg_color)
    draw.text((6, 5), text, fill=(230, 238, 234))
    return out


def make_grid(
    tiles: list[tuple[Image.Image, str]],
    cols: int,
    out_path: Path,
    pad: int = 4,
    bg=(16, 16, 20),
) -> None:
    if not tiles:
        return
    tw, th = tiles[0][0].size
    rows = math.ceil(len(tiles) / cols)
    canvas = Image.new("RGB", (cols * tw + (cols + 1) * pad, rows * th + (rows + 1) * pad), bg)
    for idx, (im, label) in enumerate(tiles):
        r, c = divmod(idx, cols)
        labeled = draw_label_bar(im, label)
        canvas.paste(labeled, (pad + c * (tw + pad), pad + r * (th + pad)))
    canvas.save(out_path, optimize=True)


def audit_ebur128(media_path: Path) -> dict[str, float]:
    p = subprocess.run(
        [
            "ffmpeg", "-hide_banner", "-nostats", "-i", str(media_path),
            "-vn", "-af", "ebur128=peak=true", "-f", "null", "-",
        ],
        capture_output=True, text=True, check=True,
    )
    tail = p.stderr[p.stderr.rfind("Summary:") :]
    i_m = re.search(r"I:\s+(-?[\d.]+)\s+LUFS", tail)
    lra_m = re.search(r"LRA:\s+(-?[\d.]+)\s+LU", tail)
    tp_m = re.search(r"Peak:\s+(-?[\d.]+)\s+dBFS", tail)
    return {
        "lufs_i": float(i_m.group(1)) if i_m else float("nan"),
        "lra_lu": float(lra_m.group(1)) if lra_m else float("nan"),
        "true_peak_dbtp": float(tp_m.group(1)) if tp_m else float("nan"),
    }


def decode_audio_f32(media_path: Path, tmp_wav: Path) -> tuple[int, np.ndarray]:
    run_cmd([
        "ffmpeg", "-hide_banner", "-loglevel", "error", "-y",
        "-i", str(media_path),
        "-vn", "-acodec", "pcm_f32le", "-ar", "48000", "-ac", "2",
        str(tmp_wav),
    ])
    sr, data = wavfile.read(str(tmp_wav))
    if data.dtype != np.float32:
        data = data.astype(np.float32) / 32768.0
    return sr, data


def measure_av_drift(mp4_path: Path, ref_wav: Path, checkpoints_sec: list[float]) -> dict:
    """Measure container packet PTS sync AND PCM cross-correlation lag vs master WAV."""
    tmp_dec = QA_DIR / f"_dec_{mp4_path.stem}.wav"
    sr_m, x_mp4 = decode_audio_f32(mp4_path, tmp_dec)
    sr_r, d_ref = wavfile.read(str(ref_wav))
    x_ref = d_ref.astype(np.float32) / 32768.0
    assert sr_m == sr_r == 48000

    mono_m = 0.5 * (x_mp4[:, 0] + x_mp4[:, 1])
    mono_r = 0.5 * (x_ref[:, 0] + x_ref[:, 1])

    # Container-level video & audio start_time and duration
    pr = json.loads(run_cmd([
        "ffprobe", "-v", "error", "-print_format", "json",
        "-show_streams", "-show_format", str(mp4_path),
    ]).stdout)
    vs = next(s for s in pr["streams"] if s["codec_type"] == "video")
    aus = next(s for s in pr["streams"] if s["codec_type"] == "audio")

    # Cross-correlation lag in +/- 80 ms around each checkpoint using 2.0s window
    max_lag = int(0.080 * sr_m)
    win = int(2.0 * sr_m)
    results = []
    for t_sec in checkpoints_sec:
        c = int(round(t_sec * sr_m))
        a0 = max(max_lag, c - win // 2)
        a1 = min(len(mono_r) - max_lag, len(mono_m) - max_lag, a0 + win)
        seg_r = mono_r[a0:a1]
        seg_r = seg_r - np.mean(seg_r)
        # FFT-based cross-correlation over +/- max_lag
        search = mono_m[a0 - max_lag : a1 + max_lag]
        search = search - np.mean(search)
        # Direct stride-1 correlation via scipy/numpy fft
        nfft = 1 << int(math.ceil(math.log2(len(search) + len(seg_r))))
        corr = np.fft.irfft(np.fft.rfft(search, nfft) * np.conj(np.fft.rfft(seg_r, nfft)), nfft)
        # Valid lag offsets are indices 0 .. 2*max_lag (corresponding to lag = idx - max_lag)
        valid = corr[: 2 * max_lag + 1]
        best_idx = int(np.argmax(valid))
        lag_samples = best_idx - max_lag
        lag_ms = (lag_samples / sr_m) * 1000.0
        # Normalized peak correlation
        seg_m_best = search[best_idx : best_idx + len(seg_r)]
        denom = float(np.linalg.norm(seg_r) * np.linalg.norm(seg_m_best)) + 1e-12
        norm_corr = float(np.dot(seg_r, seg_m_best) / denom)
        results.append({
            "time_sec": t_sec,
            "lag_samples": lag_samples,
            "lag_ms": round(lag_ms, 3),
            "norm_corr": round(norm_corr, 4),
        })

    if tmp_dec.exists():
        tmp_dec.unlink()

    return {
        "video_start_time": float(vs.get("start_time", 0.0)),
        "audio_start_time": float(aus.get("start_time", 0.0)),
        "video_duration": float(vs["duration"]),
        "audio_duration": float(aus["duration"]),
        "decoded_audio_samples": int(len(x_mp4)),
        "master_wav_samples": int(len(x_ref)),
        "checkpoints": results,
    }


def audit_splice_clicks(audio_f32: np.ndarray, sr: int, cut_times_sec: list[tuple[str, float]]) -> list[dict]:
    """Detect digital pops/clicks/discontinuities at cut boundaries.

    Checks within +/- 15 ms around each cut:
      1. Max instantaneous sample-to-sample delta |x[n] - x[n-1]| vs local neighborhood median
      2. High-pass (> 7 kHz) impulse energy spike ratio (click detector)
      3. Direct cut-sample discontinuity (+/- 2 samples around exact cut)
    """
    mono = 0.5 * (audio_f32[:, 0] + audio_f32[:, 1])
    # First-order diff highlights step clicks; second-order diff isolates impulsive pops
    d1 = np.abs(np.diff(mono))
    d2 = np.abs(np.diff(mono, n=2))

    # High-pass spectral flux using STFT (n_fft=512, hop=128 -> 2.67 ms resolution)
    S = np.abs(librosa.stft(mono, n_fft=512, hop_length=128))
    freqs = librosa.fft_frequencies(sr=sr, n_fft=512)
    hf_mask = freqs >= 7000.0
    hf_energy = np.mean(S[hf_mask, :], axis=0)
    hf_med = float(np.median(hf_energy)) + 1e-9

    findings = []
    for label, t in cut_times_sec:
        idx = int(round(t * sr))
        # Local 200ms baseline around cut excluding +/- 5ms
        w_base0 = max(0, idx - int(0.120 * sr))
        w_base1 = min(len(d1) - 1, idx + int(0.120 * sr))
        w_cut0 = max(0, idx - int(0.004 * sr))
        w_cut1 = min(len(d1) - 1, idx + int(0.004 * sr))

        cut_d1 = float(np.max(d1[w_cut0:w_cut1])) if w_cut1 > w_cut0 else 0.0
        cut_d2 = float(np.max(d2[max(0, w_cut0):min(len(d2), w_cut1)])) if w_cut1 > w_cut0 else 0.0
        base_d1_p95 = float(np.percentile(d1[w_base0:w_base1], 95)) + 1e-6
        base_d2_p95 = float(np.percentile(d2[max(0, w_base0):min(len(d2), w_base1)], 95)) + 1e-6
        ratio_d1 = cut_d1 / base_d1_p95
        ratio_d2 = cut_d2 / base_d2_p95

        stft_i = int(round(t * sr / 128.0))
        stft_slice = hf_energy[max(0, stft_i - 2) : min(len(hf_energy), stft_i + 3)]
        hf_peak = float(np.max(stft_slice)) if len(stft_slice) else 0.0
        hf_local = hf_energy[max(0, stft_i - 30) : min(len(hf_energy), stft_i + 30)]
        hf_local_med = float(np.median(hf_local)) + 1e-9
        hf_spike_db = 20.0 * math.log10(max(hf_peak, 1e-9) / max(hf_local_med, 1e-9))

        # Flag genuine digital discontinuity/click (hard step jump > 0.25 FS with >6x d2 ratio)
        suspect = (cut_d1 > 0.22 and ratio_d2 > 5.5) or (cut_d2 > 0.35 and ratio_d2 > 6.0)
        findings.append({
            "label": label,
            "time_sec": round(t, 4),
            "cut_d1": round(cut_d1, 4),
            "cut_d2": round(cut_d2, 4),
            "d1_ratio_vs_p95": round(ratio_d1, 2),
            "d2_ratio_vs_p95": round(ratio_d2, 2),
            "hf_spike_db": round(hf_spike_db, 2),
            "suspect_pop": suspect,
        })
    return findings


def audit_motion_and_xdim(bp: dict) -> dict:
    """Decode 4K60 MP4 at 320x180 @ 60fps raw RGB into memory to measure exact
    per-frame motion (static dead-air > 0.4s detector) and luminance/contrast."""
    w, h = 320, 180
    p = subprocess.run(
        [
            "ffmpeg", "-hide_banner", "-loglevel", "error",
            "-i", str(MP4_4K),
            "-vf", f"scale={w}:{h}:flags=area",
            "-f", "rawvideo", "-pix_fmt", "rgb24", "-",
        ],
        capture_output=True, check=True,
    )
    buf = np.frombuffer(p.stdout, dtype=np.uint8)
    n_frames = len(buf) // (w * h * 3)
    frames = buf[: n_frames * w * h * 3].reshape(n_frames, h, w, 3)

    # Grayscale luminance
    luma = (0.299 * frames[:, :, :, 0] + 0.587 * frames[:, :, :, 1] + 0.114 * frames[:, :, :, 2]).astype(np.float32)

    shot_reports = []
    for s in bp["shots"]:
        sf = int(s["start_frame"])
        ef = int(s["end_frame"])
        sid = s["id"]
        kind = s["kind"]
        sub = luma[sf:ef]
        diffs = np.mean(np.abs(np.diff(sub, axis=0)), axis=(1, 2))
        max_diffs = np.percentile(np.abs(np.diff(sub, axis=0)), 99.5, axis=(1, 2))

        # Count longest consecutive run of near-static frames (mean diff < 0.25 AND p99.5 diff < 6.0)
        static_mask = (diffs < 0.25) & (max_diffs < 6.0)
        max_run = 0
        cur = 0
        max_run_start = -1
        for idx, is_st in enumerate(static_mask):
            if is_st:
                cur += 1
                if cur > max_run:
                    max_run = cur
                    max_run_start = idx - cur + 1
            else:
                cur = 0

        # Check black frames (mean luma < 2.0 and p99 < 8.0) at start/end/middle
        frame_mean = np.mean(sub, axis=(1, 2))
        frame_p99 = np.percentile(sub, 99, axis=(1, 2))
        frame_p999 = np.percentile(sub, 99.9, axis=(1, 2))
        black_frames = [int(i) for i in range(len(sub)) if frame_mean[i] < 1.5 and frame_p99[i] < 6.0]

        shot_reports.append({
            "id": sid,
            "kind": kind,
            "start_frame": sf,
            "end_frame": ef,
            "keep_frames": ef - sf,
            "dur_sec": round((ef - sf) / 60.0, 3),
            "mean_motion_mad": round(float(np.mean(diffs)), 3),
            "max_static_run_frames": int(max_run),
            "max_static_run_sec": round(max_run / 60.0, 3),
            "max_static_run_local_f": int(max_run_start),
            "luma_mean": round(float(np.mean(frame_mean)), 2),
            "luma_p99_median": round(float(np.median(frame_p99)), 2),
            "luma_p999_median": round(float(np.median(frame_p999)), 2),
            "first_frame_mean": round(float(frame_mean[0]), 2),
            "last_frame_mean": round(float(frame_mean[-1]), 2),
            "black_frame_count": len(black_frames),
            "black_frame_head": black_frames[:8],
            "black_frame_tail": black_frames[-8:] if len(black_frames) > 8 else [],
        })
    return {"total_decoded_frames": n_frames, "shots": shot_reports}


def audit_cards_title_safe(bp: dict) -> list[dict]:
    """Extract peak-visibility frames of every card at 1920x1080, compute exact
    bright-text bounding box margins (% inset from each edge), and save visual
    guide overlays with red 5% title-safe boxes."""
    card_checks = [
        ("shot_04_card_light_is_safety", "LIGHT IS SAFETY.", 810 + 50, 120, 112 / 60.0),
        ("shot_08_card_consume_wear_L1", "CONSUME THE FALLEN.", 1380 + 22, 90, 90 / 60.0),
        ("shot_08_card_consume_wear_L2", "WEAR THEIR SHAPE.", 1380 + 66, 84, 84 / 60.0),
        ("shot_18_card_when_light_dies_L1", "WHEN THE LIGHT DIES...", 2730 + 20, 120, 120 / 60.0),
        ("shot_18_card_when_light_dies_L2", "IT WAKES.", 2730 + 88, 84, 84 / 60.0),
        ("shot_27_title_slam_lock", "THE LOST HUSK (Lock)", 5040 + 40, 390, 390 / 60.0),
        ("shot_27_title_slam_cta", "THE LOST HUSK + CTA", 5040 + 220, 230, 230 / 60.0),
    ]
    frames_needed = [c[2] for c in card_checks]
    tmp_dir = QA_DIR / "_tmp_cards"
    fmap = extract_frames_batch(MP4_4K, frames_needed, tmp_dir, 1920, 1080)

    results = []
    tiles = []
    for name, text, fn, hold_f, hold_s in card_checks:
        im = Image.open(fmap[fn]).convert("RGB")
        arr = np.asarray(im, dtype=np.float32)
        luma = 0.299 * arr[:, :, 0] + 0.587 * arr[:, :, 1] + 0.114 * arr[:, :, 2]
        # Bright typography pixels (> 130 luma separates crisp text from dark SDF background)
        mask = luma > 130.0
        ys, xs = np.where(mask)
        w, h = im.size
        if len(xs) > 0:
            x0, x1 = int(xs.min()), int(xs.max())
            y0, y1 = int(ys.min()), int(ys.max())
            ml = (x0 / w) * 100.0
            mr = ((w - 1 - x1) / w) * 100.0
            mt = (y0 / h) * 100.0
            mb = ((h - 1 - y1) / h) * 100.0
            center_x_err_pct = abs(((x0 + x1) / 2.0 - w / 2.0) / w) * 100.0
        else:
            x0 = x1 = y0 = y1 = 0
            ml = mr = mt = mb = 0.0
            center_x_err_pct = 99.0

        safe_ok = min(ml, mr, mt, mb) >= 5.0
        results.append({
            "card": name,
            "expected_text": text,
            "global_frame": fn,
            "hold_frames": hold_f,
            "hold_sec": round(hold_s, 3),
            "margin_left_pct": round(ml, 2),
            "margin_right_pct": round(mr, 2),
            "margin_top_pct": round(mt, 2),
            "margin_bottom_pct": round(mb, 2),
            "center_x_err_pct": round(center_x_err_pct, 2),
            "title_safe_5pct_ok": safe_ok,
        })

        # Draw 5% title-safe guide box (green) + detected text bbox (cyan)
        vis = im.copy()
        dr = ImageDraw.Draw(vis)
        s5x, s5y = int(round(w * 0.05)), int(round(h * 0.05))
        dr.rectangle([s5x, s5y, w - s5x, h - s5y], outline=(80, 220, 120), width=3)
        if len(xs) > 0:
            dr.rectangle([x0, y0, x1, y1], outline=(56, 245, 255), width=2)
        vis_sm = vis.resize((960, 540), Image.Resampling.LANCZOS)
        tiles.append((vis_sm, f"{name} | hold={hold_s:.2f}s | min_m={min(ml,mr,mt,mb):.1f}%"))

    make_grid(tiles, cols=2, out_path=QA_DIR / "cards_title_safe_sheet.png")
    for p in tmp_dir.glob("*.png"):
        p.unlink()
    tmp_dir.rmdir()
    return results


def main() -> None:
    QA_DIR.mkdir(parents=True, exist_ok=True)
    bp = json.loads(BLUEPRINT_PATH.read_text(encoding="utf-8"))
    shots = bp["shots"]

    print("[qa] 1/4 Single-pass 4K60 decode: 1-fps overview + ALL 27 cut triplets + 5,760-frame motion/luma audit...")
    sec_frames = [s * 60 + 15 for s in range(96)]
    boundaries = []
    boundaries.append(("START_shot_01", 0, [0, 1, 2]))
    for i in range(1, len(shots)):
        cf = int(shots[i]["start_frame"])
        lbl = f"C{i:02d} {shots[i-1]['index']:02d}->{shots[i]['index']:02d} f={cf}"
        boundaries.append((lbl, cf, [cf - 1, cf, cf + 1]))
    boundaries.append(("END_shot_28", 5759, [5757, 5758, 5759]))

    cut_frames_needed = [f for _, _, trip in boundaries for f in trip]
    wanted_4k = set(sec_frames) | set(cut_frames_needed)
    fmap_4k, motion_audit = stream_extract_and_analyze(MP4_4K, wanted_4k, 540, 304, bp_shots=shots)
    assert motion_audit is not None

    def shot_for_frame(fn: int) -> str:
        for s in shots:
            if s["start_frame"] <= fn < s["end_frame"]:
                return f"#{s['index']:02d} {s['id'].replace('shot_', '')[:20]}"
        return "?"

    all_1fps_tiles = []
    for s_idx, fn in enumerate(sec_frames):
        im = fmap_4k[fn].resize((480, 270), Image.Resampling.LANCZOS)
        all_1fps_tiles.append((im, f"t={s_idx:02d}.25s f={fn:04d} | {shot_for_frame(fn)}"))

    make_grid(all_1fps_tiles[0:32], cols=4, out_path=QA_DIR / "overview_4k_p1_00s_31s.png")
    make_grid(all_1fps_tiles[32:64], cols=4, out_path=QA_DIR / "overview_4k_p2_32s_63s.png")
    make_grid(all_1fps_tiles[64:96], cols=4, out_path=QA_DIR / "overview_4k_p3_64s_95s.png")

    chunk_sz = 8
    for sheet_idx in range(0, len(boundaries), chunk_sz):
        chunk = boundaries[sheet_idx : sheet_idx + chunk_sz]
        tiles = []
        for lbl, cf, trip in chunk:
            tags = ["cut-1", "CUT", "cut+1"] if "START" not in lbl and "END" not in lbl else ["f0", "f1", "f2"]
            for fn, tag in zip(trip, tags):
                tiles.append((fmap_4k[fn], f"{lbl} [{tag} f={fn}]"))
        make_grid(tiles, cols=3, out_path=QA_DIR / f"cuts_4k_sheet_{sheet_idx // chunk_sz + 1}.png")

    print("[qa] 2/4 Single-pass 9:16 Short decode: 1-fps overview + all 6 cut boundary triplets...")
    s_1fps = [s * 60 + 15 for s in range(30)]
    s_cuts_trip = []
    for ci, cf in enumerate(SHORT_CUTS, start=1):
        s_cuts_trip.append((f"SC{ci:02d} f={cf}", [cf - 1, cf, cf + 1]))
    s_cuts_trip.insert(0, ("S_START", [0, 1, 2]))
    s_cuts_trip.append(("S_END", [1797, 1798, 1799]))

    s_all_frames = set(s_1fps) | {f for _, t in s_cuts_trip for f in t}
    fmap_s, _ = stream_extract_and_analyze(MP4_SHORT, s_all_frames, 324, 576, bp_shots=None)

    def short_seg_label(fn: int) -> str:
        for name, a, b, _, _ in SHORT_RANGES:
            if a <= fn < b:
                return name
        return "?"

    s_tiles = []
    for s_idx, fn in enumerate(s_1fps):
        s_tiles.append((fmap_s[fn], f"t={s_idx:02d}.25s {short_seg_label(fn)}"))
    make_grid(s_tiles[0:15], cols=5, out_path=QA_DIR / "overview_9x16_p1_00s_14s.png")
    make_grid(s_tiles[15:30], cols=5, out_path=QA_DIR / "overview_9x16_p2_15s_29s.png")

    sc_tiles = []
    for lbl, trip in s_cuts_trip:
        for fn, tag in zip(trip, ["cut-1", "CUT", "cut+1"]):
            sc_tiles.append((fmap_s[fn], f"{lbl} [{tag} f={fn}]"))
    make_grid(sc_tiles[:12], cols=3, out_path=QA_DIR / "cuts_9x16_sheet_1.png")
    make_grid(sc_tiles[12:], cols=3, out_path=QA_DIR / "cuts_9x16_sheet_2.png")

    print("[qa] 3/4 Auditing 1080p card title-safe 5% margins...")
    card_audit = audit_cards_title_safe(bp)

    print("[qa] 4/4 Auditing loudness, A/V drift (0:15, 0:45, 1:10, 1:24), and splice clicks...")
    ebu_4k = audit_ebur128(MP4_4K)
    ebu_1080 = audit_ebur128(MP4_1080)
    ebu_short = audit_ebur128(MP4_SHORT)

    av_drift_4k = measure_av_drift(MP4_4K, MASTER_WAV, [15.0, 45.0, 70.0, 84.0, 84.4])
    av_drift_1080 = measure_av_drift(MP4_1080, MASTER_WAV, [15.0, 45.0, 70.0, 84.0])

    # Decode both MP4 audio tracks for splice-click analysis
    tmp_4k_a = QA_DIR / "_4k_audio.wav"
    sr_4k, x_4k = decode_audio_f32(MP4_4K, tmp_4k_a)
    cut_times_4k = [(f"C{i:02d}_{shots[i]['id']}", shots[i]["start_frame"] / 60.0) for i in range(1, len(shots))]
    clicks_4k = audit_splice_clicks(x_4k, sr_4k, cut_times_4k)
    tmp_4k_a.unlink()

    tmp_sh_a = QA_DIR / "_short_audio.wav"
    sr_sh, x_sh = decode_audio_f32(MP4_SHORT, tmp_sh_a)
    cut_times_sh = [(f"SC{i:02d}_{SHORT_RANGES[i][0]}", cf / 60.0) for i, cf in enumerate(SHORT_CUTS, start=1)]
    clicks_short = audit_splice_clicks(x_sh, sr_sh, cut_times_sh)
    tmp_sh_a.unlink()

    # Also check short A/V sync against its stitched short WAV
    short_wav = MEDIA_DIR / "short_tmp/short_audio_48k.wav"
    av_drift_short = measure_av_drift(MP4_SHORT, short_wav, [2.0, 12.0, 21.0, 26.0]) if short_wav.exists() else {}

    report = {
        "ebur128": {
            "4k60_mp4": ebu_4k,
            "1080p60_mp4": ebu_1080,
            "short_9x16_mp4": ebu_short,
        },
        "av_drift_4k": av_drift_4k,
        "av_drift_1080": av_drift_1080,
        "av_drift_short": av_drift_short,
        "splice_clicks_4k": clicks_4k,
        "splice_clicks_short": clicks_short,
        "cards_title_safe": card_audit,
        "motion_and_luma": motion_audit,
    }
    out_json = QA_DIR / "audit_metrics.json"
    out_json.write_text(json.dumps(report, indent=2), encoding="utf-8")

    # Print crisp terminal summary
    print("\n=== EBUR128 (ACTUAL ENCODED MP4s) ===")
    for k, v in report["ebur128"].items():
        print(f"  {k:16s}: I={v['lufs_i']:+6.2f} LUFS | LRA={v['lra_lu']:5.2f} LU | TP={v['true_peak_dbtp']:+6.2f} dBTP")

    print("\n=== A/V DRIFT (4K60 MP4 vs MASTER WAV) ===")
    print(f"  v_start={av_drift_4k['video_start_time']} a_start={av_drift_4k['audio_start_time']} v_dur={av_drift_4k['video_duration']} a_dur={av_drift_4k['audio_duration']}")
    for cp in av_drift_4k["checkpoints"]:
        print(f"  t={cp['time_sec']:5.1f}s: lag={cp['lag_ms']:+7.3f} ms ({cp['lag_samples']:+d} smp) | corr={cp['norm_corr']:.4f}")

    print("\n=== A/V DRIFT (9:16 SHORT MP4 vs SHORT WAV) ===")
    for cp in av_drift_short.get("checkpoints", []):
        print(f"  t={cp['time_sec']:5.1f}s: lag={cp['lag_ms']:+7.3f} ms ({cp['lag_samples']:+d} smp) | corr={cp['norm_corr']:.4f}")

    print("\n=== SPLICE POP/CLICK AUDIT ===")
    sus_4k = [c for c in clicks_4k if c["suspect_pop"]]
    sus_sh = [c for c in clicks_short if c["suspect_pop"]]
    print(f"  4K60 cuts checked={len(clicks_4k)}, suspect_pops={len(sus_4k)}")
    for c in sorted(clicks_4k, key=lambda r: -r["d2_ratio_vs_p95"])[:6]:
        print(f"    {c['label']:36s} t={c['time_sec']:6.3f}s d1={c['cut_d1']:.3f} d2={c['cut_d2']:.3f} d2_rat={c['d2_ratio_vs_p95']:5.2f} hf={c['hf_spike_db']:+5.1f}dB sus={c['suspect_pop']}")
    print(f"  9:16 Short cuts checked={len(clicks_short)}, suspect_pops={len(sus_sh)}")
    for c in clicks_short:
        print(f"    {c['label']:36s} t={c['time_sec']:6.3f}s d1={c['cut_d1']:.3f} d2={c['cut_d2']:.3f} d2_rat={c['d2_ratio_vs_p95']:5.2f} hf={c['hf_spike_db']:+5.1f}dB sus={c['suspect_pop']}")

    print("\n=== CARDS TITLE-SAFE & HOLD AUDIT ===")
    for c in card_audit:
        print(
            f"  {c['card']:34s} hold={c['hold_sec']:4.2f}s | L={c['margin_left_pct']:5.1f}% R={c['margin_right_pct']:5.1f}% "
            f"T={c['margin_top_pct']:5.1f}% B={c['margin_bottom_pct']:5.1f}% cx_err={c['center_x_err_pct']:4.2f}% safe5%={c['title_safe_5pct_ok']}"
        )

    print("\n=== MOTION / STATIC DEAD-AIR / BLACK FRAME AUDIT (ALL 28 SHOTS) ===")
    for s in motion_audit["shots"]:
        flag = ""
        if s["kind"] == "room" and s["max_static_run_sec"] > 0.40:
            flag += " [STATIC>0.4s]"
        if s["kind"] == "room" and s["black_frame_count"] > 0:
            flag += f" [BLACK={s['black_frame_count']}]"
        if s["kind"] == "room" and s["luma_p99_median"] < 25.0:
            flag += " [DARK_LOW_P99]"
        print(
            f"  {s['id']:36s} ({s['dur_sec']:4.2f}s) mad={s['mean_motion_mad']:5.2f} "
            f"static={s['max_static_run_sec']:4.2f}s@f{s['max_static_run_local_f']:<3d} "
            f"luma(mean={s['luma_mean']:5.1f} p99={s['luma_p99_median']:5.1f} f0={s['first_frame_mean']:4.1f} fl={s['last_frame_mean']:4.1f}){flag}"
        )

    print(f"\nAUDIT_EXTRACT_DONE json={out_json}")
    for p in sorted(QA_DIR.glob("*.png")):
        print("  PNG:", p)


if __name__ == "__main__":
    main()
