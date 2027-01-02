#!/usr/bin/env bash
set -euo pipefail

EDIT_DIR="$HOME/the-lost-husk/trailer/v2_edit"
MANIFEST="$EDIT_DIR/edit_manifest.json"
EXPORTS_DIR="$HOME/the-lost-husk/trailer/exports"
QA_DIR="$EXPORTS_DIR/qa"
SEG_DIR="$EDIT_DIR/segments"

SKIP_TITLES=0
SKIP_AUDIO=0
for arg in "$@"; do
  case "$arg" in
    --skip-titles) SKIP_TITLES=1 ;;
    --skip-audio) SKIP_AUDIO=1 ;;
    *.json) MANIFEST="$arg" ;;
  esac
done

mkdir -p "$EXPORTS_DIR" "$QA_DIR" "$SEG_DIR"

echo "=================================================================="
echo "[assemble_v2_trailer] Manifest: $MANIFEST"
echo "=================================================================="

# 1. Render kinetic title cards & studio Steam end-card (1920x1080 60fps)
if [[ "$SKIP_TITLES" -eq 0 ]]; then
  python3 "$EDIT_DIR/render_titles.py" "$MANIFEST"
else
  echo "[assemble_v2_trailer] Skipping title render (--skip-titles)"
fi

# 2. Analyze stems, generate dark horror score, mix & master (-14.0 LUFS / <= -1.0 dBTP)
if [[ "$SKIP_AUDIO" -eq 0 ]]; then
  python3 "$EDIT_DIR/generate_score_and_mix.py" "$MANIFEST"
else
  echo "[assemble_v2_trailer] Skipping audio mix (--skip-audio)"
fi

# 3. Frame-exact clip trimming, subtle filmic grade, concat, 1080p60 + 4K60 master encoding, & QA captures
python3 - "$MANIFEST" "$SEG_DIR" "$EXPORTS_DIR" "$QA_DIR" <<'PY'
import json
import os
import re
import subprocess
import sys

manifest_path, seg_dir, exports_dir, qa_dir = sys.argv[1:5]
m = json.load(open(manifest_path, "r", encoding="utf-8"))

fps = int(m["fps"])
w = int(m["width"])
h = int(m["height"])
rushes_dir = m["rushes_dir"]
edit_dir = m["edit_dir"]
cards_dir = os.path.join(edit_dir, "rendered_cards")
master_wav = os.path.join(edit_dir, "master_audio_48k.wav")

# Subtle filmic grade profiles (unify obsidian blacks & contrast across Light/X-Dim + light luma grain,
# NEVER crushing monochrome shadows or blurring pixel art edges!)
GRADE_VF = {
    "light_altar":  "eq=contrast=1.04:brightness=-0.006:saturation=1.04:gamma=1.00,noise=c0s=2.8:c0f=t+u:c1s=0:c2s=0",
    "light_stealth":"eq=contrast=1.05:brightness=-0.008:saturation=1.02:gamma=1.01,noise=c0s=3.0:c0f=t+u:c1s=0:c2s=0",
    "light_action": "eq=contrast=1.05:brightness=-0.005:saturation=1.05:gamma=1.00,noise=c0s=2.8:c0f=t+u:c1s=0:c2s=0",
    "light_snap":   "eq=contrast=1.05:brightness=-0.004:saturation=1.05:gamma=1.00,noise=c0s=2.8:c0f=t+u:c1s=0:c2s=0",
    "light_climax": "eq=contrast=1.06:brightness=-0.005:saturation=1.06:gamma=1.00,noise=c0s=3.2:c0f=t+u:c1s=0:c2s=0",
    "xdim_mono":    "eq=contrast=1.04:brightness=0.014:gamma=1.04,noise=c0s=3.4:c0f=t+u:c1s=0:c2s=0",
    "xdim_stinger": "eq=contrast=1.05:brightness=0.016:gamma=1.05,noise=c0s=3.8:c0f=t+u:c1s=0:c2s=0",
    "card_clean":   None,
    "black_pure":   None,
}

# Validate frame continuity of manifest
cursor = 0
for seg in m["timeline"]:
    n_src = int(seg["src_out_frame"]) - int(seg["src_in_frame"])
    n_tl = int(seg["tl_out_frame"]) - int(seg["tl_in_frame"])
    assert n_src == n_tl and n_src > 0, f"Length mismatch in {seg['id']}: src={n_src} tl={n_tl}"
    assert int(seg["tl_in_frame"]) == cursor, f"Timeline gap/overlap at {seg['id']}: expected {cursor}, got {seg['tl_in_frame']}"
    cursor += n_tl
assert cursor == int(m["total_frames"]), f"Total frames {cursor} != {m['total_frames']}"
print(f"[assemble] Timeline manifest verified: {len(m['timeline'])} segments = {cursor} frames ({cursor / fps:.3f}s)")

concat_list = os.path.join(edit_dir, "concat_list.txt")
seg_files = []

for idx, seg in enumerate(m["timeline"]):
    sid = seg["id"]
    kind = seg["kind"]
    s_in = int(seg["src_in_frame"])
    s_out = int(seg["src_out_frame"])
    exp_n = s_out - s_in
    out_seg = os.path.join(seg_dir, f"{idx:02d}_{sid}.mp4")

    if kind == "footage":
        src_mp4 = os.path.join(rushes_dir, seg["take_id"], "video_clean.mp4")
    elif kind == "title_card":
        src_mp4 = os.path.join(cards_dir, f"{seg['card_id']}.mp4")
    elif kind == "black":
        src_mp4 = os.path.join(cards_dir, f"{sid}.mp4")
    else:
        raise ValueError(f"Unknown segment kind: {kind}")

    grade = GRADE_VF.get(seg.get("grade_profile"))
    vf_parts = [f"trim=start_frame={s_in}:end_frame={s_out}", "setpts=PTS-STARTPTS"]
    if grade:
        vf_parts.append(grade)
    vf_parts.append(f"scale={w}:{h}:flags=lanczos")
    vf_parts.append("format=yuv420p")

    subprocess.check_call([
        "ffmpeg", "-y", "-v", "error",
        "-i", src_mp4,
        "-an",
        "-vf", ",".join(vf_parts),
        "-r", f"{fps}/1",
        "-frames:v", str(exp_n),
        "-c:v", "libx264", "-crf", "10", "-preset", "fast",
        "-pix_fmt", "yuv420p", "-g", str(fps), "-keyint_min", str(fps),
        "-color_range", "tv", "-colorspace", "bt709", "-color_primaries", "bt709", "-color_trc", "bt709",
        out_seg
    ])
    seg_files.append(out_seg)

with open(concat_list, "w", encoding="utf-8") as fh:
    for p in seg_files:
        fh.write(f"file '{p}'\n")

# Concatenate lossless/CRF-10 picture stream to intermediate video-only master
video_only_1080 = os.path.join(edit_dir, "master_video_only_1080p60.mp4")
subprocess.check_call([
    "ffmpeg", "-y", "-v", "error",
    "-f", "concat", "-safe", "0", "-i", concat_list,
    "-c:v", "copy",
    video_only_1080
])

# Encode FINAL 1080p60 Steam/Master (1920x1080, 60/1 fps, CRF 15, yuv420p, bt709, AAC 320k 48kHz, +faststart)
out_1080 = os.path.join(exports_dir, "the_lost_husk_v2_directors_cut_1080p60.mp4")
print(f"[assemble] Encoding 1080p60 Master -> {out_1080}")
subprocess.check_call([
    "ffmpeg", "-y", "-v", "error",
    "-i", video_only_1080,
    "-i", master_wav,
    "-map", "0:v:0", "-map", "1:a:0",
    "-r", f"{fps}/1",
    "-frames:v", str(m["total_frames"]),
    "-c:v", "libx264", "-crf", "15", "-preset", "slow",
    "-profile:v", "high", "-level", "4.2",
    "-pix_fmt", "yuv420p",
    "-color_range", "tv", "-colorspace", "bt709", "-color_primaries", "bt709", "-color_trc", "bt709",
    "-c:a", "aac", "-b:a", "320k", "-ar", "48000", "-ac", "2",
    "-shortest", "-movflags", "+faststart",
    out_1080
])

# Encode FINAL 4K60 YouTube Master (3840x2160, 60/1 fps, crisp Lanczos upscale, CRF 15, AAC 320k 48kHz, +faststart)
out_4k = os.path.join(exports_dir, "the_lost_husk_v2_directors_cut_4k60.mp4")
print(f"[assemble] Encoding 4K60 YouTube Master -> {out_4k}")
subprocess.check_call([
    "ffmpeg", "-y", "-v", "error",
    "-i", video_only_1080,
    "-i", master_wav,
    "-map", "0:v:0", "-map", "1:a:0",
    "-vf", "scale=3840:2160:flags=lanczos:out_color_matrix=bt709:out_range=tv,format=yuv420p",
    "-r", f"{fps}/1",
    "-frames:v", str(m["total_frames"]),
    "-c:v", "libx264", "-crf", "15", "-preset", "medium",
    "-profile:v", "high", "-level", "5.2",
    "-pix_fmt", "yuv420p",
    "-color_range", "tv", "-colorspace", "bt709", "-color_primaries", "bt709", "-color_trc", "bt709",
    "-c:a", "aac", "-b:a", "320k", "-ar", "48000", "-ac", "2",
    "-shortest", "-movflags", "+faststart",
    out_4k
])

# ==============================================================================
# GENERATE QA ARTIFACTS IN exports/qa/
# ==============================================================================
print(f"[assemble] Generating QA contact sheet & full-resolution PNG frame grabs in {qa_dir}")

# (a) 1-fps full-trailer storyboard contact sheet (60 frames = 6 cols x 10 rows @ 320x180 each = 1920x1800)
sheet_path = os.path.join(qa_dir, "storyboard_1fps_contact_sheet.png")
vf_sheet = (
    "fps=1,"
    "drawbox=x=0:y=0:w=220:h=52:color=black@0.78:t=fill,"
    "drawtext=text='%{pts\\:hms}':x=10:y=10:fontsize=30:fontcolor=yellow,"
    "scale=320:180:flags=lanczos,"
    "tile=6x10"
)
subprocess.check_call([
    "ffmpeg", "-y", "-v", "error", "-i", out_1080,
    "-vf", vf_sheet, "-frames:v", "1", sheet_path
])

# (b) Full-resolution 1920x1080 PNG frame grabs for every mandatory QA checkpoint
grabs = [
    ("01_title_card_1_light_is_safety.png", 365),          # 00:06.08s — Card 1 full hold
    ("02_title_card_2_consume_wear.png", 815),             # 00:13.58s — Card 2 both lines locked
    ("03_title_card_3_light_dies_wakes.png", 1415),        # 00:23.58s — Card 3 "...IT WAKES." locked
    ("04a_snapcut_before_light_f1559.png", 1559),          # 00:25.983s — Frame immediately BEFORE Light->XDim snap
    ("04b_snapcut_after_xdim_f1560.png", 1560),            # 00:26.000s — Exact frame AFTER Light->XDim snap
    ("05_bird_boss_climax_frame.png", 2270),               # 00:37.833s — Bird Boss crimson sonic shockwave reveal
    ("05b_bird_boss_burst_clash.png", 2595),               # 00:43.250s — Bird Boss crimson energy burst clash
    ("06_endcard_the_lost_husk_steam.png", 3180),          # 00:53.000s — Full Studio End-Card + Steam CTA lockup
    ("07_post_title_stinger_peak.png", 3535),              # 00:58.917s — Post-title stinger peak monochrome ambush
]
for fname, fidx in grabs:
    out_png = os.path.join(qa_dir, fname)
    subprocess.check_call([
        "ffmpeg", "-y", "-v", "error", "-i", out_1080,
        "-vf", f"select=eq(n\\,{fidx})",
        "-frames:v", "1", out_png
    ])

# Also create a side-by-side comparison PNG of snap-cut before/after for instant visual alignment verification
snap_compare = os.path.join(qa_dir, "04_snapcut_before_after_compare.png")
subprocess.check_call([
    "ffmpeg", "-y", "-v", "error",
    "-i", os.path.join(qa_dir, "04a_snapcut_before_light_f1559.png"),
    "-i", os.path.join(qa_dir, "04b_snapcut_after_xdim_f1560.png"),
    "-filter_complex",
    "[0:v]drawbox=x=0:y=0:w=580:h=56:color=black@0.8:t=fill,drawtext=text='BEFORE SNAP (f1559 / Light)':x=16:y=12:fontsize=32:fontcolor=cyan[l];"
    "[1:v]drawbox=x=0:y=0:w=620:h=56:color=black@0.8:t=fill,drawtext=text='AFTER SNAP (f1560 / X-Dimension)':x=16:y=12:fontsize=32:fontcolor=white[r];"
    "[l][r]hstack=inputs=2,scale=1920:540[out]",
    "-map", "[out]", snap_compare
])

print("[assemble] ALL EXPORTS & QA ARTIFACTS COMPLETE!")
PY
