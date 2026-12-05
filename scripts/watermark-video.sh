#!/usr/bin/env bash
# Apply the Xiobaii logo watermark (top-right, transparent) to a video file, in place.
# Usage: watermark-video.sh <part.mp4>
# Watermark: your transparent PNG logo. Set FBVM_WATERMARK or place it at
# assets/watermark.png (not shipped — supply your own).
# Scaled to 140px wide, 24px margin from top-right corner. Audio copied untouched.
set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
F="$1"
TMP="${F%.mp4}.wm.mp4"
WM="${FBVM_WATERMARK:-$ROOT/assets/watermark.png}"
[ -f "$WM" ] || { echo "watermark-video: no watermark image. Set FBVM_WATERMARK or place your transparent PNG logo at assets/watermark.png" >&2; exit 1; }
ffmpeg -y -v error -i "$F" -i "$WM" \
  -filter_complex "[1:v]scale=140:-1[wm];[0:v][wm]overlay=W-w-24:24" \
  -c:v libx264 -preset fast -crf 23 -c:a copy "$TMP"
mv "$TMP" "$F"
echo "watermarked $F"
