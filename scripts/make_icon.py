#!/usr/bin/env python3
"""Generate the 1024x1024 app icon (pure stdlib, no Pillow required)."""
import math
import os
import struct
import zlib

SIZE = 1024
OUT = os.path.join(
    os.path.dirname(os.path.abspath(__file__)),
    "..", "LaoBa", "Resources", "Assets.xcassets", "AppIcon.appiconset", "AppIcon.png",
)


def blend(c1, c2, t):
    return (c1[0] + (c2[0] - c1[0]) * t, c1[1] + (c2[1] - c1[1]) * t, c1[2] + (c2[2] - c1[2]) * t)


def inside_triangle(x, y, a, b, c):
    def sign(p1, p2, p3):
        return (p1[0] - p3[0]) * (p2[1] - p3[1]) - (p2[0] - p3[0]) * (p1[1] - p3[1])
    d1 = sign((x, y), a, b)
    d2 = sign((x, y), b, c)
    d3 = sign((x, y), c, a)
    neg = (d1 < 0) or (d2 < 0) or (d3 < 0)
    pos = (d1 > 0) or (d2 > 0) or (d3 > 0)
    return not (neg and pos)


def pixel(x, y):
    # Background diagonal gradient: #0A84FF -> #4E5CF5 -> #7D6BFF
    t = (x + y) / (2.0 * SIZE)
    if t < 0.55:
        bg = blend((10, 132, 255), (78, 92, 245), t / 0.55)
    else:
        bg = blend((78, 92, 245), (125, 107, 255), (t - 0.55) / 0.45)
    # Subtle radial highlight top-left
    hl = max(0.0, 1.0 - math.hypot(x - 240, y - 200) / 620.0)
    bg = blend(bg, (150, 215, 255), 0.22 * hl)

    r, g, b = bg
    # Pin geometry
    cx, cy, pr = 512.0, 430.0, 186.0
    in_circle = (x - cx) ** 2 + (y - cy) ** 2 <= pr * pr
    in_tail = inside_triangle(x, y, (340.0, 505.0), (684.0, 505.0), (512.0, 826.0))
    if in_circle or in_tail:
        # White glassy pin with soft vertical shading
        shade = 1.0 - 0.10 * (y / SIZE)
        pin = (255 * shade, 255 * shade, 255 * shade)
        hole = (x - cx) ** 2 + (y - cy) ** 2 <= 84.0 * 84.0
        if hole:
            # Inner dot keeps the gradient but deeper
            r, g, b = blend((6, 96, 220), (64, 74, 220), t)
        else:
            # soft inner shadow near the hole rim
            d = math.hypot(x - cx, y - cy)
            edge = max(0.0, 1.0 - (d - 84.0) / 26.0)
            k = 0.16 * edge
            r, g, b = blend(pin, (80, 120, 255), k)
    return (int(max(0, min(255, r))), int(max(0, min(255, g))), int(max(0, min(255, b))))


def main():
    raw = bytearray()
    for y in range(SIZE):
        raw.append(0)  # filter type 0
        for x in range(SIZE):
            raw.extend(pixel(x + 0.5, y + 0.5))

    def chunk(tag, data):
        return struct.pack(">I", len(data)) + tag + data + struct.pack(">I", zlib.crc32(tag + data) & 0xFFFFFFFF)

    png = b"\x89PNG\r\n\x1a\n"
    png += chunk(b"IHDR", struct.pack(">IIBBBBB", SIZE, SIZE, 8, 2, 0, 0, 0))
    png += chunk(b"IDAT", zlib.compress(bytes(raw), 9))
    png += chunk(b"IEND", b"")

    out = os.path.normpath(OUT)
    os.makedirs(os.path.dirname(out), exist_ok=True)
    with open(out, "wb") as f:
        f.write(png)
    print("icon written:", out, len(png), "bytes")


if __name__ == "__main__":
    main()
