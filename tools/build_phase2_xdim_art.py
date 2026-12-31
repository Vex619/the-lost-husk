#!/usr/bin/env python3
"""Deterministic indexed pixel-art generator for Phase 2 X-Dimension enemies.

Authors strictly at native resolution using a monochrome-safe 8-color high-luminance
palette (ZERO black-on-black), single dominant silhouettes with crisp negative-space
limb/segment separation, and upscales with Image.Resampling.NEAREST only (SPR_SCALE = 2).

Outputs 5 sprite sheets (all hframes = 6) into assets/art/ch01/xdim/:
  - segment_choir_sheet.png   56x32 native -> 112x64/frame -> 672x64
  - spike_buster_sheet.png    44x36 native ->  88x72/frame -> 528x72
  - wick_leech_sheet.png      38x46 native ->  76x92/frame -> 456x92
  - null_hound_sheet.png      52x38 native -> 104x76/frame -> 624x76
  - seam_eater_sheet.png      48x28 native ->  96x56/frame -> 576x56
"""

from __future__ import annotations

import math
import sys
from pathlib import Path

import numpy as np
from PIL import Image

PROJECT_ROOT = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(PROJECT_ROOT / "tools"))

from build_phase2_p11_art import Canvas, dith, upscale_nearest  # noqa: E402
from build_phase4_terrains_and_enemies import (  # noqa: E402
    disc,
    fill_ellipse,
    fill_poly,
    tapered_curve,
    thick_line,
)

OUT_DIR = PROJECT_ROOT / "assets" / "art" / "ch01" / "xdim"
SPR_SCALE = 2

# 8-color monochrome-safe high-luminance palette (strictly <= 10 opaque colors)
OUTLINE = 0        # (4, 3, 5)     crisp silhouette edge
VOID_BODY = 1      # (22, 26, 26)  darkest interior mass (not pure black)
SLATE_DARK = 2     # (46, 56, 54)  primary armor / shell shadow
VERDIGRIS_MID = 3  # (82, 102, 96) mid mineral / bone-slate tone
ASH_MID = 4        # (125, 133, 123) cool neutral midtone
BONE_LIGHT = 5     # (176, 186, 179) high-readability pale bone / ridge
CHALK_HIGH = 6     # (224, 232, 226) vulnerable / telegraph high-contrast fill
SIGNAL_PALE = 7    # (242, 248, 244) peak specular / crack / filament glint

XDIM_PALETTE_RGB: list[tuple[int, int, int]] = [
    (4, 3, 5),
    (22, 26, 26),
    (46, 56, 54),
    (82, 102, 96),
    (125, 133, 123),
    (176, 186, 179),
    (224, 232, 226),
    (242, 248, 244),
]
XDIM_PALETTE_ARR = np.array(XDIM_PALETTE_RGB, dtype=np.uint8)
XDIM_PALETTE_SET = set(XDIM_PALETTE_RGB)


class XDimCanvas(Canvas):
    """Indexed Canvas mapped strictly to the 8-color X-Dimension palette."""

    def to_image(self, opaque_rgb: bool = False) -> Image.Image:
        if opaque_rgb:
            if np.any(self.buf < 0):
                raise ValueError("Opaque RGB export contains transparent pixels")
            return Image.fromarray(XDIM_PALETTE_ARR[self.buf], mode="RGB")
        rgba = np.zeros((self.h, self.w, 4), dtype=np.uint8)
        mask = self.buf >= 0
        rgba[mask, :3] = XDIM_PALETTE_ARR[self.buf[mask]]
        rgba[mask, 3] = 255
        return Image.fromarray(rgba, mode="RGBA")


def add_outline(cv: Canvas, col: int = OUTLINE) -> None:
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


def _shade_dither(
    cv: Canvas,
    x0: int,
    y0: int,
    x1: int,
    y1: int,
    targets: set[int],
    new_col: int,
    lv: int,
) -> None:
    for y in range(max(0, y0), min(cv.h, y1)):
        for x in range(max(0, x0), min(cv.w, x1)):
            if int(cv.buf[y, x]) in targets and dith(x, y, lv):
                cv.px(x, y, new_col)


def _outline_segment(cv: XDimCanvas, draw_fn) -> None:
    """Draw an isolated sub-shape on a scratch buffer, outline it, and composite cleanly."""
    seg = XDimCanvas(cv.w, cv.h)
    draw_fn(seg)
    add_outline(seg, OUTLINE)
    blit(cv, seg, 0, 0)


# ------------------------------------------------------------------ 1. Segment Choir (6 frames, 56x32 -> 112x64)


def _draw_segment_choir_frame(frame: int) -> XDimCanvas:
    cv = XDimCanvas(56, 32)
    # 5 clearly separated floating articulated segments (negative-space gaps between outlines)
    if frame == 0:
        centers = [(9, 17), (19, 14), (29, 16), (39, 19), (48, 16)]
        radii = [(3.4, 3.6), (3.8, 4.4), (4.0, 4.8), (3.8, 4.3), (3.0, 3.2)]
    elif frame == 1:
        centers = [(9, 15), (19, 18), (29, 15), (39, 14), (48, 18)]
        radii = [(3.4, 3.6), (3.8, 4.4), (4.0, 4.8), (3.8, 4.3), (3.0, 3.2)]
    elif frame == 2:
        # Hostile swoop wave cresting upward
        centers = [(8, 21), (18, 14), (28, 11), (38, 13), (48, 19)]
        radii = [(3.4, 3.4), (3.9, 4.6), (4.2, 5.0), (3.9, 4.6), (3.0, 3.1)]
    elif frame == 3:
        # Hostile compressed diving swoop
        centers = [(8, 11), (18, 16), (28, 21), (38, 18), (48, 12)]
        radii = [(3.4, 3.4), (3.9, 4.6), (4.2, 5.0), (3.9, 4.6), (3.0, 3.1)]
    elif frame == 4:
        # Vulnerable-exposed: 2 unmistakably bright CHALK_HIGH segments (indices 1 & 3)
        centers = [(8, 17), (19, 13), (29, 17), (39, 13), (48, 18)]
        radii = [(3.2, 3.5), (4.1, 5.3), (3.6, 4.1), (4.1, 5.3), (2.9, 3.1)]
    else:
        # Frame 5: staggered dropped posture
        centers = [(9, 23), (19, 25), (29, 21), (39, 26), (48, 23)]
        radii = [(3.2, 3.0), (3.7, 3.4), (3.8, 3.5), (3.5, 3.2), (2.8, 2.7)]

    for i, ((cx, cy), (rx, ry)) in enumerate(zip(centers, radii)):
        vulnerable = frame == 4 and i in (1, 3)

        def _paint(seg: XDimCanvas, idx: int = i, x: int = cx, y: int = cy, r_x: float = rx, r_y: float = ry, vuln: bool = vulnerable) -> None:
            if vuln:
                # Exposed resonant chalk core segment — bright, flared, countable
                fill_ellipse(seg, x, y, r_x, r_y, BONE_LIGHT)
                fill_ellipse(seg, x, y - 0.6, r_x - 0.7, r_y - 0.9, CHALK_HIGH)
                fill_ellipse(seg, x, y - 1.2, max(1.6, r_x - 1.8), max(1.8, r_y - 2.3), SIGNAL_PALE)
                # Open split armor cheek tabs top & bottom
                seg.px(x - 3, y - int(round(r_y)) - 1, CHALK_HIGH)
                seg.px(x + 3, y - int(round(r_y)) - 1, CHALK_HIGH)
                seg.px(x - 2, y + int(round(r_y)) + 1, BONE_LIGHT)
                seg.px(x + 2, y + int(round(r_y)) + 1, BONE_LIGHT)
                # Tiny dark vertical resonance slit inside bright shell
                thick_line(seg, x, y - 2, x, y + 1, 0, SLATE_DARK)
            else:
                # Armored slate/verdigris shell segment
                base_col = VOID_BODY if frame == 4 else SLATE_DARK
                mid_col = SLATE_DARK if frame == 4 else VERDIGRIS_MID
                rim_col = ASH_MID if frame in (4, 5) else BONE_LIGHT
                fill_ellipse(seg, x, y, r_x, r_y, base_col)
                fill_ellipse(seg, x, y - 0.6, max(1.5, r_x - 0.9), max(1.5, r_y - 1.0), mid_col)
                _shade_dither(seg, x - 4, y - 5, x + 5, y, {mid_col}, ASH_MID, 2)
                # Crisp dorsal ridge bar so segments stay bold in monochrome
                thick_line(seg, x - 2, y - int(round(r_y)) + 1, x + 2, y - int(round(r_y)) + 1, 0, rim_col)
                # Small acoustic keel fin on tail & crest on lead segment
                if idx == 4:
                    fill_poly(seg, [(x + 2, y - 1), (x + 5, y - 3), (x + 5, y + 2), (x + 2, y + 1)], ASH_MID)
                    seg.px(x + 5, y - 3, BONE_LIGHT)
                elif idx == 0:
                    fill_poly(seg, [(x - 2, y - 1), (x - 5, y), (x - 2, y + 2)], rim_col)
                    seg.px(x - 4, y, CHALK_HIGH if frame in (2, 3) else BONE_LIGHT)
                elif frame in (2, 3):
                    # Swept acoustic dorsal spur during hostile wave
                    spur_dy = -1 if frame == 2 else 1
                    seg.px(x - 1, y + spur_dy * (int(round(r_y)) + 1), BONE_LIGHT)
                    seg.px(x, y + spur_dy * (int(round(r_y)) + 2), CHALK_HIGH)
                # Subtle inner joint rivet glint
                seg.px(x, y + 1, VOID_BODY if frame != 4 else SLATE_DARK)

        _outline_segment(cv, _paint)

    return cv


def build_segment_choir_sheet() -> XDimCanvas:
    sheet = XDimCanvas(56 * 6, 32)
    for f in range(6):
        blit(sheet, _draw_segment_choir_frame(f), f * 56, 0)
    return sheet


# ------------------------------------------------------------------ 2. Spike Buster (6 frames, 44x36 -> 88x72)


def _draw_spike_buster_frame(frame: int) -> XDimCanvas:
    cv = XDimCanvas(44, 36)
    cx = 22
    gy = 33

    # Dome center & dimensions per state
    if frame in (0, 1):
        cy, rx, ry = 23 + (1 if frame == 1 else 0), 11.5, 6.8
    elif frame == 2:
        # Hostile spine-raised crawl
        cy, rx, ry = 20, 12.2, 7.6
    elif frame == 3:
        # Inflated anchored dome with bright fracture seams
        cy, rx, ry = 19, 14.5, 9.6
    elif frame == 4:
        # Radial 360-degree spike burst flare
        cy, rx, ry = 19, 10.5, 7.8
    else:
        # Frame 5: cracked glowing chalk death-fuse rattle
        cy, rx, ry = 22, 13.0, 8.2

    # 4 separated stubby legs with clear transparent negative-space gaps
    sw = (-1 if frame == 1 else (1 if frame == 0 else 0))
    if frame == 3:
        # Anchored splayed brace stance
        legs = [
            [(cx - 12, cy + 5), (cx - 15, gy - 3), (cx - 16, gy)],
            [(cx - 6, cy + 7), (cx - 7, gy - 2), (cx - 7, gy)],
            [(cx + 6, cy + 7), (cx + 7, gy - 2), (cx + 7, gy)],
            [(cx + 12, cy + 5), (cx + 15, gy - 3), (cx + 16, gy)],
        ]
    elif frame == 4:
        # Lifted recoil stance during burst flare
        legs = [
            [(cx - 9, cy + 5), (cx - 13, cy + 10), (cx - 14, gy)],
            [(cx - 4, cy + 6), (cx - 5, gy - 2), (cx - 5, gy)],
            [(cx + 4, cy + 6), (cx + 5, gy - 2), (cx + 5, gy)],
            [(cx + 9, cy + 5), (cx + 13, cy + 10), (cx + 14, gy)],
        ]
    else:
        legs = [
            [(cx - 10, cy + 4), (cx - 13 + sw, gy - 3), (cx - 13 + sw, gy)],
            [(cx - 4, cy + 5), (cx - 5 - sw, gy - 2), (cx - 5 - sw, gy)],
            [(cx + 4, cy + 5), (cx + 5 + sw, gy - 2), (cx + 5 + sw, gy)],
            [(cx + 10, cy + 4), (cx + 13 - sw, gy - 3), (cx + 13 - sw, gy)],
        ]

    for lx0, ly0, lx1, ly1, lx2, ly2 in [(a[0][0], a[0][1], a[1][0], a[1][1], a[2][0], a[2][1]) for a in legs]:
        thick_line(cv, lx0, ly0, lx1, ly1, 1, SLATE_DARK)
        thick_line(cv, lx1, ly1, lx2, ly2, 0, VERDIGRIS_MID)
        cv.px(lx2, ly2, ASH_MID)

    # Radial 360-degree spike burst flare (frame 4) drawn with crisp negative space between spikes
    if frame == 4:
        for i in range(10):
            ang = i * (2.0 * math.pi / 10.0) - math.pi / 2.0
            sx0 = cx + math.cos(ang) * (rx - 2.0)
            sy0 = cy + math.sin(ang) * (ry - 1.5)
            # Keep spikes cleanly inside 44x36 frame bounds with outline margin
            slen = 7.4 if abs(math.cos(ang)) > 0.7 else (8.8 if math.sin(ang) < 0.35 else 6.0)
            sx1 = cx + math.cos(ang) * (rx + slen)
            sy1 = cy + math.sin(ang) * (ry + slen * 0.72)
            nx = -math.sin(ang) * 1.9
            ny = math.cos(ang) * 1.9
            fill_poly(
                cv,
                [
                    (int(round(sx0 + nx)), int(round(sy0 + ny))),
                    (int(round(sx1)), int(round(sy1))),
                    (int(round(sx0 - nx)), int(round(sy0 - ny))),
                ],
                BONE_LIGHT if i % 2 == 0 else CHALK_HIGH,
            )
            thick_line(
                cv,
                int(round(sx0)),
                int(round(sy0)),
                int(round(sx1)),
                int(round(sy1)),
                0,
                SIGNAL_PALE,
            )

    # Squat faceted mineral dome hull
    if frame == 5:
        # Cracked split dome leaning slightly with glowing chalk cavity
        dome_pts = [
            (cx - 12, cy + 4),
            (cx - 11, cy - 3),
            (cx - 4, cy - 8),
            (cx + 1, cy - 5),
            (cx + 6, cy - 8),
            (cx + 12, cy - 2),
            (cx + 13, cy + 5),
            (cx + 6, cy + 7),
            (cx - 6, cy + 7),
        ]
    else:
        dome_pts = [
            (cx - int(round(rx)), cy + 4),
            (cx - int(round(rx * 0.85)), cy - int(round(ry * 0.48))),
            (cx - int(round(rx * 0.35)), cy - int(round(ry))),
            (cx + int(round(rx * 0.35)), cy - int(round(ry))),
            (cx + int(round(rx * 0.85)), cy - int(round(ry * 0.48))),
            (cx + int(round(rx)), cy + 4),
            (cx + int(round(rx * 0.65)), cy + int(round(ry * 0.68))),
            (cx - int(round(rx * 0.65)), cy + int(round(ry * 0.68))),
        ]
    fill_poly(cv, dome_pts, VOID_BODY)
    fill_poly(cv, [(x, y) for x, y in dome_pts[:-2]] + [(cx + int(round(rx * 0.55)), cy + 3), (cx - int(round(rx * 0.55)), cy + 3)], SLATE_DARK)
    # Upper mineral facet highlights
    fill_poly(
        cv,
        [
            (cx - int(round(rx * 0.72)), cy - 1),
            (cx - int(round(rx * 0.32)), cy - int(round(ry)) + 1),
            (cx + int(round(rx * 0.32)), cy - int(round(ry)) + 1),
            (cx + int(round(rx * 0.52)), cy - 1),
        ],
        VERDIGRIS_MID,
    )
    _shade_dither(cv, cx - 10, cy - 10, cx + 10, cy, {VERDIGRIS_MID}, ASH_MID, 2)
    thick_line(cv, cx - int(round(rx * 0.32)), cy - int(round(ry)) + 1, cx + int(round(rx * 0.32)), cy - int(round(ry)) + 1, 0, BONE_LIGHT)

    # Hostile raised stubby spines (frame 2)
    if frame == 2:
        for sx, sy, tx, ty in [
            (cx - 8, cy - 3, cx - 13, cy - 9),
            (cx - 3, cy - 7, cx - 5, cy - 14),
            (cx + 3, cy - 7, cx + 5, cy - 14),
            (cx + 8, cy - 3, cx + 13, cy - 9),
        ]:
            fill_poly(cv, [(sx - 1, sy), (tx, ty), (sx + 1, sy)], ASH_MID)
            thick_line(cv, sx, sy, tx, ty, 0, BONE_LIGHT)
            cv.px(tx, ty, CHALK_HIGH)

    # Inflated fracture seams (frame 3)
    if frame == 3:
        for a, b in [
            ((cx - 8, cy - 4), (cx - 1, cy + 1)),
            ((cx - 1, cy + 1), (cx + 7, cy - 5)),
            ((cx - 1, cy + 1), (cx + 2, cy + 6)),
            ((cx + 7, cy - 5), (cx + 12, cy + 2)),
            ((cx - 8, cy - 4), (cx - 12, cy + 2)),
        ]:
            thick_line(cv, a[0], a[1], b[0], b[1], 0, CHALK_HIGH)
        disc(cv, cx - 1, cy + 1, 1, SIGNAL_PALE)

    # Frame 4 glowing central pressure core
    if frame == 4:
        fill_ellipse(cv, cx, cy, 4.5, 3.2, CHALK_HIGH)
        disc(cv, cx, cy, 1, SIGNAL_PALE)

    # Frame 5 cracked glowing chalk death-fuse + trembling loose shards
    if frame == 5:
        fill_poly(cv, [(cx - 3, cy - 5), (cx + 1, cy - 5), (cx + 2, cy + 6), (cx - 4, cy + 6)], CHALK_HIGH)
        thick_line(cv, cx - 1, cy - 5, cx, cy + 5, 0, SIGNAL_PALE)
        thick_line(cv, cx - 9, cy + 1, cx - 3, cy - 1, 0, CHALK_HIGH)
        thick_line(cv, cx + 2, cy - 1, cx + 10, cy + 2, 0, CHALK_HIGH)
        # Floating rattle shards separated cleanly around the fractured dome
        for sx, sy, c in [(cx - 14, cy - 8, BONE_LIGHT), (cx + 14, cy - 7, CHALK_HIGH), (cx - 1, cy - 12, SIGNAL_PALE)]:
            cv.px(sx, sy, c)
            cv.px(sx + 1, sy, ASH_MID)

    add_outline(cv, OUTLINE)
    return cv


def build_spike_buster_sheet() -> XDimCanvas:
    sheet = XDimCanvas(44 * 6, 36)
    for f in range(6):
        blit(sheet, _draw_spike_buster_frame(f), f * 44, 0)
    return sheet


# ------------------------------------------------------------------ 3. Wick Leech (6 frames, 38x46 -> 76x92)


def _draw_wick_leech_frame(frame: int) -> XDimCanvas:
    cv = XDimCanvas(38, 46)

    if frame in (0, 1):
        # Passive vertical drift
        sway = -2 if frame == 0 else 2
        cx = 19
        top_y = 6 + (0 if frame == 0 else 1)
        body_y = top_y + 10
        # 3 clearly separated hanging wick filaments
        filaments = [
            [(cx - 4, body_y + 8), (cx - 7 + sway, body_y + 17), (cx - 8 - sway, 41)],
            [(cx, body_y + 10), (cx + sway // 2, body_y + 20), (cx + sway, 43)],
            [(cx + 4, body_y + 8), (cx + 8 - sway, body_y + 17), (cx + 9 + sway, 40)],
        ]
        for pts in filaments:
            tapered_curve(cv, pts, 0.7, 0.25, ASH_MID)
            cv.px(pts[-1][0], pts[-1][1], BONE_LIGHT)
        # Elongated pale hanging parasite mantle
        fill_poly(
            cv,
            [(cx, top_y), (cx - 6, body_y - 2), (cx - 5, body_y + 9), (cx, body_y + 11), (cx + 5, body_y + 9), (cx + 6, body_y - 2)],
            ASH_MID,
        )
        fill_poly(
            cv,
            [(cx, top_y + 2), (cx - 4, body_y - 1), (cx - 3, body_y + 7), (cx, body_y + 9), (cx + 3, body_y + 7), (cx + 4, body_y - 1)],
            BONE_LIGHT,
        )
        thick_line(cv, cx - 2, top_y + 4, cx - 2, body_y + 5, 0, CHALK_HIGH)
        # Hollow dark lamp-wick aperture slit
        thick_line(cv, cx + 1, body_y - 2, cx + 1, body_y + 4, 0, VOID_BODY)
        cv.px(cx, top_y + 2, SIGNAL_PALE)
    elif frame in (2, 3):
        # Hostile forward tracking glide (angled diagonally right)
        lift = -1 if frame == 2 else 1
        hx, hy = 25, 13 + lift
        tx, ty = 15, 22 + lift
        # 3 separated trailing wick ribbons streaming backward
        ribbons = [
            [(tx - 1, ty - 2), (9, ty + 3), (4, 34 - lift)],
            [(tx, ty + 2), (11, ty + 10), (7, 40)],
            [(tx + 3, ty + 4), (16, ty + 12), (13, 41 + lift)],
        ]
        for pts in ribbons:
            tapered_curve(cv, pts, 0.75, 0.25, ASH_MID)
            cv.px(pts[-1][0], pts[-1][1], CHALK_HIGH)
        # Tilted forward body spindle
        fill_poly(cv, [(hx + 5, hy - 3), (hx - 4, hy - 5), (tx - 3, ty), (tx + 3, ty + 5), (hx + 2, hy + 4)], VERDIGRIS_MID)
        fill_poly(cv, [(hx + 3, hy - 2), (hx - 3, hy - 3), (tx - 1, ty), (tx + 2, ty + 3), (hx + 1, hy + 2)], BONE_LIGHT)
        thick_line(cv, tx, ty - 1, hx + 1, hy - 2, 0, CHALK_HIGH)
        # Forward slit maw
        thick_line(cv, hx + 2, hy - 1, hx + 4, hy + 2, 0, VOID_BODY)
        cv.px(hx + 3, hy - 1, SIGNAL_PALE)
    elif frame == 4:
        # Flared pale filament lock-on tell (unmistakable umbrella/halo flare)
        cx, cy = 19, 15
        flares = [
            [(cx - 5, cy + 2), (cx - 12, cy + 6), (cx - 15, cy + 14)],
            [(cx - 3, cy + 7), (cx - 9, cy + 16), (cx - 10, 41)],
            [(cx, cy + 9), (cx, cy + 20), (cx, 43)],
            [(cx + 3, cy + 7), (cx + 9, cy + 16), (cx + 10, 41)],
            [(cx + 5, cy + 2), (cx + 12, cy + 6), (cx + 15, cy + 14)],
        ]
        for pts in flares:
            tapered_curve(cv, pts, 0.7, 0.25, BONE_LIGHT)
            disc(cv, pts[-1][0], pts[-1][1], 0, SIGNAL_PALE)
            cv.px(pts[-1][0], pts[-1][1], SIGNAL_PALE)
        # Taut flared bell mantle
        fill_poly(cv, [(cx, 5), (cx - 8, cy + 1), (cx - 5, cy + 9), (cx + 5, cy + 9), (cx + 8, cy + 1)], BONE_LIGHT)
        fill_poly(cv, [(cx, 7), (cx - 5, cy + 1), (cx - 3, cy + 7), (cx + 3, cy + 7), (cx + 5, cy + 1)], CHALK_HIGH)
        thick_line(cv, cx, 9, cx, cy + 5, 0, VOID_BODY)
        cv.px(cx, 7, SIGNAL_PALE)
    else:
        # Frame 5: extended whip-lash strike reaching far right
        bx, by = 11, 18
        # Rear stabilizer filaments separated cleanly
        tapered_curve(cv, [(bx - 3, by + 4), (6, 29), (4, 40)], 0.65, 0.22, ASH_MID)
        tapered_curve(cv, [(bx + 1, by + 5), (9, 32), (10, 42)], 0.65, 0.22, ASH_MID)
        tapered_curve(cv, [(bx + 4, by + 4), (14, 30), (16, 38)], 0.55, 0.20, VERDIGRIS_MID)
        # Extended primary whip-lash filament shooting horizontally right with barb
        tapered_curve(cv, [(bx + 6, by), (20, by - 2), (28, by), (33, by)], 1.0, 0.35, CHALK_HIGH)
        fill_poly(cv, [(29, by - 3), (35, by), (29, by + 3), (31, by)], SIGNAL_PALE)
        # Stretched forward-lunging parasite body
        fill_poly(cv, [(bx - 6, by - 4), (bx + 4, by - 5), (bx + 8, by), (bx + 4, by + 5), (bx - 5, by + 5)], VERDIGRIS_MID)
        fill_poly(cv, [(bx - 4, by - 2), (bx + 3, by - 3), (bx + 6, by), (bx + 3, by + 3), (bx - 3, by + 3)], BONE_LIGHT)
        thick_line(cv, bx - 2, by - 2, bx + 4, by - 2, 0, CHALK_HIGH)
        thick_line(cv, bx + 3, by - 1, bx + 6, by + 1, 0, VOID_BODY)

    add_outline(cv, OUTLINE)
    return cv


def build_wick_leech_sheet() -> XDimCanvas:
    sheet = XDimCanvas(38 * 6, 46)
    for f in range(6):
        blit(sheet, _draw_wick_leech_frame(f), f * 38, 0)
    return sheet


# ------------------------------------------------------------------ 4. Null Hound (6 frames, 52x38 -> 104x76)


def _draw_null_hound_frame(frame: int) -> XDimCanvas:
    cv = XDimCanvas(52, 38)
    gy = 35

    if frame in (0, 1):
        # Passive patrol/listen: upright long bone-stilted legs with tall negative-space gaps
        stride = -2 if frame == 0 else 2
        hx, hy = 21, 14 + (0 if frame == 0 else -1)
        skull_c = (39, 11 + (0 if frame == 0 else -2))
        legs = [
            [(hx - 8, hy + 4), (hx - 13 - stride, 24), (hx - 11 - stride, gy)],
            [(hx - 3, hy + 5), (hx - 6 + stride, 25), (hx - 4 + stride, gy)],
            [(hx + 5, hy + 4), (hx + 4 + stride, 24), (hx + 6 + stride, gy)],
            [(hx + 10, hy + 3), (hx + 14 - stride, 24), (hx + 13 - stride, gy)],
        ]
        tail = [(hx - 10, hy + 1), (hx - 16, hy + 3), (hx - 18, hy + 9)]
        body_pts = [(hx - 11, hy + 1), (hx - 6, hy - 3), (hx + 6, hy - 3), (hx + 12, hy + 1), (hx + 9, hy + 6), (hx - 8, hy + 5)]
    elif frame in (2, 3):
        # Hostile crouched stalk
        stride = -4 if frame == 2 else 4
        hx, hy = 22, 18 + (0 if frame == 2 else 1)
        skull_c = (40, 17)
        legs = [
            [(hx - 9, hy + 3), (hx - 15 - stride // 2, 26), (hx - 14 - stride, gy)],
            [(hx - 4, hy + 4), (hx - 7 + stride // 2, 27), (hx - 5 + stride, gy)],
            [(hx + 6, hy + 3), (hx + 6 + stride // 2, 26), (hx + 8 + stride, gy)],
            [(hx + 10, hy + 2), (hx + 14 - stride // 2, 26), (hx + 15 - stride, gy)],
        ]
        tail = [(hx - 11, hy), (hx - 17, hy + 1), (hx - 20, hy - 1)]
        body_pts = [(hx - 11, hy), (hx - 5, hy - 3), (hx + 7, hy - 2), (hx + 12, hy + 2), (hx + 8, hy + 6), (hx - 9, hy + 5)]
    elif frame == 4:
        # Flat coiled dry_click lock crouch (cocked haunches raised behind flattened shoulders)
        hx, hy = 21, 24
        skull_c = (40, 26)
        legs = [
            [(hx - 9, hy + 1), (hx - 17, 21), (hx - 15, gy)],
            [(hx - 4, hy + 3), (hx - 9, 28), (hx - 8, gy)],
            [(hx + 7, hy + 3), (hx + 12, 30), (hx + 11, gy)],
            [(hx + 11, hy + 2), (hx + 17, 30), (hx + 19, gy)],
        ]
        tail = [(hx - 11, hy - 1), (hx - 16, hy - 5), (hx - 19, hy - 7)]
        body_pts = [(hx - 11, hy - 1), (hx - 4, hy - 3), (hx + 7, hy), (hx + 12, hy + 3), (hx + 8, hy + 6), (hx - 9, hy + 4)]
    else:
        # Frame 5: stretched airborne ballistic pounce (clean margin inside 52x38)
        hx, hy = 26, 13
        skull_c = (43, 12)
        legs = [
            [(hx - 11, hy + 2), (hx - 18, hy + 6), (hx - 21, hy + 9)],
            [(hx - 8, hy + 3), (hx - 14, hy + 9), (hx - 17, hy + 13)],
            [(hx + 9, hy + 1), (hx + 16, hy + 3), (hx + 20, hy + 7)],
            [(hx + 11, hy + 3), (hx + 17, hy + 7), (hx + 19, hy + 11)],
        ]
        tail = [(hx - 12, hy - 1), (hx - 18, hy - 2), (hx - 21, hy)]
        body_pts = [(hx - 12, hy), (hx - 4, hy - 3), (hx + 8, hy - 2), (hx + 13, hy + 1), (hx + 9, hy + 4), (hx - 9, hy + 4)]

    # Tail
    tapered_curve(cv, tail, 1.0, 0.3, VERDIGRIS_MID)

    # 4 long bone-stilted legs (crisp negative space between legs)
    for idx, lpts in enumerate(legs):
        upper_col = SLATE_DARK if idx % 2 == 0 else VERDIGRIS_MID
        thick_line(cv, lpts[0][0], lpts[0][1], lpts[1][0], lpts[1][1], 0, upper_col)
        thick_line(cv, lpts[1][0], lpts[1][1], lpts[2][0], lpts[2][1], 0, ASH_MID)
        cv.px(lpts[1][0], lpts[1][1], BONE_LIGHT)
        cv.px(lpts[2][0], lpts[2][1], CHALK_HIGH)

    # Gaunt ribbed torso
    fill_poly(cv, body_pts, SLATE_DARK)
    thick_line(cv, body_pts[1][0], body_pts[1][1], body_pts[2][0], body_pts[2][1], 0, ASH_MID)
    thick_line(cv, body_pts[1][0] + 2, body_pts[1][1] + 1, body_pts[2][0] - 1, body_pts[2][1] + 1, 0, BONE_LIGHT)
    # Faint exposed rib ticks
    for rx in range(hx - 6, hx + 5, 3):
        thick_line(cv, rx, hy, rx - 1, hy + 3, 0, VERDIGRIS_MID)
    # Neck bridge connecting torso to smooth pale faceless skull
    thick_line(cv, hx + 10, hy, skull_c[0] - 3, skull_c[1], 1, SLATE_DARK)
    thick_line(cv, hx + 10, hy - 1, skull_c[0] - 3, skull_c[1] - 1, 0, ASH_MID)

    # Smooth pale faceless skull (strictly EYELESS — smooth blank dome + subtle lower jaw seam)
    sx, sy = skull_c
    fill_ellipse(cv, sx, sy, 5.2, 3.6, BONE_LIGHT)
    fill_ellipse(cv, sx + 0.6, sy - 0.8, 3.9, 2.3, CHALK_HIGH)
    cv.px(sx + 1, sy - 2, SIGNAL_PALE)
    # Subtle closed jaw line (dry_click glint on frame 4 lock crouch)
    if frame == 4:
        thick_line(cv, sx + 1, sy + 2, sx + 5, sy + 2, 0, VOID_BODY)
        cv.px(sx + 4, sy + 1, SIGNAL_PALE)
        cv.px(sx + 6, sy + 1, SIGNAL_PALE)
    elif frame == 5:
        thick_line(cv, sx + 1, sy + 2, sx + 6, sy + 3, 0, VOID_BODY)
        cv.px(sx + 5, sy + 1, SIGNAL_PALE)
    else:
        thick_line(cv, sx + 1, sy + 2, sx + 4, sy + 2, 0, SLATE_DARK)

    add_outline(cv, OUTLINE)
    return cv


def build_null_hound_sheet() -> XDimCanvas:
    sheet = XDimCanvas(52 * 6, 38)
    for f in range(6):
        blit(sheet, _draw_null_hound_frame(f), f * 52, 0)
    return sheet


# ------------------------------------------------------------------ 5. Seam Eater (6 frames, 48x28 -> 96x56)


def _draw_seam_eater_frame(frame: int) -> XDimCanvas:
    cv = XDimCanvas(48, 28)
    gy = 25

    if frame == 5:
        # Curled retreat/recovery posture (segmented arched C-curl with tucked legs)
        cx, cy = 22, 17
        for i in range(4):
            lx = cx - 9 + i * 5
            thick_line(cv, lx, cy + 3, lx - 3, gy, 0, SLATE_DARK)
            cv.px(lx - 3, gy, ASH_MID)
        # Segmented hunched back plates curving downward at tail and head
        hull_c = [
            (cx - 12, cy + 3),
            (cx - 10, cy - 3),
            (cx - 3, cy - 7),
            (cx + 5, cy - 6),
            (cx + 11, cy - 1),
            (cx + 12, cy + 5),
            (cx + 5, cy + 4),
            (cx - 5, cy + 5),
        ]
        fill_poly(cv, hull_c, SLATE_DARK)
        thick_line(cv, cx - 3, cy - 6, cx + 5, cy - 5, 0, VERDIGRIS_MID)
        for sx in (cx - 6, cx - 1, cx + 4):
            thick_line(cv, sx, cy - 5, sx - 1, cy + 3, 0, VOID_BODY)
            cv.px(sx + 1, cy - 5, ASH_MID)
        # Tucked pale mandible tips curving inward under brow
        thick_line(cv, cx + 10, cy + 2, cx + 13, cy + 5, 0, BONE_LIGHT)
        thick_line(cv, cx + 8, cy + 4, cx + 11, cy + 6, 0, ASH_MID)
        add_outline(cv, OUTLINE)
        return cv

    # Body placement and width per state
    if frame in (0, 1):
        cx, cy, rx, ry = 22, 20, 14.0, 3.6
        leg_phase = 0 if frame == 0 else 2
    elif frame == 2:
        # Hostile flush skitter
        cx, cy, rx, ry = 22, 18, 14.5, 4.2
        leg_phase = -2
    elif frame == 3:
        # Wide-split pale mandible crack tell
        cx, cy, rx, ry = 19, 18, 13.0, 4.6
        leg_phase = 0
    else:
        # Frame 4: elongated forward snap lunge (clean right margin inside 48x28)
        cx, cy, rx, ry = 22, 18, 14.5, 3.4
        leg_phase = 2

    # Splayed negative-space centipede legs (5 pairs with crisp empty gaps)
    num_legs = 5
    for i in range(num_legs):
        u = -0.78 + i * (1.56 / (num_legs - 1))
        bx = int(round(cx + u * rx))
        by = cy + 2
        sw = (leg_phase if i % 2 == 0 else -leg_phase) if frame != 3 else 0
        knee_x = bx + (-2 if u < 0 else (2 if u > 0 else 0)) + sw // 2
        knee_y = by - (2 if frame == 2 else 1)
        foot_x = bx + (-4 if u < 0 else (4 if u > 0 else 0)) + sw
        foot_y = gy - (2 if frame == 4 and i == num_legs - 1 else 0)
        thick_line(cv, bx, by, knee_x, knee_y, 0, SLATE_DARK)
        thick_line(cv, knee_x, knee_y, foot_x, foot_y, 0, ASH_MID)
        cv.px(knee_x, knee_y, BONE_LIGHT)

    # Flat low-profile architectural carapace segments
    hull = [
        (cx - int(round(rx)), cy + 1),
        (cx - int(round(rx * 0.65)), cy - int(round(ry))),
        (cx + int(round(rx * 0.55)), cy - int(round(ry))),
        (cx + int(round(rx)), cy - 1),
        (cx + int(round(rx * 0.85)), cy + 3),
        (cx - int(round(rx * 0.90)), cy + 3),
    ]
    fill_poly(cv, hull, SLATE_DARK)
    thick_line(cv, hull[1][0], hull[1][1], hull[2][0], hull[2][1], 0, VERDIGRIS_MID)
    for seg_x in range(cx - int(round(rx * 0.55)), cx + int(round(rx * 0.45)), 5):
        thick_line(cv, seg_x, cy - int(round(ry)) + 1, seg_x - 1, cy + 2, 0, VOID_BODY)
        cv.px(seg_x + 1, cy - int(round(ry)) + 1, ASH_MID)

    # Mandibles / crack tell per state
    mx = cx + int(round(rx))
    if frame == 3:
        # Wide-split pale mandible crack tell (stone_scrape fissure telegraph!)
        fill_poly(cv, [(mx - 3, cy - 3), (mx + 9, cy - 9), (mx + 7, cy - 4), (mx, cy)], VERDIGRIS_MID)
        fill_poly(cv, [(mx - 3, cy + 2), (mx + 9, cy + 6), (mx + 7, cy + 3), (mx, cy + 1)], VERDIGRIS_MID)
        thick_line(cv, mx - 2, cy - 2, mx + 8, cy - 8, 0, CHALK_HIGH)
        thick_line(cv, mx - 2, cy + 2, mx + 8, cy + 5, 0, CHALK_HIGH)
        # Bright stark crack mouth interior
        fill_poly(cv, [(mx - 3, cy - 2), (mx + 4, cy - 3), (mx + 2, cy), (mx + 4, cy + 2), (mx - 3, cy + 1)], SIGNAL_PALE)
        cv.px(mx + 8, cy - 8, SIGNAL_PALE)
        cv.px(mx + 8, cy + 5, SIGNAL_PALE)
    elif frame == 4:
        # Elongated snapping chisel mandibles lunging forward
        fill_poly(cv, [(mx - 2, cy - 2), (mx + 6, cy - 2), (mx + 5, cy + 1), (mx - 2, cy + 1)], BONE_LIGHT)
        fill_poly(cv, [(mx - 2, cy + 1), (mx + 6, cy + 2), (mx + 5, cy + 4), (mx - 2, cy + 3)], BONE_LIGHT)
        thick_line(cv, mx, cy - 1, mx + 6, cy - 1, 0, SIGNAL_PALE)
        thick_line(cv, mx + 1, cy + 1, mx + 6, cy + 1, 0, VOID_BODY)
    else:
        # Closed chisel fissure seam at front
        thick_line(cv, mx - 1, cy - 1, mx + 4, cy - 2, 0, BONE_LIGHT)
        thick_line(cv, mx - 1, cy + 1, mx + 4, cy + 2, 0, ASH_MID)
        cv.px(mx + 3, cy - 2, CHALK_HIGH)

    add_outline(cv, OUTLINE)
    return cv


def build_seam_eater_sheet() -> XDimCanvas:
    sheet = XDimCanvas(48 * 6, 28)
    for f in range(6):
        blit(sheet, _draw_seam_eater_frame(f), f * 48, 0)
    return sheet


def _verify_sheet(path: Path, exp_sz: tuple[int, int], cell_sz: tuple[int, int]) -> str:
    img = Image.open(path).convert("RGBA")
    assert img.size == exp_sz, f"{path.name}: size {img.size} != {exp_sz}"
    assert exp_sz[0] == cell_sz[0] * 6 and exp_sz[1] == cell_sz[1], f"{path.name}: hframes!=6"
    arr = np.array(img)
    alpha = arr[:, :, 3]
    assert np.any(alpha == 0) and np.any(alpha == 255), f"{path.name}: missing binary transparency"
    assert set(np.unique(alpha).tolist()) <= {0, 255}, f"{path.name}: semi-transparent pixels found"
    opaque = arr[alpha == 255][:, :3]
    uniq_rgb = {tuple(int(v) for v in row) for row in np.unique(opaque, axis=0)}
    assert len(uniq_rgb) <= 10, f"{path.name}: color count {len(uniq_rgb)} > 10"
    assert uniq_rgb <= XDIM_PALETTE_SET, f"{path.name}: off-palette colors {uniq_rgb - XDIM_PALETTE_SET}"
    # Confirm every cell has opaque pixels and binary alpha
    non_empty = 0
    for f in range(6):
        x0 = f * cell_sz[0]
        cell_a = alpha[:, x0 : x0 + cell_sz[0]]
        assert np.any(cell_a == 255), f"{path.name}: frame {f} is empty"
        non_empty += 1
    # Check monochrome-safe luminance span (max - min of non-outline pixels)
    body_rgb = opaque[np.any(opaque != np.array([4, 3, 5]), axis=1)]
    lums = 0.2126 * body_rgb[:, 0] + 0.7152 * body_rgb[:, 1] + 0.0722 * body_rgb[:, 2]
    span = float(np.max(lums) - np.min(lums))
    assert span >= 120.0, f"{path.name}: low luminance contrast span {span:.1f}"
    return f"{img.width}x{img.height} frames={non_empty} colors={len(uniq_rgb)} lum_span={span:.1f} bytes={path.stat().st_size}"


def main() -> None:
    OUT_DIR.mkdir(parents=True, exist_ok=True)
    specs = [
        ("segment_choir_sheet", build_segment_choir_sheet(), OUT_DIR / "segment_choir_sheet.png", (672, 64), (112, 64)),
        ("spike_buster_sheet", build_spike_buster_sheet(), OUT_DIR / "spike_buster_sheet.png", (528, 72), (88, 72)),
        ("wick_leech_sheet", build_wick_leech_sheet(), OUT_DIR / "wick_leech_sheet.png", (456, 92), (76, 92)),
        ("null_hound_sheet", build_null_hound_sheet(), OUT_DIR / "null_hound_sheet.png", (624, 76), (104, 76)),
        ("seam_eater_sheet", build_seam_eater_sheet(), OUT_DIR / "seam_eater_sheet.png", (576, 56), (96, 56)),
    ]
    for name, cv, out_path, exp_sz, cell_sz in specs:
        img = upscale_nearest(cv.to_image(opaque_rgb=False), SPR_SCALE)
        img.save(out_path, format="PNG")
        stats = _verify_sheet(out_path, exp_sz, cell_sz)
        print(f"OK {name}: {stats}")


if __name__ == "__main__":
    main()
