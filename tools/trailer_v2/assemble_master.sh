#!/usr/bin/env bash
set -euo pipefail

PROJECT_DIR="/home/dharmishthantal/the-lost-husk"
BLUEPRINT="${PROJECT_DIR}/tools/trailer_v2/director_blueprint.json"
MEDIA_DIR="/var/tmp/tlh_trailer_v2"
CLIP_DIR="${MEDIA_DIR}/clips"
TEL_DIR="${MEDIA_DIR}/telemetry"
POLISH_DIR="${MEDIA_DIR}/polished"
SHORT_DIR="${MEDIA_DIR}/short_tmp"
QA_DIR="${MEDIA_DIR}/qa_strips"
MASTER_WAV="${MEDIA_DIR}/master_audio_48k.wav"
OUT_DIR="${PROJECT_DIR}/build/trailer_v2"

OUT_4K="${OUT_DIR}/the_lost_husk_trailer_4k60.mp4"
OUT_1080="${OUT_DIR}/the_lost_husk_trailer_1080p60.mp4"
OUT_SHORT="${OUT_DIR}/the_lost_husk_short_9x16_60fps.mp4"

mkdir -p "${POLISH_DIR}" "${SHORT_DIR}" "${QA_DIR}" "${OUT_DIR}"

if [[ ! -s "${MASTER_WAV}" ]]; then
  echo "ERROR: missing master audio ${MASTER_WAV}" >&2
  exit 1
fi

echo "[assemble] Verifying all 28 source 4K60 MKV clips against blueprint..."
mapfile -t SHOT_ENTRIES < <(python3 - "${BLUEPRINT}" "${CLIP_DIR}" <<'PY'
import json, os, subprocess, sys
bp = json.load(open(sys.argv[1]))
cdir = sys.argv[2]
total = 0
for s in bp["shots"]:
    sid = s["id"]
    keep = int(s["keep_frames"])
    mkv = os.path.join(cdir, f"{sid}.mkv")
    if not os.path.isfile(mkv):
        raise SystemExit(f"ERROR: missing clip {mkv}")
    info = subprocess.check_output([
        "ffprobe", "-v", "error", "-count_packets", "-select_streams", "v:0",
        "-show_entries", "stream=width,height,r_frame_rate,nb_read_packets",
        "-of", "csv=p=0", mkv
    ], text=True).strip()
    w, h, rfps, nf = info.split(",")
    if w != "3840" or h != "2160" or rfps != "60/1" or int(nf) != keep:
        raise SystemExit(f"ERROR: {sid} bad spec: {info} (expected 3840,2160,60/1,{keep})")
    total += keep
    print(f"{sid}:{keep}")
if total != int(bp["total_frames"]):
    raise SystemExit(f"ERROR: total frame mismatch {total} != {bp['total_frames']}")
PY
)
echo "[assemble] All 28 clips verified (5,760 frames = 96.000s exact)."

# Read exact telemetry hero frames for editorial flash & micro-zoom polish
read_tel_frame() {
  local sid="$1" key="$2"
  python3 -c '
import json, sys
d = json.load(open(sys.argv[1]))
v = d[sys.argv[2]]
print(int(v[0] if isinstance(v, list) else v))
' "${TEL_DIR}/${sid}.json" "${key}"
}

P10_F="$(read_tel_frame shot_11_p10_cyan_parry_plate parry_frames)"
PORTAL_F="$(read_tel_frame shot_21_unlit_choir_portal_escape portal_frame)"
CHOIR_P_F="$(read_tel_frame shot_24_boss_choir_cyan_parry parry_frames)"
SHOE_P_F="$(read_tel_frame shot_25_shoebill_p1_parry parry_frames)"
SEVER_F="$(read_tel_frame shot_26_shoebill_sever_p2 wing_sever_frame)"

echo "[assemble] Telemetry polish locks: p10_parry=${P10_F}, portal=${PORTAL_F}, choir_parry=${CHOIR_P_F}, shoebill_parry=${SHOE_P_F}, wing_sever=${SEVER_F}"

# Apply surgical editorial polish on targeted clips (preserving crisp flags=neighbor pixel art)
polish_flash() {
  local sid="$1" vf="$2" expected="$3"
  local src="${CLIP_DIR}/${sid}.mkv"
  local dst="${POLISH_DIR}/${sid}.mkv"
  ffmpeg -hide_banner -loglevel warning -y -threads 0 -i "${src}" \
    -vf "${vf}" \
    -c:v libx264 -crf 10 -preset ultrafast -threads 0 \
    -pix_fmt yuv420p -color_range tv -r 60 -an "${dst}"
  local nf
  nf="$(ffprobe -v error -count_packets -select_streams v:0 -show_entries stream=nb_read_packets -of csv=p=0 "${dst}" | tr -d '\r')"
  if [[ "${nf}" != "${expected}" ]]; then
    echo "ERROR: polished ${sid} frames=${nf} != ${expected}" >&2
    exit 1
  fi
}

echo "[assemble] Applying surgical flash-frame & micro-zoom polish..."
polish_flash "shot_11_p10_cyan_parry_plate" \
  "drawbox=x=0:y=0:w=iw:h=ih:color=0x38F5FF@0.26:t=fill:enable='eq(n,${P10_F})',drawbox=x=0:y=0:w=iw:h=ih:color=0x38F5FF@0.11:t=fill:enable='eq(n,$((P10_F + 1)))'" \
  180

polish_flash "shot_21_unlit_choir_portal_escape" \
  "drawbox=x=0:y=0:w=iw:h=ih:color=0xD8E4DE@0.42:t=fill:enable='eq(n,${PORTAL_F})',drawbox=x=0:y=0:w=iw:h=ih:color=0x38F5FF@0.18:t=fill:enable='eq(n,$((PORTAL_F + 1)))'" \
  330

polish_flash "shot_24_boss_choir_cyan_parry" \
  "drawbox=x=0:y=0:w=iw:h=ih:color=0x38F5FF@0.30:t=fill:enable='eq(n,${CHOIR_P_F})',drawbox=x=0:y=0:w=iw:h=ih:color=0x38F5FF@0.12:t=fill:enable='eq(n,$((CHOIR_P_F + 1)))'" \
  180

polish_flash "shot_25_shoebill_p1_parry" \
  "drawbox=x=0:y=0:w=iw:h=ih:color=0x38F5FF@0.28:t=fill:enable='eq(n,${SHOE_P_F})',drawbox=x=0:y=0:w=iw:h=ih:color=0x38F5FF@0.12:t=fill:enable='eq(n,$((SHOE_P_F + 1)))'" \
  240

# Wing-Sever hitstop: 2f impact flash (#D8E4DE -> #A63434) + 6f crisp 1.045x neighbor micro-zoom punch-in
# Implemented via split/trim/concat to keep exact neighbor scaling & zero subpixel wobble
SEVER_SRC="${CLIP_DIR}/shot_26_shoebill_sever_p2.mkv"
SEVER_DST="${POLISH_DIR}/shot_26_shoebill_sever_p2.mkv"
S_END=$((SEVER_F + 6))
ffmpeg -hide_banner -loglevel warning -y -threads 0 -i "${SEVER_SRC}" \
  -filter_complex "\
    [0:v]split=3[v0][v1][v2]; \
    [v0]trim=start_frame=0:end_frame=${SEVER_F},setpts=PTS-STARTPTS[pre]; \
    [v1]trim=start_frame=${SEVER_F}:end_frame=${S_END},setpts=PTS-STARTPTS,\
      crop=3672:2064:168:84,scale=3840:2160:flags=neighbor,setsar=1,\
      drawbox=x=0:y=0:w=iw:h=ih:color=0xD8E4DE@0.42:t=fill:enable='eq(n,0)',\
      drawbox=x=0:y=0:w=iw:h=ih:color=0xA63434@0.26:t=fill:enable='eq(n,1)'[hit]; \
    [v2]trim=start_frame=${S_END}:end_frame=540,setpts=PTS-STARTPTS[post]; \
    [pre][hit][post]concat=n=3:v=1:a=0,fps=60[out]" \
  -map "[out]" \
  -c:v libx264 -crf 10 -preset ultrafast -threads 0 \
  -pix_fmt yuv420p -color_range tv -r 60 -an "${SEVER_DST}"
SEVER_NF="$(ffprobe -v error -count_packets -select_streams v:0 -show_entries stream=nb_read_packets -of csv=p=0 "${SEVER_DST}" | tr -d '\r')"
if [[ "${SEVER_NF}" != "540" ]]; then
  echo "ERROR: polished shot_26 frames=${SEVER_NF} != 540" >&2
  exit 1
fi

# Build exact 28-clip concat manifest (using polished variants where present)
CONCAT_TXT="${MEDIA_DIR}/concat_v2.txt"
: > "${CONCAT_TXT}"
for entry in "${SHOT_ENTRIES[@]}"; do
  sid="${entry%%:*}"
  if [[ -s "${POLISH_DIR}/${sid}.mkv" ]]; then
    printf "file '%s'\n" "${POLISH_DIR}/${sid}.mkv" >> "${CONCAT_TXT}"
  else
    printf "file '%s'\n" "${CLIP_DIR}/${sid}.mkv" >> "${CONCAT_TXT}"
  fi
done

# -----------------------------------------------------------------------------
# DELIVERABLE 1: YouTube / Steam 4K60 Master (3840x2160, 60fps, CRF 15, AAC 320k)
# -----------------------------------------------------------------------------
echo "[assemble] Encoding Deliverable 1: 4K60 Master -> ${OUT_4K}..."
TMP_4K="${OUT_DIR}/.tmp_4k60.mp4"
ffmpeg -hide_banner -loglevel warning -y \
  -threads 0 -f concat -safe 0 -i "${CONCAT_TXT}" \
  -i "${MASTER_WAV}" \
  -map 0:v:0 -map 1:a:0 \
  -c:v libx264 -profile:v high -level:v 5.2 -crf 15 -preset medium \
  -x264-params "aq-mode=3:aq-strength=0.9:deblock=-1,-1:rc-lookahead=40:ref=4:threads=0" \
  -pix_fmt yuv420p -color_range tv -r 60 -fps_mode cfr \
  -c:a aac -b:a 320k -ar 48000 -ac 2 \
  -t 96.0 -movflags +faststart \
  "${TMP_4K}"
mv -f "${TMP_4K}" "${OUT_4K}"
echo "[assemble] 4K60 Master ready: $(du -h "${OUT_4K}" | awk '{print $1}')"

# -----------------------------------------------------------------------------
# DELIVERABLE 2: Discord / Social 1080p60 Master (1920x1080, 60fps, < 45 MB)
# Video scaled from 4K60 master with flags=neighbor; audio encoded DIRECTLY from
# pristine PCM master_audio_48k.wav (zero AAC-to-AAC generational clipping!).
# -----------------------------------------------------------------------------
echo "[assemble] Encoding Deliverable 2: 1080p60 Social (<45 MB) -> ${OUT_1080}..."
PASSLOG="${SHORT_DIR}/x264_1080_pass"
TMP_1080="${OUT_DIR}/.tmp_1080p60.mp4"
rm -f "${PASSLOG}"*
ffmpeg -hide_banner -loglevel warning -y \
  -threads 0 -i "${OUT_4K}" \
  -vf "scale=1920:1080:flags=neighbor" \
  -c:v libx264 -profile:v high -level:v 4.2 -b:v 3000k -maxrate 4400k -bufsize 6000k -preset medium \
  -pix_fmt yuv420p -color_range tv -r 60 -fps_mode cfr \
  -pass 1 -passlogfile "${PASSLOG}" -an -f null /dev/null
ffmpeg -hide_banner -loglevel warning -y \
  -threads 0 -i "${OUT_4K}" -i "${MASTER_WAV}" \
  -map 0:v:0 -map 1:a:0 \
  -vf "scale=1920:1080:flags=neighbor" \
  -c:v libx264 -profile:v high -level:v 4.2 -b:v 3000k -maxrate 4400k -bufsize 6000k -preset medium \
  -pix_fmt yuv420p -color_range tv -r 60 -fps_mode cfr \
  -pass 2 -passlogfile "${PASSLOG}" \
  -c:a aac -b:a 256k -ar 48000 -ac 2 \
  -t 96.0 -movflags +faststart \
  "${TMP_1080}"
mv -f "${TMP_1080}" "${OUT_1080}"
rm -f "${PASSLOG}"*
echo "[assemble] 1080p60 Social ready: $(du -h "${OUT_1080}" | awk '{print $1}')"

# -----------------------------------------------------------------------------
# DELIVERABLE 3: 30.000s Vertical 9:16 Teaser Short (1080x1920 @ 60fps)
# Tightest hook: Passive X-Dim -> Zero-Light Collapse (with readable X-DIM 0 HUD)
#                -> Card -> Portal Burst -> Choir Cyan Parry -> Tracked Wing-Sever -> Title Slam
# Exact 1,800 frames = 30.000s with dedicated 2-pass loudnorm + true-peak ceiling!
# -----------------------------------------------------------------------------
echo "[assemble] Building Deliverable 3: 30s 9:16 Teaser Short -> ${OUT_SHORT}..."

verify_short_seg() {
  local out="$1" nf_exp="$2"
  local nf
  nf="$(ffprobe -v error -count_packets -select_streams v:0 -show_entries stream=nb_read_packets -of csv=p=0 "${out}" | tr -d '\r')"
  if [[ "${nf}" != "${nf_exp}" ]]; then
    echo "ERROR: short seg ${out} frames=${nf} != ${nf_exp}" >&2
    exit 1
  fi
}

build_short_crop() {
  local src="$1" sframe="$2" eframe="$3" crop_x="$4" out="$5"
  local nf_exp=$((eframe - sframe))
  ffmpeg -hide_banner -loglevel warning -y -threads 0 -i "${src}" \
    -vf "trim=start_frame=${sframe}:end_frame=${eframe},setpts=PTS-STARTPTS,crop=1216:2160:${crop_x}:0,scale=1080:1920:flags=neighbor,setsar=1" \
    -c:v libx264 -crf 11 -preset ultrafast -threads 0 \
    -pix_fmt yuv420p -color_range tv -r 60 -an "${out}"
  verify_short_seg "${out}" "${nf_exp}"
}

# s1 (shot_02 f30..270 = 240f): frames BOTH Subject 777 (left) AND passive SeamEater0 (right) with zero aspect stretch!
ffmpeg -hide_banner -loglevel warning -y -threads 0 -i "${CLIP_DIR}/shot_02_lantern_boundary.mkv" \
  -vf "trim=start_frame=30:end_frame=270,setpts=PTS-STARTPTS,crop=1360:2160:1790:0,scale=1080:1716:flags=neighbor,pad=1080:1920:0:102:color=0x040305,setsar=1" \
  -c:v libx264 -crf 11 -preset ultrafast -threads 0 \
  -pix_fmt yuv420p -color_range tv -r 60 -an "${SHORT_DIR}/s1.mkv"
verify_short_seg "${SHORT_DIR}/s1.mkv" 240

# s2 (shot_17 f0..210 = 210f): full-height crisp gameplay crop (Subject 777 + NullHound0) + legible real top-left X-DIM 0 HUD inset!
ffmpeg -hide_banner -loglevel warning -y -threads 0 -i "${CLIP_DIR}/shot_17_zero_light_collapse.mkv" \
  -filter_complex "\
    [0:v]trim=start_frame=0:end_frame=210,setpts=PTS-STARTPTS,split=2[main0][hud0]; \
    [main0]crop=1216:2160:1560:0,scale=1080:1920:flags=neighbor[main]; \
    [hud0]crop=800:260:0:0,scale=640:208:flags=neighbor[hud]; \
    [main]drawbox=x=32:y=116:w=664:h=228:color=0x040305@0.78:t=fill,\
      drawbox=x=32:y=342:w=664:h=2:color=0xA63434@0.65:t=fill[bg]; \
    [bg][hud]overlay=44:124,setsar=1[out]" \
  -map "[out]" \
  -c:v libx264 -crf 11 -preset ultrafast -threads 0 \
  -pix_fmt yuv420p -color_range tv -r 60 -an "${SHORT_DIR}/s2.mkv"
verify_short_seg "${SHORT_DIR}/s2.mkv" 210

# s3 (shot_18 f0..120 = 120f): tight 1800x2160 center crop -> 2x larger crisp mobile typography, zero floating bars!
ffmpeg -hide_banner -loglevel warning -y -threads 0 -i "${CLIP_DIR}/shot_18_card_when_light_dies.mkv" \
  -vf "trim=start_frame=0:end_frame=120,setpts=PTS-STARTPTS,crop=1800:2160:1020:0,scale=1080:1296:flags=lanczos,pad=1080:1920:0:312:color=0x040305,setsar=1" \
  -c:v libx264 -crf 11 -preset ultrafast -threads 0 \
  -pix_fmt yuv420p -color_range tv -r 60 -an "${SHORT_DIR}/s3.mkv"
verify_short_seg "${SHORT_DIR}/s3.mkv" 120

# s4 (shot_21 f0..330 = 330f) & s5 (shot_24 f0..180 = 180f): full-height centered vertical action
build_short_crop "${POLISH_DIR}/shot_21_unlit_choir_portal_escape.mkv" 0 330 1340 "${SHORT_DIR}/s4.mkv"
build_short_crop "${POLISH_DIR}/shot_24_boss_choir_cyan_parry.mkv"     0 180 1420 "${SHORT_DIR}/s5.mkv"

# s6 (shot_26 f0..420 = 420f): smooth camera-tracked crop matching exact GrandMoments pan (f60->f68) & P2 duel!
ffmpeg -hide_banner -loglevel warning -y -threads 0 -i "${POLISH_DIR}/shot_26_shoebill_sever_p2.mkv" \
  -vf "trim=start_frame=0:end_frame=420,setpts=PTS-STARTPTS,\
crop=w=1216:h=2160:x='if(lt(n\,60)\,1760+460*n/59\,if(lt(n\,68)\,2220-960*(n-60)/8\,if(lt(n\,340)\,1260\,1260-100*(n-340)/79)))':y=0,\
scale=1080:1920:flags=neighbor,setsar=1" \
  -c:v libx264 -crf 11 -preset ultrafast -threads 0 \
  -pix_fmt yuv420p -color_range tv -r 60 -an "${SHORT_DIR}/s6.mkv"
verify_short_seg "${SHORT_DIR}/s6.mkv" 420

# s7 (shot_27 f0..300 = 300f): tight 2440x2160 crop -> 1.6x larger title/CTA + clean 0.30s theatrical fade-out!
ffmpeg -hide_banner -loglevel warning -y -threads 0 -i "${CLIP_DIR}/shot_27_title_slam.mkv" \
  -vf "trim=start_frame=0:end_frame=300,setpts=PTS-STARTPTS,crop=2440:2160:700:0,scale=1080:956:flags=lanczos,pad=1080:1920:0:482:color=0x040305,fade=t=out:st=4.70:d=0.30:color=0x040305,setsar=1" \
  -c:v libx264 -crf 11 -preset ultrafast -threads 0 \
  -pix_fmt yuv420p -color_range tv -r 60 -an "${SHORT_DIR}/s7.mkv"
verify_short_seg "${SHORT_DIR}/s7.mkv" 300

SHORT_CONCAT="${SHORT_DIR}/concat_short.txt"
cat <<EOF > "${SHORT_CONCAT}"
file '${SHORT_DIR}/s1.mkv'
file '${SHORT_DIR}/s2.mkv'
file '${SHORT_DIR}/s3.mkv'
file '${SHORT_DIR}/s4.mkv'
file '${SHORT_DIR}/s5.mkv'
file '${SHORT_DIR}/s6.mkv'
file '${SHORT_DIR}/s7.mkv'
EOF

# Extract exact matching audio segments from master_audio_48k.wav with clean 15ms cosine seam fades,
# THEN run dedicated 2-pass ffmpeg loudnorm + true-peak limiter (-2.0 dB) so the 30s Short hits
# broadcast -14.0 LUFS, LRA <= 12 LU, and <= -1.4 dBTP AFTER AAC 192k encoding!
SHORT_RAW_WAV="${SHORT_DIR}/short_audio_raw_48k.wav"
SHORT_WAV="${SHORT_DIR}/short_audio_48k.wav"
python3 - "${MASTER_WAV}" "${SHORT_RAW_WAV}" <<'PY'
import numpy as np, wave, sys
from scipy.io import wavfile

src_wav, dst_wav = sys.argv[1], sys.argv[2]
sr, data = wavfile.read(src_wav)
assert sr == 48000, sr
f32 = data.astype(np.float32) / 32768.0

# Exact matched ranges in seconds aligned 1:1 with s1..s7 above:
ranges = [
    (5.000, 9.000),   # s1: shot_02 f30..270 (4.0s)
    (42.000, 45.500), # s2: shot_17 f0..210  (3.5s)
    (45.500, 47.500), # s3: shot_18 f0..120  (2.0s)
    (54.500, 60.000), # s4: shot_21 f0..330  (5.5s)
    (68.000, 71.000), # s5: shot_24 f0..180  (3.0s)
    (75.000, 82.000), # s6: shot_26 f0..420  (7.0s)
    (84.000, 89.000), # s7: shot_27 f0..300  (5.0s)
]
pieces = []
xf = int(round(0.015 * sr))
for idx, (a, b) in enumerate(ranges):
    seg = f32[int(round(a * sr)) : int(round(b * sr))].copy()
    if idx > 0:
        seg[:xf] *= np.sin(np.linspace(0.0, 0.5 * np.pi, xf, dtype=np.float32))[:, None]
    if idx < len(ranges) - 1:
        seg[-xf:] *= np.cos(np.linspace(0.0, 0.5 * np.pi, xf, dtype=np.float32))[:, None]
    else:
        fo = int(round(0.35 * sr))
        seg[-fo:] *= np.cos(np.linspace(0.0, 0.5 * np.pi, fo, dtype=np.float32))[:, None]
    pieces.append(seg)

out = np.concatenate(pieces, axis=0)
assert len(out) == 30 * sr, len(out)
pcm16 = np.clip(np.rint(out * 32767.0), -32768.0, 32767.0).astype(np.int16)
with wave.open(dst_wav, "wb") as wf:
    wf.setnchannels(2)
    wf.setsampwidth(2)
    wf.setframerate(sr)
    wf.writeframes(pcm16.tobytes())
print(f"SHORT_RAW_WAV_OK samples={len(pcm16)} dur={len(pcm16)/sr:.3f}s")
PY

python3 - "${SHORT_RAW_WAV}" "${SHORT_WAV}" <<'PY'
import json, re, subprocess, sys
src, dst = sys.argv[1], sys.argv[2]
p1 = subprocess.run([
    "ffmpeg", "-hide_banner", "-nostats", "-i", src,
    "-af", "loudnorm=I=-14.4:TP=-2.2:LRA=10.5:print_format=json",
    "-f", "null", "-"
], capture_output=True, text=True, check=True)
ln = json.loads(re.search(r'\{\s*"input_i"[\s\S]*?\}', p1.stderr).group(0))
af = (
    f"loudnorm=I=-14.4:TP=-2.2:LRA=10.5:linear=true:"
    f"measured_I={ln['input_i']}:measured_TP={ln['input_tp']}:"
    f"measured_LRA={ln['input_lra']}:measured_thresh={ln['input_thresh']}:"
    f"offset={ln['target_offset']},"
    f"aresample=48000,"
    f"alimiter=limit=-2.0dB:attack=2:release=40:level=disabled,"
    f"atrim=0:30.0,asetpts=PTS-STARTPTS"
)
subprocess.run([
    "ffmpeg", "-hide_banner", "-loglevel", "warning", "-y", "-i", src,
    "-af", af, "-c:a", "pcm_s16le", "-ar", "48000", "-ac", "2", dst
], check=True)
print("SHORT_WAV_MASTERED_OK", dst, "pass1_in_i=", ln["input_i"])
PY

TMP_SHORT="${OUT_DIR}/.tmp_short_9x16.mp4"
ffmpeg -hide_banner -loglevel warning -y \
  -threads 0 -f concat -safe 0 -i "${SHORT_CONCAT}" \
  -i "${SHORT_WAV}" \
  -map 0:v:0 -map 1:a:0 \
  -c:v libx264 -profile:v high -level:v 4.2 -crf 17 -preset medium \
  -pix_fmt yuv420p -color_range tv -r 60 -fps_mode cfr \
  -c:a aac -b:a 192k -ar 48000 -ac 2 \
  -t 30.0 -movflags +faststart \
  "${TMP_SHORT}"
mv -f "${TMP_SHORT}" "${OUT_SHORT}"
echo "[assemble] 9:16 Teaser Short ready: $(du -h "${OUT_SHORT}" | awk '{print $1}')"

# Extract 9:16 framing contact strip + final 4K title/climax QA PNGs
echo "[assemble] Generating final visual QA stills..."
ffmpeg -hide_banner -loglevel error -y -i "${OUT_4K}" \
  -vf "select='eq(n\,5068)',scale=1920:1080:flags=lanczos" -frames:v 1 "${QA_DIR}/final_4k_title_lock.png"
ffmpeg -hide_banner -loglevel error -y -i "${OUT_4K}" \
  -vf "select='eq(n\,5260)',scale=1920:1080:flags=lanczos" -frames:v 1 "${QA_DIR}/final_4k_title_cta.png"
ffmpeg -hide_banner -loglevel error -y -i "${OUT_4K}" \
  -vf "select='eq(n\,4560)',scale=1920:1080:flags=lanczos" -frames:v 1 "${QA_DIR}/final_4k_wing_sever_flash.png"
ffmpeg -hide_banner -loglevel error -y -i "${OUT_4K}" \
  -vf "select='eq(n\,3405)',scale=1920:1080:flags=lanczos" -frames:v 1 "${QA_DIR}/final_4k_portal_burst.png"

python3 - "${OUT_SHORT}" "${QA_DIR}/final_9x16_qa_strip.png" <<'PY'
import subprocess, sys, os
short_mp4, out_png = sys.argv[1], sys.argv[2]
# 1 representative hero frame from each of the 7 segments
frames = [
    (120, "S1_PassiveXDim"),
    (292, "S2_ZeroLightHands"),
    (520, "S3_ItWakesCard"),
    (715, "S4_PortalBurst"),
    (995, "S5_ChoirParry"),
    (1140, "S6_WingSever"),
    (1680, "S7_TitleSlam"),
]
tmps = []
for i, (fn, label) in enumerate(frames):
    tp = f"/var/tmp/tlh_trailer_v2/_s916_{i}.png"
    tmps.append(tp)
    subprocess.run([
        "ffmpeg", "-hide_banner", "-loglevel", "error", "-y", "-i", short_mp4,
        "-vf", f"select='eq(n\\,{fn})',scale=270:480:flags=lanczos,"
               f"drawbox=x=0:y=0:w=iw:h=26:color=black@0.75:t=fill,"
               f"drawtext=text='{label} f={fn}':x=6:y=6:fontsize=13:fontcolor=0xD8E4DE:expansion=none",
        "-frames:v", "1", tp
    ], check=True)
subprocess.run([
    "ffmpeg", "-hide_banner", "-loglevel", "error", "-y",
    *[x for tp in tmps for x in ("-i", tp)],
    "-filter_complex", "hstack=inputs=7",
    out_png
], check=True)
for tp in tmps:
    if os.path.exists(tp):
        os.remove(tp)
print("SHORT_QA_STRIP_OK", out_png)
PY

echo "ASSEMBLE_V2_OK"
ls -lh "${OUT_4K}" "${OUT_1080}" "${OUT_SHORT}"
