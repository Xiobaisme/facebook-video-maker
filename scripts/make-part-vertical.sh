#!/usr/bin/env bash
# make-part-vertical.sh — dracin part -> 9:16 vertical Reel (1080x1920).
# Pipeline v3 (user revision 24 Nov 21:09 WIB): GLYPH-MASK cover + feathered
# footage edges. Fixes the v2 complaints:
#   1. Subtitle sits INSIDE the original footage, on sharp picture — the
#      old cover strip (frame y=360..544, blurred) is GONE from the fg, so
#      the subtitle no longer sits on a blurred band.
#   2/5. Source hardsubs are hidden with a TIGHT per-frame glyph mask
#      (PP-OCRv3 DB text detection at 2 fps, text-mask.py): only the actual
#      glyph pixels are blurred (dilated ~8px + feathered), so mouths,
#      chins and all other face detail stay sharp. The mask is the union of
#      samples within +-0.5s, so a shot cut never leaves new text unblurred.
#   3. No horizontal seam anywhere: no strip edge inside the footage, and
#      the fg top/bottom edges are feathered into the blurred background
#      (alphamerge with edge-feather-1080x1056.png, 40px ramps).
#   4. Subtitle at the bottom of the original footage (ASS MarginV 64,
#      raised from 16 so it clears the bottom feather zone), one line,
#      below every mouth (mouths sit at y<=415 in the 544 frame).
#
# Stages:
#  1. Clean cropped cut: 90s from source, letterbox bars cropped out.
#  2. Face-tracked reframe (smart crop): YuNet face detection (2 fps)
#     builds a smoothed crop-window track that follows the dominant face;
#     the frame is cropped to CROP_W x 544 (default 556 -> footage is 55%
#     of canvas height). Largest face wins; no face -> hold last position.
#  3. Text mask (text-mask.py): PP-OCRv3 DB detection on the reframed cut
#     -> grayscale mask video at fg size (1080x1056).
#  4. Verticalize + subtitles in one pass: background = blurred copy of the
#     CLEAN full-width footage (the OLD hardsub cover strip is still applied
#     to the BACKGROUND ONLY — invisible under gblur sigma 60, and needed
#     so no hardsub ghosts into the bg at 3.5x upscale); foreground =
#     reframed footage scaled to 1080 wide, glyph-masked blur (sigma 40
#     only where the mask is white), Indonesian subtitles burned from an
#     ASS file with PlayRes = the foreground size (Fontsize renders at true
#     pixel size), then fg edges feathered (alphamerge).
#  5. Xiobaii watermark top-right (140px) — inside this script, never run
#     watermark-video.sh separately on a part built by this script.
#
# Subtitle style (ASS, built from the SRT by srt2ass.py): Noto Sans Bold,
# Fontsize 50, white with black outline, bottom-center, MarginV 64.
# SRT RULE (enforced at SRT authoring, see scheduler): ONE line per cue,
# max 40 chars; longer cues are split into sequential 1-line cues at a
# natural phrase break.
#
# Usage: make-part-vertical.sh <source> <start_sec> <srt> <out> [box_y] [box_h] [crop] [crop_w] [credits_from] [dur]
#   box_y/box_h: hardsub cover strip in the CLEAN (cropped) frame coords,
#     for the BACKGROUND ONLY. Defaults 360/184 for Her Willing Subject.
#     Measure per video, never reuse blindly.
#   crop: letterbox crop for the source, default 1280:544:0:88.
#   crop_w: reframe width, default 556 (= 55% of canvas height: 1080x1056).
#     612 = 50%, 510 = 60%. Narrower = bigger footage but softer (upscale).
#   credits_from: OPTIONAL seconds within the part when the end-credits roll
#     starts. When set, a heavy blur+darken strip is overlaid on the RIGHT
#     edge of the foreground (x 860..1080 of 1080, full fg height) from that
#     time onward — the glyph mask misses the large vertical lyrics column
#     at the source's right edge (partially cut glyphs), so the strip covers
#     it. Proven need: Her Willing Subject EP01 tail, credits from ~1183s
#     (Part 13 local t=48, Part 14 local t=0). Subtitles are burned AFTER
#     the strip, so they stay sharp; the watermark is applied after, too.
#   credits_full: OPTIONAL, set to 1 with credits_from to blur+darken the
#     WHOLE foreground instead of just the right edge. Needed when the
#     credits roll fills the CENTER of the frame — e.g. EP01 Part 14, where
#     no face exists so the reframe crop centers and the centered credits
#     block (which the glyph mask also misses) sits mid-frame. The frame is
#     black + text anyway, so the result is a black screen with soft smudges
#     plus sharp Indonesian subtitles.
#   dur: OPTIONAL part length in seconds, default 90. Use the real remainder
#     for a final part shorter than 90s (EP01 Part 14 = 55, source ends 1280s).
set -euo pipefail

SRC="$1"; START="$2"; SRT="$3"; OUT="$4"
BOX_Y="${5:-360}"; BOX_H="${6:-184}"; CROP="${7:-1280:544:0:88}"
CROP_W="${8:-556}"
CREDITS_FROM="${9:-}"
DUR="${10:-90}"
CREDITS_FULL="${11:-}"

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
MODELS_DIR="$ROOT/models"
BASE="$(basename "${OUT%.*}")"
TMPDIR="$(dirname "$OUT")"
CLEAN="$TMPDIR/.clean-$BASE.mp4"
REFRAMED="$TMPDIR/.reframed-$BASE.mp4"
MASK="$TMPDIR/.mask-$BASE.mp4"
ASS="${SRT%.srt}.ass"
VERT="$TMPDIR/.vert-$BASE.mp4"
CW="$(echo "$CROP" | cut -d: -f1)"

# foreground display size (must be even for yuv420)
FG_W=1080
FG_H=$(python3 -c "print(int(round(544 * $FG_W / $CROP_W)) // 2 * 2)")
FPS=$(ffprobe -v error -select_streams v:0 -show_entries stream=r_frame_rate \
  -of csv=p=0 "$SRC" | awk -F/ '{printf "%.0f", $1/$2}')
[ -n "$FPS" ] || FPS=30

echo "clean cut: $SRC @ ${START}s -> $CLEAN (crop $CROP, fps $FPS)"
ffmpeg -y -v error -ss "$START" -i "$SRC" -t "$DUR" -vf "crop=$CROP" \
  -c:v libx264 -preset fast -crf 23 -c:a aac -b:a 128k "$CLEAN"

echo "reframe: face-tracked crop ${CROP_W}x544 (fg ${FG_W}x${FG_H}, ${FG_H} of 1920 = $((FG_H * 100 / 1920))% of canvas)"
"${FBVM_PYTHON:-python3}" "$SCRIPT_DIR/reframe-track.py" \
  "$CLEAN" "$CROP_W" 2 2>"/tmp/reframe-$BASE.log" \
  | ffmpeg -y -v error -f rawvideo -pix_fmt bgr24 -s "${CROP_W}x544" \
    -r "$FPS" -i - -an -c:v libx264 -preset fast -crf 23 "$REFRAMED"
cat "/tmp/reframe-$BASE.log"
REF_DUR=$(ffprobe -v error -show_entries format=duration -of csv=p=0 "$REFRAMED")
python3 -c "import sys; sys.exit(0 if abs(float('$REF_DUR') - $DUR) < 1 else 1)" \
  || { echo "ERROR: reframed duration $REF_DUR != ${DUR}s"; exit 1; }

echo "text mask: PP-OCRv3 glyph mask on $REFRAMED -> $MASK"
"${FBVM_PYTHON:-python3}" "$SCRIPT_DIR/text-mask.py" \
  "$REFRAMED" "$MASK" "$FG_W" "$FG_H" 2 2>"/tmp/textmask-$BASE.log" \
  || { echo "ERROR: text-mask failed"; cat "/tmp/textmask-$BASE.log"; exit 1; }
cat "/tmp/textmask-$BASE.log"
MASK_DUR=$(ffprobe -v error -show_entries format=duration -of csv=p=0 "$MASK")
python3 -c "import sys; sys.exit(0 if abs(float('$MASK_DUR') - $DUR) < 1 else 1)" \
  || { echo "ERROR: mask duration $MASK_DUR != ${DUR}s"; exit 1; }

echo "subtitles: $SRT -> $ASS (PlayRes ${FG_W}x${FG_H}, Fontsize 50, MarginV 64)"
python3 "$SCRIPT_DIR/srt2ass.py" "$SRT" "$ASS" "$FG_W" "$FG_H" 50 64

echo "verticalize: bg from clean + fg reframed (glyph-masked) + subs + feather -> $VERT"
if [ -n "$CREDITS_FROM" ]; then
  if [ -n "$CREDITS_FULL" ]; then
    echo "credits full-fg blur: whole fg blurred+darkened from t=${CREDITS_FROM}s"
    STRIP_CROP="${FG_W}:${FG_H}:0:0"; STRIP_X=0
  else
    echo "credits strip: blur+darken fg right edge x860..1080 from t=${CREDITS_FROM}s"
    STRIP_CROP="220:${FG_H}:860:0"; STRIP_X=860
  fi
  FG_CHAIN="[1:v]scale=${FG_W}:${FG_H},split[fm][fs];[fs]gblur=sigma=40,format=yuva420p[fb];[2:v]format=gray[mask];[fb][mask]alphamerge[fb_a];[fm][fb_a]overlay=0:0[fgm];[fgm]split[fgs][fgs2];[fgs2]crop=${STRIP_CROP},boxblur=30:5,eq=brightness=-0.6[strip];[fgs][strip]overlay=${STRIP_X}:0:enable='gte(t,${CREDITS_FROM})',subtitles=${ASS},format=yuva420p[fg0]"
else
  FG_CHAIN="[1:v]scale=${FG_W}:${FG_H},split[fm][fs];[fs]gblur=sigma=40,format=yuva420p[fb];[2:v]format=gray[mask];[fb][mask]alphamerge[fb_a];[fm][fb_a]overlay=0:0,subtitles=${ASS},format=yuva420p[fg0]"
fi
ffmpeg -y -v error -i "$CLEAN" -i "$REFRAMED" -i "$MASK" \
  -loop 1 -t "$DUR" -i "$MODELS_DIR/edge-feather-1080x1056.png" -filter_complex \
  "[0:v]split[bgm][bgs];[bgs]crop=${CW}:${BOX_H}:0:${BOX_Y},gblur=sigma=20[bb];[bgm][bb]overlay=0:${BOX_Y},scale=1080:1920:force_original_aspect_ratio=increase,crop=1080:1920,gblur=sigma=60,eq=brightness=-0.2[bg];${FG_CHAIN};[fg0][3:v]alphamerge[fg];[bg][fg]overlay=(W-w)/2:(H-h)/2[outv]" \
  -map "[outv]" -map 0:a -c:v libx264 -preset fast -crf 23 -c:a copy "$VERT"

echo "watermark: $VERT -> $OUT"
bash "$SCRIPT_DIR/watermark-video.sh" "$VERT"
mv "$VERT" "$OUT"

rm -f "$CLEAN" "$REFRAMED" "$MASK" "$ASS"
ffprobe -v error -show_entries stream=width,height,duration -of csv=p=0 "$OUT"
echo "built $OUT (1080x1920 vertical, fg ${FG_W}x${FG_H})"
