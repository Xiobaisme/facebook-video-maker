#!/usr/bin/env python3
"""Face-tracked auto-reframe for dracin parts (smart crop).

Reads a clean cropped cut (1280x544), detects faces at 2 fps with a Haar
cascade, builds a smoothed horizontal crop-window track that follows the
dominant face, and streams the cropped frames (rawvideo BGR24) to stdout
for ffmpeg to encode. The crop is horizontal-only (y is untouched), so
subtitle-strip coordinates in the frame are unchanged.

Usage:
  reframe-track.py <in.mp4> <crop_w> [sample_fps] < model.onnx
  e.g. reframe-track.py clean.mp4 556 2 < face_detection_yunet_2023mar.onnx \
       | ffmpeg -f rawvideo -pix_fmt bgr24 -s 556x544 -r 30 -i - -an \
       -c:v libx264 -preset fast -crf 23 reframed.mp4

Detector: YuNet (cv2.FaceDetectorYN, DNN) — OpenCV 5.x dropped the legacy
Haar CascadeClassifier from the Python bindings. YuNet also returns facial
landmarks, so the track log includes the mouth y per sample (useful to check
the subtitle band never covers a mouth).
- Target = center of the LARGEST face (close-ups dominate this drama). If two
  faces are similar in size and farther apart than the crop width, still
  center on the largest (standard auto-reframe behaviour: the crop pans
  between speakers; a fixed window cannot hold both).
- No face in a sample: hold the last known x (never jump to center).
- Smoothing: centered moving average over ~2.5 s + a deadband of 30 px, so
  the window glides instead of jittering. Crop x is clamped to [0, W-crop_w].
- Prints the track summary to stderr (faces found per sample, final x range).
"""
import os
import sys
import cv2
import numpy as np

def main():
    inp, crop_w = sys.argv[1], int(sys.argv[2])
    sample_fps = float(sys.argv[3]) if len(sys.argv) > 3 else 2.0
    model_path = sys.argv[4] if len(sys.argv) > 4 else \
        os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "models", "face_detection_yunet_2023mar.onnx")

    cap = cv2.VideoCapture(inp)
    if not cap.isOpened():
        print("ERROR: cannot open", inp, file=sys.stderr)
        return 1
    fps = cap.get(cv2.CAP_PROP_FPS) or 30.0
    W = int(cap.get(cv2.CAP_PROP_FRAME_WIDTH))
    H = int(cap.get(cv2.CAP_PROP_FRAME_HEIGHT))
    n_frames = int(cap.get(cv2.CAP_PROP_FRAME_COUNT))
    dur = n_frames / fps
    crop_w = min(crop_w, W)
    half = crop_w // 2

    detector = cv2.FaceDetectorYN_create(model_path, "", (W, H),
                                         score_threshold=0.6,
                                         nms_threshold=0.3, top_k=5)

    # --- pass 1: sample faces at sample_fps ---
    step = max(1, int(round(fps / sample_fps)))
    samples = []  # (t_seconds, face_center_x or None, mouth_y or None)
    for n in range(0, n_frames, step):
        cap.set(cv2.CAP_PROP_POS_FRAMES, n)
        ok, fr = cap.read()
        if not ok:
            break
        _, faces = detector.detect(fr)
        cx, mouth_y = None, None
        if faces is not None and len(faces):
            # faces rows: x, y, w, h, re_x, re_y, le_x, le_y, nt_x, nt_y,
            #             mouth_r_x, mouth_r_y, mouth_l_x, mouth_l_y, score
            best = max(faces, key=lambda r: r[2] * r[3])
            x, y, w, h = best[0], best[1], best[2], best[3]
            cx = x + w / 2
            mouth_y = (best[11] + best[13]) / 2
        samples.append((n / fps, cx, mouth_y))
    found = sum(1 for _, cx, _ in samples if cx is not None)
    mouths = [m for _, _, m in samples if m is not None]
    print(f"sampled {len(samples)} frames ({sample_fps} fps), faces found in "
          f"{found} ({found * 100 // max(1, len(samples))}%)", file=sys.stderr)
    if mouths:
        print(f"mouth y range in frame: {min(mouths):.0f}..{max(mouths):.0f} "
              f"(subtitle band starts at y=470 in the 544 frame)",
              file=sys.stderr)

    # --- build smoothed x(t): forward-fill gaps, moving average, deadband ---
    xs = []
    last = W // 2
    for t, cx, _ in samples:
        if cx is not None:
            last = cx
        xs.append(last)
    # centered moving average, window 5 samples (~2.5 s at 2 fps)
    k = 5
    sm = []
    for i in range(len(xs)):
        lo = max(0, i - k // 2)
        hi = min(len(xs), i + k // 2 + 1)
        sm.append(sum(xs[lo:hi]) / (hi - lo))
    # deadband: ignore moves under 30 px from the previous smoothed value
    track = []
    prev = sm[0] if sm else W // 2
    for v in sm:
        if abs(v - prev) < 30:
            track.append(prev)
        else:
            track.append(v)
            prev = v
    times = [t for t, _, _ in samples]

    def x_at(t):
        if not times:
            return W // 2 - half
        if t <= times[0]:
            cx = track[0]
        elif t >= times[-1]:
            cx = track[-1]
        else:
            i = 0
            while i + 1 < len(times) and times[i + 1] < t:
                i += 1
            t0, t1 = times[i], times[i + 1]
            a = (t - t0) / (t1 - t0) if t1 > t0 else 0
            cx = track[i] * (1 - a) + track[i + 1] * a
        return int(min(max(cx - half, 0), W - crop_w))

    # --- pass 2: stream cropped frames ---
    cap.set(cv2.CAP_PROP_POS_FRAMES, 0)
    out = sys.stdout.buffer
    n = 0
    x_min, x_max = W, 0
    while True:
        ok, fr = cap.read()
        if not ok:
            break
        x = x_at(n / fps)
        x_min, x_max = min(x_min, x), max(x_max, x)
        out.write(fr[:, x:x + crop_w].tobytes())
        n += 1
    print(f"streamed {n} frames ({n / fps:.1f}s), crop x range {x_min}..{x_max}",
          file=sys.stderr)
    cap.release()
    return 0

if __name__ == "__main__":
    sys.exit(main())
