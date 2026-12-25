#!/usr/bin/env python3
"""
Pure-Python (zero dependencies) generator for CineControl's cinema aperture AppIcon
and LaunchLogo PNGs. Produces valid RGB PNGs (no alpha channel) for Xcode 16+.
"""
import json
import math
import os
import struct
import zlib

OUT_ICON_DIR = "CineControl/Assets.xcassets/AppIcon.appiconset"
OUT_LOGO_DIR = "CineControl/Assets.xcassets/LaunchLogo.imageset"


def write_rgb_png(path, width, height, pixels):
    raw = bytearray()
    stride = width * 3
    for y in range(height):
        raw.append(0)
        start = y * stride
        raw.extend(pixels[start:start + stride])

    def chunk(tag, data):
        crc = zlib.crc32(tag + data) & 0xFFFFFFFF
        return struct.pack(">I", len(data)) + tag + data + struct.pack(">I", crc)

    ihdr = struct.pack(">IIBBBBB", width, height, 8, 2, 0, 0, 0)
    idat = zlib.compress(bytes(raw), level=6)
    with open(path, "wb") as f:
        f.write(b"\x89PNG\r\n\x1a\n")
        f.write(chunk(b"IHDR", ihdr))
        f.write(chunk(b"IDAT", idat))
        f.write(chunk(b"IEND", b""))


def clamp(v, lo=0.0, hi=255.0):
    return lo if v < lo else (hi if v > hi else v)


def render_master(size=512):
    """Renders obsidian/titanium iris logo with amber rim, red tally dot & reticle ticks."""
    cx = cy = (size - 1) * 0.5
    s = size / 512.0
    buf = bytearray(size * size * 3)

    outer_r = 200.0 * s
    ring_in = 166.0 * s
    inner_r = 56.0 * s
    dot_r = 16.0 * s

    for y in range(size):
        dy = y - cy
        for x in range(size):
            dx = x - cx
            dist = math.hypot(dx, dy)
            ang = math.atan2(dy, dx)

            # Obsidian radial background vignette
            bg = 18.0 - min(10.0, (dist / (size * 0.7)) * 12.0)
            r = bg * 0.96
            g = bg * 1.00
            b = bg * 1.12

            # Subtle outer reticle circle
            ret_diff = abs(dist - 218.0 * s)
            if ret_diff < 1.3 * s:
                alpha = 1.0 - ret_diff / (1.3 * s)
                r += 65.0 * alpha
                g += 72.0 * alpha
                b += 82.0 * alpha

            # Cardinal reticle crosshairs outside ring
            if 204.0 * s < dist < 236.0 * s:
                if abs(dx) < 1.6 * s or abs(dy) < 1.6 * s:
                    r += 110.0
                    g += 116.0
                    b += 126.0

            # Outer brushed titanium ring
            if ring_in <= dist <= outer_r:
                t = (dist - ring_in) / (outer_r - ring_in)
                spec = 0.55 + 0.45 * math.cos(ang + 0.75)
                ridge = math.sin(t * math.pi)
                base = 42.0 + 48.0 * spec * (0.65 + 0.35 * ridge)
                r = base * 0.96
                g = base * 0.99
                b = base * 1.06

                # Warm amber degree tick marks around ring
                tick = abs(math.sin(ang * 18.0))
                if tick > 0.985 and 0.25 < t < 0.75:
                    r = 250.0
                    g = 184.0
                    b = 52.0

                # Crisp highlight lip
                if t > 0.90:
                    r += 26.0
                    g += 28.0
                    b += 34.0

            # 6-blade geometric aperture iris
            if inner_r <= dist < ring_in:
                # Hexagonal inner cutout modulation
                sector = ((ang + math.pi) % (math.pi / 3.0)) - (math.pi / 6.0)
                blade_edge = abs(sector)
                shade = 24.0 + 30.0 * math.cos(sector * 3.0) + 18.0 * (dist / ring_in)
                r = shade * 0.95
                g = shade * 0.98
                b = shade * 1.05

                # Glowing amber/red bevel edges along aperture blades
                edge_dist = abs(math.sin((ang + dist * 0.0045) * 3.0))
                if edge_dist < 0.075:
                    glow = (1.0 - edge_dist / 0.075) ** 1.6
                    if int(((ang + math.pi) / (math.pi / 3.0))) % 2 == 0:
                        r = r * (1.0 - glow) + 252.0 * glow
                        g = g * (1.0 - glow) + 178.0 * glow
                        b = b * (1.0 - glow) + 46.0 * glow
                    else:
                        r = r * (1.0 - glow) + 239.0 * glow
                        g = g * (1.0 - glow) + 68.0 * glow
                        b = b * (1.0 - glow) + 68.0 * glow

            # Inner lens cavity
            if dist < inner_r:
                r = 8.0
                g = 9.0
                b = 12.0
                # Soft red tally halo
                halo = math.exp(-(dist * dist) / (2.0 * (22.0 * s) ** 2))
                r += 215.0 * halo
                g += 38.0 * halo
                b += 38.0 * halo

            # Crisp glowing cinema red tally dot
            if dist <= dot_r:
                t = dist / dot_r
                core = 1.0 - t * t
                r = 245.0
                g = 52.0 + 95.0 * core
                b = 52.0 + 60.0 * core

            # Two tiny amber side dots
            for ox in (-32.0 * s, 32.0 * s):
                sd = math.hypot(dx - ox, dy)
                if sd < 4.5 * s:
                    a = 1.0 - sd / (4.5 * s)
                    r = r * (1.0 - a) + 252.0 * a
                    g = g * (1.0 - a) + 190.0 * a
                    b = b * (1.0 - a) + 56.0 * a

            idx = (y * size + x) * 3
            buf[idx] = int(clamp(r))
            buf[idx + 1] = int(clamp(g))
            buf[idx + 2] = int(clamp(b))

    return buf


def resize_bilinear(src, sw, sh, dw, dh):
    out = bytearray(dw * dh * 3)
    sx_ratio = (sw - 1) / max(1, dw - 1)
    sy_ratio = (sh - 1) / max(1, dh - 1)
    for y in range(dh):
        fy = y * sy_ratio
        y0 = int(fy)
        y1 = min(y0 + 1, sh - 1)
        wy = fy - y0
        for x in range(dw):
            fx = x * sx_ratio
            x0 = int(fx)
            x1 = min(x0 + 1, sw - 1)
            wx = fx - x0
            i00 = (y0 * sw + x0) * 3
            i10 = (y0 * sw + x1) * 3
            i01 = (y1 * sw + x0) * 3
            i11 = (y1 * sw + x1) * 3
            oi = (y * dw + x) * 3
            for c in range(3):
                top = src[i00 + c] * (1.0 - wx) + src[i10 + c] * wx
                bot = src[i01 + c] * (1.0 - wx) + src[i11 + c] * wx
                out[oi + c] = int(clamp(top * (1.0 - wy) + bot * wy))
    return out


def main():
    os.makedirs(OUT_ICON_DIR, exist_ok=True)
    os.makedirs(OUT_LOGO_DIR, exist_ok=True)

    master_size = 512
    master = render_master(master_size)

    specs = [
        ("20x20", "iphone", "2x", 40, "Icon-20@2x.png"),
        ("20x20", "iphone", "3x", 60, "Icon-20@3x.png"),
        ("29x29", "iphone", "2x", 58, "Icon-29@2x.png"),
        ("29x29", "iphone", "3x", 87, "Icon-29@3x.png"),
        ("40x40", "iphone", "2x", 80, "Icon-40@2x.png"),
        ("40x40", "iphone", "3x", 120, "Icon-40@3x.png"),
        ("60x60", "iphone", "2x", 120, "Icon-60@2x.png"),
        ("60x60", "iphone", "3x", 180, "Icon-60@3x.png"),
        ("20x20", "ipad", "1x", 20, "Icon-20.png"),
        ("20x20", "ipad", "2x", 40, "Icon-20@2x-ipad.png"),
        ("29x29", "ipad", "1x", 29, "Icon-29.png"),
        ("29x29", "ipad", "2x", 58, "Icon-29@2x-ipad.png"),
        ("40x40", "ipad", "1x", 40, "Icon-40.png"),
        ("40x40", "ipad", "2x", 80, "Icon-40@2x-ipad.png"),
        ("76x76", "ipad", "1x", 76, "Icon-76.png"),
        ("76x76", "ipad", "2x", 152, "Icon-76@2x.png"),
        ("83.5x83.5", "ipad", "2x", 167, "Icon-83.5@2x.png"),
        ("1024x1024", "ios-marketing", "1x", 1024, "Icon-1024.png"),
    ]

    cache = {}
    images_json = []
    for size_str, idiom, scale, px, fname in specs:
        if px not in cache:
            if px == master_size:
                cache[px] = master
            else:
                cache[px] = resize_bilinear(master, master_size, master_size, px, px)
        write_rgb_png(os.path.join(OUT_ICON_DIR, fname), px, px, cache[px])
        images_json.append({
            "size": size_str,
            "idiom": idiom,
            "filename": fname,
            "scale": scale,
        })

    with open(os.path.join(OUT_ICON_DIR, "Contents.json"), "w") as f:
        json.dump({"images": images_json, "info": {"version": 1, "author": "xcode"}}, f, indent=2)

    write_rgb_png(os.path.join(OUT_LOGO_DIR, "LaunchLogo.png"), master_size, master_size, master)
    with open(os.path.join(OUT_LOGO_DIR, "Contents.json"), "w") as f:
        json.dump({
            "images": [
                {"idiom": "universal", "filename": "LaunchLogo.png", "scale": "1x"},
                {"idiom": "universal", "scale": "2x"},
                {"idiom": "universal", "scale": "3x"},
            ],
            "info": {"version": 1, "author": "xcode"},
        }, f, indent=2)

    print(f"Generated {len(specs)} AppIcon PNGs + LaunchLogo.png")


if __name__ == "__main__":
    main()
