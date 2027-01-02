#!/usr/bin/env bash
set -euo pipefail

if [[ $# -lt 2 ]]; then
  echo "Usage: verify_take.sh <take_dir> <expected_frames> [expect_sfx_active=1] [expect_amb_active=1]" >&2
  exit 2
fi

TAKE_DIR="$(realpath "$1")"
EXPECTED_FRAMES="$2"
EXPECT_SFX="${3:-1}"
EXPECT_AMB="${4:-1}"

VIDEO="$TAKE_DIR/video_clean.mp4"
FULL_WAV="$TAKE_DIR/full.wav"
SFX_WAV="$TAKE_DIR/sfx.wav"
AMB_WAV="$TAKE_DIR/ambience.wav"
SHEET="$TAKE_DIR/contact_sheet.png"

python3 - "$TAKE_DIR" "$EXPECTED_FRAMES" "$EXPECT_SFX" "$EXPECT_AMB" "$VIDEO" "$FULL_WAV" "$SFX_WAV" "$AMB_WAV" "$SHEET" <<'PY'
import glob, json, os, re, subprocess, sys

take_dir, exp_frames_s, exp_sfx_s, exp_amb_s, video, full_wav, sfx_wav, amb_wav, sheet = sys.argv[1:10]
exp_frames = int(exp_frames_s)
exp_dur = exp_frames / 60.0
exp_sfx = exp_sfx_s == "1"
exp_amb = exp_amb_s == "1"

errors = []

for req in [video, full_wav, sfx_wav, amb_wav, sheet]:
    if not os.path.isfile(req) or os.path.getsize(req) == 0:
        errors.append(f"Missing or empty required file: {os.path.basename(req)}")

# Check zero leftover raw AVI or frame dump PNGs
for avi in glob.glob(os.path.join(take_dir, "*.avi")):
    errors.append(f"Leftover raw AVI found: {os.path.basename(avi)}")
allowed_pngs = {"contact_sheet.png", "midframe.png"}
for png in glob.glob(os.path.join(take_dir, "*.png")):
    bn = os.path.basename(png)
    if bn not in allowed_pngs:
        errors.append(f"Unexpected PNG leftover: {bn}")

def ffprobe_json(path):
    out = subprocess.check_output(
        ["ffprobe", "-v", "error", "-print_format", "json", "-show_format", "-show_streams", "-count_frames", path],
        text=True,
    )
    return json.loads(out)

def volumedetect(path):
    p = subprocess.run(
        ["ffmpeg", "-v", "info", "-i", path, "-af", "volumedetect", "-f", "null", "-"],
        capture_output=True, text=True,
    )
    mean_db = max_db = None
    for ln in p.stderr.splitlines():
        m1 = re.search(r"mean_volume:\s*([-\d.]+)\s*dB", ln)
        if m1: mean_db = float(m1.group(1))
        m2 = re.search(r"max_volume:\s*([-\d.]+)\s*dB", ln)
        if m2: max_db = float(m2.group(1))
    return mean_db, max_db

metrics = {}
if not errors:
    vp = ffprobe_json(video)
    vs = next((s for s in vp.get("streams", []) if s.get("codec_type") == "video"), {})
    w = int(vs.get("width", 0))
    h = int(vs.get("height", 0))
    r_fps = str(vs.get("r_frame_rate", ""))
    nb_frames = int(vs.get("nb_read_frames") or vs.get("nb_frames") or 0)
    pix_fmt = str(vs.get("pix_fmt", ""))
    codec = str(vs.get("codec_name", ""))
    vdur = float(vp.get("format", {}).get("duration", 0.0))

    if (w, h) != (1920, 1080):
        errors.append(f"Wrong resolution: {w}x{h} (expected 1920x1080)")
    if r_fps != "60/1":
        errors.append(f"Wrong r_frame_rate: {r_fps} (expected 60/1)")
    if nb_frames != exp_frames:
        errors.append(f"Frame count mismatch: {nb_frames} (expected {exp_frames})")
    if pix_fmt != "yuv420p":
        errors.append(f"Wrong pix_fmt: {pix_fmt} (expected yuv420p)")
    if codec != "h264":
        errors.append(f"Wrong video codec: {codec} (expected h264)")

    metrics["video"] = {
        "width": w, "height": h, "r_frame_rate": r_fps,
        "nb_frames": nb_frames, "duration_s": round(vdur, 4),
        "pix_fmt": pix_fmt, "codec": codec,
    }

    metrics["audio"] = {}
    for label, wav, require_signal in [("full", full_wav, True), ("sfx", sfx_wav, exp_sfx), ("ambience", amb_wav, exp_amb)]:
        ap = ffprobe_json(wav)
        as0 = next((s for s in ap.get("streams", []) if s.get("codec_type") == "audio"), {})
        adur = float(ap.get("format", {}).get("duration", 0.0))
        sr = int(as0.get("sample_rate", 0))
        bps = int(as0.get("bits_per_sample", 0))
        mean_db, max_db = volumedetect(wav)
        if abs(adur - exp_dur) > 0.05:
            errors.append(f"{label}.wav duration {adur:.4f}s deviates >0.05s from {exp_dur:.4f}s")
        if sr != 48000:
            errors.append(f"{label}.wav sample_rate={sr} (expected 48000)")
        if max_db is not None and max_db > -0.5:
            errors.append(f"{label}.wav clips/hot peak: max_volume={max_db} dB (> -0.5 dB)")
        if require_signal and (max_db is None or max_db <= -89.5):
            errors.append(f"{label}.wav is unexpectedly silent (max_volume={max_db} dB)")
        metrics["audio"][label] = {
            "duration_s": round(adur, 4),
            "sample_rate": sr,
            "bits_per_sample": bps,
            "mean_volume_db": mean_db,
            "max_volume_db": max_db,
        }

if errors:
    print(f"[verify_take] FAIL: {os.path.basename(take_dir)}", file=sys.stderr)
    for e in errors:
        print(f"  - {e}", file=sys.stderr)
    sys.exit(1)

print(
    f"[verify_take] PASS: {os.path.basename(take_dir)} | "
    f"{metrics['video']['width']}x{metrics['video']['height']} @ {metrics['video']['r_frame_rate']} "
    f"({metrics['video']['nb_frames']}f) | "
    f"sfx={metrics['audio']['sfx']['mean_volume_db']}/{metrics['audio']['sfx']['max_volume_db']}dB | "
    f"amb={metrics['audio']['ambience']['mean_volume_db']}/{metrics['audio']['ambience']['max_volume_db']}dB"
)
PY
