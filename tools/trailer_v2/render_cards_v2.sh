#!/usr/bin/env bash
set -euo pipefail

PROJECT_DIR="/home/dharmishthantal/the-lost-husk"
BLUEPRINT="${PROJECT_DIR}/tools/trailer_v2/director_blueprint.json"
MEDIA_DIR="/var/tmp/tlh_trailer_v2"
PROJ_4K="${MEDIA_DIR}/proj_4k_cards"
CLIP_DIR="${MEDIA_DIR}/clips"
QA_DIR="${MEDIA_DIR}/qa_strips"
LOG_DIR="${MEDIA_DIR}/logs"
GODOT="/usr/bin/godot"
STATUS_TEXT="${TRAILER_STATUS:-COMING SOON}"

cleanup() {
  rm -rf "${PROJ_4K}"
}
trap cleanup EXIT

cd "${PROJECT_DIR}"
mkdir -p "${MEDIA_DIR}" "${CLIP_DIR}" "${QA_DIR}" "${LOG_DIR}"

WARMUP="$(python3 -c 'import json,sys; print(int(json.load(open(sys.argv[1]))["warmup_frames"]))' "${BLUEPRINT}")"

mapfile -t CARDS < <(python3 - "${BLUEPRINT}" "$@" <<'PY'
import json, sys
bp = json.load(open(sys.argv[1]))
wanted = set(sys.argv[2:])
for s in bp["shots"]:
    if s.get("kind") == "card":
        if not wanted or s["id"] in wanted:
            print(f"{s['id']}:{int(s['keep_frames'])}")
PY
)

if [[ "${#CARDS[@]}" -eq 0 ]]; then
  echo "ERROR: no card shots selected" >&2
  exit 1
fi

rm -rf "${PROJ_4K}"
mkdir -p "${PROJ_4K}"
for f in "${PROJECT_DIR}"/* "${PROJECT_DIR}/.godot"; do
  [[ -e "${f}" ]] || continue
  base="$(basename "${f}")"
  [[ "${base}" == "override.cfg" || "${base}" == "build" ]] && continue
  ln -s "${f}" "${PROJ_4K}/${base}"
done
cat <<'EOF' > "${PROJ_4K}/override.cfg"
[display]
window/size/viewport_width=3840
window/size/viewport_height=2160
window/size/window_width_override=3840
window/size/window_height_override=2160
window/stretch/mode="canvas_items"
window/stretch/aspect="keep"
EOF

verify_mkv() {
  local mkv="$1"
  local expected="$2"
  local info w h rfps nf
  info="$(ffprobe -v error -count_packets -select_streams v:0 \
    -show_entries stream=width,height,r_frame_rate,nb_read_packets \
    -of csv=p=0 "${mkv}" | tr -d '\r')"
  IFS=',' read -r w h rfps nf <<< "${info}"
  if [[ "${w}" != "3840" || "${h}" != "2160" || "${nf}" != "${expected}" || "${rfps}" != "60/1" ]]; then
    echo "ERROR: card mkv verify failed for ${mkv}: got ${w}x${h} fps=${rfps} frames=${nf}, expected 3840x2160 fps=60/1 frames=${expected}" >&2
    return 1
  fi
}

for entry in "${CARDS[@]}"; do
  name="${entry%%:*}"
  keep="${entry##*:}"
  end_f=$((WARMUP + keep))
  avi="${MEDIA_DIR}/${name}.avi"
  mkv="${CLIP_DIR}/${name}.mkv"
  qa="${QA_DIR}/${name}.png"
  log="${LOG_DIR}/${name}.log"

  rm -f "${avi}" "${mkv}" "${qa}" "${log}"
  echo "[cards_v2] rendering ${name} (keep=${keep}, status='${STATUS_TEXT}')..."
  "${GODOT}" --path "${PROJ_4K}" --rendering-driver vulkan \
    --fixed-fps 60 --disable-vsync --audio-driver Dummy \
    --write-movie "${avi}" \
    --script res://tools/trailer_v2/render_cards_v2.gd \
    -- "--clip=${name}" "--status=${STATUS_TEXT}" 2>&1 | tee "${log}"

  if grep -q "SCRIPT ERROR:" "${log}"; then
    echo "ERROR: ${name} logged SCRIPT ERROR; inspect ${log}" >&2
    exit 1
  fi
  if ! grep -q "CARD_V2_OK clip=${name} frames=${end_f} keep=${keep}" "${log}"; then
    echo "ERROR: ${name} missing CARD_V2_OK frames=${end_f} keep=${keep}" >&2
    exit 1
  fi

  ffmpeg -hide_banner -loglevel warning -y \
    -threads 0 -i "${avi}" \
    -vf "trim=start_frame=${WARMUP}:end_frame=${end_f},setpts=PTS-STARTPTS,fps=60,scale=3840:2160:flags=neighbor:in_range=pc:out_range=tv,setsar=1" \
    -c:v libx264 -crf 10 -preset ultrafast -threads 0 \
    -pix_fmt yuv420p -color_range tv -an \
    "${mkv}"

  verify_mkv "${mkv}" "${keep}"
  rm -f "${avi}"

  # Build 2x2 labeled contact strip for visual QA inspection
  python3 - "${mkv}" "${keep}" "${qa}" "${name}" <<'PY'
import subprocess, sys, os
mkv, keep_s, out_png, name = sys.argv[1], sys.argv[2], sys.argv[3], sys.argv[4]
keep = int(keep_s)
if keep >= 400:
    idxs = [6, 26, 180, 340]
elif keep == 120 and "when_light" in name:
    idxs = [15, 58, 62, 100]
elif keep == 90:
    idxs = [10, 40, 48, 76]
else:
    idxs = [12, 42, 76, 100]
expr = "+".join(f"eq(n\\,{i})" for i in idxs)
vf = (
    f"select='{expr}',setpts=N/FRAME_RATE/TB,"
    f"scale=960:540:flags=lanczos,"
    f"drawbox=x=0:y=0:w=iw:h=28:color=black@0.72:t=fill,"
    f"drawtext=text='{name} | frame %{{frame_num}}':x=10:y=7:fontsize=16:fontcolor=white:expansion=normal,"
    f"tile=2x2:padding=4:margin=4:color=0x111111"
)
# Simpler explicit frame labels via separate extracts to show exact source frame index
tmp_files = []
for k, idx in enumerate(idxs):
    tp = f"/var/tmp/tlh_trailer_v2/_card_qa_{k}.png"
    tmp_files.append(tp)
    subprocess.run([
        "ffmpeg", "-hide_banner", "-loglevel", "error", "-y", "-i", mkv,
        "-vf", f"select='eq(n\\,{idx})',scale=960:540:flags=lanczos,"
               f"drawbox=x=0:y=0:w=iw:h=28:color=black@0.72:t=fill,"
               f"drawtext=text='{name}  f={idx}/{keep-1} ({idx/60.0:.2f}s)':x=10:y=6:fontsize=16:fontcolor=0xD8E4DE:expansion=none",
        "-frames:v", "1", tp
    ], check=True)
subprocess.run([
    "ffmpeg", "-hide_banner", "-loglevel", "error", "-y",
    "-i", tmp_files[0], "-i", tmp_files[1], "-i", tmp_files[2], "-i", tmp_files[3],
    "-filter_complex", "[0:v][1:v]hstack=inputs=2[top];[2:v][3:v]hstack=inputs=2[bot];[top][bot]vstack=inputs=2",
    out_png
], check=True)
for tp in tmp_files:
    if os.path.exists(tp):
        os.remove(tp)
print("CARD_QA_STRIP_OK", out_png)
PY
  echo "[cards_v2] verified ${name}.mkv ($(du -h "${mkv}" | awk '{print $1}'))"
done
echo "CARDS_V2_BATCH_OK count=${#CARDS[@]}"
