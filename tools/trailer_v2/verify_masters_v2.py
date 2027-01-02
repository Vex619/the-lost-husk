#!/usr/bin/env python3
"""Verify all 3 final release MP4 deliverables in build/trailer_v2/.

Checks per file:
  - Resolution exact match (3840x2160, 1920x1080, 1080x1920)
  - Exact 60.000 FPS CFR (r_frame_rate == avg_frame_rate == 60/1)
  - Pixel format yuv420p
  - Audio/video duration delta <= 0.05s
  - Exact expected duration (96.0s, 96.0s, 30.0s)
  - +faststart moov atom precedes mdat atom
  - 1080p social file size < 45 MB
"""

from __future__ import annotations

import json
import os
import re
import struct
import subprocess
import sys

OUT_DIR = "/home/dharmishthantal/the-lost-husk/build/trailer_v2"
TARGETS = [
    ("the_lost_husk_trailer_4k60.mp4", 3840, 2160, 96.0, None),
    ("the_lost_husk_trailer_1080p60.mp4", 1920, 1080, 96.0, 45.0),
    ("the_lost_husk_short_9x16_60fps.mp4", 1080, 1920, 30.0, None),
]


def check_faststart(path: str) -> tuple[bool, int, int]:
    """Scan top-level MP4 boxes to confirm 'moov' appears before 'mdat'."""
    moov_off = -1
    mdat_off = -1
    size = os.path.getsize(path)
    with open(path, "rb") as f:
        pos = 0
        while pos + 8 <= size:
            f.seek(pos)
            hdr = f.read(8)
            box_sz, box_type = struct.unpack(">I4s", hdr)
            name = box_type.decode("ascii", errors="ignore")
            if box_sz == 1:
                ext = f.read(8)
                box_sz = struct.unpack(">Q", ext)[0]
            elif box_sz == 0:
                box_sz = size - pos
            if name == "moov" and moov_off < 0:
                moov_off = pos
            elif name == "mdat" and mdat_off < 0:
                mdat_off = pos
            if moov_off >= 0 and mdat_off >= 0:
                break
            pos += max(box_sz, 8)
    return (moov_off >= 0 and mdat_off >= 0 and moov_off < mdat_off), moov_off, mdat_off


def main() -> None:
    all_ok = True
    for fname, exp_w, exp_h, exp_dur, max_mb in TARGETS:
        path = os.path.join(OUT_DIR, fname)
        if not os.path.isfile(path):
            print(f"[FAIL] Missing file: {path}")
            all_ok = False
            continue
        size_mb = os.path.getsize(path) / (1024.0 * 1024.0)
        raw = subprocess.check_output(
            [
                "ffprobe", "-v", "error", "-print_format", "json",
                "-show_format", "-show_streams", path,
            ],
            text=True,
        )
        info = json.loads(raw)
        vs = next(s for s in info["streams"] if s["codec_type"] == "video")
        aus = next(s for s in info["streams"] if s["codec_type"] == "audio")
        w, h = int(vs["width"]), int(vs["height"])
        pix = vs["pix_fmt"]
        rfps = vs["r_frame_rate"]
        afps = vs["avg_frame_rate"]
        vdur = float(vs["duration"])
        adur = float(aus["duration"])
        av_diff = abs(vdur - adur)
        fast_ok, moov_off, mdat_off = check_faststart(path)
        size_ok = True if max_mb is None else (size_mb < max_mb)

        ebu = subprocess.run(
            ["ffmpeg", "-hide_banner", "-nostats", "-i", path, "-vn", "-af", "ebur128=peak=true", "-f", "null", "-"],
            capture_output=True, text=True, check=True,
        )
        tail = ebu.stderr[ebu.stderr.rfind("Summary:") :]
        i_m = re.search(r"I:\s+(-?[\d.]+)\s+LUFS", tail)
        lra_m = re.search(r"LRA:\s+(-?[\d.]+)\s+LU", tail)
        tp_m = re.search(r"Peak:\s+(-?[\d.]+)\s+dBFS", tail)
        lufs_i = float(i_m.group(1)) if i_m else float("nan")
        lra_lu = float(lra_m.group(1)) if lra_m else float("nan")
        tp_db = float(tp_m.group(1)) if tp_m else float("nan")

        checks = {
            "res": (w == exp_w and h == exp_h),
            "cfr60": (rfps == "60/1" and afps == "60/1"),
            "yuv420p": (pix == "yuv420p"),
            "dur": (abs(vdur - exp_dur) <= 0.05),
            "av_sync": (av_diff <= 0.05),
            "faststart": fast_ok,
            "size_cap": size_ok,
            "lufs": (-14.8 <= lufs_i <= -13.5),
            "true_peak": (tp_db <= -1.2),
        }
        ok = all(checks.values())
        if not ok:
            all_ok = False
        print(
            f"[{'PASS' if ok else 'FAIL'}] {fname}\n"
            f"  size={size_mb:.2f} MiB | res={w}x{h} | pix={pix} | r_fps={rfps} avg_fps={afps}\n"
            f"  v_dur={vdur:.4f}s | a_dur={adur:.4f}s | av_delta={av_diff:.4f}s | sr={aus['sample_rate']}Hz | codec_a={aus['codec_name']}\n"
            f"  loudness: I={lufs_i:+.2f} LUFS | LRA={lra_lu:.2f} LU | TP={tp_db:+.2f} dBTP\n"
            f"  faststart={fast_ok} (moov@{moov_off} < mdat@{mdat_off}) | checks={checks}"
        )

    print(f"\nMASTERS_VERIFY_RESULT={'PASS' if all_ok else 'FAIL'}")
    if not all_ok:
        sys.exit(1)


if __name__ == "__main__":
    main()
