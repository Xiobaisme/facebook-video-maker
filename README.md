# Facebook Video Maker

Turn drama clips into 9:16 vertical videos (1080x1920) ready for Facebook Reels:
face-tracked reframing, burned-in subtitle replacement, and end cards — all
with ffmpeg + OpenCV, no cloud service needed.

## Features

- **Vertical pipeline (v3)** — `make-part-vertical.sh`: cuts a part from a
  landscape source, crops the letterbox, reframes with a face-tracked smart
  crop (YuNet), hides the source's burned-in hardsubs with a tight per-glyph
  mask (PP-OCRv3 DB text detection — faces and mouths stay sharp, no seam),
  burns translated subtitles from SRT, and feathers the footage edges into a
  blurred background. No black bars.
- **v2 pipeline** — `make-part-vertical-v2.sh`: the earlier strip-cover
  variant (whole lower-third blur), kept for reference.
- **Native-vertical pipeline** — `make-part-vertical-native.sh`: for sources
  already shot 9:16 (720x1280) with subtitles burned in — cut + upscale +
  watermark only, no reframe or masking.
- **End cards** — `add-endcard.sh`: freeze-frame outro with a circular
  profile picture, team / next-part text, follow + comment CTA, and an
  optional voiceover (outro length follows the voiceover).
- **Subtitles** — `srt2ass.py` (SRT → ASS with true pixel font sizes) and
  `shift-srt.py` (cut a part-window SRT, one line per cue, max 40 chars).
- **Watermarking** — `watermark-video.sh` (video, top-right 140px) and
  `apply-watermark.py` (images, 14% width).
- **Helpers** — `verticalize-reel.sh` (simple blurred-background verticalize),
  `reframe-track.py`, `text-mask.py`, plus `ppocr-test.py` / `east-test.py`
  to test text detection on a single frame.

## Requirements

- **ffmpeg** 8.x with `ffprobe` (`libx264`, `subtitles` filter)
- **Python 3.10+** with a venv containing `opencv-python`, `numpy`, `Pillow`
  (see `requirements.txt`)
- **Fonts**: Noto Sans Bold (subtitles + end cards) and DejaVu Sans Bold
  (the CTA line needs the ↓ glyph, which Noto lacks)
- The ONNX models in `models/` are included (YuNet face detection,
  PP-OCRv3 DB text detection, Haar cascade, edge-feather mask)

## Install

```bash
git clone https://github.com/<you>/facebook-video-maker.git
cd facebook-video-maker
python3 -m venv .venv
source .venv/bin/activate
pip install -r requirements.txt
cp .env.example .env   # then edit the paths for your machine
```

## Configure (.env)

| Variable | What it is |
| --- | --- |
| `FBVM_PYTHON` | Python with `opencv-python` + `numpy` (e.g. your venv's `bin/python`). Default: `python3` |
| `FBVM_WATERMARK` | Your transparent PNG logo for the top-right watermark. Default: `assets/watermark.png` |
| `FBVM_EAST_MODEL` | Path to `frozen_east_text_detection.pb` — only used by `east-test.py` |
| `FBVM_FONT` | Bold TTF for end-card text. Default: Noto Sans Bold |
| `FBVM_FONT_CTA` | Bold TTF with the ↓ glyph. Default: DejaVu Sans Bold |

No secrets are needed — these are local paths only. A real `.env` is never
committed (see `.gitignore`).

Your watermark logo is **not** shipped: place a transparent PNG at
`assets/watermark.png` or point `FBVM_WATERMARK` at your file.

The EAST text-detection model (`frozen_east_text_detection.pb`, ~96 MB) is
also not shipped. It is only needed for `east-test.py`; download it from the
OpenCV repository (`samples/dnn/text_detection/`) or set `FBVM_EAST_MODEL`.

## Usage

```bash
# 1. Prepare a translated SRT for the part (one line per cue, max 40 chars)
python3 scripts/shift-srt.py full-video.srt 90 90 part01.srt

# 2a. Landscape source -> 9:16 vertical part (v3 pipeline)
bash scripts/make-part-vertical.sh source.mp4 90 part01.srt part01.mp4

# 2b. Native-vertical source (already 9:16, subs burned in)
bash scripts/make-part-vertical-native.sh source-vertical.mp4 0 part01.mp4 90

# 3. End card (profile picture, voiceover mp3, team/next/comment text)
bash scripts/add-endcard.sh part01.mp4 assets/profile-picture.jpg voiceover.mp3 \
  "TIM [NAMA HEROINE]" "Part 2 malam ini" "komen CERAI / BERTAHAN" part01-final.mp4

# Helpers
bash scripts/verticalize-reel.sh clip.mp4          # simple blurred-bg verticalize
bash scripts/watermark-video.sh clip.mp4           # watermark only
python3 scripts/apply-watermark.py image.jpg       # watermark an image
python3 scripts/srt2ass.py in.srt out.ass 1080 1056 50 64
```

`make-part-vertical.sh` takes optional positional args after the output file:
`[box_y] [box_h] [crop] [crop_w] [credits_from] [dur] [credits_full]` —
`box_y`/`box_h` is the hardsub strip measured in the cropped frame (measure
per video, never reuse blindly); `crop_w` defaults to 556 (footage is 55% of
canvas height); `dur` defaults to 90 seconds.

Subtitle style: Noto Sans Bold, white with black outline, bottom-center.
SRT rule enforced by `shift-srt.py`: one line per cue, max 40 characters.

## Project structure

```
facebook-video-maker/
  scripts/   the pipeline (bash + python, see Usage)
  models/    YuNet + PP-OCRv3 DB models, Haar cascade, edge-feather mask
  docs/      creative prompt doc for companion image posts
  assets/    your watermark.png / profile picture go here (not committed)
```

## Notes

- The v3 glyph mask blurs only the actual subtitle glyphs (dilated ~8px +
  feathered), so mouths and chins stay sharp. The mask is the union of
  samples within ±0.5 s, so a shot cut never leaves new text unblurred.
- The reframe track is smoothed (~2.5 s moving average + 30 px deadband) so
  the crop window glides instead of jittering; with no face it holds the
  last position.
- Rendered videos, sources, subtitles and logs are gitignored — this repo
  holds source code only.

## Disclaimer

The hardsub-cover and watermark scripts are only for content you own or
have permission to use. Do not use them to repost, alter, or re-upload
other people's videos without authorization.

## Contributors

- Claude Code (Anthropic)

## License

This project is licensed under the MIT License — see [LICENSE](LICENSE).
