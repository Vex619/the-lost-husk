#!/usr/bin/env python3
"""Deterministic 16-color indexed pixel-art generator for Phase 3 biome backdrops.

Authors strictly at native 320x180 using the locked Visual Bible 02 palette
(Sadistic Oxblood & Corpse-Fog 16), upscales 4x via Image.Resampling.NEAREST
to 1280x720, enforces palette/dark-share/glint/reserved-rim/seam assertions,
and outputs a 3-panel contact sheet for visual verification.
"""

from __future__ import annotations

import math
import random
import sys
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw

PROJECT_ROOT = Path("/home/dharmishthantal/the-lost-husk")
sys.path.insert(0, str(PROJECT_ROOT / "tools"))

from build_phase2_p11_art import (  # noqa: E402
    DARK_SET,
    GLINT_IDX,
    GLINT_RGB,
    PALETTE_HEX,
    PALETTE_RGB,
    PALETTE_SET,
    Canvas,
    dith,
    draw_brick,
    upscale_nearest,
)

OUT_DIR = PROJECT_ROOT / "assets/art/ch01/biomes"
PREVIEW_PATH = Path(
    "/home/dharmishthantal/.gemini/antigravity/brain/d6729936-c369-45cb-a363-c9d4b3338ca2/phase3_biome_backdrops_preview.png"
)

W, H = 320, 180
RESERVED_RIM_IDX = 12  # #32423B — NEVER on background walls


def place_sparse_glints(cv: Canvas, candidates: list[tuple[int, int]], max_count: int, rng: random.Random) -> None:
    """Places solitary 1-cell #7D857B wet catchlights with strict adj8 == 0."""
    rng.shuffle(candidates)
    placed = 0
    for x, y in candidates:
        if placed >= max_count:
            break
        wx = x % cv.w
        if y <= 0 or y >= cv.h - 1:
            continue
        cur = cv.get(wx, y)
        if cur in (0, RESERVED_RIM_IDX, GLINT_IDX):
            continue
        ok = True
        for dy in (-1, 0, 1):
            for dx in (-1, 0, 1):
                if dx == 0 and dy == 0:
                    continue
                if cv.get(wx + dx, y + dy) == GLINT_IDX:
                    ok = False
                    break
            if not ok:
                break
        if ok:
            cv.px(wx, y, GLINT_IDX)
            placed += 1


def apply_bayer_corpse_fog(cv: Canvas, top_y: int, strength_rows: list[tuple[int, int, int]]) -> None:
    """Applies subtle bottom-pooling 2x2 Bayer corpse-verdigris fog bands."""
    for y in range(top_y, cv.h):
        for x in range(cv.w):
            cur = cv.get(x, y)
            if cur == GLINT_IDX:
                continue
            wave = int(round(math.sin((x / cv.w) * math.tau * 2.0) * 3.0 + math.cos((x / cv.w) * math.tau * 5.0 + 0.8) * 1.5))
            yy = y + wave
            for y_start, level, col in strength_rows:
                if yy >= y_start and dith(x, y, level):
                    if cur in (0, 1, 2, 6, 9, 13):
                        cv.px(x, y, col)
                    elif cur in (3, 7) and level >= 2 and dith(x + 1, y, 2):
                        cv.px(x, y, 9 if col == 10 else 10)


def build_cistern_sluice_bg() -> Canvas:
    """Dark oxblood-iron vaulted culvert arches, sluice grates, pipes & olive-bile seepage."""
    rng = random.Random(3101)
    cv = Canvas(W, H, fill=1, wrap_x=True)

    # Top vault band stays pitch/darkest oxblood so vertical tiling blends softly
    cv.rect(0, 0, W, 18, 0)
    for x in range(W):
        if dith(x, 18, 2):
            cv.px(x, 18, 0)
        if dith(x, 19, 1):
            cv.px(x, 19, 1)

    # Irregular dark oxblood ashlar culvert courses
    row_h = 9
    for ry, y0 in enumerate(range(18, H, row_h)):
        x = -(ry % 2) * 11
        while x < W:
            bw = rng.choice((16, 20, 22, 24))
            tone = 1 if y0 < 38 or y0 > 158 else rng.choice((1, 1, 2, 2, 3))
            edge_lit = (42 <= y0 <= 132) and rng.random() < 0.36
            draw_brick(cv, x, y0, bw, row_h, tone, edge_lit, rng)
            x += bw

    # Three vaulted recessed flood-sluice archways (periodically spaced across 320px)
    bay_centers = (54, 160, 266)
    glint_cands: list[tuple[int, int]] = []
    for bi, cx in enumerate(bay_centers):
        half_w = 34
        arch_top = 48
        spring_y = 82
        bot_y = 152

        def inside_arch(px: int, py: int, cx0: int = cx) -> bool:
            dx = abs(px - cx0)
            if py < arch_top or py > bot_y or dx > half_w:
                return False
            if py >= spring_y:
                return True
            t = (spring_y - py) / float(spring_y - arch_top)
            return (dx / float(half_w)) ** 2 + t * t <= 1.0

        # Voussoir masonry ring + recessed void cavity
        for y in range(arch_top - 6, bot_y + 2):
            for x in range(cx - half_w - 6, cx + half_w + 7):
                if inside_arch(x, y):
                    depth = min(abs(x - (cx - half_w)), abs(x - (cx + half_w)))
                    cv.px(x, y, 0 if depth > 3 or y < 74 else 1)
                else:
                    dx = abs(x - cx)
                    t = max(0.0, (spring_y - y) / float(spring_y - arch_top)) if y < spring_y else 0.0
                    rad = math.sqrt((dx / float(half_w)) ** 2 + t * t) if y < spring_y else dx / float(half_w)
                    if 1.0 < rad <= 1.18 and arch_top - 6 <= y <= bot_y:
                        is_key = (y < arch_top + 6 and dx <= 5)
                        col = 4 if (is_key or (y < spring_y and ((x + y) % 5) == 0)) else (3 if rad < 1.10 else 2)
                        if (x % 7 == 0) and (y % 4 == 0):
                            col = 1
                        cv.px(x, y, col)
                        if y < spring_y and col == 4 and rng.random() < 0.28:
                            glint_cands.append((x, y))

        # Horizontal iron flood-sluice bars & vertical mullions inside cavity
        for by in range(74, bot_y - 2, 10):
            for x in range(cx - half_w + 1, cx + half_w):
                if inside_arch(x, by):
                    cv.px(x, by, 7 if (by % 20 == 4) else 6)
                    if by + 1 < bot_y and inside_arch(x, by + 1):
                        cv.px(x, by + 1, 1)
        for bx in range(cx - half_w + 8, cx + half_w, 12):
            for y in range(arch_top + 2, bot_y):
                if inside_arch(bx, y):
                    cv.px(bx, y, 7 if ((y + bx) % 13 == 0) else 6)
                    if inside_arch(bx + 1, y):
                        cv.px(bx + 1, y, 1)
                    if rng.random() < 0.08 and y > 70 and y < 140:
                        glint_cands.append((bx, y))

        # Submerged sluice grille & dark olive-bile trickle beneath each bay
        for gx in range(cx - 28, cx + 29):
            cv.px(gx, bot_y + 1, 6 if (gx % 3) else 0)
            cv.px(gx, bot_y + 2, 13 if ((gx + bi) % 4 == 0) else 0)
        for sx in (cx - 19, cx - 2, cx + 16):
            length = rng.randint(10, 24)
            for sy in range(bot_y - length // 2, min(H - 2, bot_y + length)):
                cv.px(sx, sy, 13 if (sy % 3 != 0) else 9)

        # Recessed circular pressure valve wheel silhouette tucked in upper corner of side bays
        if bi in (0, 2):
            vx = cx + (half_w + 16 if bi == 0 else -half_w - 16)
            vy = 104
            for dy in range(-9, 10):
                for dx in range(-9, 10):
                    d = math.hypot(dx, dy)
                    if 6.5 <= d <= 8.5:
                        cv.px(vx + dx, vy + dy, 7 if dy < 0 else 6)
                    elif d <= 2.2:
                        cv.px(vx + dx, vy + dy, 3)
            for ang in range(0, 360, 60):
                rr = math.radians(ang)
                cv.line(vx, vy, vx + int(round(math.cos(rr) * 7)), vy + int(round(math.sin(rr) * 7)), 6)
            glint_cands.append((vx - 4, vy - 6))

    # Overhead horizontal corroded iron main conduit & vertical drain pipes
    for py in (26, 27, 28):
        for x in range(W):
            cv.px(x, py, 7 if py == 26 else (6 if py == 27 else 1))
            if py == 26 and x % 40 == 8:
                glint_cands.append((x, py))
    for px in (18, 107, 213, 302):
        for y in range(26, H - 10):
            cv.px(px - 1, y, 1)
            cv.px(px, y, 7 if (y % 14 in (2, 3)) else 6)
            cv.px(px + 1, y, 1)
            cv.px(px + 2, y, 0)
            if y % 18 == 0:
                cv.px(px - 2, y, 3)
                cv.px(px + 1, y, 3)
                glint_cands.append((px, y))
            if y > 130 and rng.random() < 0.25:
                cv.px(px + 3, y, 13)

    # Subtle coagulated oxblood seepage hairline streaks along spalled joints
    for x0 in (88, 140, 240, 290):
        y = rng.randint(36, 72)
        for _ in range(rng.randint(14, 30)):
            cv.px(x0, y, 5 if rng.random() < 0.45 else 4)
            y += 1
            if rng.random() < 0.22:
                x0 += rng.choice((-1, 1))

    # Deep bottom drainage gutter + soft corpse-verdigris Bayer fog
    cv.rect(0, 166, W, 14, 0)
    for x in range(W):
        if x % 5 in (0, 1):
            cv.px(x, 165, 9)
        if x % 17 == 3:
            cv.px(x, 167, 13)
    apply_bayer_corpse_fog(cv, 122, [(154, 3, 10), (140, 2, 10), (126, 1, 9), (146, 1, 11)])
    place_sparse_glints(cv, glint_cands, 18, rng)
    return cv


def build_lab_tile_oxblood_bg() -> Canvas:
    """Cracked dark oxblood ceramic autopsy tiles, recessed specimen alcoves & pipe manifolds."""
    rng = random.Random(3202)
    cv = Canvas(W, H, fill=1, wrap_x=True)

    # Dark oxblood tiled grid (10x10 tiles, zero white/grey!)
    tw, th = 16, 10
    glint_cands: list[tuple[int, int]] = []
    for ty, y0 in enumerate(range(0, H, th)):
        for tx, x0 in enumerate(range(0, W, tw)):
            band_dark = y0 < 24 or y0 >= 158
            tone = 0 if y0 < 10 or y0 >= 168 else (1 if band_dark else rng.choice((1, 2, 2, 2, 3)))
            if not band_dark and (tx + ty * 3) % 11 == 0:
                tone = 6  # bruised-violet damp tile
            for yy in range(y0, min(H, y0 + th)):
                for xx in range(x0, min(W, x0 + tw)):
                    lx = xx - x0
                    ly = yy - y0
                    if lx == 0 or ly == 0:
                        cv.px(xx, yy, 0 if band_dark else 1)
                    elif ly == 1 and lx > 1 and lx < tw - 1 and tone >= 2 and not band_dark:
                        cv.px(xx, yy, 4 if (tone == 3 and rng.random() < 0.55) else 3)
                        if tone == 3 and lx == 3 and rng.random() < 0.14:
                            glint_cands.append((xx, yy))
                    elif ly == th - 1 or lx == tw - 1:
                        cv.px(xx, yy, 0 if band_dark else 1)
                    else:
                        cv.px(xx, yy, tone)
            # Subtle cracked tile diagonals
            if not band_dark and rng.random() < 0.18:
                cx = x0 + rng.randint(3, tw - 4)
                cy = y0 + rng.randint(2, th - 3)
                for k in range(rng.randint(3, 6)):
                    cv.px(cx + k, cy + (k // 2), 0 if k % 2 == 0 else 5)
            # Hairline coagulated mortar seepage
            if not band_dark and x0 > 0 and rng.random() < 0.14:
                sx = x0
                for sy in range(y0 + 1, min(H - 1, y0 + th + rng.randint(0, 6))):
                    cv.px(sx, sy, 5 if rng.random() < 0.6 else 4)

    # Four recessed dark specimen alcoves framed in tarnished iron
    for ai, ax0 in enumerate((26, 106, 186, 266)):
        aw, ah = 36, 78
        ay0 = 44 if ai % 2 == 0 else 48
        # Outer riveted steel frame
        cv.rect(ax0 - 3, ay0 - 3, aw + 6, ah + 6, 7)
        cv.rect(ax0 - 2, ay0 - 2, aw + 4, ah + 4, 6)
        cv.rect(ax0, ay0, aw, ah, 0)
        # Inner dim horizontal shelves & shadowed glass cylinder silhouette
        for sy in (ay0 + 24, ay0 + 50):
            cv.rect(ax0 + 1, sy, aw - 2, 2, 7)
            cv.rect(ax0 + 1, sy + 2, aw - 2, 1, 1)
        # Shadowed specimen vial/coil hints inside cavity (strictly non-human!)
        for jx in (ax0 + 9, ax0 + 23):
            cv.rect(jx, ay0 + 6, 6, 17, 9)
            cv.px(jx + 1, ay0 + 9, 10)
            cv.px(jx + 2, ay0 + 12, 14 if ai != 1 else 13)
            cv.px(jx + 3, ay0 + 15, 10)
            cv.rect(jx, ay0 + 6, 6, 2, 7)
            cv.rect(jx, ay0 + 22, 6, 2, 6)
            glint_cands.append((jx + 1, ay0 + 8))
        # Lower shelf coiled tubing / chitin sample silhouette (organic curves, never bare ^ / X)
        for dx in range(-11, 12):
            yy = ay0 + 44 - int(round(math.cos(dx * 0.24) * 5.0))
            cv.px(ax0 + 18 + dx, yy, 8 if abs(dx) < 6 else 7)
            cv.px(ax0 + 18 + dx, yy + 1, 6)
            if abs(dx) < 8:
                cv.px(ax0 + 18 + dx, yy + 2, 0)
        for dx in range(-9, 10):
            yy2 = ay0 + 41 + int(round(math.sin(dx * 0.35) * 3.0))
            cv.px(ax0 + 18 + dx, yy2, 7 if dx % 2 == 0 else 6)
        # Bottom shelf: ribbed chitin shell + dark glass sample dish
        cv.rect(ax0 + 5, ay0 + 68, 26, 4, 6)
        cv.rect(ax0 + 7, ay0 + 69, 22, 2, 13 if ai % 2 == 0 else 9)
        for dx in range(-7, 8):
            h = max(0, 6 - abs(dx) // 2)
            for dy in range(h):
                cv.px(ax0 + 18 + dx, ay0 + 68 - dy, 14 if (dy == h - 1 and dx % 2 == 0) else (4 if dy > 2 else 3))
        cv.rect(ax0 + 10, ay0 + 72, 16, 2, 1)
        # Corner rivets
        for rx, ry in ((ax0 - 2, ay0 - 2), (ax0 + aw + 1, ay0 - 2), (ax0 - 2, ay0 + ah + 1), (ax0 + aw + 1, ay0 + ah + 1)):
            cv.px(rx, ry, 4)

    # Surgical pipe manifolds spanning horizontally between tiles
    for py in (22, 23, 142, 143):
        for x in range(W):
            cv.px(x, py, 7 if py % 2 == 0 else 1)
            if x % 32 == 16:
                cv.px(x, py - 1, 6)
                cv.px(x, py + 1, 6)
                if py == 22:
                    glint_cands.append((x, py - 1))

    # Vertical manifold drops between alcoves
    for vx in (84, 164, 244, 4):
        for y in range(22, 144):
            cv.px(vx - 1, y, 1)
            cv.px(vx, y, 7 if (y % 12 < 3) else 6)
            cv.px(vx + 1, y, 0)
            if y % 30 == 12:
                glint_cands.append((vx, y))

    # Lower wainscot dado + corpse-verdigris fog pooling
    cv.rect(0, 158, W, 22, 0)
    for x in range(W):
        if x % 3 != 0:
            cv.px(x, 157, 6)
    apply_bayer_corpse_fog(cv, 126, [(154, 3, 10), (142, 2, 10), (130, 1, 9), (148, 1, 11)])
    place_sparse_glints(cv, glint_cands, 20, rng)
    return cv


def build_septic_burrow_bg() -> Canvas:
    """Crushing subterranean oxblood-clay and ribbed calcified chitin gullet vaults."""
    rng = random.Random(3303)
    cv = Canvas(W, H, fill=0, wrap_x=True)
    glint_cands: list[tuple[int, int]] = []

    # Organic horizontal strata & bruised clay-oxblood backing (wrap-periodic)
    for y in range(H):
        if y < 14 or y > 168:
            continue
        for x in range(W):
            u = (x / W) * math.tau
            n = (
                math.sin(u * 2.0 + y * 0.08) * 0.45
                + math.sin(u * 5.0 - y * 0.14 + 1.2) * 0.35
                + math.cos(u * 9.0 + y * 0.22) * 0.20
            )
            depth_fade = 1.0 - abs((y - 92.0) / 86.0)
            v = n * 0.5 + 0.5
            if depth_fade < 0.16:
                c = 0
            elif depth_fade < 0.34:
                c = 1 if dith(x, y, 3) else 0
            elif v > 0.72 and depth_fade > 0.45:
                c = 3 if dith(x, y, 2) else 2
            elif v > 0.48:
                c = 2 if dith(x, y, 3) else 1
            elif v > 0.28:
                c = 1 if dith(x, y, 3) else 0
            else:
                c = 0
            # Whispered bruised-violet organic tissue folds
            if depth_fade > 0.42 and math.sin(u * 3.0 + math.sin(y * 0.09) * 1.4) > 0.72:
                c = 7 if (v > 0.58 and dith(x, y, 2)) else 6
            cv.px(x, y, c)

    # Repeating heavy curved calcified baleen rib vaults arching out of pitch cavities
    rib_positions = (20, 60, 100, 140, 180, 220, 260, 300)
    for ri, rx in enumerate(rib_positions):
        lean = 12 if (ri % 2 == 0) else -12
        # Dark recessed gullet cavity behind each rib pair
        for y in range(22, 156):
            span = int(round(16.0 + 9.0 * math.sin((y - 22.0) / 134.0 * math.pi)))
            for dx in range(-span // 2, span // 2):
                if abs(dx) < span // 2 - 2 and dith(rx + 20 + dx, y, 3):
                    cv.px(rx + 20 + dx, y, 0)
        # Sagging shadow tendon cords tucked *between* ribs behind the bone arc
        if ri % 2 == 0:
            next_rx = (rib_positions[(ri + 1) % len(rib_positions)] - rx) % W
            for u_i in range(0, next_rx):
                u = u_i / float(max(1, next_rx))
                sag1 = int(round(42.0 + 14.0 * 4.0 * u * (1.0 - u)))
                sag2 = int(round(118.0 + 10.0 * 4.0 * u * (1.0 - u)))
                cv.px(rx + u_i, sag1, 5 if u_i % 6 == 0 else 4)
                cv.px(rx + u_i, sag1 + 1, 1)
                cv.px(rx + u_i, sag2, 7 if u_i % 5 == 0 else 6)
                cv.px(rx + u_i, sag2 + 1, 0)
        # Thick tapered calcified rib shaft (wider at root/roof, curved inward)
        for y in range(14, 166):
            t = (y - 90.0) / 76.0
            curve_x = int(round(rx + lean * (1.0 - t * t)))
            thick = int(round(5.0 + 4.0 * (t * t)))
            for w in range(thick):
                px = curve_x + w
                if w == 0:
                    c = 1
                elif w == 1:
                    c = 14 if (30 <= y <= 148 and (y % 7 != 0)) else 4
                    if 52 <= y <= 128 and (y + ri * 7) % 23 == 0:
                        glint_cands.append((px, y))
                elif w == 2:
                    c = 3 if (y % 3 != 0) else 14
                elif w == thick - 1:
                    c = 0
                elif w == thick - 2:
                    c = 1
                else:
                    c = 2 if (y % 5 != 0) else 13
                cv.px(px, y, c)
        # Dark root flare anchoring rib into ceiling & floor
        for dy in range(0, 14):
            flare = max(0, (14 - dy) // 2)
            for dx in range(-flare, 6 + flare):
                if abs(dx) % 2 == 0 or dy < 6:
                    cv.px(rx + dx, 14 + dy, 1 if dy < 5 else 3)
                    cv.px(rx + dx, 166 - dy, 1 if dy < 5 else 2)

    # Sparse shadowed pore clusters (strictly non-human biological wall texture)
    for px, py in ((42, 86), (124, 72), (206, 98), (284, 78)):
        for dy in range(-5, 6):
            for dx in range(-4, 5):
                d = math.hypot(dx * 1.1, dy)
                if d <= 2.3:
                    cv.px(px + dx, py + dy, 0)
                elif d <= 3.6:
                    cv.px(px + dx, py + dy, 8 if (dx + dy) < 0 else 7)
                elif d <= 4.7 and dith(px + dx, py + dy, 2):
                    cv.px(px + dx, py + dy, 1)
        glint_cands.append((px - 2, py - 3))

    # Cold corpse-verdigris fog pooling across lower burrow wall (stepped 0 -> 9 -> 10)
    apply_bayer_corpse_fog(cv, 120, [(154, 3, 10), (138, 2, 9), (124, 1, 9)])
    place_sparse_glints(cv, glint_cands, 16, rng)
    return cv


def verify_and_save(name: str, cv: Canvas, out_path: Path) -> Image.Image:
    native_img = cv.to_image(opaque_rgb=True)
    full_img = upscale_nearest(native_img, 4)
    arr = np.array(full_img, dtype=np.uint8)
    assert arr.shape == (720, 1280, 3), f"{name}: bad shape {arr.shape}"

    # Verify exact palette + zero reserved rim + dark floor >= 50%
    flat = arr.reshape(-1, 3)
    uniq = {tuple(int(v) for v in px) for px in np.unique(flat, axis=0)}
    off = uniq - PALETTE_SET
    assert not off, f"{name}: off-palette pixels: {off}"
    assert len(uniq) <= 16, f"{name}: >16 colors ({len(uniq)})"
    reserved_rgb = PALETTE_RGB[RESERVED_RIM_IDX]
    assert reserved_rgb not in uniq, f"{name}: reserved walkable rim #32423B leaked into BG"

    # Compute dark share over native image (exact same ratio as 4x nearest)
    narr = np.array(native_img, dtype=np.uint8)
    dark_count = sum(1 for row in narr for px in row if (int(px[0]), int(px[1]), int(px[2])) in DARK_SET)
    dark_pct = 100.0 * dark_count / (W * H)
    assert dark_pct >= 50.0, f"{name}: dark share {dark_pct:.2f}% < 50%"

    # Verify adj8 == 0 on native glints
    glint_coords = np.argwhere(np.all(narr == np.array(GLINT_RGB, dtype=np.uint8), axis=-1))
    gset = {(int(r), int(c)) for r, c in glint_coords}
    for r, c in gset:
        for dr in (-1, 0, 1):
            for dc in (-1, 0, 1):
                if dr == 0 and dc == 0:
                    continue
                nc = (c + dc) % W
                assert (r + dr, nc) not in gset, f"{name}: adjacent glint pixels near {(c, r)}"

    # Verify horizontal seamless wrap MAD <= 6.0
    left = narr[:, 0, :].astype(np.float32)
    right = narr[:, -1, :].astype(np.float32)
    seam_mad = float(np.mean(np.abs(left - right)))
    assert seam_mad <= 6.0, f"{name}: horizontal seam_mad={seam_mad:.2f} > 6.0"

    OUT_DIR.mkdir(parents=True, exist_ok=True)
    full_img.save(out_path, format="PNG")
    print(
        f"OK {name}: path={out_path.relative_to(PROJECT_ROOT)} colors={len(uniq)} "
        f"dark={dark_pct:.2f}% glints={len(gset)} seam_mad={seam_mad:.2f}"
    )
    return full_img


def main() -> None:
    specs = [
        ("cistern_sluice_bg", build_cistern_sluice_bg(), OUT_DIR / "cistern_sluice_bg.png"),
        ("lab_tile_oxblood_bg", build_lab_tile_oxblood_bg(), OUT_DIR / "lab_tile_oxblood_bg.png"),
        ("septic_burrow_bg", build_septic_burrow_bg(), OUT_DIR / "septic_burrow_bg.png"),
    ]
    imgs: list[tuple[str, Image.Image]] = []
    for name, cv, out_path in specs:
        imgs.append((name, verify_and_save(name, cv, out_path)))

    # Write 3-panel preview contact sheet into artifact dir
    pw, ph = 640, 360
    sheet = Image.new("RGB", (pw * 3 + 16, ph + 34), (4, 3, 5))
    draw = ImageDraw.Draw(sheet)
    for i, (name, img) in enumerate(imgs):
        thumb = img.resize((pw, ph), resample=Image.Resampling.NEAREST)
        x0 = 4 + i * (pw + 4)
        sheet.paste(thumb, (x0, 28))
        draw.text((x0 + 8, 8), name, fill=(125, 133, 123))
    PREVIEW_PATH.parent.mkdir(parents=True, exist_ok=True)
    sheet.save(PREVIEW_PATH, format="PNG")
    print(f"PREVIEW: {PREVIEW_PATH}")


if __name__ == "__main__":
    main()
