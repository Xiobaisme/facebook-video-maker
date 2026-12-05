#!/usr/bin/env python3
"""Apply the Xiobaii logo watermark (top-right, transparent) to an image, in place.
Usage: apply-watermark.py <image.jpg|png>
Watermark: your transparent PNG logo — set FBVM_WATERMARK or place it at
assets/watermark.png (not shipped — supply your own).
Size: width 14% of the image width. Margin: 3% of image width. Opacity 0.88.
Safe to run on an already-watermarked file? NO — run once per image, on the fresh file.
"""
import os
import sys
from PIL import Image

_HERE = os.path.dirname(os.path.abspath(__file__))
WM = os.environ.get('FBVM_WATERMARK') or os.path.join(_HERE, '..', 'assets', 'watermark.png')

def main():
    path = sys.argv[1]
    if not os.path.isfile(WM):
        print('apply-watermark: no watermark image. Set FBVM_WATERMARK or place your transparent PNG logo at assets/watermark.png', file=sys.stderr)
        return 1
    base = Image.open(path).convert('RGB')
    wm = Image.open(WM)
    target_w = int(base.width * 0.14)
    scale = target_w / wm.width
    wm2 = wm.resize((target_w, int(wm.height * scale)), Image.LANCZOS)
    alpha = wm2.split()[3].point(lambda p: int(p * 0.88))
    wm2.putalpha(alpha)
    margin = int(base.width * 0.03)
    base.paste(wm2, (base.width - wm2.width - margin, margin), wm2)
    base.save(path, quality=92)
    print(f'watermarked {path} ({base.width}x{base.height}, wm {wm2.width}x{wm2.height} at top-right)')

if __name__ == '__main__':
    main()
