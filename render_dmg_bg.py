#!/usr/bin/env python3
"""Programmatically renders the 600x380 pixel-art background PNG for PetIsland's macOS DMG installer."""

import os
import struct
import zlib

# Tiny crisp 5x5 bitmap pixel font for clean retro DMG instructions
FONT_5X5 = {
    "A": [".###.", "#...#", "#####", "#...#", "#...#"],
    "C": [".####", "#....", "#....", "#....", ".####"],
    "D": ["####.", "#...#", "#...#", "#...#", "####."],
    "E": ["#####", "#....", "####.", "#....", "#####"],
    "G": [".####", "#....", "#..##", "#...#", ".####"],
    "H": ["#...#", "#...#", "#####", "#...#", "#...#"],
    "I": ["#####", "..#..", "..#..", "..#..", "#####"],
    "L": ["#....", "#....", "#....", "#....", "#####"],
    "N": ["#...#", "##..#", "#.#.#", "#..##", "#...#"],
    "O": [".###.", "#...#", "#...#", "#...#", ".###."],
    "P": ["####.", "#...#", "####.", "#....", "#...."],
    "R": ["####.", "#...#", "####.", "#..#.", "#...#"],
    "S": [".####", "#....", ".###.", "....#", "####."],
    "T": ["#####", "..#..", "..#..", "..#..", "..#.."],
    " ": [".....", ".....", ".....", ".....", "....."],
}

# Chunky pixel-art right arrow (16x11)
ARROW = [
    ".........kk.....",
    ".........kyk....",
    ".........kyyk...",
    ".kkkkkkkkkyyyk..",
    "kyyyyyyyyyyyyyk.",
    "kyyyyywwyyyyyyyk",
    "kyyyyyyyyyyyyyk.",
    ".kkkkkkkkkyyyk..",
    ".........kyyk...",
    ".........kyk....",
    ".........kk.....",
]

PALETTE = {
    ".": None,
    "k": (24, 20, 37),
    "y": (255, 224, 102),
    "w": (255, 253, 244),
}


def encode_png(width, height, rgb_bytes):
    raw = b"".join(
        b"\x00" + rgb_bytes[y * width * 3 : (y + 1) * width * 3]
        for y in range(height)
    )

    def chunk(tag, payload):
        return (
            struct.pack("!I", len(payload))
            + tag
            + payload
            + struct.pack("!I", zlib.crc32(tag + payload) & 0xFFFFFFFF)
        )

    ihdr = struct.pack("!IIBBBBB", width, height, 8, 2, 0, 0, 0)
    return (
        b"\x89PNG\r\n\x1a\n"
        + chunk(b"IHDR", ihdr)
        + chunk(b"sRGB", b"\x00")
        + chunk(b"IDAT", zlib.compress(raw, level=9))
        + chunk(b"IEND", b"")
    )


def fill_rect(buf, W, H, x0, y0, w, h, col):
    for y in range(max(0, y0), min(H, y0 + h)):
        for x in range(max(0, x0), min(W, x0 + w)):
            i = (y * W + x) * 3
            buf[i] = col[0]
            buf[i + 1] = col[1]
            buf[i + 2] = col[2]


def draw_text(buf, W, H, text, cx, y0, scale, color, shadow=(12, 14, 28)):
    glyph_w = 5 * scale
    gap = 1 * scale
    total_w = len(text) * glyph_w + max(0, len(text) - 1) * gap
    x = int(cx - total_w // 2)
    for ch in text.upper():
        rows = FONT_5X5.get(ch, FONT_5X5[" "])
        for ry, row in enumerate(rows):
            for rx, bit in enumerate(row):
                if bit == "#":
                    fill_rect(buf, W, H, x + rx * scale + scale // 2, y0 + ry * scale + scale // 2, scale, scale, shadow)
                    fill_rect(buf, W, H, x + rx * scale, y0 + ry * scale, scale, scale, color)
        x += glyph_w + gap


def main():
    W, H = 600, 380
    buf = bytearray(W * H * 3)

    # Cozy midnight-indigo twilight gradient sky
    for y in range(H):
        t = y / float(H - 1)
        r = int(16 + t * 24)
        g = int(22 + t * 34)
        b = int(44 + t * 50)
        row_bytes = bytes([r, g, b]) * W
        buf[y * W * 3 : (y + 1) * W * 3] = row_bytes

    # Subtle twinkling pixel stars
    stars = [
        (46, 42, 4, (255, 234, 150)),
        (68, 96, 3, (190, 224, 255)),
        (536, 48, 4, (255, 240, 175)),
        (528, 96, 3, (255, 210, 228)),
        (298, 102, 3, (255, 232, 132)),
        (76, 304, 3, (170, 210, 255)),
        (524, 300, 3, (255, 232, 140)),
    ]
    for sx, sy, sz, scol in stars:
        fill_rect(buf, W, H, sx, sy, sz, sz, scol)

    # Pixel grass strip along bottom edge
    fill_rect(buf, W, H, 0, H - 22, W, 8, (54, 118, 72))
    fill_rect(buf, W, H, 0, H - 14, W, 14, (36, 72, 48))

    # Header pixel text
    draw_text(buf, W, H, "PETISLAND", W // 2, 30, 5, (255, 232, 122))
    draw_text(buf, W, H, "DRAG TO APPLICATIONS TO INSTALL", W // 2, 72, 2, (206, 222, 248))

    # Subtle drop-zone dashed pixel frames behind icon centers (155, 195) and (445, 195)
    for cx in (155, 445):
        cy = 195
        r = 68
        # Soft translucent-look dark card
        fill_rect(buf, W, H, cx - r, cy - r, r * 2, r * 2, (22, 30, 54))
        border_col = (68, 86, 130)
        fill_rect(buf, W, H, cx - r, cy - r, r * 2, 2, border_col)
        fill_rect(buf, W, H, cx - r, cy + r - 2, r * 2, 2, border_col)
        fill_rect(buf, W, H, cx - r, cy - r, 2, r * 2, border_col)
        fill_rect(buf, W, H, cx + r - 2, cy - r, 2, r * 2, border_col)

    # Chunky centered pixel arrow pointing left -> right
    arrow_scale = 5
    aw = len(ARROW[0]) * arrow_scale
    ah = len(ARROW) * arrow_scale
    ax0 = (W - aw) // 2
    ay0 = 195 - ah // 2
    for ry, row in enumerate(ARROW):
        for rx, ch in enumerate(row):
            col = PALETTE.get(ch)
            if col is not None:
                fill_rect(buf, W, H, ax0 + rx * arrow_scale, ay0 + ry * arrow_scale, arrow_scale, arrow_scale, col)

    out_dir = os.path.dirname(os.path.abspath(__file__))
    out_path = os.path.join(out_dir, "dmg_background.png")
    with open(out_path, "wb") as f:
        f.write(encode_png(W, H, bytes(buf)))
    print(f"Rendered {out_path}")


if __name__ == "__main__":
    main()
