#!/usr/bin/env python3
"""Deterministic 16-color indexed pixel-art generator for Phase 2 P11 prison assets.

Authors strictly at native pixel resolution using the locked Visual Bible 02 palette,
upscales 4x with Image.Resampling.NEAREST only, enforces strict palette/alpha/glint/seam
assertions, and writes a preview contact sheet into the coordinator artifact dir.
"""

from __future__ import annotations

import math
import random
from pathlib import Path
from typing import Callable

import numpy as np
from PIL import Image, ImageDraw

PROJECT_ROOT = Path("/home/dharmishthantal/the-lost-husk")
OUT_DIR = PROJECT_ROOT / "assets/art/ch01/prison"
PREVIEW_PATH = Path(
    "/home/dharmishthantal/.gemini/antigravity/brain/d6729936-c369-45cb-a363-c9d4b3338ca2/phase2_p11_assets_preview.png"
)

PALETTE_HEX: list[str] = [
    "#040305",  # 0 pitch void
    "#0C0609",  # 1 darkest oxblood shadow / corroded iron
    "#170A0F",  # 2 sadistic dark oxblood wall base
    "#261118",  # 3 dark bruised-maroon masonry mid
    "#371921",  # 4 lit oxblood-plum brick bevel
    "#4A2029",  # 5 subtle coagulated seepage / stressed fissure
    "#130D14",  # 6 deep bruised-violet shadow
    "#241A24",  # 7 tarnished plum iron / shadow organic contour
    "#382936",  # 8 subtle bruised-flesh ridge
    "#0D1412",  # 9 deep cold fog shadow
    "#16211E",  # 10 low corpse-verdigris fog band
    "#22302B",  # 11 mid drifting fog curl / bevel base
    "#32423B",  # 12 RESERVED walkable rim contrast (unused on BG wall)
    "#292619",  # 13 dark olive-bile stain
    "#4D4730",  # 14 muted calcified chitin / dim rib hint
    "#7D857B",  # 15 solitary 1-cell wet specular glint (adj8 == 0)
]


def hex_to_rgb(h: str) -> tuple[int, int, int]:
    h = h.lstrip("#")
    return (int(h[0:2], 16), int(h[2:4], 16), int(h[4:6], 16))


PALETTE_RGB: list[tuple[int, int, int]] = [hex_to_rgb(h) for h in PALETTE_HEX]
PALETTE_ARR = np.array(PALETTE_RGB, dtype=np.uint8)
PALETTE_SET = set(PALETTE_RGB)
DARK_SET = {PALETTE_RGB[0], PALETTE_RGB[1], PALETTE_RGB[2]}
GLINT_IDX = 15
GLINT_RGB = PALETTE_RGB[GLINT_IDX]

BAYER_2X2 = ((0, 2), (3, 1))
SCALE = 4


def dith(x: int, y: int, level: int) -> bool:
    """2x2 ordered Bayer dither threshold (level 0..4)."""
    return BAYER_2X2[y & 1][x & 1] < level


class Canvas:
    """Indexed pixel grid where -1 denotes transparent."""

    def __init__(self, w: int, h: int, fill: int = -1, wrap_x: bool = False) -> None:
        self.w = w
        self.h = h
        self.wrap_x = wrap_x
        self.buf = np.full((h, w), fill, dtype=np.int16)

    def px(self, x: int, y: int, c: int) -> None:
        if y < 0 or y >= self.h:
            return
        if self.wrap_x:
            x %= self.w
        elif x < 0 or x >= self.w:
            return
        self.buf[y, x] = c

    def get(self, x: int, y: int) -> int:
        if y < 0 or y >= self.h:
            return -1
        if self.wrap_x:
            x %= self.w
        elif x < 0 or x >= self.w:
            return -1
        return int(self.buf[y, x])

    def rect(self, x0: int, y0: int, w: int, h: int, c: int) -> None:
        for y in range(y0, y0 + h):
            for x in range(x0, x0 + w):
                self.px(x, y, c)

    def line(self, x0: int, y0: int, x1: int, y1: int, c: int) -> None:
        dx = abs(x1 - x0)
        dy = -abs(y1 - y0)
        sx = 1 if x0 < x1 else -1
        sy = 1 if y0 < y1 else -1
        err = dx + dy
        x, y = x0, y0
        while True:
            self.px(x, y, c)
            if x == x1 and y == y1:
                break
            e2 = 2 * err
            if e2 >= dy:
                err += dy
                x += sx
            if e2 <= dx:
                err += dx
                y += sy

    def stamp_ascii(self, rows: list[str], x0: int, y0: int, cmap: dict[str, int] | None = None) -> None:
        for j, row in enumerate(rows):
            for i, ch in enumerate(row):
                if ch == "." or ch == " ":
                    continue
                if cmap and ch in cmap:
                    c = cmap[ch]
                elif ch == "o":
                    c = 7
                elif ch == "c":
                    c = 14
                elif ch == "b":
                    c = 13
                elif ch == "g":
                    c = 15
                elif "0" <= ch <= "9":
                    c = ord(ch) - 48
                else:
                    continue
                self.px(x0 + i, y0 + j, c)

    def to_image(self, opaque_rgb: bool = False) -> Image.Image:
        if opaque_rgb:
            if np.any(self.buf < 0):
                raise ValueError("Opaque RGB export contains transparent pixels")
            rgb = PALETTE_ARR[self.buf]
            return Image.fromarray(rgb, mode="RGB")
        rgba = np.zeros((self.h, self.w, 4), dtype=np.uint8)
        mask = self.buf >= 0
        rgba[mask, :3] = PALETTE_ARR[self.buf[mask]]
        rgba[mask, 3] = 255
        return Image.fromarray(rgba, mode="RGBA")


def upscale_nearest(img: Image.Image, scale: int = SCALE) -> Image.Image:
    return img.resize((img.width * scale, img.height * scale), resample=Image.Resampling.NEAREST)


# ------------------------------------------------------------------ ASCII stamps (reused from Phase 0 aesthetic)

PLATE_MAIN = [
    "7777777777777777777777",
    "7o666676666166666666o7",
    "7676666666616666666767",
    "7666666666616666766667",
    "7666661666606666666667",
    "7666610666616666666667",
    "7666661666616666666667",
    "7o666666666166666666o7",
    "7666666666616666666667",
    "7666666666606666166667",
    "7666666666616667166667",
    "7666666666616666666667",
    "7666666666616666666667",
    "7666666676616666666667",
    "7o666666666166666666o7",
    "7666666666616666666667",
    "7666666666606666666667",
    "7666666666616666616667",
    "7666666666616666666667",
    "7666666666616666666667",
    "7o666666666166666666o7",
    "6111111111111111111116",
]

PLATE_LATCH = [
    "777777777777",
    "7o66666666o7",
    "766100016667",
    "766077706667",
    "766070706667",
    "766070706667",
    "766060606667",
    "766100016667",
    "766666666667",
    "7o66666666o7",
    "611111111116",
]

BAR_COLLAR = [
    "177771",
    "7o66o7",
    "166661",
]

BENT_JOINT = [
    "...177...",
    "..1667...",
    "..16771..",
    "..16761..",
    "..16671..",
    "...167...",
]

PORE_CLUSTER = [
    "......1676......",
    "....1670076.....",
    "...67000676.16..",
    "...700800766076.",
    "...670007670807.",
    "....66761700076.",
    ".....11.6700506.",
    "........6700761.",
    "......1666766...",
    ".....607611.....",
    ".....676........",
]


def draw_brick(
    cv: Canvas,
    x: int,
    y: int,
    w: int,
    h: int,
    tone: int,
    edge_lit: bool,
    rng: random.Random,
    skip: Callable[[int, int], bool] | None = None,
) -> None:
    chip_tl = rng.random() < 0.25
    chip_br = rng.random() < 0.35
    chip_tr = rng.random() < 0.18
    chip_bl = rng.random() < 0.20
    for yy in range(y, y + h):
        for xx in range(x, x + w):
            wx = xx % cv.w if cv.wrap_x else xx
            if yy < 0 or yy >= cv.h or (skip and skip(wx, yy)):
                continue
            lx = xx - x
            ly = yy - y
            if lx == 0 or ly == 0:
                cv.px(wx, yy, 0 if rng.random() < 0.20 else 1)
                continue
            if (chip_tl and lx == 1 and ly == 1) or (chip_br and lx == w - 1 and ly == h - 1):
                cv.px(wx, yy, 1)
                continue
            if (chip_tr and lx == w - 1 and ly == 1) or (chip_bl and lx == 1 and ly == h - 1):
                cv.px(wx, yy, 1)
                continue
            c = tone
            if ly == h - 1 or lx == w - 1:
                c = 2 if tone >= 3 else 1
            elif ly == 1 and edge_lit and rng.random() < 0.72:
                c = min(4, tone + 1)
            elif ly == 1 and rng.random() < 0.26:
                c = min(4, tone + 1)
            elif rng.random() < 0.14:
                c = max(1, tone - 1)
            elif dith(wx, yy, 1) and tone == 2 and rng.random() < 0.18:
                c = 3
            cv.px(wx, yy, c)
    if w >= 9 and h >= 6 and rng.random() < 0.18:
        cx = x + 3 + rng.randrange(max(1, w - 6))
        cy = y + 1 + rng.randrange(max(1, h - 4))
        for dx, dy, col in ((0, 0, 1), (rng.choice((0, 1)), 1, 1), (0, 2, 0)):
            wx = (cx + dx) % cv.w if cv.wrap_x else cx + dx
            if not skip or not skip(wx, cy + dy):
                if col != 0 or rng.random() < 0.55:
                    cv.px(wx, cy + dy, col)


def brick_widths_to_sum(total: int, rng: random.Random) -> list[int]:
    widths: list[int] = []
    rem = total
    while rem > 0:
        if rem <= 25:
            if rem < 11 and widths:
                widths[-1] += rem
            else:
                widths.append(rem)
            break
        bw = rng.randint(12, 24)
        if rem - bw < 11:
            bw = rem // 2
        widths.append(bw)
        rem -= bw
    return widths


# ------------------------------------------------------------------ 1) p11_oxblood_corridor_bg.png (320x180 -> 1280x720)


def build_corridor_bg() -> Image.Image:
    W, H = 320, 180
    cv = Canvas(W, H, fill=0, wrap_x=True)
    rng = random.Random(11037)

    # Bay openings kept safely away from x=0 / x=319 so brick piers wrap seamlessly across the tile boundary.
    def in_left_vault(x: int, y: int) -> bool:
        if x < 18 or x > 84 or y > 152:
            return False
        if y >= 68:
            return True
        cx, rx, ry = 50.0, 32.5, 24.0
        dx = (x - cx) / rx
        dy = (y - 68.0) / ry
        asym = 0.04 if x < 50 else -0.02
        return dx * dx + dy * dy + asym * abs(dx) <= 1.0

    def in_center_slit(x: int, y: int) -> bool:
        if x < 140 or x > 164 or y > 152:
            return False
        if y >= 64:
            return True
        return y >= 53 + int(abs(x - 152) * 0.85)

    def in_right_vault(x: int, y: int) -> bool:
        if x < 218 or x > 294 or y > 153:
            return False
        if y >= 70:
            return True
        if x < 246:
            dx = (x - 256.0) / 38.0
            dy = (y - 70.0) / 31.0
            return dx * dx + dy * dy <= 1.0
        if 246 <= x <= 278:
            jagged = (
                12
                + (4 if (x * 7) % 5 == 0 else 0)
                + round(math.sin((x - 246) * 0.25) * 3)
                + (252 - x if x < 252 else 0) * 2
                + (x - 272 if x > 272 else 0) * 2
            )
            return y >= jagged
        dx = (x - 258.0) / 36.0
        dy = (y - 70.0) / 32.0
        return dx * dx + dy * dy <= 1.0

    def in_any_opening(x: int, y: int) -> bool:
        x %= W
        return in_left_vault(x, y) or in_center_slit(x, y) or in_right_vault(x, y)

    # Periodic stepped ceiling lintel underside profile (matches identically at x=0 and x=319).
    def ceiling_edge_y(x: int) -> int:
        x %= W
        if 30 <= x <= 68:
            if x < 35:
                return 22
            if x < 41:
                return 17
            if x < 57:
                return 14
            if x < 63:
                return 16
            return 21
        if 234 <= x <= 284:
            if x < 240:
                return 18
            if x < 248:
                return 11
            if x < 270:
                return 8
            if x < 279:
                return 12
            return 19
        table = [
            (28, 30), (88, 26), (112, 30), (132, 25),
            (156, 29), (180, 24), (206, 28), (234, 31),
            (300, 27), (320, 30),
        ]
        for end_x, y_val in table:
            if x < end_x:
                chip = 3 if x in (96, 136, 190, 214) else 0
                return y_val + chip
        return 30

    # Pass 0: oxblood wall plane & pitch cell recesses
    for y in range(25, 155):
        for x in range(W):
            if not in_any_opening(x, y):
                cv.px(x, y, 2)

    # Faint recessed interior edges inside both barred cells (swallowed almost entirely in #040305)
    for y in range(44, 152):
        for x in range(18, 85):
            if not in_left_vault(x, y):
                continue
            dist = min(x - 18, 84 - x, y - 44)
            if dist <= 4 and dith(x, y, 3 if dist <= 1 else (2 if dist <= 3 else 1)):
                cv.px(x, y, 1)
            elif 124 < y < 151 and dist <= 10 and dith(x, y, 1):
                cv.px(x, y, 1)
    for y in range(46, 153):
        for x in range(218, 295):
            if not in_right_vault(x, y):
                continue
            if 266 <= x <= 284 and 72 <= y <= 149 and (y % 9 != 0 or rng.random() < 0.25):
                if dith(x, y, 3 if x == 266 else 2):
                    cv.px(x, y, 1)
            if x <= 224 and y >= 62 and dith(x, y, 4 if x <= 220 else 2):
                cv.px(x, y, 1)

    # Pass 1: seamless horizontal ashlar brick courses (exact sum = 320 per row!)
    y_cur = 26
    row_idx = 0
    while y_cur < 155:
        row_h = 7 + (2 if row_idx % 3 == 1 else (1 if row_idx % 4 == 3 else 0))
        row_h = min(row_h, 155 - y_cur)
        x_cur = (row_idx * 9) % 24  # staggered running bond wrapping mod 320
        for bw in brick_widths_to_sum(W, rng):
            wx = x_cur % W
            in_pier_mid = (84 <= wx <= 140) or (164 <= wx <= 218)
            roll = rng.random()
            if y_cur < 35:
                tone = 1 if roll < 0.68 else 2
            elif in_pier_mid and 48 < y_cur < 138:
                tone = 2 if roll < 0.40 else (3 if roll < 0.84 else 1)
            else:
                tone = 2 if roll < 0.60 else (3 if roll < 0.88 else 1)
            edge_lit = 42 <= y_cur <= 142 and rng.random() < 0.38
            draw_brick(cv, x_cur, y_cur, bw, row_h, tone, edge_lit, rng, in_any_opening)
            x_cur += bw
        y_cur += row_h
        row_idx += 1

    # Recessed spalled brick patches exposing deep interior
    for sx, sy, sw, sh in ((92, 120, 12, 10), (176, 48, 13, 10), (190, 126, 11, 9), (305, 96, 12, 11)):
        for yy in range(sy, sy + sh):
            for xx in range(sx, sx + sw):
                edge = xx in (sx, sx + sw - 1) or yy in (sy, sy + sh - 1)
                if edge:
                    if rng.random() < 0.55:
                        cv.px(xx, yy, 4)
                elif rng.random() < 0.78:
                    cv.px(xx, yy, 0 if rng.random() < 0.46 else 1)

    # Left vault radial arch voussoirs & keystone
    for y in range(38, 153):
        for x in range(12, 90):
            if in_left_vault(x, y):
                continue
            inner = any(in_left_vault(x + dx, y + dy) for dx, dy in ((1, 0), (-1, 0), (0, 1), (0, -1)))
            near = any(in_left_vault(x + dx, y + dy) for dx, dy in ((4, 0), (-4, 0), (0, 4), (0, -4)))
            if inner:
                cv.px(x, y, 4 if y < 134 else 3)
            elif near and y < 74:
                seg = int((math.atan2(y - 68, x - 50) + math.pi) * 5.2)
                if seg % 2 == 0 and rng.random() < 0.25:
                    cv.px(x, y, 1)
                elif rng.random() < 0.65:
                    cv.px(x, y, 3)
    cv.rect(46, 40, 8, 6, 3)
    cv.line(46, 40, 53, 40, 4)
    cv.line(47, 45, 52, 45, 4)
    cv.line(49, 41, 50, 45, 0)

    # Center narrow abyss slit chamfered jambs + heavy lintel + throat bar
    for y in range(49, 153):
        for x in range(132, 173):
            if in_center_slit(x, y):
                continue
            on_inner = any(in_center_slit(x + dx, y + dy) for dx, dy in ((1, 0), (-1, 0), (0, 1)))
            if on_inner:
                cv.px(x, y, 1 if y % 9 == 0 else (4 if x in (139, 165) else 3))
            elif 133 <= x <= 138 and 56 <= y <= 152:
                if y % 9 == 0:
                    cv.px(x, y, 1)
                elif x == 138:
                    cv.px(x, y, 3)
            elif 166 <= x <= 171 and 56 <= y <= 152:
                if y % 9 == 0:
                    cv.px(x, y, 1)
                elif x == 166:
                    cv.px(x, y, 3)
    cv.rect(131, 47, 43, 6, 2)
    cv.line(131, 47, 173, 47, 4)
    cv.line(131, 52, 173, 52, 1)
    cv.rect(138, 66, 28, 3, 1)
    cv.line(139, 67, 165, 67, 6)
    cv.px(139, 67, 7)
    cv.px(165, 67, 7)

    # Right vault broken voussoirs & overhanging jagged collapse blocks
    for y in range(34, 153):
        for x in range(212, 248):
            if in_right_vault(x, y):
                continue
            if any(in_right_vault(x + dx, y + dy) for dx, dy in ((1, 0), (0, 1), (0, -1))):
                cv.px(x, y, 1 if y % 7 == 0 else 4)
    for y in range(34, 153):
        for x in range(282, 300):
            if in_right_vault(x, y):
                continue
            if any(in_right_vault(x + dx, y + dy) for dx, dy in ((-1, 0), (0, 1), (0, -1))):
                cv.px(x, y, 1 if y % 8 == 0 else 3)
    for bx, by, bw, bh in ((242, 34, 6, 9), (247, 29, 5, 7), (277, 32, 7, 10), (284, 41, 7, 9)):
        cv.rect(bx, by, bw, bh, 2)
        cv.line(bx, by + bh - 1, bx + bw - 1, by + bh - 1, 1)
        cv.line(bx, by, bx, by + bh - 1, 3)

    # Structural fractures & ONE restrained coagulated seepage hairline (#4A2029)
    crack_pts = [(118, 38), (116, 48), (119, 59), (117, 71), (120, 84), (116, 98), (118, 112), (115, 126), (116, 139)]
    for (ax, ay), (bx, by) in zip(crack_pts, crack_pts[1:]):
        cv.line(ax, ay, bx, by, 0)
        cv.line(ax + 1, ay, bx + 1, by, 4)
        cv.line(ax - 1, ay, bx - 1, by, 1)
    cv.line(116, 98, 106, 105, 0)
    cv.line(106, 105, 100, 111, 1)
    cv.line(116, 97, 107, 104, 4)
    cv.line(196, 52, 200, 67, 0)
    cv.line(200, 67, 198, 81, 1)
    cv.line(316, 58, 319, 71, 0)  # wraps naturally into seam pier mortar
    cv.line(0, 71, 2, 83, 1)

    for y in range(56, 122):
        if y in (62, 63, 77, 91, 92, 106, 114):
            continue
        sx = 127 + (1 if 84 < y < 100 else 0)
        cv.px(sx, y, 2 if y > 108 else 5)
        if y in (57, 74, 98):
            cv.px(sx - 1, y, 2)
    cv.px(126, 55, 5)
    cv.px(128, 55, 2)
    cv.px(127, 54, 1)
    for y in range(70, 86):
        if y not in (75, 80):
            cv.px(124, y, 2 if y > 81 else 5)

    # Corroded riveted iron plates on piers
    cv.stamp_ascii(PLATE_MAIN, 95, 69)
    for bx in (96, 106, 115):
        for y in range(91, 99 + (bx % 5)):
            if rng.random() < 0.7:
                cv.px(bx, y, 1)
    cv.stamp_ascii(PLATE_LATCH, 180, 84)
    for y, dx, col in ((91, 0, 6), (92, 0, 7), (93, 0, 6), (94, 0, 1), (95, 1, 7), (96, 0, 6), (97, 0, 7), (98, 0, 1)):
        cv.px(185 + dx, y, col)

    # Deep inside LEFT pitch-black cell: low WIDE non-human curled carapace ridge & diagonal chitin rib-keel
    # Strictly asymmetric diagonal parallel ribs (zero symmetrical eye-like pairs!).
    for y in range(114, 152):
        for x in range(24, 72):
            nx = (x - 49.0) / 22.0
            arch_y = 123 + int(nx * nx * 18.0) - (2 if x < 42 else 0)
            if y < arch_y or not in_left_vault(x, y):
                continue
            dy = y - arch_y
            if dy == 0:
                cv.px(x, y, 8 if 36 <= x <= 56 else 7)
            elif dy == 1:
                cv.px(x, y, 7 if 32 <= x <= 60 else 6)
            elif dy <= 3 and dith(x, y, 2):
                cv.px(x, y, 6)
            else:
                cv.px(x, y, 0)
    # Four parallel diagonal sweeping calcified rib arcs (#4D4730/#292619) peeking asymmetrically behind bars
    for rib in (
        [(31, 134), (32, 131), (34, 128), (37, 126)],
        [(39, 137), (40, 133), (42, 129), (44, 127), (47, 126)],
        [(48, 138), (50, 134), (52, 131), (55, 129)],
        [(58, 140), (60, 137), (62, 135)],
    ):
        for i, (rx, ry) in enumerate(rib):
            cv.px(rx, ry, 14 if 0 < i < len(rib) - 1 else 13)
            cv.px(rx + 1, ry + 1, 6)

    # Deep inside RIGHT vault: subtle asymmetric diagonal fossilized spine/keel ridges in void
    for y in range(118, 152):
        for x in range(230, 280):
            nx = (x - 252.0) / 24.0
            arch_y = 129 + int(nx * nx * 15.0)
            if y < arch_y or not in_right_vault(x, y):
                continue
            dy = y - arch_y
            if dy == 0 and (x % 3 != 0):
                cv.px(x, y, 7 if 240 <= x <= 264 else 6)
            elif dy == 1 and dith(x, y, 2):
                cv.px(x, y, 6)
            else:
                cv.px(x, y, 0)
    for rib in (
        [(235, 140), (237, 136), (240, 133)],
        [(246, 142), (249, 138), (252, 135), (255, 134)],
        [(261, 141), (263, 138), (266, 136)],
    ):
        for i, (rx, ry) in enumerate(rib):
            cv.px(rx, ry, 14 if i == 1 else 13)

    # Discreet dark pore cluster tucked into RIGHT vault shadowed masonry jamb
    cv.stamp_ascii(PORE_CLUSTER, 284, 72)
    cv.px(290, 84, 13)
    cv.px(291, 85, 13)
    cv.px(289, 86, 13)

    # Left vault heavy corroded black-iron bars (drawn AFTER interior ridges so they stay recessed!)
    for b_idx, bx in enumerate((25, 35, 46, 57, 68, 78)):
        top_y = 44
        while top_y < 72 and not in_left_vault(bx, top_y):
            top_y += 1
        top_y = max(42, top_y - 1)
        bot_y = 152
        if b_idx == 3:
            for y in range(top_y, bot_y + 1):
                shift = round(math.sin(((y - 80) / 52.0) * math.pi) * 5.8) if 80 <= y <= 132 else 0
                xx = bx + shift
                cv.px(xx - 1, y, 1)
                cv.px(xx, y, 1 if y % 7 == 0 else 6)
                cv.px(xx + 1, y, 7 if 84 <= y <= 126 else 6)
            cv.stamp_ascii(BENT_JOINT, bx + 2, 103)
        else:
            for y in range(top_y, bot_y + 1):
                cv.px(bx - 1, y, 1)
                cv.px(bx, y, 1 if rng.random() < 0.14 else 6)
                cv.px(bx + 1, y, 7 if rng.random() < 0.28 else 6)
        cv.stamp_ascii(BAR_COLLAR, bx - 2, top_y + 2)
        cv.stamp_ascii(BAR_COLLAR, bx - 2, bot_y - 4)

    for x in range(20, 83):
        cv.px(x, 76, 1)
        cv.px(x, 77, 7 if x % 11 == 0 else 6)
        cv.px(x, 78, 1)
        if 55 <= x <= 65:
            if x in (55, 65):
                cv.px(x, 118, 7)
                cv.px(x, 119, 6)
            continue
        cv.px(x, 117, 1)
        cv.px(x, 118, 7 if x % 11 == 3 else 6)
        cv.px(x, 119, 1)

    # Right vault corroded iron bars (one sheared/snapped center bar gap for silhouette interest)
    for b_idx, bx in enumerate((227, 239, 251, 263, 275, 287)):
        top_y = 42
        while top_y < 76 and not in_right_vault(bx, top_y):
            top_y += 1
        top_y = max(38, top_y - 1)
        bot_y = 152
        for y in range(top_y, bot_y + 1):
            if b_idx == 2 and 78 <= y <= 116:
                continue  # broken sheared bar leaving gaping dark opening
            if b_idx == 2 and y == 77:
                cv.px(bx, y, 7)
                continue
            cv.px(bx - 1, y, 1)
            cv.px(bx, y, 1 if rng.random() < 0.16 else 6)
            cv.px(bx + 1, y, 7 if rng.random() < 0.25 else 6)
        cv.stamp_ascii(BAR_COLLAR, bx - 2, bot_y - 4)
        if top_y >= 38 and b_idx not in (2, 3):
            cv.stamp_ascii(BAR_COLLAR, bx - 2, top_y + 2)
    for x in range(220, 293):
        cv.px(x, 121, 1)
        cv.px(x, 122, 7 if x % 13 == 0 else 6)
        cv.px(x, 123, 1)
        if x < 248 or x > 266:
            cv.px(x, 75, 1)
            cv.px(x, 76, 7 if x % 9 == 0 else 6)
            cv.px(x, 77, 1)

    # Damp olive-bile cellar stains near jamb bases
    for ox, oy in ((17, 149), (18, 148), (19, 149), (18, 150), (218, 150), (219, 149), (220, 150)):
        cv.px(ox, oy, 13)

    # Crushing stepped ceiling gloom & broken bottom lintel edge
    for x in range(W):
        cy = ceiling_edge_y(x)
        for y in range(0, cy):
            if y < cy - 9:
                cv.px(x, y, 0 if dith(x, y, 4 if y < 12 else 3) else 1)
            elif y < cy - 3:
                cv.px(x, y, 1 if rng.random() < 0.72 else 2)
            else:
                cv.px(x, y, 2 if rng.random() < 0.65 else 1)
        if 20 <= cy < 38:
            cv.px(x, cy, 0 if x % 5 == 0 else 1)
            if x % 7 < 3 and cy > 23:
                cv.px(x, cy - 1, 3)

    # Exposed iron rebar inside left & right ceiling breaches
    for rx in (35, 43, 52, 60, 65):
        cv.line(rx, 8, rx + (-2 if rx == 52 else 0), 27 + (rx % 4), 1)
        cv.line(rx + 1, 9, rx + 1 + (-2 if rx == 52 else 0), 24 + (rx % 3), 6)
    cv.line(31, 17, 65, 19, 1)
    cv.line(31, 18, 65, 20, 6)
    cv.line(34, 24, 60, 23, 1)

    for (ax, ay, bx, by, col) in (
        (238, 2, 241, 18, 6), (250, 0, 248, 16, 6), (251, 0, 249, 14, 1),
        (262, 0, 260, 17, 6), (273, 0, 275, 16, 6), (282, 4, 280, 26, 6),
        (236, 12, 283, 10, 1), (236, 13, 283, 11, 6),
        (241, 41, 248, 50, 6), (277, 39, 272, 49, 6),
    ):
        cv.line(ax, ay, bx, by, col)

    # Full-width seamless bolted dark overhead conduit pipe (wraps identically x=319 -> x=0)
    for x in range(W):
        py = 36
        cv.px(x, py - 1, 1)
        cv.px(x, py, 6)
        cv.px(x, py + 1, 1 if x % 16 == 0 else 7)
        cv.px(x, py + 2, 6)
        cv.px(x, py + 3, 1)
    for mx in (30, 96, 152, 210, 274, 316):
        cv.rect(mx - 2, 33, 5, 9, 1)
        cv.line(mx - 1, 34, mx - 1, 40, 6)
        cv.px(mx, 34, 7)
        cv.px(mx, 40, 7)

    # Sparse damp dangling filaments & left-arch short chain
    for fx, fy0, fy1 in ((12, 29, 43), (44, 20, 32), (138, 29, 46), (170, 28, 41), (206, 30, 48), (298, 29, 44)):
        cx = fx
        for y in range(fy0, fy1 + 1):
            cv.px(cx, y, 6 if y < fy0 + 5 else 1)
            if y == fy1:
                cv.px(cx, y, 7)
            if rng.random() < 0.14:
                cx += rng.choice((-1, 1))
    for y in range(46, 62):
        link = (y - 46) % 4
        if link in (0, 2):
            cv.px(80, y, 6)
            cv.px(81, y, 7)
        elif link == 1:
            cv.px(79, y, 1)
            cv.px(82, y, 6)
        else:
            cv.px(80, y, 1)
            cv.px(81, y, 6)

    # Lower plinth & crushing subfloor shadow (y=153..179), seamlessly wrapped horizontal slab joints
    for y in range(153, H):
        for x in range(W):
            if y == 153:
                cv.px(x, y, 1 if x % 32 == 0 else 2)
            elif y == 154:
                cv.px(x, y, 0 if x % 32 == 0 else 1)
            elif y < 164:
                j1 = x % 40 == 0
                cv.px(x, y, 0 if (j1 or y == 163) else (2 if rng.random() < 0.42 else 1))
            elif y < 171:
                j2 = (x + 20) % 40 == 0
                cv.px(x, y, 0 if (j2 or y == 170) else (1 if rng.random() < 0.62 else 0))
            else:
                cv.px(x, y, 1 if dith(x, y, 1 if y < 175 else 0) else 0)

    # Subtle 2x2 Bayer-dithered corpse-verdigris fog pooling near bottom seam (y=155..179) with gentle periodic curls
    # Wavelengths 32, 40, 64, 80 all divide W=320 evenly -> EXACT horizontal wrap seam!
    def periodic_dist(x: int, cx: float) -> float:
        d = abs(x - cx)
        return min(d, W - d)

    for y in range(139, H):
        for x in range(W):
            w_a = math.sin(2.0 * math.pi * x / 32.0) * 1.1
            w_b = math.cos(2.0 * math.pi * x / 64.0) * 1.8
            w_c = math.sin(2.0 * math.pi * x / 80.0) * 2.1
            env_l = math.exp(-(periodic_dist(x, 51) ** 2) / (2 * 40 * 40)) * 0.46
            env_s = math.exp(-(periodic_dist(x, 152) ** 2) / (2 * 24 * 24)) * 0.34
            env_r = math.exp(-(periodic_dist(x, 256) ** 2) / (2 * 44 * 44)) * 0.40
            top_y = 154.0 - (env_l + env_s + env_r) * 14.0 + w_a + w_b + w_c
            depth = y - top_y
            if depth <= 0:
                continue

            cur = cv.get(x, y)
            # Keep foreground corroded bars crisp where fog leaks through the cell mouths
            if y < 153 and cur in (6, 7) and depth < 12:
                continue

            curl = (
                0.5
                + 0.28 * math.sin(2.0 * math.pi * (x + y * 0.6) / 80.0)
                + 0.22 * math.cos(2.0 * math.pi * (x - y * 0.4) / 40.0)
            )
            if y >= 170:
                fog_col = 9 if dith(x, y, 1) else 0
                lv = 2 if y < 175 else 1
            elif depth < 4.0:
                fog_col = 9
                lv = 1 if depth < 2.0 else 2
            elif depth < 10.5:
                fog_col = 10 if curl > 0.60 else 9
                lv = 2
            elif depth < 15.5:
                fog_col = 11 if (curl > 0.64 and 155 <= y <= 165) else 10
                lv = 2 if fog_col == 11 else 3
            else:
                fog_col = 10 if curl > 0.48 else 9
                lv = 2 if y < 167 else 1

            if fog_col >= 0 and dith(x, y, lv):
                cv.px(x, y, fog_col)

    # Sparse upper cold wisps inside vaulted darks (far from tile seam)
    for y in range(44, 62):
        for x in range(26, 286):
            in_l = 28 <= x <= 78 and 48 <= y <= 58
            in_r = 228 <= x <= 282 and 46 <= y <= 58
            if not (in_l or in_r):
                continue
            if cv.get(x, y) not in (0, 1):
                continue
            band = math.exp(-((y - (53 if in_l else 51)) ** 2) / 8.0)
            lobe = 0.5 + 0.5 * math.sin(2.0 * math.pi * x / 80.0 + (0.6 if in_l else 2.1))
            if band * lobe > 0.65 and dith(x, y, 1):
                cv.px(x, y, 10 if band * lobe > 0.82 else 9)

    # Sparse strictly-solitary #7D857B wet specular glints (applied last; adj8==0 verified toroidally)
    for gx, gy in (
        (62, 101), (63, 112),       # bent bar wet lip
        (96, 70), (115, 83),        # main iron plate rivets
        (181, 85),                  # latch plate rivet
        (30, 40), (152, 40), (210, 40), (274, 40),  # conduit bracket dew rims
        (138, 46), (206, 48),       # dangling filament tips
        (251, 77),                  # sheared bar tip dew
        (110, 158), (242, 159),     # wet plinth seam specks
    ):
        cv.px(gx, gy, GLINT_IDX)

    return upscale_nearest(cv.to_image(opaque_rgb=True))


# ------------------------------------------------------------------ 2) p11_specimen_plaque_chitin.png (64x64 -> 256x256)


def build_specimen_plaque() -> Image.Image:
    W, H = 64, 64
    cv = Canvas(W, H, fill=-1)
    cx, cy = 32, 26  # exact native socket matching (0, -24) in 256x256 local coords!

    # Asymmetric notched heavy oxblood-iron plaque mask (outer mounting ears + chipped corners)
    def in_plate(x: int, y: int) -> bool:
        if x < 5 or x > 58 or y < 3 or y > 60:
            return False
        # Top/bottom horizontal iron mounting lugs
        if (2 <= y <= 5 or 58 <= y <= 60) and (15 <= x <= 21 or 42 <= x <= 48):
            return True
        # Main heavy vertical body with notched shoulders & corroded asymmetric edge chips
        if x < 7 or x > 56 or y < 5 or y > 58:
            return False
        # Corner chamfers
        if (x + y < 17) or ((63 - x) + y < 17) or (x + (63 - y) < 17) or ((63 - x) + (63 - y) < 17):
            return False
        # Deliberate irregular industrial notches on outer perimeter
        if (x == 7 and 22 <= y <= 26) or (x == 56 and 37 <= y <= 40) or (y == 5 and 30 <= x <= 33):
            return False
        if (x == 8 and y == 24) or (x == 55 and y == 38):
            return False
        return True

    # Base heavy oxblood-iron plate beveling
    for y in range(H):
        for x in range(W):
            if not in_plate(x, y):
                continue
            outer = any(not in_plate(x + dx, y + dy) for dx, dy in ((1, 0), (-1, 0), (0, 1), (0, -1)))
            edge2 = any(not in_plate(x + dx, y + dy) for dx, dy in ((2, 0), (-2, 0), (0, 2), (0, -2)))
            top_left = (y < 14 or x < 14)
            bot_right = (y > 50 or x > 50)
            if outer:
                cv.px(x, y, 0)
            elif edge2:
                cv.px(x, y, 4 if (x < 34 and y < 22) else (1 if bot_right else 3))
            elif y <= 10 or x <= 11:
                cv.px(x, y, 3 if (x + y) % 5 else 2)
            elif y >= 53 or x >= 52:
                cv.px(x, y, 1 if (x + y) % 3 else 2)
            else:
                # Brushed oxblood-maroon iron inner plate face
                band = 2
                if y < 16 and dith(x, y, 2):
                    band = 3
                elif y > 48 and dith(x, y, 2):
                    band = 1
                elif top_left and (x + y) % 7 == 0:
                    band = 3
                cv.px(x, y, band)

    # Riveted corroded iron corner gusset straps (bruised-plum metal)
    for lx, ly in ((17, 3), (44, 3), (17, 58), (44, 58)):
        cv.rect(lx - 1, ly, 5, 2, 6)
        cv.px(lx, ly, 7)
        cv.px(lx + 2, ly, 7)
    for rx, ry in ((11, 10), (52, 10), (11, 53), (52, 53), (18, 6), (45, 6), (18, 57), (45, 57)):
        cv.rect(rx - 1, ry - 1, 3, 3, 1)
        cv.px(rx, ry, 7)
        cv.px(rx - 1, ry - 1, 6)
        cv.px(rx + 1, ry + 1, 0)
    # Recessed horizontal iron seam grooves & subtle rust/seepage hairline (#4A2029)
    for x in range(12, 52):
        cv.px(x, 38, 1)
        cv.px(x, 39, 6 if x % 6 else 7)
        if x in (13, 14, 15, 36, 37, 46, 47):
            cv.px(x, 38, 5)
    for y in range(15, 37):
        if y in (19, 24, 31):
            continue
        cv.px(13, y, 5 if y % 3 == 0 else 1)
    cv.line(49, 16, 49, 29, 1)
    cv.px(49, 21, 5)
    cv.px(49, 22, 5)
    cv.px(49, 25, 4)

    # Lower recessed specimen chamber tray (y=40..54, x=12..51)
    for y in range(41, 55):
        for x in range(12, 52):
            if y == 41 or x == 12:
                cv.px(x, y, 0)
            elif y == 54:
                cv.px(x, y, 1)
            elif y == 53 or x == 51:
                cv.px(x, y, 3 if (x + y) % 4 else 4)
            else:
                cv.px(x, y, 0 if dith(x, y, 3 if y < 48 else 2) else 1)

    # Non-human calcified baleen rib arc / segmented chitin keel mounted diagonally inside lower tray
    # Asymmetric sweep + downward baleen comb-ribs + bolted iron specimen clamps (zero jaw/face shape!)
    baleen_spine: list[tuple[int, int]] = []
    for i in range(32):
        t = i / 31.0
        sx = int(round(16 + t * 30))
        sy = int(round(49 - math.sin(t * 2.1) * 5.2 - t * 1.4))
        baleen_spine.append((sx, sy))
    for i, (sx, sy) in enumerate(baleen_spine):
        cv.px(sx, sy - 1, 13 if i in (0, 31) else 14)
        cv.px(sx, sy, 14 if i % 4 != 0 else 13)
        cv.px(sx, sy + 1, 13)
        cv.px(sx, sy + 2, 6)
        if i % 6 == 0 and 2 < i < 28:
            cv.px(sx, sy - 2, 7)
            cv.px(sx + 1, sy - 2, 14 if i in (6, 18) else 13)
        # Sparse fanned baleen fringes descending at asymmetric angle into dark tray
        if i in (5, 9, 13, 18, 22, 26):
            flen = 4 if i in (9, 13, 18) else 3
            for k in range(1, flen + 1):
                fx = sx - (1 if k >= 3 else 0)
                fy = sy + 1 + k
                if fy < 53:
                    cv.px(fx, fy, 13 if k >= 2 else 14)
    # Dark iron mounting clamps strapping the specimen down to the inspection tray
    for clamp_x in (21, 39):
        for y in range(41, 53):
            cv.px(clamp_x - 1, y, 1)
            cv.px(clamp_x, y, 7 if y % 4 != 0 else 6)
            cv.px(clamp_x + 1, y, 6)
        cv.px(clamp_x, 42, 7)
        cv.px(clamp_x, 51, 7)
    # Small corner notched inventory tab (bottom-right)
    cv.rect(45, 48, 5, 4, 6)
    cv.px(46, 49, 13)
    cv.px(48, 50, 13)

    # Clean recessed pitch-black central aperture centered around (32, 26) for WatchingEye socket
    # Slightly octagonal industrial peephole collar surrounding pure #040305 interior void!
    rx_in, ry_in = 8.6, 7.6
    for y in range(cy - 12, cy + 13):
        for x in range(cx - 13, cx + 14):
            dx = (x - cx) / rx_in
            dy = (y - cy) / ry_in
            d = dx * dx + dy * dy
            if d <= 1.0:
                cv.px(x, y, 0)  # pure pitch-black void socket (zero painted eye!)
            elif d <= 1.28:
                # Inner shadowed lip
                cv.px(x, y, 1 if dy > -0.35 else 6)
            elif d <= 1.72:
                # Heavy bolted bruised-iron flange bezel
                if dy < -0.55:
                    cv.px(x, y, 4 if dx < 0.35 else 3)
                elif dy > 0.65:
                    cv.px(x, y, 1)
                else:
                    cv.px(x, y, 7 if (dx < 0 and dy < 0.25) else 6)
            elif d <= 2.02:
                cv.px(x, y, 0 if dy > 0.2 else 1)

    # 4 recessed iron bolts on the aperture collar
    for bx, by in ((21, 20), (43, 20), (21, 32), (43, 32)):
        cv.px(bx, by, 7)
        cv.px(bx + 1, by, 1)
        cv.px(bx, by + 1, 1)

    # Exactly 2 strictly solitary #7D857B wet specular glints (adj8 == 0)
    cv.px(11, 10, GLINT_IDX)   # top-left gusset rivet
    cv.px(25, 17, GLINT_IDX)   # upper-left flange bevel

    return upscale_nearest(cv.to_image(opaque_rgb=False))


# ------------------------------------------------------------------ 3) p11_gill_sac_anomaly.png (96x24 -> 384x96, 4f x 24x24)


def build_gill_sac_anomaly() -> Image.Image:
    FW, FH, NF = 24, 24, 4
    cv = Canvas(FW * NF, FH, fill=-1)

    def draw_niche_and_bars(ox: int, draw_sac: Callable[[Canvas, int], None]) -> None:
        # Irregular dark recessed niche cavity silhouette (binary alpha outside!)
        for y in range(1, FH - 1):
            for x in range(2, FW - 2):
                nx = (x - 11.5) / 8.8
                ny = (y - 11.5) / 10.2
                # Slight arched vault top, flat recessed bottom
                if y > 17:
                    if 4 <= x <= 19 and y <= 21:
                        cv.px(ox + x, y, 0)
                elif nx * nx + ny * ny <= 1.0:
                    cv.px(ox + x, y, 0)
        # Subtle bruised oxblood stone lip around cavity perimeter (reads cleanly over dark walls)
        for y in range(1, FH - 1):
            for x in range(1, FW - 1):
                if cv.get(ox + x, y) != -1:
                    continue
                if any(cv.get(ox + x + dx, y + dy) == 0 for dx, dy in ((1, 0), (-1, 0), (0, 1), (0, -1))):
                    cv.px(ox + x, y, 1 if y > 13 else (3 if x < 11 else 2))

        draw_sac(cv, ox)

        # Thin dark corroded vertical prison bar hints in front of the sac (x=5 and x=18)
        for bx in (5, 18):
            for y in range(2, 22):
                if cv.get(ox + bx, y) != -1 or 3 <= y <= 20:
                    cv.px(ox + bx, y, 1)
                if cv.get(ox + bx + 1, y) != -1 and bx == 5:
                    cv.px(ox + bx + 1, y, 6)
                if cv.get(ox + bx - 1, y) != -1 and bx == 18:
                    cv.px(ox + bx - 1, y, 6)
        cv.px(ox + 5, 6, 7)
        cv.px(ox + 18, 15, 7)

    # f0: dormant curled pendulous sac hanging from top-left with 3 tightly SEALED diagonal gill creases
    def f0(c: Canvas, ox: int) -> None:
        sac = [
            ".677667c........",
            "6788777bc.......",
            "67876677bc......",
            "677607787b......",
            "6760678776......",
            "6776770676......",
            "678760677c......",
            ".677677066......",
            ".66776067b......",
            "..6776676.......",
            "...66666........",
        ]
        c.stamp_ascii(sac, ox + 6, 5)
        c.px(ox + 7, 4, 6)
        c.px(ox + 8, 4, 7)
        c.px(ox + 9, 4, 6)
        c.px(ox + 12, 4, 13)

    # f1: swollen pulsing sac dropping lower & pressing near bars, diagonal gill creases parting slightly
    def f1(c: Canvas, ox: int) -> None:
        sac = [
            ".6788777c.......",
            "67887767bc......",
            "678760577bc.....",
            "6776007877c.....",
            "6787677706b.....",
            "67876050776.....",
            "6787607787c.....",
            "67767760506.....",
            ".678760077b.....",
            ".677766776......",
            "..67876666......",
            "...666666.......",
        ]
        c.stamp_ascii(sac, ox + 5, 5)
        c.px(ox + 7, 4, 6)
        c.px(ox + 8, 4, 7)
        c.px(ox + 9, 4, 7)
        c.px(ox + 13, 4, 14)
        c.px(ox + 14, 5, 13)

    # f2: fully flared breathing gill-sac — 3 wide diagonal stacked gill-slits with raw #4A2029 inner rim,
    # calcified chitin dorsal spine ribs flaring along right flank, and 2 strictly solitary #7D857B wet glints
    def f2(c: Canvas, ox: int) -> None:
        sac = [
            "..6788877bc.....",
            ".678877678bc....",
            ".6786005078bc...",
            "678760006787c...",
            "678777760578b...",
            "678600500077c...",
            "678760006787b...",
            "677777605077c...",
            ".67860000786b...",
            ".6787606787c....",
            "..67887776c6....",
            "...67766666.....",
        ]
        c.stamp_ascii(sac, ox + 5, 4)
        c.px(ox + 8, 3, 6)
        c.px(ox + 9, 3, 7)
        for rx, ry, col in (
            (15, 4, 14), (16, 5, 13),
            (17, 7, 14), (17, 8, 13),
            (17, 11, 14), (16, 13, 13),
            (6, 12, 13), (6, 13, 14),
        ):
            c.px(ox + rx, ry, col)
        # Two strictly solitary non-adjacent wet glints (distance > 7 px!)
        c.px(ox + 8, 5, GLINT_IDX)
        c.px(ox + 15, 13, GLINT_IDX)

    # f3: recoiled/retreated almost completely into upper-left #040305 pitch shadow
    def f3(c: Canvas, ox: int) -> None:
        tiny = [
            "6787c...",
            "6766c...",
            "666.....",
            ".6......",
        ]
        c.stamp_ascii(tiny, ox + 7, 4)
        c.px(ox + 12, 5, 14)
        c.px(ox + 13, 6, 13)

    for idx, fn in enumerate((f0, f1, f2, f3)):
        draw_niche_and_bars(idx * FW, fn)

    return upscale_nearest(cv.to_image(opaque_rgb=False))


# ------------------------------------------------------------------ 4) p11_cave_arachnid.png (64x12 -> 256x48, 4f x 16x12)


def build_cave_arachnid() -> Image.Image:
    FW, FH, NF = 16, 12, 4
    cv = Canvas(FW * NF, FH, fill=-1)

    def draw_leg(ox: int, pts: list[tuple[int, int]], tip_col: int = 14) -> None:
        for (ax, ay), (bx, by) in zip(pts, pts[1:]):
            cv.line(ox + ax, ay, ox + bx, by, 6)
        if len(pts) >= 2:
            kx, ky = pts[1]
            cv.px(ox + kx, ky, 8)
        tx, ty = pts[-1]
        cv.px(ox + tx, ty, tip_col)

    def draw_body(ox: int, dy: int, glint_xy: tuple[int, int], palp_dx: int, palp_dy: int) -> None:
        # Tapered prosoma pointing RIGHT + bulky raised blind abdomen trailing LEFT (strictly connected)
        body = [
            ".6886...",
            "6688666.",
            "60066866",
            ".600006.",
        ]
        cv.stamp_ascii(body, ox + 3, 4 + dy)
        # Blind curved sensory pedipalps reaching RIGHT (zero eyes!)
        cv.line(ox + 10, 6 + dy, ox + 12 + palp_dx, 5 + dy + palp_dy, 6)
        cv.px(ox + 13 + palp_dx, 4 + dy + palp_dy, 14)
        cv.line(ox + 10, 7 + dy, ox + 12, 8 + dy, 6)
        cv.px(ox + 13, 8 + dy, 14)
        # Single off-center dorsal wet sheen glint perched on high abdomen ridge (NOT dead-center like an eye!)
        cv.px(ox + glint_xy[0], glint_xy[1] + dy, GLINT_IDX)

    # 4 genuinely distinct alternating 8-connected gait poses facing RIGHT
    poses = [
        # f0: low crouch — front leg anchored far right, hind leg swept back
        (0, (5, 4), 0, 0, [
            [(5, 5), (3, 2), (1, 4)],       # upper rear
            [(8, 5), (10, 2), (12, 3)],     # upper front
            [(4, 7), (2, 8), (1, 10)],      # lower rear
            [(6, 7), (5, 9), (5, 11)],      # lower mid
            [(9, 7), (11, 9), (14, 10)],    # lower front
        ]),
        # f1: lifted stride — body +1px up, front leg arches high forward, rear pulls under
        (-1, (5, 4), 1, -1, [
            [(5, 4), (4, 1), (2, 3)],       # upper rear lifted
            [(8, 4), (11, 1), (13, 2)],     # upper front reaching high
            [(4, 6), (3, 8), (3, 10)],      # lower rear tucked forward
            [(7, 6), (8, 8), (8, 10)],      # lower mid planted
            [(9, 6), (12, 7), (14, 9)],     # lower front striking down
        ]),
        # f2: opposing settled stride — rear extended far left, upper mid arches forward
        (0, (6, 4), 0, -1, [
            [(5, 5), (2, 2), (1, 5)],       # upper rear extended
            [(8, 5), (9, 2), (11, 1)],      # upper front stepping up
            [(4, 7), (1, 9), (1, 11)],      # lower rear pushing back
            [(7, 7), (7, 9), (9, 11)],      # lower mid angled forward
            [(9, 7), (11, 8), (12, 10)],    # lower front planted closer
        ]),
        # f3: transition lift — body +1px up, front tucks under prosoma, hind kicks back
        (-1, (6, 4), 0, 1, [
            [(5, 4), (3, 1), (1, 2)],       # upper rear kicking high
            [(8, 4), (10, 2), (12, 4)],     # upper front sweeping down
            [(4, 6), (2, 7), (1, 9)],       # lower rear kicking back
            [(6, 6), (5, 8), (4, 10)],      # lower mid crossing back
            [(9, 6), (10, 8), (11, 10)],    # lower front pulling under
        ]),
    ]

    for i, (dy, glint_xy, pdx, pdy, legs) in enumerate(poses):
        ox = i * FW
        for leg in legs:
            draw_leg(ox, leg)
        draw_body(ox, dy, glint_xy, pdx, pdy)
        # Assert entire frame is a single 8-connected component (zero floating pixel dots!)
        sub = cv.buf[:, ox : ox + FW] >= 0
        ys, xs = np.where(sub)
        seen = {(int(ys[0]), int(xs[0]))}
        stack = list(seen)
        while stack:
            cy, cx = stack.pop()
            for ny in (cy - 1, cy, cy + 1):
                for nx in (cx - 1, cx, cx + 1):
                    if 0 <= ny < FH and 0 <= nx < FW and sub[ny, nx] and (ny, nx) not in seen:
                        seen.add((ny, nx))
                        stack.append((ny, nx))
        assert len(seen) == int(sub.sum()), f"arachnid frame {i} disconnected: {len(seen)} != {int(sub.sum())}"

    return upscale_nearest(cv.to_image(opaque_rgb=False))

# ------------------------------------------------------------------ Strict verification & preview


def check_solitary_glints(img_native: Image.Image, label: str, wrap_x: bool = False) -> int:
    rgba = np.array(img_native.convert("RGBA"))
    h, w, _ = rgba.shape
    mask = (
        (rgba[:, :, 0] == GLINT_RGB[0])
        & (rgba[:, :, 1] == GLINT_RGB[1])
        & (rgba[:, :, 2] == GLINT_RGB[2])
        & (rgba[:, :, 3] == 255)
    )
    ys, xs = np.where(mask)
    for y, x in zip(ys.tolist(), xs.tolist()):
        adj8 = 0
        for dy in (-1, 0, 1):
            for dx in (-1, 0, 1):
                if dx == 0 and dy == 0:
                    continue
                ny = y + dy
                nx = (x + dx) % w if wrap_x else x + dx
                if 0 <= ny < h and 0 <= nx < w and mask[ny, nx]:
                    adj8 += 1
        assert adj8 == 0, f"{label}: #7D857B glint at ({x},{y}) has adj8={adj8}"
    return len(xs)


def verify_output(path: Path, expected_size: tuple[int, int], is_bg: bool) -> dict[str, object]:
    with Image.open(path) as im:
        im.load()
        assert im.size == expected_size, f"{path.name}: size {im.size} != {expected_size}"
        assert im.width % SCALE == 0 and im.height % SCALE == 0
        # Verify exact 4x nearest-neighbor pixel blocks
        arr_full = np.array(im.convert("RGBA"))
        blocks = arr_full.reshape(im.height // SCALE, SCALE, im.width // SCALE, SCALE, 4)
        assert np.all(blocks == blocks[:, :1, :, :1, :]), f"{path.name}: non-nearest 4x block detected"

        native = Image.fromarray(blocks[:, 0, :, 0, :], mode="RGBA")
        arr = np.array(native)
        alpha = arr[:, :, 3]
        if is_bg:
            assert np.all(alpha == 255), f"{path.name}: BG must be fully opaque"
        else:
            uniq_a = set(np.unique(alpha).tolist())
            assert uniq_a.issubset({0, 255}) and 0 in uniq_a and 255 in uniq_a, (
                f"{path.name}: expected binary alpha {{0,255}}, got {uniq_a}"
            )

        opaque_pixels = arr[alpha == 255][:, :3]
        uniq_rgb = {tuple(map(int, c)) for c in np.unique(opaque_pixels, axis=0)}
        off_palette = uniq_rgb - PALETTE_SET
        assert not off_palette, f"{path.name}: off-palette colors {off_palette}"
        assert len(uniq_rgb) <= 16, f"{path.name}: {len(uniq_rgb)} colors > 16"

        glints = check_solitary_glints(native, path.name, wrap_x=is_bg)
        stats: dict[str, object] = {
            "name": path.name,
            "size": f"{im.width}x{im.height}",
            "mode": im.mode,
            "unique_colors": len(uniq_rgb),
            "off_palette": 0,
            "glints": glints,
        }
        if is_bg:
            dark_count = sum(
                1 for px in map(tuple, opaque_pixels.tolist()) if px in DARK_SET
            )
            dark_share = dark_count / len(opaque_pixels)
            assert dark_share >= 0.50, f"{path.name}: dark_share={dark_share:.3f} < 0.50"
            # Horizontal seam metric on native 320x180 grid comparing col 0 and col 319
            col_l = arr[:, 0, :3].astype(np.int16)
            col_r = arr[:, -1, :3].astype(np.int16)
            mad = float(np.mean(np.abs(col_l - col_r)))
            exact_match = float(np.mean(np.all(col_l == col_r, axis=1)))
            # Compare against typical adjacent interior columns for context
            adj_mads = [
                float(np.mean(np.abs(arr[:, x, :3].astype(np.int16) - arr[:, x + 1, :3].astype(np.int16))))
                for x in range(arr.shape[1] - 1)
            ]
            stats["dark_share"] = round(dark_share, 4)
            stats["seam_mad"] = round(mad, 3)
            stats["seam_exact_pct"] = round(exact_match * 100.0, 1)
            stats["interior_adj_mad_mean"] = round(float(np.mean(adj_mads)), 3)
        return stats


def make_checker_mat(w: int, h: int, cell: int = 8) -> Image.Image:
    mat = np.zeros((h, w, 3), dtype=np.uint8)
    c0 = np.array(PALETTE_RGB[1], dtype=np.uint8)
    c1 = np.array(PALETTE_RGB[2], dtype=np.uint8)
    for y in range(h):
        for x in range(w):
            mat[y, x] = c0 if ((x // cell) + (y // cell)) % 2 == 0 else c1
    return Image.fromarray(mat, mode="RGB")


def build_preview(
    bg_path: Path, plaque_path: Path, gill_path: Path, arach_path: Path
) -> None:
    PREVIEW_PATH.parent.mkdir(parents=True, exist_ok=True)
    pw, ph = 1360, 1650
    sheet = Image.new("RGB", (pw, ph), PALETTE_RGB[0])
    draw = ImageDraw.Draw(sheet)

    bg = Image.open(bg_path).convert("RGB")
    plaque = Image.open(plaque_path).convert("RGBA")
    gill = Image.open(gill_path).convert("RGBA")
    arach = Image.open(arach_path).convert("RGBA")

    pad = 40
    border = PALETTE_RGB[4]
    label_col = PALETTE_RGB[15]
    accent = PALETTE_RGB[14]

    # 1) Full corridor BG
    draw.text((pad, 14), "1. p11_oxblood_corridor_bg.png  (1280x720, native 320x180 @ 4x NEAREST)", fill=label_col)
    sheet.paste(bg, (pad, 34))
    draw.rectangle([pad - 1, 33, pad + bg.width, 34 + bg.height], outline=border)

    # 2) 2x side-by-side seam check strip (right half of tile 1 meeting left half of tile 2, unobstructed!)
    sy = 774
    draw.text((pad, sy - 20), "2. SEAM CHECK (x=160..319 | x=0..159 stitched at 4x; marker above seam only)", fill=label_col)
    half_w = bg.width // 2
    seam_strip = Image.new("RGB", (bg.width, bg.height // 2), PALETTE_RGB[0])
    right_half = bg.crop((half_w, 0, bg.width, bg.height)).resize((half_w, bg.height // 2), Image.Resampling.NEAREST)
    left_half = bg.crop((0, 0, half_w, bg.height)).resize((half_w, bg.height // 2), Image.Resampling.NEAREST)
    seam_strip.paste(right_half, (0, 0))
    seam_strip.paste(left_half, (half_w, 0))
    sheet.paste(seam_strip, (pad, sy))
    draw.rectangle([pad - 1, sy - 1, pad + seam_strip.width, sy + seam_strip.height], outline=border)
    seam_x = pad + half_w
    draw.line([(seam_x, sy - 12), (seam_x, sy - 2)], fill=accent, width=2)
    draw.line([(seam_x, sy + seam_strip.height + 2), (seam_x, sy + seam_strip.height + 12)], fill=accent, width=2)

    # 3) Bottom row: plaque + crosshair, gill-sac 4f zoomed, cave arachnid 4f zoomed
    by = 1176
    # Plaque
    draw.text((pad, by - 22), "3. p11_specimen_plaque_chitin.png (256x256)", fill=label_col)
    mat_p = make_checker_mat(256, 256, 16)
    mat_p.paste(plaque, (0, 0), plaque)
    sheet.paste(mat_p, (pad, by))
    draw.rectangle([pad - 1, by - 1, pad + 256, by + 256], outline=border)
    # Preview-only faint crosshair at socket (0, -24) -> (128, 104)
    cx, cy = pad + 128, by + 104
    draw.line([(cx - 18, cy), (cx + 18, cy)], fill=PALETTE_RGB[14], width=1)
    draw.line([(cx, cy - 18), (cx, cy + 18)], fill=PALETTE_RGB[14], width=1)
    draw.text((pad, by + 266), "crosshair = (0,-24) WatchingEye socket (preview only)", fill=accent)

    # Gill-sac anomaly (4f x 96x96 zoomed 1.5 -> clean integer 1x/2x? Use exact integer 2x native -> 144? Use exact 1x of 384x96 or 2x = 768x192!)
    gx = pad + 300
    draw.text((gx, by - 22), "4. p11_gill_sac_anomaly.png (384x96 @ 2x -> 768x192)", fill=label_col)
    gill_z = gill.resize((gill.width * 2, gill.height * 2), Image.Resampling.NEAREST)
    mat_g = make_checker_mat(gill_z.width, gill_z.height, 16)
    mat_g.paste(gill_z, (0, 0), gill_z)
    sheet.paste(mat_g, (gx, by))
    draw.rectangle([gx - 1, by - 1, gx + gill_z.width, by + gill_z.height], outline=border)
    for fi in range(4):
        draw.text((gx + fi * 192 + 6, by + gill_z.height + 6), f"f{fi}", fill=accent)

    # Cave arachnid (256x48 zoomed exact 3x -> 768x144!)
    ay = by + 244
    draw.text((gx, ay - 22), "5. p11_cave_arachnid.png (256x48 @ 3x -> 768x144, facing right)", fill=label_col)
    arach_z = arach.resize((arach.width * 3, arach.height * 3), Image.Resampling.NEAREST)
    mat_a = make_checker_mat(arach_z.width, arach_z.height, 16)
    mat_a.paste(arach_z, (0, 0), arach_z)
    sheet.paste(mat_a, (gx, ay))
    draw.rectangle([gx - 1, ay - 1, gx + arach_z.width, ay + arach_z.height], outline=border)
    for fi in range(4):
        draw.text((gx + fi * 192 + 6, ay + arach_z.height + 6), f"f{fi}", fill=accent)

    # Palette swatch bar along the very bottom
    sy_pal = ph - 48
    sw = 64
    for i, rgb in enumerate(PALETTE_RGB):
        x0 = pad + i * (sw + 10)
        draw.rectangle([x0, sy_pal, x0 + sw, sy_pal + 22], fill=rgb, outline=PALETTE_RGB[7])
        draw.text((x0 + 2, sy_pal + 25), f"{i:02d} {PALETTE_HEX[i]}", fill=label_col)

    sheet.save(PREVIEW_PATH, format="PNG")


def main() -> None:
    OUT_DIR.mkdir(parents=True, exist_ok=True)
    outputs = [
        (OUT_DIR / "p11_oxblood_corridor_bg.png", build_corridor_bg(), (1280, 720), True),
        (OUT_DIR / "p11_specimen_plaque_chitin.png", build_specimen_plaque(), (256, 256), False),
        (OUT_DIR / "p11_gill_sac_anomaly.png", build_gill_sac_anomaly(), (384, 96), False),
        (OUT_DIR / "p11_cave_arachnid.png", build_cave_arachnid(), (256, 48), False),
    ]
    for path, img, size, is_bg in outputs:
        img.save(path, format="PNG")
        stats = verify_output(path, size, is_bg)
        print(f"OK {stats}")

    build_preview(*(o[0] for o in outputs))
    print(f"PREVIEW {PREVIEW_PATH}")


if __name__ == "__main__":
    main()
