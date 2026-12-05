#!/usr/bin/env bash
# make-part-vertical-native.sh — dracin part -> 9:16 vertical Reel (1080x1920)
# for NATIVE-VERTICAL sources (720x1280, shot vertical, Indonesian hardsubs
# already burned in + Indonesian dub audio).
#
# WHY THIS EXISTS (29 Nov 2026, CEO drama 'CEO Bawa Istri Kampungannya ke
# Pesta Mewah', QpdL9Z0QR10): the source is ALREADY 9:16 vertical 720x1280,
# full-frame (cropdetect 720:1280:0:0 at t=60/1000/3000/4500/4800/4850), with
# large Indonesian hardsubs burned into the picture and Indonesian dub audio.
# make-part-vertical.sh (v3) is WRONG for this source and must NOT be used:
#   - its default crop 1280:544:0:88 fails (source is only 720 wide);
#   - its face-tracked reframe would crop a vertical frame down to a strip;
#   - its PP-OCR glyph mask would BLUR the Indonesian hardsubs we want kept;
#   - burning the .id.srt would DUPLICATE the subtitles already in the picture
#     (and the .id.srt only covers 0-3739s of 4988s anyway).
# So for this video the correct build is: cut + upscale 1.5x + watermark only.
# The odd 12px top/bottom rows cropdetect reports at t=4000/4700/4900 are dark
# scene content, not letterbox — no crop is applied; frame grabs verify this.
#
# Usage: make-part-vertical-native.sh <source> <start_sec> <out> [dur]
#   dur: part length in seconds, default 90. Use the real remainder for a
#   final part shorter than 90s.
set -euo pipefail

SRC="$1"; START="$2"; OUT="$3"
DUR="${4:-90}"

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
MODELS_DIR="$ROOT/models"

echo "cut+upscale: $SRC @ ${START}s (${DUR}s) -> $OUT (720x1280 -> 1080x1920)"
ffmpeg -y -v error -ss "$START" -i "$SRC" -t "$DUR" \
  -vf "scale=1080:1920:flags=lanczos" \
  -c:v libx264 -preset fast -crf 20 -c:a aac -b:a 128k "$OUT"

echo "watermark: $OUT"
bash "$SCRIPT_DIR/watermark-video.sh" "$OUT"

ffprobe -v error -show_entries stream=width,height,duration -show_entries format=size -of default=noprint_wrappers=1 "$OUT"
echo "built $OUT (1080x1920 vertical, native-vertical pipeline)"
