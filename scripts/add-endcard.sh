#!/usr/bin/env bash
# add-endcard.sh — append a freeze-frame end card to a 9:16 dracin part.
#
# END-CARD RULE (user order 1 Dec 05:10 WIB): every dracin video from Part 6
# onward ends with an outro: FREEZE the last frame + darken it slightly.
#   LEFT: big circular profile picture (PP)
#   RIGHT: two lines of text (team line + next-part line)
#   BOTTOM: follow arrow + comment CTA line
#   AUDIO: a soft female AI voiceover (standard voice: Lily, avocado_v2:Lily)
#          over the outro. The outro runs as long as the voiceover needs
#          (min 3s) — the line is ~6s at a gentle pace, so the freeze is
#          ~6s, NOT exactly 3s; a 2x-speed read would destroy the soft
#          delivery. Drama audio is MUTED during the outro (voiceover only).
#
# Usage:
#   add-endcard.sh <part_mp4> <pp_image> <voiceover_mp3> <team_text> <next_text> <comment_text> <out_mp4>
#     part_mp4     finished part video, must be 1080x1920 (e.g. Part 6, 900s)
#     pp_image     profile picture (any square-ish image; Facebook PP is
#                  e.g. assets/profile-picture.jpg, 200x200)
#     voiceover_mp3  TTS voiceover for this part (Lily, language id).
#                  Empty string "" = silent 3s outro (fallback only).
#     team_text    right-side line 1, e.g. "TIM WEN SHINING"
#     next_text    right-side line 2, e.g. "Part 7 besok pagi"
#     comment_text bottom CTA text AFTER the follow arrow, e.g.
#                  "komen CERAI / BERTAHAN" -> rendered as
#                  "↓ Follow  •  komen CERAI / BERTAHAN"
#     out_mp4      output file (a NEW file; the input part is never modified)
#     [freeze_at]  optional seconds: freeze THIS frame instead of the last
#                  one (use when the part ends on fade-to-black / a credits
#                  card, e.g. Part 10 finale: 890)
#
# Layout (1080x1920): PP circle 360px at (60,780); texts at x=460
# (line1 64px bold, line2 52px); CTA centred at y=1700, auto-fit <=48px (Part 8 fix: long CTA clipped at 48px).
# Font: Noto Sans Bold. All on-screen text must be Indonesian.
#
# WORDS RULE (user reinforcement 1 Dec 05:12 WIB): the words on the end card
# (team name, next-part text, comment options, voiceover line) are derived
# FRESH from each part's own story + the next part's real slot. NEVER copy
# one part's example words verbatim onto another drama or part. The Part 6
# values (TIM WEN SHINING / Part 7 besok pagi / CERAI / BERTAHAN) are the
# adaptation for Part 6 ONLY.
#
# Build: last frame frozen + darkened (eq brightness -0.10), PP + texts
# overlaid, voiceover muxed, concatenated with the part via the concat
# demuxer with stream copy (fast, no re-encode); falls back to a full
# re-encode concat if the stream copy fails. Verifies the output
# (1080x1920, duration = part + outro within 0.5s) before finishing.
set -euo pipefail

PART="$1"; PP="$2"; VO="${3:-}"; TEAM="$4"; NEXT="$5"; COMMENT="$6"; OUT="$7"
FREEZE_AT="${8:-}"   # optional: freeze frame at this second instead of the last frame (e.g. when the film fades to black / ends on a credits card)
FONT="${FBVM_FONT:-/usr/share/fonts/truetype/noto/NotoSans-Bold.ttf}"
FONT_CTA="${FBVM_FONT_CTA:-/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf}"  # Noto lacks U+2193 ↓; DejaVu has it

for f in "$PART" "$PP"; do [ -f "$f" ] || { echo "add-endcard: missing file: $f" >&2; exit 1; }; done
[ -f "$FONT" ] || { echo "add-endcard: font missing: $FONT" >&2; exit 1; }

PW=$(ffprobe -v error -select_streams v:0 -show_entries stream=width,height,r_frame_rate -of csv=p=0 "$PART")
W=$(echo "$PW" | cut -d, -f1); H=$(echo "$PW" | cut -d, -f2)
FPS=$(echo "$PW" | cut -d, -f3 | awk -F/ '{printf "%g", $1/$2}')
DUR=$(ffprobe -v error -show_entries format=duration -of csv=p=0 "$PART")
# Audio params of the part (the outro audio MUST match them exactly:
# a 44.1kHz part + 48kHz outro makes the concat demuxer stretch the audio).
A_SR=$(ffprobe -v error -select_streams a:0 -show_entries stream=sample_rate -of csv=p=0 "$PART" 2>/dev/null || true)
A_CH=$(ffprobe -v error -select_streams a:0 -show_entries stream=channels -of csv=p=0 "$PART" 2>/dev/null || true)
[ "$W" = "1080" ] && [ "$H" = "1920" ] || { echo "add-endcard: part must be 1080x1920, got ${W}x${H}" >&2; exit 1; }

if [ -n "$VO" ] && [ -f "$VO" ]; then
  VO_DUR=$(ffprobe -v error -show_entries format=duration -of csv=p=0 "$VO")
else
  VO_DUR=0; VO=""
  echo "add-endcard: no voiceover — silent 3s outro" >&2
fi
OUTRO=$(python3 -c "import math; print(max(3.0, math.ceil(float('$VO_DUR')*10)/10))")
echo "add-endcard: part ${DUR}s @ ${FPS}fps, voiceover ${VO_DUR}s -> outro ${OUTRO}s"

TMP=$(mktemp -d /tmp/endcard.XXXXXX)
trap 'rm -rf "$TMP"' EXIT

# 1. Freeze frame: last frame by default, or the chosen timestamp.
if [ -n "$FREEZE_AT" ]; then
  echo "add-endcard: freeze frame at ${FREEZE_AT}s (not last frame)" >&2
  ffmpeg -v error -y -ss "$FREEZE_AT" -i "$PART" -frames:v 1 "$TMP/last.png"
else
  ffmpeg -v error -y -sseof -0.05 -i "$PART" -frames:v 1 "$TMP/last.png"
fi

# 2. Circular PP with a white ring (PIL).
python3 - "$PP" "$TMP/pp.png" <<'PYEOF'
import sys
from PIL import Image, ImageDraw
src = Image.open(sys.argv[1]).convert("RGBA").resize((360, 360), Image.LANCZOS)
out = Image.new("RGBA", (360, 360), (0, 0, 0, 0))
d = ImageDraw.Draw(out)
d.ellipse((0, 0, 359, 359), fill=(255, 255, 255, 255))          # white ring
mask = Image.new("L", (360, 360), 0)
ImageDraw.Draw(mask).ellipse((8, 8, 351, 351), fill=255)        # inner photo
out.paste(src, (0, 0), mask)
out.save(sys.argv[2])
PYEOF

# 3. Text lines via files (avoids drawtext shell-escaping issues).
printf '%s' "$TEAM" > "$TMP/team.txt"
printf '%s' "$NEXT" > "$TMP/next.txt"
printf '↓ Follow  •  %s' "$COMMENT" > "$TMP/cta.txt"

# Auto-fit CTA fontsize so the full line fits inside the 1080px frame
# (Part 8 proved 48px clips a long CTA: 1124px wide). Cap width at 1000px.
CTA_FS=$(python3 -c "
from PIL import ImageFont
s = open('$TMP/cta.txt', encoding='utf-8').read()
for size in range(48, 23, -1):
    f = ImageFont.truetype('$FONT_CTA', size)
    if f.getlength(s) <= 1000:
        print(size); break
else:
    print(24)
")
echo "add-endcard: CTA fontsize $CTA_FS"

# 4. Outro segment: frozen darkened frame + PP + texts + voiceover audio.
if [ -n "$A_SR" ]; then
  if [ -n "$VO" ]; then
    AUDIO_IN=(-i "$VO"); AUDIO_MAP=(-map 2:a)
  else
    [ "$A_CH" = "1" ] && CL="mono" || CL="stereo"
    AUDIO_IN=(-f lavfi -i "anullsrc=r=$A_SR:cl=$CL"); AUDIO_MAP=(-map 2:a)
  fi
  A_ENC=(-c:a aac -b:a 128k -ar "$A_SR" -ac "$A_CH")
  A_FILT=(-af "volume=1.8")   # TTS voiceover is quiet; +~5dB, still soft, no clipping
else
  AUDIO_IN=(); AUDIO_MAP=(); A_ENC=(-an); A_FILT=()
fi
ffmpeg -v error -y -framerate "$FPS" -loop 1 -t "$OUTRO" -i "$TMP/last.png" \
  -i "$TMP/pp.png" "${AUDIO_IN[@]}" -filter_complex \
  "[0:v]eq=brightness=-0.10:saturation=0.95,scale=1080:1920,setsar=1[bg];[bg][1:v]overlay=60:780[pp];[pp]drawtext=fontfile=$FONT:textfile=$TMP/team.txt:fontsize=64:fontcolor=white:borderw=2:bordercolor=black:x=460:y=860,drawtext=fontfile=$FONT:textfile=$TMP/next.txt:fontsize=52:fontcolor=white:borderw=2:bordercolor=black:x=460:y=945,drawtext=fontfile=$FONT_CTA:textfile=$TMP/cta.txt:fontsize=$CTA_FS:fontcolor=white:borderw=2:bordercolor=black:x=(w-text_w)/2:y=1700,format=yuv420p[v]" \
  -map "[v]" "${AUDIO_MAP[@]}" -t "$OUTRO" "${A_FILT[@]}" \
  -c:v libx264 -preset fast -crf 20 "${A_ENC[@]}" "$TMP/outro.mp4"

# 5. Concatenate part + outro (stream copy; re-encode fallback).
printf "file '%s'\nfile '%s'\n" "$(realpath "$PART")" "$TMP/outro.mp4" > "$TMP/list.txt"
if ! ffmpeg -v error -y -f concat -safe 0 -i "$TMP/list.txt" -c copy "$OUT" 2>"$TMP/concat.err"; then
  echo "add-endcard: stream-copy concat failed, falling back to re-encode" >&2
  cat "$TMP/concat.err" >&2
  if [ -n "$A_SR" ]; then
    ffmpeg -v error -y -i "$PART" -i "$TMP/outro.mp4" -filter_complex \
      "[0:v][0:a][1:v][1:a]concat=n=2:v=1:a=1[v][a]" -map "[v]" -map "[a]" \
      -c:v libx264 -preset fast -crf 20 -c:a aac -b:a 128k "$OUT"
  else
    ffmpeg -v error -y -i "$PART" -i "$TMP/outro.mp4" -filter_complex \
      "[0:v][1:v]concat=n=2:v=1:a=0[v]" -map "[v]" \
      -c:v libx264 -preset fast -crf 20 "$OUT"
  fi
fi

# 6. Verify output.
OW=$(ffprobe -v error -select_streams v:0 -show_entries stream=width,height -of csv=p=0 "$OUT")
ODUR=$(ffprobe -v error -show_entries format=duration -of csv=p=0 "$OUT")
ADUR=$(ffprobe -v error -select_streams a:0 -show_entries stream=duration -of csv=p=0 "$OUT" 2>/dev/null || true)
EXP=$(python3 -c "print(float('$DUR')+float('$OUTRO'))")
OK=$(python3 -c "
import sys
exp=float('$EXP')
ok=abs(float('$ODUR')-exp)<=0.5
adur='$ADUR'
if adur:
    ok = ok and abs(float(adur)-exp)<=0.5
print('ok' if ok else 'BAD')")
echo "add-endcard: out $OUT ($OW, ${ODUR}s, audio ${ADUR:-none}s, expected ~${EXP}s) duration-check=$OK"
[ "$OW" = "1080,1920" ] || { echo "add-endcard: output size wrong: $OW" >&2; exit 1; }
[ "$OK" = "ok" ] || { echo "add-endcard: output duration wrong" >&2; exit 1; }
echo "add-endcard: DONE $OUT"
