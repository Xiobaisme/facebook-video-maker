#!/usr/bin/env python3
"""Tight text mask for dracin parts — v3 glyph-mask pipeline.

Reads a face-tracked reframed cut (556x544), detects the burned-in source
hardsubs (Chinese + English) with PP-OCRv3 DB text detection at 2 fps, and
writes a grayscale mask video (1080x1056, same fps/duration as the input)
that is WHITE only on the actual glyph pixels (dilated ~8px + feathered).

Why not a band/strip: the v2 cover strip (frame y=360..544) blurred the
whole lower third of the footage, softening mouths/chins and leaving a
visible horizontal seam across faces. The glyph mask blurs ONLY the text,
so faces stay sharp and there is no seam at all.

Detection details:
- PP-OCRv3 DB (opencv_zoo, cn model — detects Chinese AND Latin text).
  Input must be a multiple of 32: the 556-wide frame is right-padded to 576.
- Regions kept unless they are the YOUKU bug: skip only regions whose
  centre y < 60 AND height < 60 in the 544 frame (the bug sits at
  y~16..47, ~31 px tall, top-right). Everything else is kept — the
  subtitle zone (centre y 380..540), AND vertical side text (centre
  y~136, height ~136 px), which the old y>380 / height<=60 rules
  wrongly dropped (found 24 Nov 21:5x: two legible vertical Chinese
  characters survived at the right edge of Part 5's 30 s frame).
  Region height must be 10..200 px (a vertical-text box is ~136 px
  tall; a merged two-line sub box is ~85 px).
- Face-zone rule (added 25 Nov, Part 6): skip regions with centre
  y < 380 AND height < 100 px. The ornate headband/crown was detected
  as text at ~t=86 s of Part 6 and blurred a band across the actor's
  eyes for ~1.5 s. Real text above the subtitle zone is either the
  YOUKU bug (already skipped) or vertical side text (height ~136 px,
  kept by the height condition), so small detections up there are
  ornaments/jewellery, not subtitles.
- Temporal stability: the output mask for a frame is the UNION of the
  sample masks within +-0.5 s, so a shot cut never leaves new text
  unblurred for half a second, and a single missed detection never
  flickers the blur off. A silent shot yields an empty mask (no blur at
  all — wide shots stay fully sharp).
- Mask is built at 556x544 then scaled to the foreground size
  (1080x1056, same scale as the reframe -> fg), so it aligns exactly.

Usage: text-mask.py <reframed.mp4> <out-mask.mp4> [fg_w] [fg_h] [sample_fps]
  e.g. text-mask.py reframed.mp4 mask.mp4 1080 1056 2
Logs the text coverage to stderr (samples with text, y range).
"""
import os
import sys
import cv2
import numpy as np

MODEL = os.environ.get("FBVM_PPOCR_MODEL") or os.path.join(
    os.path.dirname(os.path.abspath(__file__)), "..", "models",
    "text_detection_cn_ppocrv3_2023may.onnx")
BUG_ZONE_Y = 60    # skip only regions whose centre y is above this AND ...
BUG_MAX_H = 60     # ... whose height is below this (the YOUKU bug: y~16..47, ~31px)
MIN_H, MAX_H = 10, 200
DILATE_PX = 8
FEATHER_SIGMA = 6


def make_detector(w, h):
    det = cv2.dnn_TextDetectionModel_DB(cv2.dnn.readNet(MODEL))
    det.setInputSize((w, h))
    det.setInputMean((123.675, 116.28, 103.53))
    det.setInputScale(1.0 / 255.0 / np.array([0.229, 0.224, 0.225]))
    det.setBinaryThreshold(0.3)
    det.setPolygonThreshold(0.5)
    det.setUnclipRatio(2.0)
    det.setMaxCandidates(200)
    return det


def main():
    inp, out_path = sys.argv[1], sys.argv[2]
    fg_w = int(sys.argv[3]) if len(sys.argv) > 3 else 1080
    fg_h = int(sys.argv[4]) if len(sys.argv) > 4 else 1056
    sample_fps = float(sys.argv[5]) if len(sys.argv) > 5 else 2.0

    cap = cv2.VideoCapture(inp)
    if not cap.isOpened():
        print("ERROR: cannot open", inp, file=sys.stderr)
        return 1
    fps = cap.get(cv2.CAP_PROP_FPS) or 30.0
    W = int(cap.get(cv2.CAP_PROP_FRAME_WIDTH))
    H = int(cap.get(cv2.CAP_PROP_FRAME_HEIGHT))
    n_frames = int(cap.get(cv2.CAP_PROP_FRAME_COUNT))
    dur = n_frames / fps

    # pad width to a multiple of 32 (right side only, x coords unchanged)
    pad_w = ((W + 31) // 32) * 32
    det = make_detector(pad_w, H)

    # --- pass 1: detect at sample_fps, one mask per sample ---
    step = max(1, int(round(fps / sample_fps)))
    sample_masks = []  # (t_seconds, mask 556x544 uint8)
    sample_times = []
    n_text = 0
    y_lo, y_hi = H, 0
    for n in range(0, n_frames, step):
        cap.set(cv2.CAP_PROP_POS_FRAMES, n)
        ok, fr = cap.read()
        if not ok:
            break
        padded = cv2.copyMakeBorder(fr, 0, 0, 0, pad_w - W,
                                    cv2.BORDER_CONSTANT, value=(0, 0, 0))
        rects, confs = det.detect(padded)
        mask = np.zeros((H, W), dtype=np.uint8)
        kept = 0
        for pts in rects:
            xs = [p[0] for p in pts]
            ys = [p[1] for p in pts]
            cx = (min(xs) + max(xs)) / 2
            cy = (min(ys) + max(ys)) / 2
            rh = max(ys) - min(ys)
            if (cy < BUG_ZONE_Y and rh < BUG_MAX_H) or rh < MIN_H or rh > MAX_H:
                continue
            if cy < 380 and rh < 100:
                # face-zone small detection: ornament/jewellery, not text
                continue
            cv2.fillPoly(mask, [np.array(pts, dtype=np.int32)], 255)
            y_lo = min(y_lo, min(ys))
            y_hi = max(y_hi, max(ys))
            kept += 1
        if kept:
            n_text += 1
            mask = cv2.dilate(mask, np.ones((2 * DILATE_PX + 1,
                                             2 * DILATE_PX + 1), np.uint8))
            mask = cv2.GaussianBlur(mask, (0, 0), FEATHER_SIGMA)
        sample_masks.append(mask)
        sample_times.append(n / fps)
    print(f"sampled {len(sample_masks)} frames ({sample_fps} fps), text in "
          f"{n_text} ({n_text * 100 // max(1, len(sample_masks))}%)",
          file=sys.stderr)
    if n_text:
        print(f"text y range in frame: {y_lo:.0f}..{y_hi:.0f} "
              f"(mouths sit at y<=415)", file=sys.stderr)

    # --- pass 2: write the mask video, union of samples within +-0.5 s ---
    fourcc = cv2.VideoWriter_fourcc(*"mp4v")
    vw = cv2.VideoWriter(out_path, fourcc, fps, (fg_w, fg_h), isColor=False)
    if not vw.isOpened():
        print("ERROR: cannot open writer", out_path, file=sys.stderr)
        return 1
    n_written = 0
    for n in range(n_frames):
        t = n / fps
        m = np.zeros((H, W), dtype=np.uint8)
        for sm, st in zip(sample_masks, sample_times):
            if abs(st - t) <= 0.5 + 1e-9:
                m = np.maximum(m, sm)
        if np.any(m):
            m = cv2.resize(m, (fg_w, fg_h), interpolation=cv2.INTER_LINEAR)
        else:
            m = np.zeros((fg_h, fg_w), dtype=np.uint8)
        vw.write(m)
        n_written += 1
    vw.release()
    cap.release()
    print(f"wrote {n_written} mask frames ({n_written / fps:.1f}s) -> {out_path}",
          file=sys.stderr)
    return 0


if __name__ == "__main__":
    sys.exit(main())
