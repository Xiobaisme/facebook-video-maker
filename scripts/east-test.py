#!/usr/bin/env python3
"""Quick EAST text-detection test on one frame (dracin hardsubs)."""
import os
import sys
import cv2
import numpy as np


def decode(scores, geometry, thresh):
    """Decode EAST outputs into rotated rects (OpenCV sample algorithm)."""
    rects, confs = [], []
    h, w = scores.shape
    for y in range(h):
        s_row = scores[y]
        x0 = geometry[0, y]
        x1 = geometry[1, y]
        x2 = geometry[2, y]
        x3 = geometry[3, y]
        ang = geometry[4, y]
        for x in range(w):
            if s_row[x] < thresh:
                continue
            ox, oy = x * 4.0, y * 4.0
            a, b = np.cos(ang[x]), np.sin(ang[x])
            p1x = ox + a * x1[x] + b * x2[x]
            p1y = oy - b * x1[x] + a * x2[x]
            p3x = ox - a * x3[x] - b * x0[x]
            p3y = oy + b * x3[x] - a * x0[x]
            rects.append(((p1x, p1y), (p3x, p3y)))
            confs.append(float(s_row[x]))
    return rects, confs


def detect(net, frame, thresh=0.5, nms_thresh=0.4):
    """Return list of (x, y, w, h, score) axis-aligned boxes in frame coords."""
    H, W = frame.shape[:2]
    inp_w = (W // 32) * 32
    inp_h = (H // 32) * 32
    blob = cv2.dnn.blobFromImage(frame, 1.0, (inp_w, inp_h),
                                 (123.68, 116.78, 103.94),
                                 swapRB=True, crop=False)
    net.setInput(blob)
    scores, geometry = net.forward(
        ["feature_fusion/Conv_7/Sigmoid", "feature_fusion/concat_3"])
    rects, confs = decode(scores[0, 0], geometry[0], thresh)
    boxes = []
    for (p1, p3), c in zip(rects, confs):
        x1, y1 = min(p1[0], p3[0]), min(p1[1], p3[1])
        x2, y2 = max(p1[0], p3[0]), max(p1[1], p3[1])
        # scale back to frame coords
        boxes.append([int(x1 * W / inp_w), int(y1 * H / inp_h),
                      int((x2 - x1) * W / inp_w), int((y2 - y1) * H / inp_h)])
    idxs = cv2.dnn.NMSBoxes(boxes, confs, thresh, nms_thresh)
    out = []
    for i in idxs:
        i = int(i)
        x, y, w, h = boxes[i]
        out.append((x, y, w, h, confs[i]))
    return out


if __name__ == "__main__":
    frame_path = sys.argv[1]
    out_path = sys.argv[2]
    frame = cv2.imread(frame_path)
    model = os.environ.get("FBVM_EAST_MODEL") or os.path.join(
        os.path.dirname(os.path.abspath(__file__)), "..", "models",
        "frozen_east_text_detection.pb")
    if not os.path.isfile(model):
        print("east-test: EAST model not found at " + model + ". Download frozen_east_text_detection.pb\n  (OpenCV samples/dnn/text_detection) or set FBVM_EAST_MODEL.", file=sys.stderr)
        sys.exit(1)
    net = cv2.dnn.readNet(model)
    boxes = detect(net, frame)
    print(f"{len(boxes)} boxes:")
    for x, y, w, h, s in sorted(boxes, key=lambda b: (b[1], b[0])):
        print(f"  x={x} y={y} w={w} h={h} score={s:.2f}")
        cv2.rectangle(frame, (x, y), (x + w, y + h), (0, 0, 255), 2)
    cv2.imwrite(out_path, frame)
    print("wrote", out_path)
