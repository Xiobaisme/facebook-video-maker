#!/usr/bin/env bash
# Convert a 1280x720 dracin part to 1080x1920 (9:16) for Facebook Reels, in place.
# Landscape source fills the phone screen: a blurred copy of the same footage is
# the background, the original footage is centered on top. No black bars.
# Usage: verticalize-reel.sh <part.mp4>
set -euo pipefail
F="$1"
TMP="${F%.mp4}.vert.mp4"
ffmpeg -y -v error -i "$F" -filter_complex \
  "[0:v]split[a][b];[a]scale=1080:1920:force_original_aspect_ratio=increase,crop=1080:1920,gblur=sigma=40[bg];[b]scale=1080:-1[fg];[bg][fg]overlay=(W-w)/2:(H-h)/2" \
  -c:v libx264 -preset fast -crf 23 -c:a copy "$TMP"
mv "$TMP" "$F"
echo "verticalized $F to 1080x1920"
