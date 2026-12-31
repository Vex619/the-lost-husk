#!/usr/bin/env bash
set -euo pipefail

PROJECT_DIR="/home/dharmishthantal/the-lost-husk"
PROJ_4K="/var/tmp/tlh_4k_proj"
TMP_DIR="/tmp/tlh_4k_trailer"
MEDIA_DIR="/var/tmp/tlh_4k_trailer"
CLIP_DIR="${MEDIA_DIR}/clips"
LOG_DIR="${MEDIA_DIR}/logs"
OUT_DIR="${PROJECT_DIR}/build/trailer"
OUT_MP4="${OUT_DIR}/the_lost_husk_trailer.mp4"
OUT_MP4_TMP="${OUT_DIR}/.the_lost_husk_trailer.tmp.mp4"
GODOT="/usr/bin/godot"
WARMUP=12
EXPECTED_TOTAL_KEEP=6240
MIN_TMP_MB=2048

cleanup() {
  rm -rf "${PROJ_4K}" "${OUT_MP4_TMP}"
}
trap cleanup EXIT

cd "${PROJECT_DIR}"
mkdir -p "${TMP_DIR}" "${MEDIA_DIR}" "${CLIP_DIR}" "${LOG_DIR}" "${OUT_DIR}"

# Exact 20-clip spec matching tools/trailer/record_trailer_clip.gd (sum = 6240 frames = 104.000s @ 60fps)
CLIPS=(
  "shot_01_cold_open:240"
  "shot_02_r1_wake:360"
  "shot_03_rsci_encounter:360"
  "shot_04_p2_dark_stalk:300"
  "shot_05_world_map:300"
  "shot_06_p10_pulse_rat:360"
  "shot_07_p5_bat_ascent:240"
  "shot_08_p11_prison:240"
  "shot_09_p16_lake:120"
  "shot_10_p19_forest:120"
  "shot_11_p22_ice:120"
  "shot_12_p25_bloodmoon:240"
  "shot_13_r16_matriarch:360"
  "shot_14_r15_ratking:360"
  "shot_15_r12_watch_scream:420"
  "shot_16_r12_sever_p2:540"
  "shot_17_p13_funeral:300"
  "shot_18_r17_truth:180"
  "shot_19_title_slam:480"
  "shot_20_mist_coda:600"
)

sum_keep=0
for entry in "${CLIPS[@]}"; do
  sum_keep=$((sum_keep + ${entry##*:}))
done
if [[ "${sum_keep}" -ne "${EXPECTED_TOTAL_KEEP}" ]]; then
  echo "ERROR: clip keep sum ${sum_keep} != ${EXPECTED_TOTAL_KEEP}" >&2
  exit 1
fi

verify_mkv() {
  local mkv="$1"
  local expected="$2"
  local info w h nf
  info="$(ffprobe -v error -count_packets -select_streams v:0 \
    -show_entries stream=width,height,nb_read_packets \
    -of csv=p=0 "${mkv}" | tr -d '\r')"
  IFS=',' read -r w h nf <<< "${info}"
  if [[ "${w}" != "3840" || "${h}" != "2160" || "${nf}" != "${expected}" ]]; then
    echo "ERROR: mkv check failed for ${mkv}: got width=${w} height=${h} frames=${nf}, expected 3840x2160x${expected}" >&2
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

# Build temporary symlinked project with 3840x2160 window override only (zero repo mutation)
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

# Verify SDF shader & recorder script compile cleanly before long capture
SHADER_CHECK_GD="${TMP_DIR}/check_trailer_preflight.gd"
cat <<'EOF' > "${SHADER_CHECK_GD}"
extends SceneTree
func _init() -> void:
	var s := load("res://tools/trailer/trailer_sdf_card.gdshader") as Shader
	var n := s.get_shader_uniform_list().size() if s != null else 0
	var ok := s != null and n >= 12
	print("TRAILER_PREFLIGHT_OK shader=", ok, " uniforms=", n)
	quit(0 if ok else 1)
EOF
"${GODOT}" --headless --path "${PROJECT_DIR}" --script "${SHADER_CHECK_GD}"
rm -f "${SHADER_CHECK_GD}"

# Restore audio/subtitle inputs from disk-backed audio_bak if /tmp was wiped
if [[ -d "${MEDIA_DIR}/audio_bak" ]]; then
  for req_name in score_master.wav narration_manifest.json subtitles.ass; do
    if [[ ! -s "${TMP_DIR}/${req_name}" && -s "${MEDIA_DIR}/audio_bak/${req_name}" ]]; then
      cp -a "${MEDIA_DIR}/audio_bak/${req_name}" "${TMP_DIR}/${req_name}"
    fi
  done
  if [[ ! -d "${TMP_DIR}/voice" && -d "${MEDIA_DIR}/audio_bak/voice" ]]; then
    cp -a "${MEDIA_DIR}/audio_bak/voice" "${TMP_DIR}/voice"
  fi
fi

# Confirm required audio & subtitle inputs exist
for req in "${TMP_DIR}/score_master.wav" "${TMP_DIR}/narration_manifest.json" "${TMP_DIR}/subtitles.ass"; do
  if [[ ! -s "${req}" ]]; then
    echo "ERROR: missing required input ${req}" >&2
    exit 1
  fi
done

# 1. Sequential laptop-friendly 4K60 clip capture -> trim warmup -> CRF 10 MKV -> delete AVI
CONCAT_TXT="${MEDIA_DIR}/concat.txt"
: > "${CONCAT_TXT}"

for entry in "${CLIPS[@]}"; do
  name="${entry%%:*}"
  keep="${entry##*:}"
  end_f=$((WARMUP + keep))
  avi="${MEDIA_DIR}/${name}.avi"
  mkv="${CLIP_DIR}/${name}.mkv"
  log="${LOG_DIR}/${name}.log"

  printf "file '%s'\n" "${mkv}" >> "${CONCAT_TXT}"

  if [[ "${REUSE_EXISTING:-0}" == "1" && -s "${mkv}" ]]; then
    if verify_mkv "${mkv}" "${keep}"; then
      echo "[trailer] reusing verified ${name}.mkv (${keep} frames)"
      continue
    else
      echo "[trailer] existing ${name}.mkv invalid; re-recording..."
      rm -f "${mkv}"
    fi
  fi

  check_tmp_free
  rm -f "${avi}" "${mkv}" "${log}"
  echo "[trailer] recording ${name} (keep=${keep}, end_f=${end_f})..."
  "${GODOT}" --path "${PROJ_4K}" --rendering-driver vulkan \
    --fixed-fps 60 --disable-vsync --audio-driver Dummy \
    --write-movie "${avi}" \
    --script res://tools/trailer/record_trailer_clip.gd \
    -- "--clip=${name}" 2>&1 | tee "${log}"

  if [[ ! -s "${avi}" ]]; then
    echo "ERROR: missing or empty AVI ${avi}" >&2
    exit 1
  fi
  if ! grep -q "TRAILER_CLIP_OK clip=${name} frames=${end_f} keep=${keep}" "${log}"; then
    echo "ERROR: ${name} did not report exact TRAILER_CLIP_OK frames=${end_f} keep=${keep}" >&2
    exit 1
  fi

  echo "[trailer] transcoding ${name} -> ${name}.mkv (trim ${WARMUP}..${end_f})..."
  ffmpeg -hide_banner -loglevel warning -y \
    -threads 0 -i "${avi}" \
    -vf "trim=start_frame=${WARMUP}:end_frame=${end_f},setpts=PTS-STARTPTS,fps=60,scale=3840:2160:flags=neighbor:in_range=pc:out_range=tv,setsar=1" \
    -c:v libx264 -crf 10 -preset ultrafast -threads 0 \
    -pix_fmt yuv420p -color_range tv -an \
    "${mkv}"

  verify_mkv "${mkv}" "${keep}"
  rm -f "${avi}"
  echo "[trailer] verified ${name}.mkv ($(du -h "${mkv}" | awk '{print $1}'))"
done

# 2. Build 4-bus 104.000s audio master & trailer_cues.json
echo "[trailer] mixing 4-bus audio master..."
python3 "${PROJECT_DIR}/tools/trailer/mix_trailer_audio.py"

# 3. 2-pass loudnorm measurement (I=-14, TP=-1.6, LRA=11) with post-limiter for AAC true-peak safety
echo "[trailer] loudnorm pass 1 (measure)..."
LN_JSON="$(ffmpeg -hide_banner -nostats -threads 0 \
  -i "${TMP_DIR}/trailer_master_audio.wav" \
  -af "loudnorm=I=-14:TP=-1.6:LRA=11:print_format=json" \
  -f null - 2>&1)"
LN_FILTER="$(LN_JSON="${LN_JSON}" python3 - <<'PY'
import json, os, re
txt = os.environ["LN_JSON"]
m = re.search(r'\{\s*"input_i"[\s\S]*?\}', txt)
if not m:
    raise SystemExit("ERROR: loudnorm pass 1 JSON not found:\n" + txt)
d = json.loads(m.group(0))
print(
    f"loudnorm=I=-14:TP=-1.6:LRA=11:linear=true:"
    f"measured_I={d['input_i']}:measured_TP={d['input_tp']}:"
    f"measured_LRA={d['input_lra']}:measured_thresh={d['input_thresh']}:"
    f"offset={d['target_offset']},aresample=48000,"
    f"alimiter=limit=-1.3dB:attack=2:release=40:level=disabled,"
    f"atrim=0:104.0,asetpts=PTS-STARTPTS"
)
PY
)"
echo "[trailer] loudnorm pass 2 filter: ${LN_FILTER}"

# 4. Pre-apply loudnorm pass 2 to WAV (avoids FFmpeg 9.0.3 -shortest + loudnorm 9GB+ RAM spike),
#    then concat 20 MKVs (shot_18 already fades to black), burn 4K ASS subtitles, encode MP4.
NORM_WAV="${MEDIA_DIR}/trailer_master_audio_norm.wav"
echo "[trailer] loudnorm pass 2 -> ${NORM_WAV}..."
ffmpeg -hide_banner -loglevel warning -y \
  -i "${TMP_DIR}/trailer_master_audio.wav" \
  -af "${LN_FILTER}" \
  -c:a pcm_s16le -ar 48000 -ac 2 \
  "${NORM_WAV}"

echo "[trailer] encoding final 4K60 MP4..."
ffmpeg -hide_banner -loglevel warning -y \
  -threads 0 -f concat -safe 0 -i "${CONCAT_TXT}" \
  -i "${NORM_WAV}" \
  -vf "ass=${TMP_DIR}/subtitles.ass,format=yuv420p" \
  -t 104.0 \
  -c:v libx264 -profile:v high -level:v 5.2 -crf 15 -preset medium \
  -x264-params "aq-mode=3:aq-strength=0.9:deblock=-1,-1:rc-lookahead=40:ref=4:threads=0" \
  -pix_fmt yuv420p -color_range tv -r 60 \
  -c:a aac -b:a 320k -ar 48000 -ac 2 \
  -movflags +faststart \
  "${OUT_MP4_TMP}"

mv -f "${OUT_MP4_TMP}" "${OUT_MP4}"
echo "TRAILER_BUILD_OK=${OUT_MP4}"
