#!/usr/bin/env python3
"""Programmatically renders PetIsland's pixel-art macOS AppIcon.icns
featuring the 20% Creamy-White Pomeranian's head (no AI/external services)."""

import math
import os
import struct
import subprocess
import zlib

# Color palette matching PixelArt.swift exactly
PALETTE = {
    ".": (0, 0, 0, 0),
    "k": (24, 20, 37, 255),       # Deep ink outline / eyes / nose
    "w": (255, 253, 248, 255),    # Crisp snow white
    "m": (252, 240, 212, 255),    # Soft 20% creamy white blend
    "c": (238, 216, 176, 255),    # Warm cream shadow
    "p": (255, 162, 185, 255),    # Pastel pink tongue / blush
    "P": (244, 122, 156, 255),    # Deep pink accent
    "y": (255, 226, 118, 255),    # Twinkling pixel star yellow
}

# Crisp 16x14 hand-crafted pixel-art Pomeranian head portrait (20% creamy white!)
POM_HEAD = [
    "................",
    "...kk......kk...",
    "..kwwk....kwwk..",
    "..kwmwkkkkwmwk..",
    ".kwwmwwwwwwmwwk.",
    "kwwwwwwwwwwwwwwk",
    "kwwwkwwwwwwkwwwk",
    "kwmwpwwkkwwpwmwk",
    "kwwwwwkppkwwwwwk",
    "kwwmwwwppwwwmwwk",
    ".kwwwwwwwwwwwwk.",
    "..kccwwmmwwcck..",
    "...kkcccccckk...",
    ".....kkkkkk.....",
]

STARS = [
    (4, 4, (255, 232, 140, 235)),
    (27, 5, (255, 244, 196, 215)),
    (5, 26, (186, 224, 255, 200)),
    (26, 25, (255, 226, 128, 220)),
]


def encode_png(width, height, rgba_bytes):
    raw = b"".join(
        b"\x00" + rgba_bytes[y * width * 4 : (y + 1) * width * 4]
        for y in range(height)
    )

    def chunk(tag, payload):
        return (
            struct.pack("!I", len(payload))
            + tag
            + payload
            + struct.pack("!I", zlib.crc32(tag + payload) & 0xFFFFFFFF)
        )

    ihdr = struct.pack("!IIBBBBB", width, height, 8, 6, 0, 0, 0)
    srgb = b"\x00"  # Perceptual sRGB intent
    return (
        b"\x89PNG\r\n\x1a\n"
        + chunk(b"IHDR", ihdr)
        + chunk(b"sRGB", srgb)
        + chunk(b"IDAT", zlib.compress(raw, level=9))
        + chunk(b"IEND", b"")
    )


def write_png(path, width, height, rgba_bytes):
    with open(path, "wb") as out:
        out.write(encode_png(width, height, rgba_bytes))


def write_icns(path, png_by_size):
    """Writes a standard Apple macOS .icns container embedding all Retina & 1x PNGs."""
    # Official Apple ICNS PNG chunk tags (macOS 10.7 -> macOS 26)
    icns_entries = [
        (b"icp4", 16),    # 16x16 @1x
        (b"ic11", 32),    # 16x16 @2x
        (b"icp5", 32),    # 32x32 @1x
        (b"ic12", 64),    # 32x32 @2x
        (b"ic07", 128),   # 128x128 @1x
        (b"ic13", 256),   # 128x128 @2x
        (b"ic08", 256),   # 256x256 @1x
        (b"ic14", 512),   # 256x256 @2x
        (b"ic09", 512),   # 512x512 @1x
        (b"ic10", 1024),  # 512x512 @2x (1024x1024)
    ]
    body = bytearray()
    for tag, sz in icns_entries:
        png_bytes = png_by_size[sz]
        body += tag + struct.pack("!I", 8 + len(png_bytes)) + png_bytes

    total_len = 8 + len(body)
    with open(path, "wb") as out:
        out.write(b"icns" + struct.pack("!I", total_len) + body)


def inside_squircle(nx, ny, radius=0.90, power=5.0):
    """Smooth Apple macOS continuous squircle superellipse mask."""
    ax = abs(nx) / radius
    ay = abs(ny) / radius
    return (ax ** power + ay ** power) <= 1.0


def render_icon_rgba(size):
    """Renders a crisp macOS app icon of dimension size x size."""
    buf = bytearray(size * size * 4)

    # Map Pomeranian head onto a centered 32x32 virtual pixel canvas inside the squircle
    grid_w = len(POM_HEAD[0])
    grid_h = len(POM_HEAD)

    # Outer macOS icon margin (~9% padding on each side per Apple HIG)
    pad = size * 0.09
    inner = size - 2.0 * pad
    half = size / 2.0

    # Pixel size for the 16x14 head (fills ~74% of the squircle width cleanly)
    head_px = (inner * 0.80) / grid_w
    head_w = grid_w * head_px
    head_h = grid_h * head_px
    head_x0 = (size - head_w) / 2.0
    head_y0 = (size - head_h) / 2.0 + (size * 0.01)

    # Tiny virtual 32x32 pixel size for decorative corner stars
    star_px = inner / 32.0

    for y in range(size):
        ny = (y + 0.5 - half) / (inner / 2.0)
        t_grad = max(0.0, min(1.0, (y - pad) / max(1.0, inner)))
        # Cozy night-sky gradient (midnight indigo -> soft twilight blue)
        bg_r = int(18 + t_grad * 24)
        bg_g = int(24 + t_grad * 36)
        bg_b = int(48 + t_grad * 56)

        for x in range(size):
            nx = (x + 0.5 - half) / (inner / 2.0)
            dist_sq = (abs(nx) ** 5.0) + (abs(ny) ** 5.0)
            if dist_sq > 1.0:
                continue

            # Subtle anti-aliased edge on the outer squircle boundary
            alpha = 255
            if dist_sq > 0.94:
                edge_t = (1.0 - dist_sq) / 0.06
                alpha = max(0, min(255, int(edge_t * 255)))

            # Soft warm spotlight behind the Pomeranian head
            rad = math.hypot(nx * 0.95, ny * 0.95)
            glow = max(0.0, 1.0 - rad / 0.85) ** 2
            r = min(255, int(bg_r + glow * 34))
            g = min(255, int(bg_g + glow * 34))
            b = min(255, int(bg_b + glow * 44))

            # Crisp subtle rim highlight inside squircle
            if 0.84 < dist_sq <= 0.94:
                r = min(255, r + 26)
                g = min(255, g + 30)
                b = min(255, b + 42)

            # Decorative pixel stars in background corners
            vx = int((x - pad) / star_px)
            vy = int((y - pad) / star_px)
            for sx, sy, scol in STARS:
                if vx == sx and vy == sy:
                    r, g, b = scol[0], scol[1], scol[2]

            # Overlay crisp nearest-neighbor Pomeranian head sprite
            gx = int(math.floor((x - head_x0) / head_px))
            gy = int(math.floor((y - head_y0) / head_px))
            if 0 <= gx < grid_w and 0 <= gy < grid_h:
                ch = POM_HEAD[gy][gx]
                rgba = PALETTE.get(ch, (0, 0, 0, 0))
                if rgba[3] > 0:
                    r, g, b = rgba[0], rgba[1], rgba[2]
            else:
                # Soft drop shadow 1 pixel-unit beneath head
                sgx = int(math.floor((x - head_x0) / head_px))
                sgy = int(math.floor((y - (head_y0 + head_px * 0.55)) / head_px))
                if 0 <= sgx < grid_w and 0 <= sgy < grid_h:
                    if POM_HEAD[sgy][sgx] != ".":
                        r = int(r * 0.62)
                        g = int(g * 0.62)
                        b = int(b * 0.65)

            idx = (y * size + x) * 4
            buf[idx] = r
            buf[idx + 1] = g
            buf[idx + 2] = b
            buf[idx + 3] = alpha

    return bytes(buf)


def main():
    script_dir = os.path.dirname(os.path.abspath(__file__))
    iconset_dir = os.path.join(script_dir, "AppIcon.iconset")
    os.makedirs(iconset_dir, exist_ok=True)

    icon_specs = [
        ("icon_16x16.png", 16),
        ("icon_16x16@2x.png", 32),
        ("icon_32x32.png", 32),
        ("icon_32x32@2x.png", 64),
        ("icon_128x128.png", 128),
        ("icon_128x128@2x.png", 256),
        ("icon_256x256.png", 256),
        ("icon_256x256@2x.png", 512),
        ("icon_512x512.png", 512),
        ("icon_512x512@2x.png", 1024),
    ]

    png_by_size = {}
    for filename, sz in icon_specs:
        if sz not in png_by_size:
            rgba = render_icon_rgba(sz)
            png_by_size[sz] = encode_png(sz, sz, rgba)
        with open(os.path.join(iconset_dir, filename), "wb") as out:
            out.write(png_by_size[sz])

    icns_path = os.path.join(script_dir, "AppIcon.icns")
    write_icns(icns_path, png_by_size)
    print(f"Rendered {icns_path}")


if __name__ == "__main__":
    main()
