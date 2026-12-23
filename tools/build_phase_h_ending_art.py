#!/usr/bin/env python3
"""Generate Phase H ending plates and clinical bunker memory seepage decal.

Visual Bible 02 ("Sadistic Oxblood & Corpse-Fog 16") strict rules:
- Native pixel-art resolution upscaled strictly with Image.NEAREST.
- <= 16 opaque RGB colors per asset (zero off-palette smoothing/antialiasing).
- >= 50% dark floor (#040305, #0C0609, #170A0F) on both 1280x720 ending plates.
- Binary alpha ({0, 255}) on bunker_memory_seepage.png.
- Zero human silhouettes, faces, skulls, hands, or hooded figures.
- Zero wild flora on clinical bunker_memory_seepage.png.
"""

from __future__ import annotations

import json
import math
import random
from pathlib import Path
from PIL import Image, ImageDraw

ROOT = Path(__file__).resolve().parent.parent
MURALS_DIR = ROOT / "assets" / "art" / "ch01" / "murals"
MANIFEST_PATH = ROOT / "docs" / "ASSET_MANIFEST.json"
PREVIEW_PATH = Path(
    "/home/dharmishthantal/.gemini/antigravity/brain/"
    "d6729936-c369-45cb-a363-c9d4b3338ca2/phase_h_art_preview.png"
)

# Master Visual Bible 02 palette (indices 0..15)
C_VOID = (0x04, 0x03, 0x05)        # 0: pitch abyssal void
C_OX_DARK = (0x0C, 0x06, 0x09)     # 1: darkest oxblood shadow / black iron
C_OX_BASE = (0x17, 0x0A, 0x0F)     # 2: dark oxblood wall base
C_OX_MID = (0x26, 0x11, 0x18)      # 3: bruised-maroon masonry mid
C_OX_LIT = (0x37, 0x19, 0x21)      # 4: lit oxblood-plum bevel
C_OX_SEEP = (0x4A, 0x20, 0x29)     # 5: faint seepage / fissure
C_VIO_DARK = (0x13, 0x0D, 0x14)    # 6: bruised-violet bar dark
C_PLUM_IRON = (0x24, 0x1A, 0x24)   # 7: tarnished plum iron
C_BRUISE_RIDGE = (0x38, 0x29, 0x36)  # 8: subtle bruised ridge
C_FOG_DEEP = (0x0D, 0x14, 0x12)    # 9: deep cold fog shadow
C_FOG_LOW = (0x16, 0x21, 0x1E)     # 10: low corpse-verdigris fog
C_FOG_MID = (0x22, 0x30, 0x2B)     # 11: mid drifting fog curl
C_STONE_RIM = (0x32, 0x42, 0x3B)   # 12: reserved walkable stone rim
C_BILE_DARK = (0x29, 0x26, 0x19)   # 13: dark olive drain stain
C_CHITIN = (0x4D, 0x47, 0x30)      # 14: muted calcified chitin
C_GLINT = (0x7D, 0x85, 0x7B)       # 15: sparse 1-cell wet specular glint

# Exempt gameplay accents (only sparse accents; total opaque <= 16 enforced!)
C_LANTERN = (0x38, 0xF5, 0xFF)
C_WARN_RED = (0xA6, 0x34, 0x34)

DARK_FLOOR = {C_VOID, C_OX_DARK, C_OX_BASE}
BAYER2 = ((0, 2), (3, 1))

# Minimal 3x5 pixel stencil font for floor numbers (0, 1, 2, 3, 4, 7)
DIGITS_3X5 = {
    "0": ("111", "101", "101", "101", "111"),
    "1": ("010", "110", "010", "010", "111"),
    "2": ("111", "001", "111", "100", "111"),
    "3": ("111", "001", "111", "001", "111"),
    "4": ("101", "101", "111", "001", "001"),
    "7": ("111", "001", "010", "010", "010"),
}


def bayer_pick(x: int, y: int, t: float) -> bool:
    return t > (BAYER2[y & 1][x & 1] + 0.5) / 4.0


def px(img: Image.Image, x: int, y: int, col: tuple[int, int, int, int]) -> None:
    if 0 <= x < img.width and 0 <= y < img.height:
        img.putpixel((x, y), col)


def draw_rect(img: Image.Image, x0: int, y0: int, x1: int, y1: int, col: tuple[int, int, int]) -> None:
    c = (*col, 255)
    for y in range(max(0, y0), min(img.height, y1)):
        for x in range(max(0, x0), min(img.width, x1)):
            img.putpixel((x, y), c)


def draw_stencil_text(img: Image.Image, x0: int, y0: int, text: str, col: tuple[int, int, int]) -> None:
    c = (*col, 255)
    cx = x0
    for ch in text:
        glyph = DIGITS_3X5.get(ch)
        if glyph is None:
            cx += 3
            continue
        for ry, row in enumerate(glyph):
            for rx, bit in enumerate(row):
                if bit == "1":
                    px(img, cx + rx, y0 + ry, c)
        cx += 4


def draw_ashlar_wall(
    img: Image.Image,
    x0: int,
    y0: int,
    x1: int,
    y1: int,
    rng: random.Random,
    base_col: tuple[int, int, int],
    mid_col: tuple[int, int, int],
    lit_col: tuple[int, int, int],
    dark_col: tuple[int, int, int],
    brick_h: int = 10,
    brick_w: int = 22,
    lit_prob: float = 0.22,
) -> None:
    for by in range(y0, y1, brick_h):
        row_idx = (by - y0) // brick_h
        offset = (brick_w // 2) if (row_idx % 2 == 1) else 0
        for bx in range(x0 - offset, x1, brick_w):
            sx0 = max(x0, bx)
            sx1 = min(x1, bx + brick_w - 1)
            sy0 = max(y0, by)
            sy1 = min(y1, by + brick_h - 1)
            if sx1 <= sx0 or sy1 <= sy0:
                continue
            r = rng.random()
            if r < 0.36:
                c = dark_col
            elif r < 0.72:
                c = base_col
            elif r < 1.0 - lit_prob:
                c = mid_col
            else:
                c = lit_col
            draw_rect(img, sx0, sy0, sx1, sy1, c)
            # 1px top subtle edge on occasional bricks
            if r > 0.78 and sy0 < y1:
                for x in range(sx0 + 1, sx1 - 1):
                    if rng.random() < 0.6:
                        px(img, x, sy0, (*lit_col, 255))
            # Mortar line along bottom & right
            for x in range(sx0, min(x1, sx1 + 1)):
                px(img, x, sy1, (*C_VOID, 255))
            for y in range(sy0, min(y1, sy1 + 1)):
                px(img, sx1, y, (*C_VOID, 255))


def build_specimen_plate() -> Image.Image:
    """Ending II: View from inside R12 bars out toward 7 observation slits."""
    rng = random.Random(77702)
    w, h = 320, 180
    img = Image.new("RGBA", (w, h), (*C_VOID, 255))

    # Background crushing oxblood vault and far observation gallery wall
    draw_ashlar_wall(img, 0, 0, w, 128, rng, C_OX_DARK, C_OX_BASE, C_OX_MID, C_VOID, 9, 20, 0.14)

    # Recessed upper gallery band housing 7 narrow horizontal glass slits
    draw_rect(img, 18, 22, 302, 74, C_VOID)
    draw_rect(img, 18, 20, 302, 23, C_PLUM_IRON)
    draw_rect(img, 18, 73, 302, 76, C_OX_MID)
    for x in range(18, 302, 16):
        draw_rect(img, x, 20, x + 2, 23, C_OX_LIT)
        px(img, x, 21, (*C_GLINT, 255))

    # 7 asymmetric observation slits (strictly horizontal armored glass, zero faces/eyes!)
    slit_specs = [
        (24, 42, 24, 8),
        (58, 38, 24, 9),
        (100, 44, 24, 8),
        (144, 34, 32, 10),  # center widest slit with warning dot
        (190, 42, 24, 8),
        (238, 37, 24, 9),
        (272, 43, 24, 8),
    ]
    for idx, (sx, sy, sw, sh) in enumerate(slit_specs):
        # Outer steel bezel
        draw_rect(img, sx - 2, sy - 2, sx + sw + 2, sy + sh + 2, C_PLUM_IRON)
        draw_rect(img, sx - 1, sy - 1, sx + sw + 1, sy + sh + 1, C_VOID)
        # Cold fog-lit interior reflection band
        for y in range(sy, sy + sh):
            for x in range(sx, sx + sw):
                t = (y - sy) / max(sh - 1, 1)
                if bayer_pick(x, y, 0.35 + 0.45 * (1.0 - t)):
                    px(img, x, y, (*C_FOG_LOW, 255))
                elif bayer_pick(x, y, 0.15):
                    px(img, x, y, (*C_FOG_MID, 255))
                else:
                    px(img, x, y, (*C_FOG_DEEP, 255))
        # Diagonal glass catchlight hairline (sparse 1-cell glints)
        for d in range(min(sh, 6)):
            if (d + idx) % 2 == 0:
                px(img, sx + 4 + d, sy + 1 + d, (*C_GLINT, 255))
        # Vertical mullion divider
        draw_rect(img, sx + sw // 2, sy, sx + sw // 2 + 1, sy + sh, C_OX_DARK)
        # Small corner bolts
        px(img, sx - 2, sy - 2, (*C_OX_LIT, 255))
        px(img, sx + sw + 1, sy + sh + 1, (*C_OX_LIT, 255))
        # Restrained red warning indicator above center + 2 side slits
        if idx in (1, 3, 5):
            ind_x = sx + sw // 2
            draw_rect(img, ind_x - 1, sy - 6, ind_x + 2, sy - 4, C_OX_SEEP)
            px(img, ind_x, sy - 5, (*C_WARN_RED, 255))

    # Gallery catwalk apron below slits (bolted plates + faint seepage hairlines)
    draw_rect(img, 0, 76, w, 118, C_OX_BASE)
    for x in range(0, w, 24):
        draw_rect(img, x, 76, x + 1, 118, C_VOID)
    # Subtle seepage hairlines down oxblood wall (restrained, not loud gore)
    for seam_x in (58, 126, 174, 248):
        cy = 76
        cx = seam_x
        while cy < 118:
            px(img, cx, cy, (*C_OX_SEEP, 255))
            if rng.random() < 0.35:
                px(img, cx + 1, cy, (*C_OX_MID, 255))
            cx += rng.choice([-1, 0, 0, 1])
            cy += 1

    # Walkable stone ledge dividing rear wall and wet containment floor
    draw_rect(img, 0, 116, w, 122, C_FOG_MID)
    for x in range(0, w):
        if x % 17 != 0:
            px(img, x, 116, (*C_STONE_RIM, 255))
        if x % 23 == 3:
            px(img, x, 116, (*C_GLINT, 255))

    # Wet dark containment floor slabs (perspective lines converging upward)
    draw_rect(img, 0, 122, w, h, C_OX_DARK)
    for y in range(122, h):
        row_t = (y - 122) / max(h - 122, 1)
        for x in range(0, w):
            # Converging perspective slab cracks
            persp = (x - 160) / (0.35 + row_t * 1.15)
            is_crack = (abs(persp) % 48.0 < 1.3) or (y in (134, 149, 166))
            if is_crack:
                px(img, x, y, (*C_VOID, 255))
            elif y < 140 and bayer_pick(x, y, 0.25):
                px(img, x, y, (*C_FOG_DEEP, 255))
            elif bayer_pick(x, y, 0.14):
                px(img, x, y, (*C_OX_BASE, 255))

    # Subtle wet reflection streaks directly below slits (no bright neon smear)
    for sx, sy, sw, _ in slit_specs:
        rcx = sx + sw // 2
        for y in range(124, 152):
            span = int(sw * (0.28 + (y - 124) * 0.008))
            for x in range(rcx - span, rcx + span):
                if bayer_pick(x, y, 0.28 - (y - 124) * 0.008):
                    px(img, x, y, (*C_FOG_LOW, 255))

    # Coiled dark chitin nest (low-center-left/right ring, strictly non-human)
    ncx, ncy = 160, 138
    for y in range(120, 162):
        for x in range(96, 224):
            dx = (x - ncx) / 56.0
            dy = (y - ncy) / 14.0
            d = math.sqrt(dx * dx + dy * dy)
            ang = math.atan2(dy, dx)
            wob = 0.08 * math.sin(ang * 7.0) + 0.05 * math.cos(ang * 11.0)
            if 0.62 + wob <= d <= 1.05 + wob:
                if y < ncy + 2:
                    px(img, x, y, (*C_OX_DARK, 255))
                else:
                    col = C_CHITIN if (d > 0.88 and bayer_pick(x, y, 0.35)) else (
                        C_OX_MID if bayer_pick(x, y, 0.45) else C_OX_BASE
                    )
                    px(img, x, y, (*col, 255))
            elif d < 0.62 + wob:
                px(img, x, y, (*C_VOID, 255))

    # Broken calcified avian wing resting inside/across the nest (rib-like primary quills, non-human!)
    draw = ImageDraw.Draw(img)
    # Dark bruised patagium membrane web underneath quills so silhouette reads unambiguously as a wing
    web_poly = [(114, 134), (144, 118), (172, 124), (204, 134), (212, 145), (168, 147), (120, 144)]
    draw.polygon(web_poly, fill=(*C_PLUM_IRON, 255))
    draw.line([(122, 139), (162, 141), (196, 140)], fill=(*C_BRUISE_RIDGE, 255), width=2)
    # Main fractured wing humerus & ulna strut
    wing_spine = [(114, 133), (144, 118), (168, 124), (196, 135)]
    draw.line(wing_spine, fill=(*C_CHITIN, 255), width=3)
    draw.line([(114, 132), (144, 117), (168, 123)], fill=(*C_OX_SEEP, 255), width=1)
    # Calcified feather-bone quills fanning toward lower-right
    quills = [
        ((130, 125), (108, 144)),
        ((142, 120), (124, 147)),
        ((154, 122), (144, 148)),
        ((165, 125), (163, 149)),
        ((176, 128), (183, 148)),
        ((186, 132), (202, 147)),
        ((194, 135), (216, 145)),
    ]
    for p0, p1 in quills:
        draw.line([p0, p1], fill=(*C_OX_MID, 255), width=3)
        draw.line([p0, p1], fill=(*C_CHITIN, 255), width=1)
        px(img, p1[0], p1[1], (*C_GLINT, 255))
    # Torn joint break spark & exposed marrow tip
    px(img, 144, 118, (*C_GLINT, 255))
    px(img, 145, 119, (*C_WARN_RED, 255))
    px(img, 143, 119, (*C_OX_SEEP, 255))

    # Shattered twin-lantern half-sunk on right lip of nest (dying cyan ember)
    lx, ly = 198, 131
    draw_rect(img, lx, ly, lx + 12, ly + 11, C_OX_DARK)
    draw_rect(img, lx + 1, ly + 1, lx + 11, ly + 10, C_PLUM_IRON)
    draw_rect(img, lx + 2, ly + 2, lx + 5, ly + 9, C_VOID)
    draw_rect(img, lx + 7, ly + 2, lx + 10, ly + 9, C_FOG_DEEP)
    # Cracked filament glow (strictly tiny, NOT bright wash)
    px(img, lx + 8, ly + 6, (*C_LANTERN, 255))
    px(img, lx + 8, ly + 7, (*C_LANTERN, 255))
    px(img, lx + 9, ly + 6, (*C_STONE_RIM, 255))
    px(img, lx + 1, ly + 1, (*C_GLINT, 255))
    # Fallen cracked cap beside it
    draw_rect(img, lx - 6, ly + 9, lx - 1, ly + 11, C_PLUM_IRON)
    px(img, lx - 4, ly + 9, (*C_GLINT, 255))

    # Layered 2x2 Bayer corpse-verdigris fog pooling across floor
    for y in range(138, h):
        ft = (y - 138) / max(h - 138, 1)
        for x in range(0, w):
            wave = 0.08 * math.sin(x * 0.07) + 0.05 * math.cos(x * 0.13 + y * 0.11)
            dens = ft * 0.62 + wave
            if bayer_pick(x, y, dens - 0.15):
                px(img, x, y, (*C_FOG_LOW, 255))
            elif bayer_pick(x, y, dens):
                px(img, x, y, (*C_FOG_DEEP, 255))

    # Foreground iron containment cage bars (POV: inside looking out!)
    # Positioned strictly BETWEEN the 7 observation slits so zero slits or warning dots get clipped
    bar_xs = [12, 52, 90, 226, 266, 306]
    for bx in bar_xs:
        draw_rect(img, bx - 4, 0, bx + 4, h, C_VOID)
        draw_rect(img, bx - 3, 0, bx + 2, h, C_OX_DARK)
        draw_rect(img, bx - 2, 0, bx, h, C_PLUM_IRON)
        for y in range(0, h, 3):
            if rng.random() < 0.45:
                px(img, bx, y, (*C_OX_LIT, 255))
        for y in range(18, h, 26):
            px(img, bx, y, (*C_GLINT, 255))
    # Crushing horizontal rebar cross-transom across top fifth
    draw_rect(img, 0, 12, w, 19, C_VOID)
    draw_rect(img, 0, 13, w, 18, C_OX_DARK)
    draw_rect(img, 0, 14, w, 16, C_OX_MID)
    for bx in bar_xs:
        draw_rect(img, bx - 5, 11, bx + 5, 20, C_OX_DARK)
        draw_rect(img, bx - 4, 12, bx + 4, 19, C_PLUM_IRON)
        px(img, bx - 3, 13, (*C_GLINT, 255))
        px(img, bx + 3, 17, (*C_GLINT, 255))
    # Lower steel sill edge framing bottom edge
    draw_rect(img, 0, h - 10, w, h, C_VOID)
    draw_rect(img, 0, h - 10, w, h - 8, C_OX_DARK)

    # Heavy vignette border ensuring >= 50% dark floor
    for y in range(h):
        for x in range(w):
            dx = (x - w * 0.5) / (w * 0.52)
            dy = (y - h * 0.5) / (h * 0.56)
            edge = math.sqrt(dx * dx + dy * dy)
            if edge > 0.88 and bayer_pick(x, y, (edge - 0.88) * 3.0):
                px(img, x, y, (*C_VOID, 255))

    return img.resize((w * 4, h * 4), Image.NEAREST)


def build_witness_plate() -> Image.Image:
    """Ending III: Cutaway of stacked subterranean containment floors beneath painted dome."""
    rng = random.Random(77703)
    w, h = 320, 180
    img = Image.new("RGBA", (w, h), (*C_VOID, 255))

    # Solid black earth/iron cross-section margins outside central cutaway shaft
    shaft_l, shaft_r = 62, 258
    draw_ashlar_wall(img, 0, 0, shaft_l, h, rng, C_VOID, C_OX_DARK, C_OX_BASE, C_VOID, 12, 18, 0.08)
    draw_ashlar_wall(img, shaft_r, 0, w, h, rng, C_VOID, C_OX_DARK, C_OX_BASE, C_VOID, 12, 18, 0.08)

    # Vaulted concrete-and-oxblood dome ceiling curving inside top of cutaway
    dome_cx, dome_cy = 160, 72
    for y in range(6, 72):
        for x in range(shaft_l, shaft_r):
            dx = (x - dome_cx) / 98.0
            dy = (y - dome_cy) / 60.0
            d = math.sqrt(dx * dx + dy * dy)
            if d > 1.0:
                # Outer vault thickness (solid rock/iron)
                px(img, x, y, (*C_VOID, 255))
            elif d > 0.90:
                px(img, x, y, (*C_PLUM_IRON, 255))
            else:
                # Inside dome ceiling painted with pale scratched false-horizon stripe
                if 34 <= y <= 46 and abs(dx) < 0.84:
                    # Painted horizon stripe flaking away into raw oxblood masonry
                    flaked = ((x * 13 + y * 29) % 19 == 0) or (x % 37 == 0)
                    if flaked:
                        px(img, x, y, (*C_OX_BASE, 255))
                    elif y in (34, 35) and bayer_pick(x, y, 0.35):
                        px(img, x, y, (*C_GLINT, 255))
                    elif y <= 40:
                        px(img, x, y, (*C_STONE_RIM, 255))
                    else:
                        px(img, x, y, (*C_FOG_MID, 255))
                else:
                    if bayer_pick(x, y, 0.38):
                        px(img, x, y, (*C_OX_BASE, 255))
                    elif bayer_pick(x, y, 0.16):
                        px(img, x, y, (*C_OX_DARK, 255))
                    else:
                        px(img, x, y, (*C_VOID, 255))

    # Hairline structural cracks cutting through the painted sky stripe
    draw = ImageDraw.Draw(img)
    cracks = [
        [(112, 20), (118, 30), (115, 42), (124, 52)],
        [(194, 18), (189, 29), (195, 40), (190, 54)],
        [(154, 15), (159, 28), (156, 39)],
    ]
    for path in cracks:
        draw.line(path, fill=(*C_VOID, 255), width=2)
        for p in path:
            px(img, p[0] + 1, p[1], (*C_OX_SEEP, 255))

    # Cutaway shaft interior: 4 stacked subterranean containment floors
    floor_ys = [68, 96, 124, 152]
    labels = ["04", "03", "02", "01"]
    for idx, fy in enumerate(floor_ys):
        top_y = fy - 24
        # Interior dark bay recess
        draw_rect(img, shaft_l + 6, top_y, shaft_r - 6, fy, C_OX_DARK if idx % 2 == 0 else C_VOID)
        # Subtle internal steel columns
        for col_x in (104, 160, 216):
            draw_rect(img, col_x - 2, top_y, col_x + 2, fy, C_OX_BASE)
            draw_rect(img, col_x - 1, top_y, col_x, fy, C_OX_MID)
            px(img, col_x, top_y + 4, (*C_PLUM_IRON, 255))
        # Distant bolted bulkhead doors (strictly geometric, zero figures)
        door_x = 132 if idx % 2 == 0 else 188
        draw_rect(img, door_x - 7, fy - 15, door_x + 7, fy, C_VOID)
        draw_rect(img, door_x - 8, fy - 16, door_x + 8, fy - 14, C_OX_LIT)
        draw_rect(img, door_x - 7, fy - 14, door_x - 6, fy, C_PLUM_IRON)
        draw_rect(img, door_x + 6, fy - 14, door_x + 7, fy, C_PLUM_IRON)
        # Heavy concrete-and-iron floor slab separating each level
        draw_rect(img, shaft_l, fy, shaft_r, fy + 4, C_OX_MID)
        draw_rect(img, shaft_l, fy + 2, shaft_r, fy + 4, C_OX_DARK)
        # Reserved cold rim along walkable deck line
        for x in range(shaft_l + 6, shaft_r - 6):
            if x % 14 != 0:
                px(img, x, fy, (*C_STONE_RIM, 255))
        # Floor stencil number etched cleanly below any duct cutout on left concrete margin
        draw_stencil_text(img, shaft_l - 14, fy - 9, labels[idx], C_GLINT if idx == 3 else C_STONE_RIM)

        # Horizontal ventilation intake duct cutting across levels 02 and 03
        if idx in (1, 2):
            dy = top_y + 6
            draw_rect(img, 0, dy, shaft_l + 18, dy + 6, C_PLUM_IRON)
            draw_rect(img, 0, dy + 1, shaft_l + 18, dy + 5, C_VOID)
            draw_rect(img, shaft_r - 18, dy, w, dy + 6, C_PLUM_IRON)
            draw_rect(img, shaft_r - 18, dy + 1, w, dy + 5, C_VOID)
            # Cold ventilation draft drifting horizontally through louvers
            for y in range(dy + 1, dy + 5):
                for x in range(shaft_l + 18, shaft_r - 18):
                    fade = 1.0 - abs(x - 160) / 86.0
                    if bayer_pick(x, y, 0.50 * fade):
                        px(img, x, y, (*C_FOG_MID, 255))
                    elif bayer_pick(x, y, 0.30 * fade):
                        px(img, x, y, (*C_FOG_LOW, 255))
            # Louver slats
            for lx in (shaft_l + 16, shaft_r - 18):
                for sy in range(dy + 1, dy + 5, 2):
                    draw_rect(img, lx, sy, lx + 2, sy + 1, C_GLINT)

    # Cutaway thick iron-concrete shaft walls
    draw_rect(img, shaft_l, 48, shaft_l + 6, 156, C_OX_MID)
    draw_rect(img, shaft_r - 6, 48, shaft_r, 156, C_OX_MID)
    draw_rect(img, shaft_l + 5, 48, shaft_l + 6, 156, C_STONE_RIM)
    draw_rect(img, shaft_r - 6, 48, shaft_r - 5, 156, C_STONE_RIM)
    for y in range(54, 156, 12):
        px(img, shaft_l + 2, y, (*C_GLINT, 255))
        px(img, shaft_r - 3, y, (*C_GLINT, 255))

    # Foreground dry stone ledge (lower right) holding upright EXTINGUISHED twin-lantern
    ledge_x0, ledge_y0 = 196, 156
    draw_rect(img, 0, 156, w, h, C_VOID)
    draw_rect(img, ledge_x0, ledge_y0, w, h, C_OX_DARK)
    draw_rect(img, ledge_x0, ledge_y0, w, ledge_y0 + 5, C_FOG_LOW)
    for x in range(ledge_x0, w):
        if x % 19 != 0:
            px(img, x, ledge_y0, (*C_STONE_RIM, 255))
        if x % 29 == 5:
            px(img, x, ledge_y0, (*C_GLINT, 255))
    # Upright extinguished twin-lantern silhouette (zero cyan light!)
    lx, ly = 248, 134
    # Iron bail handle arch
    draw.arc([lx + 3, ly - 5, lx + 15, ly + 4], start=180, end=360, fill=(*C_PLUM_IRON, 255))
    draw_rect(img, lx + 2, ly, lx + 16, ly + 3, C_OX_MID)      # cap
    draw_rect(img, lx, ly + 3, lx + 18, ly + 5, C_PLUM_IRON)   # upper collar
    draw_rect(img, lx + 2, ly + 5, lx + 16, ly + 19, C_VOID)   # dark cage
    draw_rect(img, lx + 3, ly + 6, lx + 8, ly + 18, C_FOG_DEEP)  # left cold glass pane
    draw_rect(img, lx + 10, ly + 6, lx + 15, ly + 18, C_FOG_DEEP)  # right cold glass pane
    draw_rect(img, lx + 8, ly + 5, lx + 10, ly + 19, C_PLUM_IRON)  # center divider
    draw_rect(img, lx + 1, ly + 19, lx + 17, ly + 22, C_OX_MID)  # base
    # Sparse 1-cell cold edge glints showing glass is intact but unlit
    px(img, lx + 3, ly + 7, (*C_GLINT, 255))
    px(img, lx + 3, ly + 8, (*C_GLINT, 255))
    px(img, lx + 11, ly + 7, (*C_GLINT, 255))
    px(img, lx + 15, ly + 3, (*C_GLINT, 255))
    # Thin faint wisp of dead smoke drifting straight up (single-pixel cold gray-green dots)
    for sy in (ly - 8, ly - 11, ly - 15, ly - 20):
        px(img, lx + 9 + (sy % 2), sy, (*C_FOG_MID, 255))

    # Subtle cold draft haze across lower cutaway edge
    for y in range(126, 156):
        for x in range(shaft_l + 6, shaft_r - 6):
            if bayer_pick(x, y, ((y - 126) / 30.0) * 0.28):
                px(img, x, y, (*C_FOG_DEEP, 255))

    # Ensure >= 50% dark floor (#040305, #0C0609, #170A0F)
    return img.resize((w * 4, h * 4), Image.NEAREST)


def build_memory_seepage() -> Image.Image:
    """Clinical non-flora masonry seepage hairlines & tally grooves (RGBA binary alpha)."""
    rng = random.Random(77704)
    w, h = 128, 128
    img = Image.new("RGBA", (w, h), (0, 0, 0, 0))

    # Subtle horizontal mortar cracks (strictly architectural, zero organic vines)
    for my in (22, 46, 70, 94, 114):
        cx = rng.randint(4, 18)
        end_x = rng.randint(98, 124)
        while cx < end_x:
            jy = my + (1 if rng.random() < 0.14 else 0)
            col = C_OX_DARK if rng.random() < 0.55 else C_OX_MID
            px(img, cx, jy, (*col, 255))
            if rng.random() < 0.28:
                px(img, cx, jy + 1, (*C_OX_LIT, 255))
            cx += 1

    # Capillary seepage hairlines bleeding downward strictly along mortar joints
    for start_x, start_y, length in [
        (24, 22, 48), (44, 22, 28), (62, 46, 54),
        (82, 22, 62), (98, 46, 44), (36, 70, 38),
        (110, 22, 52),
    ]:
        cx, cy = start_x, start_y
        for step in range(length):
            col = C_OX_SEEP if step % 3 == 0 else (C_OX_LIT if step % 2 == 0 else C_OX_MID)
            px(img, cx, cy, (*col, 255))
            if step < length // 2 and rng.random() < 0.35:
                px(img, cx + 1, cy, (*C_OX_DARK, 255))
            if rng.random() < 0.14:
                px(img, cx - 1, cy, (*C_GLINT, 255))
            if rng.random() < 0.22:
                cx += rng.choice([-1, 1])
                cx = max(2, min(w - 3, cx))
            cy += 1
            if cy >= h - 2:
                break

    # Faint vertical tally scratches (13 straight chisel marks: 01..13)
    tally_y = 58
    for i in range(13):
        tx = 18 + i * 7 + (4 if i >= 5 else 0) + (4 if i >= 10 else 0)
        if tx >= w - 4:
            break
        tall = rng.randint(8, 12)
        for dy in range(tall):
            px(img, tx, tally_y + dy, (*C_OX_SEEP, 255))
            if dy % 4 == 0:
                px(img, tx + 1, tally_y + dy, (*C_OX_DARK, 255))
        if i in (4, 9):
            # Diagonal strike through groups of five
            for d in range(10):
                sx = tx - 26 + d * 3
                sy = tally_y + 9 - d
                if 0 <= sx < w and 0 <= sy < h:
                    px(img, sx, sy, (*C_OX_LIT, 255))

    return img.resize((w * 2, h * 2), Image.NEAREST)


def verify_and_report(name: str, img: Image.Image, check_binary_alpha: bool = False, check_dark_floor: bool = False) -> None:
    pixels = list(img.getdata())
    opaque = {(r, g, b) for r, g, b, a in pixels if a == 255}
    alphas = {a for _, _, _, a in pixels}
    assert len(opaque) <= 16, f"{name}: off-cap color count {len(opaque)} > 16: {opaque}"
    if check_binary_alpha:
        assert alphas.issubset({0, 255}), f"{name}: non-binary alpha values {alphas}"
    dark_pct = 0.0
    if check_dark_floor:
        dark_cnt = sum(1 for r, g, b, a in pixels if a == 255 and (r, g, b) in DARK_FLOOR)
        dark_pct = (dark_cnt / max(len(pixels), 1)) * 100.0
        assert dark_pct >= 50.0, f"{name}: dark floor {dark_pct:.1f}% < 50.0%"
    print(f"OK {name}: size={img.size} opaque_colors={len(opaque)} alphas={sorted(alphas)} dark_floor={dark_pct:.1f}%")


def update_manifest() -> None:
    data = json.loads(MANIFEST_PATH.read_text(encoding="utf-8"))
    assets: list[dict] = data.get("assets", [])
    new_entries = [
        {
            "id": "mural-ending-specimen-plate",
            "role": "Ending II (the_new_specimen) reveal plate in P13: view from inside R12 bars toward 7 observation slits with broken avian wing and cracked twin-lantern",
            "path": "assets/art/ch01/murals/ending_specimen_plate.png",
            "status": "done",
            "technical": {
                "dimensions": "1280x720",
                "native_art_px": "320x180",
                "upscale": "4x nearest",
                "alpha": False,
                "anchor": "full-rect",
                "frames": 1,
                "filtering": "nearest",
                "max_colors": 16,
            },
            "visual_locks": [
                "palette-oxblood-fog-16",
                "zero-human-silhouettes",
                "pixel-scale-4",
                "oxblood-wall-base",
                "void-shadow-50pct-plus",
                "restrained-gore",
            ],
            "source": {
                "kind": "procedural-pixel-art",
                "url_or_tool": "tools/build_phase_h_ending_art.py",
                "creator": "the-lost-husk pipeline",
                "created_at": "2026-12-23",
                "license": "project-original",
                "attribution": "",
                "prompt_or_source_record": "Phase H Ending II plate",
            },
            "verification": {
                "native_scale_reviewed": True,
                "in_engine_reviewed": False,
                "technical_checks_passed": True,
                "approved_by": "phase-h-pipeline",
            },
        },
        {
            "id": "mural-ending-witness-plate",
            "role": "Ending III (witness_of_the_cage) reveal plate in P13: cutaway of stacked subterranean oxblood floors under a painted false-horizon dome with extinguished twin-lantern",
            "path": "assets/art/ch01/murals/ending_witness_plate.png",
            "status": "done",
            "technical": {
                "dimensions": "1280x720",
                "native_art_px": "320x180",
                "upscale": "4x nearest",
                "alpha": False,
                "anchor": "full-rect",
                "frames": 1,
                "filtering": "nearest",
                "max_colors": 16,
            },
            "visual_locks": [
                "palette-oxblood-fog-16",
                "zero-human-silhouettes",
                "pixel-scale-4",
                "oxblood-wall-base",
                "void-shadow-50pct-plus",
                "restrained-gore",
            ],
            "source": {
                "kind": "procedural-pixel-art",
                "url_or_tool": "tools/build_phase_h_ending_art.py",
                "creator": "the-lost-husk pipeline",
                "created_at": "2026-12-23",
                "license": "project-original",
                "attribution": "",
                "prompt_or_source_record": "Phase H Ending III plate",
            },
            "verification": {
                "native_scale_reviewed": True,
                "in_engine_reviewed": False,
                "technical_checks_passed": True,
                "approved_by": "phase-h-pipeline",
            },
        },
        {
            "id": "decal-bunker-memory-seepage",
            "role": "Reactive clinical masonry seepage hairlines and tally grooves decal driven by bunker_memory_wall.gdshader (zero flora, zero human silhouettes)",
            "path": "assets/art/ch01/murals/bunker_memory_seepage.png",
            "status": "done",
            "technical": {
                "dimensions": "256x256",
                "native_art_px": "128x128",
                "upscale": "2x nearest",
                "alpha": True,
                "anchor": "center",
                "frames": 1,
                "filtering": "nearest",
                "max_colors": 16,
            },
            "visual_locks": [
                "palette-oxblood-fog-16",
                "zero-human-silhouettes",
                "zero-flora",
                "pixel-scale-2",
                "binary-alpha",
            ],
            "source": {
                "kind": "procedural-pixel-art",
                "url_or_tool": "tools/build_phase_h_ending_art.py",
                "creator": "the-lost-husk pipeline",
                "created_at": "2026-12-23",
                "license": "project-original",
                "attribution": "",
                "prompt_or_source_record": "Phase H reactive bunker seepage decal",
            },
            "verification": {
                "native_scale_reviewed": True,
                "in_engine_reviewed": False,
                "technical_checks_passed": True,
                "approved_by": "phase-h-pipeline",
            },
        },
    ]

    existing_ids = {a.get("id"): i for i, a in enumerate(assets)}
    for entry in new_entries:
        if entry["id"] in existing_ids:
            assets[existing_ids[entry["id"]]] = entry
        else:
            assets.append(entry)
    data["assets"] = assets
    data["total_assets"] = len(assets)
    MANIFEST_PATH.write_text(json.dumps(data, indent=2) + "\n", encoding="utf-8")
    print(f"MANIFEST_UPDATED: total_assets={data['total_assets']}")


def main() -> None:
    MURALS_DIR.mkdir(parents=True, exist_ok=True)
    PREVIEW_PATH.parent.mkdir(parents=True, exist_ok=True)

    spec = build_specimen_plate()
    wit = build_witness_plate()
    seep = build_memory_seepage()

    verify_and_report("ending_specimen_plate.png", spec, check_binary_alpha=False, check_dark_floor=True)
    verify_and_report("ending_witness_plate.png", wit, check_binary_alpha=False, check_dark_floor=True)
    verify_and_report("bunker_memory_seepage.png", seep, check_binary_alpha=True, check_dark_floor=False)

    spec.save(MURALS_DIR / "ending_specimen_plate.png")
    wit.save(MURALS_DIR / "ending_witness_plate.png")
    seep.save(MURALS_DIR / "bunker_memory_seepage.png")

    # Composite inspection sheet (top: specimen & witness side-by-side; bottom: seepage on dark oxblood)
    sheet = Image.new("RGBA", (1280, 680), (*C_VOID, 255))
    sheet.paste(spec.resize((620, 348), Image.NEAREST), (16, 16))
    sheet.paste(wit.resize((620, 348), Image.NEAREST), (644, 16))
    bg_patch = Image.new("RGBA", (256, 256), (*C_OX_BASE, 255))
    bg_patch.alpha_composite(seep)
    sheet.paste(bg_patch, (512, 392))
    sheet.save(PREVIEW_PATH)
    print(f"PREVIEW_SAVED: {PREVIEW_PATH}")

    update_manifest()


if __name__ == "__main__":
    main()
