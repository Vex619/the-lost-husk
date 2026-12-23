#!/usr/bin/env python3
"""Deterministic 16-color indexed pixel-art generator for Phase 4 outer terrain
backdrops, terrain-anatomical enemies, Sluice Matriarch, and Hollow Shoebill boss.

Reuses Visual Bible 02 palette and core Canvas/dither helpers from
tools/build_phase2_p11_art.py. Authors strictly at native pixel resolution and
upscales with Image.Resampling.NEAREST only (4x for 320x180->1280x720 backdrops,
2x for sprite sheets). Zero smoothing, zero AI slop, zero human silhouettes.
"""

from __future__ import annotations

import math
import random
import sys
from pathlib import Path
from typing import Iterable, Sequence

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
    Canvas,
    dith,
    upscale_nearest,
)

BIOME_DIR = PROJECT_ROOT / "assets/art/ch01/biomes"
ENEMY_DIR = PROJECT_ROOT / "assets/art/ch01/enemies"
ART_DIR = Path("/home/dharmishthantal/.gemini/antigravity/brain/d6729936-c369-45cb-a363-c9d4b3338ca2")

PREVIEW_BG_PATH = ART_DIR / "phase4_terrain_backdrops_preview.png"
PREVIEW_ENEMY_PATH = ART_DIR / "phase4_terrain_enemies_preview.png"
PREVIEW_BOSS_PATH = ART_DIR / "phase4_shoebill_boss_preview.png"

RESERVED_RIM_IDX = 12  # #32423B — NEVER allowed on backdrops; OK on sprite highlights
CRIMSON_IDX = 16
CRIMSON_HEX = "#A63434"
CRIMSON_RGB = (166, 52, 52)

EXT_PALETTE_HEX: list[str] = [*PALETTE_HEX, CRIMSON_HEX]
EXT_PALETTE_RGB: list[tuple[int, int, int]] = [*PALETTE_RGB, CRIMSON_RGB]
EXT_PALETTE_ARR = np.array(EXT_PALETTE_RGB, dtype=np.uint8)
BASE_PALETTE_SET = set(PALETTE_RGB)
EXEMPT_PALETTE_SET = set(EXT_PALETTE_RGB)

# Background canvas resolution (4x -> 1280x720)
BG_W, BG_H, BG_SCALE = 320, 180, 4
SPR_SCALE = 2


# ------------------------------------------------------------------ Extended pixel canvas & integer primitives


class ExtCanvas(Canvas):
    """Canvas supporting base indices 0..15 plus exempt boss/blood-moon crimson (16)."""

    def to_image(self, opaque_rgb: bool = False) -> Image.Image:
        if opaque_rgb:
            if np.any(self.buf < 0):
                raise ValueError("Opaque RGB export contains transparent pixels")
            rgb = EXT_PALETTE_ARR[self.buf]
            return Image.fromarray(rgb, mode="RGB")
        rgba = np.zeros((self.h, self.w, 4), dtype=np.uint8)
        mask = self.buf >= 0
        rgba[mask, :3] = EXT_PALETTE_ARR[self.buf[mask]]
        rgba[mask, 3] = 255
        return Image.fromarray(rgba, mode="RGBA")


def disc(cv: Canvas, cx: int, cy: int, r: int, c: int) -> None:
    if r <= 0:
        cv.px(cx, cy, c)
        return
    r2 = r * r
    for dy in range(-r, r + 1):
        for dx in range(-r, r + 1):
            if dx * dx + dy * dy <= r2:
                cv.px(cx + dx, cy + dy, c)


def fill_ellipse(
    cv: Canvas,
    cx: float,
    cy: float,
    rx: float,
    ry: float,
    c: int,
    dither_lv: int = 4,
    only_if_empty: bool = False,
) -> None:
    if rx <= 0 or ry <= 0:
        return
    x0 = int(math.floor(cx - rx))
    x1 = int(math.ceil(cx + rx))
    y0 = int(math.floor(cy - ry))
    y1 = int(math.ceil(cy + ry))
    for y in range(y0, y1 + 1):
        dy = (y - cy) / ry
        if abs(dy) > 1.0:
            continue
        for x in range(x0, x1 + 1):
            dx = (x - cx) / rx
            if dx * dx + dy * dy <= 1.0:
                if dither_lv < 4 and not dith(x, y, dither_lv):
                    continue
                if only_if_empty and cv.get(x, y) >= 0:
                    continue
                cv.px(x, y, c)


def fill_poly(
    cv: Canvas,
    pts: Sequence[tuple[float, float]],
    c: int,
    dither_lv: int = 4,
    only_if_empty: bool = False,
) -> None:
    """Scanline integer polygon fill (strictly un-antialiased)."""
    n = len(pts)
    if n < 3:
        return
    ys = [p[1] for p in pts]
    y_min = max(0, int(math.floor(min(ys))))
    y_max = min(cv.h - 1, int(math.ceil(max(ys))))
    for y in range(y_min, y_max + 1):
        yf = y + 0.5
        xs: list[float] = []
        for i in range(n):
            x1, y1 = pts[i]
            x2, y2 = pts[(i + 1) % n]
            if (y1 <= yf < y2) or (y2 <= yf < y1):
                t = (yf - y1) / (y2 - y1)
                xs.append(x1 + t * (x2 - x1))
        xs.sort()
        for k in range(0, len(xs) - 1, 2):
            xa = int(math.floor(xs[k] + 0.5))
            xb = int(math.floor(xs[k + 1] - 0.5))
            if xb < xa:
                xb = xa
            for x in range(xa, xb + 1):
                if dither_lv < 4 and not dith(x, y, dither_lv):
                    continue
                if only_if_empty and cv.get(x, y) >= 0:
                    continue
                cv.px(x, y, c)


def stroke_poly(cv: Canvas, pts: Sequence[tuple[float, float]], c: int, closed: bool = False, r: int = 0) -> None:
    count = len(pts) if closed else len(pts) - 1
    for i in range(count):
        x0, y0 = pts[i]
        x1, y1 = pts[(i + 1) % len(pts)]
        thick_line(cv, x0, y0, x1, y1, r, c)


def thick_line(cv: Canvas, x0: float, y0: float, x1: float, y1: float, r: int, c: int) -> None:
    steps = max(1, int(max(abs(x1 - x0), abs(y1 - y0)) * 1.25))
    for i in range(steps + 1):
        t = i / steps
        px = int(round(x0 + (x1 - x0) * t))
        py = int(round(y0 + (y1 - y0) * t))
        if r <= 0:
            cv.px(px, py, c)
        else:
            disc(cv, px, py, r, c)


def tapered_curve(
    cv: Canvas,
    pts: Sequence[tuple[float, float]],
    r_start: float,
    r_end: float,
    c: int,
    steps_per_seg: int = 12,
) -> None:
    """Draws a smooth tapered polyline limb using integer discs."""
    total_segs = max(1, len(pts) - 1)
    for si in range(total_segs):
        x0, y0 = pts[si]
        x1, y1 = pts[si + 1]
        for k in range(steps_per_seg + 1):
            local_t = k / steps_per_seg
            g_t = (si + local_t) / total_segs
            r = int(round(r_start + (r_end - r_start) * g_t))
            px = int(round(x0 + (x1 - x0) * local_t))
            py = int(round(y0 + (y1 - y0) * local_t))
            disc(cv, px, py, max(0, r), c)


def bezier_pts(
    p0: tuple[float, float],
    p1: tuple[float, float],
    p2: tuple[float, float],
    n: int = 14,
) -> list[tuple[float, float]]:
    out: list[tuple[float, float]] = []
    for i in range(n + 1):
        t = i / n
        mt = 1.0 - t
        x = mt * mt * p0[0] + 2 * mt * t * p1[0] + t * t * p2[0]
        y = mt * mt * p0[1] + 2 * mt * t * p1[1] + t * t * p2[1]
        out.append((x, y))
    return out


def add_outline(cv: Canvas, outline_col: int = 0) -> None:
    """Adds a crisp 1px 4-connected outline around opaque pixels inside canvas."""
    h, w = cv.h, cv.w
    src = cv.buf.copy()
    for y in range(h):
        for x in range(w):
            if src[y, x] >= 0:
                continue
            for dx, dy in ((1, 0), (-1, 0), (0, 1), (0, -1)):
                nx, ny = x + dx, y + dy
                if 0 <= nx < w and 0 <= ny < h and src[ny, nx] >= 0:
                    cv.buf[y, x] = outline_col
                    break


def place_sparse_glints(
    cv: Canvas,
    candidates: Iterable[tuple[int, int]],
    max_count: int,
    rng: random.Random,
    avoid_zero: bool = True,
) -> int:
    """Places solitary 1-cell #7D857B wet/frost catchlights with strict adj8 == 0."""
    cands = list(candidates)
    rng.shuffle(cands)
    placed = 0
    for x, y in cands:
        if placed >= max_count:
            break
        wx = x % cv.w if cv.wrap_x else x
        if y <= 0 or y >= cv.h - 1 or wx < 0 or wx >= cv.w:
            continue
        cur = cv.get(wx, y)
        if cur < 0 or cur == GLINT_IDX or (avoid_zero and cur == 0) or (cv.wrap_x and cur == RESERVED_RIM_IDX):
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
    return placed


def shade_sprite_volume(cv: Canvas, light_dx: int = -1, light_dy: int = -1, rim_col: int = 11, shadow_col: int = 1) -> None:
    """Optional light top-edge rim polish on dark internal shapes without blurring."""
    src = cv.buf.copy()
    for y in range(1, cv.h - 1):
        for x in range(1, cv.w - 1):
            c = src[y, x]
            if c in (6, 7) and src[y + light_dy, x + light_dx] < 0:
                cv.buf[y, x] = rim_col
            elif c in (3, 4) and src[y - light_dy, x - light_dx] < 0:
                cv.buf[y, x] = shadow_col


def apply_bayer_fog(cv: Canvas, top_y: int, bands: Sequence[tuple[int, int, int]]) -> None:
    for y in range(top_y, cv.h):
        for x in range(cv.w):
            cur = cv.get(x, y)
            if cur == GLINT_IDX:
                continue
            wave = int(round(math.sin((x / cv.w) * math.tau * 2.0) * 3.0 + math.cos((x / cv.w) * math.tau * 5.0 + 0.7) * 1.6))
            yy = y + wave
            for y_start, level, col in bands:
                if yy >= y_start and dith(x, y, level):
                    if cur in (0, 1, 2, 6, 9, 13):
                        cv.px(x, y, col)
                    elif cur in (3, 7, 10) and level >= 2 and dith(x + 1, y, 2):
                        cv.px(x, y, 9 if col == 10 else col)


def blit_cell(sheet: ExtCanvas, cell: ExtCanvas, idx: int, cell_w: int) -> None:
    ox = idx * cell_w
    mask = cell.buf >= 0
    sheet.buf[:, ox : ox + cell_w][mask] = cell.buf[mask]


# ------------------------------------------------------------------ 1) lake_water_bg.png


def build_lake_water_bg() -> ExtCanvas:
    rng = random.Random(4101)
    cv = ExtCanvas(BG_W, BG_H, fill=0, wrap_x=True)
    glints: list[tuple[int, int]] = []
    water_y = 112

    # Atmospheric sunken subterranean dome fade above water (dense dark, subtle Bayer transitions)
    for y in range(0, water_y):
        for x in range(BG_W):
            u = (x / BG_W) * math.tau
            fog_band = math.sin(u * 2.0 + 0.4) * 4.0 + math.cos(u * 4.0 - 0.8) * 2.0
            yy = y + fog_band
            if yy < 30:
                c = 0
            elif yy < 54:
                c = 1 if dith(x, y, 1) else 0
            elif yy < 78:
                c = 1
            elif yy < 94:
                c = 9 if dith(x, y, 1) else 1
            else:
                c = 9
            cv.px(x, y, c)

    # Distant recessed iron trestle silhouettes behind main aqueduct arches
    for bx in range(16, BG_W, 32):
        for y in range(36, water_y):
            cv.px(bx, y, 1)
            cv.px(bx + 1, y, 6 if (y % 9 == 0) else 1)
        for ry in (52, 74, 96):
            for dx in range(32):
                cv.px(bx + dx, ry, 1)
                if dx % 8 == 0:
                    cv.line(bx + dx, ry, bx + dx + 8, ry + 14, 1)

    # Overhead heavy corroded iron girder ceiling beam (wraps seamlessly)
    for y in range(0, 26):
        for x in range(BG_W):
            if y < 14:
                cv.px(x, y, 0)
            elif y < 20:
                cv.px(x, y, 1 if ((x + 12) % 20 != 0) else 0)
            elif y == 20:
                cv.px(x, y, 6 if ((x + 8) % 16 != 0) else 1)
            elif y in (21, 22):
                cv.px(x, y, 7 if (y == 21 and (x + 5) % 10 < 5) else 1)
            elif y < 25:
                cv.px(x, y, 2 if ((x + 16) % 32 == 0) else 1)
            else:
                cv.px(x, y, 0 if ((x + 2) % 5 != 0) else 1)
    # Hanging damp moss/chain drips along top girder
    for cx in (22, 68, 126, 184, 240, 294):
        ln = rng.randint(10, 26)
        for i in range(ln):
            col = 7 if (i % 4 == 1) else (6 if i % 2 == 0 else 1)
            cv.px(cx, 25 + i, col)
            if i % 4 == 2:
                cv.px(cx + 1, 25 + i, 1)
        glints.append((cx, 25 + ln - 2))

    # Three massive flooded masonry & iron aqueduct arches + pilings (periodically spaced!)
    bay_centers = (54, 160, 266)
    pier_xs = (0, 107, 213)
    for cx in bay_centers:
        hw = 40
        arch_top = 42
        spring_y = 78
        for y in range(arch_top - 8, water_y):
            for x in range(cx - hw - 10, cx + hw + 11):
                dx = abs(x - cx)
                if y < spring_y:
                    t = (spring_y - y) / float(spring_y - arch_top)
                    rad = math.sqrt((dx / float(hw)) ** 2 + t * t)
                else:
                    rad = dx / float(hw)
                if 1.0 <= rad <= 1.24:
                    is_key = y < arch_top + 6 and dx <= 5
                    seg = ((x - cx) // 7 + (y // 6)) % 2
                    if is_key:
                        col = 4 if y < arch_top + 2 else 3
                    elif rad < 1.07:
                        col = 3 if seg == 0 else 2
                    elif rad < 1.18:
                        col = 2 if (y % 7 != 0) else 1
                    else:
                        col = 1
                    if y > 96 and dith(x, y, 2):
                        col = 13 if col in (2, 3) else 9
                    cv.px(x, y, col)
                    if is_key and y == arch_top + 1 and dx == 2:
                        glints.append((x, y))
        # Recessed vertical flooded sluice bars inside arch opening
        for bx in range(cx - hw + 8, cx + hw - 4, 14):
            for y in range(arch_top + 6, water_y):
                dx = abs(bx - cx)
                t = max(0.0, (spring_y - y) / float(spring_y - arch_top)) if y < spring_y else 0.0
                if (dx / float(hw)) ** 2 + t * t < 0.96:
                    cv.px(bx, y, 6 if (y % 9 != 0) else 7)
                    cv.px(bx + 1, y, 1)
                    if 64 <= y <= 104 and (y + bx) % 23 == 0:
                        glints.append((bx, y))

    # Heavy vertical iron-riveted flooded pilings between bays (x=0 wraps cleanly!)
    for px in pier_xs:
        for y in range(22, water_y + 22):
            for dx in range(-9, 10):
                dist = abs(dx)
                if dist == 9:
                    c = 0
                elif dist == 8:
                    c = 1
                elif dx in (-6, -5):
                    c = 3 if (y % 8 != 0 and y < water_y) else (13 if y >= water_y else 2)
                elif dx in (4, 5):
                    c = 1
                else:
                    c = 2 if (y < water_y - 6 and (y // 8 + (abs(dx) // 4)) % 2 == 0) else 1
                if y >= water_y - 6 and y < water_y + 3 and dith(px + dx, y, 2):
                    c = 13 if dist < 6 else 9
                if y >= water_y:
                    # Submerged dark reflection shadow fading into black lake
                    c = 0 if (y > water_y + 10 or dist > 6) else (9 if dith(px + dx, y, 2) else 0)
                cv.px(px + dx, y, c)
            # Horizontal iron tie-straps and mooring rings
            if y in (44, 72, 98):
                for dx in range(-10, 11):
                    cv.px(px + dx, y, 7 if abs(dx) == 6 else 6)
                    cv.px(px + dx, y + 1, 1)
                glints.append((px - 6, y))
        # Dangling mooring ring
        for ang in range(0, 360, 30):
            rr = math.radians(ang)
            rx = px + int(round(math.cos(rr) * 4))
            ry = 104 + int(round(math.sin(rr) * 4))
            cv.px(rx, ry, 7 if math.sin(rr) < 0 else 6)

    # Sunken black mirror water surface (y=112..179) with reflected arches & cold ripples
    for y in range(water_y, BG_H):
        t = (y - water_y) / float(BG_H - water_y)
        for x in range(BG_W):
            if y == water_y:
                # Crisp dark corpse-verdigris waterline edge (wraps cleanly across seam)
                c = 11 if ((x // 4) % 5 == 0) else 10
                cv.px(x, y, c)
                if x % 37 == 5:
                    glints.append((x, y))
                continue
            # Periodic horizontal wave wobble echoing inverted arches above
            wob = int(round(math.sin((y * 0.45) + (x / BG_W) * math.tau * 3.0) * 2.5))
            src_y = max(24, water_y - 1 - int((y - water_y) * 0.85))
            src_c = cv.get(x + wob, src_y)
            # Base black water depth darkening steeply toward abyssal bottom
            if y > 154:
                c = 0 if (y > 164 or dith(x, y, 3)) else 9
            elif y > 136:
                c = 9 if (src_c in (2, 3, 4, 6, 7) and dith(x, y, 1)) else 0
            else:
                if src_c in (3, 4, 7):
                    c = 10 if (t < 0.30 and dith(x, y, 1)) else 9
                elif src_c in (2, 6, 10, 11):
                    c = 9 if dith(x, y, 3) else 0
                else:
                    c = 0
            # Crisp drowned ripple streaks across horizontal bands
            wave_p = math.sin((x / BG_W) * math.tau * 4.0 + y * 0.35) + math.cos((x / BG_W) * math.tau * 7.0 - y * 0.22)
            if y < 152 and y % 5 in (1, 2) and wave_p > 1.15:
                c = 11 if (t < 0.32) else 10
                if t < 0.30 and wave_p > 1.65 and (x + y * 13) % 29 == 0:
                    glints.append((x, y))
            cv.px(x, y, c)

    # Low cold corpse-verdigris fog bands hovering over the black waterline
    apply_bayer_fog(cv, 92, [(106, 1, 10), (118, 1, 10), (100, 1, 9)])
    place_sparse_glints(cv, glints, 20, rng)
    return cv


# ------------------------------------------------------------------ 2) forest_earth_bg.png


def build_forest_earth_bg() -> ExtCanvas:
    rng = random.Random(4202)
    cv = ExtCanvas(BG_W, BG_H, fill=0, wrap_x=True)
    glints: list[tuple[int, int]] = []

    # Deep suffocating woodland gloom behind trunks (dense vertical shadow recession, zero blob shapes!)
    for y in range(BG_H):
        for x in range(BG_W):
            u = (x / BG_W) * math.tau
            shaft = math.sin(u * 4.0) * 0.4 + math.cos(u * 9.0 + 0.7) * 0.35 + math.sin(u * 13.0) * 0.25
            if y < 30 or y > 162:
                c = 0
            elif y < 60:
                c = 1 if shaft > 0.25 else 0
            elif y < 138:
                if shaft > 0.45 and y > 76:
                    c = 9 if dith(x, y, 1) else 1
                elif shaft > -0.10:
                    c = 1
                else:
                    c = 0
            else:
                c = 9 if dith(x, y, 2) else 1
            cv.px(x, y, c)

    # Distant forest curtain — dense vertical gnarled silhouettes across horizon depth (seam safe!)
    for dx_t in range(14, BG_W - 12, 14):
        tw = 2 + (dx_t * 3) % 4
        sw = ((dx_t * 7) % 5) - 2
        for y in range(20, 158):
            cx = dx_t + int(round(math.sin(y * 0.045 + dx_t) * (2.5 + abs(sw))))
            for ox in range(-tw // 2, tw // 2 + 1):
                c = 2 if (ox == -tw // 2 and 44 < y < 136 and (y % 4 == 0)) else (1 if abs(ox) < tw // 2 else 0)
                if cv.get(cx + ox, y) in (0, 9):
                    cv.px(cx + ox, y, c)

    # Far background gnarled slender dead trunks (dark silhouettes #0C0609/#170A0F)
    far_trunks = (20, 62, 108, 152, 198, 242, 290)
    for ti, tx in enumerate(far_trunks):
        phase = ti * 1.13
        amp = 6.0 + (ti % 3) * 2.5
        base_w = 4 + (ti % 2) * 2
        for y in range(0, 162):
            t = y / 162.0
            cx = tx + math.sin(t * math.pi * 2.0 + phase) * amp
            flare = int(round((max(0.0, t - 0.72) ** 1.7) * 28.0)) + int(round((max(0.0, 0.22 - t) ** 1.5) * 24.0))
            half = max(2, base_w // 2 + flare // 2)
            for dx in range(-half, half + 1):
                c = 2 if (dx == -half + 1 and y > 24 and y < 142 and (y % 3 != 0)) else (1 if abs(dx) < half else 0)
                cv.px(int(round(cx)) + dx, y, c)

    # Tangled diagonal root-briar arches wrapping across mid-depth
    for ri in range(6):
        x_start = (ri * 54 + 14) % BG_W
        x_end = x_start + rng.randint(58, 92)
        y_mid = rng.randint(46, 128)
        sag = rng.choice((-1, 1)) * rng.randint(10, 22)
        for s in range(0, 80):
            u = s / 79.0
            px = int(round(x_start + (x_end - x_start) * u))
            py = int(round(y_mid + sag * 4.0 * u * (1.0 - u) + math.sin(u * math.tau * 2.0 + ri) * 3.0))
            cv.px(px, py - 1, 1)
            cv.px(px, py, 2 if s % 4 != 0 else 13)
            cv.px(px, py + 1, 0)
            if s % 11 == 4:
                # Thorn nub
                cv.px(px, py - 2, 14 if (ri % 2 == 0) else 3)

    # Foreground suffocating giant dead root-trunks (periodic, asymmetric knots & buttresses!)
    fg_trunks = [
        (42, 11, 0.4, 8.0, 1),
        (134, 14, 1.9, -9.5, 2),
        (224, 12, 3.3, 7.5, 3),
        (304, 10, 5.1, -6.0, 4),
    ]
    for tx, bw, ph, amp, seed_i in fg_trunks:
        for y in range(0, 168):
            t = y / 168.0
            cx = tx + math.sin(t * math.tau + ph) * amp
            bot_flare = int(round((max(0.0, t - 0.68) ** 1.45) * 44.0))
            top_flare = int(round((max(0.0, 0.25 - t) ** 1.4) * 38.0))
            half = bw // 2 + (bot_flare + top_flare) // 2
            knot = 2 if (y % 29 in (11, 12, 13) and 40 < y < 130) else 0
            for dx in range(-(half + knot), half + knot + 1):
                edge = abs(dx) >= half + knot - 1
                bark_groove = math.sin(y * 0.24 + dx * 0.7 + ph)
                if edge:
                    c = 0
                elif dx < -half // 3:
                    # Subtle lit oxblood-bark rim with moss tufts
                    if bark_groove > 0.55 and (y % 5 != 0):
                        c = 4 if dx == -half + 2 else 3
                    elif bark_groove < -0.55:
                        c = 13
                    else:
                        c = 2
                    if dx == -half + 2 and (y + seed_i * 7) % 19 == 0 and 38 < y < 138:
                        glints.append((int(round(cx)) + dx, y))
                elif dx > half // 2:
                    c = 1 if bark_groove < 0.2 else 2
                else:
                    if bark_groove < -0.6:
                        c = 1
                    elif bark_groove > 0.62:
                        c = 13 if (y % 3 == 0) else 3
                    else:
                        c = 2
                # Deep hollow root arches parting at the bottom
                if y > 136 and abs(dx) < (y - 134) // 2:
                    continue
                cv.px(int(round(cx)) + dx, y, c)
        # Bracket fungi clusters (muted olive-bone #4D4730/#292619, non-human!)
        for fy, side in ((64 + seed_i * 7, -1), (98 + (seed_i % 2) * 14, 1)):
            cx = int(round(tx + math.sin((fy / 168.0) * math.tau + ph) * amp)) + side * (bw // 2 + 1)
            for k in range(3):
                fw = 5 - k
                for dx in range(fw):
                    xx = cx + side * dx
                    cv.px(xx, fy + k * 4, 14 if dx < fw - 1 else 13)
                    cv.px(xx, fy + k * 4 + 1, 13 if dx % 2 == 0 else 2)
                    cv.px(xx, fy + k * 4 + 2, 1)

    # Heavy overhanging dead root-canopy framing top (y=0..46)
    for x in range(BG_W):
        u = (x / BG_W) * math.tau
        edge = int(
            round(
                24.0
                + math.sin(u * 4.0) * 6.0
                + math.cos(u * 9.0 + 0.5) * 4.5
                + math.sin(u * 15.0) * 2.5
            )
        )
        for y in range(0, edge):
            if y < edge - 10:
                c = 0
            elif y < edge - 4:
                c = 1 if dith(x, y, 3) else 0
            else:
                c = 13 if ((x // 2) % 7 == 1) else (2 if dith(x, y, 2) else 1)
            cv.px(x, y, c)
        if x % 11 == 3:
            drop = rng.randint(6, 22)
            for dy in range(drop):
                cv.px(x, edge + dy, 13 if (dy % 3 == 0) else 1)
                if dy == drop - 2 and x % 33 == 3:
                    glints.append((x, edge + dy))

    # Gnarled undulating root floor & olive-loam banks (y=152..179)
    for x in range(BG_W):
        u = (x / BG_W) * math.tau
        fy = int(round(156.0 + math.sin(u * 5.0) * 3.0 + math.cos(u * 11.0) * 2.0))
        for y in range(fy, BG_H):
            if y == fy:
                c = 13 if ((x // 2) % 3 != 0) else 3
            elif y < fy + 5:
                c = 2 if y % 2 == 0 else 1
            else:
                c = 0 if y > 167 else 1
            cv.px(x, y, c)

    apply_bayer_fog(cv, 128, [(148, 2, 10), (138, 1, 9), (154, 1, 11)])
    place_sparse_glints(cv, glints, 18, rng)
    return cv


# ------------------------------------------------------------------ 3) ice_glacier_bg.png


def build_ice_glacier_bg() -> ExtCanvas:
    rng = random.Random(4303)
    cv = ExtCanvas(BG_W, BG_H, fill=0, wrap_x=True)
    glints: list[tuple[int, int]] = []

    # Deep cold obsidian-slate crevasse void gradient
    for y in range(BG_H):
        for x in range(BG_W):
            u = (x / BG_W) * math.tau
            ridge = math.sin(u * 3.0 + 0.5) * 0.45 + math.cos(u * 6.0 - 0.9) * 0.35 + math.sin(u * 10.0) * 0.2
            if y < 30 or y > 160:
                c = 0
            elif y < 66:
                c = 6 if ridge > 0.42 else (0 if y < 44 else 1)
            elif y < 126:
                if ridge > 0.56:
                    c = 10
                elif ridge > 0.22:
                    c = 9
                elif ridge > -0.10:
                    c = 1
                else:
                    c = 0
            else:
                c = 9 if dith(x, y, 1) else 0
            cv.px(x, y, c)

    # Faceted angular glacial rock-ice cliff buttresses (sharp sheer planes, zero corkscrew wobble!)
    def draw_ice_pillar(cx: int, w_top: int, w_mid: int, w_bot: int, lean: int, seed_i: int) -> None:
        # Build piecewise-linear faceted ledge profile for crisp jagged geology
        knots = [
            (0.0, 1.0),
            (0.18, 0.78 + (seed_i % 2) * 0.12),
            (0.36, 0.56),
            (0.55, 0.68 - (seed_i % 3) * 0.08),
            (0.76, 0.88),
            (1.0, 1.08),
        ]

        def width_at(t: float) -> float:
            for (t0, f0), (t1, f1) in zip(knots, knots[1:]):
                if t0 <= t <= t1:
                    u = (t - t0) / max(1e-4, t1 - t0)
                    base = w_top + (w_bot - w_top) * t
                    return base * (f0 + (f1 - f0) * u)
            return w_bot

        for y in range(0, BG_H):
            t = y / float(BG_H)
            hw = width_at(t)
            cx_y = cx + int(round((t - 0.5) * lean))
            # Sharp diagonal step shelves (blocky rock strata rather than sinusoidal ripples)
            shelf = ((y + seed_i * 11) // 17) % 3 - 1
            xl = cx_y - int(hw) + shelf * 2
            xr = cx_y + int(hw) - ((y + seed_i * 7) // 23) % 2 * 2
            span = max(1, xr - xl)
            for x in range(xl, xr + 1):
                lx = (x - xl) / float(span)
                plane = ((x + y // 2 + seed_i * 13) // 14) % 3
                if x == xl or x == xr:
                    c = 0
                elif lx < 0.12:
                    c = 11 if (plane != 0 and 16 < y < 156) else 10
                    if lx < 0.05 and plane == 2 and (y + seed_i * 5) % 19 == 0 and 28 < y < 148:
                        glints.append((x, y))
                elif lx < 0.34:
                    c = 10 if plane == 2 else (7 if plane == 1 else 6)
                elif lx < 0.62:
                    c = 6 if (plane == 0 and y % 3 == 0) else 1
                elif lx < 0.88:
                    c = 1 if plane == 1 else 0
                else:
                    c = 0
                # Angled crystalline fracture crack slashing through ice cliff
                if (y * 2 + x + seed_i * 31) % 67 == 0 and 0.06 < lx < 0.82:
                    c = 11 if (x % 2 == 0) else 10
                if y < 14 or y > 168:
                    c = 0
                cv.px(x, y, c)

    # Background deep glacial walls & monumental foreground flank buttresses (seam safe at x=0!)
    draw_ice_pillar(88, 28, 16, 32, 8, 1)
    draw_ice_pillar(234, 24, 14, 30, -6, 2)
    draw_ice_pillar(162, 18, 10, 22, 4, 4)
    draw_ice_pillar(0, 32, 20, 36, 0, 3)

    # Crisp angular hanging glacial icicle curtain descending from ceiling (away from wrap seam)
    for x in range(4, BG_W - 3, 5):
        u = (x / BG_W) * math.tau
        base_len = int(
            round(
                20.0
                + 18.0 * max(0.0, math.cos(u * 2.0))
                + 12.0 * abs(math.sin(u * 7.0 + 0.3))
                + rng.randint(-4, 9)
            )
        )
        # Occasional long razor icicle stalactite
        if x in (40, 120, 195, 280):
            base_len += 22
        hw_top = 2 + (1 if base_len > 36 else 0)
        for dy in range(base_len):
            t = dy / float(max(1, base_len - 1))
            hw = max(0, int(round(hw_top * (1.0 - t))))
            for dx in range(-hw, hw + 1):
                if dx == -hw and t < 0.8:
                    c = 11 if (dy % 2 == 0 or hw == 0) else 10
                elif dx == hw and hw > 0:
                    c = 0
                elif t < 0.35:
                    c = 6 if (dx == 0) else 9
                else:
                    c = 10 if (dx == 0) else 9
                cv.px(x + dx, dy, c)
        if base_len > 28:
            glints.append((x - (1 if hw_top >= 2 else 0), base_len // 2))
            glints.append((x, base_len - 2))

    # Jagged rising bottom ice-teeth ridge (floor crevasse framing)
    for x in range(BG_W):
        u = (x / BG_W) * math.tau
        h_ice = int(round(12.0 + math.sin(u * 6.0) * 4.0 + abs(math.cos(u * 13.0)) * 7.0))
        top = BG_H - h_ice
        for y in range(top, BG_H):
            if y == top:
                c = 11 if ((x // 2) % 3 != 0) else 10
            elif y < top + 3:
                c = 10
            elif y < top + 7:
                c = 9
            else:
                c = 0 if y > 172 else 9
            cv.px(x, y, c)
        if x % 31 == 8:
            glints.append((x, top))

    # Cold frost-verdigris mist creeping across lower crevasse chasm
    apply_bayer_fog(cv, 130, [(150, 2, 10), (140, 1, 9), (154, 1, 11)])
    place_sparse_glints(cv, glints, 24, rng)
    return cv


# ------------------------------------------------------------------ 4) blood_moon_sky_bg.png


def build_blood_moon_sky_bg() -> ExtCanvas:
    """Deep oxblood-crimson sky, looming veiled blood moon (#A63434), drifting clouds, black ruined parapets.

    Uses strictly <= 16 unique RGB colors (drops reserved #32423B so base 15 + #A63434 = 16).
    """
    rng = random.Random(4404)
    cv = ExtCanvas(BG_W, BG_H, fill=0, wrap_x=True)
    glints: list[tuple[int, int]] = []

    # 1) Deep oxblood-crimson overcast sky gradient (zenith pitch -> gloomy crimson horizon glow)
    for y in range(BG_H):
        t = y / 138.0
        for x in range(BG_W):
            if t < 0.16:
                c = 0
            elif t < 0.34:
                c = 1 if dith(x, y, int(round((t - 0.16) / 0.18 * 4))) else 0
            elif t < 0.56:
                c = 2 if dith(x, y, int(round((t - 0.34) / 0.22 * 4))) else 1
            elif t < 0.78:
                c = 3 if dith(x, y, int(round((t - 0.56) / 0.22 * 4))) else 2
            elif t < 0.94:
                c = 4 if dith(x, y, int(round((t - 0.78) / 0.16 * 3))) else 3
            else:
                c = 5 if dith(x, y, 2) else 4
            cv.px(x, y, c)

    # 2) Looming veiled Blood Moon + moody crimson atmospheric corona (strictly away from x=0 seam!)
    mx, my, mr = 186, 62, 28
    for y in range(my - 58, my + 59):
        if y < 0 or y >= 145:
            continue
        for x in range(mx - 58, mx + 59):
            dx = x - mx
            dy = y - my
            d = math.hypot(dx, dy)
            if d > 58:
                continue
            if d > mr:
                # Atmospheric 2x2 Bayer crimson corona glow
                f = 1.0 - (d - mr) / 30.0
                if f > 0.72 and dith(x, y, 3):
                    cv.px(x, y, 5)
                elif f > 0.44 and dith(x, y, 2):
                    cv.px(x, y, 4)
                elif f > 0.20 and dith(x, y, 1):
                    cv.px(x, y, 3)
            else:
                # Blood moon disc: fierce crimson #A63434 with darker bruised maria blotches
                maria = (
                    math.sin(dx * 0.19 + math.cos(dy * 0.14) * 1.4) * 0.45
                    + math.cos(dx * 0.11 - dy * 0.21 + 0.6) * 0.35
                    + math.sin((dx + dy) * 0.28) * 0.20
                )
                edge = d / mr
                if edge > 0.90:
                    c = 5 if dith(x, y, 3) else 4
                elif maria < -0.28:
                    c = 4 if (edge > 0.65 and dith(x, y, 2)) else 5
                elif maria < 0.08:
                    c = CRIMSON_IDX if dith(x, y, 2) else 5
                else:
                    c = CRIMSON_IDX
                cv.px(x, y, c)

    # 3) Long horizontal sweeping storm cloud decks slicing dramatically across the blood moon!
    cloud_decks = [
        (16, 8, 1.0, 0.3, 0, True),
        (36, 6, 2.0, 1.4, 1, True),
        (56, 7, 1.0, 2.2, 1, True),
        (74, 5, 2.0, 0.9, 1, False),
        (96, 9, 1.0, 3.8, 1, True),
        (114, 7, 2.0, 2.6, 2, True),
    ]
    for cy_base, max_h, freq, phase, col_base, full_span in cloud_decks:
        for x in range(BG_W):
            u = (x / BG_W) * math.tau
            wave_top = math.sin(u * freq + phase) * 2.0 + math.cos(u * (freq * 3.0) + phase) * 1.4
            wave_bot = math.cos(u * (freq * 2.0) - phase) * 1.8 + math.sin(u * 5.0 + phase) * 1.0
            density = 0.65 + 0.35 * math.sin(u * freq + phase * 0.7) if full_span else math.sin(u * 2.0 + phase)
            if density < 0.12:
                continue
            ht = max(1, int(round(max_h * min(1.0, density))))
            y_top = int(round(cy_base + wave_top - ht * 0.45))
            y_bot = int(round(cy_base + wave_bot + ht * 0.55))
            near_moon = math.hypot(x - mx, cy_base - my) < 56
            for yy in range(y_top, y_bot + 1):
                if yy < 0 or yy >= 138:
                    continue
                if yy == y_bot:
                    if near_moon:
                        c = CRIMSON_IDX if (abs(x - mx) < 28 and dith(x, yy, 2)) else 5
                    else:
                        c = 4 if dith(x, yy, 2) else 3
                elif yy == y_top:
                    if not dith(x, yy, 2):
                        continue
                    c = 2 if near_moon else 1
                elif yy == y_bot - 1:
                    c = 3 if (near_moon and dith(x, yy, 3)) else 2
                else:
                    c = 0 if (col_base == 0 and dith(x, yy, 3)) else 1
                # Subtle translucent Bayer feathering where cloud crosses the moon disc
                if near_moon and (yy in (y_top + 1, y_bot - 1)) and math.hypot(x - mx, yy - my) < mr and not dith(x, yy, 2):
                    continue
                cv.px(x, yy, c)

    # 4) Distant jagged obsidian mountain/ruin ridge line (y=118..145)
    for x in range(BG_W):
        u = (x / BG_W) * math.tau
        rh = int(
            round(
                130.0
                - 8.0 * abs(math.sin(u * 2.0 + 0.3))
                - 5.0 * abs(math.cos(u * 5.0 + 1.1))
                - (4 if (x % 37 in (0, 1, 2)) else 0)
            )
        )
        for y in range(rh, BG_H):
            if y == rh:
                c = 4 if abs(x - mx) < 54 else 3
            elif y < rh + 5:
                c = 2 if dith(x, y, 2) else 1
            else:
                c = 1 if y < 146 else 0
            cv.px(x, y, c)

    # 5) Foreground distant black ruined bunker parapet silhouettes + collapsed crenellations + rebar spires!
    # Keep profile identical periodically across x=0..319.
    parapet_heights: list[int] = [146] * BG_W
    # Ruined keep tower left, broken bridge gap, low crenellated wall, shattered arch right
    def set_seg(x0: int, x1: int, h_val: int) -> None:
        for xx in range(x0, x1):
            parapet_heights[xx % BG_W] = h_val

    # Crenellated wall base
    for xx in range(0, BG_W, 18):
        set_seg(xx, xx + 9, 140)
        set_seg(xx + 9, xx + 18, 147)
    # Left ruined buttress tower (periodic safe inside x=26..76)
    set_seg(26, 76, 128)
    set_seg(30, 42, 118)
    set_seg(52, 64, 122)
    set_seg(64, 72, 114)
    # Collapsed dipped parapet wall under the blood moon so moon dominates the sky!
    set_seg(142, 228, 152)
    set_seg(156, 166, 144)
    set_seg(206, 218, 143)
    # Right jagged bunker bastion (x=250..298)
    set_seg(250, 298, 132)
    set_seg(256, 268, 121)
    set_seg(276, 292, 124)

    for x in range(BG_W):
        py = parapet_heights[x]
        near_moon = abs(x - mx) < 76
        for y in range(py, BG_H):
            if y == py:
                c = 5 if (near_moon and x % 2 == 0) else 3
            elif y == py + 1:
                c = 2 if dith(x, y, 2) else 1
            elif y > 164:
                c = 0
            else:
                c = 0 if ((x + y) % 3 == 0 or y > 156) else 1
            cv.px(x, y, c)
    # Ruined jagged pointed Gothic/bunker arch breaches (never flat rectangles!) & bent rebar
    for wx, wy, ww, wh in ((44, 136, 9, 15), (266, 138, 11, 17)):
        for dy in range(wh):
            t = dy / float(max(1, wh))
            span = ww if dy >= 5 else max(2, int(round(ww * (dy / 5.0))))
            x_l = wx + (ww - span) // 2
            for dx in range(span):
                is_edge = dx == 0 or dx == span - 1 or dy == 0
                cv.px(x_l + dx, wy + dy, 4 if (is_edge and abs(wx - mx) < 96) else (3 if is_edge else 2))
            if dy > 5 and dy % 4 == 0:
                cv.px(wx + ww // 2, wy + dy, 1)  # shattered iron mullion bar
    for rx, ry0, ry1, tilt in ((33, 100, 119, -2), (68, 96, 115, 2), (259, 103, 122, -3), (288, 106, 125, 3)):
        cv.line(rx + tilt, ry0, rx, ry1, 1)
        cv.px(rx + tilt, ry0, 5)
        glints.append((rx + tilt, ry0 + 2))
    # One solitary sparse catchlight per prominent wet crenellation edge
    for gx in (35, 58, 160, 212, 281):
        glints.append((gx, parapet_heights[gx]))

    place_sparse_glints(cv, glints, 10, rng)
    return cv


# ------------------------------------------------------------------ 5) undertow_leech_sheet.png (5f x 64x48 @2x = 640x96)


def draw_lamprey_maw(cv: ExtCanvas, mx: int, my: int, rx: int, ry: int, open_amt: float) -> None:
    if open_amt <= 0.15:
        fill_ellipse(cv, mx, my, rx, ry, 7)
        fill_ellipse(cv, mx + 1, my, max(1, rx - 1), max(1, ry - 1), 1)
        return
    fill_ellipse(cv, mx, my, rx, ry, 8)
    fill_ellipse(cv, mx + 1, my, max(2, rx - 1), max(2, ry - 1), 5)
    fill_ellipse(cv, mx + 1, my, max(1, rx - 2), max(1, ry - 2), 0)
    # Needle-teeth ring (#4D4730)
    for a in range(0, 360, 40):
        rr = math.radians(a)
        tx = int(round(mx + math.cos(rr) * (rx - 0.5)))
        ty = int(round(my + math.sin(rr) * (ry - 0.5)))
        ix = int(round(mx + math.cos(rr) * max(1.0, rx - 2.4)))
        iy = int(round(my + math.sin(rr) * max(1.0, ry - 2.4)))
        cv.px(tx, ty, 14)
        cv.px(ix, iy, 14 if a % 80 == 0 else 15)


def build_undertow_leech_sheet() -> ExtCanvas:
    CW, CH, NF = 64, 48, 5
    sheet = ExtCanvas(CW * NF, CH, fill=-1)

    for fi in range(NF):
        cv = ExtCanvas(CW, CH, fill=-1)
        if fi == 0:
            # f0: submerged low lure
            pts = [(10, 43), (20, 41), (31, 40), (42, 42), (50, 42)]
            tapered_curve(cv, pts, 2, 3, 6)
            tapered_curve(cv, [(16, 40), (30, 39), (44, 40)], 1, 2, 10)
            # Small pale bioluminescent esca lure arching up
            cv.line(48, 40, 52, 33, 14)
            cv.line(52, 33, 55, 31, 11)
            disc(cv, 55, 31, 1, 15)
            # Waterline ripple ticks
            for rx in range(6, 58, 3):
                if rx % 9 != 0:
                    cv.px(rx, 44, 11 if rx % 6 == 0 else 10)
        elif fi == 1:
            # f1: lurk ripple — dorsal ridge & flared jaw crest breaking water
            pts = [(8, 44), (16, 40), (26, 33), (38, 33), (47, 36)]
            tapered_curve(cv, pts, 2, 5, 7)
            tapered_curve(cv, [(18, 38), (28, 31), (40, 31)], 1, 2, 11)
            # dorsal ribbed segments
            for sx, sy in ((22, 34), (29, 31), (36, 31), (42, 33)):
                cv.line(sx, sy, sx - 1, sy + 5, 1)
                cv.px(sx + 1, sy + 1, 8)
            draw_lamprey_maw(cv, 49, 35, 4, 4, 0.5)
            cv.line(44, 29, 51, 23, 14)
            disc(cv, 52, 22, 1, 12)
            # Stepping concentric water splash ticks
            for rx in range(5, 59):
                if (rx % 4 in (0, 1)) and rx not in (26, 27, 28, 29):
                    cv.px(rx, 43 + (rx % 2), 11 if rx % 8 == 0 else 10)
        elif fi == 2:
            # f2: vertical breach jaws wide
            pts = [(16, 44), (19, 36), (26, 26), (34, 17), (43, 15)]
            tapered_curve(cv, pts, 4, 7, 7)
            tapered_curve(cv, [(19, 41), (22, 33), (28, 22), (37, 13)], 2, 3, 8)
            tapered_curve(cv, [(22, 42), (26, 31), (33, 21), (40, 16)], 1, 2, 6)
            # Segmented rings
            for sx, sy in ((22, 36), (26, 29), (30, 23), (36, 17)):
                cv.line(sx - 3, sy - 2, sx + 4, sy + 3, 1)
                cv.px(sx - 2, sy - 3, 11)
            # Massive vertical gaping maw facing RIGHT-UP
            draw_lamprey_maw(cv, 47, 15, 7, 8, 1.0)
            # Lure flopping behind head
            cv.line(35, 11, 27, 5, 14)
            disc(cv, 26, 5, 1, 12)
            # Breach splash crown at bottom
            for sx, sy in ((11, 41), (13, 39), (10, 44), (24, 41), (27, 38), (29, 42), (33, 44)):
                cv.px(sx, sy, 12 if sy < 41 else 11)
        elif fi == 3:
            # f3: lunge snap horizontally RIGHT
            pts = [(6, 32), (16, 35), (28, 28), (40, 22), (50, 21)]
            tapered_curve(cv, pts, 2, 7, 7)
            tapered_curve(cv, [(16, 33), (29, 25), (41, 19)], 1, 2, 12)
            tapered_curve(cv, [(18, 37), (30, 31), (42, 26)], 1, 2, 6)
            for sx, sy in ((21, 32), (29, 26), (37, 22)):
                cv.line(sx, sy - 3, sx + 2, sy + 4, 1)
            # Snapping sharp jaws forward
            draw_lamprey_maw(cv, 54, 21, 6, 5, 0.9)
            # Forward snap kinetic spray streaks
            for lx, ly in ((59, 14), (60, 20), (58, 27), (10, 26), (14, 23)):
                cv.px(lx, ly, 12 if lx > 50 else 11)
            # Trailing tail lure whip
            cv.line(43, 16, 33, 11, 14)
            disc(cv, 32, 10, 1, 12)
        else:
            # f4: hurt recoil — twisted C-curl with dark seepage
            pts = [(22, 43), (14, 34), (16, 22), (26, 15), (35, 19)]
            tapered_curve(cv, pts, 3, 6, 6)
            tapered_curve(cv, [(17, 32), (18, 21), (27, 15)], 1, 2, 8)
            for sx, sy in ((18, 32), (18, 24), (24, 17)):
                cv.line(sx - 2, sy, sx + 3, sy + 2, 1)
            draw_lamprey_maw(cv, 38, 20, 5, 5, 0.8)
            # Seepage droplets
            for dx, dy in ((32, 29), (38, 33), (28, 35), (42, 28)):
                cv.px(dx, dy, 5)
            for dx, dy in ((44, 13), (47, 17), (11, 18)):
                cv.px(dx, dy, 14)

        add_outline(cv, 0)
        blit_cell(sheet, cv, fi, CW)
    return sheet


# ------------------------------------------------------------------ 6) briar_stalker_sheet.png (5f x 80x64 @2x = 800x128)


def build_briar_stalker_sheet() -> ExtCanvas:
    CW, CH, NF = 80, 64, 5
    sheet = ExtCanvas(CW * NF, CH, fill=-1)

    for fi in range(NF):
        cv = ExtCanvas(CW, CH, fill=-1)
        if fi == 0:
            # f0: root-mimic camouflage mound low on floor (y=36..60)
            fill_ellipse(cv, 38, 50, 22, 10, 13)
            fill_ellipse(cv, 36, 47, 17, 8, 2)
            fill_ellipse(cv, 33, 45, 10, 5, 3)
            # Twisted dead bark ridges & tucked mantis root-scythes
            tapered_curve(cv, [(14, 58), (20, 50), (30, 44), (38, 43)], 2, 1, 4)
            tapered_curve(cv, [(62, 58), (54, 48), (44, 42), (38, 41)], 2, 1, 13)
            tapered_curve(cv, [(26, 58), (34, 48), (46, 47), (56, 57)], 2, 1, 1)
            # Dead twig thorns sticking off top
            for tx, ty, dx, dy in ((28, 41, -3, -5), (37, 39, 1, -6), (47, 41, 4, -5), (53, 45, 5, -3)):
                cv.line(tx, ty, tx + dx, ty + dy, 14)
                cv.px(tx + dx, ty + dy, 15)
        elif fi == 1:
            # f1: uncoil thorn-limbs rising on 4 spidery roots
            # Back legs
            tapered_curve(cv, [(30, 38), (20, 42), (12, 59)], 2, 1, 1)
            tapered_curve(cv, [(44, 38), (54, 43), (62, 59)], 2, 1, 1)
            # Torso burl carapace
            fill_ellipse(cv, 36, 32, 13, 10, 2)
            fill_ellipse(cv, 34, 29, 9, 6, 3)
            fill_ellipse(cv, 39, 34, 6, 4, 5)  # exposed fibrous core fissure
            # Front legs
            tapered_curve(cv, [(28, 36), (18, 46), (17, 60)], 2, 1, 13)
            tapered_curve(cv, [(42, 36), (52, 48), (54, 60)], 2, 1, 13)
            # Twin scythe limbs flexing right
            tapered_curve(cv, [(45, 29), (56, 20), (63, 27), (60, 41)], 3, 1, 4)
            tapered_curve(cv, [(46, 31), (57, 23), (65, 32), (64, 46)], 2, 1, 14)
            # Asymmetric jagged blind crest head facing right
            fill_poly(cv, [(42, 22), (50, 19), (54, 25), (46, 29)], 13)
            cv.px(50, 23, 14)
            cv.px(48, 22, 1)
            # Dorsal root horns
            for sx, sy, ex, ey in ((26, 26, 21, 16), (33, 23, 30, 12), (40, 22, 41, 13)):
                tapered_curve(cv, [(sx, sy), (ex, ey)], 2, 0, 14)
        elif fi == 2:
            # f2: burrow root-snare slam + erupting spikes
            tapered_curve(cv, [(26, 42), (16, 47), (10, 60)], 2, 1, 1)
            tapered_curve(cv, [(40, 42), (48, 49), (52, 60)], 2, 1, 1)
            fill_ellipse(cv, 32, 36, 14, 9, 2)
            fill_ellipse(cv, 30, 33, 10, 6, 3)
            fill_ellipse(cv, 35, 37, 6, 4, 5)
            # Both scythe arms slammed STRAIGHT down into ground!
            tapered_curve(cv, [(41, 33), (52, 38), (54, 60)], 3, 2, 4)
            tapered_curve(cv, [(36, 35), (44, 45), (46, 60)], 2, 2, 14)
            # Erupting floor root-snare spikes bursting RIGHT
            for bx, bh in ((58, 12), (64, 18), (71, 15), (18, 9)):
                fill_poly(cv, [(bx - 3, 60), (bx, 60 - bh), (bx + 3, 60)], 13)
                cv.line(bx, 60 - bh, bx - 1, 60, 14)
                cv.px(bx, 60 - bh, 15)
            fill_poly(cv, [(39, 27), (47, 25), (50, 31), (42, 34)], 13)
        elif fi == 3:
            # f3: scythe rush forward RIGHT
            tapered_curve(cv, [(18, 36), (10, 46), (6, 60)], 2, 1, 1)
            tapered_curve(cv, [(29, 39), (22, 50), (20, 60)], 2, 1, 13)
            tapered_curve(cv, [(42, 39), (47, 48), (48, 60)], 2, 1, 13)
            fill_ellipse(cv, 31, 31, 15, 9, 2)
            fill_ellipse(cv, 29, 28, 11, 5, 3)
            fill_ellipse(cv, 36, 33, 6, 3, 5)
            # Giant forward twin scythe slash arc
            tapered_curve(cv, [(42, 28), (56, 17), (73, 22), (71, 39)], 3, 1, 4)
            tapered_curve(cv, [(43, 30), (57, 20), (74, 25), (72, 41)], 1, 0, 14)
            tapered_curve(cv, [(40, 33), (54, 30), (67, 36), (65, 49)], 2, 1, 13)
            # Motion lines
            for y_ln in (21, 27, 34):
                cv.line(6, y_ln, 15, y_ln, 14 if y_ln == 27 else 1)
            fill_poly(cv, [(42, 24), (51, 21), (54, 27), (45, 30)], 13)
            cv.px(50, 24, 15)
        else:
            # f4: hurt recoil
            tapered_curve(cv, [(26, 40), (16, 48), (11, 60)], 2, 1, 1)
            tapered_curve(cv, [(38, 42), (48, 49), (53, 60)], 2, 1, 13)
            fill_ellipse(cv, 28, 30, 12, 10, 2)
            fill_ellipse(cv, 25, 28, 8, 6, 5)
            tapered_curve(cv, [(35, 23), (45, 11), (56, 14)], 3, 1, 4)
            tapered_curve(cv, [(33, 27), (44, 18), (52, 23)], 2, 1, 14)
            for dx, dy in ((49, 32), (55, 27), (42, 39), (16, 18), (12, 24)):
                cv.px(dx, dy, 14 if dy < 25 else 5)
            fill_poly(cv, [(24, 18), (33, 15), (36, 22), (28, 25)], 13)

        add_outline(cv, 0)
        blit_cell(sheet, cv, fi, CW)
    return sheet


# ------------------------------------------------------------------ 7) rime_skater_sheet.png (5f x 64x48 @2x = 640x96)


def build_rime_skater_sheet() -> ExtCanvas:
    CW, CH, NF = 64, 48, 5
    sheet = ExtCanvas(CW * NF, CH, fill=-1)

    for fi in range(NF):
        cv = ExtCanvas(CW, CH, fill=-1)
        if fi == 0:
            # f0: crouched ice-pick carapace
            tapered_curve(cv, [(18, 33), (12, 42), (10, 44)], 2, 1, 11)
            tapered_curve(cv, [(28, 34), (24, 43), (30, 44)], 2, 1, 11)
            tapered_curve(cv, [(38, 32), (48, 39), (53, 44)], 2, 1, 12)
            # Carapace
            fill_poly(cv, [(14, 30), (22, 20), (36, 18), (46, 26), (40, 34), (20, 35)], 6)
            fill_poly(cv, [(18, 28), (24, 21), (36, 20), (42, 25), (34, 28)], 7)
            fill_poly(cv, [(22, 21), (34, 20), (40, 24), (28, 25)], 11)
            # Dorsal rime icicle spines
            for sx, sh in ((18, 6), (25, 9), (33, 7)):
                fill_poly(cv, [(sx - 2, 21), (sx, 21 - sh), (sx + 2, 21)], 12)
                cv.px(sx, 21 - sh, 15)
            # Twin curved ice-pick forelimbs facing right
            tapered_curve(cv, [(42, 27), (52, 24), (58, 30), (55, 37)], 2, 0, 12)
            cv.px(55, 37, 15)
        elif fi in (1, 2):
            # f1-f2: low frictionless glide
            bob = 0 if fi == 1 else 2
            rear_x = 6 if fi == 1 else 10
            tapered_curve(cv, [(20, 31 + bob), (rear_x + 4, 40), (rear_x, 44)], 2, 1, 11)
            tapered_curve(cv, [(30, 32 + bob), (28, 42), (38, 44)], 2, 1, 12)
            fill_poly(cv, [(10, 29 + bob), (20, 22 + bob), (39, 20 + bob), (50, 26 + bob), (42, 33 + bob), (16, 33 + bob)], 6)
            fill_poly(cv, [(15, 27 + bob), (23, 22 + bob), (39, 21 + bob), (46, 26 + bob), (34, 28 + bob)], 11)
            for sx, sh in ((16, 5), (25, 8), (34, 6)):
                fill_poly(cv, [(sx - 2, 22 + bob), (sx - 3, 22 + bob - sh), (sx + 2, 22 + bob)], 12)
                cv.px(sx - 3, 22 + bob - sh, 15)
            # Razor skate picks low forward
            tapered_curve(cv, [(44, 26 + bob), (55, 26 + bob), (60, 33 + bob)], 2, 0, 12)
            cv.px(60, 33 + bob, 15)
            # Frictionless frost wake trails behind skates
            for fx in range(2, 20, 4):
                cv.line(fx, 43, fx + 2, 43, 12 if fx > 8 else 11)
            cv.px(4, 38, 15 if fi == 1 else 11)
        elif fi == 3:
            # f3: frost spit crest
            tapered_curve(cv, [(16, 34), (10, 43), (8, 44)], 2, 1, 11)
            tapered_curve(cv, [(30, 35), (29, 43), (35, 44)], 2, 1, 12)
            fill_poly(cv, [(12, 31), (18, 18), (32, 14), (44, 22), (38, 33), (18, 35)], 6)
            fill_poly(cv, [(16, 29), (20, 19), (32, 16), (40, 22), (32, 27)], 11)
            for sx, sh in ((16, 7), (24, 10), (32, 8)):
                fill_poly(cv, [(sx - 2, 19), (sx, 19 - sh), (sx + 2, 19)], 12)
            # Open flared frost-vent jaws spraying icicle shards RIGHT
            fill_poly(cv, [(40, 19), (48, 14), (46, 24)], 12)
            fill_poly(cv, [(40, 25), (48, 28), (44, 32)], 11)
            fill_ellipse(cv, 42, 23, 3, 4, 0)
            for sy, sl in ((17, 13), (22, 17), (28, 12)):
                fill_poly(cv, [(48, sy), (48 + sl, sy + (sy - 22) // 2), (50, sy + 2)], 12)
                cv.px(48 + sl, sy + (sy - 22) // 2, 15)
        else:
            # f4: hurt recoil (keeps sleek insectoid ice-pick carapace rearing back, never a ball!)
            tapered_curve(cv, [(22, 34), (12, 42), (8, 44)], 2, 1, 11)
            tapered_curve(cv, [(34, 34), (40, 42), (46, 44)], 2, 1, 12)
            fill_poly(cv, [(12, 31), (18, 17), (32, 14), (44, 21), (39, 31), (20, 35)], 6)
            fill_poly(cv, [(16, 29), (21, 19), (32, 17), (40, 22), (31, 27)], 8)
            fill_poly(cv, [(20, 18), (31, 16), (38, 20), (26, 21)], 11)
            for sx, sh in ((18, 6), (25, 8), (32, 6)):
                fill_poly(cv, [(sx - 2, 18), (sx - 2, 18 - sh), (sx + 2, 18)], 12)
            # Recoiling twin ice-pick forelimbs thrown upward right
            tapered_curve(cv, [(39, 23), (48, 14), (55, 16)], 2, 0, 12)
            tapered_curve(cv, [(38, 28), (47, 24), (52, 29)], 1, 0, 11)
            for sx, sy in ((46, 10), (54, 22), (48, 34), (10, 14)):
                cv.rect(sx, sy, 2, 2, 12)
            cv.px(46, 10, 15)

        add_outline(cv, 0)
        blit_cell(sheet, cv, fi, CW)
    return sheet


# ------------------------------------------------------------------ 8) eclipse_wraith_sheet.png (5f x 80x64 @2x = 800x128, exempt #A63434!)


def build_eclipse_wraith_sheet() -> ExtCanvas:
    CW, CH, NF = 80, 64, 5
    sheet = ExtCanvas(CW * NF, CH, fill=-1)

    for fi in range(NF):
        cv = ExtCanvas(CW, CH, fill=-1)
        if fi in (0, 1):
            # f0-f1: jagged manta-owl hover (upbeat vs downbeat)
            up = fi == 0
            wy = -14 if up else 12
            # Tattered tail streamers waving behind left
            tapered_curve(cv, [(30, 32), (18, 36 + (2 if up else -2)), (8, 42)], 2, 0, 1)
            tapered_curve(cv, [(32, 35), (20, 44), (11, 50)], 1, 0, 6)
            # Sweeping manta-owl wings (broad jagged crest + readable leading-edge bone ridge)
            left_w = [(36, 30), (20, 24 + wy), (6, 20 + wy), (14, 31 + wy // 2), (26, 34)]
            right_w = [(42, 30), (58, 22 + wy), (74, 18 + wy), (66, 32 + wy // 2), (50, 36)]
            fill_poly(cv, left_w, 6)
            fill_poly(cv, right_w, 6)
            fill_poly(cv, [(36, 30), (22, 24 + wy), (14, 24 + wy), (26, 31)], 7)
            fill_poly(cv, [(42, 30), (56, 23 + wy), (66, 22 + wy), (51, 32)], 7)
            stroke_poly(cv, [(6, 20 + wy), (20, 24 + wy), (36, 30)], 8, closed=False, r=0)
            stroke_poly(cv, [(42, 30), (58, 22 + wy), (74, 18 + wy)], 8, closed=False, r=0)
            # Scalloped wing trailing tips
            for tx in (12, 20, 58, 66):
                cv.line(tx, 26 + wy // 2, tx - 2, 34 + wy // 2, 7)
            # Horned avian-manta core head facing right (non-human!)
            fill_ellipse(cv, 41, 31, 9, 6, 1)
            fill_ellipse(cv, 42, 30, 6, 4, 8)
            fill_poly(cv, [(46, 29), (53, 31), (46, 34)], 14)  # hooked beak
            fill_poly(cv, [(37, 25), (34, 18), (40, 24)], 8)
            fill_poly(cv, [(44, 25), (49, 17), (47, 25)], 8)
            cv.px(44, 29, CRIMSON_IDX)
        elif fi == 2:
            # f2: crimson #A63434 eclipse telegraph flare
            # Wide flared halo ring behind crest
            for a in range(0, 360, 8):
                rr = math.radians(a)
                rx = int(round(41 + math.cos(rr) * 18))
                ry = int(round(29 + math.sin(rr) * 18))
                cv.px(rx, ry, CRIMSON_IDX if a % 16 == 0 else 5)
                cv.px(int(round(41 + math.cos(rr) * 16)), int(round(29 + math.sin(rr) * 16)), 5)
            # Wide stretched manta wings
            fill_poly(cv, [(36, 31), (18, 12), (4, 16), (14, 34), (28, 37)], 6)
            fill_poly(cv, [(44, 31), (62, 12), (76, 16), (66, 34), (52, 37)], 6)
            fill_poly(cv, [(36, 31), (20, 15), (12, 22), (28, 34)], 5)
            fill_poly(cv, [(44, 31), (60, 15), (68, 22), (52, 34)], 5)
            # Inner glowing eclipse flare
            fill_ellipse(cv, 41, 30, 10, 8, 1)
            fill_ellipse(cv, 42, 30, 6, 5, CRIMSON_IDX)
            fill_ellipse(cv, 42, 30, 3, 3, 0)
            cv.px(43, 30, 15)
            fill_poly(cv, [(48, 28), (56, 31), (48, 35)], 14)
            # Radial telegraph rays
            for dx, dy in ((-22, -20), (22, -20), (-24, 16), (24, 16)):
                cv.line(41 + dx // 2, 29 + dy // 2, 41 + dx, 29 + dy, CRIMSON_IDX)
            tapered_curve(cv, [(35, 38), (24, 49), (16, 57)], 2, 0, 5)
        elif fi == 3:
            # f3: crescent dive-bomb plunging down-right
            fill_poly(cv, [(14, 12), (34, 24), (54, 40), (66, 50), (42, 46), (20, 32)], 6)
            fill_poly(cv, [(22, 16), (44, 30), (60, 44), (42, 42), (26, 28)], 7)
            # Sleek arrowhead hooked crest plunging to (66, 50)
            fill_poly(cv, [(56, 40), (70, 51), (54, 48)], 14)
            cv.px(60, 45, CRIMSON_IDX)
            # Twin crimson ember dive trails
            tapered_curve(cv, [(50, 34), (28, 18), (8, 8)], 1, 0, CRIMSON_IDX)
            tapered_curve(cv, [(40, 44), (18, 32), (6, 26)], 1, 0, 5)
            for sx, sy in ((22, 14), (14, 22), (30, 10)):
                cv.px(sx, sy, CRIMSON_IDX)
        else:
            # f4: hurt recoil (wings solidly joined to body core, asymmetrically crumpled!)
            fill_poly(cv, [(36, 32), (20, 14), (10, 26), (18, 40), (34, 38)], 6)
            fill_poly(cv, [(34, 31), (22, 19), (16, 28), (30, 35)], 7)
            fill_poly(cv, [(42, 30), (58, 12), (68, 26), (56, 38), (42, 36)], 6)
            fill_poly(cv, [(44, 30), (56, 17), (62, 27), (46, 34)], 7)
            stroke_poly(cv, [(10, 26), (20, 14), (36, 32), (58, 12), (68, 26)], 8, closed=False, r=0)
            fill_ellipse(cv, 39, 32, 10, 8, 1)
            fill_ellipse(cv, 38, 31, 7, 5, 5)
            fill_poly(cv, [(44, 27), (52, 25), (46, 32)], 14)
            for sx, sy in ((24, 15), (56, 42), (64, 36), (16, 46)):
                cv.rect(sx, sy, 2, 2, CRIMSON_IDX if sx > 40 else 5)

        add_outline(cv, 0)
        blit_cell(sheet, cv, fi, CW)
    return sheet


# ------------------------------------------------------------------ 9) sluice_matriarch_sheet.png (6f x 120x96 @2x = 1440x192)


def draw_barnacle(cv: ExtCanvas, bx: int, by: int, w: int, h: int) -> None:
    """Asymmetric cratered calcareous barnacle cone with dark ribbed grooves."""
    fill_poly(
        cv,
        [(bx - w, by), (bx - int(w * 0.72), by - int(h * 0.55)), (bx - max(1, w // 2 - 1), by - h), (bx + max(1, w // 2), by - h + 1), (bx + int(w * 0.78), by - int(h * 0.45)), (bx + w, by)],
        14,
    )
    fill_poly(
        cv,
        [(bx, by), (bx + max(1, w // 2), by - h + 1), (bx + int(w * 0.78), by - int(h * 0.45)), (bx + w, by)],
        13,
    )
    # Dark basal collar & ribbed vertical seams
    cv.line(bx - w, by, bx + w, by, 1)
    cv.line(bx - w // 2, by - 1, bx - w // 4, by - h + 2, 13)
    cv.line(bx + 1, by - 1, bx + 2, by - h + 2, 6)
    # Hollow apical crater rim
    cv.line(bx - max(1, w // 2 - 1), by - h, bx + max(1, w // 2), by - h + 1, 0)
    cv.px(bx - max(1, w // 2 - 1), by - h, 15)


def draw_matriarch_shell_plate(cv: ExtCanvas, cx: int, cy: int, rx: int, ry: int, lift: int, wide: bool = False) -> None:
    """Scalloped organic mollusk/leviathan carapace with overlapping plates, pores & wet dithering."""
    fill_ellipse(cv, cx, cy + lift, rx, ry, 6)
    # Overlapping curved dorsal armor tiers
    for ti, (ox, oy, sr_x, sr_y, col_body, col_rim) in enumerate((
        (-10 if not wide else -16, -6, int(rx * 0.68), int(ry * 0.68), 7, 11),
        (4, -2, int(rx * 0.62), int(ry * 0.62), 7, 8),
        (-6, 4, int(rx * 0.76), int(ry * 0.46), 6, 12),
    )):
        fill_ellipse(cv, cx + ox, cy + oy + lift, sr_x, sr_y, col_body, dither_lv=4)
        # Dithered organic bump texture
        for y in range(max(0, cy + oy + lift - sr_y), min(cv.h, cy + oy + lift + sr_y)):
            for x in range(max(0, cx + ox - sr_x), min(cv.w, cx + ox + sr_x)):
                dx = (x - (cx + ox)) / float(max(1, sr_x))
                dy = (y - (cy + oy + lift)) / float(max(1, sr_y))
                d2 = dx * dx + dy * dy
                if 0.65 <= d2 <= 0.96 and dy < -0.15:
                    cv.px(x, y, col_rim if dith(x, y, 3) else col_body)
                elif d2 < 0.55 and (x + y * 3) % 11 == 0 and dith(x, y, 2):
                    cv.px(x, y, 1)
    # Dark armor plate fissure cracks
    tapered_curve(cv, [(cx - rx + 6, cy + lift), (cx - rx // 3, cy - ry // 3 + lift), (cx + rx // 4, cy - ry // 4 + lift)], 1, 0, 1)
    tapered_curve(cv, [(cx - rx + 10, cy + ry // 3 + lift), (cx, cy + ry // 6 + lift), (cx + rx // 3, cy + lift)], 1, 0, 0)
    # Iridescent wet cold-verdigris slime rim
    for dx in range(-rx + 12, rx - 14):
        yy = cy + lift - int(round(ry * math.sqrt(max(0.0, 1.0 - (dx / float(rx)) ** 2))))
        if dx % 3 != 0:
            cv.px(cx + dx, yy + 2, 12 if dx % 5 == 0 else 11)
        if dx % 17 == 4:
            cv.px(cx + dx, yy + 3, 15)


def build_sluice_matriarch_sheet() -> ExtCanvas:
    CW, CH, NF = 120, 96, 6
    sheet = ExtCanvas(CW * NF, CH, fill=-1)

    for fi in range(NF):
        cv = ExtCanvas(CW, CH, fill=-1)
        if fi in (0, 1):
            # f0-f1: barnacle-crusted leviathan maw pulse-stalk (organic curved carapace + draped mantle!)
            lift = 0 if fi == 0 else -4
            # Undulating creeping mantle skirt & dripping siphons along bottom
            for sx, sw, sd in ((12, 10, 0), (26, 12, 3), (42, 14, -2), (60, 12, 2), (78, 14, -1), (94, 10, 2)):
                phase = sd if fi == 0 else -sd
                fill_poly(cv, [(sx, 72 + lift), (sx + sw, 72 + lift), (sx + sw - 2 + phase, 93), (sx - 2 + phase, 92)], 6 if sx % 4 else 13)
                tapered_curve(cv, [(sx + sw // 2, 74 + lift), (sx + sw // 2 + phase, 93)], 1, 0, 11)
            draw_matriarch_shell_plate(cv, 54, 58, 44, 30, lift)
            # Irregular barnacle crust cluster (asymmetric natural growth!)
            draw_barnacle(cv, 28, 42 + lift, 5, 9)
            draw_barnacle(cv, 37, 34 + lift, 7, 13)
            draw_barnacle(cv, 46, 30 + lift, 5, 10)
            draw_barnacle(cv, 55, 31 + lift, 8, 15)
            draw_barnacle(cv, 67, 34 + lift, 6, 11)
            draw_barnacle(cv, 76, 40 + lift, 4, 8)
            draw_barnacle(cv, 20, 56 + lift, 4, 7)
            # Deep cavernous crushing jaw tucked into front curve
            gape = 9 if fi == 0 else 12
            fill_ellipse(cv, 84, 60 + lift, 20, gape + 3, 8)
            fill_ellipse(cv, 85, 60 + lift, 18, gape, 5)
            fill_ellipse(cv, 86, 60 + lift, 14, max(4, gape - 4), 0)
            # Jagged staggered teeth + dripping mucus strand across jaws
            for i, tx in enumerate(range(74, 99, 4)):
                tlen = 4 if i % 2 == 0 else 6
                cv.line(tx, 52 + lift, tx + 1, 52 + lift + tlen, 14)
                cv.line(tx + 1, 68 + lift, tx, 68 + lift - tlen, 14)
            cv.line(83, 55 + lift, 84, 65 + lift, 11)
            # Asymmetric sensory pit cluster (no face pareidolia!)
            for px, py, pr in ((46, 46, 2), (59, 42, 1), (36, 54, 1), (63, 49, 2)):
                disc(cv, px, py + lift, pr, 0)
                cv.px(px - 1, py + lift - 1, 14)
        elif fi == 2:
            # f2: telegraph swell — bloated towering siphon eruption posture
            for sx, sw in ((14, 12), (32, 14), (54, 14), (76, 12), (92, 10)):
                fill_poly(cv, [(sx, 68), (sx + sw, 68), (sx + sw - 2, 93), (sx, 93)], 13 if sx % 3 == 0 else 6)
            draw_matriarch_shell_plate(cv, 54, 52, 46, 36, 0)
            draw_barnacle(cv, 32, 28, 6, 11)
            draw_barnacle(cv, 44, 21, 8, 15)
            draw_barnacle(cv, 58, 20, 9, 16)
            draw_barnacle(cv, 72, 26, 6, 12)
            # Pulsing pressurized bile sacs bulging between armor plates!
            for gx, gy, gr in ((38, 46, 5), (56, 38, 6), (72, 46, 5), (26, 62, 4)):
                fill_ellipse(cv, gx, gy, gr, gr - 1, 13)
                fill_ellipse(cv, gx - 1, gy - 1, max(2, gr - 2), max(1, gr - 3), 14)
                cv.px(gx - 1, gy - 2, 15)
            fill_ellipse(cv, 88, 60, 17, 11, 5)
            fill_ellipse(cv, 89, 60, 14, 7, 13)
            for tx in range(77, 100, 4):
                cv.line(tx, 53, tx, 57, 14)
                cv.line(tx, 67, tx, 63, 14)
        elif fi == 3:
            # f3: caustic volley gape — huge split jaws firing olive-bile torrent!
            for sx, sw in ((10, 12), (26, 14), (48, 14), (68, 12)):
                fill_poly(cv, [(sx, 72), (sx + sw, 72), (sx + sw - 4, 93), (sx - 2, 93)], 6)
            draw_matriarch_shell_plate(cv, 48, 56, 38, 30, 0)
            draw_barnacle(cv, 28, 34, 6, 11)
            draw_barnacle(cv, 42, 27, 8, 14)
            draw_barnacle(cv, 58, 30, 6, 11)
            # Gaping upper & lower jagged mandibles
            fill_poly(cv, [(68, 38), (104, 24), (100, 42), (76, 50)], 8)
            fill_poly(cv, [(68, 72), (106, 82), (96, 91), (66, 84)], 8)
            fill_ellipse(cv, 84, 58, 20, 18, 5)
            fill_ellipse(cv, 84, 58, 15, 14, 0)
            for i, tx in enumerate(range(74, 101, 4)):
                cv.line(tx, 39, tx - 1, 47 + (i % 2) * 2, 14)
                cv.line(tx, 77, tx - 1, 69 - (i % 2) * 2, 14)
            # Thick pressurized olive-bile volley blasting RIGHT
            tapered_curve(cv, [(82, 56), (100, 52), (116, 44)], 4, 2, 13)
            tapered_curve(cv, [(82, 60), (102, 62), (117, 68)], 4, 2, 14)
            for gx, gy, gr in ((112, 36, 3), (115, 55, 2), (108, 78, 3), (96, 50, 2)):
                disc(cv, gx, gy, gr, 14)
                cv.px(gx - 1, gy - 1, 15)
        elif fi == 4:
            # f4: tide-slam flatten — violently smashed wide with surging dark wave crests
            draw_matriarch_shell_plate(cv, 60, 74, 52, 20, 0, wide=True)
            draw_barnacle(cv, 32, 60, 6, 10)
            draw_barnacle(cv, 54, 56, 8, 12)
            draw_barnacle(cv, 78, 59, 7, 10)
            draw_barnacle(cv, 92, 64, 5, 8)
            fill_ellipse(cv, 84, 79, 20, 6, 5)
            fill_ellipse(cv, 84, 79, 15, 3, 0)
            # Dramatic jagged splash crowns bursting left & right
            fill_poly(cv, [(2, 92), (4, 62), (12, 46), (16, 66), (20, 58), (18, 84)], 11)
            fill_poly(cv, [(118, 92), (116, 58), (106, 44), (102, 66), (98, 56), (100, 86)], 12)
            for sx, sy in ((8, 40), (18, 36), (104, 38), (112, 32), (24, 48), (94, 44)):
                disc(cv, sx, sy, 2, 12)
                cv.px(sx, sy - 1, 15)
        else:
            # f5: hurt/collapse — split carapace leaking oxblood fissures + flying barnacle shards
            draw_matriarch_shell_plate(cv, 56, 68, 42, 26, 0)
            tapered_curve(cv, [(38, 44), (56, 62), (68, 84)], 5, 2, 5)
            tapered_curve(cv, [(42, 46), (58, 63), (67, 81)], 2, 1, 0)
            draw_barnacle(cv, 26, 56, 6, 9)
            draw_barnacle(cv, 74, 48, 5, 8)
            for sx, sy in ((48, 22), (64, 28), (82, 20), (96, 38)):
                fill_poly(cv, [(sx, sy), (sx + 5, sy - 4), (sx + 6, sy + 2)], 14)
                cv.px(sx + 4, sy - 3, 15)
            fill_ellipse(cv, 84, 80, 17, 7, 5)
            fill_ellipse(cv, 84, 81, 13, 4, 0)
            for dx, dy in ((48, 72), (56, 80), (66, 88)):
                cv.px(dx, dy, 5)

        add_outline(cv, 0)
        blit_cell(sheet, cv, fi, CW)
    return sheet


# ------------------------------------------------------------------ 10-12) Hollow Shoebill (Balaeniceps rex) Boss!


def draw_shoebill_head(
    cv: ExtCanvas,
    hx: int,
    hy: int,
    angle_deg: float = 0.0,
    jaw_open: float = 0.0,
    scream_inflate: bool = False,
    telegraph_red: bool = False,
) -> None:
    """Draws the iconic prehistoric Balaeniceps rex head: massive clog-bill + hooked nail + fierce brow + crest tuft!

    Facing RIGHT (+X) rotated by angle_deg (positive = pitched downward).
    """
    rad = math.radians(angle_deg)
    ca, sa = math.cos(rad), math.sin(rad)

    def rot(lx: float, ly: float) -> tuple[float, float]:
        return (hx + lx * ca - ly * sa, hy + lx * sa + ly * ca)

    # Inflated gular throat sac during supersonic scream (f3)
    if scream_inflate:
        gx, gy = rot(4, 10)
        fill_ellipse(cv, gx, gy, 11, 8, 8)
        fill_ellipse(cv, gx + 1, gy + 1, 8, 6, 5)
        for dx_t in (-4, 0, 4):
            tx, ty = rot(4 + dx_t, 14)
            cv.px(int(round(tx)), int(round(ty)), CRIMSON_IDX)

    # Skull dome (cold slate-verdigris/plum plumage)
    fill_poly(
        cv,
        [rot(-9, -6), rot(-2, -10), rot(6, -9), rot(10, -3), rot(7, 6), rot(-5, 8), rot(-10, 2)],
        7,
    )
    fill_poly(cv, [rot(-6, -8), rot(4, -8), rot(8, -3), rot(2, 1), rot(-6, -2)], 11)
    fill_poly(cv, [rot(-3, -8), rot(5, -7), rot(6, -4), rot(-2, -4)], 12)

    # Iconic occipital spiky crest tuft shooting off back of crown
    tapered_curve(cv, [rot(-7, -7), rot(-14, -12), rot(-18, -11)], 2, 0, 7)
    tapered_curve(cv, [rot(-8, -5), rot(-15, -7), rot(-19, -5)], 1, 0, 12)

    # Lower jaw / mandible (drops wide open when jaw_open > 0)
    j_ang = jaw_open * 34.0
    jr = math.radians(angle_deg + j_ang)
    jca, jsa = math.cos(jr), math.sin(jr)

    def jrot(lx: float, ly: float) -> tuple[float, float]:
        return (hx + lx * jca - ly * jsa, hy + lx * jsa + ly * jca)

    if jaw_open > 0.15:
        # Raw dark oxblood/crimson gaping throat interior between bills!
        fill_poly(cv, [rot(7, 1), rot(25, 3), jrot(24, 4), jrot(6, 5)], CRIMSON_IDX if telegraph_red else 5)
        fill_poly(cv, [rot(8, 2), rot(16, 3), jrot(14, 4), jrot(7, 4)], 0)
    fill_poly(cv, [jrot(5, 3), jrot(27, 4), jrot(24, 7), jrot(4, 7)], 13)
    fill_poly(cv, [jrot(6, 4), jrot(25, 5), jrot(22, 6), jrot(6, 6)], 6)

    # MASSIVE iconic clog-shaped upper bill (bulbous arched saddle + sharp downward hooked nail!)
    bill_upper = [
        rot(6, -6),
        rot(14, -7),
        rot(23, -5),
        rot(30, -1),
        rot(32, 4),   # bulbous clog tip
        rot(29, 9),   # lethal curved nail hook pointing down!
        rot(27, 5),
        rot(22, 4),
        rot(13, 4),
        rot(6, 4),
    ]
    fill_poly(cv, bill_upper, 14)
    # Dark keel & lower clog shadow + mottled bone plates
    fill_poly(cv, [rot(8, 1), rot(26, 2), rot(29, 8), rot(26, 5), rot(7, 4)], 13)
    fill_poly(cv, [rot(10, -5), rot(21, -4), rot(26, -1), rot(14, -1)], 8)
    # Crisp nostril slit & mottled olive-plum blotches across the giant clog bill
    for lx, ly in ((11, -3), (17, -2), (23, 0), (19, 2), (26, 2)):
        px, py = rot(lx, ly)
        cv.px(int(round(px)), int(round(py)), 6 if lx < 14 else 13)
    # Razor hooked nail highlight
    tx, ty = rot(30, 3)
    cv.px(int(round(tx)), int(round(ty)), 15)
    nx, ny = rot(29, 8)
    cv.px(int(round(nx)), int(round(ny)), 0)

    # Heavy overhanging fierce prehistoric brow ridge + cold sunken eye
    bx0, by0 = rot(0, -4)
    bx1, by1 = rot(7, -2)
    thick_line(cv, bx0, by0, bx1, by1, 1, 1)
    ex, ey = rot(3.5, -1.5)
    disc(cv, int(round(ex)), int(round(ey)), 2, 0)
    cv.px(int(round(ex + ca)), int(round(ey + sa)), CRIMSON_IDX if telegraph_red else 15)
    if telegraph_red:
        cv.px(int(round(ex + 2 * ca)), int(round(ey + 2 * sa)), CRIMSON_IDX)


def draw_wing_feathers(
    cv: ExtCanvas,
    shoulder: tuple[float, float],
    elbow: tuple[float, float],
    wrist: tuple[float, float],
    tip: tuple[float, float],
    trailing_depth: float,
    feather_count: int = 7,
    is_far: bool = False,
    red_tips: bool = False,
    severed: bool = False,
) -> None:
    """Draws layered prehistoric Shoebill wing with covert tiers & splayed primary flight feathers."""
    base_col = 6 if is_far else 7
    mid_col = 1 if is_far else 11
    hi_col = 7 if is_far else 12
    tip_col = 6 if is_far else 14

    if severed:
        # Shattered humeral wing stump with exposed jagged bone splinter & torn tendons
        tapered_curve(cv, [shoulder, elbow], 6, 4, 7)
        tapered_curve(cv, [shoulder, elbow], 3, 2, 11)
        ex, ey = elbow
        fill_poly(cv, [(ex - 2, ey - 3), (ex + 5, ey + 2), (ex + 1, ey + 5), (ex - 4, ey + 1)], 5)
        # Splintered pale bone shard
        fill_poly(cv, [(ex + 1, ey - 2), (ex + 8, ey + 1), (ex + 2, ey + 2)], 14)
        cv.px(int(round(ex + 7)), int(round(ey + 1)), 15)
        return

    # Outer leading edge sweep polygon (patagium/coverts)
    dx_t = tip[0] - shoulder[0]
    dy_t = tip[1] - shoulder[1]
    ln = max(1.0, math.hypot(dx_t, dy_t))
    # Normal pointing roughly downward/trailing
    nx, ny = -dy_t / ln, dx_t / ln
    if ny < 0 and abs(dx_t) > abs(dy_t) * 0.5:
        nx, ny = -nx, -ny

    covert_pts = [
        shoulder,
        elbow,
        wrist,
        tip,
        (wrist[0] + nx * trailing_depth * 0.72, wrist[1] + ny * trailing_depth * 0.72),
        (elbow[0] + nx * trailing_depth * 0.90, elbow[1] + ny * trailing_depth * 0.90),
        (shoulder[0] + nx * trailing_depth * 0.78, shoulder[1] + ny * trailing_depth * 0.78),
    ]
    fill_poly(cv, covert_pts, base_col)
    # Upper covert tier sheen
    hi_pts = [
        shoulder,
        elbow,
        wrist,
        (wrist[0] + nx * trailing_depth * 0.36, wrist[1] + ny * trailing_depth * 0.36),
        (elbow[0] + nx * trailing_depth * 0.42, elbow[1] + ny * trailing_depth * 0.42),
    ]
    fill_poly(cv, hi_pts, mid_col)
    stroke_poly(cv, [shoulder, elbow, wrist, tip], hi_col, closed=False, r=1)

    # Individual overlapping curved primary & secondary flight feathers fanning smoothly off trailing edge!
    for i in range(feather_count):
        u = i / float(max(1, feather_count - 1))
        if u < 0.5:
            lu = u * 2.0
            bx = elbow[0] + (wrist[0] - elbow[0]) * lu
            by = elbow[1] + (wrist[1] - elbow[1]) * lu
        else:
            lu = (u - 0.5) * 2.0
            bx = wrist[0] + (tip[0] - wrist[0]) * lu
            by = wrist[1] + (tip[1] - wrist[1]) * lu
        f_len = trailing_depth * (0.72 + 0.42 * math.sin(u * math.pi * 0.85))
        fan = (u - 0.42) * 0.48
        fx = bx + (nx * math.cos(fan) - ny * math.sin(fan)) * f_len
        fy = by + (nx * math.sin(fan) + ny * math.cos(fan)) * f_len
        mx = (bx + fx) * 0.5 + (nx * 1.5)
        my = (by + fy) * 0.5 + (ny * 1.5)
        tapered_curve(cv, [(bx, by), (mx, my), (fx, fy)], 3 if not is_far else 2, 1, base_col)
        if not is_far:
            cv.line(int(round(bx)), int(round(by)), int(round(mx)), int(round(my)), mid_col)
        if red_tips and i >= 2:
            cv.line(int(round(bx + (fx - bx) * 0.65)), int(round(by + (fy - by) * 0.65)), int(round(fx)), int(round(fy)), CRIMSON_IDX)
        elif not is_far and i % 2 == 0:
            cv.px(int(round(fx)), int(round(fy)), tip_col)


def draw_shoebill_leg(
    cv: ExtCanvas,
    hip: tuple[float, float],
    knee: tuple[float, float],
    ankle: tuple[float, float],
    spread: float = 1.0,
    is_far: bool = False,
) -> None:
    col = 6 if is_far else 13
    hi = 7 if is_far else 14
    tapered_curve(cv, [hip, knee], 3, 2, col)
    tapered_curve(cv, [knee, ankle], 2, 1, col)
    cv.line(int(round(knee[0])), int(round(knee[1])), int(round(ankle[0])), int(round(ankle[1])), hi)
    ax, ay = ankle
    # Three sharp splayed wading-raptor talons + rear hallux claw
    for tx, ty in ((ax + 9 * spread, ay + 4), (ax + 11 * spread, ay + 1), (ax + 5 * spread, ay + 6), (ax - 6, ay + 4)):
        tapered_curve(cv, [(ax, ay), (tx, ty)], 1, 0, col)
        cv.px(int(round(tx)), int(round(ty)), 0)


def draw_shoebill_torso_and_neck(
    cv: ExtCanvas,
    pelvis: tuple[float, float],
    chest: tuple[float, float],
    neck_mid: tuple[float, float],
    head_base: tuple[float, float],
    body_rx: float = 17.0,
    body_ry: float = 12.0,
) -> None:
    cx = (pelvis[0] + chest[0]) * 0.5
    cy = (pelvis[1] + chest[1]) * 0.5
    # Short wedge tail behind pelvis
    fill_poly(
        cv,
        [
            (pelvis[0] - 4, pelvis[1] - 4),
            (pelvis[0] - 18, pelvis[1] + 5),
            (pelvis[0] - 14, pelvis[1] + 10),
            (pelvis[0] + 2, pelvis[1] + 6),
        ],
        6,
    )
    fill_ellipse(cv, cx, cy, body_rx, body_ry, 7)
    fill_ellipse(cv, cx + 2, cy - 3, body_rx * 0.78, body_ry * 0.68, 11, dither_lv=3)
    fill_ellipse(cv, cx + 3, cy - 5, body_rx * 0.50, body_ry * 0.42, 12, dither_lv=2)
    # Feather shingle texture notches (tactile plumage like phase0 study!)
    for off_x, off_y in ((-10, -2), (-4, 2), (2, -3), (6, 3), (-2, -5), (10, -1)):
        cv.line(int(cx + off_x), int(cy + off_y), int(cx + off_x - 3), int(cy + off_y + 3), 6)
        cv.px(int(cx + off_x + 1), int(cy + off_y), 8)
    # Muscular S-curved thick avian neck
    tapered_curve(cv, [chest, neck_mid, head_base], 7, 5, 7)
    tapered_curve(cv, [(chest[0] + 1, chest[1] - 2), (neck_mid[0] + 1, neck_mid[1] - 1), (head_base[0], head_base[1] - 2)], 4, 3, 11)


def draw_broken_dragging_wing(cv: ExtCanvas, shoulder: tuple[float, float], elbow: tuple[float, float], droop_tip: tuple[float, float]) -> None:
    """Renders the snapped/wetly-hanging left wing with unmistakable splayed jagged primaries (never a stick/boot!)."""
    # Short shattered humeral wing stump sloping outward-back from shoulder
    tapered_curve(cv, [shoulder, elbow], 5, 4, 7)
    tapered_curve(cv, [shoulder, (elbow[0] - 1, elbow[1] - 2)], 2, 2, 11)
    ex, ey = elbow
    # Torn joint mass + protruding splintered olive-bone humerus shard
    fill_ellipse(cv, ex, ey, 5, 4, 5)
    fill_poly(cv, [(ex - 1, ey - 3), (ex + 7, ey - 6), (ex + 3, ey + 1)], 14)
    cv.px(int(round(ex + 6)), int(round(ey - 6)), 15)
    # Bent drooping shattered forearm swinging BACKWARD behind the legs so legs read crystal-clear!
    wrist = (ex - 13, ey + 12)
    tip = (droop_tip[0] - 6, droop_tip[1])
    fill_poly(
        cv,
        [elbow, wrist, tip, (tip[0] + 10, tip[1] - 3), (wrist[0] + 14, wrist[1] + 5), (ex + 4, ey + 8)],
        7,
    )
    fill_poly(
        cv,
        [elbow, wrist, (wrist[0] + 7, wrist[1] - 1), (ex + 2, ey + 2)],
        11,
    )
    # Unmistakable fanned jagged drooping primary feathers hanging limp off the bent wrist!
    for i in range(6):
        u = i / 5.0
        bx = wrist[0] + (tip[0] - wrist[0]) * u + 2
        by = wrist[1] + (tip[1] - wrist[1]) * u
        fx = bx - 9 + i * 3
        fy = min(136, by + 13 - i * 1.4)
        tapered_curve(cv, [(bx, by), (fx, fy)], 2, 0, 6 if i % 2 else 7)
        if i in (0, 2, 4):
            cv.px(int(round(fx)), int(round(fy)), 12)
    # Wet coagulated droplets along the torn elbow
    for dx, dy in ((ex + 1, ey + 6), (ex - 2, ey + 10), (ex + 3, ey + 9)):
        cv.px(int(round(dx)), int(round(dy)), 5)


def draw_bunker_concrete_slab(cv: ExtCanvas, cx: int, cy: int, tilt: float = 0.0) -> None:
    """Massive jagged underground bunker concrete rubble slab with bent iron rebar (Demolisher throw!)."""
    ca, sa = math.cos(tilt), math.sin(tilt)

    def rpt(lx: float, ly: float) -> tuple[float, float]:
        return (cx + lx * ca - ly * sa, cy + lx * sa + ly * ca)

    poly = [rpt(-18, -11), rpt(-6, -15), rpt(14, -12), rpt(21, -2), rpt(15, 11), rpt(-11, 13), rpt(-20, 3)]
    fill_poly(cv, poly, 7)
    fill_poly(cv, [rpt(-15, -9), rpt(-4, -12), rpt(12, -9), rpt(10, -2), rpt(-10, 0)], 8)
    fill_poly(cv, [rpt(-10, -9), rpt(4, -10), rpt(8, -5), rpt(-8, -4)], 14)
    # Cracks across concrete face
    stroke_poly(cv, [rpt(-8, -2), rpt(-2, 4), rpt(6, 2)], 0)
    stroke_poly(cv, [rpt(6, 2), rpt(11, 8)], 0)
    # Bent rusted iron rebar rods protruding out
    for (ax, ay), (bx, by) in (
        ((-18, -6), (-26, -12)),
        ((17, -6), (27, -14)),
        ((16, 4), (24, 9)),
    ):
        thick_line(cv, *rpt(ax, ay), *rpt(bx, by), 0, 1)
        px, py = rpt(bx, by)
        cv.px(int(round(px)), int(round(py)), 15)


def build_shoebill_phase1_sheet() -> ExtCanvas:
    CW, CH, NF = 140, 140, 8
    sheet = ExtCanvas(CW * NF, CH, fill=-1)

    for fi in range(NF):
        cv = ExtCanvas(CW, CH, fill=-1)
        if fi == 0:
            # f0: wide-wing hover UP
            draw_wing_feathers(cv, (66, 62), (48, 36), (24, 24), (8, 18), 22.0, 7, is_far=True)
            draw_shoebill_leg(cv, (62, 82), (56, 102), (54, 118), 0.9, is_far=True)
            draw_shoebill_torso_and_neck(cv, (54, 78), (74, 68), (82, 54), (88, 44))
            draw_shoebill_leg(cv, (68, 84), (66, 104), (68, 121), 1.0, is_far=False)
            draw_wing_feathers(cv, (68, 66), (82, 34), (104, 18), (126, 12), 20.0, 7, is_far=False)
            draw_shoebill_head(cv, 92, 42, angle_deg=18.0)
        elif fi == 1:
            # f1: wide-wing hover DOWN
            draw_wing_feathers(cv, (64, 58), (44, 78), (22, 92), (8, 98), 18.0, 7, is_far=True)
            draw_shoebill_leg(cv, (60, 76), (52, 96), (50, 113), 0.9, is_far=True)
            draw_shoebill_torso_and_neck(cv, (52, 72), (72, 62), (80, 50), (88, 40))
            draw_shoebill_leg(cv, (68, 78), (64, 98), (66, 116), 1.0, is_far=False)
            draw_wing_feathers(cv, (68, 62), (86, 84), (110, 96), (128, 100), 19.0, 7, is_far=False)
            draw_shoebill_head(cv, 92, 38, angle_deg=16.0)
        elif fi == 2:
            # f2: wing-flare quill telegraph (barbed #A63434-tipped primaries fanned wide!)
            draw_wing_feathers(cv, (64, 62), (40, 32), (18, 22), (6, 30), 26.0, 8, is_far=True, red_tips=True)
            draw_shoebill_leg(cv, (58, 84), (52, 104), (50, 120), 1.0, is_far=True)
            draw_shoebill_torso_and_neck(cv, (54, 80), (74, 66), (82, 52), (88, 42))
            draw_shoebill_leg(cv, (68, 84), (66, 104), (68, 122), 1.0, is_far=False)
            draw_wing_feathers(cv, (66, 62), (78, 30), (104, 18), (130, 26), 26.0, 8, is_far=False, red_tips=True)
            draw_shoebill_head(cv, 92, 40, angle_deg=10.0, jaw_open=0.25, telegraph_red=True)
        elif fi == 3:
            # f3: supersonic scream inflated throat-sac!
            draw_wing_feathers(cv, (58, 64), (34, 34), (14, 24), (6, 36), 22.0, 7, is_far=True)
            draw_shoebill_leg(cv, (56, 84), (50, 104), (48, 120), 1.0, is_far=True)
            draw_shoebill_torso_and_neck(cv, (50, 80), (70, 68), (82, 58), (92, 48))
            draw_shoebill_leg(cv, (64, 86), (62, 106), (64, 122), 1.0, is_far=False)
            draw_wing_feathers(cv, (60, 66), (48, 46), (26, 48), (10, 62), 20.0, 7, is_far=False)
            draw_shoebill_head(cv, 94, 46, angle_deg=2.0, jaw_open=1.0, scream_inflate=True, telegraph_red=True)
            # Supersonic scream pressure shock-arcs rippling right off gaping bill!
            for r_arc, col in ((14, CRIMSON_IDX), (21, 15), (29, CRIMSON_IDX)):
                for a in range(-44, 45, 5):
                    rr = math.radians(a)
                    px = int(round(108 + math.cos(rr) * r_arc))
                    py = int(round(52 + math.sin(rr) * r_arc))
                    cv.px(px, py, col)
                    if r_arc == 29:
                        cv.px(px - 1, py, 5)
        elif fi == 4:
            # f4: eagle-lock crouch tuck (osprey locking onto rat!)
            draw_wing_feathers(cv, (64, 56), (46, 26), (26, 16), (12, 22), 22.0, 7, is_far=True)
            draw_shoebill_torso_and_neck(cv, (54, 70), (76, 66), (86, 56), (92, 48), 16.0, 11.0)
            # Legs tightly coiled high beneath chest
            draw_shoebill_leg(cv, (66, 76), (76, 86), (70, 96), 0.9, is_far=True)
            draw_shoebill_leg(cv, (72, 78), (84, 88), (80, 100), 1.0, is_far=False)
            draw_wing_feathers(cv, (66, 58), (52, 30), (34, 22), (16, 34), 22.0, 7, is_far=False)
            draw_shoebill_head(cv, 94, 46, angle_deg=34.0, jaw_open=0.15, telegraph_red=True)
        elif fi == 5:
            # f5: talons-down eagle dive!
            draw_wing_feathers(cv, (58, 52), (38, 22), (18, 12), (8, 14), 20.0, 7, is_far=True)
            draw_shoebill_torso_and_neck(cv, (50, 56), (70, 68), (82, 68), (94, 62), 16.0, 12.0)
            # Giant hooked wading talons thrust explosively down-right!
            draw_shoebill_leg(cv, (64, 74), (82, 92), (96, 112), 1.25, is_far=True)
            draw_shoebill_leg(cv, (72, 74), (92, 96), (110, 116), 1.35, is_far=False)
            draw_wing_feathers(cv, (62, 54), (44, 30), (22, 24), (8, 30), 22.0, 7, is_far=False)
            draw_shoebill_head(cv, 96, 58, angle_deg=38.0, jaw_open=0.45, telegraph_red=True)
            # Dive wind-streak lines behind upper back
            for sx, sy in ((22, 42), (30, 52), (18, 60)):
                cv.line(sx, sy, sx + 16, sy + 12, 12)
        elif fi == 6:
            # f6: wing-sever recoil with #A63434 sever arc on foreground left wing!
            draw_wing_feathers(cv, (66, 62), (46, 36), (22, 26), (8, 30), 20.0, 7, is_far=True)
            draw_shoebill_leg(cv, (62, 86), (54, 106), (48, 122), 1.0, is_far=True)
            draw_shoebill_torso_and_neck(cv, (56, 80), (74, 66), (76, 50), (80, 38))
            draw_shoebill_leg(cv, (70, 86), (68, 106), (74, 123), 1.0, is_far=False)
            # Foreground LEFT wing cleaved mid-joint!
            draw_wing_feathers(cv, (72, 64), (84, 54), (84, 54), (84, 54), 10.0, severed=True)
            # Torn distal wing piece drifting apart up-right
            draw_wing_feathers(cv, (98, 42), (112, 26), (124, 16), (132, 14), 16.0, 5, is_far=False)
            # Violent #A63434 crimson slash arc cleaving through the joint!
            tapered_curve(cv, [(72, 74), (86, 54), (104, 34), (120, 20)], 2, 1, CRIMSON_IDX)
            tapered_curve(cv, [(76, 76), (90, 58), (106, 38)], 1, 0, 15)
            for bx, by in ((88, 62), (94, 48), (82, 46), (102, 54)):
                cv.rect(bx, by, 2, 2, CRIMSON_IDX)
            draw_shoebill_head(cv, 84, 36, angle_deg=-22.0, jaw_open=0.85, telegraph_red=True)
        else:
            # f7: broken-wing plunge (tumbling nose-down crash!)
            draw_wing_feathers(cv, (54, 64), (36, 32), (20, 14), (10, 10), 22.0, 7, is_far=True)
            draw_shoebill_torso_and_neck(cv, (48, 56), (68, 72), (82, 82), (94, 88), 16.0, 12.0)
            draw_shoebill_leg(cv, (52, 64), (36, 54), (24, 46), 1.0, is_far=True)
            draw_shoebill_leg(cv, (60, 66), (48, 48), (36, 38), 1.0, is_far=False)
            draw_wing_feathers(cv, (66, 68), (78, 58), (78, 58), (78, 58), 10.0, severed=True)
            draw_shoebill_head(cv, 96, 90, angle_deg=54.0, jaw_open=0.5, telegraph_red=True)
            for bx, by in ((72, 42), (80, 32), (86, 50), (62, 34)):
                cv.rect(bx, by, 2, 2, 5 if by % 4 == 0 else CRIMSON_IDX)

        add_outline(cv, 0)
        blit_cell(sheet, cv, fi, CW)
    return sheet


def build_shoebill_phase2_sheet() -> ExtCanvas:
    CW, CH, NF = 140, 140, 8
    sheet = ExtCanvas(CW * NF, CH, fill=-1)
    floor_y = 135

    for fi in range(NF):
        cv = ExtCanvas(CW, CH, fill=-1)
        if fi == 0:
            # f0: hunched stalk A (broken left wing dragging wetly!)
            draw_wing_feathers(cv, (56, 66), (34, 48), (18, 52), (10, 68), 18.0, 6, is_far=True)
            draw_shoebill_leg(cv, (56, 86), (46, 110), (42, floor_y - 4), 1.0, is_far=True)
            draw_shoebill_torso_and_neck(cv, (48, 82), (70, 72), (82, 58), (90, 50))
            draw_shoebill_leg(cv, (68, 88), (64, 112), (68, floor_y - 4), 1.05, is_far=False)
            draw_broken_dragging_wing(cv, (60, 76), (48, 92), (24, floor_y - 2))
            draw_shoebill_head(cv, 94, 48, angle_deg=20.0)
        elif fi == 1:
            # f1: hunched stalk B (heavy limping stride)
            draw_wing_feathers(cv, (54, 70), (32, 52), (16, 58), (10, 76), 18.0, 6, is_far=True)
            draw_shoebill_leg(cv, (58, 90), (62, 112), (70, floor_y - 4), 1.0, is_far=True)
            draw_shoebill_torso_and_neck(cv, (46, 84), (68, 76), (82, 64), (92, 56))
            draw_shoebill_leg(cv, (58, 90), (48, 112), (44, floor_y - 4), 1.05, is_far=False)
            draw_broken_dragging_wing(cv, (58, 80), (44, 96), (18, floor_y - 2))
            draw_shoebill_head(cv, 96, 54, angle_deg=28.0)
        elif fi == 2:
            # f2: delayed clog-beak guillotine windup (towering reared-back overhead!)
            draw_wing_feathers(cv, (54, 62), (32, 34), (16, 22), (8, 30), 22.0, 7, is_far=True)
            draw_shoebill_leg(cv, (54, 86), (46, 110), (44, floor_y - 4), 1.0, is_far=True)
            draw_shoebill_torso_and_neck(cv, (48, 82), (62, 64), (66, 44), (64, 30))
            draw_shoebill_leg(cv, (66, 88), (66, 112), (70, floor_y - 4), 1.1, is_far=False)
            draw_broken_dragging_wing(cv, (56, 72), (42, 92), (18, floor_y - 2))
            draw_shoebill_head(cv, 64, 28, angle_deg=-38.0, jaw_open=0.35, telegraph_red=True)
            # Subtle overhead guillotine telegraph glint arc
            for a in range(-65, -10, 12):
                rr = math.radians(a)
                cv.px(int(round(78 + math.cos(rr) * 30)), int(round(36 + math.sin(rr) * 28)), CRIMSON_IDX)
        elif fi == 3:
            # f3: guillotine slam! Massive clog-bill buried into floor!
            draw_wing_feathers(cv, (52, 66), (34, 42), (16, 36), (10, 48), 20.0, 6, is_far=True)
            draw_shoebill_leg(cv, (46, 88), (36, 112), (32, floor_y - 4), 1.0, is_far=True)
            draw_shoebill_torso_and_neck(cv, (42, 82), (66, 84), (82, 94), (92, 108))
            draw_shoebill_leg(cv, (56, 90), (54, 112), (58, floor_y - 4), 1.05, is_far=False)
            draw_broken_dragging_wing(cv, (54, 86), (38, 102), (14, floor_y - 2))
            draw_shoebill_head(cv, 92, 108, angle_deg=68.0, jaw_open=0.05, telegraph_red=True)
            # Impact slam arc + concrete floor crack splinters!
            tapered_curve(cv, [(78, 36), (106, 62), (118, 98), (116, 126)], 2, 0, CRIMSON_IDX)
            for rx, rh in ((98, 10), (108, 14), (118, 8), (84, 7)):
                fill_poly(cv, [(rx - 3, floor_y), (rx, floor_y - rh), (rx + 4, floor_y)], 8)
        elif fi == 4:
            # f4: snap lunge (stretched horizontal forward bite!)
            draw_wing_feathers(cv, (44, 68), (22, 46), (10, 40), (6, 54), 18.0, 6, is_far=True)
            draw_shoebill_leg(cv, (38, 86), (24, 110), (16, floor_y - 4), 1.0, is_far=True)
            draw_shoebill_torso_and_neck(cv, (38, 80), (62, 74), (80, 68), (96, 64))
            draw_shoebill_leg(cv, (58, 86), (62, 110), (70, floor_y - 4), 1.1, is_far=False)
            draw_broken_dragging_wing(cv, (50, 78), (34, 98), (12, floor_y - 2))
            draw_shoebill_head(cv, 98, 62, angle_deg=4.0, jaw_open=0.85, telegraph_red=True)
            for ly in (56, 64, 72):
                cv.line(6, ly, 18, ly, 12)
        elif fi == 5:
            # f5: Demolisher crouch ripping bunker concrete slab from floor!
            draw_wing_feathers(cv, (48, 72), (28, 48), (12, 42), (8, 56), 18.0, 6, is_far=True)
            draw_shoebill_torso_and_neck(cv, (42, 86), (66, 86), (78, 94), (86, 102))
            draw_shoebill_leg(cv, (46, 94), (38, 114), (34, floor_y - 4), 1.0, is_far=True)
            draw_shoebill_leg(cv, (64, 96), (72, 114), (78, floor_y - 4), 1.05, is_far=False)
            draw_broken_dragging_wing(cv, (52, 88), (36, 104), (16, floor_y - 2))
            # Ripping concrete slab straight out of bunker floor!
            draw_bunker_concrete_slab(cv, 104, 116, tilt=-0.18)
            draw_shoebill_head(cv, 84, 98, angle_deg=34.0, jaw_open=0.55)
            for sx, sy in ((92, 126), (118, 128), (126, 118)):
                fill_poly(cv, [(sx, sy), (sx + 4, sy - 6), (sx + 7, sy)], 8)
        elif fi == 6:
            # f6: overhead concrete slab heave (Dying Light Demolisher throw pose — clean top margin!)
            draw_shoebill_leg(cv, (54, 92), (44, 112), (40, floor_y - 4), 1.0, is_far=True)
            draw_shoebill_torso_and_neck(cv, (48, 88), (62, 72), (66, 56), (68, 44))
            draw_shoebill_leg(cv, (68, 92), (72, 112), (78, floor_y - 4), 1.1, is_far=False)
            # Far right wing reaching high bracing the boulder overhead!
            draw_wing_feathers(cv, (60, 70), (72, 44), (86, 30), (100, 26), 18.0, 6, is_far=True)
            draw_broken_dragging_wing(cv, (54, 80), (38, 96), (14, floor_y - 2))
            draw_shoebill_head(cv, 72, 46, angle_deg=-18.0, jaw_open=0.45, telegraph_red=True)
            # Massive rebar concrete boulder hoisted overhead (clean padding inside cell!)
            draw_bunker_concrete_slab(cv, 84, 24, tilt=0.20)
            # Subtle #A63434 telegraph edge accent around throw arc
            for a in range(-20, 40, 14):
                rr = math.radians(a)
                cv.px(int(round(88 + math.cos(rr) * 32)), int(round(30 + math.sin(rr) * 26)), CRIMSON_IDX)
        else:
            # f7: collapse/death — crumpled heap across bunker floor
            draw_wing_feathers(cv, (46, 114), (24, 98), (12, 108), (14, 128), 16.0, 6, is_far=True)
            draw_shoebill_torso_and_neck(cv, (38, 120), (66, 116), (82, 118), (94, 122), 20.0, 10.0)
            draw_shoebill_leg(cv, (44, 122), (28, 128), (16, floor_y - 3), 0.9, is_far=False)
            draw_broken_dragging_wing(cv, (56, 118), (44, 126), (26, floor_y - 2))
            draw_shoebill_head(cv, 96, 124, angle_deg=12.0, jaw_open=0.25)
            # Subtle restrained seepage puddle underneath
            for px in range(42, 92, 3):
                cv.px(px, floor_y, 5)
                cv.px(px + 1, floor_y, 1)

        add_outline(cv, 0)
        blit_cell(sheet, cv, fi, CW)
    return sheet


def build_shoebill_severed_wing() -> ExtCanvas:
    """Centered torn prehistoric wing debris with splayed raptor primaries (native 80x56 @ 2x -> 160x112, base 16 palette)."""
    cv = ExtCanvas(80, 56, fill=-1)
    # Leading-edge covert wing arch tapering smoothly outward right
    fill_poly(cv, [(16, 20), (32, 11), (54, 12), (72, 20), (54, 24), (32, 26), (16, 26)], 7)
    fill_poly(cv, [(18, 19), (34, 12), (56, 13), (68, 19), (46, 19), (24, 21)], 11)
    stroke_poly(cv, [(16, 20), (32, 11), (54, 12), (72, 20)], 12, closed=False, r=0)
    # Unmistakable overlapping splayed curved raptor primary & secondary feathers!
    feathers = [
        ((24, 24), (20, 40), 14),
        ((32, 24), (30, 44), 12),
        ((40, 23), (42, 45), 14),
        ((48, 22), (54, 43), 12),
        ((55, 21), (64, 38), 14),
        ((62, 20), (73, 32), 12),
        ((68, 19), (77, 25), 14),
    ]
    for (bx, by), (fx, fy), tip_c in feathers:
        tapered_curve(cv, [(bx, by), ((bx + fx) * 0.5, (by + fy) * 0.5 - 2), (fx, fy)], 3, 1, 6)
        tapered_curve(cv, [(bx + 1, by - 1), (fx, fy)], 1, 0, 7)
        cv.px(fx, fy, tip_c)
    # Torn joint mass + snapped protruding white-olive humerus bone stub
    fill_ellipse(cv, 15, 22, 7, 6, 5)
    fill_ellipse(cv, 14, 21, 4, 3, 1)
    fill_poly(cv, [(4, 18), (14, 20), (13, 24), (5, 23)], 14)
    cv.px(5, 19, 15)
    for ty, dx in ((26, -6), (29, -4), (24, -8)):
        cv.line(12, ty, 12 + dx, ty + 4, 5)
    add_outline(cv, 0)
    return cv


# ------------------------------------------------------------------ Strict verification


def verify_asset(
    path: Path,
    expected_size: tuple[int, int],
    scale: int,
    is_bg: bool,
    allow_crimson: bool,
    cell_size: tuple[int, int] | None = None,
) -> dict[str, object]:
    with Image.open(path) as im:
        im.load()
        assert im.size == expected_size, f"{path.name}: {im.size} != {expected_size}"
        assert im.width % scale == 0 and im.height % scale == 0
        arr_full = np.array(im.convert("RGBA"), dtype=np.uint8)
        blocks = arr_full.reshape(im.height // scale, scale, im.width // scale, scale, 4)
        assert np.all(blocks == blocks[:, :1, :, :1, :]), f"{path.name}: non-nearest {scale}x block!"

        native = blocks[:, 0, :, 0, :]
        alpha = native[:, :, 3]
        allowed_set = EXEMPT_PALETTE_SET if allow_crimson else BASE_PALETTE_SET

        if is_bg:
            assert im.mode == "RGB", f"{path.name}: BG must be RGB, got {im.mode}"
            assert np.all(alpha == 255), f"{path.name}: BG must be opaque"
            uniq_rgba = {tuple(map(int, px)) for px in np.unique(arr_full.reshape(-1, 4), axis=0)}
            assert len(uniq_rgba) <= 16, f"{path.name}: {len(uniq_rgba)} unique RGB colors > 16"
        else:
            assert im.mode == "RGBA", f"{path.name}: sprite must be RGBA, got {im.mode}"
            uniq_a = set(np.unique(alpha).tolist())
            assert uniq_a == {0, 255}, f"{path.name}: non-binary alpha {uniq_a}"
            uniq_rgba = {tuple(map(int, px)) for px in np.unique(arr_full.reshape(-1, 4), axis=0)}
            assert len(uniq_rgba) <= 16, f"{path.name}: {len(uniq_rgba)} unique RGBA colors (incl. trans) > 16"

        opaque = native[alpha == 255][:, :3]
        uniq_rgb = {tuple(map(int, c)) for c in np.unique(opaque, axis=0)}
        off = uniq_rgb - allowed_set
        assert not off, f"{path.name}: off-palette colors {off}"

        stats: dict[str, object] = {
            "name": path.name,
            "size": f"{im.width}x{im.height}",
            "mode": im.mode,
            "opaque_colors": len(uniq_rgb),
            "rgba_colors": len(uniq_rgba),
            "has_crimson": CRIMSON_RGB in uniq_rgb,
        }

        if is_bg:
            assert PALETTE_RGB[RESERVED_RIM_IDX] not in uniq_rgb, f"{path.name}: reserved #32423B leaked onto BG"
            dark_cnt = sum(1 for px in map(tuple, opaque.tolist()) if px in DARK_SET)
            dark_share = dark_cnt / float(len(opaque))
            assert dark_share >= 0.50, f"{path.name}: dark_share={dark_share:.4f} < 0.50"

            # Toroidal adj8 == 0 check on solitary #7D857B glints
            glint_mask = np.all(native[:, :, :3] == np.array(GLINT_RGB, dtype=np.uint8), axis=-1)
            ys, xs = np.where(glint_mask)
            h_n, w_n = native.shape[:2]
            for y, x in zip(ys.tolist(), xs.tolist()):
                for dy in (-1, 0, 1):
                    for dx in (-1, 0, 1):
                        if dx == 0 and dy == 0:
                            continue
                        ny = y + dy
                        nx = (x + dx) % w_n
                        if 0 <= ny < h_n and glint_mask[ny, nx]:
                            raise AssertionError(f"{path.name}: adjacent glint near ({x},{y})")

            col_l = native[:, 0, :3].astype(np.float32)
            col_r = native[:, -1, :3].astype(np.float32)
            seam_mad = float(np.mean(np.abs(col_l - col_r)))
            print(f"DEBUG_SEAM {path.name}: seam_mad={seam_mad:.3f}")
            assert seam_mad <= 6.0, f"{path.name}: seam_mad={seam_mad:.2f} > 6.0"
            stats["dark_share"] = round(dark_share, 4)
            stats["glints"] = len(xs)
            stats["seam_mad"] = round(seam_mad, 3)
        elif cell_size is not None:
            cw, ch = cell_size
            nf = im.width // cw
            for fi in range(nf):
                sub = arr_full[:, fi * cw : (fi + 1) * cw, 3]
                assert np.any(sub == 255), f"{path.name}: empty frame {fi}"
        return stats


# ------------------------------------------------------------------ Previews


def checker_mat(w: int, h: int, cell: int = 8) -> Image.Image:
    mat = np.zeros((h, w, 3), dtype=np.uint8)
    c0 = np.array(PALETTE_RGB[1], dtype=np.uint8)
    c1 = np.array(PALETTE_RGB[2], dtype=np.uint8)
    ys, xs = np.indices((h, w))
    mask = ((xs // cell) + (ys // cell)) % 2 == 0
    mat[mask] = c0
    mat[~mask] = c1
    return Image.fromarray(mat, mode="RGB")


def draw_palette_bar(sheet: Image.Image, draw: ImageDraw.ImageDraw, x0: int, y0: int) -> None:
    sw = 56
    for i, rgb in enumerate(EXT_PALETTE_RGB):
        px = x0 + i * (sw + 8)
        draw.rectangle([px, y0, px + sw, y0 + 18], fill=rgb, outline=PALETTE_RGB[7])
        draw.text((px + 1, y0 + 21), f"{i:02d}", fill=PALETTE_RGB[15])


def build_previews(
    bg_items: list[tuple[str, Path]],
    enemy_items: list[tuple[str, Path, tuple[int, int]]],
    p1_path: Path,
    p2_path: Path,
    wing_path: Path,
) -> None:
    ART_DIR.mkdir(parents=True, exist_ok=True)
    border = PALETTE_RGB[4]
    label = PALETTE_RGB[15]
    accent = PALETTE_RGB[14]

    # 1) Backdrops preview: 2x2 grid with unobstructed 2x wrap seam strip below each
    tw, th = 640, 360
    sh = 180
    pad = 24
    pw = pad * 3 + tw * 2
    py_block = 26 + th + 6 + sh + 24
    ph = pad + py_block * 2 + 54
    bg_sheet = Image.new("RGB", (pw, ph), PALETTE_RGB[0])
    d = ImageDraw.Draw(bg_sheet)
    for i, (name, path) in enumerate(bg_items):
        col = i % 2
        row = i // 2
        x0 = pad + col * (tw + pad)
        y0 = pad + row * py_block
        im = Image.open(path).convert("RGB")
        thumb = im.resize((tw, th), Image.Resampling.NEAREST)
        d.text((x0, y0), f"{name}  (1280x720 from 320x180 @ 4x NEAREST)", fill=label)
        bg_sheet.paste(thumb, (x0, y0 + 20))
        d.rectangle([x0 - 1, y0 + 19, x0 + tw, y0 + 20 + th], outline=border)
        # Seam check strip (right half | left half)
        sy = y0 + 20 + th + 8
        half = im.width // 2
        r_half = im.crop((half, 0, im.width, im.height)).resize((tw // 2, sh), Image.Resampling.NEAREST)
        l_half = im.crop((0, 0, half, im.height)).resize((tw // 2, sh), Image.Resampling.NEAREST)
        bg_sheet.paste(r_half, (x0, sy))
        bg_sheet.paste(l_half, (x0 + tw // 2, sy))
        d.rectangle([x0 - 1, sy - 1, x0 + tw, sy + sh], outline=border)
        sx_mid = x0 + tw // 2
        d.line([(sx_mid, sy - 5), (sx_mid, sy - 1)], fill=accent, width=2)
        d.line([(sx_mid, sy + sh + 1), (sx_mid, sy + sh + 5)], fill=accent, width=2)
        d.text((x0 + 4, sy + sh + 4), "2x wrap seam strip (center marker outside art)", fill=accent)
    draw_palette_bar(bg_sheet, d, pad, ph - 48)
    bg_sheet.save(PREVIEW_BG_PATH, format="PNG")

    # 2) Terrain enemies preview
    ew = 1520
    eh = 960
    e_sheet = Image.new("RGB", (ew, eh), PALETTE_RGB[0])
    ed = ImageDraw.Draw(e_sheet)
    cy = 24
    for name, path, (cw, ch) in enemy_items:
        im = Image.open(path).convert("RGBA")
        scale_vis = 1 if im.width >= 1400 else 1
        disp_w, disp_h = im.width * scale_vis, im.height * scale_vis
        ed.text((32, cy), f"{name}  ({im.width}x{im.height}, cell {cw}x{ch}, {im.width // cw}f)", fill=label)
        mat = checker_mat(disp_w, disp_h, 12)
        mat.paste(im, (0, 0), im)
        e_sheet.paste(mat, (32, cy + 18))
        ed.rectangle([31, cy + 17, 32 + disp_w, cy + 18 + disp_h], outline=border)
        for fi in range(im.width // cw):
            fx = 32 + fi * cw
            if fi > 0:
                ed.line([(fx, cy + 18), (fx, cy + 18 + disp_h)], fill=PALETTE_RGB[3], width=1)
            ed.text((fx + 4, cy + 18 + disp_h + 3), f"f{fi}", fill=accent)
        cy += disp_h + 52
    draw_palette_bar(e_sheet, ed, 32, eh - 48)
    e_sheet.save(PREVIEW_ENEMY_PATH, format="PNG")

    # 3) Hollow Shoebill boss preview (Phase 1 2x4 grid, Phase 2 2x4 grid, Severed Wing)
    bw = 1220
    bh = 1480
    b_sheet = Image.new("RGB", (bw, bh), PALETTE_RGB[0])
    bd = ImageDraw.Draw(b_sheet)
    p1 = Image.open(p1_path).convert("RGBA")
    p2 = Image.open(p2_path).convert("RGBA")
    wing = Image.open(wing_path).convert("RGBA")

    def paste_grid_4x2(img: Image.Image, title: str, labels: list[str], y_top: int) -> None:
        bd.text((32, y_top), title, fill=label)
        cw = 280
        for fi in range(8):
            r, c = divmod(fi, 4)
            x0 = 32 + c * (cw + 12)
            y0 = y_top + 20 + r * (cw + 22)
            cell = img.crop((fi * cw, 0, (fi + 1) * cw, cw))
            mat = checker_mat(cw, cw, 16)
            mat.paste(cell, (0, 0), cell)
            b_sheet.paste(mat, (x0, y0))
            bd.rectangle([x0 - 1, y0 - 1, x0 + cw, y0 + cw], outline=border)
            bd.text((x0 + 4, y0 + cw + 3), labels[fi], fill=accent)

    paste_grid_4x2(
        p1,
        "HOLLOW SHOEBILL PHASE 1 (2240x280, 8f 280x280, facing right)",
        [
            "f0 hover UP",
            "f1 hover DOWN",
            "f2 quill flare telegraph",
            "f3 sonic scream inflate",
            "f4 eagle-lock tuck",
            "f5 talons-down dive",
            "f6 wing-sever recoil",
            "f7 broken-wing plunge",
        ],
        20,
    )
    paste_grid_4x2(
        p2,
        "HOLLOW SHOEBILL PHASE 2 — BROKEN LEFT WING (2240x280, 8f 280x280, facing right)",
        [
            "f0 hunched stalk A",
            "f1 hunched stalk B",
            "f2 guillotine windup",
            "f3 guillotine slam",
            "f4 snap lunge",
            "f5 rubble slab rip",
            "f6 overhead slab heave",
            "f7 collapse / death",
        ],
        670,
    )
    wy = 1320
    bd.text((32, wy - 20), "SEVERED WING DEBRIS (160x112, base 16 palette)", fill=label)
    wmat = checker_mat(160, 112, 12)
    wmat.paste(wing, (0, 0), wing)
    b_sheet.paste(wmat, (32, wy))
    bd.rectangle([31, wy - 1, 192, wy + 112], outline=border)
    draw_palette_bar(b_sheet, bd, 230, wy + 40)
    b_sheet.save(PREVIEW_BOSS_PATH, format="PNG")


def main() -> None:
    BIOME_DIR.mkdir(parents=True, exist_ok=True)
    ENEMY_DIR.mkdir(parents=True, exist_ok=True)

    bg_specs = [
        ("lake_water_bg", build_lake_water_bg(), BIOME_DIR / "lake_water_bg.png", False),
        ("forest_earth_bg", build_forest_earth_bg(), BIOME_DIR / "forest_earth_bg.png", False),
        ("ice_glacier_bg", build_ice_glacier_bg(), BIOME_DIR / "ice_glacier_bg.png", False),
        ("blood_moon_sky_bg", build_blood_moon_sky_bg(), BIOME_DIR / "blood_moon_sky_bg.png", True),
    ]
    for name, cv, out_path, allow_crim in bg_specs:
        img = upscale_nearest(cv.to_image(opaque_rgb=True), BG_SCALE)
        img.save(out_path, format="PNG")
        stats = verify_asset(out_path, (1280, 720), BG_SCALE, is_bg=True, allow_crimson=allow_crim)
        print(f"OK {stats}")

    sprite_specs = [
        ("undertow_leech_sheet", build_undertow_leech_sheet(), ENEMY_DIR / "undertow_leech_sheet.png", (640, 96), (128, 96), False),
        ("briar_stalker_sheet", build_briar_stalker_sheet(), ENEMY_DIR / "briar_stalker_sheet.png", (800, 128), (160, 128), False),
        ("rime_skater_sheet", build_rime_skater_sheet(), ENEMY_DIR / "rime_skater_sheet.png", (640, 96), (128, 96), False),
        ("eclipse_wraith_sheet", build_eclipse_wraith_sheet(), ENEMY_DIR / "eclipse_wraith_sheet.png", (800, 128), (160, 128), True),
        ("sluice_matriarch_sheet", build_sluice_matriarch_sheet(), ENEMY_DIR / "sluice_matriarch_sheet.png", (1440, 192), (240, 192), False),
        ("shoebill_phase1_sheet", build_shoebill_phase1_sheet(), ENEMY_DIR / "shoebill_phase1_sheet.png", (2240, 280), (280, 280), True),
        ("shoebill_phase2_sheet", build_shoebill_phase2_sheet(), ENEMY_DIR / "shoebill_phase2_sheet.png", (2240, 280), (280, 280), True),
        ("shoebill_severed_wing", build_shoebill_severed_wing(), ENEMY_DIR / "shoebill_severed_wing.png", (160, 112), (160, 112), False),
    ]
    for name, cv, out_path, exp_sz, cell_sz, allow_crim in sprite_specs:
        img = upscale_nearest(cv.to_image(opaque_rgb=False), SPR_SCALE)
        img.save(out_path, format="PNG")
        stats = verify_asset(out_path, exp_sz, SPR_SCALE, is_bg=False, allow_crimson=allow_crim, cell_size=cell_sz)
        print(f"OK {stats}")

    build_previews(
        [(s[0], s[2]) for s in bg_specs],
        [(s[0], s[2], s[4]) for s in sprite_specs[:5]],
        sprite_specs[5][2],
        sprite_specs[6][2],
        sprite_specs[7][2],
    )
    print(f"PREVIEWS:\n  {PREVIEW_BG_PATH}\n  {PREVIEW_ENEMY_PATH}\n  {PREVIEW_BOSS_PATH}")


if __name__ == "__main__":
    main()
