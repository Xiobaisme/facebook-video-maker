#!/usr/bin/env bash
# make-part-vertical.sh — dracin part -> 9:16 vertical Reel (1080x1920).
# Pipeline v2 (user revision 24 Nov 20:14 WIB): FOOTAGE-DOMINANT auto-reframe.
#
# Stages:
#  1. Clean cropped cut: 90s from source, letterbox bars cropped out.
#  2. Face-tracked reframe (smart crop): YuNet face detection (2 fps) builds a
#     smoothed crop-window track that follows the dominant face; the frame is
#     cropped to CROP_W x 544 (default 556 -> footage is 55% of canvas height).
#     Largest face wins; no face in a sample -> hold last position.
#  3. Verticalize + subtitles in one pass: background = blurred copy of the
#     CLEAN full-width footage (same hardsub cover strip applied first, so no
#     hardsub ghosts into the background at 3.5x upscale); foreground =
#     reframed footage scaled to 1080 wide, hardsub cover strip (blurred,
#     NO black box), Indonesian subtitles burned from an ASS file with
#     PlayRes = the foreground size (so Fontsize renders at true pixel size).
#  4. Xiobaii watermark top-right (140px) — inside this script, never run
#     watermark-video.sh separately on a part built by this script.
#
# Subtitle style (ASS, built from the SRT by srt2ass.py): Noto Sans Bold,
# Fontsize 50, white with black outline, bottom-center, MarginV 16.
# SRT RULE (enforced at SRT authoring, see scheduler): ONE line per cue,
# max 40 chars; longer cues are split into sequential 1-line cues at a
# natural phrase break. This keeps the subtitle block to a single line that
# sits below every mouth (mouths sit at y<=415 in the 544 frame; the 1-line
# block sits at canvas y~1410-1470).
#
# Usage: make-part-vertical.sh <source> <start_sec> <srt> <out> [box_y] [box_h] [crop] [crop_w]
#   box_y/box_h: hardsub cover strip in the CLEAN (cropped) frame coords.
#     Defaults 360/184 for Her Willing Subject (Chinese line moves: ~445-475
#     with 2-line English, ~505-530 with 1-line English — strip runs to the
#     bottom of the frame). Measure per video, never reuse blindly.
#   crop: letterbox crop for the source, default 1280:544:0:88.
#   crop_w: reframe width, default 556 (= 55% of canvas height: 1080x1056).
#     612 = 50%, 510 = 60%. Narrower = bigger footage but softer (upscale).
set -euo pipefail

SRC="$1"; START="$2"; SRT="$3"; OUT="$4"
BOX_Y="${5:-360}"; BOX_H="${6:-184}"; CROP="${7:-1280:544:0:88}"
CROP_W="${8:-556}"

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
MODELS_DIR="$ROOT/models"
BASE="$(basename "${OUT%.*}")"
TMPDIR="$(dirname "$OUT")"
CLEAN="$TMPDIR/.clean-$BASE.mp4"
REFRAMED="$TMPDIR/.reframed-$BASE.mp4"
ASS="${SRT%.srt}.ass"
VERT="$TMPDIR/.vert-$BASE.mp4"
CW="$(echo "$CROP" | cut -d: -f1)"

# foreground display size (must be even for yuv420)
FG_W=1080
FG_H=$(python3 -c "print(int(round(544 * $FG_W / $CROP_W)) // 2 * 2)")
SCALE=$(python3 -c "print($FG_W / $CROP_W)")
STRIP_Y=$(python3 -c "print(int(round($BOX_Y * $SCALE)))")
STRIP_H=$(python3 -c "print(int(round($BOX_H * $SCALE)))")
FPS=$(ffprobe -v error -select_streams v:0 -show_entries stream=r_frame_rate \
  -of csv=p=0 "$SRC" | awk -F/ '{printf "%.0f", $1/$2}')
[ -n "$FPS" ] || FPS=30

echo "clean cut: $SRC @ ${START}s -> $CLEAN (crop $CROP, fps $FPS)"
ffmpeg -y -v error -ss "$START" -i "$SRC" -t 90 -vf "crop=$CROP" \
  -c:v libx264 -preset fast -crf 23 -c:a aac -b:a 128k "$CLEAN"

echo "reframe: face-tracked crop ${CROP_W}x544 (fg ${FG_W}x${FG_H}, ${FG_H} of 1920 = $((FG_H * 100 / 1920))% of canvas)"
"${FBVM_PYTHON:-python3}" "$SCRIPT_DIR/reframe-track.py" \
  "$CLEAN" "$CROP_W" 2 2>"/tmp/reframe-$BASE.log" \
  | ffmpeg -y -v error -f rawvideo -pix_fmt bgr24 -s "${CROP_W}x544" \
    -r "$FPS" -i - -an -c:v libx264 -preset fast -crf 23 "$REFRAMED"
cat "/tmp/reframe-$BASE.log"
REF_DUR=$(ffprobe -v error -show_entries format=duration -of csv=p=0 "$REFRAMED")
python3 -c "import sys; sys.exit(0 if abs(float('$REF_DUR') - 90) < 1 else 1)" \
  || { echo "ERROR: reframed duration $REF_DUR != 90s"; exit 1; }

echo "subtitles: $SRT -> $ASS (PlayRes ${FG_W}x${FG_H}, Fontsize 50)"
python3 "$SCRIPT_DIR/srt2ass.py" "$SRT" "$ASS" "$FG_W" "$FG_H" 50 16

echo "verticalize: bg from clean + fg reframed + subs -> $VERT"
ffmpeg -y -v error -i "$CLEAN" -i "$REFRAMED" -filter_complex \
  "[0:v]split[bgm][bgs];[bgs]crop=${CW}:${BOX_H}:0:${BOX_Y},gblur=sigma=20[bb];[bgm][bb]overlay=0:${BOX_Y},scale=1080:1920:force_original_aspect_ratio=increase,crop=1080:1920,gblur=sigma=60,eq=brightness=-0.2[bg];[1:v]scale=${FG_W}:${FG_H},split[fm][fs];[fs]crop=${FG_W}:${STRIP_H}:0:${STRIP_Y},gblur=sigma=40[fb];[fm][fb]overlay=0:${STRIP_Y},subtitles=${ASS}[fg];[bg][fg]overlay=(W-w)/2:(H-h)/2[outv]" \
  -map "[outv]" -map 0:a -c:v libx264 -preset fast -crf 23 -c:a copy "$VERT"

echo "watermark: $VERT -> $OUT"
bash "$SCRIPT_DIR/watermark-video.sh" "$VERT"
mv "$VERT" "$OUT"

rm -f "$CLEAN" "$REFRAMED" "$ASS"
ffprobe -v error -show_entries stream=width,height,duration -of csv=p=0 "$OUT"
echo "built $OUT (1080x1920 vertical, fg ${FG_W}x${FG_H})"
