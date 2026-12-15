#!/usr/bin/env python3
"""Print per-frame stats of a Y8 640x600 raw capture and write the last frame as PNG.
usage: raw2png.py <in.raw> <out.png> [--stretch]"""
import struct
import sys
import zlib

W, H = 640, 600


def png(path, w, h, px):
    raw = b''.join(b'\x00' + px[y * w:(y + 1) * w] for y in range(h))
    def chunk(t, b):
        return struct.pack('>I', len(b)) + t + b + struct.pack('>I', zlib.crc32(t + b) & 0xffffffff)
    with open(path, 'wb') as f:
        f.write(b'\x89PNG\r\n\x1a\n' + chunk(b'IHDR', struct.pack('>IIBBBBB', w, h, 8, 0, 0, 0, 0))
                + chunk(b'IDAT', zlib.compress(raw)) + chunk(b'IEND', b''))


data = open(sys.argv[1], 'rb').read()
n = len(data) // (W * H)
for i in range(n):
    f = data[i * W * H:(i + 1) * W * H]
    print(f"frame {i}: min={min(f)} max={max(f)} mean={sum(f) / len(f):.1f}")
last = data[(n - 1) * W * H:n * W * H]
if '--stretch' in sys.argv:
    lo, hi = min(last), max(last)
    s = 255 / max(1, hi - lo)
    last = bytes(int((p - lo) * s) for p in last)
png(sys.argv[2], W, H, last)
