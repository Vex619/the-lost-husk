#!/usr/bin/env python3
"""Deterministic indexed pixel-art generator for Phase 5 Wave 2 X-Dimension enemies,
The Unlit Choir portal boss, and XDimensionPortal.

Reuses the monochrome-safe 8-color high-luminance palette from build_phase2_xdim_art.py
(strictly <= 10 opaque colors, ZERO black-on-black, crisp negative-space limb/segment
separation, SPR_SCALE = 2 nearest-neighbor upscale).

Outputs 8 sprite sheets into assets/art/ch01/xdim/:
  - grief_lantern_sheet.png     40x48 native ->  80x96/fr  ->  480x96  (hframes=6)
  - ash_weaver_sheet.png        46x42 native ->  92x84/fr  ->  552x84  (hframes=6)
  - bellows_maw_sheet.png       48x44 native ->  96x88/fr  ->  576x88  (hframes=6)
  - hollow_diver_sheet.png      42x52 native ->  84x104/fr ->  504x104 (hframes=6)
  - borrowed_face_sheet.png     40x50 native ->  80x100/fr ->  480x100 (hframes=6)
  - grave_tender_sheet.png      50x42 native -> 100x84/fr  ->  600x84  (hframes=6)
  - unlit_choir_boss_sheet.png  96x64 native -> 192x128/fr -> 1152x128 (hframes=6)
  - x_dim_portal_sheet.png      48x64 native ->  96x128/fr ->  384x128 (hframes=4)
"""

from __future__ import annotations

import math
import sys
from pathlib import Path

from PIL import Image

PROJECT_ROOT = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(PROJECT_ROOT / "tools"))

from build_phase2_xdim_art import (  # noqa: E402
    ASH_MID,
    BONE_LIGHT,
    CHALK_HIGH,
    OUTLINE,
    OUT_DIR,
    SIGNAL_PALE,
    SLATE_DARK,
    SPR_SCALE,
    VERDIGRIS_MID,
    VOID_BODY,
    XDIM_PALETTE_SET,
    XDimCanvas,
    _outline_segment,
    _shade_dither,
    add_outline,
    blit,
    disc as _raw_disc,
    fill_ellipse,
    fill_poly,
    tapered_curve,
    thick_line as _raw_thick_line,
    upscale_nearest,
)


def disc(cv: XDimCanvas, cx: float, cy: float, r: float, c: int) -> None:
    _raw_disc(cv, int(round(cx)), int(round(cy)), 0 if r < 1.35 else int(round(r)), c)


def thick_line(cv: XDimCanvas, x0: float, y0: float, x1: float, y1: float, r: float, c: int) -> None:
    _raw_thick_line(cv, x0, y0, x1, y1, 0 if r < 1.35 else int(round(r - 0.3)), c)


# ------------------------------------------------------------------ 1. Grief Lantern (6f, 40x48 -> 80x96)


def _draw_grief_lantern_frame(frame: int) -> XDimCanvas:
    """Inverted hanging bulbous sac suspended by knotted ceiling tendrils.
    Deliberately organic and inverted so it NEVER reads like upright stone RestCheckpoint.
    """
    cv = XDimCanvas(40, 48)
    sway = (-2 if frame == 1 else (2 if frame == 4 else (1 if frame == 3 else 0)))
    cx = 20 + sway
    dropout = frame == 2
    surge = frame in (3, 4)
    recoil = frame == 5

    # Ceiling knotted tendrils suspending the inverted sac
    def draw_roots(s: XDimCanvas) -> None:
        tapered_curve(s, [(20, 1), (18, 7), (cx - 4, 15)], 2.2, 1.3, SLATE_DARK)
        tapered_curve(s, [(20, 1), (23, 8), (cx + 4, 15)], 2.0, 1.2, VERDIGRIS_MID)
        tapered_curve(s, [(15, 2), (14, 10), (cx - 8, 19)], 1.4, 0.9, ASH_MID)
        tapered_curve(s, [(25, 2), (26, 9), (cx + 8, 19)], 1.4, 0.9, ASH_MID)
        fill_ellipse(s, 20, 2, 7.0, 2.2, SLATE_DARK)
        fill_ellipse(s, 20, 2, 4.5, 1.4, BONE_LIGHT)

    _outline_segment(cv, draw_roots)

    # Inverted teardrop bulbous membrane sac (wider at bottom, narrowing up to knotted stem)
    sac_y = 26 if not recoil else 23
    sac_rx = 9.0 if not surge else (10.5 if frame == 4 else 9.8)
    sac_ry = 11.0 if not recoil else 9.2

    def draw_sac(s: XDimCanvas) -> None:
        fill_ellipse(s, cx, sac_y, sac_rx, sac_ry, VOID_BODY)
        fill_ellipse(s, cx, sac_y - 4, sac_rx * 0.72, sac_ry * 0.62, SLATE_DARK)
        # External pale rib-cage bands separating the sac visually from any altar shape
        for ang_x in (-5.5, 0.0, 5.5):
            tapered_curve(
                s,
                [(cx + ang_x * 0.45, sac_y - sac_ry + 2), (cx + ang_x * 1.15, sac_y), (cx + ang_x * 0.55, sac_y + sac_ry - 2)],
                1.3,
                0.9,
                BONE_LIGHT if not dropout else ASH_MID,
            )
        _shade_dither(s, int(cx - sac_rx), int(sac_y - sac_ry), int(cx + sac_rx), int(sac_y + sac_ry), {VOID_BODY}, SLATE_DARK, 1)

        # Irregular off-center vertical slit-core (sputters dark on frame 2, surges on frames 3-4)
        slit_x = cx + (1 if frame % 2 == 1 else -1)
        if dropout:
            thick_line(s, slit_x, sac_y - 2, slit_x, sac_y + 4, 1.0, VERDIGRIS_MID)
            s.px(slit_x, sac_y + 1, ASH_MID)
        else:
            core_h = 6.5 if surge else 4.8
            core_w = 3.0 if surge else 2.1
            fill_ellipse(s, slit_x, sac_y + 2, core_w + 1.0, core_h + 1.0, ASH_MID)
            fill_ellipse(s, slit_x, sac_y + 2, core_w, core_h, CHALK_HIGH)
            thick_line(s, slit_x, sac_y - core_h + 4, slit_x, sac_y + core_h - 1, 1.0, SIGNAL_PALE)

    _outline_segment(cv, draw_sac)

    # Trailing broken droop tendrils dangling underneath (never flat altar base)
    def draw_drips(s: XDimCanvas) -> None:
        base_y = int(sac_y + sac_ry - 1)
        splay = 3 if frame == 4 else 1
        tapered_curve(s, [(cx - 5, base_y), (cx - 7 - splay, base_y + 6), (cx - 5 - splay, base_y + 10)], 1.3, 0.7, BONE_LIGHT)
        tapered_curve(s, [(cx + 5, base_y), (cx + 7 + splay, base_y + 5), (cx + 6 + splay, base_y + 9)], 1.3, 0.7, BONE_LIGHT)
        if not recoil:
            tapered_curve(s, [(cx, base_y), (cx + (-1 if frame % 2 == 0 else 1), base_y + 7)], 1.1, 0.6, CHALK_HIGH if surge else ASH_MID)

    _outline_segment(cv, draw_drips)
    return cv


# ------------------------------------------------------------------ 2. Ash Weaver (6f, 46x42 -> 92x84)


def _draw_ash_weaver_frame(frame: int) -> XDimCanvas:
    cv = XDimCanvas(46, 42)
    bob = -1 if frame == 1 else (1 if frame == 3 else (2 if frame == 5 else 0))
    body_x = 23
    body_y = 19 + bob
    lunge = 3 if frame == 4 else 0
    curl = frame == 5

    # 6 clearly separated negative-space insectoid bone legs
    leg_angles_l = [(-13, -7), (-16, 2), (-12, 11)]
    leg_angles_r = [(13, -7), (16, 2), (12, 11)]
    phase = (-2, 2, -1) if frame % 2 == 0 else (2, -2, 1)

    for idx, (dx, dy) in enumerate(leg_angles_l):
        def draw_leg(s: XDimCanvas, dx=dx, dy=dy, p=phase[idx]) -> None:
            sc = 0.55 if curl else 1.0
            kx = body_x + int(dx * 0.68 * sc)
            ky = body_y + int(dy * 0.55 * sc) - (4 if not curl else 1) + p
            tx = body_x + int(dx * 1.15 * sc) - (2 if frame == 2 else 0)
            ty = body_y + int(dy * 1.05 * sc) + (5 if idx == 2 else 1) + lunge
            thick_line(s, body_x - 6, body_y + (idx - 1) * 3, kx, ky, 1.5, ASH_MID)
            thick_line(s, kx, ky, tx, ty, 1.2, BONE_LIGHT)
            disc(s, tx, ty, 1.2, SIGNAL_PALE)

        _outline_segment(cv, draw_leg)

    for idx, (dx, dy) in enumerate(leg_angles_r):
        def draw_leg(s: XDimCanvas, dx=dx, dy=dy, p=phase[idx]) -> None:
            sc = 0.55 if curl else 1.0
            kx = body_x + int(dx * 0.68 * sc)
            ky = body_y + int(dy * 0.55 * sc) - (4 if not curl else 1) - p
            tx = body_x + int(dx * 1.15 * sc) + (2 if frame == 3 else 0)
            ty = body_y + int(dy * 1.05 * sc) + (5 if idx == 2 else 1) + lunge
            thick_line(s, body_x + 6, body_y + (idx - 1) * 3, kx, ky, 1.5, ASH_MID)
            thick_line(s, kx, ky, tx, ty, 1.2, BONE_LIGHT)
            disc(s, tx, ty, 1.2, SIGNAL_PALE)

        _outline_segment(cv, draw_leg)

    # Separated upper head plate & bright pale spinneret abdomen
    def draw_abdomen(s: XDimCanvas) -> None:
        fill_ellipse(s, body_x, body_y - 4, 7.2, 6.4, SLATE_DARK)
        fill_ellipse(s, body_x, body_y - 5, 5.2, 4.4, VERDIGRIS_MID)
        fill_ellipse(s, body_x - 1, body_y - 6, 3.2, 2.2, BONE_LIGHT)
        # Spinning chalk sac underneath abdomen
        glow_col = SIGNAL_PALE if frame in (2, 3, 4) else CHALK_HIGH
        fill_ellipse(s, body_x, body_y + 4, 4.4, 3.6, BONE_LIGHT)
        fill_ellipse(s, body_x, body_y + 4, 2.6, 2.1, glow_col)

    _outline_segment(cv, draw_abdomen)

    # Head fangs / extrusion prongs
    def draw_head(s: XDimCanvas) -> None:
        hx = body_x
        hy = body_y + 10 + (1 if frame == 4 else 0)
        fill_poly(s, [(hx - 4, hy - 3), (hx + 4, hy - 3), (hx + 2, hy + 2), (hx - 2, hy + 2)], VOID_BODY)
        thick_line(s, hx - 3, hy + 1, hx - 4, hy + 5, 1.0, CHALK_HIGH)
        thick_line(s, hx + 3, hy + 1, hx + 4, hy + 5, 1.0, CHALK_HIGH)
        if frame in (2, 3):
            thick_line(s, hx, hy + 2, hx - 12, hy + 8, 1.0, SIGNAL_PALE)
            thick_line(s, hx, hy + 2, hx + 12, hy + 8, 1.0, SIGNAL_PALE)

    _outline_segment(cv, draw_head)
    return cv


# ------------------------------------------------------------------ 3. Bellows Maw (6f, 48x44 -> 96x88)


def _draw_bellows_maw_frame(frame: int) -> XDimCanvas:
    """Wall-mounted ribbed pressure valve facing LEFT (-X) by default."""
    cv = XDimCanvas(48, 44)
    inhale = frame in (2, 3)
    fire = frame == 4
    vent = frame == 5
    expand = 3 if frame == 3 else (2 if frame == 2 else (1 if frame == 4 else 0))

    # Wall anchor flange on right edge (x ~ 41)
    def draw_flange(s: XDimCanvas) -> None:
        fill_poly(s, [(39, 7), (46, 7), (46, 37), (39, 37)], SLATE_DARK)
        for ry in (10, 22, 34):
            disc(s, 42, ry, 2.0, BONE_LIGHT)
            s.px(42, ry, SIGNAL_PALE)

    _outline_segment(cv, draw_flange)

    # Ribbed accordion bellows chamber
    for i in range(3):
        bx = 34 - i * 6
        bh = 11 + expand + (2 if i == 1 else 0)
        def draw_rib(s: XDimCanvas, bx=bx, bh=bh, i=i) -> None:
            fill_ellipse(s, bx, 22, 2.8, bh, SLATE_DARK if i % 2 == 0 else VERDIGRIS_MID)
            thick_line(s, bx - 1, 22 - bh + 2, bx - 1, 22 + bh - 2, 1.2, CHALK_HIGH if (inhale or fire) else BONE_LIGHT)

        _outline_segment(cv, draw_rib)

    # Separated upper & lower hinged jaw struts on left side
    jaw_open = 1 if frame in (0, 1) else (6 if inhale else (9 if fire else 4))

    def draw_upper_jaw(s: XDimCanvas) -> None:
        fill_poly(s, [(16, 17 - jaw_open), (23, 12 - jaw_open // 2), (23, 19 - jaw_open // 2), (9, 20 - jaw_open)], VOID_BODY)
        thick_line(s, 9, 20 - jaw_open, 21, 13 - jaw_open // 2, 1.4, BONE_LIGHT)
        for tx in (11, 15):
            fill_poly(s, [(tx, 20 - jaw_open), (tx + 2, 20 - jaw_open), (tx + 1, 23 - jaw_open)], CHALK_HIGH)

    def draw_lower_jaw(s: XDimCanvas) -> None:
        fill_poly(s, [(16, 27 + jaw_open), (23, 32 + jaw_open // 2), (23, 25 + jaw_open // 2), (9, 24 + jaw_open)], VOID_BODY)
        thick_line(s, 9, 24 + jaw_open, 21, 31 + jaw_open // 2, 1.4, BONE_LIGHT)
        for tx in (11, 15):
            fill_poly(s, [(tx, 24 + jaw_open), (tx + 2, 24 + jaw_open), (tx + 1, 21 + jaw_open)], CHALK_HIGH)

    _outline_segment(cv, draw_upper_jaw)
    _outline_segment(cv, draw_lower_jaw)

    # Suction / blast core cues
    if inhale:
        fill_ellipse(s := XDimCanvas(48, 44), 10, 22, 2.2, 4.2, SIGNAL_PALE)
        add_outline(s, OUTLINE)
        blit(cv, s, 0, 0)
    elif fire:
        blast = XDimCanvas(48, 44)
        fill_poly(blast, [(14, 18), (2, 14), (2, 30), (14, 26)], SIGNAL_PALE)
        fill_poly(blast, [(14, 20), (5, 18), (5, 26), (14, 24)], CHALK_HIGH)
        add_outline(blast, OUTLINE)
        blit(cv, blast, 0, 0)
    elif vent:
        puff = XDimCanvas(48, 44)
        disc(puff, 8, 17, 2.0, ASH_MID)
        disc(puff, 6, 27, 2.2, BONE_LIGHT)
        add_outline(puff, OUTLINE)
        blit(cv, puff, 0, 0)

    return cv


# ------------------------------------------------------------------ 4. Hollow Diver (6f, 42x52 -> 84x104)


def _draw_hollow_diver_frame(frame: int) -> XDimCanvas:
    """Vertical shaft eel with curved hollow rib-cage segments & separated fin spines."""
    cv = XDimCanvas(42, 52)
    if frame == 0:
        pts = [(21, 9), (16, 19), (24, 29), (17, 39), (22, 46)]
    elif frame == 1:
        pts = [(21, 9), (25, 19), (17, 29), (24, 39), (19, 46)]
    elif frame == 2:
        # Taut dive-lock spear posture
        pts = [(21, 6), (21, 15), (21, 25), (21, 35), (21, 46)]
    elif frame == 3:
        # High-speed downward spear lunge
        pts = [(21, 10), (21, 19), (21, 29), (21, 38), (21, 48)]
    elif frame == 4:
        # Rebound stun bent coil
        pts = [(13, 18), (23, 14), (29, 25), (20, 35), (14, 42)]
    else:
        # Recovery uncoil
        pts = [(20, 11), (15, 22), (25, 31), (22, 41), (18, 47)]

    # Draw 5 detached pale vertebral segments (negative-space separation!)
    rads = [(4.2, 4.4), (4.8, 4.8), (4.6, 4.6), (3.8, 4.0), (2.8, 3.0)]
    for i, ((px, py), (rx, ry)) in enumerate(zip(pts, rads)):
        def draw_seg(s: XDimCanvas, px=px, py=py, rx=rx, ry=ry, i=i) -> None:
            col = CHALK_HIGH if (i == 1 and frame in (2, 3, 4)) else (BONE_LIGHT if i % 2 == 0 else VERDIGRIS_MID)
            fill_ellipse(s, px, py, rx, ry, col)
            if i < 3:
                # Hollow rib cavity cutout illusion with dark interior + bright rim
                fill_ellipse(s, px, py, rx * 0.48, ry * 0.50, VOID_BODY)
                s.px(px - int(rx * 0.5), py - 1, SIGNAL_PALE)
            # Dorsal fin spines
            if i in (1, 2):
                thick_line(s, px - int(rx), py, px - int(rx) - 4, py - 2, 1.1, SIGNAL_PALE)
                thick_line(s, px + int(rx), py, px + int(rx) + 4, py - 2, 1.1, SIGNAL_PALE)

        _outline_segment(cv, draw_seg)

    # Spear-jaw tip at leading head/tail
    head_x, head_y = pts[4] if frame == 3 else pts[0]
    dy_tip = 5 if frame == 3 else -5

    def draw_spear(s: XDimCanvas) -> None:
        fill_poly(s, [(head_x - 3, head_y), (head_x + 3, head_y), (head_x, head_y + dy_tip)], SIGNAL_PALE)

    _outline_segment(cv, draw_spear)
    return cv


# ------------------------------------------------------------------ 5. Borrowed Face (6f, 40x50 -> 80x100)


def _draw_borrowed_face_frame(frame: int) -> XDimCanvas:
    """Tall hollow mirror-silhouette humanoid echo with blank chalk mask & floating joints."""
    cv = XDimCanvas(40, 50)
    lean = 2 if frame == 1 else (4 if frame == 3 else (-2 if frame == 5 else 0))
    jump_lift = -4 if frame == 2 else 0
    hx = 20 + lean
    hy = 12 + jump_lift

    # Floating separated legs
    l_leg = (15, 34 + jump_lift, 12 if frame in (1, 2) else 14, 46 + jump_lift)
    r_leg = (25, 34 + jump_lift, 28 if frame in (1, 2) else 25, 46 + jump_lift)
    if frame == 3:
        l_leg = (14, 34, 9, 46)
        r_leg = (24, 34, 30, 46)

    for (x0, y0, x1, y1) in (l_leg, r_leg):
        def draw_leg(s: XDimCanvas, x0=x0, y0=y0, x1=x1, y1=y1) -> None:
            tapered_curve(s, [(x0, y0), ((x0 + x1) // 2, (y0 + y1) // 2), (x1, y1)], 2.3, 1.3, SLATE_DARK)
            thick_line(s, x0, y0, x1, y1, 1.0, BONE_LIGHT)

        _outline_segment(cv, draw_leg)

    # Detached hollow torso coat/rib-frame
    def draw_torso(s: XDimCanvas) -> None:
        fill_poly(
            s,
            [(hx - 6, hy + 7), (hx + 6, hy + 7), (hx + 8, hy + 21), (hx - 8, hy + 21)],
            VOID_BODY,
        )
        thick_line(s, hx - 5, hy + 8, hx - 7, hy + 20, 1.3, BONE_LIGHT)
        thick_line(s, hx + 5, hy + 8, hx + 7, hy + 20, 1.3, BONE_LIGHT)
        # Vertical mirror seam bisecting chest
        thick_line(s, hx, hy + 9, hx, hy + 19, 1.0, CHALK_HIGH if frame in (3, 4) else VERDIGRIS_MID)

    _outline_segment(cv, draw_torso)

    # Detached floating mirror arm gestures
    if frame == 3:
        # Melee slash echo sweep
        def draw_slash(s: XDimCanvas) -> None:
            tapered_curve(s, [(hx + 6, hy + 10), (hx + 14, hy + 6), (hx + 16, hy + 17)], 1.8, 1.1, SIGNAL_PALE)
            fill_poly(s, [(hx + 11, hy + 2), (hx + 19, hy + 9), (hx + 14, hy + 20), (hx + 10, hy + 12)], CHALK_HIGH)
        _outline_segment(cv, draw_slash)
    elif frame == 4:
        # Projectile cast echo arm
        def draw_cast(s: XDimCanvas) -> None:
            thick_line(s, hx + 8, hy + 11, hx + 16, hy + 11, 1.6, BONE_LIGHT)
            disc(s, hx + 16, hy + 11, 2.5, SIGNAL_PALE)
        _outline_segment(cv, draw_cast)
    else:
        for side in (-1, 1):
            def draw_arm(s: XDimCanvas, side=side) -> None:
                ax = hx + side * 9
                ay_end = hy + 21 if frame != 2 else hy + 15
                tapered_curve(s, [(ax, hy + 9), (ax + side * 2, hy + 15), (ax + side * (1 if frame != 5 else 3), ay_end)], 1.8, 1.0, ASH_MID)
                disc(s, ax + side * (1 if frame != 5 else 3), ay_end, 1.2, CHALK_HIGH)

            _outline_segment(cv, draw_arm)

    # Blank oval chalk mask plate (negative-space gap above torso!)
    def draw_mask(s: XDimCanvas) -> None:
        fill_ellipse(s, hx, hy, 5.2, 6.2, CHALK_HIGH)
        fill_ellipse(s, hx, hy, 3.8, 4.8, SIGNAL_PALE)
        # Single stark asymmetric dark hairline fissure (never cute eyes)
        thick_line(s, hx - 1, hy - 4, hx + 1, hy + 4, 1.0, VOID_BODY)
        if frame == 5:
            thick_line(s, hx - 3, hy, hx + 3, hy - 1, 1.0, VOID_BODY)

    _outline_segment(cv, draw_mask)
    return cv


# ------------------------------------------------------------------ 6. Grave Tender (6f, 50x42 -> 100x84)


def _draw_grave_tender_frame(frame: int) -> XDimCanvas:
    """Hunched scavenging carrier with long pale bone-pincers and skeletal basket spine."""
    cv = XDimCanvas(50, 42)
    stride = -2 if frame % 2 == 0 else 2
    drag = frame in (2, 3)
    hiss = frame == 4
    recoil = frame == 5
    by = 23 + (2 if drag else (-2 if hiss else (3 if recoil else 0)))

    # 4 low scuttling legs (clear negative space under chassis)
    for idx, lx in enumerate((15, 22, 30, 36)):
        def draw_leg(s: XDimCanvas, lx=lx, idx=idx) -> None:
            off = stride if idx % 2 == 0 else -stride
            thick_line(s, lx, by + 6, lx + off, 38, 1.6, SLATE_DARK)
            thick_line(s, lx + off, 38, lx + off + (-1 if idx < 2 else 1), 39, 1.2, BONE_LIGHT)

        _outline_segment(cv, draw_leg)

    # Ribbed skeletal basket spine on back
    def draw_body(s: XDimCanvas) -> None:
        fill_ellipse(s, 27, by, 12.0, 8.5, VOID_BODY)
        fill_ellipse(s, 28, by - 2, 9.5, 6.2, SLATE_DARK)
        for rx in (20, 25, 30, 35):
            tapered_curve(s, [(rx, by + 4), (rx + 1, by - 8), (rx - 2, by - 12)], 1.6, 1.0, BONE_LIGHT if not hiss else CHALK_HIGH)
        _shade_dither(s, 17, by - 6, 38, by + 6, {VOID_BODY}, VERDIGRIS_MID, 1)

    _outline_segment(cv, draw_body)

    # Forward long pale corpse-dragging pincer arm (leftward, faces movement/corpse)
    reach_x = 4 if drag else (7 if hiss else 9)
    reach_y = 33 if drag else (16 if hiss else 27)

    def draw_pincer(s: XDimCanvas) -> None:
        tapered_curve(s, [(17, by + 2), (12, by + 5 if not hiss else by - 4), (reach_x + 4, reach_y)], 2.2, 1.4, ASH_MID)
        # Dual pale claw tips
        thick_line(s, reach_x + 4, reach_y, reach_x, reach_y - 3, 1.4, CHALK_HIGH)
        thick_line(s, reach_x + 4, reach_y, reach_x, reach_y + 3, 1.4, SIGNAL_PALE)

    _outline_segment(cv, draw_pincer)

    # Hooded bone head crest
    def draw_head(s: XDimCanvas) -> None:
        hx = 14 if not hiss else 13
        hy = by - 1 if not hiss else by - 4
        fill_poly(s, [(hx - 4, hy), (hx + 3, hy - 5), (hx + 5, hy + 2), (hx - 2, hy + 5)], VERDIGRIS_MID)
        thick_line(s, hx - 3, hy, hx + 2, hy - 4, 1.1, SIGNAL_PALE)

    _outline_segment(cv, draw_head)
    return cv


# ------------------------------------------------------------------ 7. The Unlit Choir Boss (6f, 96x64 -> 192x128)


def _draw_unlit_choir_boss_frame(frame: int) -> XDimCanvas:
    """Apex multi-segmented skeletal cathedral rib-serpent boss.
    Frames:
      0-1: coiled sweep patrol
      2:   cyan-parryable crest lash windup/strike
      3:   crimson-evade sound-committed slam
      4:   detonating shell volley spread
      5:   interrupted pattern / wide-open exposed glowing final core!
    """
    cv = XDimCanvas(96, 64)
    exposed = frame == 5
    lash = frame == 2
    slam = frame == 3
    volley = frame == 4

    # 3 sweeping detached vertebral flank segments arching around central choir core
    if frame == 0:
        nodes = [(14, 38), (28, 22), (68, 22), (82, 38)]
    elif frame == 1:
        nodes = [(14, 31), (28, 41), (68, 41), (82, 31)]
    elif lash:
        nodes = [(12, 42), (26, 17), (72, 14), (86, 30)]
    elif slam:
        nodes = [(16, 48), (30, 34), (66, 34), (80, 48)]
    elif volley:
        nodes = [(10, 26), (25, 16), (71, 16), (86, 26)]
    else:
        # Wide splayed open cathedral cage exposing bright core
        nodes = [(10, 32), (22, 14), (74, 14), (86, 32)]

    for i, (nx, ny) in enumerate(nodes):
        def draw_node(s: XDimCanvas, nx=nx, ny=ny, i=i) -> None:
            r = 6.2 if i in (1, 2) else 4.8
            fill_ellipse(s, nx, ny, r, r * 1.15, SLATE_DARK)
            fill_ellipse(s, nx, ny - 1, r * 0.72, r * 0.85, BONE_LIGHT)
            # Crown rib spike
            tapered_curve(s, [(nx, ny - r), (nx + (-4 if nx < 48 else 4), ny - r - 8), (nx + (-7 if nx < 48 else 7), ny - r - 11)], 2.0, 0.9, CHALK_HIGH)
            # Exposed vulnerable pale core socket on inner nodes
            if i in (1, 2):
                disc(s, nx, ny, 2.6, SIGNAL_PALE if (exposed or volley) else CHALK_HIGH)

        _outline_segment(cv, draw_node)

    # Central towering cathedral rib-cage torso
    cy = 34 if not slam else 40
    spread = 15 if exposed else (13 if volley else 11)

    def draw_core_cage(s: XDimCanvas) -> None:
        # Outer rib arches with crisp negative-space gap around center
        for side in (-1, 1):
            tapered_curve(
                s,
                [(48 + side * 4, cy - 19), (48 + side * (spread + 3), cy - 3), (48 + side * 6, cy + 16)],
                3.2,
                1.8,
                SLATE_DARK,
            )
            tapered_curve(
                s,
                [(48 + side * 4, cy - 17), (48 + side * (spread + 1), cy - 3), (48 + side * 6, cy + 14)],
                1.6,
                1.0,
                CHALK_HIGH if exposed else BONE_LIGHT,
            )
        # Crown horn halo above head
        fill_poly(s, [(42, cy - 18), (48, cy - 29), (54, cy - 18), (48, cy - 14)], VOID_BODY)
        thick_line(s, 42, cy - 18, 48, cy - 29, 1.4, SIGNAL_PALE)
        thick_line(s, 54, cy - 18, 48, cy - 29, 1.4, SIGNAL_PALE)

    _outline_segment(cv, draw_core_cage)

    # Inner pulsing core chamber
    def draw_heart(s: XDimCanvas) -> None:
        cr = 7.6 if exposed else (5.8 if volley else 4.8)
        fill_ellipse(s, 48, cy - 1, cr + 2.0, cr + 3.0, ASH_MID if not exposed else BONE_LIGHT)
        fill_ellipse(s, 48, cy - 1, cr, cr + 1.2, CHALK_HIGH if not exposed else SIGNAL_PALE)
        if not exposed:
            # Shutter seam bars partially shielding the core
            thick_line(s, 46, cy - 6, 46, cy + 5, 1.4, VOID_BODY)
            thick_line(s, 50, cy - 6, 50, cy + 5, 1.4, VOID_BODY)
        else:
            # Gleaming cross-rift when core is wide open!
            thick_line(s, 48, cy - 8, 48, cy + 6, 1.5, SIGNAL_PALE)
            thick_line(s, 41, cy - 1, 55, cy - 1, 1.5, SIGNAL_PALE)

    _outline_segment(cv, draw_heart)

    # Signature crest lash blade on frame 2
    if lash:
        def draw_lash(s: XDimCanvas) -> None:
            tapered_curve(s, [(58, cy - 8), (78, cy + 2), (91, cy + 16)], 2.8, 1.0, SIGNAL_PALE)
        _outline_segment(cv, draw_lash)
    elif slam:
        def draw_slam_bar(s: XDimCanvas) -> None:
            fill_poly(s, [(26, 56), (70, 56), (76, 61), (20, 61)], CHALK_HIGH)
        _outline_segment(cv, draw_slam_bar)

    return cv


# ------------------------------------------------------------------ 8. X-Dimension Portal (4f, 48x64 -> 96x128)


def _draw_x_dim_portal_frame(frame: int) -> XDimCanvas:
    """Radiant vertical monochrome-to-light exit archway with rising geometric rings."""
    cv = XDimCanvas(48, 64)
    pulse = frame % 4

    # Outer carved doorway frame (crisp silhouette anchored flush to y=62)
    def draw_arch(s: XDimCanvas) -> None:
        fill_poly(s, [(8, 62), (10, 14), (24, 5), (38, 14), (40, 62), (33, 62), (33, 18), (24, 12), (15, 18), (15, 62)], SLATE_DARK)
        thick_line(s, 9, 61, 10, 14, 1.6, BONE_LIGHT)
        thick_line(s, 39, 61, 38, 14, 1.6, BONE_LIGHT)
        thick_line(s, 10, 14, 24, 5, 1.8, CHALK_HIGH)
        thick_line(s, 38, 14, 24, 5, 1.8, CHALK_HIGH)
        # Base threshold slab
        fill_poly(s, [(4, 59), (44, 59), (44, 63), (4, 63)], ASH_MID)
        thick_line(s, 5, 59, 43, 59, 1.2, SIGNAL_PALE)

    _outline_segment(cv, draw_arch)

    # Luminous stepped interior doorway void -> bright recovering light
    fill_ellipse(cv, 24, 38, 9.0, 21.0, ASH_MID)
    fill_ellipse(cv, 24, 38, 7.6, 19.0, BONE_LIGHT)
    fill_ellipse(cv, 24, 38, 5.8, 16.5, CHALK_HIGH)
    fill_ellipse(cv, 24, 38, 3.8, 13.0, SIGNAL_PALE)

    # Rising geometric halo chevron bands animating upward across 4 frames
    for k in range(3):
        ry = 56 - ((k * 16 + pulse * 4) % 44)
        hw = 7 if (ry > 24 and ry < 52) else 5
        thick_line(cv, 24 - hw, ry, 24, ry - 3, 1.0, VOID_BODY if k == 0 else ASH_MID)
        thick_line(cv, 24 + hw, ry, 24, ry - 3, 1.0, VOID_BODY if k == 0 else ASH_MID)

    # Flanking floating threshold shards
    shard_off = (0, -2, -3, -1)[pulse]
    for sx in (5, 43):
        def draw_shard(s: XDimCanvas, sx=sx) -> None:
            fill_poly(s, [(sx - 2, 34 + shard_off), (sx, 28 + shard_off), (sx + 2, 34 + shard_off), (sx, 40 + shard_off)], CHALK_HIGH)
        _outline_segment(cv, draw_shard)

    return cv


def _save_sheet(name: str, frames: list[XDimCanvas]) -> Path:
    fw, fh = frames[0].w, frames[0].h
    sheet = XDimCanvas(fw * len(frames), fh)
    for i, f in enumerate(frames):
        blit(sheet, f, i * fw, 0)
    img_native = sheet.to_image(opaque_rgb=False)
    img = upscale_nearest(img_native, SPR_SCALE)
    OUT_DIR.mkdir(parents=True, exist_ok=True)
    out_path = OUT_DIR / name
    img.save(out_path)

    # Verify strict 8-color X-Dim palette compliance
    px = list(img.getdata())
    opaque_cols = {p[:3] for p in px if p[3] > 0}
    extra = opaque_cols - XDIM_PALETTE_SET
    if extra:
        raise ValueError(f"{name}: unexpected opaque colors outside palette: {extra}")
    print(f"Wrote {out_path.relative_to(PROJECT_ROOT)} ({img.width}x{img.height}, {len(opaque_cols)} opaque colors, {len(frames)} frames)")
    return out_path


def main() -> None:
    _save_sheet("grief_lantern_sheet.png", [_draw_grief_lantern_frame(i) for i in range(6)])
    _save_sheet("ash_weaver_sheet.png", [_draw_ash_weaver_frame(i) for i in range(6)])
    _save_sheet("bellows_maw_sheet.png", [_draw_bellows_maw_frame(i) for i in range(6)])
    _save_sheet("hollow_diver_sheet.png", [_draw_hollow_diver_frame(i) for i in range(6)])
    _save_sheet("borrowed_face_sheet.png", [_draw_borrowed_face_frame(i) for i in range(6)])
    _save_sheet("grave_tender_sheet.png", [_draw_grave_tender_frame(i) for i in range(6)])
    _save_sheet("unlit_choir_boss_sheet.png", [_draw_unlit_choir_boss_frame(i) for i in range(6)])
    _save_sheet("x_dim_portal_sheet.png", [_draw_x_dim_portal_frame(i) for i in range(4)])


if __name__ == "__main__":
    main()
