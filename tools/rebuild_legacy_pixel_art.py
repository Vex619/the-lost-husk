#!/usr/bin/env python3
"""Rebuild 11 legacy humanoid/smooth-vector murals & props as crisp Visual Bible 02 pixel art.

All artwork uses strictly non-human silhouettes, Bayer 4x4 dithering, dark #040305
outlines, and the locked 16-color palette (zero smooth gradients, zero neon slop).
Exact output dimensions and horizontal frame counts match existing scene expectations.
"""

from __future__ import annotations

import math
import os
from PIL import Image, ImageDraw

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))

# Visual Bible 02 — strict 16-color palette
VOID = (4, 3, 5, 255)          # #040305
OX_DARK = (23, 10, 15, 255)    # #170A0F
OX_MID = (41, 16, 23, 255)     # #291017
OX_LIGHT = (55, 25, 33, 255)   # #371921
OX_FLESH = (74, 32, 41, 255)   # #4A2029
OX_CLOT = (94, 29, 34, 255)    # #5E1D22
ASH_DARK = (30, 29, 35, 255)   # #1E1D23
ASH_MID = (51, 50, 58, 255)    # #33323A
STEEL = (70, 69, 75, 255)      # #46454B
BONE = (125, 133, 123, 255)    # #7D857B
SUMP_DARK = (22, 33, 30, 255)  # #16211E
SUMP_MID = (34, 48, 43, 255)   # #22302B
SUMP_RIM = (50, 66, 59, 255)   # #32423B
BRASS = (77, 71, 48, 255)      # #4D4730
ACCENT_RED = (166, 52, 52, 255) # #A63434
ACCENT_CYAN = (56, 245, 255, 255) # #38F5FF
TRANSPARENT = (0, 0, 0, 0)

BAYER4 = (
    (0, 8, 2, 10),
    (12, 4, 14, 6),
    (3, 11, 1, 9),
    (15, 7, 13, 5),
)


def bayer(x: int, y: int) -> float:
    return (BAYER4[y & 3][x & 3] + 0.5) / 16.0


def new_grid(w: int, h: int, bg: tuple[int, int, int, int] = TRANSPARENT) -> Image.Image:
    return Image.new("RGBA", (w, h), bg)


def px(img: Image.Image, x: int, y: int, col: tuple[int, int, int, int]) -> None:
    if 0 <= x < img.width and 0 <= y < img.height:
        img.putpixel((x, y), col)


def fill_dither_rect(
    img: Image.Image,
    x0: int,
    y0: int,
    x1: int,
    y1: int,
    c_top: tuple[int, int, int, int],
    c_bot: tuple[int, int, int, int],
) -> None:
    h = max(1, y1 - y0)
    for y in range(max(0, y0), min(img.height, y1)):
        t = (y - y0) / h
        for x in range(max(0, x0), min(img.width, x1)):
            img.putpixel((x, y), c_bot if t > bayer(x, y) else c_top)


def outline_alpha(img: Image.Image, col: tuple[int, int, int, int] = VOID) -> None:
    src = img.copy()
    w, h = img.size
    sp = src.load()
    dp = img.load()
    for y in range(h):
        for x in range(w):
            if sp[x, y][3] > 0:
                continue
            hit = False
            for dx, dy in ((-1, 0), (1, 0), (0, -1), (0, 1)):
                nx, ny = x + dx, y + dy
                if 0 <= nx < w and 0 <= ny < h and sp[nx, ny][3] > 0:
                    hit = True
                    break
            if hit:
                dp[x, y] = col


def save_scaled(img: Image.Image, rel_path: str, scale: int = 2) -> None:
    out_path = os.path.join(ROOT, rel_path)
    os.makedirs(os.path.dirname(out_path), exist_ok=True)
    out = img.resize((img.width * scale, img.height * scale), Image.Resampling.NEAREST)
    out.save(out_path)
    print(f"WROTE {rel_path} {out.size}")


def draw_pointy_arch(
    d: ImageDraw.ImageDraw,
    cx: int,
    y_bot: int,
    y_top: int,
    half_w: int,
    fill: tuple[int, int, int, int],
    outline: tuple[int, int, int, int] | None = None,
) -> None:
    mid_y = int(y_bot - (y_bot - y_top) * 0.56)
    pts = [
        (cx - half_w, y_bot),
        (cx - half_w, mid_y),
        (cx - int(half_w * 0.68), int(y_top + (mid_y - y_top) * 0.36)),
        (cx, y_top),
        (cx + int(half_w * 0.68), int(y_top + (mid_y - y_top) * 0.36)),
        (cx + half_w, mid_y),
        (cx + half_w, y_bot),
    ]
    d.polygon(pts, fill=fill, outline=outline)


def draw_avian_skull(img: Image.Image, d: ImageDraw.ImageDraw, cx: int, cy: int, scale: float = 1.0) -> None:
    # Cracked non-human shoebill-like skull totem: broad cranium + heavy downward beak
    r = max(3, int(round(6 * scale)))
    d.ellipse((cx - r, cy - r, cx + r, cy + r - 1), fill=BONE, outline=VOID)
    d.ellipse((cx - r + 1, cy - r + 1, cx + r - 2, cy + r - 3), fill=BONE)
    # Eye sockets
    d.rectangle((cx - r + 2, cy - 1, cx - 1, cy + 1), fill=VOID)
    d.rectangle((cx + 1, cy - 1, cx + r - 2, cy + 1), fill=VOID)
    # Heavy hooked clog beak descending downward
    bk_w = max(2, int(round(4 * scale)))
    bk_h = max(4, int(round(10 * scale)))
    d.polygon(
        [(cx - bk_w, cy + r - 2), (cx + bk_w, cy + r - 2), (cx + 1, cy + r + bk_h), (cx - 1, cy + r + bk_h)],
        fill=STEEL,
        outline=VOID,
    )
    d.line((cx, cy + r - 1, cx, cy + r + bk_h - 1), fill=ASH_DARK)
    # Crack detail
    px(img, cx - 1, cy - r + 2, OX_DARK)
    px(img, cx, cy - r + 3, OX_DARK)


def build_civic_fresco() -> None:
    # Target 512x384 -> grid 256x192 (eye aperture center at grid (128, 72) => img offset (0, -48))
    w, h = 256, 192
    img = new_grid(w, h)
    d = ImageDraw.Draw(img)

    # Outer broken stone triptych backing plate (faded oxblood/slate relief)
    slab = [(16, 178), (22, 40), (62, 16), (128, 6), (194, 16), (234, 40), (240, 178), (226, 186), (30, 186)]
    d.polygon(slab, fill=ASH_DARK, outline=VOID)
    fill_dither_rect(img, 24, 34, 232, 180, OX_DARK, ASH_DARK)

    # Vertical stone masonry joints & drainage rust streaks (clipped inside stone slab)
    for x in range(28, 228, 24):
        dist_cx = abs(x - 128)
        y_start = 10 + int((dist_cx / 112.0) ** 1.6 * 34)
        d.line((x, y_start, x, 182), fill=VOID)
    for y in range(42, 182, 20):
        for x in range(24, 232):
            if bayer(x, y) > 0.35:
                px(img, x, y, OX_DARK)

    # Pointed bone-rib reliquary alcoves (NO humanoid robes or faces)
    alcoves = [
        (60, 168, 52, 28, False),
        (128, 172, 20, 38, True),
        (196, 168, 52, 28, False),
    ]
    for cx, y_bot, y_top, hw, is_center in alcoves:
        draw_pointy_arch(d, cx, y_bot, y_top - 4, hw + 5, STEEL, VOID)
        draw_pointy_arch(d, cx, y_bot, y_top, hw, VOID)
        # Inner rib masonry bars
        for ry in range(y_top + 18, y_bot - 12, 16):
            span = int(hw * 0.78)
            d.line((cx - span, ry, cx + span, ry), fill=ASH_MID)
            d.line((cx - span, ry + 1, cx + span, ry + 1), fill=VOID)
        # Vertical rusted iron bars across alcove
        for bx in range(cx - hw + 8, cx + hw - 6, 9):
            d.line((bx, y_top + 22, bx, y_bot - 2), fill=ASH_DARK)
            if (bx + cx) % 3 == 0:
                d.line((bx, y_top + 26, bx, y_bot - 6), fill=OX_MID)
        # Hanging ribcage / curved bone arches inside alcove
        for k in range(3):
            ry = y_bot - 26 - k * 14
            rx = int(hw * (0.68 - k * 0.08))
            d.arc((cx - rx, ry - 8, cx + rx, ry + 12), 195, 345, fill=BONE if is_center else STEEL)
        # Vertical spine column & avian skull emblem
        d.rectangle((cx - 2, y_top + (62 if is_center else 36), cx + 2, y_bot - 6), fill=STEEL)
        if not is_center:
            draw_avian_skull(img, d, cx, y_top + 48, 1.1)
            # Weeping rust/oxblood stain dripping from eye sockets of carving
            d.line((cx - 3, y_top + 52, cx - 3, y_bot - 18), fill=OX_FLESH)
            d.line((cx + 3, y_top + 52, cx + 3, y_bot - 24), fill=OX_MID)
        else:
            # Central carved stone oculus ring centered at (128, 72) for WatchingEye socket (0, -48)
            d.ellipse((104, 48, 152, 96), fill=STEEL, outline=VOID)
            d.ellipse((109, 53, 147, 91), fill=OX_MID, outline=VOID)
            d.ellipse((114, 58, 142, 86), fill=VOID)
            # Radial chisel notches around oculus
            for ang_i in range(12):
                a = ang_i * math.tau / 12.0
                x1, y1 = int(128 + math.cos(a) * 19), int(72 + math.sin(a) * 19)
                x2, y2 = int(128 + math.cos(a) * 24), int(72 + math.sin(a) * 24)
                d.line((x1, y1, x2, y2), fill=BONE if ang_i % 3 == 0 else ASH_DARK)
            # Rusted drainage pipe & chitinous crown ribs beneath oculus
            d.rectangle((116, 102, 140, 168), fill=ASH_DARK, outline=VOID)
            d.line((122, 104, 122, 166), fill=SUMP_MID)
            d.line((133, 104, 133, 166), fill=OX_CLOT)
            draw_avian_skull(img, d, 128, 126, 1.35)
            d.line((122, 132, 122, 168), fill=OX_CLOT)
            d.line((134, 132, 134, 166), fill=OX_CLOT)

    # Riveted iron cross-beam & drainage pipes flanking the triptych
    d.rectangle((22, 166, 234, 180), fill=ASH_MID, outline=VOID)
    d.line((23, 167, 233, 167), fill=STEEL)
    for rx in range(28, 229, 14):
        px(img, rx, 171, BONE)
        px(img, rx, 175, VOID)
        if rx % 28 == 0:
            d.line((rx + 2, 176, rx + 2, 184), fill=OX_CLOT)

    # Top cornice drip erosion
    for x in range(24, 232, 7):
        drop_h = 4 + (x * 13) % 18
        if drop_h > 10:
            d.line((x, 28, x, 28 + drop_h), fill=SUMP_DARK if x % 2 == 0 else OX_DARK)

    # Darken outer borders with Bayer alpha erosion so it sits seamlessly in walls
    for y in range(h):
        for x in range(w):
            if img.getpixel((x, y))[3] == 0:
                continue
            edge_d = min(x - 14, w - 14 - x, y - 4, h - 4 - y)
            if edge_d < 8 and bayer(x, y) > (edge_d / 8.0):
                px(img, x, y, VOID if edge_d >= 3 else TRANSPARENT)

    save_scaled(img, "assets/art/ch01/murals/civic_fresco_weeping.png", 2)


def draw_iron_frame(img: Image.Image, d: ImageDraw.ImageDraw, w: int, h: int) -> None:
    d.rectangle((4, 4, w - 5, h - 5), fill=VOID, outline=VOID)
    d.rectangle((7, 7, w - 8, h - 8), fill=ASH_MID, outline=VOID)
    d.rectangle((11, 11, w - 12, h - 12), fill=STEEL, outline=VOID)
    d.rectangle((15, 15, w - 16, h - 16), fill=ASH_DARK, outline=VOID)
    fill_dither_rect(img, 18, 18, w - 18, h - 18, OX_DARK, SUMP_DARK)
    # Corner rivets & rust spots
    for cx, cy in ((12, 12), (w - 13, 12), (12, h - 13), (w - 13, h - 13)):
        d.rectangle((cx - 2, cy - 2, cx + 2, cy + 2), fill=BRASS, outline=VOID)
        px(img, cx - 1, cy - 1, BONE)
    for x in range(28, w - 28, 22):
        px(img, x, 11, OX_FLESH)
        px(img, x, h - 12, SUMP_MID)


def build_lab_portrait_hollow() -> None:
    # Target 384x512 -> grid 192x256. Eye sockets (-14,-22) & (14,-22) from center => grid (89,117) & (103,117)
    w, h = 192, 256
    img = new_grid(w, h)
    d = ImageDraw.Draw(img)
    draw_iron_frame(img, d, w, h)

    # Pinned specimen parchment grid inside frame
    fill_dither_rect(img, 24, 24, w - 24, h - 24, ASH_DARK, OX_DARK)
    for gx in range(32, w - 24, 16):
        d.line((gx, 26, gx, h - 26), fill=SUMP_DARK)
    for gy in range(32, h - 24, 16):
        d.line((26, gy, w - 26, gy), fill=SUMP_DARK)

    # Non-human giant subterranean arachnid / chitin carapace pinned spread-eagle
    cx, cy = 96, 124
    # 8 segmented jointed legs splayed outward
    leg_angles = [
        (-1, -68, -28), (-1, -76, 4), (-1, -72, 38), (-1, -56, 74),
        (1, 68, -28), (1, 76, 4), (1, 72, 38), (1, 56, 74),
    ]
    for side, dx, dy in leg_angles:
        mx = cx + int(dx * 0.52)
        my = cy + int(dy * 0.35) - 18
        d.line((cx + side * 12, cy + 6, mx, my), fill=VOID, width=6)
        d.line((mx, my, cx + dx, cy + dy + 22), fill=VOID, width=5)
        d.line((cx + side * 12, cy + 6, mx, my), fill=ASH_MID, width=3)
        d.line((mx, my, cx + dx, cy + dy + 22), fill=STEEL, width=2)
        # Joint pin
        d.rectangle((mx - 2, my - 2, mx + 2, my + 2), fill=BONE, outline=VOID)
        # Surgical pinning needle through tip
        d.line((cx + dx - side * 6, cy + dy + 16, cx + dx + side * 6, cy + dy + 28), fill=ACCENT_RED)

    # Segmented abdomen plate below cephalothorax
    d.ellipse((cx - 26, cy + 28, cx + 26, cy + 94), fill=OX_MID, outline=VOID)
    for sy in range(cy + 40, cy + 88, 12):
        d.line((cx - 22, sy, cx + 22, sy), fill=VOID)
        d.line((cx - 20, sy + 2, cx + 20, sy + 2), fill=OX_FLESH)
    d.ellipse((cx - 10, cy + 44, cx + 10, cy + 72), fill=SUMP_DARK, outline=VOID)

    # Heavy hexagonal chitinous head-shield with mandibles
    shield = [(cx - 26, cy + 12), (cx - 22, cy - 26), (cx, cy - 38), (cx + 22, cy - 26), (cx + 26, cy + 12), (cx + 14, cy + 32), (cx - 14, cy + 32)]
    d.polygon(shield, fill=ASH_MID, outline=VOID)
    d.polygon([(cx - 18, cy + 6), (cx - 15, cy - 22), (cx, cy - 30), (cx + 15, cy - 22), (cx + 18, cy + 6)], fill=STEEL, outline=VOID)
    # Jagged mandibles
    d.polygon([(cx - 16, cy + 26), (cx - 8, cy + 44), (cx - 4, cy + 26)], fill=BONE, outline=VOID)
    d.polygon([(cx + 16, cy + 26), (cx + 8, cy + 44), (cx + 4, cy + 26)], fill=BONE, outline=VOID)

    # Twin WatchingEye socket wells aligned to (-14, -22) & (14, -22) => grid (89, 117) & (103, 117)
    for ex, ey in ((89, 117), (103, 117)):
        d.ellipse((ex - 6, ey - 6, ex + 6, ey + 6), fill=OX_DARK, outline=VOID)
        d.ellipse((ex - 4, ey - 4, ex + 4, ey + 4), fill=VOID)

    # Specimen label strip at bottom
    d.rectangle((40, h - 42, w - 40, h - 26), fill=BRASS, outline=VOID)
    d.rectangle((43, h - 39, w - 43, h - 29), fill=ASH_DARK)
    for tx in range(48, w - 48, 6):
        d.rectangle((tx, h - 36, tx + 3, h - 32), fill=BONE)

    save_scaled(img, "assets/art/ch01/murals/lab_portrait_hollow.png", 2)


def build_lab_dissection_plate() -> None:
    # Target 384x512 -> grid 192x256 (splayed non-human avian/beetle rib-carapace specimen)
    w, h = 192, 256
    img = new_grid(w, h)
    d = ImageDraw.Draw(img)
    draw_iron_frame(img, d, w, h)

    # Aged clinical plate grid
    fill_dither_rect(img, 24, 24, w - 24, h - 24, SUMP_DARK, ASH_DARK)
    for gx in range(30, w - 24, 12):
        d.line((gx, 24, gx, h - 24), fill=SUMP_MID if gx % 24 == 0 else ASH_DARK)
    for gy in range(30, h - 24, 12):
        d.line((24, gy, w - 24, gy), fill=SUMP_MID if gy % 24 == 0 else ASH_DARK)

    cx, cy = 96, 124
    # Opened chitin wing-cases (elytra) pinned wide left & right
    d.polygon([(cx - 10, cy - 52), (cx - 66, cy - 26), (cx - 58, cy + 56), (cx - 14, cy + 70)], fill=OX_MID, outline=VOID)
    d.polygon([(cx + 10, cy - 52), (cx + 66, cy - 26), (cx + 58, cy + 56), (cx + 14, cy + 70)], fill=OX_MID, outline=VOID)
    # Inner splayed bone-ribs
    for i in range(6):
        ry = cy - 42 + i * 18
        span = 26 + int(math.sin(i * 0.6) * 20)
        d.line((cx - 4, ry, cx - span, ry - 4), fill=VOID, width=6)
        d.line((cx - 4, ry, cx - span, ry - 4), fill=BONE, width=3)
        d.line((cx + 4, ry, cx + span, ry - 4), fill=VOID, width=6)
        d.line((cx + 4, ry, cx + span, ry - 4), fill=BONE, width=3)
        # Retractor hook pins
        if i % 2 == 0:
            d.line((cx - span, ry - 4, cx - span - 14, ry - 10), fill=STEEL)
            d.line((cx + span, ry - 4, cx + span + 14, ry - 10), fill=STEEL)
            px(img, cx - span - 14, ry - 10, ACCENT_RED)
            px(img, cx + span + 14, ry - 10, ACCENT_RED)

    # Central dark arterial cavity with spore filaments
    d.ellipse((cx - 22, cy - 48, cx + 22, cy + 62), fill=OX_DARK, outline=VOID)
    d.line((cx, cy - 66, cx, cy + 76), fill=OX_CLOT, width=3)
    for k in range(5):
        sy = cy - 32 + k * 18
        d.line((cx, sy, cx - 14 + (k % 2) * 4, sy + 10), fill=SUMP_RIM, width=2)
        d.line((cx, sy, cx + 14 - (k % 2) * 4, sy + 10), fill=OX_CLOT, width=2)
        px(img, cx - 12 + (k % 2) * 4, sy + 10, SUMP_RIM)
        px(img, cx + 12 - (k % 2) * 4, sy + 10, ACCENT_RED)

    # Beaked avian sternum apex at top (clearly non-human)
    d.polygon([(cx - 12, cy - 62), (cx, cy - 92), (cx + 12, cy - 62), (cx + 6, cy - 48), (cx - 6, cy - 48)], fill=BONE, outline=VOID)
    d.line((cx, cy - 90, cx, cy - 52), fill=VOID)

    # Lower brass placard ticks
    d.rectangle((38, h - 42, w - 38, h - 26), fill=ASH_MID, outline=VOID)
    for tx in range(44, w - 44, 7):
        d.rectangle((tx, h - 37, tx + 3, h - 31), fill=OX_FLESH if tx % 14 == 0 else BONE)

    save_scaled(img, "assets/art/ch01/murals/lab_dissection_plate.png", 2)


def build_lab_specimen_portrait() -> None:
    # Target 384x512 -> grid 192x256. Eye sockets (-13,-24) & (13,-24) from center => grid (89.5,116) & (102.5,116)
    w, h = 192, 256
    img = new_grid(w, h)
    d = ImageDraw.Draw(img)
    draw_iron_frame(img, d, w, h)

    # Cloudy vitrine glass backdrop
    fill_dither_rect(img, 26, 26, w - 26, h - 26, SUMP_DARK, OX_DARK)
    # Suspended calcified cocoon & mandible husk
    cx, cy = 96, 128
    # Hanging surgical chains
    for lx in (74, 118):
        for ly in range(26, 84, 6):
            d.rectangle((lx - 1, ly, lx + 1, ly + 3), fill=STEEL, outline=VOID)

    # Outer ribbed cocoon shell
    cocoon = [
        (cx - 28, cy - 30), (cx - 18, cy - 66), (cx + 18, cy - 66), (cx + 28, cy - 30),
        (cx + 34, cy + 28), (cx + 20, cy + 72), (cx, cy + 86), (cx - 20, cy + 72), (cx - 34, cy + 28),
    ]
    d.polygon(cocoon, fill=ASH_MID, outline=VOID)
    fill_dither_rect(img, cx - 22, cy - 52, cx + 22, cy + 68, OX_MID, ASH_DARK)
    # Horizontal segmented carapace bands
    for sy in range(cy - 44, cy + 68, 14):
        d.line((cx - 26, sy, cx + 26, sy), fill=VOID, width=2)
        d.line((cx - 24, sy + 2, cx + 24, sy + 2), fill=STEEL)
    # Protruding barbed side-mandibles / chitin spurs
    for side in (-1, 1):
        for sy in (cy - 18, cy + 12, cy + 40):
            d.polygon(
                [(cx + side * 26, sy - 4), (cx + side * 48, sy - 14), (cx + side * 34, sy + 8)],
                fill=BONE,
                outline=VOID,
            )

    # Twin WatchingEye socket apertures at grid (90, 116) and (102, 116)
    for ex, ey in ((90, 116), (102, 116)):
        d.ellipse((ex - 5, ey - 5, ex + 5, ey + 5), fill=OX_DARK, outline=VOID)
        d.ellipse((ex - 3, ey - 3, ex + 3, ey + 3), fill=VOID)

    # Subtle vertical glass highlight streaks
    for sx in (36, 42):
        for sy in range(38, h - 42):
            if bayer(sx, sy) > 0.55:
                px(img, sx, sy, SUMP_RIM)

    # Cracked lower vent drain
    d.rectangle((42, h - 38, w - 42, h - 24), fill=OX_DARK, outline=VOID)
    for bx in range(48, w - 46, 8):
        d.line((bx, h - 36, bx, h - 26), fill=STEEL)

    save_scaled(img, "assets/art/ch01/murals/lab_specimen_portrait.png", 2)


def build_slumped_predecessor() -> None:
    # Target 180x160 -> grid 90x80 (empty collapsed tattered cloak + cracked lantern, NO body/head)
    w, h = 90, 80
    img = new_grid(w, h)
    d = ImageDraw.Draw(img)

    # Empty rumpled cloak draped over floor rubble (zero head/skull/face)
    cloak = [(14, 72), (22, 54), (34, 42), (48, 44), (58, 56), (68, 72), (56, 75), (30, 74)]
    d.polygon(cloak, fill=ASH_DARK, outline=VOID)
    d.polygon([(22, 70), (30, 50), (42, 46), (52, 58), (60, 71)], fill=OX_DARK)
    # Frayed cloth folds
    d.line((32, 48, 26, 70), fill=ASH_MID)
    d.line((40, 46, 39, 72), fill=STEEL)
    d.line((47, 48, 52, 71), fill=ASH_MID)
    # Fallen empty iron hat / broad rim lying flat beside cloak
    d.polygon([(14, 62), (26, 56), (40, 58), (38, 63), (12, 66)], fill=ASH_MID, outline=VOID)
    d.line((15, 62, 37, 59), fill=STEEL)
    # Dropped staff resting across stones
    d.line((8, 74, 78, 52), fill=VOID, width=4)
    d.line((8, 74, 78, 52), fill=BRASS, width=2)
    # Cracked dead lantern hanging off staff tip
    d.line((74, 54, 74, 61), fill=STEEL)
    d.rectangle((69, 61, 79, 73), fill=ASH_MID, outline=VOID)
    d.rectangle((71, 63, 77, 71), fill=SUMP_DARK)
    d.rectangle((73, 66, 75, 69), fill=BRASS)
    px(img, 74, 67, BONE)
    # Ground ash flecks
    for sx, sy in ((18, 76), (34, 76), (49, 76), (63, 76), (72, 75)):
        px(img, sx, sy, STEEL)
        px(img, sx + 1, sy, VOID)

    outline_alpha(img, VOID)
    save_scaled(img, "assets/art/ch01/murals/slumped_predecessor.png", 2)


def build_ink_cap_boil() -> None:
    # Target 576x256 -> 3 hframes of 192x256 (grid 96x128 each)
    fw, fh = 96, 128
    sheet = new_grid(fw * 3, fh)
    for f in range(3):
        img = new_grid(fw, fh)
        d = ImageDraw.Draw(img)
        sway = (-1, 0, 1)[f]
        # Stalk anchored at bottom y=124
        stalk = [(43, 124), (45 + sway, 80), (46 + sway, 52), (51 + sway, 52), (52 + sway, 80), (54, 124)]
        d.polygon(stalk, fill=ASH_DARK, outline=VOID)
        d.line((46 + sway, 56, 46, 120), fill=STEEL)
        # Muted sump-moss gill underside (NO neon green!)
        gills = [(24 + sway, 58), (38 + sway, 46), (58 + sway, 46), (72 + sway, 58), (58 + sway, 64), (48 + sway, 58), (38 + sway, 64)]
        d.polygon(gills, fill=SUMP_MID, outline=VOID)
        for gx in range(28, 70, 5):
            d.line((gx + sway, 50, gx + sway, 60), fill=SUMP_RIM if gx % 10 == 0 else SUMP_DARK)
        # Heavy ragged bell cap
        cap = [
            (20 + sway, 62), (24 + sway, 32), (38 + sway, 16), (48 + sway, 12),
            (58 + sway, 16), (72 + sway, 32), (76 + sway, 62), (68 + sway, 54),
            (61 + sway, 66), (53 + sway, 53), (47 + sway, 65), (39 + sway, 54),
            (31 + sway, 66), (26 + sway, 55),
        ]
        d.polygon(cap, fill=ASH_DARK, outline=VOID)
        # Dithered rim highlight & weeping ink speckles
        for y in range(14, 58):
            for x in range(22, 74):
                if img.getpixel((x, y)) == ASH_DARK:
                    if y < 30 and bayer(x, y) > 0.45:
                        px(img, x, y, ASH_MID)
                    elif y < 22 and bayer(x, y) > 0.72:
                        px(img, x, y, STEEL)
        # Falling ink drops stepped across 3 frames
        for dx, base_y in ((31, 68), (61, 70), (47, 67)):
            dy = base_y + ((f * 14 + dx) % 34)
            d.rectangle((dx + sway - 1, dy, dx + sway, dy + 4), fill=VOID)
            px(img, dx + sway - 1, dy + 1, SUMP_RIM)
        outline_alpha(img, VOID)
        sheet.paste(img, (f * fw, 0))
    save_scaled(sheet, "assets/art/ch01/flora/ink_cap_boil.png", 2)


def build_spine_fern_boil() -> None:
    # Target 576x224 -> 3 hframes of 192x224 (grid 96x112 each)
    fw, fh = 96, 112
    sheet = new_grid(fw * 3, fh)
    for f in range(3):
        img = new_grid(fw, fh)
        d = ImageDraw.Draw(img)
        sway = (-2, 0, 2)[f]
        for fi, (spread, height, col) in enumerate(((-22, 86, ASH_DARK), (0, 98, ASH_MID), (22, 82, ASH_DARK))):
            pts = [(46, 110)]
            for s in range(1, 7):
                t = s / 6.0
                cx = 48 + int((spread + sway * 0.8) * t * t)
                cy = 108 - int(height * t)
                tw = int((1.0 - t * 0.5) * 10)
                pts.append((cx - tw, cy + 4))
                pts.append((cx - 2, cy - 2))
            pts.append((48 + spread + sway, 108 - height - 5))
            for s in range(6, 0, -1):
                t = s / 6.0
                cx = 48 + int((spread + sway * 0.8) * t * t)
                cy = 108 - int(height * t)
                tw = int((1.0 - t * 0.5) * 10)
                pts.append((cx + 2, cy - 2))
                pts.append((cx + tw, cy + 4))
            pts.append((50, 110))
            d.polygon(pts, fill=col, outline=VOID)
            # Central ossified rib spine
            d.line((48, 108, 48 + spread + sway, 108 - height), fill=STEEL if fi == 1 else ASH_MID)
        # Muted sump spore nodules at root base
        for bx, by in ((42, 103), (48, 99), (54, 104)):
            d.rectangle((bx - 2, by - 2, bx + 2, by + 2), fill=SUMP_MID, outline=VOID)
            px(img, bx - 1, by - 1, SUMP_RIM)
        outline_alpha(img, VOID)
        sheet.paste(img, (f * fw, 0))
    save_scaled(sheet, "assets/art/ch01/flora/spine_fern_boil.png", 2)


def build_molar_pitcher_boil() -> None:
    # Target 576x224 -> 3 hframes of 192x224 (grid 96x112 each)
    fw, fh = 96, 112
    sheet = new_grid(fw * 3, fh)
    for f in range(3):
        img = new_grid(fw, fh)
        d = ImageDraw.Draw(img)
        lid_dy = (-2, 0, 1)[f]
        # Bulbous pitcher body
        body = [(38, 108), (26, 70), (24, 34), (30, 26), (66, 26), (72, 34), (70, 70), (58, 108)]
        d.polygon(body, fill=ASH_DARK, outline=VOID)
        fill_dither_rect(img, 30, 38, 66, 100, OX_MID, ASH_DARK)
        # Dark oxblood inner maw & bile pool
        d.polygon([(31, 28), (65, 28), (60, 48), (48, 54), (36, 48)], fill=OX_CLOT, outline=VOID)
        d.ellipse((38, 40, 58, 48), fill=SUMP_DARK, outline=VOID)
        d.line((41 + f, 44, 54 - f, 44), fill=SUMP_RIM)
        # Jagged bone molar teeth
        for tx in range(32, 66, 7):
            th = 6 if (tx + f) % 2 == 0 else 8
            d.polygon([(tx - 2, 30), (tx, 30 - th), (tx + 2, 30)], fill=BONE, outline=VOID)
        # Curved overhanging cap lid
        d.polygon([(26, 22 + lid_dy), (38, 10 + lid_dy), (58, 10 + lid_dy), (70, 22 + lid_dy), (60, 19 + lid_dy), (36, 19 + lid_dy)], fill=ASH_MID, outline=VOID)
        outline_alpha(img, VOID)
        sheet.paste(img, (f * fw, 0))
    save_scaled(sheet, "assets/art/ch01/flora/molar_pitcher_boil.png", 2)


def build_spore_bladder_boil() -> None:
    # Target 576x192 -> 3 hframes of 192x192 (grid 96x96 each)
    fw, fh = 96, 96
    sheet = new_grid(fw * 3, fh)
    for f in range(3):
        img = new_grid(fw, fh)
        d = ImageDraw.Draw(img)
        puff = (0, 2, 1)[f]
        # Root claws anchoring bladder to floor y=92
        d.polygon([(18, 92), (34, 72), (62, 72), (78, 92), (62, 86), (34, 86)], fill=ASH_DARK, outline=VOID)
        # Veined pulsing pustule sac
        d.ellipse((24 - puff, 18 - puff, 72 + puff, 84), fill=ASH_DARK, outline=VOID)
        d.ellipse((28 - puff, 22 - puff, 68 + puff, 80), fill=OX_MID)
        # Dither core bruise
        for y in range(28, 72):
            for x in range(32, 64):
                dist = math.hypot(x - 48, y - 48)
                if dist < 16 + puff and bayer(x, y) > dist / 20.0:
                    px(img, x, y, OX_CLOT)
        # Dark veins branching from pores
        for px0, py0, vx, vy in ((42, 42, 30, 30), (54, 40, 68, 32), (48, 56, 36, 72), (50, 56, 62, 70)):
            d.line((px0, py0, vx, vy), fill=OX_DARK)
            d.ellipse((px0 - 3, py0 - 3, px0 + 3, py0 + 3), fill=SUMP_MID, outline=VOID)
            px(img, px0 - 1, py0 - 1, SUMP_RIM)
        outline_alpha(img, VOID)
        sheet.paste(img, (f * fw, 0))
    save_scaled(sheet, "assets/art/ch01/flora/spore_bladder_boil.png", 2)


def build_specimen_jar_boil() -> None:
    # Target 384x192 -> 3 hframes of 128x192 (grid 64x96 each)
    fw, fh = 64, 96
    sheet = new_grid(fw * 3, fh)
    for f in range(3):
        img = new_grid(fw, fh)
        d = ImageDraw.Draw(img)
        bob = (-1, 0, 1)[f]
        # Steel riveted cap & base
        d.rectangle((10, 6, 54, 17), fill=ASH_MID, outline=VOID)
        d.line((12, 8, 52, 8), fill=STEEL)
        d.rectangle((8, 80, 56, 92), fill=ASH_MID, outline=VOID)
        d.line((10, 82, 54, 82), fill=STEEL)
        # Glass cylinder filled with murky sump brine
        d.rectangle((12, 17, 52, 80), fill=SUMP_DARK, outline=VOID)
        fill_dither_rect(img, 14, 19, 50, 78, SUMP_MID, SUMP_DARK)
        # Suspended non-human chitinous larva / carapace husk
        d.line((32, 18, 32, 32 + bob), fill=OX_CLOT)
        larva = [(24, 38 + bob), (30, 29 + bob), (38, 33 + bob), (41, 48 + bob), (36, 65 + bob), (27, 67 + bob), (22, 52 + bob)]
        d.polygon(larva, fill=OX_DARK, outline=VOID)
        for sy in range(38, 64, 7):
            d.line((25, sy + bob, 38, sy + bob), fill=OX_FLESH)
        px(img, 30, 36 + bob, BONE)
        # Rising brine bubbles (3 frames)
        for bx, by in ((21, 70 - f * 14), (42, 62 - f * 12), (25, 42 - f * 8)):
            d.rectangle((bx, by, bx + 2, by + 2), outline=SUMP_RIM)
        # Glass reflection strip & crack
        d.line((16, 22, 16, 74), fill=BONE)
        d.line((44, 24, 41, 34), fill=STEEL)
        d.line((41, 34, 45, 42), fill=STEEL)
        outline_alpha(img, VOID)
        sheet.paste(img, (f * fw, 0))
    save_scaled(sheet, "assets/art/ch01/lab/specimen_jar_boil.png", 2)


def build_surgical_hooks_boil() -> None:
    # Target 480x256 -> 3 hframes of 160x256 (grid 80x128 each)
    fw, fh = 80, 128
    sheet = new_grid(fw * 3, fh)
    for f in range(3):
        img = new_grid(fw, fh)
        d = ImageDraw.Draw(img)
        sw = (-2, 0, 2)[f]
        # Bolted ceiling iron rail
        d.rectangle((4, 4, 76, 15), fill=ASH_MID, outline=VOID)
        d.line((6, 6, 74, 6), fill=STEEL)
        for rx in (12, 30, 48, 66):
            d.rectangle((rx - 1, 8, rx + 1, 11), fill=BRASS)
        # Two rusted swaying chains ending in curved meat-hooks
        for bx, ch_len, hk_dir in ((26, 64, 1), (54, 82, -1)):
            for step in range(0, ch_len, 7):
                t = step / max(1, ch_len)
                cx = bx + int(sw * t)
                cy = 16 + step
                if (step // 7) % 2 == 0:
                    d.rectangle((cx - 2, cy, cx + 2, cy + 6), outline=STEEL)
                else:
                    d.line((cx, cy, cx, cy + 6), fill=ASH_MID, width=2)
            hx = bx + sw
            hy = 16 + ch_len
            # Curved steel hook with dried oxblood tip
            hook_pts = [
                (hx, hy),
                (hx, hy + 14),
                (hx + hk_dir * 6, hy + 20),
                (hx + hk_dir * 12, hy + 14),
                (hx + hk_dir * 11, hy + 6),
            ]
            d.line(hook_pts, fill=VOID, width=4)
            d.line(hook_pts, fill=STEEL, width=2)
            d.line(hook_pts[-2:], fill=OX_CLOT, width=2)
            px(img, hx + hk_dir * 11, hy + 6, ACCENT_RED)
        # Outer thin restraint cables flanking chains
        for ox in (12, 68):
            d.line((ox, 15, ox + sw // 2, 72), fill=ASH_DARK, width=2)
            d.line((ox + sw // 2, 72, ox + sw, 98), fill=OX_DARK, width=2)
        outline_alpha(img, VOID)
        sheet.paste(img, (f * fw, 0))
    save_scaled(sheet, "assets/art/ch01/lab/surgical_hooks_boil.png", 2)


def main() -> None:
    build_civic_fresco()
    build_lab_portrait_hollow()
    build_lab_dissection_plate()
    build_lab_specimen_portrait()
    build_slumped_predecessor()
    build_ink_cap_boil()
    build_spine_fern_boil()
    build_molar_pitcher_boil()
    build_spore_bladder_boil()
    build_specimen_jar_boil()
    build_surgical_hooks_boil()


if __name__ == "__main__":
    main()
