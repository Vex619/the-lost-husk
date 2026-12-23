#!/usr/bin/env python3
"""Deterministic 16-color indexed pixel-art generator for Phase B underground
non-human horror enemies (Visual Bible 02 palette, ZERO human silhouettes).

Reuses Visual Bible 02 palette and helpers from build_phase2_p11_art.py and
build_phase4_terrains_and_enemies.py. Authors strictly at native resolution
and upscales with Image.Resampling.NEAREST only (SPR_SCALE = 2).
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
    stroke_poly,
    tapered_curve,
    thick_line,
    verify_asset,
)

ENEMY_DIR = PROJECT_ROOT / "assets/art/ch01/enemies"
ART_DIR = Path("/home/dharmishthantal/.gemini/antigravity/brain/d6729936-c369-45cb-a363-c9d4b3338ca2")
PREVIEW_PATH = ART_DIR / "phase_b_underground_enemies_preview.png"
SPR_SCALE = 2

# Palette index aliases (base 16 only; allow_crimson=False)
VOID = 0      # #040305 outline / deep shadow
OX0 = 1       # #0C0609 darkest oxblood
OX1 = 2       # #170A0F dark oxblood base
OX2 = 3       # #261118 bruised-maroon mid
OX3 = 4       # #371921 lit oxblood bevel
OX4 = 5       # #4A2029 coagulated seepage / fissure
PL0 = 6       # #130D14 deep bruised-violet
PL1 = 7       # #241A24 tarnished iron / dark chitin
PL2 = 8       # #382936 bruised-flesh / shell ridge
VG0 = 9       # #0D1412 cold deep shadow
VG1 = 10      # #16211E corpse verdigris
VG2 = 11      # #22302B damp bevel
VG3 = 12      # #32423B cold highlight rim
BR0 = 13      # #292619 dark olive brass
BR1 = 14      # #4D4730 oxidized brass / bile chitin
BONE = 15     # #7D857B pale bone / glint / glass specular


def add_outline(cv: Canvas, col: int = VOID) -> None:
    """1-pixel 4-neighbor hard outline around opaque pixels."""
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


def _shade_dither(cv: Canvas, x0: int, y0: int, x1: int, y1: int, target_set: set[int], new_col: int, lv: int) -> None:
    for y in range(max(0, y0), min(cv.h, y1)):
        for x in range(max(0, x0), min(cv.w, x1)):
            if int(cv.buf[y, x]) in target_set and dith(x, y, lv):
                cv.px(x, y, new_col)


# ------------------------------------------------------------------ 1. Roach (5 frames, 40x32 -> 80x64)


def _draw_roach_frame(frame: int) -> Canvas:
    cv = Canvas(40, 32)
    ground_y = 29

    if frame == 4:
        # Cracked belly-up husk corpse
        fill_ellipse(cv, 20, 26, 13, 4.2, OX1)
        fill_ellipse(cv, 19, 25, 11, 2.8, OX2)
        for sx in (13, 18, 23, 28):
            thick_line(cv, sx, 24, sx + (1 if sx > 20 else -1), 19, 0, PL1)
            cv.px(sx + (2 if sx > 20 else -2), 18, PL2)
        # Cracked ventral plates
        for sx in (14, 19, 24):
            cv.px(sx, 26, VOID)
            cv.px(sx, 27, BR0)
        # Dead drooping antennae
        tapered_curve(cv, [(31, 25), (36, 27), (38, 29)], 0.4, 0.2, PL1)
        tapered_curve(cv, [(30, 26), (34, 29)], 0.4, 0.2, PL1)
        # Tiny pale ooze bead
        cv.px(16, 24, VG2)
        cv.px(17, 25, VG1)
        add_outline(cv)
        return cv

    lunge = 2 if frame == 3 else 0
    bob = -1 if frame == 1 else (1 if frame == 2 else 0)
    cx = 19 + lunge
    cy = 20 + bob

    # Rear legs (6-legged asymmetric scuttle gait)
    phase = (0, 2, -2, 1)[frame]
    leg_bases = [(cx - 8, cy + 3), (cx - 1, cy + 4), (cx + 6, cy + 3)]
    for i, (lx, ly) in enumerate(leg_bases):
        sw = phase if i % 2 == 0 else -phase
        knee_x = lx + (-3 if i == 0 else (1 if i == 1 else 4)) + sw // 2
        knee_y = ly - 2
        foot_x = lx + (-6 if i == 0 else (0 if i == 1 else 7)) + sw
        foot_y = ground_y if frame != 3 else (ground_y - (2 if i == 2 else 0))
        thick_line(cv, lx, ly, knee_x, knee_y, 0, OX0)
        thick_line(cv, knee_x, knee_y, foot_x, foot_y, 0, PL1)
        cv.px(knee_x, knee_y, PL2)

    # Segmented abdomen & arched glossy carapace
    fill_ellipse(cv, cx - 3, cy + 1, 11, 5.2, OX1)
    fill_ellipse(cv, cx - 2, cy, 10, 4.2, OX2)
    fill_ellipse(cv, cx - 3, cy - 1.5, 7.5, 2.3, PL1)
    # Ribbed chitin plate lines
    for rx in (cx - 9, cx - 5, cx - 1, cx + 3):
        thick_line(cv, rx, cy - 3, rx - 1, cy + 4, 0, OX0)
    # Cold damp chitin highlight along top
    _shade_dither(cv, cx - 8, cy - 4, cx + 4, cy, {PL1, OX2}, BR0, 2)
    thick_line(cv, cx - 6, cy - 2, cx + 2, cy - 2, 0, BR1)
    cv.px(cx - 2, cy - 2, BONE)

    # Fore-thorax shield & low armored head
    fill_ellipse(cv, cx + 8, cy + 1, 5.2, 4.0, PL1)
    fill_ellipse(cv, cx + 9, cy, 4.0, 2.6, PL2)
    fill_ellipse(cv, cx + 12, cy + 2, 2.8, 2.4, OX1)

    # Mandibles (flared open on lunge frame 3)
    if frame == 3:
        thick_line(cv, cx + 14, cy + 1, cx + 18, cy - 1, 0, BONE)
        thick_line(cv, cx + 14, cy + 3, cx + 18, cy + 5, 0, BR1)
        cv.px(cx + 13, cy + 1, OX4)
    else:
        thick_line(cv, cx + 14, cy + 2, cx + 16, cy + 3, 0, BR1)
        cv.px(cx + 15, cy + 2, BONE)

    # Sweeping antennae
    tip_lift = -3 if frame == 3 else (1 if frame == 2 else 0)
    tapered_curve(cv, [(cx + 11, cy - 1), (cx + 15, cy - 6 + tip_lift), (cx + 18, cy - 9 + tip_lift)], 0.5, 0.2, PL1)
    tapered_curve(cv, [(cx + 12, cy), (cx + 17, cy - 3 + tip_lift), (cx + 19, cy - 4)], 0.4, 0.2, PL0)
    cv.px(cx + 12, cy + 1, BONE)  # cold bead eye
    # Tiny dorsal spines/cerci at tail
    thick_line(cv, cx - 13, cy + 1, cx - 16, cy - 1, 0, OX2)
    thick_line(cv, cx - 13, cy + 3, cx - 16, cy + 4, 0, OX1)

    add_outline(cv)
    return cv


def build_roach_sheet() -> Canvas:
    sheet = Canvas(40 * 5, 32)
    for f in range(5):
        blit(sheet, _draw_roach_frame(f), f * 40, 0)
    return sheet


# ------------------------------------------------------------------ 2. Mole (6 frames, 56x44 -> 112x88)


def _draw_mole_frame(frame: int) -> Canvas:
    cv = Canvas(56, 44)
    gy = 41

    if frame == 0:
        # Subtle dark burrow-hole emergence warning spot (grounded, understated)
        fill_ellipse(cv, 28, gy - 1, 12, 2.8, OX0)
        fill_ellipse(cv, 28, gy - 1, 8, 1.8, VOID)
        # Sparse soil rim clods
        for px, py, c in [
            (17, gy - 2, OX2), (19, gy - 3, OX3), (22, gy - 4, OX2), (26, gy - 3, BR0),
            (31, gy - 4, OX2), (35, gy - 3, OX3), (38, gy - 2, OX1), (20, gy, PL1), (36, gy, PL1),
        ]:
            disc(cv, px, py, 1 if c == OX2 else 0, c)
        cv.px(25, gy - 2, PL2)
        cv.px(32, gy - 2, PL2)
        return cv

    if frame == 5:
        # Slumped subterranean corpse
        fill_ellipse(cv, 27, 36, 17, 5.2, OX1)
        fill_ellipse(cv, 26, 35, 14, 3.8, PL1)
        _shade_dither(cv, 15, 31, 38, 37, {PL1}, PL2, 2)
        # Limp spade claws splayed forward
        fill_poly(cv, [(39, 36), (48, 38), (47, 41), (37, 40)], BR0)
        for ty in (37, 39, 41):
            thick_line(cv, 46, ty, 51, ty + 1, 0, BONE)
        # Blind scarred snout
        fill_ellipse(cv, 38, 34, 4.5, 2.8, OX2)
        cv.px(42, 34, OX4)
        thick_line(cv, 10, 38, 4, 39, 0, OX2)
        add_outline(cv)
        return cv

    if frame == 1:
        # Emerging from dark hole burst
        fill_ellipse(cv, 28, gy - 1, 16, 3.6, OX0)
        fill_ellipse(cv, 28, gy - 1, 11, 2.2, VOID)
        # Flying dirt clods
        for px, py, c in [(12, 32, OX2), (16, 22, OX3), (40, 20, OX2), (45, 31, BR0), (35, 14, PL1), (20, 15, OX2)]:
            disc(cv, px, py, 1, c)
        # Blind snout + massive spade foreclaws thrusting up
        fill_ellipse(cv, 28, 30, 11, 9.5, PL1)
        fill_ellipse(cv, 28, 28, 8.5, 6.5, PL2)
        fill_ellipse(cv, 28, 22, 4.8, 4.5, OX2)
        fill_ellipse(cv, 28, 19, 3.2, 2.2, OX4)  # star-like sensory snout
        # Raised spade claws
        for side in (-1, 1):
            bx = 28 + side * 11
            fill_poly(cv, [(bx, 33), (bx + side * 7, 25), (bx + side * 9, 29), (bx + side * 3, 36)], BR0)
            for off in (-2, 0, 2):
                thick_line(cv, bx + side * 6, 26 + off, bx + side * 10, 22 + off, 0, BONE)
        # Collar furrow wrinkles
        for y in (27, 30, 33):
            thick_line(cv, 20, y, 36, y, 0, OX0)
        add_outline(cv)
        return cv

    # Above-ground frames: f2 swipe, f3 charging rush, f4 hurt recoil
    dx = 3 if frame == 3 else (-3 if frame == 4 else 0)
    dy = 3 if frame == 3 else (-2 if frame == 4 else 0)
    cx, cy = 24 + dx, 29 + dy

    # Short stubby tail
    thick_line(cv, cx - 13, cy + 4, cx - 20, cy + 6, 1, OX1)
    cv.px(cx - 21, cy + 6, OX2)

    # Heavy barrel body (blind subterranean digger — matted dark hide)
    fill_ellipse(cv, cx, cy + 2, 15, 10.5, OX1)
    fill_ellipse(cv, cx - 1, cy, 13.5, 8.8, PL1)
    _shade_dither(cv, cx - 12, cy - 8, cx + 12, cy + 2, {PL1}, PL2, 2)
    # Dirt-caked dorsal crest & scars
    for sx in range(cx - 10, cx + 8, 4):
        thick_line(cv, sx, cy - 6, sx - 2, cy - 9, 0, OX2)
    thick_line(cv, cx - 6, cy - 2, cx + 4, cy - 3, 0, BR0)

    # Rear leg bracing
    fill_ellipse(cv, cx - 9, cy + 9, 4.5, 3.2, OX0)
    thick_line(cv, cx - 11, cy + 10, cx - 14, gy - 1, 1, PL1)

    # Blind wedge head (NO eyes — sensory snout ring!)
    hx = cx + 14
    hy = cy + (1 if frame == 3 else -2)
    fill_poly(cv, [(cx + 6, cy - 6), (hx + 6, hy - 2), (hx + 8, hy + 3), (cx + 7, cy + 7)], PL1)
    fill_poly(cv, [(cx + 8, cy - 4), (hx + 4, hy - 1), (hx + 4, hy + 2), (cx + 8, cy + 3)], PL2)
    # Star-nosed fleshy tendrils
    for ang_y in (-3, -1, 1, 3):
        thick_line(cv, hx + 6, hy + ang_y // 2, hx + 10, hy + ang_y, 0, OX4)
    cv.px(hx + 6, hy, OX3)
    # Open maw during charge/swipe
    if frame in (2, 3):
        fill_poly(cv, [(hx + 1, hy + 2), (hx + 6, hy + 3), (hx + 4, hy + 6)], VOID)
        cv.px(hx + 4, hy + 3, BONE)
        cv.px(hx + 3, hy + 5, BONE)

    # Massive spade foreclaws (raised slash on f2, low plow on f3, pulled back on f4)
    if frame == 2:
        fill_poly(cv, [(cx + 8, cy - 2), (cx + 19, cy - 12), (cx + 25, cy - 6), (cx + 14, cy + 4)], BR0)
        fill_poly(cv, [(cx + 11, cy - 2), (cx + 19, cy - 10), (cx + 22, cy - 7), (cx + 14, cy)], BR1)
        for k in range(3):
            thick_line(cv, cx + 20 + k, cy - 9 + k * 3, cx + 28, cy - 12 + k * 4, 0, BONE)
        # Subtle motion scratch arcs
        thick_line(cv, cx + 24, cy - 15, cx + 30, cy - 4, 0, VG3)
    elif frame == 3:
        fill_poly(cv, [(cx + 8, cy + 3), (cx + 22, cy + 2), (cx + 24, cy + 8), (cx + 10, cy + 10)], BR0)
        for k in range(3):
            thick_line(cv, cx + 21, cy + 3 + k * 2, cx + 29, cy + 4 + k * 2, 0, BONE)
        # Kicked soil trail behind charge
        disc(cv, cx - 18, gy - 3, 1, OX2)
        disc(cv, cx - 22, gy - 5, 1, BR0)
    else:
        fill_poly(cv, [(cx + 5, cy + 2), (cx + 15, cy + 7), (cx + 13, cy + 12), (cx + 4, cy + 8)], BR0)
        for k in range(3):
            thick_line(cv, cx + 13, cy + 8 + k, cx + 18, cy + 10 + k, 0, BONE)

    add_outline(cv)
    return cv


def build_mole_sheet() -> Canvas:
    sheet = Canvas(56 * 6, 44)
    for f in range(6):
        blit(sheet, _draw_mole_frame(f), f * 56, 0)
    return sheet


# ------------------------------------------------------------------ 3. Bat (5 frames, 32x24 -> 64x48 — SMALL ordinary bat!)


def _draw_bat_frame(frame: int) -> Canvas:
    cv = Canvas(32, 24)
    if frame == 4:
        # Crumpled wing corpse on ground
        fill_ellipse(cv, 16, 19, 8, 3.2, OX1)
        fill_poly(cv, [(9, 20), (4, 15), (12, 16), (14, 21)], PL1)
        fill_poly(cv, [(22, 20), (27, 16), (20, 15), (18, 21)], PL1)
        thick_line(cv, 6, 16, 12, 18, 0, BONE)
        thick_line(cv, 25, 16, 19, 18, 0, BONE)
        cv.px(16, 18, OX2)
        add_outline(cv)
        return cv

    cx, cy = 16, 12
    if frame == 3:
        # Tucked dive-bomb arrow silhouette
        fill_poly(cv, [(16, 6), (8, 12), (12, 18), (16, 16), (20, 18), (24, 12)], PL0)
        fill_poly(cv, [(16, 7), (10, 12), (13, 16), (16, 14), (19, 16), (22, 12)], PL1)
        thick_line(cv, 10, 11, 14, 7, 0, VG3)
        thick_line(cv, 22, 11, 18, 7, 0, VG3)
        fill_ellipse(cv, 16, 14, 3.2, 4.0, OX1)
        # Ears & fang glints downward
        cv.px(14, 17, OX2)
        cv.px(18, 17, OX2)
        cv.px(15, 15, BONE)
        cv.px(17, 15, BONE)
        add_outline(cv)
        return cv

    # Wing flap frames f0 (high up), f1 (mid spread), f2 (low downstroke)
    wing_tip_y = (3, 10, 18)[frame]
    wing_mid_y = (6, 9, 16)[frame]
    body_y = (13, 11, 10)[frame]
    for side in (-1, 1):
        pts = [
            (cx + side * 2, body_y),
            (cx + side * 8, wing_mid_y),
            (cx + side * 14, wing_tip_y),
            (cx + side * 11, wing_tip_y + 5 if frame != 2 else 21),
            (cx + side * 7, wing_mid_y + 5 if frame != 2 else 19),
            (cx + side * 3, body_y + 4),
        ]
        fill_poly(cv, pts, PL0)
        fill_poly(cv, [pts[0], pts[1], pts[2], pts[4], pts[5]], PL1)
        # Bone wing spars
        thick_line(cv, cx + side * 2, body_y, cx + side * 8, wing_mid_y, 0, BR0)
        thick_line(cv, cx + side * 8, wing_mid_y, cx + side * 14, wing_tip_y, 0, BR1)
        thick_line(cv, cx + side * 8, wing_mid_y, cx + side * 11, wing_tip_y + 4 if frame != 2 else 20, 0, PL2)
        cv.px(cx + side * 14, wing_tip_y, BONE)

    # Small furry body & tufted ears
    fill_ellipse(cv, cx, body_y + 1, 3.2, 4.0, OX1)
    fill_ellipse(cv, cx, body_y, 2.2, 2.6, OX2)
    cv.px(cx - 2, body_y - 3, OX1)
    cv.px(cx + 2, body_y - 3, OX1)
    # Pale pinpoint eyes (tiny, eerie)
    cv.px(cx - 1, body_y, BONE)
    cv.px(cx + 1, body_y, BONE)
    # Tiny snout & claws
    cv.px(cx, body_y + 2, OX4)
    cv.px(cx - 1, body_y + 5, BR0)
    cv.px(cx + 1, body_y + 5, BR0)
    add_outline(cv)
    return cv


def build_bat_sheet() -> Canvas:
    sheet = Canvas(32 * 5, 24)
    for f in range(5):
        blit(sheet, _draw_bat_frame(f), f * 32, 0)
    return sheet


# ------------------------------------------------------------------ 4. Guard Carapace (6 frames, 72x72 -> 144x144)
# ZERO HUMAN SILHOUETTE: collapsed empty riot-armor shell dragged sideways by
# writhing dark tendrils gripping a crackling jagged baton.


def _draw_guard_frame(frame: int) -> Canvas:
    cv = Canvas(72, 72)
    gy = 69

    if frame == 5:
        # Collapsed hollow armor shell & dropped baton
        fill_poly(cv, [(12, 66), (18, 52), (34, 49), (50, 56), (56, 66)], PL1)
        fill_poly(cv, [(16, 63), (22, 54), (36, 52), (48, 58), (50, 64)], PL2)
        # Empty dark interior cavity where no body exists
        fill_ellipse(cv, 32, 59, 9, 5, VOID)
        # Cracked riot visor plate lying sideways
        fill_poly(cv, [(46, 56), (59, 54), (61, 63), (48, 65)], VG1)
        thick_line(cv, 50, 55, 56, 64, 0, VOID)
        thick_line(cv, 48, 59, 59, 58, 0, VG3)
        # Spilled dark tendrils
        tapered_curve(cv, [(29, 60), (20, 66), (10, 68)], 2.2, 0.5, OX1)
        tapered_curve(cv, [(36, 60), (44, 67), (54, 68)], 2.0, 0.5, OX2)
        # Dropped cracked baton
        thick_line(cv, 4, 66, 22, 64, 2, BR0)
        cv.px(22, 64, BONE)
        add_outline(cv)
        return cv

    lurch = (0, 2, -4, 3, -5)[frame]
    dip = (0, 2, -3, 6, 3)[frame]
    cx = 33 + lurch
    cy = 40 + dip

    # Crawling mass of dark oxblood tendrils (replaces legs — ZERO humanoid stance!)
    tendrils = [
        [(cx - 12, cy + 8), (cx - 22, cy + 16), (cx - 25, gy)],
        [(cx - 6, cy + 11), (cx - 14, cy + 20), (cx - 12, gy)],
        [(cx + 2, cy + 12), (cx + 1, cy + 22), (cx + 5, gy)],
        [(cx + 10, cy + 9), (cx + 18, cy + 19), (cx + 22, gy)],
        [(cx - 16, cy + 2), (cx - 25, cy + 10), (cx - 29, gy - 2)],
    ]
    for i, pts in enumerate(tendrils):
        # Animate gait ripple
        off = int(round(math.sin(frame * 1.9 + i * 1.3) * 2))
        shifted = [pts[0], (pts[1][0] + off, pts[1][1]), (pts[2][0] + (off if frame != 2 else 0), pts[2][1])]
        tapered_curve(cv, shifted, 3.0 if i % 2 == 0 else 2.2, 0.9, OX1 if i % 2 == 0 else OX2)
        # Faint bruised-flesh ridge
        thick_line(cv, shifted[0][0], shifted[0][1], shifted[1][0], shifted[1][1], 0, OX3)

    # Asymmetric hunchbacked empty riot carapace (tilted sideways, wide & crab-like)
    hull = [
        (cx - 20, cy - 2),
        (cx - 14, cy - 16),
        (cx + 2, cy - 20),
        (cx + 16, cy - 13),
        (cx + 20, cy - 1),
        (cx + 13, cy + 11),
        (cx - 12, cy + 12),
    ]
    fill_poly(cv, hull, PL0)
    fill_poly(cv, [(x + 1, y + 1) for x, y in hull[:-1]] + [(cx - 10, cy + 10)], PL1)
    _shade_dither(cv, cx - 18, cy - 19, cx + 18, cy + 2, {PL1}, PL2, 2)

    # Broken steel shoulder baffles bolted askew (non-symmetrical monster hulk)
    fill_poly(cv, [(cx - 23, cy - 9), (cx - 11, cy - 21), (cx - 4, cy - 12), (cx - 16, cy)], PL2)
    thick_line(cv, cx - 22, cy - 9, cx - 11, cy - 20, 0, VG3)
    fill_poly(cv, [(cx + 8, cy - 21), (cx + 22, cy - 13), (cx + 18, cy - 3), (cx + 6, cy - 11)], PL1)
    thick_line(cv, cx + 9, cy - 20, cx + 21, cy - 13, 0, VG3)

    # Shattered empty visor slot bolted across the chest cavity (no head on top!)
    fill_poly(cv, [(cx - 5, cy - 9), (cx + 12, cy - 7), (cx + 11, cy + 2), (cx - 6, cy + 1)], VOID)
    fill_poly(cv, [(cx - 4, cy - 8), (cx + 11, cy - 6), (cx + 10, cy - 2), (cx - 4, cy - 3)], VG1)
    # Faint cold security slit peeking inside hollow rib-bars
    thick_line(cv, cx - 3, cy - 4, cx + 9, cy - 3, 0, VG3)
    cv.px(cx + 3, cy - 4, BONE)
    for rx in (cx - 1, cx + 4, cx + 8):
        thick_line(cv, rx, cy - 8, rx - 1, cy + 2, 0, PL2)

    # Spilling tendrils oozing out top neck collar (shows armor is hollow!)
    tapered_curve(cv, [(cx - 4, cy - 17), (cx - 8, cy - 27), (cx - 3, cy - 31)], 2.2, 0.5, OX1)
    tapered_curve(cv, [(cx + 2, cy - 18), (cx + 7, cy - 26), (cx + 13, cy - 24)], 1.8, 0.5, OX3)
    # Broken collar bolts
    for bx, by in [(cx - 10, cy - 13), (cx + 14, cy - 6), (cx - 9, cy + 7), (cx + 10, cy + 6)]:
        cv.px(bx, by, BR1)

    # Extra-long tendril arm gripping jagged crackling shock-baton
    if frame == 2:
        # High telegraph wind-up, sparking baton overhead
        arm = [(cx + 16, cy - 6), (cx + 20, cy - 20), (cx + 12, cy - 28)]
        b0, b1 = (cx + 12, cy - 28), (cx + 26, cy - 36)
    elif frame == 3:
        # Heavy downward baton slam
        arm = [(cx + 16, cy - 2), (cx + 22, cy + 6), (cx + 24, cy + 16)]
        b0, b1 = (cx + 21, cy + 10), (cx + 27, gy - 2)
    elif frame == 4:
        # Stagger recoil
        arm = [(cx + 14, cy - 2), (cx + 19, cy - 9), (cx + 16, cy - 17)]
        b0, b1 = (cx + 14, cy - 15), (cx + 4, cy - 25)
    else:
        # Dragged forward menacingly
        arm = [(cx + 15, cy - 1), (cx + 23, cy + 5), (cx + 26, cy + 12)]
        b0, b1 = (cx + 23, cy + 10), (cx + 30, cy - 7 + (2 if frame == 1 else 0))

    tapered_curve(cv, arm, 2.8, 1.4, OX2)
    thick_line(cv, b0[0], b0[1], b1[0], b1[1], 2, PL1)
    thick_line(cv, b0[0], b0[1], b1[0], b1[1], 1, BR0)
    thick_line(cv, b0[0], b0[1], b1[0], b1[1], 0, BR1)
    # Jagged shock prongs + cold static sparks (telegraph/slam)
    if frame in (2, 3):
        for sp in [(-4, -3), (3, -4), (4, 3), (-3, 4)]:
            thick_line(cv, b1[0], b1[1], b1[0] + sp[0], b1[1] + sp[1], 0, BONE)
        if frame == 3:
            # Ground impact arcs
            thick_line(cv, b1[0] - 8, gy - 1, b1[0] + 4, gy - 5, 0, VG3)
            thick_line(cv, b1[0] - 10, gy - 2, b1[0] - 2, gy - 9, 0, BONE)
    else:
        cv.px(b1[0], b1[1], BONE)
        cv.px(b1[0] - 1, b1[1] + 1, VG3)

    add_outline(cv)
    return cv


def build_guard_carapace_sheet() -> Canvas:
    sheet = Canvas(72 * 6, 72)
    for f in range(6):
        blit(sheet, _draw_guard_frame(f), f * 72, 0)
    return sheet


# ------------------------------------------------------------------ 5. Scientist Husk (6 frames, 64x64 -> 128x128)
# ZERO HUMAN SILHOUETTE: hunched cracked glass specimen-vat fused with fungal
# tendrils, striding on brass surgical calipers with a protruding needle injector.


def _draw_scientist_frame(frame: int) -> Canvas:
    cv = Canvas(64, 64)
    gy = 61

    if frame == 5:
        # Shattered glass vat & spilled dark fungal mass
        fill_ellipse(cv, 32, 56, 20, 4.5, VG1)
        fill_ellipse(cv, 31, 56, 14, 3.0, VG2)
        # Collapsed brass caliper legs splayed flat
        thick_line(cv, 10, 58, 25, 49, 1, BR0)
        thick_line(cv, 52, 59, 38, 49, 1, BR0)
        # Broken glass shards
        fill_poly(cv, [(18, 53), (24, 42), (30, 53)], PL2)
        fill_poly(cv, [(33, 54), (40, 44), (45, 55)], VG3)
        thick_line(cv, 22, 46, 24, 51, 0, BONE)
        thick_line(cv, 39, 46, 40, 52, 0, BONE)
        # Spilled coiled fungal tendrils
        tapered_curve(cv, [(26, 53), (31, 47), (38, 51)], 2.2, 0.6, OX3)
        # Detached injector needle
        thick_line(cv, 44, 54, 58, 51, 0, BONE)
        add_outline(cv)
        return cv

    shift = (0, 2, -2, 2, -4)[frame]
    bob = (0, -2, 1, 2, -3)[frame]
    cx = 30 + shift
    cy = 31 + bob

    # 3 Brass surgical caliper legs (spider-tripod base — ZERO human legs!)
    legs = [
        [(cx - 12, cy + 10), (cx - 21, cy + 19), (cx - 24, gy)],
        [(cx - 2, cy + 13), (cx - 6, cy + 23), (cx - 2, gy)],
        [(cx + 10, cy + 11), (cx + 17, cy + 20), (cx + 21, gy)],
    ]
    for i, lpts in enumerate(legs):
        sw = (2 if (frame + i) % 2 == 0 else -2) if frame in (0, 1) else 0
        mid = (lpts[1][0] + sw, lpts[1][1])
        foot = (lpts[2][0] + sw, lpts[2][1])
        thick_line(cv, lpts[0][0], lpts[0][1], mid[0], mid[1], 1, BR0)
        thick_line(cv, mid[0], mid[1], foot[0], foot[1], 0, BR1)
        disc(cv, mid[0], mid[1], 1, PL2)
        cv.px(foot[0], foot[1], BONE)

    # Lower brass boiler ring / specimen base
    fill_ellipse(cv, cx, cy + 12, 15, 5.2, BR0)
    fill_ellipse(cv, cx, cy + 10, 13, 3.6, PL1)
    thick_line(cv, cx - 12, cy + 10, cx + 12, cy + 10, 0, BR1)

    # Hunched tilted glass specimen vat (cylindrical bell-jar, NOT a head/torso)
    fill_poly(cv, [(cx - 13, cy + 10), (cx - 15, cy - 11), (cx - 8, cy - 19), (cx + 7, cy - 18), (cx + 13, cy - 8), (cx + 12, cy + 10)], VG0)
    # Bile/verdigris toxic fluid sloshing inside
    fluid_top = cy - (6 if frame == 2 else (2 if frame == 3 else 4))
    fill_poly(cv, [(cx - 12, cy + 9), (cx - 13, fluid_top), (cx + 11, fluid_top + 1), (cx + 11, cy + 9)], VG1)
    _shade_dither(cv, cx - 12, fluid_top, cx + 11, cy + 9, {VG1}, VG2, 2)
    # Fungal horror core floating inside the jar (non-human bulbous colony)
    fill_ellipse(cv, cx - 1, cy + 1, 7.5, 9.0, OX1)
    fill_ellipse(cv, cx, cy - 1, 5.8, 7.0, OX2)
    tapered_curve(cv, [(cx - 3, cy - 7), (cx + 3, cy - 12), (cx + 6, cy - 9)], 1.6, 0.5, OX3)
    tapered_curve(cv, [(cx + 2, cy - 2), (cx - 5, cy + 2), (cx - 9, cy + 6)], 1.4, 0.4, OX4)
    # Subtle glass specular glare & cracks
    thick_line(cv, cx - 10, cy - 12, cx - 10, cy + 5, 0, VG3)
    thick_line(cv, cx - 9, cy - 11, cx - 9, cy - 5, 0, BONE)
    if frame in (2, 4):
        # Pressure fracture + escaping toxic fumes
        thick_line(cv, cx + 4, cy - 13, cx + 8, cy - 6, 0, BONE)
        thick_line(cv, cx + 8, cy - 6, cx + 5, cy + 2, 0, BONE)
        for bx, by in [(cx + 10, cy - 16), (cx + 13, cy - 20), (cx + 6, cy - 22)]:
            disc(cv, bx, by, 1, VG3)
    # Top rusted cap & dangling pressure hoses
    fill_ellipse(cv, cx, cy - 17, 10, 3.2, PL1)
    thick_line(cv, cx - 9, cy - 17, cx + 9, cy - 17, 0, BR1)
    tapered_curve(cv, [(cx - 7, cy - 18), (cx - 17, cy - 13), (cx - 18, cy + 1), (cx - 13, cy + 9)], 1.4, 0.8, OX1)
    tapered_curve(cv, [(cx + 6, cy - 18), (cx + 16, cy - 16), (cx + 18, cy - 4)], 1.2, 0.8, BR0)

    # Protruding surgical syringe / needle-injector arm
    if frame == 2:
        # Pressurized pullback telegraph
        n0, n1 = (cx + 9, cy + 1), (cx + 22, cy - 2)
        tip = (cx + 29, cy - 4)
        glow_r = 2
    elif frame == 3:
        # Long dart-injection thrust!
        n0, n1 = (cx + 10, cy + 1), (cx + 23, cy + 1)
        tip = (cx + 28, cy + 1)
        glow_r = 1
    else:
        n0, n1 = (cx + 10, cy + 2), (cx + 21, cy + 5)
        tip = (cx + 27, cy + 7)
        glow_r = 0

    thick_line(cv, n0[0], n0[1], n1[0], n1[1], 2, PL1)
    thick_line(cv, n0[0], n0[1], n1[0], n1[1], 1, VG2)
    thick_line(cv, n1[0], n1[1], tip[0], tip[1], 0, BONE)
    if glow_r > 0:
        disc(cv, tip[0], tip[1], glow_r, VG3)
        cv.px(tip[0], tip[1], BONE)

    add_outline(cv)
    return cv


def build_scientist_husk_sheet() -> Canvas:
    sheet = Canvas(64 * 6, 64)
    for f in range(6):
        blit(sheet, _draw_scientist_frame(f), f * 64, 0)
    return sheet


# ------------------------------------------------------------------ 6. Regular Rat (5 frames, 40x28 -> 80x56)


def _draw_regular_rat_frame(frame: int) -> Canvas:
    cv = Canvas(40, 28)
    gy = 25

    if frame == 4:
        # Limp dead cellar rat
        fill_ellipse(cv, 21, 22, 10, 3.8, OX1)
        fill_ellipse(cv, 21, 21, 8, 2.5, PL1)
        tapered_curve(cv, [(12, 22), (6, 24), (2, 23)], 1.0, 0.3, OX3)
        fill_ellipse(cv, 30, 23, 4.2, 2.4, PL1)
        cv.px(33, 24, OX4)
        cv.px(25, 24, OX0)
        cv.px(17, 24, OX0)
        add_outline(cv)
        return cv

    lunge = 3 if frame == 3 else 0
    bob = -1 if frame == 1 else (1 if frame == 2 else 0)
    cx = 20 + lunge
    cy = 18 + bob

    # Long bare segmented tail
    tw = -2 if frame == 1 else (2 if frame == 2 else 0)
    tapered_curve(cv, [(cx - 9, cy + 1), (cx - 15, cy - 1 + tw), (cx - 19, cy + 3 - tw)], 1.2, 0.3, OX3)

    # Scrawny legs
    sw = (-2, 2, -1, 3)[frame]
    thick_line(cv, cx - 5, cy + 4, cx - 6 + sw, gy, 0, OX2)
    thick_line(cv, cx + 4, cy + 4, cx + 6 - sw, gy, 0, OX2)

    # Hunched emaciated torso with visible spine bumps
    fill_ellipse(cv, cx - 1, cy + 1, 9.5, 5.2, OX1)
    fill_ellipse(cv, cx, cy, 8.2, 4.0, PL1)
    _shade_dither(cv, cx - 7, cy - 4, cx + 7, cy + 1, {PL1}, PL2, 2)
    for rx in (cx - 5, cx - 1, cx + 3):
        cv.px(rx, cy - 3, BR0)

    # Pointed head & ears
    hx = cx + 9
    hy = cy - (2 if frame == 3 else 0)
    fill_poly(cv, [(cx + 4, cy - 4), (hx + 5, hy + 1), (hx + 4, hy + 3), (cx + 4, cy + 4)], PL1)
    disc(cv, cx + 7, cy - 5, 1, OX2)
    cv.px(cx + 7, cy - 5, OX3)
    cv.px(hx + 4, hy + 1, OX4)  # damp snout
    cv.px(hx + 1, hy, BONE)     # tiny pale eye
    if frame == 3:
        fill_poly(cv, [(hx + 1, hy + 2), (hx + 5, hy + 3), (hx + 2, hy + 5)], VOID)
        cv.px(hx + 4, hy + 2, BONE)
        cv.px(hx + 3, hy + 4, BONE)

    add_outline(cv)
    return cv


def build_regular_rat_sheet() -> Canvas:
    sheet = Canvas(40 * 5, 28)
    for f in range(5):
        blit(sheet, _draw_regular_rat_frame(f), f * 40, 0)
    return sheet


# ------------------------------------------------------------------ 7. Cannibal Apex Rat (6 frames, 64x44 -> 128x88)


def _draw_apex_rat_frame(frame: int) -> Canvas:
    cv = Canvas(64, 44)
    gy = 41

    if frame == 5:
        # Splayed bloated corpse
        fill_ellipse(cv, 32, 35, 19, 6.2, OX1)
        fill_ellipse(cv, 31, 34, 16, 4.8, OX2)
        for sx in (20, 26, 32, 38):
            thick_line(cv, sx, 30, sx - 2, 26, 0, BONE)
        tapered_curve(cv, [(14, 36), (6, 39), (2, 37)], 2.2, 0.5, OX3)
        fill_poly(cv, [(45, 32), (57, 36), (55, 40), (44, 38)], PL1)
        thick_line(cv, 54, 36, 58, 39, 0, BONE)
        add_outline(cv)
        return cv

    shift = (0, 2, 1, 5, -4)[frame]
    bob = (0, -2, 2, -1, -2)[frame]
    cx = 28 + shift
    cy = 25 + bob

    # Heavy whip-thick segmented scarred tail
    tw = -3 if frame == 1 else (3 if frame == 3 else 0)
    tapered_curve(cv, [(cx - 14, cy + 3), (cx - 23, cy + tw), (cx - 27, cy + 7 - tw)], 2.6, 0.6, OX2)
    cv.px(cx - 20, cy + tw // 2, OX4)

    # Thick clawed haunches & forelimbs
    sw = (-3, 3, 0, 5, -3)[frame]
    thick_line(cv, cx - 10, cy + 8, cx - 13 + sw, gy - 1, 2, OX1)
    thick_line(cv, cx - 13 + sw, gy - 1, cx - 10 + sw, gy, 1, BR0)
    thick_line(cv, cx + 8, cy + 8, cx + 11 - sw, gy - 1, 2, OX1)
    thick_line(cv, cx + 11 - sw, gy - 1, cx + 15 - sw, gy, 1, BONE)

    # Bloated ribbed cannibal torso — clearly hulking vs Regular Rat
    fill_ellipse(cv, cx - 1, cy + 2, 16.5, 11.2, OX1)
    fill_ellipse(cv, cx, cy, 14.5, 9.2, OX2)
    _shade_dither(cv, cx - 13, cy - 8, cx + 12, cy + 2, {OX2}, PL2, 2)
    # Jagged exposed dorsal spines!
    for i, sx in enumerate(range(cx - 12, cx + 8, 5)):
        sh = 6 + (i % 2) * 2
        fill_poly(cv, [(sx - 1, cy - 7), (sx + 1, cy - 7 - sh), (sx + 3, cy - 6)], BR1 if i % 2 == 0 else BONE)
    # Rib / gorge scars on flank
    for ry in (cy + 1, cy + 4):
        thick_line(cv, cx - 8, ry, cx + 4, ry + 1, 0, OX4)
    cv.px(cx - 3, cy + 2, VG3)

    # Oversized snapping skull-snout with double fang jaw
    hx = cx + 15
    hy = cy + (3 if frame == 2 else (-2 if frame == 3 else 0))
    fill_poly(cv, [(cx + 8, cy - 9), (hx + 10, hy - 3), (hx + 12, hy + 2), (cx + 9, cy + 7)], PL1)
    fill_poly(cv, [(cx + 10, cy - 7), (hx + 9, hy - 2), (hx + 9, hy + 1), (cx + 10, cy + 1)], PL2)
    # Notched tattered ear
    fill_poly(cv, [(cx + 10, cy - 8), (cx + 13, cy - 15), (cx + 16, cy - 7)], OX2)
    cv.px(cx + 13, cy - 13, OX4)
    # Pinpoint pale eye
    cv.px(hx + 2, hy - 3, BONE)

    # Wide hinged jaw on FEEDING (f2) and LUNGE (f3)
    jaw_open = 8 if frame == 2 else (7 if frame == 3 else 3)
    fill_poly(cv, [(hx + 1, hy + 1), (hx + 11, hy + 1), (hx + 8, hy + 2 + jaw_open), (hx - 1, hy + 3 + jaw_open // 2)], VOID)
    # Lower jaw bone
    thick_line(cv, hx - 1, hy + 4 + jaw_open // 2, hx + 10, hy + 2 + jaw_open, 1, OX3)
    # Double jagged fangs
    for fx in (hx + 4, hx + 8):
        thick_line(cv, fx, hy + 1, fx + 1, hy + 4, 0, BONE)
        thick_line(cv, fx - 1, hy + 1 + jaw_open, fx, hy - 2 + jaw_open, 0, BONE)
    # Prey tail clamped between jaws during feeding frame 2
    if frame == 2:
        tapered_curve(cv, [(hx + 8, hy + 5), (hx + 14, hy + 7), (hx + 17, hy + 12)], 1.0, 0.3, OX4)
        cv.px(hx + 10, hy + 6, PL2)

    add_outline(cv)
    return cv


def build_apex_rat_sheet() -> Canvas:
    sheet = Canvas(64 * 6, 44)
    for f in range(6):
        blit(sheet, _draw_apex_rat_frame(f), f * 64, 0)
    return sheet


# ------------------------------------------------------------------ Preview contact sheet & main


def build_preview(specs: list[tuple[str, Path, tuple[int, int]]]) -> None:
    row_h = 178
    W = 1040
    H = 60 + row_h * len(specs) + 46
    sheet = Image.new("RGB", (W, H), PALETTE_RGB[0])
    draw = ImageDraw.Draw(sheet)
    draw.text((24, 16), "PHASE B -- UNDERGROUND NON-HUMAN ENEMIES (2x NEAREST, BASE 16 PALETTE, ZERO HUMAN SILHOUETTES)", fill=PALETTE_RGB[15])

    y = 48
    for name, path, (cw, ch) in specs:
        img = Image.open(path).convert("RGBA")
        draw.text((24, y), f"{name}  [{img.width}x{img.height}, cell {cw}x{ch}, {img.width // cw} frames]", fill=PALETTE_RGB[12])
        mat = checker_mat(img.width, img.height, 8)
        mat.paste(img, (0, 0), img)
        sheet.paste(mat, (24, y + 20))
        draw.rectangle([23, y + 19, 24 + img.width, y + 20 + img.height], outline=PALETTE_RGB[7])
        for i in range(1, img.width // cw):
            lx = 24 + i * cw
            draw.line([(lx, y + 20), (lx, y + 20 + img.height)], fill=PALETTE_RGB[5])
        y += row_h

    # Base 16 palette bar
    for i, rgb in enumerate(PALETTE_RGB):
        px = 24 + i * 62
        draw.rectangle([px, H - 38, px + 54, H - 20], fill=rgb, outline=PALETTE_RGB[7])
        draw.text((px + 2, H - 18), f"{i:02d}", fill=PALETTE_RGB[15])

    PREVIEW_PATH.parent.mkdir(parents=True, exist_ok=True)
    sheet.save(PREVIEW_PATH, format="PNG")


def main() -> None:
    ENEMY_DIR.mkdir(parents=True, exist_ok=True)
    specs = [
        ("roach_sheet", build_roach_sheet(), ENEMY_DIR / "roach_sheet.png", (400, 64), (80, 64)),
        ("mole_sheet", build_mole_sheet(), ENEMY_DIR / "mole_sheet.png", (672, 88), (112, 88)),
        ("bat_sheet", build_bat_sheet(), ENEMY_DIR / "bat_sheet.png", (320, 48), (64, 48)),
        ("guard_carapace_sheet", build_guard_carapace_sheet(), ENEMY_DIR / "guard_carapace_sheet.png", (864, 144), (144, 144)),
        ("scientist_husk_sheet", build_scientist_husk_sheet(), ENEMY_DIR / "scientist_husk_sheet.png", (768, 128), (128, 128)),
        ("regular_rat_sheet", build_regular_rat_sheet(), ENEMY_DIR / "regular_rat_sheet.png", (400, 56), (80, 56)),
        ("apex_rat_sheet", build_apex_rat_sheet(), ENEMY_DIR / "apex_rat_sheet.png", (768, 88), (128, 88)),
    ]
    for name, cv, out_path, exp_sz, cell_sz in specs:
        img = upscale_nearest(cv.to_image(opaque_rgb=False), SPR_SCALE)
        img.save(out_path, format="PNG")
        stats = verify_asset(out_path, exp_sz, SPR_SCALE, is_bg=False, allow_crimson=False, cell_size=cell_sz)
        print(f"OK {name}: {stats}")

    build_preview([(s[0], s[2], s[4]) for s in specs])
    print(f"PREVIEW: {PREVIEW_PATH}")


if __name__ == "__main__":
    main()
