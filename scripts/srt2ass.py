#!/usr/bin/env python3
"""Convert an SRT to ASS with an explicit PlayRes + style.

ffmpeg's subtitles filter feeds SRT to libass with the default PlayRes
384x288, which scales every Fontsize by frame_height/288 (e.g. 3.67x on a
1056-tall frame) — the reason Fontsize=30 rendered at ~110px. Writing the
ASS ourselves with PlayRes = the frame size makes Fontsize render at its
true pixel size.

Usage: srt2ass.py <in.srt> <out.ass> <playres_w> <playres_h> [fontsize] [marginv]
Defaults: fontsize 42, marginv 16.
Style: Noto Sans Bold, white with black outline, bottom-center (Alignment 2).
"""
import sys
import re


def srt_time_to_ass(t):
    # 00:00:03,400 -> 0:00:03.40
    m = re.match(r"(\d+):(\d+):(\d+),(\d+)", t)
    h, mi, s, ms = map(int, m.groups())
    return f"{h}:{mi:02d}:{s:02d}.{ms // 10:02d}"


def main():
    inp, outp = sys.argv[1], sys.argv[2]
    pw, ph = int(sys.argv[3]), int(sys.argv[4])
    fontsize = sys.argv[5] if len(sys.argv) > 5 else "42"
    marginv = sys.argv[6] if len(sys.argv) > 6 else "16"
    raw = open(inp, encoding="utf-8").read().strip()
    blocks = [b for b in raw.split("\n\n") if b.strip()]
    header = (
        "[Script Info]\n"
        "ScriptType: v4.00+\n"
        f"PlayResX: {pw}\n"
        f"PlayResY: {ph}\n"
        "WrapStyle: 0\n"
        "ScaledBorderAndShadow: yes\n"
        "\n"
        "[V4+ Styles]\n"
        "Format: Name, Fontname, Fontsize, PrimaryColour, SecondaryColour, "
        "OutlineColour, BackColour, Bold, Italic, Underline, StrikeOut, "
        "ScaleX, ScaleY, Spacing, Angle, BorderStyle, Outline, Shadow, "
        "Alignment, MarginL, MarginR, MarginV, Encoding\n"
        f"Style: Default,Noto Sans Bold,{fontsize},&H00FFFFFF,&H000000FF,"
        f"&H00000000,&H00000000,0,0,0,0,100,100,0,0,1,1.5,0,2,20,20,{marginv},1\n"
        "\n"
        "[Events]\n"
        "Format: Layer, Start, End, Style, Name, MarginL, MarginR, MarginV, "
        "Effect, Text\n"
    )
    lines = [header]
    for b in blocks:
        parts = b.split("\n")
        times = parts[1]
        start, end = [t.strip() for t in times.split("-->")]
        text = "\\N".join(p.strip() for p in parts[2:])
        lines.append(
            f"Dialogue: 0,{srt_time_to_ass(start)},{srt_time_to_ass(end)},"
            f"Default,,0,0,0,,{text}"
        )
    open(outp, "w", encoding="utf-8").write("\n".join(lines) + "\n")
    print(f"wrote {outp}: {len(blocks)} cues, PlayRes {pw}x{ph}, "
          f"Fontsize {fontsize}, MarginV {marginv}")


if __name__ == "__main__":
    main()
