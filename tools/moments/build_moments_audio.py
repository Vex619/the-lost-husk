#!/usr/bin/env python3
"""Render, trim, master, and audit the 7 grand-moment atmospheric audio stems.

Outputs stereo 44100 Hz 16-bit PCM WAVs to assets/audio/ch01/moments/.
Targets: -16.0 +/- 1.0 LUFS, True Peak <= -1.5 dBFS, mono fold-down drop < 2.0 dB.
"""

from __future__ import annotations

import array
import json
import math
import os
import re
import shutil
import subprocess
import sys
from pathlib import Path

ROOT = Path("/home/dharmishthantal/the-lost-husk")
SCORE_TS = ROOT / "tools" / "moments" / "score_moments.ts"
OUT_DIR = ROOT / "assets" / "audio" / "ch01" / "moments"
TMP_DIR = Path("/tmp/tlh_moments_raw")
MUSIC_MJS = Path("/home/dharmishthantal/.gemini/config/skills/anidoodle/engine/tools/music.mjs")

# (export_name, output_stem, target_dur_s, fade_in_s, fade_out_s)
CUES: list[tuple[str, str, float, float, float]] = [
    ("momentAwakening", "moment_awakening", 4.5, 0.10, 0.90),
    ("momentVistaHollow", "moment_vista_hollow", 5.0, 0.12, 1.05),
    ("momentBossMatriarch", "moment_boss_matriarch", 4.8, 0.04, 0.95),
    ("momentBossRatking", "moment_boss_ratking", 4.8, 0.03, 0.95),
    ("momentBossShoebill", "moment_boss_shoebill", 5.5, 0.06, 1.10),
    ("momentWingSever", "moment_wing_sever", 4.0, 0.02, 0.85),
    ("momentFuneralRequiem", "moment_funeral_requiem", 5.0, 0.12, 1.10),
]


def run_cmd(cmd: list[str], env: dict[str, str] | None = None) -> subprocess.CompletedProcess[str]:
    proc = subprocess.run(cmd, capture_output=True, text=True, env=env)
    if proc.returncode != 0:
        detail = (proc.stdout + "\n" + proc.stderr)[-1200:]
        raise RuntimeError(f"Command failed ({proc.returncode}): {' '.join(cmd)}\n{detail}")
    return proc


def measure_loudnorm(wav_path: Path, af_prefix: str) -> dict[str, str]:
    af = f"{af_prefix},loudnorm=I=-16:TP=-1.6:LRA=9:print_format=json"
    proc = subprocess.run(
        ["ffmpeg", "-hide_banner", "-nostats", "-i", str(wav_path), "-af", af, "-f", "null", "-"],
        capture_output=True,
        text=True,
    )
    if proc.returncode != 0:
        raise RuntimeError(f"loudnorm pass 1 failed on {wav_path}:\n{proc.stderr[-800:]}")
    m = re.search(r'\{\s*"input_i"[\s\S]*?\}', proc.stderr)
    if not m:
        raise RuntimeError(f"loudnorm JSON missing for {wav_path}:\n{proc.stderr[-800:]}")
    return json.loads(m.group(0))


def measure_ebur128(wav_path: Path) -> tuple[float, float]:
    proc = subprocess.run(
        ["ffmpeg", "-hide_banner", "-nostats", "-i", str(wav_path), "-af", "ebur128=peak=true", "-f", "null", "-"],
        capture_output=True,
        text=True,
    )
    if proc.returncode != 0:
        raise RuntimeError(f"ebur128 failed on {wav_path}:\n{proc.stderr[-800:]}")
    m_i = re.findall(r"I:\s*([-0-9.]+)\s*LUFS", proc.stderr)
    m_p = re.findall(r"Peak:\s*([-0-9.]+)\s*dBFS", proc.stderr)
    if not m_i or not m_p:
        raise RuntimeError(f"ebur128 parse failed for {wav_path}")
    return float(m_i[-1]), float(m_p[-1])


def rms_dbfs(wav_path: Path, mono: bool) -> float:
    cmd = ["ffmpeg", "-hide_banner", "-loglevel", "error", "-i", str(wav_path)]
    if mono:
        cmd += ["-af", "pan=mono|c0=0.5*c0+0.5*c1"]
    cmd += ["-f", "s16le", "-acodec", "pcm_s16le", "-"]
    raw = subprocess.check_output(cmd)
    samples = array.array("h")
    samples.frombytes(raw)
    if not samples:
        return -120.0
    mean_sq = sum(float(x) * float(x) for x in samples) / len(samples)
    rms = math.sqrt(mean_sq) / 32768.0
    return 20.0 * math.log10(max(rms, 1e-12))


def probe_wav(wav_path: Path) -> tuple[str, int, int, float]:
    proc = run_cmd([
        "ffprobe", "-v", "error",
        "-show_entries", "stream=codec_name,sample_rate,channels",
        "-show_entries", "format=duration",
        "-of", "json",
        str(wav_path),
    ])
    data = json.loads(proc.stdout)
    st = data["streams"][0]
    dur = float(data["format"]["duration"])
    return str(st["codec_name"]), int(st["sample_rate"]), int(st["channels"]), dur


def main() -> int:
    OUT_DIR.mkdir(parents=True, exist_ok=True)
    if TMP_DIR.exists():
        shutil.rmtree(TMP_DIR)
    TMP_DIR.mkdir(parents=True, exist_ok=True)

    env = os.environ.copy()
    env["ANIDOODLE_THREADS"] = "2"

    failures: list[str] = []
    for export_name, stem, dur_s, fi_s, fo_s in CUES:
        raw_wav = TMP_DIR / f"{stem}_raw.wav"
        out_wav = OUT_DIR / f"{stem}.wav"
        print(f"[moments] rendering {export_name} -> {stem}.wav ({dur_s:.1f}s)...")
        run_cmd(["node", str(MUSIC_MJS), "render", f"{SCORE_TS}#{export_name}", str(raw_wav)], env=env)

        fade_out_start = max(0.0, dur_s - fo_s)
        af_trim = (
            f"atrim=0:{dur_s:.3f},asetpts=PTS-STARTPTS,"
            f"afade=t=in:st=0:d={fi_s:.3f}:curve=qsin,"
            f"afade=t=out:st={fade_out_start:.3f}:d={fo_s:.3f}:curve=qsin,"
            f"highpass=f=32:poles=2,"
            f"acompressor=threshold=-18dB:ratio=4:attack=3:release=110:makeup=3"
        )
        m = measure_loudnorm(raw_wav, af_trim)
        af_master = (
            f"{af_trim},"
            f"loudnorm=I=-16:TP=-1.6:LRA=9:linear=true:"
            f"measured_I={m['input_i']}:measured_TP={m['input_tp']}:"
            f"measured_LRA={m['input_lra']}:measured_thresh={m['input_thresh']}:"
            f"offset={m['target_offset']},"
            f"aresample=44100,"
            f"alimiter=limit=-1.5dB:attack=2:release=40:level=disabled,"
            f"atrim=0:{dur_s:.3f},asetpts=PTS-STARTPTS"
        )
        run_cmd([
            "ffmpeg", "-hide_banner", "-loglevel", "warning", "-y",
            "-i", str(raw_wav),
            "-af", af_master,
            "-c:a", "pcm_s16le", "-ar", "44100", "-ac", "2",
            str(out_wav),
        ])

        codec, sr, ch, out_dur = probe_wav(out_wav)
        lufs, peak = measure_ebur128(out_wav)
        st_rms = rms_dbfs(out_wav, mono=False)
        mo_rms = rms_dbfs(out_wav, mono=True)
        mono_drop = st_rms - mo_rms
        ok = (
            codec == "pcm_s16le"
            and sr == 44100
            and ch == 2
            and abs(out_dur - dur_s) <= 0.05
            and (-17.0 <= lufs <= -15.0)
            and peak <= -1.5
            and mono_drop < 2.0
        )
        status = "PASS" if ok else "FAIL"
        print(
            f"  [{status}] {stem}.wav | {codec} {sr}Hz {ch}ch {out_dur:.3f}s | "
            f"I={lufs:.2f} LUFS | Peak={peak:.2f} dBFS | mono_drop={mono_drop:.2f} dB"
        )
        if not ok:
            failures.append(stem)

    if not failures:
        shutil.rmtree(TMP_DIR, ignore_errors=True)
        print("MOMENTS_AUDIO_ALL_PASS=7")
        return 0
    print(f"MOMENTS_AUDIO_FAILED={','.join(failures)}", file=sys.stderr)
    return 1


if __name__ == "__main__":
    raise SystemExit(main())
