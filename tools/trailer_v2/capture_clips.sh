#!/usr/bin/env bash
set -euo pipefail

PROJECT_DIR="/home/dharmishthantal/the-lost-husk"
BLUEPRINT="${PROJECT_DIR}/tools/trailer_v2/director_blueprint.json"
MEDIA_DIR="/var/tmp/tlh_trailer_v2"
PROJ_4K="${MEDIA_DIR}/proj_4k"
CLIP_DIR="${MEDIA_DIR}/clips"
TELEMETRY_DIR="${MEDIA_DIR}/telemetry"
QA_DIR="${MEDIA_DIR}/qa_strips"
LOG_DIR="${MEDIA_DIR}/logs"
GODOT="/usr/bin/godot"
MIN_TMP_MB=2500

cleanup() {
  rm -rf "${PROJ_4K}"
}
trap cleanup EXIT

cd "${PROJECT_DIR}"
mkdir -p "${MEDIA_DIR}" "${CLIP_DIR}" "${TELEMETRY_DIR}" "${QA_DIR}" "${LOG_DIR}"

WARMUP="$(python3 -c 'import json,sys; print(int(json.load(open(sys.argv[1]))["warmup_frames"]))' "${BLUEPRINT}")"

# Read all gameplay (kind == "room") shots from director_blueprint.json; optional CLI args filter targets.
mapfile -t CLIPS < <(python3 - "${BLUEPRINT}" "$@" <<'PY'
import json, sys
bp = json.load(open(sys.argv[1]))
wanted = set(sys.argv[2:])
rooms = [s for s in bp["shots"] if s.get("kind") == "room"]
found = set()
for s in rooms:
    sid = s["id"]
    if not wanted or sid in wanted:
        print(f"{sid}:{int(s['keep_frames'])}")
        found.add(sid)
if wanted:
    missing = sorted(wanted - found)
    if missing:
        raise SystemExit(f"ERROR: unknown or non-room shot ID(s): {missing}")
PY
)

if [[ "${#CLIPS[@]}" -eq 0 ]]; then
  echo "ERROR: no clips selected for capture" >&2
  exit 1
fi

verify_mkv() {
  local mkv="$1"
  local expected="$2"
  local info w h rfps nf
  info="$(ffprobe -v error -count_packets -select_streams v:0 \
    -show_entries stream=width,height,r_frame_rate,nb_read_packets \
    -of csv=p=0 "${mkv}" | tr -d '\r')"
  IFS=',' read -r w h rfps nf <<< "${info}"
  if [[ "${w}" != "3840" || "${h}" != "2160" || "${nf}" != "${expected}" || "${rfps}" != "60/1" ]]; then
    echo "ERROR: mkv check failed for ${mkv}: got ${w}x${h} fps=${rfps} frames=${nf}, expected 3840x2160 fps=60/1 frames=${expected}" >&2
    return 1
  fi
  return 0
}

check_tmp_free() {
  local avail_mb
  avail_mb="$(df -Pm "${MEDIA_DIR}" | awk 'NR==2 {print $4}')"
  if [[ -z "${avail_mb}" || "${avail_mb}" -lt "${MIN_TMP_MB}" ]]; then
    echo "ERROR: ${MEDIA_DIR} has only ${avail_mb:-unknown} MiB free (< ${MIN_TMP_MB} MiB required)" >&2
    exit 1
  fi
}

# Build temporary symlinked project with 3840x2160 window override only (zero repo mutation).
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
window/size/window_width_override=3840
window/size/window_height_override=2160
window/stretch/aspect="keep"
EOF

for entry in "${CLIPS[@]}"; do
  name="${entry%%:*}"
  keep="${entry##*:}"
  end_f=$((WARMUP + keep))
  avi="${MEDIA_DIR}/${name}.avi"
  mkv="${CLIP_DIR}/${name}.mkv"
  tel="${TELEMETRY_DIR}/${name}.json"
  qa="${QA_DIR}/${name}.png"
  log="${LOG_DIR}/${name}.log"

  if [[ "${REUSE_EXISTING:-0}" == "1" && -s "${mkv}" && -s "${tel}" && -s "${qa}" ]]; then
    if verify_mkv "${mkv}" "${keep}"; then
      echo "[capture_v2] reusing verified ${name}.mkv (${keep}f)"
      continue
    fi
    rm -f "${mkv}"
  fi

  check_tmp_free
  rm -f "${avi}" "${mkv}" "${tel}" "${qa}" "${log}"
  echo "[capture_v2] recording ${name} (keep=${keep}, end_f=${end_f})..."
  "${GODOT}" --path "${PROJ_4K}" --rendering-driver vulkan \
    --fixed-fps 60 --disable-vsync --audio-driver Dummy \
    --write-movie "${avi}" \
    --script res://tools/trailer_v2/record_clip_v2.gd \
    -- "--clip=${name}" "--telemetry=${tel}" 2>&1 | tee "${log}"

  if [[ ! -s "${avi}" ]]; then
    echo "ERROR: missing or empty AVI ${avi}" >&2
    exit 1
  fi
  if [[ ! -s "${tel}" ]]; then
    echo "ERROR: missing telemetry JSON ${tel}" >&2
    exit 1
  fi
  if grep -q "SCRIPT ERROR:" "${log}"; then
    echo "ERROR: ${name} logged SCRIPT ERROR; inspect ${log}" >&2
    exit 1
  fi
  if ! grep -q "TRAILER_V2_CLIP_OK clip=${name} frames=${end_f} keep=${keep}" "${log}"; then
    echo "ERROR: ${name} did not report TRAILER_V2_CLIP_OK frames=${end_f} keep=${keep}" >&2
    exit 1
  fi

  echo "[capture_v2] transcoding ${name} -> ${name}.mkv (trim ${WARMUP}..${end_f})..."
  ffmpeg -hide_banner -loglevel warning -y \
    -threads 0 -i "${avi}" \
    -vf "trim=start_frame=${WARMUP}:end_frame=${end_f},setpts=PTS-STARTPTS,fps=60,scale=3840:2160:flags=neighbor:in_range=pc:out_range=tv,setsar=1" \
    -c:v libx264 -crf 10 -preset ultrafast -threads 0 \
    -pix_fmt yuv420p -color_range tv -an \
    "${mkv}"

  verify_mkv "${mkv}" "${keep}"
  rm -f "${avi}"
  python3 "${PROJECT_DIR}/tools/trailer_v2/make_qa_strip.py" "${mkv}" "${tel}" "${qa}"
  echo "[capture_v2] verified ${name}.mkv ($(du -h "${mkv}" | awk '{print $1}'))"
done
echo "CAPTURE_V2_BATCH_OK count=${#CLIPS[@]}"
