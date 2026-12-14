#!/usr/bin/env python3
"""
Deterministic, zero-dependency icon generator for PASSNEST.

Renders the PASSNEST brand emblem (deep navy rounded shield background,
teal shield + protective nest cradle, crisp light lock + keyhole) using
signed-distance-field anti-aliasing with 3x3 supersampling.

Outputs:
  - windows/runner/resources/app_icon.ico (16, 24, 32, 48, 64, 128, 256 px)
  - browser_extension/icons/icon16.png, icon32.png, icon48.png, icon128.png
"""

from __future__ import annotations

import math
import os
import struct
import zlib
from pathlib import Path

# PASSNEST palette (matches lib/design/theme/app_colors.dart & ic_launcher.xml)
NAVY_BG = (0x0F, 0x1E, 0x2E)
NAVY_BORDER = (0x1E, 0x3A, 0x52)
TEAL = (0x26, 0xA6, 0x9A)
LIGHT = (0xE2, 0xE8, 0xF0)


def clamp(v: float, lo: float, hi: float) -> float:
    return lo if v < lo else (hi if v > hi else v)


def smoothstep(edge0: float, edge1: float, x: float) -> float:
    if edge0 == edge1:
        return 0.0 if x < edge0 else 1.0
    t = clamp((x - edge0) / (edge1 - edge0), 0.0, 1.0)
    return t * t * (3.0 - 2.0 * t)


def blend(dst: tuple[float, float, float, float],
          src_rgb: tuple[int, int, int],
          src_a: float) -> tuple[float, float, float, float]:
    if src_a <= 0.0:
        return dst
    dr, dg, db, da = dst
    sr, sg, sb = src_rgb[0] / 255.0, src_rgb[1] / 255.0, src_rgb[2] / 255.0
    out_a = src_a + da * (1.0 - src_a)
    if out_a <= 1e-6:
        return (0.0, 0.0, 0.0, 0.0)
    out_r = (sr * src_a + dr * da * (1.0 - src_a)) / out_a
    out_g = (sg * src_a + dg * da * (1.0 - src_a)) / out_a
    out_b = (sb * src_a + db * da * (1.0 - src_a)) / out_a
    return (out_r, out_g, out_b, out_a)


def sd_rounded_box(px: float, py: float, cx: float, cy: float,
                   hx: float, hy: float, r: float) -> float:
    qx = abs(px - cx) - hx + r
    qy = abs(py - cy) - hy + r
    return (
        math.hypot(max(qx, 0.0), max(qy, 0.0))
        + min(max(qx, qy), 0.0)
        - r
    )


def dist_point_to_segment(px: float, py: float,
                          ax: float, ay: float,
                          bx: float, by: float) -> float:
    vx = bx - ax
    vy = by - ay
    wx = px - ax
    wy = py - ay
    c1 = vx * wx + vy * wy
    if c1 <= 0.0:
        return math.hypot(px - ax, py - ay)
    c2 = vx * vx + vy * vy
    if c2 <= c1:
        return math.hypot(px - bx, py - by)
    t = c1 / c2
    return math.hypot(px - (ax + t * vx), py - (ay + t * vy))


def sample_cubic(p0: tuple[float, float], p1: tuple[float, float],
                 p2: tuple[float, float], p3: tuple[float, float],
                 steps: int = 16) -> list[tuple[float, float]]:
    pts = []
    for i in range(steps + 1):
        t = i / steps
        mt = 1.0 - t
        x = (mt**3 * p0[0] + 3 * mt**2 * t * p1[0]
             + 3 * mt * t**2 * p2[0] + t**3 * p3[0])
        y = (mt**3 * p0[1] + 3 * mt**2 * t * p1[1]
             + 3 * mt * t**2 * p2[1] + t**3 * p3[1])
        pts.append((x, y))
    return pts


def build_shield_polyline() -> list[tuple[float, float]]:
    # Coordinates in normalized [0, 1] space, scaled inward for rounded container
    def m(x: float, y: float) -> tuple[float, float]:
        return (0.12 + x * 0.76, 0.11 + y * 0.78)

    pts: list[tuple[float, float]] = []
    pts.extend(sample_cubic(m(0.13, 0.22), m(0.26, 0.15), m(0.38, 0.11), m(0.50, 0.05), 14))
    pts.extend(sample_cubic(m(0.50, 0.05), m(0.62, 0.11), m(0.74, 0.15), m(0.87, 0.22), 14)[1:])
    pts.append(m(0.87, 0.46))
    pts.extend(sample_cubic(m(0.87, 0.46), m(0.87, 0.72), m(0.72, 0.87), m(0.50, 0.96), 16)[1:])
    pts.extend(sample_cubic(m(0.50, 0.96), m(0.28, 0.87), m(0.13, 0.72), m(0.13, 0.46), 16)[1:])
    pts.append(m(0.13, 0.22))
    return pts


def build_arc_polyline(cx: float, cy: float, rx: float, ry: float,
                       start_rad: float, sweep_rad: float,
                       steps: int = 24) -> list[tuple[float, float]]:
    pts = []
    for i in range(steps + 1):
        a = start_rad + sweep_rad * (i / steps)
        pts.append((cx + math.cos(a) * rx, cy + math.sin(a) * ry))
    return pts


def dist_to_polyline(px: float, py: float, pts: list[tuple[float, float]]) -> float:
    best = 1e9
    for i in range(len(pts) - 1):
        ax, ay = pts[i]
        bx, by = pts[i + 1]
        d = dist_point_to_segment(px, py, ax, ay, bx, by)
        if d < best:
            best = d
    return best


SHIELD_PTS = build_shield_polyline()

# Map emblem coords into container
def _em(x: float, y: float) -> tuple[float, float]:
    return (0.12 + x * 0.76, 0.11 + y * 0.78)


SHACKLE_C = _em(0.50, 0.45)
SHACKLE_PTS = build_arc_polyline(
    SHACKLE_C[0], SHACKLE_C[1],
    0.12 * 0.76, 0.12 * 0.78,
    math.pi, math.pi, 22,
)

NEST_INNER_C = _em(0.50, 0.675)
NEST_INNER_PTS = build_arc_polyline(
    NEST_INNER_C[0], NEST_INNER_C[1],
    0.27 * 0.76, 0.13 * 0.78,
    0.12 * math.pi, 0.76 * math.pi, 24,
)

NEST_OUTER_C = _em(0.50, 0.655)
NEST_OUTER_PTS = build_arc_polyline(
    NEST_OUTER_C[0], NEST_OUTER_C[1],
    0.33 * 0.76, 0.16 * 0.78,
    0.20 * math.pi, 0.60 * math.pi, 24,
)

LOCK_BODY_C = _em(0.50, 0.58)
LOCK_BODY_HX = 0.15 * 0.76
LOCK_BODY_HY = 0.11 * 0.78
LOCK_BODY_R = 0.045 * 0.76

KEYHOLE_CIRCLE_C = _em(0.50, 0.545)
KEYHOLE_CIRCLE_R = 0.036 * 0.76

KEYHOLE_STEM_C = _em(0.50, 0.585)
KEYHOLE_STEM_HX = 0.017 * 0.76
KEYHOLE_STEM_HY = 0.042 * 0.78

KEYHOLE_NOTCH_C = _em(0.525, 0.595)
KEYHOLE_NOTCH_HX = 0.024 * 0.76
KEYHOLE_NOTCH_HY = 0.016 * 0.78


def sample_pixel(u: float, v: float, aa: float, stroke_scale: float) -> tuple[float, float, float, float]:
    col = (0.0, 0.0, 0.0, 0.0)

    # 1. Rounded square background
    d_bg = sd_rounded_box(u, v, 0.5, 0.5, 0.47, 0.47, 0.19)
    a_bg = 1.0 - smoothstep(-aa, aa, d_bg)
    col = blend(col, NAVY_BG, a_bg)

    # Subtle inner border highlight
    d_border = abs(d_bg + 0.014) - 0.010
    a_border = (1.0 - smoothstep(-aa, aa, d_border)) * a_bg
    col = blend(col, NAVY_BORDER, a_border * 0.85)

    # Stroke widths (slightly thicker at tiny sizes so 16px stays readable)
    shield_hw = 0.027 * stroke_scale
    lock_hw = 0.023 * stroke_scale
    nest_hw = 0.022 * stroke_scale

    # 2. Shield outline (teal)
    d_shield = dist_to_polyline(u, v, SHIELD_PTS) - shield_hw
    col = blend(col, TEAL, 1.0 - smoothstep(-aa, aa, d_shield))

    # 3. Protective nest cradle (teal)
    d_nest1 = dist_to_polyline(u, v, NEST_INNER_PTS) - nest_hw
    d_nest2 = dist_to_polyline(u, v, NEST_OUTER_PTS) - (nest_hw * 0.9)
    d_nest = min(d_nest1, d_nest2)
    col = blend(col, TEAL, 1.0 - smoothstep(-aa, aa, d_nest))

    # 4. Lock shackle (light)
    d_shackle = dist_to_polyline(u, v, SHACKLE_PTS) - lock_hw
    col = blend(col, LIGHT, 1.0 - smoothstep(-aa, aa, d_shackle))

    # 5. Lock body outline (light)
    d_body_fill = sd_rounded_box(
        u, v, LOCK_BODY_C[0], LOCK_BODY_C[1],
        LOCK_BODY_HX, LOCK_BODY_HY, LOCK_BODY_R,
    )
    d_body = abs(d_body_fill) - lock_hw
    col = blend(col, LIGHT, 1.0 - smoothstep(-aa, aa, d_body))

    # 6. Keyhole circle + stem + notch (light)
    d_kh_c = math.hypot(u - KEYHOLE_CIRCLE_C[0], v - KEYHOLE_CIRCLE_C[1]) - KEYHOLE_CIRCLE_R
    d_kh_s = sd_rounded_box(
        u, v, KEYHOLE_STEM_C[0], KEYHOLE_STEM_C[1],
        KEYHOLE_STEM_HX, KEYHOLE_STEM_HY, 0.008,
    )
    d_kh_n = sd_rounded_box(
        u, v, KEYHOLE_NOTCH_C[0], KEYHOLE_NOTCH_C[1],
        KEYHOLE_NOTCH_HX, KEYHOLE_NOTCH_HY, 0.005,
    )
    d_kh = min(d_kh_c, d_kh_s, d_kh_n)
    col = blend(col, LIGHT, 1.0 - smoothstep(-aa, aa, d_kh))

    return col


def render_rgba(size: int) -> bytes:
    ss = 3 if size <= 64 else 2
    aa = 0.85 / size
    # Gently thicken strokes for small icons (16-32px) so lines stay crisp
    stroke_scale = 1.25 if size <= 24 else (1.12 if size <= 48 else 1.0)
    out = bytearray(size * size * 4)
    idx = 0
    inv_ss = 1.0 / (ss * ss)
    for y in range(size):
        for x in range(size):
            r_acc = g_acc = b_acc = a_acc = 0.0
            for sy in range(ss):
                v = (y + (sy + 0.5) / ss) / size
                for sx in range(ss):
                    u = (x + (sx + 0.5) / ss) / size
                    r, g, b, a = sample_pixel(u, v, aa, stroke_scale)
                    # Accumulate premultiplied
                    r_acc += r * a
                    g_acc += g * a
                    b_acc += b * a
                    a_acc += a
            a_avg = a_acc * inv_ss
            if a_avg > 1e-6:
                r_avg = r_acc * inv_ss / a_avg
                g_avg = g_acc * inv_ss / a_avg
                b_avg = b_acc * inv_ss / a_avg
            else:
                r_avg = g_avg = b_avg = 0.0
            out[idx] = int(clamp(round(r_avg * 255.0), 0, 255))
            out[idx + 1] = int(clamp(round(g_avg * 255.0), 0, 255))
            out[idx + 2] = int(clamp(round(b_avg * 255.0), 0, 255))
            out[idx + 3] = int(clamp(round(a_avg * 255.0), 0, 255))
            idx += 4
    return bytes(out)


def encode_png(size: int, rgba: bytes) -> bytes:
    def chunk(tag: bytes, data: bytes) -> bytes:
        crc = zlib.crc32(tag + data) & 0xFFFFFFFF
        return struct.pack(">I", len(data)) + tag + data + struct.pack(">I", crc)

    raw = bytearray()
    stride = size * 4
    for y in range(size):
        raw.append(0)  # Filter type 0 (None)
        start = y * stride
        raw.extend(rgba[start : start + stride])

    ihdr = struct.pack(">IIBBBBB", size, size, 8, 6, 0, 0, 0)
    idat = zlib.compress(bytes(raw), level=9)
    return (
        b"\x89PNG\r\n\x1a\n"
        + chunk(b"IHDR", ihdr)
        + chunk(b"IDAT", idat)
        + chunk(b"IEND", b"")
    )


def encode_ico_bmp_dib(size: int, rgba: bytes) -> bytes:
    """Encodes a 32-bit BGRA BMP DIB + 1-bit AND mask for Windows ICO."""
    header = struct.pack(
        "<IiiHHIIiiII",
        40,              # biSize
        size,            # biWidth
        size * 2,        # biHeight (XOR + AND)
        1,               # biPlanes
        32,              # biBitCount
        0,               # biCompression (BI_RGB)
        size * size * 4, # biSizeImage
        0, 0, 0, 0,
    )
    xor_buf = bytearray(size * size * 4)
    # Bottom-up BGRA
    pos = 0
    for y in range(size - 1, -1, -1):
        row = y * size * 4
        for x in range(size):
            off = row + x * 4
            xor_buf[pos] = rgba[off + 2]      # B
            xor_buf[pos + 1] = rgba[off + 1]  # G
            xor_buf[pos + 2] = rgba[off]      # R
            xor_buf[pos + 3] = rgba[off + 3]  # A
            pos += 4

    # 1-bit AND mask, padded to 4-byte boundary per row
    and_row_bytes = ((size + 31) // 32) * 4
    and_buf = bytearray(and_row_bytes * size)
    for y in range(size):
        src_y = size - 1 - y
        for x in range(size):
            alpha = rgba[(src_y * size + x) * 4 + 3]
            if alpha < 128:
                and_buf[y * and_row_bytes + (x >> 3)] |= 0x80 >> (x & 7)
    return header + bytes(xor_buf) + bytes(and_buf)


def build_ico(entries: list[tuple[int, bytes]]) -> bytes:
    """Builds a multi-resolution Windows .ico file."""
    count = len(entries)
    header = struct.pack("<HHH", 0, 1, count)
    dir_entries = bytearray()
    payloads = bytearray()
    offset = 6 + 16 * count
    for size, data in entries:
        w = 0 if size >= 256 else size
        h = 0 if size >= 256 else size
        dir_entries.extend(
            struct.pack("<BBBBHHII", w, h, 0, 0, 1, 32, len(data), offset)
        )
        payloads.extend(data)
        offset += len(data)
    return header + bytes(dir_entries) + bytes(payloads)


def main() -> None:
    root = Path(__file__).resolve().parent.parent
    win_ico = root / "windows" / "runner" / "resources" / "app_icon.ico"
    ext_dir = root / "browser_extension" / "icons"
    ext_dir.mkdir(parents=True, exist_ok=True)

    ico_sizes = [16, 24, 32, 48, 64, 128, 256]
    ext_sizes = {16, 32, 48, 128}
    ico_entries: list[tuple[int, bytes]] = []

    for s in ico_sizes:
        rgba = render_rgba(s)
        png = encode_png(s, rgba)
        if s in ext_sizes:
            (ext_dir / f"icon{s}.png").write_bytes(png)
        if s >= 128:
            # PNG-compressed entry for 128/256 px (standard since Windows Vista)
            ico_entries.append((s, png))
        else:
            # 32-bit BGRA DIB for maximum compatibility across Explorer/titlebar
            ico_entries.append((s, encode_ico_bmp_dib(s, rgba)))

    win_ico.parent.mkdir(parents=True, exist_ok=True)
    win_ico.write_bytes(build_ico(ico_entries))
    print(f"Generated {win_ico} ({win_ico.stat().st_size} bytes)")
    for s in sorted(ext_sizes):
        p = ext_dir / f"icon{s}.png"
        print(f"Generated {p} ({p.stat().st_size} bytes)")


if __name__ == "__main__":
    main()
