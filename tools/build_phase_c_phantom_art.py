#!/usr/bin/env python3
"""Deterministic 16-color indexed pixel-art generator for Phase C Phantom hunter.

Authors strictly at native pixel resolution (56x64 per frame, 5 frames) using the
locked Visual Bible 02 base 16-color palette (allow_crimson=False), binary alpha
{0, 255}, and Image.Resampling.NEAREST 2x upscaling (560x128 sheet, cell 112x128).

Silhouette: ZERO human silhouette -- asymmetrical jagged floating rib-shroud with
hollow slit-eyes and fractured bone-scythe tendrils:
  f0: phasing drift A
  f1: phasing drift B
  f2: attack lash flash A (lunging bone-scythe sweep)
  f3: attack lash flash B (follow-through crescent rend)
  f4: shattering disperse (bursting ribs & bone shards)
"""

from __future__ import annotations

import math
import sys
from pathlib import Path

from PIL import Image, ImageDraw

PROJECT_ROOT = Path("/home/dharmishthantal/the-lost-husk")
sys.path.insert(0, str(PROJECT_ROOT / "tools"))

from build_phase2_p11_art import (  # noqa: E402
    PALETTE_RGB,
    Canvas,
    dith,
    upscale_nearest,
)
from build_phase4_terrains_and_enemies import (  # noqa: E402
    checker_mat,
    disc,
    fill_ellipse,
    fill_poly,
    tapered_curve,
    thick_line,
    verify_asset,
)

ENEMY_DIR = PROJECT_ROOT / "assets/art/ch01/enemies"
ART_DIR = Path("/home/dharmishthantal/.gemini/antigravity/brain/d6729936-c369-45cb-a363-c9d4b3338ca2")
PREVIEW_PATH = ART_DIR / "phase_c_phantom_preview.png"

CELL_W = 56
CELL_H = 64
NUM_FRAMES = 5
SPR_SCALE = 2

# Base 16-color palette aliases (allow_crimson=False; max 15 opaque + transparent = 16 RGBA)
VOID = 0   # #040305 hard outline / hollow core
OX0 = 1    # #0C0609 deep void-oxblood membrane
OX1 = 2    # #170A0F dark shroud shadow
OX2 = 3    # #261118 bruised maroon rib-tissue (reserved sparse)
PL0 = 6    # #130D14 deep bruised-violet mantle
PL1 = 7    # #241A24 tarnished violet-slate cloak
PL2 = 8    # #382936 worn spectral shroud ridge
VG0 = 9    # #0D1412 cold spectral deep shade
VG1 = 10   # #16211E corpse-verdigris mist fold
VG2 = 11   # #22302B cold ghostly rim mid
VG3 = 12   # #32423B bright spectral edge / cold glow
BR0 = 13   # #292619 dark aged bone shadow
BR1 = 14   # #4D4730 weathered bone / fractured scythe
BONE = 15  # #7D857B stark pale bone / hollow slit-eyes / flash edge


def add_outline(cv: Canvas, col: int = VOID) -> None:
    """1-pixel 4-neighbor hard outline around opaque pixels without touching borders."""
    h, w = cv.h, cv.w
    buf = cv.buf
    to_paint: list[tuple[int, int]] = []
    for y in range(h):
        for x in range(w):
            if buf[y, x] >= 0:
                continue
            if (
                (x > 0 and buf[y, x - 1] >= 0)
                or (x + 1 < w and buf[y, x + 1] >= 0)
                or (y > 0 and buf[y - 1, x] >= 0)
                or (y + 1 < h and buf[y + 1, x] >= 0)
            ):
                to_paint.append((x, y))
    for x, y in to_paint:
        buf[y, x] = col


def blit(dst: Canvas, src: Canvas, x0: int, y0: int) -> None:
    for y in range(src.h):
        for x in range(src.w):
            v = int(src.buf[y, x])
            if v >= 0:
                dst.px(x0 + x, y0 + y, v)


def _shade_dither(
    cv: Canvas,
    x0: int,
    y0: int,
    x1: int,
    y1: int,
    target_set: set[int],
    new_col: int,
    lv: int,
) -> None:
    for y in range(max(0, y0), min(cv.h, y1)):
        for x in range(max(0, x0), min(cv.w, x1)):
            if int(cv.buf[y, x]) in target_set and dith(x, y, lv):
                cv.px(x, y, new_col)


def _draw_rib_pair(
    cv: Canvas,
    cx: float,
    y: float,
    half_w: float,
    arch: float,
    col_mid: int,
    col_hi: int,
    left_bias: float = 0.0,
) -> None:
    """Draws an asymmetrical fractured floating rib arch curving around a hollow void."""
    # Left rib curves out then snaps short
    l_pts = [
        (cx - 2.0, y),
        (cx - half_w * 0.72 + left_bias, y - arch),
        (cx - half_w + left_bias, y + arch * 0.6),
        (cx - half_w * 0.55 + left_bias, y + arch * 1.45),
    ]
    # Right rib sweeps wider/longer for non-human asymmetry
    r_pts = [
        (cx + 1.5, y - 0.5),
        (cx + half_w * 0.78, y - arch * 1.1),
        (cx + half_w * 1.14, y + arch * 0.45),
        (cx + half_w * 0.68, y + arch * 1.55),
    ]
    tapered_curve(cv, l_pts, 0.9, 0.25, col_mid, steps_per_seg=6)
    tapered_curve(cv, r_pts, 1.0, 0.3, col_mid, steps_per_seg=6)
    # Crisp bone edge highlight on upper arch
    thick_line(cv, l_pts[0][0], l_pts[0][1], l_pts[1][0], l_pts[1][1], 0, col_hi)
    thick_line(cv, r_pts[0][0], r_pts[0][1], r_pts[1][0], r_pts[1][1], 0, col_hi)


def _draw_scythe_tendril(
    cv: Canvas,
    stalk_pts: list[tuple[float, float]],
    blade_pts: list[tuple[float, float]],
    stalk_col: int,
    blade_body: int,
    blade_edge: int,
    r0: float = 1.6,
    r1: float = 0.7,
) -> None:
    """Draws a crooked shadow-tendril capped by a fractured crescent bone scythe."""
    tapered_curve(cv, stalk_pts, r0, r1, stalk_col, steps_per_seg=7)
    fill_poly(cv, blade_pts, blade_body)
    if len(blade_pts) >= 3:
        # Sharp cutting edge along outer crescent ridge
        for i in range(len(blade_pts) - 2):
            p0 = blade_pts[i]
            p1 = blade_pts[i + 1]
            thick_line(cv, p0[0], p0[1], p1[0], p1[1], 0, blade_edge)
        tip = blade_pts[len(blade_pts) // 2]
        cv.px(int(round(tip[0])), int(round(tip[1])), BONE)


def _draw_drift_frame(frame: int) -> Canvas:
    """f0 & f1: asymmetrical hovering rib-shroud with hollow slit-eyes & scythe tendrils."""
    cv = Canvas(CELL_W, CELL_H)
    sway = 0 if frame == 0 else 2
    bob = 0 if frame == 0 else -1
    cx = 26 + (1 if frame == 1 else 0)
    cy = 26 + bob

    # Back tattered shroud streamers (asymmetric jagged ribbons trailing down-left)
    shroud_main = [
        (cx - 10, cy - 11),
        (cx - 2, cy - 17),
        (cx + 9, cy - 14),
        (cx + 14, cy - 4),
        (cx + 10, cy + 10),
        (cx + 13, cy + 20 - sway),
        (cx + 6, cy + 17),
        (cx + 3, cy + 27 + sway),
        (cx - 1, cy + 19),
        (cx - 6, cy + 30 - sway),
        (cx - 8, cy + 20),
        (cx - 15 + sway, cy + 25),
        (cx - 12, cy + 13),
        (cx - 18, cy + 17 - sway),
        (cx - 14, cy + 3),
    ]
    fill_poly(cv, shroud_main, PL0)
    # Deeper cold inner mantle + Bayer-dithered ghostly fade along bottom wisps
    inner_mantle = [
        (cx - 8, cy - 10),
        (cx, cy - 15),
        (cx + 9, cy - 11),
        (cx + 11, cy - 2),
        (cx + 7, cy + 11),
        (cx + 2, cy + 20),
        (cx - 5, cy + 18),
        (cx - 11, cy + 8),
    ]
    fill_poly(cv, inner_mantle, VG0)
    _shade_dither(cv, cx - 18, cy + 12, cx + 15, cy + 31, {PL0, VG0}, VG1, 2)
    _shade_dither(cv, cx - 16, cy - 15, cx + 13, cy + 6, {PL0}, PL1, 2)
    _shade_dither(cv, cx - 12, cy - 16, cx + 10, cy - 4, {PL1, VG0}, VG2, 2)

    # Rear sweeping bone-scythe tendril (sharp tapered crescent horn-blade)
    _draw_scythe_tendril(
        cv,
        stalk_pts=[(cx - 8, cy - 5), (cx - 16, cy - 11 + sway), (cx - 19, cy - 7 + sway)],
        blade_pts=[
            (cx - 18, cy - 6 + sway),
            (cx - 22, cy - 13 + sway),
            (cx - 18, cy - 20 + sway),
            (cx - 11, cy - 22 + sway),
            (cx - 16, cy - 17 + sway),
            (cx - 17, cy - 11 + sway),
        ],
        stalk_col=VG1,
        blade_body=BR0,
        blade_edge=VG3,
        r0=1.4,
        r1=0.6,
    )

    # Hollow dark thoracic cavity framed by asymmetrical fractured ribs (NOT a human torso)
    fill_ellipse(cv, cx + 1, cy + 4, 8.2, 10.5, VOID)
    fill_ellipse(cv, cx + 1, cy + 5, 5.4, 7.6, OX0)
    # Jagged crooked spine floating dimly through center of cavity
    spine_pts = [(cx - 1, cy - 5), (cx, cy + 1), (cx - 2, cy + 7), (cx, cy + 14)]
    tapered_curve(cv, spine_pts, 0.9, 0.35, BR0, steps_per_seg=4)
    for _, sy in spine_pts:
        cv.px(int(cx - 1), int(sy), BR1)

    # 3 floating curved rib-pairs (one fractured shorter on left)
    _draw_rib_pair(cv, cx + 1, cy - 2, 10.5, 2.2, BR1, BONE, left_bias=-1.5)
    _draw_rib_pair(cv, cx + 1, cy + 4, 9.2, 2.1, BR0, BR1, left_bias=-2.5)
    _draw_rib_pair(cv, cx, cy + 10, 6.8, 1.8, BR0, VG3, left_bias=-1.0)
    # Tiny spectral glimmer inside rib void
    cv.px(cx + 1, cy + 3, VG2)
    cv.px(cx + 2, cy + 4, VG1)

    # Fractured asymmetrical horned bone-veil crest (jagged monolith crown, zero human head)
    crest_l = [
        (cx - 11, cy - 6),
        (cx - 9, cy - 16),
        (cx - 5, cy - 22 + (0 if frame == 0 else 1)),
        (cx - 2, cy - 16),
        (cx - 1, cy - 8),
        (cx - 6, cy - 4),
    ]
    crest_r = [
        (cx + 1, cy - 16),
        (cx + 5, cy - 23),
        (cx + 9, cy - 17),
        (cx + 14, cy - 7),
        (cx + 8, cy - 3),
        (cx + 1, cy - 7),
    ]
    fill_poly(cv, crest_l, PL1)
    fill_poly(cv, crest_r, PL2)
    # Torn bone-shard rim crowning the cowl
    thick_line(cv, cx - 9, cy - 16, cx - 5, cy - 22 + (0 if frame == 0 else 1), 0, VG3)
    thick_line(cv, cx + 1, cy - 16, cx + 5, cy - 23, 0, BONE)
    thick_line(cv, cx + 5, cy - 23, cx + 9, cy - 17, 0, BONE)
    thick_line(cv, cx + 9, cy - 17, cx + 14, cy - 7, 0, VG2)
    # Deep pitch-black split eye-fissure recess
    fill_poly(cv, [(cx - 5, cy - 13), (cx + 10, cy - 12), (cx + 9, cy - 6), (cx - 4, cy - 7)], VOID)

    # Piercing hollow slit-eyes (asymmetrical slanted spectral slits)
    eye_y = cy - 10
    thick_line(cv, cx - 2, eye_y, cx + 1, eye_y - 1, 0, VG3)
    cv.px(cx, eye_y - 1, BONE)
    thick_line(cv, cx + 4, eye_y, cx + 8, eye_y - 1, 0, BONE)
    cv.px(cx + 7, eye_y - 1, BONE)
    # Secondary pinhole lower slit for eerie non-human anatomy
    cv.px(cx + 3, eye_y + 2, VG3)

    # Foreground fractured bone-scythe tendril (razor-curved crescent blade, distinct pose f0 vs f1)
    scythe_lift = -4 if frame == 1 else 1
    _draw_scythe_tendril(
        cv,
        stalk_pts=[
            (cx + 8, cy + 2),
            (cx + 15, cy - 1 + scythe_lift),
            (cx + 19, cy - 7 + scythe_lift),
        ],
        blade_pts=[
            (cx + 17, cy - 7 + scythe_lift),
            (cx + 21, cy - 15 + scythe_lift),
            (cx + 26, cy - 14 + scythe_lift),
            (cx + 24, cy - 3 + scythe_lift),
            (cx + 20, cy + 8 + scythe_lift),
            (cx + 22, cy - 2 + scythe_lift),
            (cx + 21, cy - 10 + scythe_lift),
        ],
        stalk_col=PL1,
        blade_body=BR1,
        blade_edge=BONE,
        r0=1.6,
        r1=0.6,
    )

    # Lower secondary jagged sickle-tendril hanging asymmetrically
    _draw_scythe_tendril(
        cv,
        stalk_pts=[
            (cx + 7, cy + 11),
            (cx + 13, cy + 15 + (sway // 2)),
            (cx + 16, cy + 19 + (sway // 2)),
        ],
        blade_pts=[
            (cx + 15, cy + 18 + (sway // 2)),
            (cx + 21, cy + 20 + (sway // 2)),
            (cx + 22, cy + 26 + (sway // 2)),
            (cx + 16, cy + 31 + (sway // 2)),
            (cx + 18, cy + 25 + (sway // 2)),
            (cx + 16, cy + 21 + (sway // 2)),
        ],
        stalk_col=VG0,
        blade_body=VG2,
        blade_edge=VG3,
        r0=1.1,
        r1=0.45,
    )

    # Detached floating bone splinters (tiny eerie orbiting specks)
    splinters = [
        (cx - 19, cy + 8 + bob, VG2),
        (cx - 13, cy - 18 - bob, BR1),
        (cx + 15, cy + 10 - bob, VG3),
    ]
    for sx, sy, col in splinters:
        cv.px(sx, sy, col)
        cv.px(sx + 1, sy - 1, col if col != VG3 else BONE)

    add_outline(cv)
    return cv


def _draw_attack_flash_frame(frame: int) -> Canvas:
    """f2 & f3: high-contrast 2-3 frame attack lash flash (sweeping scythe rend)."""
    cv = Canvas(CELL_W, CELL_H)
    lunge = frame == 2
    cx = 20 if lunge else 23
    cy = 26 if lunge else 27

    # Rear trailing tattered streamers pulled backward during lunge
    shroud_pts = [
        (cx - 15, cy - 4),
        (cx - 9, cy - 15),
        (cx + 3, cy - 16),
        (cx + 11, cy - 6),
        (cx + 8, cy + 10),
        (cx + 2, cy + 25),
        (cx - 2, cy + 18),
        (cx - 8, cy + 28),
        (cx - 9, cy + 16),
        (cx - 17, cy + 23),
        (cx - 12, cy + 10),
        (cx - 18, cy + 6),
    ]
    fill_poly(cv, shroud_pts, PL1 if lunge else PL0)
    _shade_dither(cv, cx - 17, cy - 15, cx + 11, cy + 18, {PL1, PL0}, VG2, 2)

    # Flared-open jagged rib-shroud void
    fill_ellipse(cv, cx + 3, cy + 2, 9.5, 11.5, VOID)
    _draw_rib_pair(cv, cx + 4, cy - 3, 12.0, 2.8, VG3, BONE, left_bias=-2.0)
    _draw_rib_pair(cv, cx + 3, cy + 3, 10.6, 2.4, BR1, BONE, left_bias=-2.5)
    _draw_rib_pair(cv, cx + 1, cy + 9, 8.0, 2.0, VG2, VG3, left_bias=-1.5)
    # Bright core flash fracture
    fill_ellipse(cv, cx + 4, cy + 2, 2.5, 4.5, VG3)
    cv.px(cx + 5, cy + 1, BONE)

    # Sweeping fractured horned crest flaring back (matches drift silhouette)
    crest = [
        (cx - 11, cy - 8),
        (cx - 9, cy - 18),
        (cx - 4, cy - 22),
        (cx, cy - 16),
        (cx + 5, cy - 22),
        (cx + 11, cy - 12),
        (cx + 11, cy - 7),
        (cx + 6, cy - 3),
        (cx - 4, cy - 4),
    ]
    fill_poly(cv, crest, VG2)
    thick_line(cv, cx - 9, cy - 18, cx - 4, cy - 22, 0, VG3)
    thick_line(cv, cx, cy - 16, cx + 5, cy - 22, 0, BONE)
    thick_line(cv, cx + 5, cy - 22, cx + 11, cy - 12, 0, BONE)
    fill_poly(cv, [(cx - 3, cy - 13), (cx + 10, cy - 12), (cx + 9, cy - 6), (cx - 2, cy - 7)], VOID)

    # Blazing stark slit-eyes angled fiercely forward
    thick_line(cv, cx, cy - 10, cx + 4, cy - 8, 0, BONE)
    thick_line(cv, cx + 5, cy - 11, cx + 10, cy - 9, 0, BONE)
    cv.px(cx + 1, cy - 10, VG3)
    cv.px(cx + 9, cy - 10, BONE)

    if lunge:
        # Frame 2: huge upper crescent bone-scythe arc lunging sharply forward/right
        arc_outer = [
            (cx + 7, cy - 18),
            (cx + 21, cy - 18),
            (cx + 31, cy - 8),
            (cx + 32, cy + 8),
            (cx + 25, cy + 19),
            (cx + 23, cy + 8),
            (cx + 22, cy - 4),
            (cx + 14, cy - 11),
        ]
        fill_poly(cv, arc_outer, VG2)
        arc_core = [
            (cx + 11, cy - 17),
            (cx + 22, cy - 16),
            (cx + 31, cy - 6),
            (cx + 31, cy + 7),
            (cx + 27, cy + 15),
            (cx + 26, cy + 5),
            (cx + 25, cy - 5),
            (cx + 18, cy - 12),
        ]
        fill_poly(cv, arc_core, BONE)
        # Frame 2: sharp tapered lower whip-scythe crossing inside arc
        _draw_scythe_tendril(
            cv,
            stalk_pts=[(cx + 8, cy + 7), (cx + 15, cy + 3), (cx + 21, cy)],
            blade_pts=[
                (cx + 19, cy - 2),
                (cx + 27, cy + 2),
                (cx + 29, cy + 10),
                (cx + 23, cy + 20),
                (cx + 24, cy + 10),
                (cx + 22, cy + 3),
            ],
            stalk_col=BR1,
            blade_body=BR1,
            blade_edge=BONE,
            r0=1.4,
            r1=0.5,
        )
        # Crisp speed shards trailing behind
        for y_off, x_end in ((-11, cx - 14), (0, cx - 16), (12, cx - 14)):
            thick_line(cv, cx - 6, cy + y_off, x_end, cy + y_off - 1, 0, VG3)
    else:
        # Frame 3: downward rending double-slash cross-arc follow-through
        slash_main = [
            (cx + 12, cy - 21),
            (cx + 25, cy - 11),
            (cx + 29, cy + 4),
            (cx + 22, cy + 20),
            (cx + 11, cy + 26),
            (cx + 16, cy + 14),
            (cx + 21, cy + 2),
            (cx + 17, cy - 10),
        ]
        fill_poly(cv, slash_main, VG3)
        slash_hot = [
            (cx + 15, cy - 19),
            (cx + 24, cy - 9),
            (cx + 27, cy + 4),
            (cx + 21, cy + 17),
            (cx + 15, cy + 22),
            (cx + 20, cy + 10),
            (cx + 22, cy),
            (cx + 18, cy - 9),
        ]
        fill_poly(cv, slash_hot, BONE)
        # Counter-scythe whipping downward-right as sleek curved sickle
        _draw_scythe_tendril(
            cv,
            stalk_pts=[(cx + 5, cy + 6), (cx + 11, cy + 12), (cx + 15, cy + 16)],
            blade_pts=[
                (cx + 14, cy + 14),
                (cx + 22, cy + 15),
                (cx + 26, cy + 21),
                (cx + 17, cy + 28),
                (cx + 20, cy + 21),
                (cx + 15, cy + 18),
            ],
            stalk_col=VG2,
            blade_body=BR1,
            blade_edge=BONE,
            r0=1.3,
            r1=0.45,
        )
        # Detached flash splinters bursting right
        for sx, sy in ((cx + 29, cy - 13), (cx + 30, cy + 12), (cx + 25, cy + 23)):
            disc(cv, sx, sy, 0, BONE)
            cv.px(sx - 1, sy, VG3)

    add_outline(cv)
    return cv


def _draw_disperse_frame() -> Canvas:
    """f4: shattering disperse -- tattered shroud ribbons & curved bone shards bursting outward."""
    cv = Canvas(CELL_W, CELL_H)
    cx = 28
    cy = 31

    # Tapered tearing shroud ribbons spiraling apart (NO boxy rectangles)
    ribbons = [
        [(9, 25), (16, 17), (22, 16), (17, 23), (12, 29)],
        [(30, 12), (38, 10), (43, 17), (36, 18), (32, 22)],
        [(8, 41), (17, 35), (22, 39), (16, 44), (11, 51)],
        [(34, 37), (43, 35), (46, 44), (39, 43), (36, 49)],
        [(21, 46), (27, 41), (31, 47), (26, 56), (22, 52)],
    ]
    for idx, poly in enumerate(ribbons):
        fill_poly(cv, poly, PL1 if idx % 2 == 0 else VG1, dither_lv=3)
    _shade_dither(cv, 6, 6, CELL_W - 6, CELL_H - 6, {PL1, VG1}, VG2, 1)

    # Cracked horned half-mask crest pieces spinning apart with fading slit eyes
    fill_poly(cv, [(13, 14), (19, 7), (24, 11), (22, 19), (16, 18)], PL2)
    thick_line(cv, 16, 14, 21, 13, 0, VG3)
    thick_line(cv, 14, 13, 19, 7, 0, VG3)
    fill_poly(cv, [(31, 11), (36, 6), (42, 13), (37, 20), (32, 16)], VG2)
    thick_line(cv, 34, 14, 39, 13, 0, BONE)
    thick_line(cv, 36, 6, 42, 13, 0, BONE)

    # Scattered curved rib fragments bursting from hollow core
    rib_shards = [
        [(cx - 4, cy - 3), (cx - 11, cy - 6), (cx - 16, cy - 2)],
        [(cx + 4, cy - 4), (cx + 12, cy - 8), (cx + 16, cy - 3)],
        [(cx - 5, cy + 4), (cx - 13, cy + 7), (cx - 10, cy + 12)],
        [(cx + 5, cy + 5), (cx + 13, cy + 9), (cx + 10, cy + 15)],
        [(cx - 2, cy - 7), (cx + 1, cy - 15), (cx + 4, cy - 19)],
    ]
    for i, pts in enumerate(rib_shards):
        tapered_curve(cv, pts, 0.95, 0.25, BR1 if i % 2 == 0 else VG3, steps_per_seg=5)
        px0, py0 = pts[0]
        cv.px(int(round(px0)), int(round(py0)), BONE)

    # Severed crescent bone-scythe blade tumbling at right
    fill_poly(cv, [(39, 22), (46, 20), (48, 28), (43, 35), (44, 27), (41, 24)], BR1)
    thick_line(cv, 40, 22, 46, 20, 0, BONE)
    thick_line(cv, 46, 20, 48, 28, 0, BONE)

    # Secondary crescent sliver drifting left
    fill_poly(cv, [(8, 24), (11, 18), (15, 20), (11, 25), (9, 30)], VG2)
    thick_line(cv, 8, 24, 11, 18, 0, VG3)

    # Floating bone dust & ash motes cleanly inside cell bounds
    motes = [
        (10, 14, VG2), (27, 9, BONE), (44, 15, VG3),
        (9, 43, VG2), (26, 29, VG3), (29, 32, BONE),
        (23, 36, BR1), (34, 28, VG2), (47, 41, VG2),
        (17, 53, VG2), (37, 51, BR1), (28, 57, VG1),
    ]
    for mx, my, col in motes:
        cv.px(mx, my, col)

    add_outline(cv)
    return cv


def build_phantom_sheet() -> Canvas:
    sheet = Canvas(CELL_W * NUM_FRAMES, CELL_H)
    frames = [
        _draw_drift_frame(0),
        _draw_drift_frame(1),
        _draw_attack_flash_frame(2),
        _draw_attack_flash_frame(3),
        _draw_disperse_frame(),
    ]
    for idx, fcv in enumerate(frames):
        # Strictly verify zero edge clipping inside every 56x64 native cell
        top_edge = any(int(fcv.buf[0, x]) >= 0 for x in range(CELL_W))
        bot_edge = any(int(fcv.buf[CELL_H - 1, x]) >= 0 for x in range(CELL_W))
        left_edge = any(int(fcv.buf[y, 0]) >= 0 for y in range(CELL_H))
        right_edge = any(int(fcv.buf[y, CELL_W - 1]) >= 0 for y in range(CELL_H))
        assert not (top_edge or bot_edge or left_edge or right_edge), (
            f"phantom frame {idx} clipped border: top={top_edge} bot={bot_edge} "
            f"left={left_edge} right={right_edge}"
        )
        blit(sheet, fcv, idx * CELL_W, 0)
    return sheet


def build_preview(path: Path, cell_sz: tuple[int, int]) -> None:
    cw, ch = cell_sz
    img = Image.open(path).convert("RGBA")
    n_frames = img.width // cw
    labels = ["f0: drift A", "f1: drift B", "f2: lash flash A", "f3: lash flash B", "f4: disperse"]

    # Match Phase B contact-sheet layout (dark void bg, header, checkerboard strip, base-16 bar)
    W = 1040
    H = 60 + 200 + 260 + 52
    sheet = Image.new("RGB", (W, H), PALETTE_RGB[0])
    draw = ImageDraw.Draw(sheet)
    draw.text(
        (24, 16),
        "PHASE C -- PHANTOM HUNTER (2x NEAREST, BASE 16 PALETTE, ZERO HUMAN SILHOUETTES)",
        fill=PALETTE_RGB[15],
    )

    # Row 1: exact 1:1 exported sprite sheet (560x128, cells 112x128)
    y = 48
    draw.text(
        (24, y),
        f"phantom_sheet  [{img.width}x{img.height}, cell {cw}x{ch}, {n_frames} frames]",
        fill=PALETTE_RGB[12],
    )
    mat = checker_mat(img.width, img.height, 8)
    mat.paste(img, (0, 0), img)
    sheet.paste(mat, (24, y + 20))
    draw.rectangle([23, y + 19, 24 + img.width, y + 20 + img.height], outline=PALETTE_RGB[7])
    for i in range(1, n_frames):
        lx = 24 + i * cw
        draw.line([(lx, y + 20), (lx, y + 20 + img.height)], fill=PALETTE_RGB[5])
    for i in range(n_frames):
        draw.text((28 + i * cw, y + 24 + img.height), labels[i], fill=PALETTE_RGB[14])

    # Row 2: 2x magnified inspection strip for crisp pixel QA (each cell 224x256? -> fit width with 1.5x or 2x?)
    # Fit 5 frames comfortably at 192px wide each? Wait: keep strict integer NEAREST scale = 1.5 breaks integer rule,
    # so place 5 frames at 1x native->2x? No, 2x of 56x64 is 112x128; 3x of 56x64 is 168x192 -> 5*168 + 4*16 = 904 <= 992!
    y2 = y + 188
    zw, zh = 56 * 3, 64 * 3
    draw.text(
        (24, y2),
        f"3x native NEAREST inspection  [cell {zw}x{zh}]",
        fill=PALETTE_RGB[12],
    )
    for i in range(n_frames):
        crop = img.crop((i * cw, 0, (i + 1) * cw, ch))
        zoom = crop.resize((zw, zh), Image.Resampling.NEAREST)
        fx = 24 + i * (zw + 16)
        fy = y2 + 20
        zmat = checker_mat(zw, zh, 12)
        zmat.paste(zoom, (0, 0), zoom)
        sheet.paste(zmat, (fx, fy))
        draw.rectangle([fx - 1, fy - 1, fx + zw, fy + zh], outline=PALETTE_RGB[7])
        draw.text((fx + 4, fy + zh + 4), labels[i], fill=PALETTE_RGB[14])

    # Base 16 palette bar
    for i, rgb in enumerate(PALETTE_RGB):
        px = 24 + i * 62
        draw.rectangle([px, H - 38, px + 54, H - 20], fill=rgb, outline=PALETTE_RGB[7])
        draw.text((px + 2, H - 18), f"{i:02d}", fill=PALETTE_RGB[15])

    PREVIEW_PATH.parent.mkdir(parents=True, exist_ok=True)
    sheet.save(PREVIEW_PATH, format="PNG")


def main() -> None:
    ENEMY_DIR.mkdir(parents=True, exist_ok=True)
    out_path = ENEMY_DIR / "phantom_sheet.png"
    exp_size = (CELL_W * NUM_FRAMES * SPR_SCALE, CELL_H * SPR_SCALE)  # (560, 128)
    cell_size = (CELL_W * SPR_SCALE, CELL_H * SPR_SCALE)              # (112, 128)

    sheet_cv = build_phantom_sheet()
    img = upscale_nearest(sheet_cv.to_image(opaque_rgb=False), SPR_SCALE)
    img.save(out_path, format="PNG")

    stats = verify_asset(
        out_path,
        exp_size,
        SPR_SCALE,
        is_bg=False,
        allow_crimson=False,
        cell_size=cell_size,
    )
    print(f"OK phantom_sheet: {stats}")
    build_preview(out_path, cell_size)
    print(f"PREVIEW: {PREVIEW_PATH}")


if __name__ == "__main__":
    main()
