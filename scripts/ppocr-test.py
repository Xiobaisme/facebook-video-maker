#!/usr/bin/env python3
"""Quick PP-OCRv3 DB text-detection test on one frame (dracin hardsubs)."""
import os
import sys
import cv2
import numpy as np

MODEL = os.environ.get("FBVM_PPOCR_MODEL") or os.path.join(
    os.path.dirname(os.path.abspath(__file__)), "..", "models",
    "text_detection_cn_ppocrv3_2023may.onnx")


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


if __name__ == "__main__":
    frame = cv2.imread(sys.argv[1])
    h, w = frame.shape[:2]
    det = make_detector(w, h)
    rects, confs = det.detect(frame)
    print(f"{len(rects)} regions:")
    for pts, c in sorted(zip(rects, confs), key=lambda r: (min(p[1] for p in r[0]), min(p[0] for p in r[0]))):
        xs = [p[0] for p in pts]
        ys = [p[1] for p in pts]
        print(f"  x={min(xs):.0f}..{max(xs):.0f} y={min(ys):.0f}..{max(ys):.0f} conf={c:.2f}")
        cv2.polylines(frame, [np.array(pts, dtype=np.int32)], True, (0, 0, 255), 2)
    cv2.imwrite(sys.argv[2], frame)
    print("wrote", sys.argv[2])
