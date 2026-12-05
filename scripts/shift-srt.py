#!/usr/bin/env python3
"""shift-srt.py — cut a part-window SRT from a full-video SRT, shifted to part time.

Usage: shift-srt.py <full.srt> <start_sec> <dur_sec> <out.srt>

Rules (dracin SUBTITLE RULE, binding):
- Only cues overlapping [start, start+dur) are kept; timestamps shifted by -start.
- ONE LINE per cue, max 40 chars. A cue that would be longer is split into
  sequential 1-line cues at a natural phrase break (space near the middle),
  each at least 0.4s long; the cue's time span is split proportionally.
- Multi-line source cues are joined with a space first, then split the same way.
- Cues are clipped to [0, dur]; cues shorter than 0.4s after clipping are dropped
  (unless the whole part would end up empty, in which case keep them as-is).
- Output is a valid SRT (index, HH:MM:SS,mmm --> HH:MM:SS,mmm, one line).
"""
import re
import sys

MAX_LEN = 40
MIN_DUR = 0.4


def parse_ts(s):
    m = re.match(r"(\d+):(\d\d):(\d\d)[,.](\d+)", s.strip())
    h, mi, sec, ms = (int(x) for x in m.groups())
    return h * 3600 + mi * 60 + sec + ms / 1000.0


def fmt_ts(t):
    t = max(0.0, t)
    ms = int(round(t * 1000))
    return "%02d:%02d:%02d,%03d" % (ms // 3600000, (ms // 60000) % 60,
                                   (ms // 1000) % 60, ms % 1000)


def parse_srt(path):
    with open(path, encoding="utf-8-sig") as f:
        text = f.read()
    cues = []
    for block in re.split(r"\n\s*\n", text.strip()):
        lines = [ln for ln in block.strip().splitlines() if ln.strip()]
        if len(lines) < 2:
            continue
        # first line may be an index; find the timestamp line
        ts_i = next((i for i, ln in enumerate(lines) if "-->" in ln), None)
        if ts_i is None:
            continue
        a, b = lines[ts_i].split("-->")
        body = " ".join(ln.strip() for ln in lines[ts_i + 1:])
        body = re.sub(r"<[^>]+>", "", body)  # strip any html-ish tags
        body = re.sub(r"\s+", " ", body).strip()
        if body:
            cues.append((parse_ts(a), parse_ts(b), body))
    return cues


def split_long(text, start, end):
    """Split text into <=40-char one-line chunks; split the time span evenly."""
    if len(text) <= MAX_LEN:
        return [(start, end, text)]
    words = text.split(" ")
    chunks, cur = [], ""
    for w in words:
        cand = (cur + " " + w).strip()
        if len(cand) <= MAX_LEN:
            cur = cand
        else:
            if cur:
                chunks.append(cur)
            cur = w
    if cur:
        chunks.append(cur)
    # A single over-long word: hard-split it.
    out = []
    for c in chunks:
        while len(c) > MAX_LEN:
            out.append(c[:MAX_LEN])
            c = c[MAX_LEN:]
        if c:
            out.append(c)
    n = len(out)
    total = end - start
    res = []
    for i, c in enumerate(out):
        s = start + total * i / n
        e = start + total * (i + 1) / n
        if e - s < MIN_DUR and n > 1:
            e = s + MIN_DUR
        res.append((s, e, c))
    return res


def main():
    full, start, dur, out_path = sys.argv[1], float(sys.argv[2]), float(sys.argv[3]), sys.argv[4]
    end = start + dur
    kept = []
    for a, b, body in parse_srt(full):
        if b <= start or a >= end:
            continue
        a2, b2 = max(a, start) - start, min(b, end) - start
        if b2 - a2 < MIN_DUR:
            # keep very short cues only if they are fully inside the window
            if a >= start and b <= end:
                kept.append((a2, b2, body))
            continue
        kept.extend(split_long(body, a2, b2))
    kept.sort(key=lambda c: c[0])
    with open(out_path, "w", encoding="utf-8") as f:
        for i, (a, b, body) in enumerate(kept, 1):
            f.write("%d\n%s --> %s\n%s\n\n" % (i, fmt_ts(a), fmt_ts(b), body))
    print("wrote %s: %d cues from %s (window %.0f-%.0fs)" % (out_path, len(kept), full, start, end))


if __name__ == "__main__":
    main()
