#!/usr/bin/env python3
"""Generate Phase I Title Ossuary Pixel Plate (1280x720 via 4x NEAREST from 320x180).

Visual Bible 02 ("Sadistic Oxblood & Corpse-Fog 16") strict rules:
- Native 320x180 canvas rendered deterministically via random.Random(seed),
  upscaled 4x Image.NEAREST -> 1280x720.
- Strictly locked to the 16-color Visual Bible 02 palette + exempt #38F5FF
  twin-lantern flame ONLY (<= 17 opaque colors total, 0 off-palette pixels).
- >= 60% dark floor in {#040305, #0C0609, #170A0F}.
- Zero transparent pixels, zero anti-aliasing, zero smooth gradients.
- 100% zero human silhouettes, zero skulls, zero faces, zero loud gore.
- Asymmetric layout: left 44% (x < 140) is deep abyssal shaft negative space
  for left-aligned title UI; right 56% (x >= 140) holds soaring oxblood
  bulkhead, curved black-iron ribs, 7 dim observation slits, drain grates,
  and damp walkable stone ledge bearing the abandoned twin-lantern.
"""

from __future__ import annotations

import json
import math
import random
from pathlib import Path
from PIL import Image

ROOT = Path(__file__).resolve().parent.parent
MURALS_DIR = ROOT / "assets" / "art" / "ch01" / "murals"
MANIFEST_PATH = ROOT / "docs" / "ASSET_MANIFEST.json"
OUTPUT_PATH = MURALS_DIR / "title_ossuary_plate.png"
PREVIEW_PATH = Path(
    "/home/dharmishthantal/.gemini/antigravity/brain/"
    "d6729936-c369-45cb-a363-c9d4b3338ca2/phase_i_title_art_preview.png"
)

# Visual Bible 02 locked 16-color palette
C_VOID = (0x04, 0x03, 0x05)
C_OX_DARK = (0x0C, 0x06, 0x09)
C_OX_BASE = (0x17, 0x0A, 0x0F)
C_OX_MID = (0x26, 0x11, 0x18)
C_OX_LIT = (0x37, 0x19, 0x21)
C_OX_SEEP = (0x4A, 0x20, 0x29)
C_VIO_DARK = (0x13, 0x0D, 0x14)
C_PLUM_IRON = (0x24, 0x1A, 0x24)
C_BRUISE_RIDGE = (0x38, 0x29, 0x36)
C_FOG_DEEP = (0x0D, 0x14, 0x12)
C_FOG_LOW = (0x16, 0x21, 0x1E)
C_FOG_MID = (0x22, 0x30, 0x2B)
C_STONE_RIM = (0x32, 0x42, 0x3B)
C_BILE_DARK = (0x29, 0x26, 0x19)
C_CHITIN = (0x4D, 0x47, 0x30)
C_GLINT = (0x7D, 0x85, 0x7B)

# Exempt twin-lantern flame accent ONLY
C_LANTERN = (0x38, 0xF5, 0xFF)

ALLOWED_PALETTE = {
    C_VOID,
    C_OX_DARK,
    C_OX_BASE,
    C_OX_MID,
    C_OX_LIT,
    C_OX_SEEP,
    C_VIO_DARK,
    C_PLUM_IRON,
    C_BRUISE_RIDGE,
    C_FOG_DEEP,
    C_FOG_LOW,
    C_FOG_MID,
    C_STONE_RIM,
    C_BILE_DARK,
    C_CHITIN,
    C_GLINT,
    C_LANTERN,
}

DARK_FLOOR = {C_VOID, C_OX_DARK, C_OX_BASE}
BAYER2 = ((0, 2), (3, 1))


def bayer_pick(x: int, y: int, t: float) -> bool:
    return t > (BAYER2[y & 1][x & 1] + 0.5) / 4.0


def px(img: Image.Image, x: int, y: int, col: tuple[int, int, int]) -> None:
    if 0 <= x < img.width and 0 <= y < img.height:
        img.putpixel((x, y), (*col, 255))


def draw_rect(
    img: Image.Image, x0: int, y0: int, x1: int, y1: int, col: tuple[int, int, int]
) -> None:
    c = (*col, 255)
    for y in range(max(0, y0), min(img.height, y1)):
        for x in range(max(0, x0), min(img.width, x1)):
            img.putpixel((x, y), c)


def draw_ashlar_region(
    img: Image.Image,
    x0: int,
    y0: int,
    x1: int,
    y1: int,
    rng: random.Random,
    weights: tuple[tuple[tuple[int, int, int], float], ...],
    brick_w: int = 18,
    brick_h: int = 8,
    mortar_col: tuple[int, int, int] = C_VOID,
    bevel_col: tuple[int, int, int] | None = None,
    bevel_prob: float = 0.0,
) -> None:
    cols = [c for c, _ in weights]
    probs = [p for _, p in weights]
    for row_idx, by in enumerate(range(y0, y1, brick_h)):
        offset = (brick_w // 2) if (row_idx % 2 == 1) else 0
        for bx in range(x0 - offset, x1, brick_w):
            sx0 = max(x0, bx)
            sx1 = min(x1, bx + brick_w - 1)
            sy0 = max(y0, by)
            sy1 = min(y1, by + brick_h - 1)
            if sx1 <= sx0 or sy1 <= sy0:
                continue
            col = rng.choices(cols, weights=probs, k=1)[0]
            draw_rect(img, sx0, sy0, sx1, sy1, col)
            if bevel_col is not None and rng.random() < bevel_prob:
                for x in range(sx0 + 1, sx1 - 1):
                    if rng.random() < 0.55:
                        px(img, x, sy0, bevel_col)
            for x in range(sx0, min(x1, sx1 + 1)):
                px(img, x, sy1, mortar_col)
            for y in range(sy0, min(y1, sy1 + 1)):
                px(img, sx1, y, mortar_col)


def build_title_plate() -> Image.Image:
    rng = random.Random(90124)
    w, h = 320, 180
    img = Image.new("RGBA", (w, h), (*C_VOID, 255))

    # 1. Left 44% (x < 140): deep abyssal vertical shaft wall for title menu legibility.
    #    Strictly C_VOID, C_OX_DARK, C_OX_BASE so negative space remains dark.
    draw_ashlar_region(
        img,
        0,
        0,
        140,
        144,
        rng,
        weights=((C_VOID, 0.58), (C_OX_DARK, 0.32), (C_OX_BASE, 0.10)),
        brick_w=20,
        brick_h=9,
        mortar_col=C_VOID,
    )
    # Vertical abyssal shaft seam at x = 22..25 and x = 132..140
    draw_rect(img, 20, 0, 23, 144, C_VOID)
    draw_rect(img, 23, 0, 24, 144, C_OX_DARK)
    for y in range(6, 140, 12):
        px(img, 23, y, C_OX_BASE)

    # Heavy black-iron shaft divider pilaster at x = 130..142
    draw_rect(img, 130, 0, 142, 146, C_VOID)
    draw_rect(img, 133, 0, 139, 146, C_OX_DARK)
    draw_rect(img, 139, 0, 141, 146, C_VIO_DARK)
    for y in range(8, 142, 14):
        draw_rect(img, 132, y, 141, y + 2, C_PLUM_IRON)
        px(img, 139, y, C_OX_LIT)

    # 2. Right 56% (x >= 140): soaring oxblood containment bulkhead receding into depth.
    #    Left-to-right stepped bays receding slightly toward right wall (x=298..320).
    draw_ashlar_region(
        img,
        142,
        18,
        320,
        142,
        rng,
        weights=(
            (C_VOID, 0.24),
            (C_OX_DARK, 0.34),
            (C_OX_BASE, 0.26),
            (C_OX_MID, 0.12),
            (C_OX_LIT, 0.04),
        ),
        brick_w=16,
        brick_h=7,
        mortar_col=C_VOID,
        bevel_col=C_OX_LIT,
        bevel_prob=0.14,
    )

    # Receding vertical bulkhead buttresses framing the observation gallery
    buttresses = [
        (142, 150, C_OX_DARK, C_PLUM_IRON),
        (194, 200, C_VOID, C_VIO_DARK),
        (246, 251, C_VOID, C_OX_MID),
        (296, 302, C_VOID, C_VIO_DARK),
    ]
    for bx0, bx1, core_c, edge_c in buttresses:
        draw_rect(img, bx0, 18, bx1, 142, core_c)
        draw_rect(img, bx1 - 1, 20, bx1, 142, edge_c)
        for ry in range(26, 138, 18):
            draw_rect(img, bx0, ry, bx1, ry + 2, C_OX_DARK)
            px(img, bx1 - 1, ry, C_OX_LIT)

    # Recessed upper observation gallery band (y = 36..68, x = 150..318)
    draw_rect(img, 150, 35, 318, 69, C_VOID)
    draw_rect(img, 150, 34, 318, 36, C_VIO_DARK)
    draw_rect(img, 150, 68, 318, 70, C_OX_MID)
    draw_rect(img, 150, 70, 318, 71, C_OX_DARK)
    for x in range(154, 316, 12):
        px(img, x, 35, C_PLUM_IRON)
        px(img, x, 68, C_OX_LIT)

    # Seven small dim observation slits across the upper-right gallery
    # Strictly horizontal armored apertures with tiny recessed frames & faint #4D4730 glint.
    slit_specs = [
        (158, 46, 18, 7),
        (182, 47, 17, 7),
        (206, 45, 19, 8),
        (231, 46, 17, 7),
        (254, 47, 16, 7),
        (276, 48, 15, 6),
        (297, 49, 14, 6),
    ]
    for idx, (sx, sy, sw, sh) in enumerate(slit_specs):
        # Recessed outer iron housing
        draw_rect(img, sx - 2, sy - 2, sx + sw + 2, sy + sh + 2, C_OX_DARK)
        draw_rect(img, sx - 1, sy - 1, sx + sw + 1, sy + sh + 1, C_PLUM_IRON)
        draw_rect(img, sx, sy, sx + sw, sy + sh, C_VOID)
        # Dim interior recessed band (#371921 / #4A2029)
        for y in range(sy + 1, sy + sh - 1):
            for x in range(sx + 1, sx + sw - 1):
                if (x + y) % 3 == 0 and y == sy + 1:
                    px(img, x, y, C_OX_SEEP)
                elif bayer_pick(x, y, 0.52):
                    px(img, x, y, C_OX_LIT)
                else:
                    px(img, x, y, C_OX_MID)
        # Center vertical mullion bar (prevents looking like a wide eye)
        mx = sx + sw // 2
        draw_rect(img, mx, sy, mx + 1, sy + sh, C_VOID)
        # Faint #4D4730 chitin/glass glint on recessed inner rim
        px(img, sx + 2, sy + 1, C_CHITIN)
        if idx % 2 == 0:
            px(img, sx + sw - 3, sy + sh - 2, C_CHITIN)
        # Small corner frame bolts
        px(img, sx - 1, sy - 1, C_OX_LIT)
        px(img, sx + sw, sy + sh, C_OX_LIT)

    # Lower oxblood bulkhead masonry detail (y = 70..142): bolted catwalk sill + mortar seepage
    for x in range(150, 318, 22):
        draw_rect(img, x, 70, x + 3, 73, C_PLUM_IRON)
        px(img, x + 1, 71, C_OX_LIT)
    for sx in (176, 226, 276):
        seep_len = 16 + (sx % 11)
        cx = sx
        for dy in range(seep_len):
            if dy > 2 and dy % 7 == 0:
                cx += 1 if (sx % 2 == 0) else -1
            px(img, cx, 71 + dy, C_OX_SEEP if dy < seep_len // 2 else C_OX_MID)

    # Recessed drain grates along lower bulkhead (x=162..188 and x=268..292, y=126..139)
    for gx0, gx1 in ((162, 188), (268, 292)):
        draw_rect(img, gx0 - 1, 125, gx1 + 1, 140, C_PLUM_IRON)
        draw_rect(img, gx0, 126, gx1, 139, C_VOID)
        for bx in range(gx0 + 2, gx1 - 1, 4):
            draw_rect(img, bx, 126, bx + 2, 139, C_VIO_DARK)
            px(img, bx, 127, C_PLUM_IRON)
        draw_rect(img, gx0 + 1, 132, gx1 - 1, 133, C_OX_DARK)
        # Subtle olive/fog damp seepage at drain base
        for x in range(gx0, gx1):
            if bayer_pick(x, 140, 0.45):
                px(img, x, 140, C_BILE_DARK)
                px(img, x, 141, C_FOG_DEEP)

    # 3. Crushing upper void & curved corroded black-iron vault ribs overhead (x >= 134, y = 0..40)
    for x in range(134, w):
        t = (x - 134) / (w - 134)
        arch_y = int(10 + 16 * (1.0 - math.sin(t * math.pi * 0.72)))
        for y in range(0, arch_y):
            px(img, x, y, C_VOID if y < arch_y - 2 else C_OX_DARK)

    # Architectural curved black-iron ribs springing from the shaft pilaster across the vault
    rib_specs = [
        (138, 36, 212, 4, 4),
        (164, 35, 258, 2, 3),
        (206, 35, 314, 3, 3),
    ]
    for rx0, ry0, rx1, ry1, thick in rib_specs:
        # Gusset bracket at springing point on upper gallery lintel
        draw_rect(img, rx0 - 2, ry0 - 3, rx0 + 4, ry0 + 2, C_PLUM_IRON)
        px(img, rx0, ry0 - 2, C_OX_LIT)
        steps = max(abs(rx1 - rx0), 48)
        for s in range(steps + 1):
            u = s / steps
            px_x = int(rx0 + (rx1 - rx0) * u)
            # Upward concave arch springing from lintel (ry0) up into ceiling (ry1)
            px_y = int(ry0 + (ry1 - ry0) * (1.0 - (1.0 - u) ** 1.55))
            for dt in range(thick):
                col = C_PLUM_IRON if dt == 0 else (C_OX_DARK if dt < thick - 1 else C_VOID)
                px(img, px_x, px_y + dt, col)
            if s % 10 == 0:
                px(img, px_x, px_y, C_OX_LIT)
            if s % 26 == 0 and s > 4:
                px(img, px_x, px_y, C_GLINT)

    # 4. Damp walkable stone ledge in the lower-right (x = 142..320, y = 142..155)
    #    Reserved #32423B top rim + #22302B / #16211E damp stone apron
    draw_rect(img, 142, 142, w, 144, C_STONE_RIM)
    draw_rect(img, 142, 144, w, 148, C_FOG_MID)
    draw_rect(img, 142, 148, w, 154, C_FOG_LOW)
    draw_rect(img, 142, 154, w, 156, C_OX_DARK)
    # Chiseled slab seams & sparse wet catchlights along the walkable stone ledge
    for sx in range(148, w, 24):
        draw_rect(img, sx, 142, sx + 1, 154, C_VOID)
        px(img, sx + 1, 142, C_GLINT)
    for x in range(142, w):
        if bayer_pick(x, 146, 0.35):
            px(img, x, 147, C_FOG_LOW)
        if bayer_pick(x, 151, 0.40):
            px(img, x, 152, C_FOG_DEEP)
        if x % 31 == 0:
            px(img, x, 142, C_GLINT)

    # Deep sub-ledge void & dark masonry drop (y = 156..180)
    draw_ashlar_region(
        img,
        0,
        144,
        w,
        h,
        rng,
        weights=((C_VOID, 0.66), (C_OX_DARK, 0.28), (C_OX_BASE, 0.06)),
        brick_w=22,
        brick_h=8,
        mortar_col=C_VOID,
    )
    # Re-stamp right-side ledge cleanly above sub-ledge drop
    draw_rect(img, 142, 142, w, 144, C_STONE_RIM)
    draw_rect(img, 142, 144, w, 148, C_FOG_MID)
    draw_rect(img, 142, 148, w, 154, C_FOG_LOW)
    draw_rect(img, 142, 154, w, 156, C_OX_DARK)
    for sx in range(148, w, 24):
        draw_rect(img, sx, 142, sx + 1, 154, C_VOID)
        px(img, sx + 1, 142, C_GLINT)

    # 5. Subtle 2x2 Bayer-dithered corpse-verdigris fog curling quietly across lower-left floor
    #    and lower-right sub-ledge seams (kept sparse so dark floor stays >= 60%).
    for y in range(138, 178):
        for x in range(0, w):
            # Left floor drift curl (soft ribbon around y=148..172)
            if x < 142:
                wave = 158.0 + 5.0 * math.sin(x * 0.055)
                dist = abs(y - wave)
                fade = max(0.0, 1.0 - dist / 14.0) * (0.42 if x > 24 else 0.22)
                if fade > 0.05:
                    if bayer_pick(x, y, fade * 0.55):
                        px(img, x, y, C_FOG_LOW)
                    elif bayer_pick(x, y, fade):
                        px(img, x, y, C_FOG_DEEP)
            # Subtle right sub-ledge floor drift (y=160..176)
            elif y >= 159:
                wave = 166.0 + 3.0 * math.cos(x * 0.04)
                dist = abs(y - wave)
                fade = max(0.0, 1.0 - dist / 9.0) * 0.30
                if fade > 0.06 and bayer_pick(x, y, fade):
                    px(img, x, y, C_FOG_DEEP)

    # 6. Abandoned Twin-Lantern resting on the lower-right walkable stone ledge (x=236, y=142)
    #    Unmistakable mechanical dual-chamber iron cage lantern (flat wide roof, tall glass panes,
    #    side-fallen bail handle) — zero figures, zero face/eye resemblance.
    lx, ly = 236, 142

    # Restrained 2x2 Bayer cold-verdigris mist halo around the twin-lantern
    for y in range(ly - 26, ly + 12):
        for x in range(lx - 28, lx + 29):
            dx = x - lx
            dy = y - (ly - 6)
            r = math.hypot(dx * 0.85, dy * 1.1)
            if r < 23.0 and y <= 155:
                strength = (1.0 - r / 23.0) ** 1.35
                if y >= 142 and y <= 143 and abs(dx) > 7:
                    continue
                if strength > 0.55 and bayer_pick(x, y, strength * 0.9):
                    px(img, x, y, C_STONE_RIM)
                elif strength > 0.28 and bayer_pick(x, y, strength * 0.85):
                    px(img, x, y, C_FOG_MID)
                elif strength > 0.10 and bayer_pick(x, y, strength * 0.75):
                    px(img, x, y, C_FOG_LOW)

    # Fallen brass/chitin bail handle tilted onto the damp stone rim to the left
    for hx, hy in (
        (lx - 7, ly - 1),
        (lx - 9, ly - 1),
        (lx - 10, ly - 2),
        (lx - 10, ly - 4),
        (lx - 9, ly - 5),
        (lx - 8, ly - 6),
        (lx - 7, ly - 7),
    ):
        px(img, hx, hy, C_CHITIN)
    px(img, lx - 6, ly - 8, C_GLINT)

    # Rectangular iron plinth base (lx-6..lx+7)
    draw_rect(img, lx - 6, ly - 2, lx + 7, ly, C_VIO_DARK)
    draw_rect(img, lx - 5, ly - 1, lx + 6, ly, C_PLUM_IRON)

    # Tall dual glass chambers (y = ly-9..ly-2) framed by 3 vertical iron cage bars
    draw_rect(img, lx - 5, ly - 9, lx - 1, ly - 2, C_FOG_LOW)
    draw_rect(img, lx + 2, ly - 9, lx + 6, ly - 2, C_FOG_LOW)
    # Left, center, and right iron cage stanchions
    draw_rect(img, lx - 6, ly - 9, lx - 5, ly - 2, C_OX_DARK)
    draw_rect(img, lx - 1, ly - 9, lx + 2, ly - 2, C_OX_DARK)
    draw_rect(img, lx + 6, ly - 9, lx + 7, ly - 2, C_OX_DARK)
    px(img, lx, ly - 6, C_PLUM_IRON)

    # Flat overhanging lantern hood & chimney vent (unmistakably mechanical housing)
    draw_rect(img, lx - 7, ly - 11, lx + 8, ly - 9, C_PLUM_IRON)
    draw_rect(img, lx - 6, ly - 10, lx + 7, ly - 9, C_VIO_DARK)
    draw_rect(img, lx - 4, ly - 12, lx + 5, ly - 11, C_OX_DARK)
    draw_rect(img, lx - 2, ly - 14, lx + 3, ly - 12, C_PLUM_IRON)
    px(img, lx, ly - 15, C_GLINT)  # top carry-ring eye

    # Vertical twin #38F5FF flame wicks inside tall glass panes
    for fy in range(ly - 7, ly - 3):
        px(img, lx - 3, fy, C_LANTERN)
        px(img, lx + 3, fy, C_LANTERN)
    px(img, lx - 4, ly - 5, C_STONE_RIM)
    px(img, lx - 2, ly - 5, C_STONE_RIM)
    px(img, lx + 4, ly - 5, C_STONE_RIM)
    px(img, lx + 2, ly - 5, C_STONE_RIM)

    # Wet 1px specular catchlights on hood & base rim
    px(img, lx - 6, ly - 11, C_GLINT)
    px(img, lx + 6, ly - 11, C_GLINT)
    px(img, lx - 5, ly - 2, C_GLINT)

    # Subtle broken pixel reflection down damp stone ledge & slab seams below lantern
    px(img, lx - 3, ly + 1, C_LANTERN)
    px(img, lx + 3, ly + 1, C_LANTERN)
    for ry in range(ly + 2, ly + 12):
        if ry % 2 == 0:
            px(img, lx - 3, ry, C_STONE_RIM)
            px(img, lx + 3, ry, C_STONE_RIM)
        elif ry < ly + 8:
            px(img, lx, ry, C_FOG_MID)
        if ry in (ly + 4, ly + 8):
            px(img, lx - 2, ry, C_LANTERN)
            px(img, lx + 2, ry, C_FOG_MID)

    # Upscale strictly 4x NEAREST -> 1280x720
    return img.resize((1280, 720), Image.NEAREST)


def get_pixels(img: Image.Image) -> list[tuple[int, int, int, int]]:
    if hasattr(img, "get_flattened_data"):
        return list(img.get_flattened_data())
    return list(img.getdata())


def verify_plate(img: Image.Image) -> dict[str, object]:
    assert img.size == (1280, 720), f"Expected 1280x720, got {img.size}"
    pixels = get_pixels(img)
    alphas = {a for _, _, _, a in pixels}
    assert alphas == {255}, f"Expected zero transparent pixels, got alphas={alphas}"
    opaque = {(r, g, b) for r, g, b, _ in pixels}
    off_palette = opaque - ALLOWED_PALETTE
    assert not off_palette, f"Off-palette colors detected: {off_palette}"
    assert len(opaque) <= 17, f"Expected <= 17 opaque colors, got {len(opaque)}"
    dark_cnt = sum(1 for r, g, b, _ in pixels if (r, g, b) in DARK_FLOOR)
    dark_pct = (dark_cnt / len(pixels)) * 100.0
    assert dark_pct >= 60.0, f"Dark floor {dark_pct:.2f}% < 60.0%"
    return {
        "size": img.size,
        "opaque_colors": len(opaque),
        "off_palette_count": len(off_palette),
        "dark_floor_pct": round(dark_pct, 2),
        "alphas": sorted(alphas),
    }


def update_manifest() -> int:
    data = json.loads(MANIFEST_PATH.read_text(encoding="utf-8"))
    assets: list[dict] = data.get("assets", [])
    entry = {
        "id": "mural-title-ossuary-plate",
        "role": "Asymmetric title screen backdrop plate: left abyssal shaft negative space and right soaring oxblood gallery with 7 observation slits and abandoned twin-lantern",
        "path": "assets/art/ch01/murals/title_ossuary_plate.png",
        "status": "done",
        "technical": {
            "dimensions": "1280x720",
            "native_art_px": "320x180",
            "upscale": "4x nearest",
            "alpha": False,
            "anchor": "full-rect",
            "frames": 1,
            "filtering": "nearest",
            "max_colors": 17,
        },
        "visual_locks": [
            "palette-oxblood-fog-16",
            "zero-human-silhouettes",
            "pixel-scale-4",
            "oxblood-wall-base",
            "void-shadow-60pct-plus",
            "restrained-gore",
        ],
        "source": {
            "kind": "procedural-pixel-art",
            "url_or_tool": "tools/build_phase_i_ui_art.py",
            "creator": "the-lost-husk pipeline",
            "created_at": "2026-12-23",
            "license": "project-original",
            "attribution": "",
            "prompt_or_source_record": "Phase I title ossuary pixel plate",
        },
        "verification": {
            "native_scale_reviewed": True,
            "in_engine_reviewed": False,
            "technical_checks_passed": True,
            "approved_by": "phase-i-pipeline",
        },
    }

    existing = {a.get("id"): i for i, a in enumerate(assets)}
    if entry["id"] in existing:
        assets[existing[entry["id"]]] = entry
    else:
        assets.append(entry)
    data["assets"] = assets
    data["total_assets"] = len(assets)
    MANIFEST_PATH.write_text(json.dumps(data, indent=2) + "\n", encoding="utf-8")
    return int(data["total_assets"])


def main() -> None:
    MURALS_DIR.mkdir(parents=True, exist_ok=True)
    PREVIEW_PATH.parent.mkdir(parents=True, exist_ok=True)

    plate = build_title_plate()
    stats = verify_plate(plate)

    plate.save(OUTPUT_PATH)
    plate.save(PREVIEW_PATH)
    total_assets = update_manifest()

    print(
        f"OK title_ossuary_plate.png: size={stats['size']} "
        f"opaque_colors={stats['opaque_colors']} "
        f"off_palette={stats['off_palette_count']} "
        f"dark_floor={stats['dark_floor_pct']}% "
        f"alphas={stats['alphas']}"
    )
    print(f"PREVIEW_SAVED: {PREVIEW_PATH}")
    print(f"MANIFEST_UPDATED: total_assets={total_assets}")


if __name__ == "__main__":
    main()
