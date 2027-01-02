#!/usr/bin/env bash
set -euo pipefail

PROJECT_DIR="$HOME/the-lost-husk"
TRAILER_DIR="$PROJECT_DIR/trailer"
CONFIG_JSON="$TRAILER_DIR/capture_config.json"
TAKES_DIR="$TRAILER_DIR/takes/v2"
BATCH_OUT="$TRAILER_DIR/renders/v2_batch"
CAPTURE_SHOT="$HOME/.gemini/antigravity/skills/godot-trailer-capture/scripts/capture_shot.sh"
VERIFY_TAKE="$TRAILER_DIR/scripts/verify_take.sh"

mkdir -p "$BATCH_OUT"

# Refresh take manifests/replays/cams if generator exists
if [[ -f "$TRAILER_DIR/scripts/generate_v2_specs.py" ]]; then
  python3 "$TRAILER_DIR/scripts/generate_v2_specs.py"
fi

# Optional filter: pass take_id(s) as arguments to shoot/re-shoot specific takes
FILTER_TAKES=("$@")

mapfile -t ALL_TAKES < <(python3 - "$TAKES_DIR/_index.json" <<'PY'
import json, sys
data = json.load(open(sys.argv[1]))
for t in data["takes"]:
    print(f"{t['take_id']}\t{t['spec_path']}")
PY
)

should_run() {
  local tid="$1"
  if [[ ${#FILTER_TAKES[@]} -eq 0 ]]; then
    return 0
  fi
  for f in "${FILTER_TAKES[@]}"; do
    if [[ "$f" == "$tid" ]]; then
      return 0
    fi
  done
  return 1
}

render_one_take() {
  local tid="$1"
  local spec_path="$2"
  local out_dir="$BATCH_OUT/$tid"
  mkdir -p "$out_dir"

  read -r scene fps frames res seed dim cam_mode cam_spec replay dur_sec < <(python3 - "$spec_path" <<'PY'
import json, sys
d = json.load(open(sys.argv[1]))
print(
    d["scene"],
    d.get("fps", 60),
    d["frames"],
    d.get("resolution", "1920x1080"),
    d.get("seed", 1337),
    d.get("dimension", "light"),
    d.get("cam_mode", "dolly"),
    d.get("cam_spec", ""),
    d.get("replay", "") or "-",
    d["duration_sec"],
)
PY
  )

  local -a args=(
    --project "$PROJECT_DIR"
    --shot "$tid"
    --out "$out_dir"
    --fps "$fps"
    --frames "$frames"
    --res "$res"
    --scene "$scene"
    --hide-hud
    --dimension "$dim"
    --cam-mode "$cam_mode"
    --cam-spec "$cam_spec"
    --seed "$seed"
    --godot "$TRAILER_DIR/scripts/godot_x11.sh"
    --keep-avi
  )
  if [[ "$replay" != "-" && -n "$replay" ]]; then
    args+=(--play-replay "$replay")
  fi

  echo "=================================================================="
  echo "[render_v2_batch] Shooting $tid ($scene | ${res} @ ${fps}fps | ${frames}f | dim=${dim})"
  echo "=================================================================="
  TRAILER_CAPTURE_CONFIG="$CONFIG_JSON" TRAILER_TAKE_SPEC="$spec_path" "$CAPTURE_SHOT" "${args[@]}"

  local raw_avi="$out_dir/${tid}_raw.avi"
  local clean_mp4="$out_dir/video_clean.mp4"
  local full_wav="$out_dir/full.wav"
  local sfx_wav="$out_dir/sfx.wav"
  local amb_wav="$out_dir/ambience.wav"
  local sheet_png="$out_dir/contact_sheet.png"

  # 1. Build clean frame-0-aligned 48kHz 24-bit BGM-free stems (ambience.wav, sfx.wav, full.wav)
  python3 - "$out_dir" "$tid" "$dur_sec" "$full_wav" "$sfx_wav" "$amb_wav" <<'PY'
import os, re, subprocess, sys

out_dir, tid, dur_s, full_wav, sfx_wav, amb_wav = sys.argv[1:7]
dur = float(dur_s)

def stem_path(slug):
    p = os.path.join(out_dir, f"{tid}_stem_{slug}.wav")
    return p if os.path.isfile(p) and os.path.getsize(p) > 44 else None

def volumedetect(path):
    p = subprocess.run(["ffmpeg", "-v", "info", "-i", path, "-af", "volumedetect", "-f", "null", "-"],
                       capture_output=True, text=True)
    mean_db = max_db = None
    for ln in p.stderr.splitlines():
        m1 = re.search(r"mean_volume:\s*([-\d.]+)\s*dB", ln)
        if m1: mean_db = float(m1.group(1))
        m2 = re.search(r"max_volume:\s*([-\d.]+)\s*dB", ln)
        if m2: max_db = float(m2.group(1))
    return mean_db, max_db

def build_clean_wav(inputs, out_path):
    valid = [p for p in inputs if p]
    if not valid:
        subprocess.check_call([
            "ffmpeg", "-y", "-v", "error", "-f", "lavfi", "-i", "anullsrc=r=48000:cl=stereo",
            "-t", f"{dur:.6f}", "-c:a", "pcm_s24le", "-ar", "48000", out_path
        ])
        return
    tmp_path = out_path + ".tmp.wav"
    if len(valid) == 1:
        subprocess.check_call([
            "ffmpeg", "-y", "-v", "error", "-i", valid[0],
            "-af", f"aresample=48000,apad,atrim=0:{dur:.6f}",
            "-c:a", "pcm_s24le", "-ar", "48000", "-ac", "2", tmp_path
        ])
    else:
        cmd = ["ffmpeg", "-y", "-v", "error"]
        for inp in valid:
            cmd += ["-i", inp]
        n = len(valid)
        # Sum without attenuation (normalize=0) so stems keep authentic game balance, then ceiling-limit if needed
        flt = "".join(f"[{i}:a]aresample=48000,aformat=channel_layouts=stereo,apad,atrim=0:{dur:.6f}[s{i}];" for i in range(n))
        flt += "".join(f"[s{i}]" for i in range(n)) + f"amix=inputs={n}:duration=longest:dropout_transition=0:normalize=0[out]"
        cmd += ["-filter_complex", flt, "-map", "[out]", "-c:a", "pcm_s24le", "-ar", "48000", "-ac", "2", tmp_path]
        subprocess.check_call(cmd)

    # Guarantee peak <= -1.0 dB (zero clipping) without altering quiet stems
    _, max_db = volumedetect(tmp_path)
    if max_db is not None and max_db > -1.0:
        gain_db = -1.2 - max_db
        subprocess.check_call([
            "ffmpeg", "-y", "-v", "error", "-i", tmp_path,
            "-af", f"volume={gain_db:.2f}dB",
            "-c:a", "pcm_s24le", "-ar", "48000", "-ac", "2", out_path
        ])
        os.remove(tmp_path)
    else:
        os.replace(tmp_path, out_path)

# Strictly BGM-free stem routing (Moments, UI, World excluded!)
sfx_inputs = [stem_path(s) for s in ["sfx", "heartsub", "psycho", "voices"]]
amb_inputs = [stem_path("ambience")]
build_clean_wav(sfx_inputs, sfx_wav)
build_clean_wav(amb_inputs, amb_wav)
# full.wav = clean BGM-free reference mix (sfx + ambience) aligned identically to frame 0
build_clean_wav([sfx_wav, amb_wav], full_wav)
PY

  # 2. Single-generation CRF 14 master video encode directly from raw AVI + clean full.wav audio
  ffmpeg -y -v error -i "$raw_avi" -i "$full_wav" \
    -map 0:v:0 -map 1:a:0 \
    -vf "scale=1920:1080:flags=lanczos:out_color_matrix=bt709:out_range=tv,format=yuv420p" \
    -r "$fps" -frames:v "$frames" \
    -c:v libx264 -crf 14 -preset slow -pix_fmt yuv420p \
    -color_range tv -colorspace bt709 -color_primaries bt709 -color_trc bt709 \
    -movflags +faststart \
    -c:a aac -b:a 320k -ar 48000 \
    "$clean_mp4"

  # 3. Generate timestamped 4x2 contact sheet (8 evenly spaced frames across the take)
  python3 - "$clean_mp4" "$sheet_png" "$tid" "$frames" "$fps" <<'PY'
import os, subprocess, sys, tempfile

mp4, out_png, tid, frames_s, fps_s = sys.argv[1:6]
frames = int(frames_s)
fps = int(fps_s)
# 8 sample indices across 0..frames-1 (skip very last frame edge if needed)
indices = [int(round(i * (frames - 2) / 7.0)) for i in range(8)]

with tempfile.TemporaryDirectory() as td:
    tiles = []
    for k, fidx in enumerate(indices):
        ts = fidx / float(fps)
        tile = os.path.join(td, f"tile_{k:02d}.png")
        label = f"{tid} | f{fidx:03d} ({ts:.2f}s)".replace(":", "\\:")
        subprocess.check_call([
            "ffmpeg", "-y", "-v", "error", "-i", mp4,
            "-vf", (
                f"select=eq(n\\,{fidx}),scale=480:270,"
                f"drawbox=x=0:y=0:w=480:h=24:color=black@0.72:t=fill,"
                f"drawtext=text='{label}':x=8:y=5:fontsize=14:fontcolor=white"
            ),
            "-vframes", "1", tile
        ])
        tiles.append(tile)
    cmd = ["ffmpeg", "-y", "-v", "error"]
    for t in tiles:
        cmd += ["-i", t]
    cmd += [
        "-filter_complex",
        "[0:v][1:v][2:v][3:v]hstack=inputs=4[top];[4:v][5:v][6:v][7:v]hstack=inputs=4[bot];[top][bot]vstack=inputs=2[out]",
        "-map", "[out]", out_png
    ]
    subprocess.check_call(cmd)
PY

  # 4. Keep clean midframe.png and immediately purge raw AVI + intermediate capture_shot artifacts
  if [[ -f "$out_dir/${tid}_midframe.png" ]]; then
    mv -f "$out_dir/${tid}_midframe.png" "$out_dir/midframe.png"
  fi
  rm -f "$raw_avi" "$out_dir/${tid}.mp4" "$out_dir/${tid}_master.wav" "$out_dir/${tid}_stem_"*.wav

  # 5. Run verify_take.sh (both sfx.wav and ambience.wav must be active & clean on all 13 takes)
  "$VERIFY_TAKE" "$out_dir" "$frames" 1 1
}

for line in "${ALL_TAKES[@]}"; do
  IFS=$'\t' read -r tid spec_path <<< "$line"
  if should_run "$tid"; then
    render_one_take "$tid" "$spec_path"
  fi
done

# Assemble master manifest, master_contact_sheet.png, and BATCH_REPORT.md whenever all takes exist
python3 - "$TAKES_DIR/_index.json" "$BATCH_OUT" "$TRAILER_DIR/v2_capture_manifest.json" <<'PY'
import json, os, re, subprocess, sys, tempfile

index_path, batch_out, mirror_manifest = sys.argv[1:4]
idx = json.load(open(index_path))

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

entries = []
for item in idx["takes"]:
    tid = item["take_id"]
    spec = json.load(open(item["spec_path"]))
    tdir = os.path.join(batch_out, tid)
    mp4 = os.path.join(tdir, "video_clean.mp4")
    if not os.path.isfile(mp4):
        continue
    vp = ffprobe_json(mp4)
    vs = next((s for s in vp.get("streams", []) if s.get("codec_type") == "video"), {})
    nb_frames = int(vs.get("nb_read_frames") or vs.get("nb_frames") or 0)
    full_wav = os.path.join(tdir, "full.wav")
    sfx_wav = os.path.join(tdir, "sfx.wav")
    amb_wav = os.path.join(tdir, "ambience.wav")
    sheet = os.path.join(tdir, "contact_sheet.png")
    f_mean, f_max = volumedetect(full_wav)
    s_mean, s_max = volumedetect(sfx_wav)
    a_mean, a_max = volumedetect(amb_wav)

    entry = {
        "take_id": tid,
        "slot_alias": spec["slot_alias"],
        "act": spec["act"],
        "scene": spec["scene"],
        "dimension": spec["dimension"],
        "description": spec["description"],
        "duration_sec": spec["duration_sec"],
        "expected_frames": spec["frames"],
        "actual_frames": nb_frames,
        "resolution": f"{vs.get('width', 0)}x{vs.get('height', 0)}",
        "r_frame_rate": vs.get("r_frame_rate", ""),
        "pix_fmt": vs.get("pix_fmt", ""),
        "action_apex_sec": spec["action_apex_sec"],
        "video_clean_mp4": mp4,
        "full_wav": full_wav,
        "sfx_wav": sfx_wav,
        "ambience_wav": amb_wav,
        "contact_sheet_png": sheet,
        "audio_stats": {
            "full": {"mean_db": f_mean, "max_db": f_max},
            "sfx": {"mean_db": s_mean, "max_db": s_max},
            "ambience": {"mean_db": a_mean, "max_db": a_max},
        },
    }
    with open(os.path.join(tdir, "take_meta.json"), "w", encoding="utf-8") as tfh:
        json.dump(entry, tfh, indent=2)
        tfh.write("\n")
    entries.append(entry)

manifest = {
    "version": 2,
    "project": "the-lost-husk",
    "stage": "Stage 1 - Raw Rushes & Separated BGM-Free Audio Stems",
    "take_count": len(entries),
    "takes": entries,
}

rushes_manifest = os.path.join(batch_out, "v2_rushes_manifest.json")
for mp in [rushes_manifest, mirror_manifest]:
    with open(mp, "w", encoding="utf-8") as fh:
        json.dump(manifest, fh, indent=2)
        fh.write("\n")

# Build master_contact_sheet.png from apex frames of every completed take
if entries:
    master_png = os.path.join(batch_out, "master_contact_sheet.png")
    with tempfile.TemporaryDirectory() as td:
        tiles = []
        for k, e in enumerate(entries):
            apex_f = min(max(0, int(round(e["action_apex_sec"] * 60))), e["actual_frames"] - 1)
            tile = os.path.join(td, f"m_{k:02d}.png")
            lbl = f"{e['take_id']} | apex {e['action_apex_sec']:.2f}s ({e['dimension']})".replace(":", "\\:")
            subprocess.check_call([
                "ffmpeg", "-y", "-v", "error", "-i", e["video_clean_mp4"],
                "-vf", (
                    f"select=eq(n\\,{apex_f}),scale=480:270,"
                    f"drawbox=x=0:y=0:w=480:h=24:color=black@0.75:t=fill,"
                    f"drawtext=text='{lbl}':x=8:y=5:fontsize=14:fontcolor=white"
                ),
                "-vframes", "1", tile
            ])
            tiles.append(tile)
        cols = 4
        rows = (len(tiles) + cols - 1) // cols
        while len(tiles) < rows * cols:
            blank = os.path.join(td, f"blank_{len(tiles)}.png")
            subprocess.check_call([
                "ffmpeg", "-y", "-v", "error", "-f", "lavfi", "-i", "color=c=black:s=480x270",
                "-vframes", "1", blank
            ])
            tiles.append(blank)
        cmd = ["ffmpeg", "-y", "-v", "error"]
        for t in tiles:
            cmd += ["-i", t]
        parts = []
        for r in range(rows):
            row_in = "".join(f"[{r*cols+c}:v]" for c in range(cols))
            parts.append(f"{row_in}hstack=inputs={cols}[r{r}]")
        v_in = "".join(f"[r{r}]" for r in range(rows))
        parts.append(f"{v_in}vstack=inputs={rows}[out]" if rows > 1 else "[r0]copy[out]")
        cmd += ["-filter_complex", ";".join(parts), "-map", "[out]", master_png]
        subprocess.check_call(cmd)

# Write BATCH_REPORT.md
report_lines = [
    "# The Lost Husk — v2 Director's Cut Rushes & Audio Stem Batch Report",
    "",
    f"- **Total Captured Takes:** {len(entries)} / {len(idx['takes'])}",
    "- **Video Standard:** `1920x1080`, `60/1 fps`, `H.264 (libx264) CRF 14`, `yuv420p`, `bt709`",
    "- **Audio Stem Standard:** `48 kHz / 24-bit PCM WAV`, frame-0 aligned, BGM/Moments/UI buses muted (`sfx.wav` = SFX+HeartSub+Psycho+Voices, `ambience.wav` = Ambience)",
    "",
    "| Take ID | Slot Alias | Scene | Dim | Frames | Apex (s) | SFX Mean / Peak (dB) | Amb Mean / Peak (dB) |",
    "|---|---|---|---|---:|---:|---:|---:|",
]
for e in entries:
    s = e["audio_stats"]["sfx"]
    a = e["audio_stats"]["ambience"]
    report_lines.append(
        f"| `{e['take_id']}` | `{e['slot_alias']}` | `{os.path.basename(e['scene'])}` | `{e['dimension']}` "
        f"| `{e['actual_frames']}/{e['expected_frames']}` | `{e['action_apex_sec']:.2f}` "
        f"| `{s['mean_db']} / {s['max_db']}` | `{a['mean_db']} / {a['max_db']}` |"
    )
report_lines += [
    "",
    "## Stage 2 (Order #029) Handoff Notes",
    "- **Exact-Pose Snap-Cut Pair:** `t04a_snap_light` and `t04b_snap_xdim` share `P11.tscn`, `seed=4242`, `replay_t04_snapcut.json`, and `cam_t04_snapcut.json` for frame-exact Light <-> X-Dimension hard cuts.",
    "- **Master Contact Sheet:** `master_contact_sheet.png`",
    "- **Machine Manifests:** `v2_rushes_manifest.json` and `~/the-lost-husk/trailer/v2_capture_manifest.json`",
    "",
]
with open(os.path.join(batch_out, "BATCH_REPORT.md"), "w", encoding="utf-8") as rfh:
    rfh.write("\n".join(report_lines))

print(f"[render_v2_batch] Updated manifest ({len(entries)} takes), master_contact_sheet.png, and BATCH_REPORT.md")
PY
