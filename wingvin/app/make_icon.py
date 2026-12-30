#!/usr/bin/env python3
"""Generates wingvin/app/revise.ico: crisp multi-size geometric 'R' prism icon (no neon/glow)."""
import math
import struct
import zlib
from pathlib import Path


def png_bytes(w: int, h: int, rgba: bytes) -> bytes:
    def chunk(tag: bytes, data: bytes) -> bytes:
        return struct.pack(">I", len(data)) + tag + data + struct.pack(">I", zlib.crc32(tag + data) & 0xFFFFFFFF)

    raw = bytearray()
    stride = w * 4
    for y in range(h):
        raw.append(0)
        raw.extend(rgba[y * stride : (y + 1) * stride])
    ihdr = struct.pack(">IIBBBBB", w, h, 8, 6, 0, 0, 0)
    return b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", ihdr) + chunk(b"IDAT", zlib.compress(bytes(raw), 9)) + chunk(b"IEND", b"")


def point_in_poly(px: float, py: float, poly: list[tuple[float, float]]) -> bool:
    inside = False
    n = len(poly)
    j = n - 1
    for i in range(n):
        xi, yi = poly[i]
        xj, yj = poly[j]
        if ((yi > py) != (yj > py)) and (px < (xj - xi) * (py - yi) / (yj - yi + 1e-12) + xi):
            inside = not inside
        j = i
    return inside


def rounded_rect_sdf(px: float, py: float, x0: float, y0: float, x1: float, y1: float, r: float) -> float:
    cx = (x0 + x1) * 0.5
    cy = (y0 + y1) * 0.5
    hx = (x1 - x0) * 0.5 - r
    hy = (y1 - y0) * 0.5 - r
    dx = abs(px - cx) - hx
    dy = abs(py - cy) - hy
    return math.hypot(max(dx, 0.0), max(dy, 0.0)) + min(max(dx, dy), 0.0) - r


# Geometric faceted "R" prism polygons in normalized [0..1] space (inspired by concept v2, matte flat tones).
FACETS: list[tuple[list[tuple[float, float]], tuple[int, int, int]]] = [
    # Left vertical stem (deep coral-rose)
    ([(0.29, 0.22), (0.42, 0.22), (0.42, 0.78), (0.29, 0.78)], (206, 70, 99)),
    # Upper bowl top-right prism (warm peach-coral)
    ([(0.42, 0.22), (0.66, 0.22), (0.74, 0.34), (0.58, 0.42), (0.42, 0.34)], (240, 142, 118)),
    # Upper bowl right return (mid coral-rose)
    ([(0.74, 0.34), (0.71, 0.49), (0.56, 0.56), (0.42, 0.52), (0.58, 0.42)], (228, 98, 120)),
    # Bowl inner highlight bevel
    ([(0.42, 0.34), (0.58, 0.42), (0.42, 0.46)], (246, 168, 142)),
    # Diagonal leg outer facet (bright coral)
    ([(0.46, 0.52), (0.60, 0.53), (0.74, 0.78), (0.60, 0.78)], (236, 116, 114)),
    # Diagonal leg shadow wedge (deep rose)
    ([(0.42, 0.52), (0.46, 0.52), (0.60, 0.78), (0.49, 0.65)], (184, 56, 86)),
]


def render(size: int) -> bytes:
    buf = bytearray(size * size * 4)
    # 4x4 supersampling for razor-sharp anti-aliased edges
    ss = 4
    inv_ss = 1.0 / ss
    inv_n = 1.0 / (ss * ss)
    for y in range(size):
        for x in range(size):
            r_acc = g_acc = b_acc = a_acc = 0.0
            for sy in range(ss):
                py = (y + (sy + 0.5) * inv_ss) / size
                for sx in range(ss):
                    px = (x + (sx + 0.5) * inv_ss) / size
                    sdf = rounded_rect_sdf(px, py, 0.04, 0.04, 0.96, 0.96, 0.21)
                    if sdf > 0.0:
                        continue
                    # Subtle 1px matte border on dark charcoal badge
                    if sdf > -0.045:
                        cr, cg, cb = 62, 46, 56
                    else:
                        cr, cg, cb = 26, 25, 33
                    for poly, col in FACETS:
                        if point_in_poly(px, py, poly):
                            cr, cg, cb = col
                            break
                    r_acc += cr
                    g_acc += cg
                    b_acc += cb
                    a_acc += 255.0
            a = a_acc * inv_n
            idx = (y * size + x) * 4
            if a > 0.5:
                scale = 255.0 / a_acc if a_acc > 0 else 0.0
                buf[idx] = min(255, int(r_acc * scale + 0.5))
                buf[idx + 1] = min(255, int(g_acc * scale + 0.5))
                buf[idx + 2] = min(255, int(b_acc * scale + 0.5))
                buf[idx + 3] = min(255, int(a + 0.5))
    return png_bytes(size, size, bytes(buf))


def main() -> None:
    sizes = [16, 24, 32, 48, 64, 128, 256]
    images = [(s, render(s)) for s in sizes]
    out = Path(__file__).with_name("revise.ico")
    header = struct.pack("<HHH", 0, 1, len(images))
    entries = bytearray()
    payload = bytearray()
    offset = 6 + 16 * len(images)
    for s, data in images:
        dim = 0 if s == 256 else s
        entries.extend(struct.pack("<BBBBHHII", dim, dim, 0, 0, 1, 32, len(data), offset))
        payload.extend(data)
        offset += len(data)
    out.write_bytes(header + bytes(entries) + bytes(payload))
    print(f"Wrote {out} ({out.stat().st_size} bytes)")


if __name__ == "__main__":
    main()
