#!/usr/bin/env python3
"""Deterministic 16-color Phase E combat VFX & bunker stencil pixel-art generator.

Generates all 17 RGBA PNG sprite sheets / stencils under assets/art/ch01/vfx/
authored at half-resolution native integer pixels (zero AA, zero blur, zero smooth
alpha ramps, Bayer 4x4 ordered dithering, crisp 1px #040305 outlines) and upscaled
EXACTLY 2x with Image.Resampling.NEAREST.

Every PNG strictly enforces:
- mode == "RGBA", exact dimensions
- binary alpha {0, 255} only (non-empty, not all-opaque)
- transparent pixels strictly (0, 0, 0, 0)
- <= 15 unique opaque RGB colors (<= 16 RGBA entries incl. transparent for asset_report.py)
- 100% zero human silhouettes anywhere
"""

from __future__ import annotations

import math
from pathlib import Path
from typing import Callable, Sequence

import numpy as np
from PIL import Image, ImageDraw, ImageFont

PROJECT_ROOT = Path("/home/dharmishthantal/the-lost-husk")
OUT_DIR = PROJECT_ROOT / "assets/art/ch01/vfx"
PREVIEW_PNG = Path(
    "/home/dharmishthantal/.gemini/antigravity/brain/d6729936-c369-45cb-a363-c9d4b3338ca2/phase_e_vfx_preview.png"
)

# ==============================================================================
# VISUAL BIBLE 02 PALETTE + SPECTRAL SUBSTITUTES
# ==============================================================================

PALETTE_HEX: list[str] = [
    "#040305",  # 0  INK — pitch void / crisp 1px outlines
    "#0A080C",  # 1  ABYSS — abyssal shadow
    "#140B10",  # 2  OX_DEEP — dark oxblood-plum shadow
    "#261118",  # 3  OX_DARK — dark oxblood iron / chitin shadow
    "#381820",  # 4  OX_MID — mid oxblood carapace / masonry
    "#4B1F27",  # 5  OX_LIT — lit oxblood bevel / rusted steel
    "#17221E",  # 6  FOG_DEEP — deep corpse-fog green
    "#22302B",  # 7  FOG_MID — mid corpse-fog green
    "#31443D",  # 8  FOG_LIT — lit verdigris / toxic ampoule
    "#4B5A53",  # 9  FOG_HI — pale toxic bubble / glass glint
    "#2C2A2E",  # 10 IRON_DK — dark riveted steel / shadow stone
    "#46454B",  # 11 IRON_LT — lit steel bevel / concrete shadow
    "#6D6A62",  # 12 BONE_MD — calcified bone / concrete midtone
    "#9A9484",  # 13 BONE_HI — calcified bone / chalk highlight
    "#692125",  # 14 ICHOR — dried oxblood / deep rust / coagulated ichor
    "#A63434",  # 15 ARTERIAL — wet arterial crimson / unparryable warning
    "#38F5FF",  # 16 CYAN — spectral parry / lantern accent (allowed sheets only)
    "#D8E4DE",  # 17 SPEC — cold blinding specular core (allowed sheets only)
]


def hex_to_rgb(h: str) -> tuple[int, int, int]:
    h = h.lstrip("#")
    return (int(h[0:2], 16), int(h[2:4], 16), int(h[4:6], 16))


PALETTE_RGB: list[tuple[int, int, int]] = [hex_to_rgb(h) for h in PALETTE_HEX]
PALETTE_ARR = np.array(PALETTE_RGB, dtype=np.uint8)
BASE_16_SET = set(PALETTE_RGB[:16])
SPECTRAL_18_SET = set(PALETTE_RGB)

C_INK = 0
C_ABYSS = 1
C_OX_DEEP = 2
C_OX_DARK = 3
C_OX_MID = 4
C_OX_LIT = 5
C_FOG_DEEP = 6
C_FOG_MID = 7
C_FOG_LIT = 8
C_FOG_HI = 9
C_IRON_DK = 10
C_IRON_LT = 11
C_BONE_MD = 12
C_BONE_HI = 13
C_ICHOR = 14
C_ARTERIAL = 15
C_CYAN = 16
C_SPEC = 17

SPECTRAL_SHEETS: set[str] = {
    "melee_slash_sheet.png",
    "pebble_sheet.png",
    "telegraph_glint_sheet.png",
    "hit_sparks_sheet.png",
    "stagger_halo_sheet.png",
    "parry_ward_sheet.png",
    "signpost_p2_combat.png",
}

# Standard 4x4 ordered Bayer matrix (0..15)
BAYER_4X4: tuple[tuple[int, ...], ...] = (
    (0, 8, 2, 10),
    (12, 4, 14, 6),
    (3, 11, 1, 9),
    (15, 7, 13, 5),
)


def bayer(x: int, y: int, t: float) -> bool:
    return (BAYER_4X4[y & 3][x & 3] + 0.5) / 16.0 < t


def bayer_pick(x: int, y: int, c_lo: int, c_hi: int, t: float) -> int:
    if t <= 0.0:
        return c_lo
    if t >= 1.0:
        return c_hi
    return c_hi if bayer(x, y, t) else c_lo


def clamp(v: float, lo: float, hi: float) -> float:
    return lo if v < lo else (hi if v > hi else v)


def lerp(a: float, b: float, t: float) -> float:
    return a + (b - a) * t


def hash2d(x: int, y: int, seed: int = 0) -> float:
    n = (x * 374761393 + y * 668265263 + seed * 2147483647) & 0xFFFFFFFF
    n = ((n ^ (n >> 13)) * 1274126177) & 0xFFFFFFFF
    n = n ^ (n >> 16)
    return (n & 0xFFFFFF) / float(0x1000000)


def rot_pt(x: float, y: float, angle: float, cx: float = 0.0, cy: float = 0.0) -> tuple[float, float]:
    ca, sa = math.cos(angle), math.sin(angle)
    dx, dy = x - cx, y - cy
    return (cx + dx * ca - dy * sa, cy + dx * sa + dy * ca)


def quad_bezier(
    p0: tuple[float, float],
    p1: tuple[float, float],
    p2: tuple[float, float],
    steps: int = 24,
) -> list[tuple[float, float]]:
    out: list[tuple[float, float]] = []
    for i in range(steps + 1):
        t = i / steps
        mt = 1.0 - t
        out.append(
            (
                mt * mt * p0[0] + 2.0 * mt * t * p1[0] + t * t * p2[0],
                mt * mt * p0[1] + 2.0 * mt * t * p1[1] + t * t * p2[1],
            )
        )
    return out


# ==============================================================================
# INDEXED PIXEL CANVAS
# ==============================================================================


class Canvas:
    """Integer-indexed pixel buffer; -1 == strictly transparent."""

    def __init__(self, w: int, h: int) -> None:
        self.w = w
        self.h = h
        self.buf = np.full((h, w), -1, dtype=np.int16)

    def px(self, x: int, y: int, c: int) -> None:
        if 0 <= x < self.w and 0 <= y < self.h:
            self.buf[y, x] = c

    def get(self, x: int, y: int) -> int:
        if 0 <= x < self.w and 0 <= y < self.h:
            return int(self.buf[y, x])
        return -1

    def rect(self, x0: int, y0: int, x1: int, y1: int, c: int) -> None:
        xa, xb = max(0, x0), min(self.w - 1, x1)
        ya, yb = max(0, y0), min(self.h - 1, y1)
        if xa <= xb and ya <= yb:
            self.buf[ya : yb + 1, xa : xb + 1] = c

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

    def thick_line(self, x0: float, y0: float, x1: float, y1: float, r: float, c: int) -> None:
        steps = max(2, int(math.hypot(x1 - x0, y1 - y0) * 2.0) + 1)
        r2 = r * r
        ri = int(math.ceil(r))
        for i in range(steps + 1):
            t = i / steps
            cx = x0 + (x1 - x0) * t
            cy = y0 + (y1 - y0) * t
            ix, iy = int(round(cx)), int(round(cy))
            for dy in range(-ri, ri + 1):
                for dx in range(-ri, ri + 1):
                    px_x, px_y = ix + dx, iy + dy
                    if (px_x - cx) ** 2 + (px_y - cy) ** 2 <= r2:
                        self.px(px_x, px_y, c)

    def disc(self, cx: float, cy: float, r: float, c: int) -> None:
        x0 = max(0, int(math.floor(cx - r)))
        x1 = min(self.w - 1, int(math.ceil(cx + r)))
        y0 = max(0, int(math.floor(cy - r)))
        y1 = min(self.h - 1, int(math.ceil(cy + r)))
        r2 = r * r
        for y in range(y0, y1 + 1):
            for x in range(x0, x1 + 1):
                if (x - cx) ** 2 + (y - cy) ** 2 <= r2:
                    self.px(x, y, c)

    def ellipse(self, cx: float, cy: float, rx: float, ry: float, c: int) -> None:
        if rx <= 0 or ry <= 0:
            return
        x0 = max(0, int(math.floor(cx - rx)))
        x1 = min(self.w - 1, int(math.ceil(cx + rx)))
        y0 = max(0, int(math.floor(cy - ry)))
        y1 = min(self.h - 1, int(math.ceil(cy + ry)))
        for y in range(y0, y1 + 1):
            dy = (y - cy) / ry
            for x in range(x0, x1 + 1):
                dx = (x - cx) / rx
                if dx * dx + dy * dy <= 1.0:
                    self.px(x, y, c)

    def poly(
        self,
        pts: Sequence[tuple[float, float]],
        c: int,
        fill_fn: Callable[[int, int], int] | None = None,
    ) -> set[tuple[int, int]]:
        n = len(pts)
        if n < 3:
            return set()
        ys = [p[1] for p in pts]
        y_min = max(0, int(math.floor(min(ys))))
        y_max = min(self.h - 1, int(math.ceil(max(ys))))
        filled: set[tuple[int, int]] = set()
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
                xa = max(0, int(math.floor(xs[k] + 0.5)))
                xb = min(self.w - 1, int(math.floor(xs[k + 1] - 0.5)))
                if xb < xa:
                    xb = max(0, min(self.w - 1, int(round(xs[k]))))
                for x in range(xa, xb + 1):
                    col = fill_fn(x, y) if fill_fn else c
                    if col >= 0:
                        self.px(x, y, col)
                        filled.add((x, y))
        return filled

    def outline_external(
        self,
        c: int = C_INK,
        skip_colors: set[int] | None = None,
        eight_way: bool = False,
    ) -> None:
        """Draw crisp 1px external outline onto transparent pixels bordering opaque pixels."""
        src = self.buf.copy()
        dirs = (
            ((-1, 0), (1, 0), (0, -1), (0, 1), (-1, -1), (1, -1), (-1, 1), (1, 1))
            if eight_way
            else ((-1, 0), (1, 0), (0, -1), (0, 1))
        )
        for y in range(self.h):
            for x in range(self.w):
                if src[y, x] != -1:
                    continue
                for dx, dy in dirs:
                    nx, ny = x + dx, y + dy
                    if 0 <= nx < self.w and 0 <= ny < self.h:
                        val = int(src[ny, nx])
                        if val >= 0 and val != c and (not skip_colors or val not in skip_colors):
                            self.buf[y, x] = c
                            break

    def outline_set_external(self, pix: set[tuple[int, int]], c: int = C_INK) -> None:
        """Outline only around a specific subset of pixels."""
        for x, y in pix:
            for dx, dy in ((-1, 0), (1, 0), (0, -1), (0, 1)):
                nx, ny = x + dx, y + dy
                if (nx, ny) not in pix and 0 <= nx < self.w and 0 <= ny < self.h and self.buf[ny, nx] == -1:
                    self.buf[ny, nx] = c

    def blit(self, other: Canvas, ox: int, oy: int) -> None:
        for y in range(other.h):
            dy = oy + y
            if not (0 <= dy < self.h):
                continue
            for x in range(other.w):
                val = int(other.buf[y, x])
                if val >= 0:
                    dx = ox + x
                    if 0 <= dx < self.w:
                        self.buf[dy, dx] = val

    def stamp_star4(
        self,
        cx: int,
        cy: int,
        rx: int,
        ry: int,
        c_core: int,
        c_arm: int,
        diag: int = 0,
        c_diag: int | None = None,
    ) -> None:
        """Razor-sharp 4-point star glint with optional diagonal whiskers."""
        cd = c_arm if c_diag is None else c_diag
        for dx in range(-rx, rx + 1):
            ax = abs(dx)
            if ax == 0:
                self.px(cx, cy, c_core)
            else:
                self.px(cx + dx, cy, c_core if ax <= max(1, rx // 3) else c_arm)
        for dy in range(-ry, ry + 1):
            ay = abs(dy)
            if ay > 0:
                self.px(cx, cy + dy, c_core if ay <= max(1, ry // 3) else c_arm)
        if rx >= 3 and ry >= 3:
            for sx, sy in ((-1, -1), (1, -1), (-1, 1), (1, 1)):
                self.px(cx + sx, cy + sy, c_core)
        if diag > 0:
            for k in range(1, diag + 1):
                col = c_core if k <= 1 else cd
                for sx, sy in ((-1, -1), (1, -1), (-1, 1), (1, 1)):
                    self.px(cx + sx * k, cy + sy * k, col)

    def to_rgba_2x(self) -> Image.Image:
        rgba = np.zeros((self.h, self.w, 4), dtype=np.uint8)
        mask = self.buf >= 0
        rgba[mask, :3] = PALETTE_ARR[self.buf[mask]]
        rgba[mask, 3] = 255
        img = Image.fromarray(rgba, mode="RGBA")
        return img.resize((self.w * 2, self.h * 2), Image.Resampling.NEAREST)


def build_sheet(frames: Sequence[Canvas]) -> Image.Image:
    fw, fh = frames[0].w, frames[0].h
    sheet = Canvas(fw * len(frames), fh)
    for i, fr in enumerate(frames):
        assert fr.w == fw and fr.h == fh
        sheet.blit(fr, i * fw, 0)
    return sheet.to_rgba_2x()


def draw_crescent_field(
    cv: Canvas,
    cx: float,
    cy: float,
    rx_outer: float,
    ry_outer: float,
    ang_start: float,
    ang_end: float,
    max_thick: float,
    taper_pow: float,
    shade_fn: Callable[[int, int, float, float], int],
    wobble_fn: Callable[[float], float] | None = None,
) -> set[tuple[int, int]]:
    """Analytic crisp crescent smear rasterizer.

    u in [0,1]: angle progress from trailing tail (0) to leading razor tip (1) — or custom.
    v in [0,1]: radial progress from inner hollow edge (0) to outer blade edge (1).
    """
    filled: set[tuple[int, int]] = set()
    span = ang_end - ang_start
    if abs(span) < 1e-4:
        return filled
    for y in range(cv.h):
        for x in range(cv.w):
            dx = (x - cx) / max(1e-4, rx_outer)
            dy = (y - cy) / max(1e-4, ry_outer)
            ang = math.atan2(dy, dx)
            # Unwrap relative to mid-angle
            mid = 0.5 * (ang_start + ang_end)
            diff = (ang - mid + math.pi) % (2.0 * math.pi) - math.pi
            u = 0.5 + diff / span
            if u < 0.0 or u > 1.0:
                continue
            r_norm = math.hypot(dx, dy)
            wob = wobble_fn(u) if wobble_fn else 0.0
            outer_r = 1.0 + wob
            # Asymmetric sharp crescent taper peaking near leading side
            envelope = math.sin(math.pi * u) ** taper_pow
            # Skew peak toward u=0.68 for whipping momentum
            skew = 0.72 + 0.52 * u
            thick_frac = clamp(max_thick * envelope * skew, 0.0, 0.92)
            inner_r = outer_r - thick_frac
            if thick_frac <= 0.008 or r_norm > outer_r or r_norm < inner_r:
                continue
            v = clamp((r_norm - inner_r) / max(1e-4, thick_frac), 0.0, 1.0)
            col = shade_fn(x, y, u, v)
            if col >= 0:
                cv.px(x, y, col)
                filled.add((x, y))
    return filled


# ==============================================================================
# 1. MELEE SLASH SHEET (native 64x48 x 4 -> 512x96)
# ==============================================================================


def make_melee_slash_sheet() -> Image.Image:
    frames: list[Canvas] = []
    # f0: crisp emerging polearm lead strike sweeping boldly across right
    c0 = Canvas(64, 48)

    def s0(x: int, y: int, u: float, v: float) -> int:
        if v > 0.76:
            return C_SPEC if u > 0.18 else C_BONE_HI
        if v > 0.54:
            return C_CYAN if (u > 0.70 and v > 0.64) else bayer_pick(x, y, C_BONE_HI, C_SPEC, (v - 0.54) / 0.24)
        if v > 0.28:
            return bayer_pick(x, y, C_BONE_MD, C_BONE_HI, (v - 0.28) / 0.26)
        if v > 0.14:
            return bayer_pick(x, y, C_IRON_LT, C_BONE_MD, (v - 0.14) / 0.16)
        return bayer_pick(x, y, C_IRON_DK, C_IRON_LT, v / 0.14)

    draw_crescent_field(
        c0,
        cx=14.0,
        cy=24.0,
        rx_outer=44.0,
        ry_outer=20.0,
        ang_start=-1.40,
        ang_end=0.68,
        max_thick=0.52,
        taper_pow=0.62,
        shade_fn=s0,
    )
    c0.stamp_star4(54, 34, 3, 2, C_SPEC, C_CYAN)
    c0.px(56, 36, C_CYAN)
    c0.px(58, 37, C_SPEC)
    c0.px(50, 12, C_CYAN)
    c0.outline_external(C_INK)
    frames.append(c0)

    # f1: wide full bone+steel crescent smear sweeping RIGHT with Bayer wake + cyan spark edge
    c1 = Canvas(64, 48)

    def s1(x: int, y: int, u: float, v: float) -> int:
        # Thin trailing wake fades into Bayer striations toward inner arc
        streak = math.sin(v * 22.0 + u * 5.0)
        if v > 0.84:
            if u > 0.36 and (x + y) % 5 == 0:
                return C_CYAN
            return C_SPEC
        if v > 0.68:
            if u > 0.58 and streak > 0.62:
                return C_CYAN
            return bayer_pick(x, y, C_BONE_HI, C_SPEC, (v - 0.66) * 4.0)
        if v > 0.44:
            if streak < -0.78 and u < 0.55:
                return C_IRON_LT
            return bayer_pick(x, y, C_BONE_MD, C_BONE_HI, (v - 0.42) * 3.8)
        if v > 0.22:
            if u < 0.38 and not bayer(x, y, u * 2.2 + 0.15):
                return -1
            return bayer_pick(x, y, C_IRON_LT, C_BONE_MD, (v - 0.20) * 4.2)
        if not bayer(x, y, (v / 0.22) * (0.35 + 0.65 * u)):
            return -1
        return bayer_pick(x, y, C_IRON_DK, C_IRON_LT, v / 0.22)

    draw_crescent_field(
        c1,
        cx=12.0,
        cy=24.0,
        rx_outer=47.0,
        ry_outer=21.0,
        ang_start=-1.48,
        ang_end=1.22,
        max_thick=0.72,
        taper_pow=0.58,
        shade_fn=s1,
        wobble_fn=lambda u: 0.025 * math.sin(u * 19.0),
    )
    # Razor cyan edge sparks flying off the sweeping outer blade crest
    c1.stamp_star4(58, 22, 3, 2, C_SPEC, C_CYAN)
    c1.px(60, 29, C_CYAN)
    c1.px(61, 28, C_SPEC)
    c1.px(54, 11, C_CYAN)
    c1.px(56, 38, C_SPEC)
    c1.px(53, 41, C_CYAN)
    c1.outline_external(C_INK)
    frames.append(c1)

    # f2: fracturing crescent wake breaking into bold curved steel/bone blade shards
    c2 = Canvas(64, 48)

    def s2(x: int, y: int, u: float, v: float) -> int:
        if u < 0.18 and not bayer(x, y, u * 3.0):
            return -1
        if 0.33 < u < 0.41 and v < 0.60:
            return -1
        if 0.66 < u < 0.72 and v < 0.50:
            return -1
        if v < 0.26 and not bayer(x, y, v * 2.5):
            return -1
        if v > 0.78:
            return C_SPEC if u > 0.42 else (C_CYAN if int(u * 18) % 3 == 0 else C_BONE_HI)
        if v > 0.54:
            return bayer_pick(x, y, C_BONE_MD, C_BONE_HI, (v - 0.54) * 3.8)
        if v > 0.30:
            return bayer_pick(x, y, C_IRON_LT, C_BONE_MD, (v - 0.30) * 3.4)
        return bayer_pick(x, y, C_IRON_DK, C_IRON_LT, v * 3.0)

    draw_crescent_field(
        c2,
        cx=14.0,
        cy=24.0,
        rx_outer=46.0,
        ry_outer=21.0,
        ang_start=-1.24,
        ang_end=1.35,
        max_thick=0.58,
        taper_pow=0.66,
        shade_fn=s2,
        wobble_fn=lambda u: 0.035 * math.sin(u * 23.0 + 1.2),
    )
    for sx, sy, col in ((60, 17, C_SPEC), (61, 25, C_CYAN), (58, 34, C_BONE_HI), (50, 42, C_CYAN), (40, 8, C_BONE_HI)):
        c2.px(sx, sy, col)
        c2.px(sx - 1, sy, C_BONE_MD if col == C_BONE_HI else col)
    c2.outline_external(C_INK)
    frames.append(c2)

    # f3: dissipating crisp curved bone/steel arc shards & cyan flecks
    c3 = Canvas(64, 48)

    def s3(x: int, y: int, u: float, v: float) -> int:
        if v < 0.46:
            return -1
        if 0.24 < u < 0.34 or 0.52 < u < 0.62 or 0.78 < u < 0.85:
            return -1
        if v < 0.70 and not bayer(x, y, 0.55):
            return -1
        if v > 0.82:
            return C_SPEC if u > 0.60 else (C_CYAN if u > 0.35 else C_BONE_HI)
        return C_BONE_MD if bayer(x, y, v * 0.92) else C_IRON_LT

    draw_crescent_field(
        c3,
        cx=16.0,
        cy=24.0,
        rx_outer=45.0,
        ry_outer=21.0,
        ang_start=-1.02,
        ang_end=1.34,
        max_thick=0.40,
        taper_pow=0.78,
        shade_fn=s3,
    )
    for fx, fy, fc in (
        (46, 9, C_BONE_HI),
        (56, 15, C_CYAN),
        (60, 22, C_SPEC),
        (59, 29, C_BONE_HI),
        (55, 36, C_IRON_LT),
        (48, 41, C_CYAN),
        (42, 43, C_BONE_MD),
    ):
        c3.px(fx, fy, fc)
        c3.px(fx - 1, fy, C_CYAN if fc == C_SPEC else C_BONE_MD)
    c3.outline_external(C_INK)
    frames.append(c3)
    return build_sheet(frames)


# ==============================================================================
# 2. PEBBLE SHEET (native 16x16 x 4 -> 128x32)
# ==============================================================================


def _draw_granite_stone(
    cv: Canvas,
    pts: Sequence[tuple[float, float]],
    cx: float,
    cy: float,
    seed: int,
    cracked: bool = False,
) -> set[tuple[int, int]]:
    def shade(x: int, y: int) -> int:
        # Upper-left faceted lighting + stone pits
        nx = (x - cx) / 5.5
        ny = (y - cy) / 5.0
        lum = 0.56 - 0.36 * nx - 0.42 * ny + (hash2d(x, y, seed) - 0.5) * 0.22
        if cracked:
            if lum > 0.72:
                return C_BONE_HI
            if lum > 0.50:
                return C_BONE_MD
            if lum > 0.28:
                return C_IRON_LT
            return C_OX_MID
        if lum > 0.76:
            return C_BONE_HI
        if lum > 0.50:
            return bayer_pick(x, y, C_BONE_MD, C_BONE_HI, (lum - 0.50) / 0.26)
        if lum > 0.26:
            return bayer_pick(x, y, C_IRON_LT, C_BONE_MD, (lum - 0.26) / 0.24)
        return C_IRON_DK

    pix = cv.poly(pts, C_BONE_MD, fill_fn=shade)
    return pix


def make_pebble_sheet() -> Image.Image:
    frames: list[Canvas] = []
    # f0: tumbling granite pebble (0 deg)
    c0 = Canvas(16, 16)
    base_pts = [(4, 6), (7, 4), (11, 5), (12, 8), (10, 11), (6, 11), (3, 9)]
    _draw_granite_stone(c0, base_pts, 7.5, 7.5, seed=11)
    c0.px(6, 6, C_BONE_HI)
    c0.px(9, 8, C_IRON_DK)
    c0.px(1, 8, C_IRON_LT)  # crisp motion fleck
    c0.outline_external(C_INK)
    frames.append(c0)

    # f1: tumbling granite pebble (rotated ~115 deg)
    c1 = Canvas(16, 16)
    rot_pts = [rot_pt(x, y, 2.0, 7.5, 7.5) for x, y in base_pts]
    _draw_granite_stone(c1, rot_pts, 7.5, 7.5, seed=29)
    c1.px(6, 5, C_BONE_HI)
    c1.px(8, 9, C_IRON_DK)
    c1.px(2, 5, C_IRON_LT)
    c1.outline_external(C_INK)
    frames.append(c1)

    # f2: resting pebble settled low + pale cyan pickup glint above
    c2 = Canvas(16, 16)
    rest_pts = [(4, 10), (7, 8), (11, 9), (12, 12), (10, 14), (5, 14), (3, 12)]
    _draw_granite_stone(c2, rest_pts, 7.5, 11.2, seed=41)
    c2.px(6, 9, C_BONE_HI)
    c2.px(7, 9, C_BONE_HI)
    c2.outline_external(C_INK)
    # 4-point cyan pickup glint floating above
    c2.stamp_star4(9, 4, 2, 2, C_SPEC, C_CYAN)
    c2.px(5, 5, C_CYAN)
    frames.append(c2)

    # f3: boss-returned arterial-cracked glowing pebble
    c3 = Canvas(16, 16)
    ret_pts = [(3, 6), (7, 3), (12, 5), (13, 9), (10, 13), (5, 12), (2, 9)]
    _draw_granite_stone(c3, ret_pts, 7.5, 8.0, seed=59, cracked=True)
    # Glowing arterial fault lines splitting from center core
    for x, y, col in (
        (7, 8, C_ARTERIAL),
        (8, 8, C_ARTERIAL),
        (6, 7, C_ARTERIAL),
        (5, 6, C_ICHOR),
        (8, 7, C_ARTERIAL),
        (9, 6, C_ARTERIAL),
        (10, 5, C_ICHOR),
        (7, 9, C_ARTERIAL),
        (8, 10, C_ICHOR),
        (9, 11, C_ARTERIAL),
        (5, 9, C_ICHOR),
        (4, 10, C_ARTERIAL),
        (10, 8, C_ARTERIAL),
        (11, 9, C_ICHOR),
    ):
        c3.px(x, y, col)
    c3.px(7, 7, C_BONE_HI)  # scorching crack specular spark
    # Menacing exterior ember flecks
    c3.px(2, 4, C_ARTERIAL)
    c3.px(14, 6, C_ARTERIAL)
    c3.px(13, 12, C_ICHOR)
    c3.outline_external(C_INK)
    frames.append(c3)
    return build_sheet(frames)


# ==============================================================================
# 3. PEBBLE CRATE SHEET (native 40x32 x 2 -> 160x64)
# ==============================================================================


def _draw_crate_body(cv: Canvas) -> None:
    # Base floor shadow strip
    cv.rect(4, 30, 35, 30, C_ABYSS)
    # Main dark-oxblood riveted steel panel body
    for y in range(13, 30):
        for x in range(5, 34):
            # Side bevel steel angle-iron straps
            if x <= 7 or x >= 31:
                c = C_IRON_LT if x in (6, 32) and y < 27 else C_IRON_DK
            elif y >= 27:
                c = C_IRON_DK
            else:
                # Recessed oxblood iron panel
                shade = 1.0 - (y - 13) / 17.0
                if y == 13 or y == 14:
                    c = C_OX_LIT
                elif shade > 0.65:
                    c = bayer_pick(x, y, C_OX_MID, C_OX_LIT, (shade - 0.65) * 2.4)
                elif shade > 0.30:
                    c = bayer_pick(x, y, C_OX_DARK, C_OX_MID, (shade - 0.30) * 2.5)
                else:
                    c = bayer_pick(x, y, C_OX_DEEP, C_OX_DARK, shade * 3.0)
                # Subtle rust wear speckles
                if hash2d(x, y, 307) > 0.89 and y > 17:
                    c = C_ICHOR
            cv.px(x, y, c)
    # Central riveted horizontal band
    cv.rect(5, 19, 33, 21, C_IRON_DK)
    cv.line(6, 19, 32, 19, C_IRON_LT)
    # Recessed dark steel side carrying handles
    cv.rect(3, 18, 4, 22, C_IRON_DK)
    cv.px(3, 19, C_IRON_LT)
    cv.rect(34, 18, 35, 22, C_IRON_DK)
    cv.px(35, 19, C_IRON_LT)
    # Diagonal hazard / reinforcement bar on lower panel (dried ichor stripe)
    for k in range(5):
        cv.line(14 + k, 26, 18 + k, 22, C_ICHOR if k in (1, 2) else C_OX_LIT)
        cv.line(21 + k, 26, 25 + k, 22, C_ICHOR if k in (1, 2) else C_OX_LIT)
    # Front iron clasp plate
    cv.rect(17, 13, 21, 17, C_IRON_LT)
    cv.rect(18, 14, 20, 16, C_IRON_DK)
    cv.px(19, 15, C_ABYSS)
    # Crisp rivets on angle-iron straps & center band
    for rx, ry in (
        (6, 15),
        (32, 15),
        (6, 20),
        (11, 20),
        (27, 20),
        (32, 20),
        (6, 25),
        (32, 25),
        (9, 28),
        (19, 28),
        (29, 28),
    ):
        cv.px(rx, ry, C_BONE_MD)
        cv.px(rx + 1, ry + 1, C_INK)
    # Top lip rim bevel
    cv.rect(4, 11, 34, 12, C_IRON_LT)
    cv.line(5, 12, 33, 12, C_IRON_DK)
    # Dark interior well opening behind lip
    cv.rect(6, 8, 32, 10, C_ABYSS)
    cv.line(5, 8, 33, 8, C_IRON_DK)


def make_pebble_crate_sheet() -> Image.Image:
    frames: list[Canvas] = []
    # f0: full crate heaped with jagged pale granite pebbles
    c0 = Canvas(40, 32)
    _draw_crate_body(c0)
    # Heap of individual angular granite stones mounded cleanly above rim
    stones = [
        (10, 9, 3.0, 2.3, 101),
        (16, 9, 3.4, 2.5, 102),
        (22, 9, 3.2, 2.4, 103),
        (28, 9, 3.2, 2.3, 104),
        (13, 7, 3.1, 2.4, 105),
        (19, 6, 3.5, 2.6, 106),
        (25, 7, 3.0, 2.3, 107),
        (16, 5, 2.4, 1.9, 108),
        (22, 5, 2.5, 1.8, 109),
        (19, 4, 2.3, 1.8, 110),
    ]
    for sx, sy, rx, ry, sd in stones:
        pts = [
            (sx + math.cos(a) * rx * (0.82 + 0.30 * hash2d(int(a * 10), sd, 7)), sy + math.sin(a) * ry)
            for a in (i * math.tau / 6.0 for i in range(6))
        ]
        pix = c0.poly(
            pts,
            C_BONE_MD,
            fill_fn=lambda x, y, sx=sx, sy=sy, sd=sd: C_BONE_HI
            if (y < sy and x <= sx + 1)
            else (C_IRON_LT if (y > sy + 0.8 or x > sx + 1.5) else bayer_pick(x, y, C_BONE_MD, C_BONE_HI, 0.52)),
        )
        # Micro crevice outline separating pebbles
        for px_x, px_y in pix:
            if (px_x + 1, px_y) not in pix or (px_x, px_y + 1) not in pix:
                c0.px(px_x, px_y, C_INK if (px_y > sy or px_x > sx + 1) else C_IRON_DK)
    # Re-stamp front lip over bottom stone edge so stones sit INSIDE the crate
    c0.rect(4, 11, 34, 12, C_IRON_LT)
    c0.line(5, 12, 33, 12, C_IRON_DK)
    c0.rect(17, 13, 21, 17, C_IRON_LT)
    c0.rect(18, 14, 20, 16, C_IRON_DK)
    c0.px(19, 15, C_ABYSS)
    c0.outline_external(C_INK)
    frames.append(c0)

    # f1: opened empty crate with lid tilted ajar behind rim
    c1 = Canvas(40, 32)
    # Hinged open lid flipped up-back at perspective angle (strong steel rib contrast)
    lid_pts = [(5, 9), (33, 9), (30, 2), (8, 2)]
    c1.poly(
        lid_pts,
        C_IRON_DK,
        fill_fn=lambda x, y: C_IRON_LT
        if (x in (8, 9, 19, 29, 30) or y == 2 or y == 7)
        else bayer_pick(x, y, C_OX_DARK, C_OX_LIT, 0.48),
    )
    c1.line(8, 2, 30, 2, C_BONE_HI)
    c1.line(9, 4, 29, 4, C_IRON_DK)
    # Hinge brackets linking open lid to crate rim
    c1.rect(10, 7, 12, 9, C_BONE_MD)
    c1.rect(26, 7, 28, 9, C_BONE_MD)
    _draw_crate_body(c1)
    # Dark Bayer-dithered hollow empty interior
    for y in range(7, 11):
        for x in range(6, 33):
            c1.px(x, y, bayer_pick(x, y, C_INK, C_ABYSS, (y - 6) / 5.0))
    # Back inner steel edge + 2 tiny forgotten grit pebbles
    c1.line(6, 8, 32, 8, C_OX_DEEP)
    c1.px(11, 10, C_BONE_MD)
    c1.px(12, 10, C_IRON_LT)
    c1.px(26, 10, C_IRON_LT)
    c1.px(27, 10, C_BONE_MD)
    c1.outline_external(C_INK)
    frames.append(c1)
    return build_sheet(frames)


# ==============================================================================
# 4. POISON DART SHEET (native 24x12 x 2 -> 96x24)
# ==============================================================================


def make_poison_dart_sheet() -> Image.Image:
    frames: list[Canvas] = []
    for fi in range(2):
        cv = Canvas(24, 12)
        # Rear stabilizer bone-steel fins (left)
        cv.poly([(1, 2), (5, 4), (4, 5), (1, 4)], C_IRON_DK)
        cv.px(2, 3, C_IRON_LT)
        cv.poly([(1, 9), (5, 7), (4, 6), (1, 7)], C_IRON_DK)
        cv.px(2, 8, C_IRON_LT)
        cv.rect(3, 5, 5, 6, C_IRON_LT)
        # Glass syringe ampoule housing (rounded tapered endcaps x=5..13, y=3..8)
        for y in range(3, 9):
            for x in range(5, 14):
                if (x in (5, 13)) and (y in (3, 8)):
                    continue
                if y == 3:
                    cv.px(x, y, C_BONE_HI if x in (7, 8, 9) else (C_FOG_HI if x in (6, 10, 11) else C_IRON_LT))
                elif y == 4 and x in (6, 7, 8, 9, 10):
                    cv.px(x, y, C_FOG_HI)
                elif y == 8:
                    cv.px(x, y, C_FOG_DEEP)
                else:
                    liq = C_FOG_LIT if y in (5, 6) else C_FOG_MID
                    if bayer(x + fi, y, 0.30 if y == 6 else 0.14):
                        liq = C_FOG_HI if y == 5 else C_FOG_DEEP
                    cv.px(x, y, liq)
        # Animated boiling bubbles shifting between frame 0 and frame 1
        if fi == 0:
            cv.px(7, 6, C_BONE_HI)
            cv.px(10, 6, C_FOG_HI)
            cv.px(12, 5, C_FOG_HI)
            cv.px(8, 7, C_FOG_DEEP)
        else:
            cv.px(6, 5, C_BONE_HI)
            cv.px(9, 6, C_FOG_HI)
            cv.px(11, 5, C_FOG_HI)
            cv.px(12, 7, C_FOG_DEEP)
        # Riveted oxblood-steel needle collar
        cv.rect(14, 3, 15, 8, C_IRON_DK)
        cv.px(14, 4, C_BONE_MD)
        cv.px(15, 5, C_IRON_LT)
        # Wicked barbed bone-steel syringe needle pointing RIGHT
        cv.line(16, 5, 22, 5, C_BONE_HI)
        cv.line(16, 6, 21, 6, C_BONE_MD)
        # Pronounced swept-back bone barbs
        cv.px(19, 4, C_BONE_HI)
        cv.px(18, 3, C_BONE_HI)
        cv.px(17, 2, C_BONE_MD)
        cv.px(19, 7, C_BONE_MD)
        cv.px(18, 8, C_BONE_MD)
        # Toxic green droplet trembling at needle tip / tail
        if fi == 0:
            cv.px(22, 6, C_FOG_HI)
            cv.px(21, 7, C_FOG_LIT)
            cv.px(0, 6, C_FOG_LIT)
        else:
            cv.px(22, 7, C_FOG_HI)
            cv.px(21, 8, C_FOG_LIT)
            cv.px(0, 5, C_FOG_HI)
        cv.outline_external(C_INK)
        frames.append(cv)
    return build_sheet(frames)


# ==============================================================================
# 5. RUBBLE BOULDER SHEET (native 48x48 x 4 -> 384x96)
# ==============================================================================


def make_rubble_boulder_sheet() -> Image.Image:
    frames: list[Canvas] = []
    # Jagged chiseled rectangular bunker masonry slab corner (NOT round!)
    slab_pts = [
        (-15, -10),
        (7, -11),
        (13, -7),
        (11, -1),
        (15, 4),
        (10, 10),
        (-3, 12),
        (-7, 7),
        (-13, 8),
        (-15, 1),
    ]
    # Torn oxblood bunker stucco backing layer along top-left edge
    ox_pts = [(-15, -10), (7, -11), (10, -5), (-2, -4), (-9, -1), (-15, 1)]
    # Two piercing bent rusty rebar rods protruding sharply from slab ends
    rebar1 = [(-21, -2), (-12, -3), (11, 2), (18, 7), (21, 5)]
    rebar2 = [(4, -20), (3, -9), (-5, 11), (-8, 20), (-11, 18)]
    crack = [(-9, -6), (-2, -2), (3, -4), (9, 3), (13, 5)]

    for fi in range(4):
        cv = Canvas(48, 48)
        cx, cy = 24.0, 24.0
        ang = fi * (math.pi * 0.5) + 0.14 * (fi % 2)
        # 1. Rear protruding rebar shafts drawn behind slab where applicable
        for rod in (rebar1, rebar2):
            rpts = [rot_pt(x, y, ang, 0.0, 0.0) for x, y in rod]
            for i in range(len(rpts) - 1):
                x0, y0 = cx + rpts[i][0], cy + rpts[i][1]
                x1, y1 = cx + rpts[i + 1][0], cy + rpts[i + 1][1]
                cv.thick_line(x0, y0, x1, y1, 1.05, C_IRON_DK)
                cv.line(int(round(x0)), int(round(y0 - 0.6)), int(round(x1)), int(round(y1 - 0.6)), C_OX_LIT)
            # Rusty rebar cut tips
            ex, ey = int(round(cx + rpts[-1][0])), int(round(cy + rpts[-1][1]))
            bx, by = int(round(cx + rpts[0][0])), int(round(cy + rpts[0][1]))
            cv.px(ex, ey, C_ICHOR)
            cv.px(bx, by, C_ARTERIAL)

        # 2. Rotated bunker concrete slab with consistent upper-left directional lighting
        s_pts = [(cx + rx, cy + ry) for rx, ry in (rot_pt(x, y, ang) for x, y in slab_pts)]

        def shade_slab(x: int, y: int, fi: int = fi) -> int:
            dx = (x - cx) / 14.0
            dy = (y - cy) / 14.0
            grain = (hash2d(x, y, 500 + fi * 17) - 0.5) * 0.24
            lum = 0.54 - 0.32 * dx - 0.38 * dy + grain
            if lum > 0.78:
                return C_BONE_HI
            if lum > 0.54:
                return bayer_pick(x, y, C_BONE_MD, C_BONE_HI, (lum - 0.54) / 0.24)
            if lum > 0.30:
                return bayer_pick(x, y, C_IRON_LT, C_BONE_MD, (lum - 0.30) / 0.24)
            return bayer_pick(x, y, C_IRON_DK, C_IRON_LT, clamp(lum / 0.30, 0.0, 1.0))

        slab_pix = cv.poly(s_pts, C_BONE_MD, fill_fn=shade_slab)

        # 3. Torn oxblood stucco layer on one side of the slab
        o_pts = [(cx + rx, cy + ry) for rx, ry in (rot_pt(x, y, ang) for x, y in ox_pts)]
        cv.poly(
            o_pts,
            C_OX_MID,
            fill_fn=lambda x, y, fi=fi: bayer_pick(
                x,
                y,
                C_OX_DARK if (x - cx) + (y - cy) > 0 else C_OX_MID,
                C_OX_LIT if (y - cy) < -2 else C_ICHOR,
                clamp(0.45 - (y - cy) / 22.0 + (hash2d(x, y, 577 + fi) - 0.5) * 0.2, 0.0, 1.0),
            )
            if (x, y) in slab_pix
            else -1,
        )

        # 4. Internal fracture cracks & rust bleed where rebar pierces concrete
        c_pts = [(cx + rx, cy + ry) for rx, ry in (rot_pt(x, y, ang) for x, y in crack)]
        for i in range(len(c_pts) - 1):
            cv.line(int(round(c_pts[i][0])), int(round(c_pts[i][1])), int(round(c_pts[i + 1][0])), int(round(c_pts[i + 1][1])), C_INK)
            cv.px(int(round(c_pts[i][0])), int(round(c_pts[i][1])) + 1, C_BONE_HI)

        # 5. Re-draw rebar exit rust collars + crisp spinning dust chips
        for idx, rod in enumerate((rebar1, rebar2)):
            rpts = [rot_pt(x, y, ang) for x, y in rod]
            for px_idx in (1, len(rpts) - 2):
                hx, hy = int(round(cx + rpts[px_idx][0])), int(round(cy + rpts[px_idx][1]))
                cv.disc(hx, hy, 1.2, C_ICHOR if idx == 0 else C_OX_DARK)
                cv.px(hx, hy, C_ABYSS)
        # Orbiting tiny mortar chips trailing the tumble
        for k in range(3):
            da = ang + k * 2.1 + 0.5
            mx = int(round(cx + math.cos(da) * 18.5))
            my = int(round(cy + math.sin(da) * 18.5))
            cv.px(mx, my, C_BONE_MD if k == 0 else C_IRON_LT)
            if k == 0:
                cv.px(mx + 1, my, C_BONE_HI)
        cv.outline_external(C_INK)
        frames.append(cv)
    return build_sheet(frames)


# ==============================================================================
# 6. BEAK SHOCKWAVE SHEET (native 40x32 x 4 -> 320x64)
# ==============================================================================


def _draw_tilted_tile(cv: Canvas, cx: float, cy: float, w: float, h: float, ang: float, c_top: int, c_body: int) -> None:
    corners = [(-w, -h), (w, -h), (w, h), (-w, h)]
    pts = [(cx + rx, cy + ry) for rx, ry in (rot_pt(x, y, ang) for x, y in corners)]
    cv.poly(pts, c_body, fill_fn=lambda x, y: c_top if (y - cy) < -0.5 else c_body)


def make_beak_shockwave_sheet() -> Image.Image:
    frames: list[Canvas] = []
    floor_y = 29

    # f0: violent floor eruption — upturned slab shards + curved ichor ribbon
    c0 = Canvas(40, 32)
    # Fractured base floor heave
    c0.poly([(1, floor_y), (4, 24), (10, 22), (18, 24), (22, floor_y)], C_IRON_LT,
            fill_fn=lambda x, y: C_BONE_MD if y < 25 else C_IRON_DK)
    # Big upturned concrete bunker tiles erupting upward at harsh angles
    _draw_tilted_tile(c0, 8, 21, 4.4, 2.0, -0.78, C_BONE_HI, C_IRON_LT)
    _draw_tilted_tile(c0, 16, 17, 4.8, 1.9, -1.15, C_BONE_HI, C_BONE_MD)
    _draw_tilted_tile(c0, 13, 25, 3.6, 1.6, 0.35, C_OX_LIT, C_OX_DARK)
    # Curved arterial ichor whip arching out of the fissure
    for p in quad_bezier((10, 24), (13, 7), (22, 14), steps=18):
        c0.disc(p[0], p[1], 0.9, C_ARTERIAL)
    for p in quad_bezier((7, 25), (4, 13), (10, 9), steps=12):
        c0.px(int(round(p[0])), int(round(p[1])), C_ICHOR)
    c0.outline_external(C_INK)
    frames.append(c0)

    # f1: surging jagged breaking dust-and-tile crest sweeping RIGHT
    c1 = Canvas(40, 32)
    crest_pts = [(1, floor_y), (7, 24), (15, 16), (22, 10), (29, 8), (24, 15), (32, 22), (34, floor_y)]
    c1.poly(
        crest_pts,
        C_BONE_MD,
        fill_fn=lambda x, y: -1
        if (x < 11 and not bayer(x, y, x / 11.0))
        else (
            C_BONE_HI
            if (x > 19 and y < 14)
            else bayer_pick(x, y, C_IRON_DK if y > 24 else C_IRON_LT, C_BONE_MD, clamp((floor_y - y) / 18.0, 0.0, 1.0))
        ),
    )
    _draw_tilted_tile(c1, 20, 14, 4.5, 1.8, -0.68, C_BONE_HI, C_IRON_LT)
    _draw_tilted_tile(c1, 28, 22, 3.9, 1.6, 0.55, C_OX_LIT, C_OX_DARK)
    _draw_tilted_tile(c1, 13, 25, 3.2, 1.5, -0.25, C_BONE_MD, C_IRON_DK)
    # Thick arterial spray ribbons jetting right
    for i, p in enumerate(quad_bezier((16, 17), (25, 3), (36, 16), steps=22)):
        c1.disc(p[0], p[1], 1.1 if 4 < i < 16 else 0.7, C_ARTERIAL if i % 3 != 0 else C_ICHOR)
    c1.outline_external(C_INK)
    frames.append(c1)

    # f2: crest shearing forward into jagged flying slabs + streaking dust wake
    c2 = Canvas(40, 32)
    wake2 = [(2, floor_y), (11, 24), (24, 18), (35, 21), (38, floor_y)]
    c2.poly(
        wake2,
        C_IRON_LT,
        fill_fn=lambda x, y: -1
        if (y < 23 and not bayer(x, y, clamp((x - 4) / 26.0, 0.12, 0.78)))
        else bayer_pick(x, y, C_IRON_DK, C_BONE_MD, clamp((x - 10) / 24.0, 0.0, 1.0)),
    )
    _draw_tilted_tile(c2, 29, 13, 4.2, 1.7, 0.72, C_BONE_HI, C_IRON_LT)
    _draw_tilted_tile(c2, 19, 15, 3.4, 1.5, -1.1, C_OX_LIT, C_OX_DARK)
    _draw_tilted_tile(c2, 34, 24, 3.5, 1.5, 0.85, C_BONE_MD, C_IRON_DK)
    for i, p in enumerate(quad_bezier((20, 11), (30, 5), (38, 18), steps=16)):
        if i % 2 == 0 or i < 10:
            c2.px(int(round(p[0])), int(round(p[1])), C_ARTERIAL)
            c2.px(int(round(p[0])), int(round(p[1])) + 1, C_ICHOR)
    c2.outline_external(C_INK)
    frames.append(c2)

    # f3: dispersed dust ribbons & settling arterial/tile shards
    c3 = Canvas(40, 32)
    for y in range(22, floor_y + 1):
        for x in range(6, 39):
            t = clamp(1.0 - abs(x - 27) / 18.0, 0.0, 1.0) * clamp((y - 21) / 8.0, 0.0, 1.0)
            if hash2d(x, y, 640) < t * 0.62 and bayer(x, y, t * 0.80):
                c3.px(x, y, C_BONE_MD if y < 26 else C_IRON_DK)
    _draw_tilted_tile(c3, 33, 25, 3.0, 1.3, 0.25, C_BONE_HI, C_IRON_LT)
    _draw_tilted_tile(c3, 22, 24, 2.2, 1.0, -0.4, C_OX_LIT, C_OX_DARK)
    for x, y, col in (
        (29, 17, C_BONE_HI),
        (35, 19, C_ARTERIAL),
        (36, 20, C_ICHOR),
        (38, 25, C_ARTERIAL),
        (26, 21, C_ARTERIAL),
        (14, 26, C_BONE_MD),
    ):
        c3.px(x, y, col)
    c3.outline_external(C_INK)
    frames.append(c3)
    return build_sheet(frames)


# ==============================================================================
# 7. WING SEVER ARC SHEET (native 120x60 x 4 -> 960x120)
# ==============================================================================


def _draw_bone_feather_splinter(cv: Canvas, cx: float, cy: float, ang: float, length: float, seed: int) -> None:
    """Broken calcified bone-feather quill splinter (barb vane + snapped shaft)."""
    ca, sa = math.cos(ang), math.sin(ang)
    nx, ny = -sa, ca
    pts = [
        (cx - ca * length * 0.55, cy - sa * length * 0.55),
        (cx - ca * length * 0.1 + nx * 2.8, cy - sa * length * 0.1 + ny * 2.8),
        (cx + ca * length * 0.35 + nx * 2.0, cy + sa * length * 0.35 + ny * 2.0),
        (cx + ca * length * 0.60, cy + sa * length * 0.60),
        (cx + ca * length * 0.25 - nx * 1.4, cy + sa * length * 0.25 - ny * 1.4),
        (cx - ca * length * 0.25 - nx * 2.2, cy - sa * length * 0.25 - ny * 2.2),
    ]
    cv.poly(
        pts,
        C_BONE_MD,
        fill_fn=lambda x, y: C_ARTERIAL
        if hash2d(x, y, seed) > 0.80
        else (C_BONE_HI if ((x - cx) * nx + (y - cy) * ny) > 0.4 else (C_OX_LIT if ((x - cx) * nx + (y - cy) * ny) < -0.9 else C_BONE_MD)),
    )
    # Central bone rachis line
    cv.line(
        int(round(cx - ca * length * 0.52)),
        int(round(cy - sa * length * 0.52)),
        int(round(cx + ca * length * 0.55)),
        int(round(cy + sa * length * 0.55)),
        C_BONE_HI,
    )


def make_wing_sever_arc_sheet() -> Image.Image:
    frames: list[Canvas] = []
    # f0: brutal diagonal tearing incision lighting across the arena
    c0 = Canvas(120, 60)

    def ws0(x: int, y: int, u: float, v: float) -> int:
        if v > 0.80:
            return C_BONE_HI if u > 0.45 else C_ARTERIAL
        if v > 0.56:
            return bayer_pick(x, y, C_ARTERIAL, C_BONE_HI, (v - 0.56) * 2.6 if u > 0.3 else 0.15)
        if v > 0.30:
            return bayer_pick(x, y, C_ICHOR, C_ARTERIAL, (v - 0.30) * 3.0)
        return bayer_pick(x, y, C_OX_DARK, C_ICHOR, v * 3.2)

    draw_crescent_field(
        c0,
        cx=54.0,
        cy=76.0,
        rx_outer=72.0,
        ry_outer=70.0,
        ang_start=-2.30,
        ang_end=-0.46,
        max_thick=0.22,
        taper_pow=0.58,
        shade_fn=ws0,
        wobble_fn=lambda u: 0.02 * math.sin(u * 29.0),
    )
    _draw_bone_feather_splinter(c0, 38, 17, -0.8, 15, 701)
    _draw_bone_feather_splinter(c0, 74, 21, 0.4, 16, 702)
    c0.outline_external(C_INK)
    frames.append(c0)

    # f1: colossal Souls-finisher razor crescent rend + exploding bone-feather splinters
    c1 = Canvas(120, 60)

    def ws1(x: int, y: int, u: float, v: float) -> int:
        jag = math.sin(u * 34.0 + v * 7.0)
        if v > 0.84:
            return C_BONE_HI
        if v > 0.62:
            if jag > 0.52:
                return C_BONE_HI
            return bayer_pick(x, y, C_ARTERIAL, C_BONE_HI, (v - 0.62) * 1.9)
        if v > 0.34:
            # Carve sharp high-velocity slash tear streak across the belly
            if 0.43 < v < 0.51 and 0.18 < u < 0.82:
                return C_OX_DARK
            return bayer_pick(x, y, C_ICHOR, C_ARTERIAL, (v - 0.34) * 3.0)
        if not bayer(x, y, v * 2.6):
            return -1
        return bayer_pick(x, y, C_OX_DARK, C_ICHOR, v * 2.8)

    draw_crescent_field(
        c1,
        cx=56.0,
        cy=76.0,
        rx_outer=72.0,
        ry_outer=70.0,
        ang_start=-2.36,
        ang_end=-0.42,
        max_thick=0.34,
        taper_pow=0.52,
        shade_fn=ws1,
        wobble_fn=lambda u: 0.025 * math.sin(u * 23.0),
    )
    # 6 long barbed exploding bone-feather splinters
    for fx, fy, fa, fl, sd in (
        (22, 23, -2.5, 16, 710),
        (43, 10, -1.6, 18, 711),
        (68, 9, -0.7, 17, 712),
        (91, 18, 0.25, 18, 713),
        (106, 36, 0.85, 15, 714),
        (56, 34, 1.3, 14, 715),
    ):
        _draw_bone_feather_splinter(c1, fx, fy, fa, fl, sd)
    for dx, dy in ((18, 32), (32, 12), (79, 11), (102, 25), (112, 42), (83, 41), (45, 42)):
        c1.disc(dx, dy, 1.1, C_ARTERIAL)
    c1.outline_external(C_INK)
    frames.append(c1)

    # f2: razor fracturing ribbons + arterial blood spray + tumbling quill shards
    c2 = Canvas(120, 60)

    def ws2(x: int, y: int, u: float, v: float) -> int:
        if (0.20 < u < 0.30 or 0.48 < u < 0.57 or 0.74 < u < 0.81) and v < 0.82:
            return -1
        if v < 0.35 and not bayer(x, y, v * 2.4):
            return -1
        if v > 0.80:
            return C_BONE_HI
        if v > 0.54:
            return C_ARTERIAL if bayer(x, y, 0.78) else C_ICHOR
        return C_ICHOR if bayer(x, y, 0.62) else C_OX_DARK

    draw_crescent_field(
        c2,
        cx=56.0,
        cy=76.0,
        rx_outer=74.0,
        ry_outer=71.0,
        ang_start=-2.38,
        ang_end=-0.40,
        max_thick=0.28,
        taper_pow=0.64,
        shade_fn=ws2,
        wobble_fn=lambda u: 0.035 * math.sin(u * 29.0 + 0.8),
    )
    for fx, fy, fa, fl, sd in (
        (14, 28, -2.1, 12, 720),
        (36, 7, -1.2, 11, 721),
        (76, 7, -0.3, 12, 722),
        (98, 22, 0.6, 13, 723),
        (109, 44, 1.15, 10, 724),
    ):
        _draw_bone_feather_splinter(c2, fx, fy, fa, fl, sd)
    for dx, dy in ((28, 17), (52, 18), (67, 25), (88, 30), (96, 12), (24, 41), (62, 46)):
        c2.px(dx, dy, C_ARTERIAL)
        c2.px(dx + 1, dy + 1, C_ICHOR)
    c2.outline_external(C_INK)
    frames.append(c2)

    # f3: shattered bone quills & drying crimson splatter fading outward
    c3 = Canvas(120, 60)
    for fx, fy, fa, fl, sd in (
        (11, 34, -1.9, 9, 730),
        (32, 9, -0.9, 8, 731),
        (82, 8, 0.1, 9, 732),
        (104, 29, 0.9, 9, 733),
    ):
        _draw_bone_feather_splinter(c3, fx, fy, fa, fl, sd)
    for i in range(44):
        t = i / 43.0
        a = lerp(-2.32, -0.45, t)
        rad = lerp(63.0, 74.0, hash2d(i, 740, 3))
        px_x = int(round(56.0 + math.cos(a) * rad))
        px_y = int(round(76.0 + math.sin(a) * (rad * 0.94)))
        if 2 <= px_x < 118 and 2 <= px_y < 58:
            c3.px(px_x, px_y, C_ARTERIAL if i % 3 == 0 else (C_ICHOR if i % 3 == 1 else C_BONE_MD))
            if i % 5 == 0:
                c3.px(px_x + 1, px_y, C_OX_DARK)
    c3.outline_external(C_INK)
    frames.append(c3)
    return build_sheet(frames)


# ==============================================================================
# 8. EAGLE SHADOW SHEET (native 96x24 x 4 -> 768x48)
# ==============================================================================


def make_eagle_shadow_sheet() -> Image.Image:
    frames: list[Canvas] = []
    # Pulsing prehistoric winged talon floor lock-on reticle
    params = [
        (44.0, 9.5, 0.0, False),   # f0: wide ominous shadow spreading
        (39.0, 8.5, 0.35, False),  # f1: tightening serrated wings & ring
        (34.0, 7.6, 0.85, True),   # f2: arterial lock-on pulse!
        (29.0, 6.8, 1.0, True),    # f3: razor dive-spike peak compression
    ]
    for fi, (wing_span, body_ry, intensity, glint) in enumerate(params):
        cv = Canvas(96, 24)
        cx, cy = 48.0, 12.0
        # 1. Prehistoric feathered serrated wing-shadow silhouettes in flat floor perspective
        for side in (-1, 1):
            pts: list[tuple[float, float]] = [(cx + side * 6.0, cy - body_ry * 0.72)]
            # Sweeping leading wing edge
            pts.append((cx + side * wing_span * 0.48, cy - body_ry * 0.92))
            pts.append((cx + side * wing_span, cy - body_ry * 0.25))
            # 5 serrated prehistoric primary/secondary feather finger tips
            for k in range(5):
                frac = 1.0 - k * 0.17
                tip_x = cx + side * wing_span * frac
                tip_y = cy + body_ry * (0.28 + 0.56 * math.sin(k * 0.65 + 0.5))
                pts.append((tip_x, tip_y))
                if k < 4:
                    notch_x = cx + side * wing_span * (frac - 0.10)
                    notch_y = tip_y - body_ry * 0.32
                    pts.append((notch_x, notch_y))
            pts.append((cx + side * 6.0, cy + body_ry * 0.65))
            cv.poly(
                pts,
                C_OX_DARK,
                fill_fn=lambda x, y, inten=intensity, ws=wing_span: (
                    bayer_pick(x, y, C_OX_MID, C_ICHOR, clamp(inten * 0.9 - abs(x - 48) / (ws * 1.4), 0.0, 1.0))
                    if bayer(x, y, 0.85 - 0.42 * abs(x - 48) / ws)
                    else C_OX_DARK
                ),
            )
        # 2. Central concentric floor lock-on oval ring
        rx_ring = wing_span * 0.42
        ry_ring = body_ry * 0.82
        for y in range(24):
            for x in range(96):
                d = math.hypot((x - cx) / rx_ring, (y - cy) / ry_ring)
                if 0.82 <= d <= 1.0:
                    cv.px(x, y, C_ARTERIAL if (intensity >= 0.8 and (x + y) % 2 == 0) else (C_ICHOR if intensity >= 0.3 else C_OX_LIT))
                elif 0.50 <= d <= 0.62 and fi >= 1:
                    cv.px(x, y, C_ARTERIAL if glint else C_ICHOR)
        # 3. Splayed 3-forward / 1-rear prehistoric bird-talon claw mark dead-center
        talon_col = C_ARTERIAL if intensity >= 0.35 else C_ICHOR
        tip_col = C_BONE_HI if glint else C_ARTERIAL
        talons = [
            ((48, 12), (48, 4), (48, 2)),    # center forward talon
            ((46, 12), (40, 7), (36, 5)),    # left forward talon
            ((50, 12), (56, 7), (60, 5)),    # right forward talon
            ((48, 13), (48, 19), (48, 21)),  # rear hallux talon
        ]
        for p0, p1, p2 in talons:
            cv.thick_line(p0[0], p0[1], p1[0], p1[1], 0.9 if not glint else 1.1, talon_col)
            cv.line(p1[0], p1[1], p2[0], p2[1], tip_col)
        # Center lock-on crosshair core
        cv.disc(cx, cy, 1.8 if glint else 1.2, C_ARTERIAL if intensity >= 0.3 else C_OX_LIT)
        if glint:
            cv.px(48, 12, C_BONE_HI)
            cv.px(48, 1, C_ARTERIAL)
            cv.px(48, 22, C_ARTERIAL)
        cv.outline_external(C_INK)
        frames.append(cv)
    return build_sheet(frames)


# ==============================================================================
# 9. DEBRIS CHIPS SHEET (native 12x12 x 4 -> 96x24)
# ==============================================================================


def make_debris_chips_sheet() -> Image.Image:
    frames: list[Canvas] = []
    # f0: chipped bunker broken brick masonry corner
    c0 = Canvas(12, 12)
    c0.poly(
        [(1, 4), (7, 2), (10, 4), (9, 8), (3, 9), (1, 7)],
        C_BONE_MD,
        fill_fn=lambda x, y: C_BONE_HI if y <= 3 else (C_IRON_DK if y >= 8 else (C_IRON_LT if x >= 8 else C_BONE_MD)),
    )
    c0.line(2, 6, 8, 5, C_IRON_DK)
    c0.outline_external(C_INK)
    frames.append(c0)

    # f1: curved calcified bone splinter with dark marrow end
    c1 = Canvas(12, 12)
    c1.poly(
        [(2, 8), (4, 4), (8, 2), (9, 4), (6, 7), (4, 9)],
        C_BONE_HI,
        fill_fn=lambda x, y: C_BONE_HI if (x + y) <= 10 else C_BONE_MD,
    )
    c1.px(3, 8, C_OX_DARK)  # hollow marrow pit
    c1.px(8, 3, C_BONE_HI)
    c1.outline_external(C_INK)
    frames.append(c1)

    # f2: serrated oxblood chitin shell shard
    c2 = Canvas(12, 12)
    c2.poly(
        [(2, 2), (8, 3), (10, 6), (6, 9), (2, 7), (3, 4)],
        C_OX_MID,
        fill_fn=lambda x, y: C_BONE_MD if (y == 3 and x in (4, 5, 6)) else (C_OX_LIT if y <= 4 else (C_OX_DARK if x >= 7 else C_OX_MID)),
    )
    c2.line(3, 3, 7, 4, C_ARTERIAL)
    c2.px(6, 6, C_OX_DEEP)
    c2.px(7, 7, C_OX_DEEP)
    c2.outline_external(C_INK)
    frames.append(c2)

    # f3: bent rusted rebar stub wedged in mortar chunk
    c3 = Canvas(12, 12)
    c3.line(2, 2, 7, 7, C_ICHOR)
    c3.line(3, 2, 8, 7, C_IRON_DK)
    c3.px(2, 2, C_ARTERIAL)
    c3.poly([(4, 6), (8, 5), (9, 8), (6, 9), (4, 8)], C_IRON_LT, fill_fn=lambda x, y: C_BONE_MD if y <= 6 else C_IRON_DK)
    c3.outline_external(C_INK)
    frames.append(c3)
    return build_sheet(frames)


# ==============================================================================
# 10. SONIC RING SHEET (native 48x48 x 4 -> 384x96)
# ==============================================================================


def make_sonic_ring_sheet() -> Image.Image:
    frames: list[Canvas] = []
    # (r_in, r_out, spike_amp, gap_mod, bone_edge, density)
    specs = [
        (7.5, 13.5, 2.2, 0, True, 1.0),    # f0: tight violent high-pressure core
        (12.0, 18.2, 2.4, 0, True, 0.94),  # f1: expanding double harmonic wave
        (16.0, 21.2, 2.1, 1, True, 0.80),  # f2: wide fracturing acoustic segments
        (18.5, 22.4, 1.6, 2, True, 0.62),  # f3: decaying pressure echo ticks
    ]
    for fi, (r_in, r_out, spike, gap_mode, bone_edge, dens) in enumerate(specs):
        cv = Canvas(48, 48)
        cx, cy = 23.5, 23.5
        for y in range(48):
            for x in range(48):
                dx = (x - cx) * 1.06
                dy = (y - cy) * 0.96
                ang = math.atan2(dy, dx)
                d = math.hypot(dx, dy)
                # Serrated sonic distortion waveform around circumference
                tooth = spike * (0.55 * math.sin(ang * 12.0 + fi * 1.3) + 0.45 * math.cos(ang * 7.0 - fi))
                ri = r_in + tooth * 0.45
                ro = r_out + tooth
                if d < ri or d > ro:
                    # Secondary faint inner echo ring on f1
                    if fi == 1 and 7.2 <= d <= 9.2 and bayer(x, y, 0.55):
                        cv.px(x, y, C_OX_LIT)
                    continue
                if gap_mode == 1 and abs(math.sin(ang * 4.0 + 0.4)) < 0.24:
                    continue
                if gap_mode == 2 and (abs(math.sin(ang * 5.0 + 0.8)) < 0.44 or hash2d(x, y, 910) > 0.62):
                    continue
                t = (d - ri) / max(1e-4, ro - ri)
                if dens < 1.0 and not bayer(x, y, dens * (0.45 + 0.55 * t)):
                    continue
                if t > 0.78:
                    cv.px(x, y, C_BONE_HI if (bone_edge and math.sin(ang * 8.0) > 0.35) else C_ARTERIAL)
                elif t > 0.42:
                    cv.px(x, y, bayer_pick(x, y, C_ICHOR, C_ARTERIAL, (t - 0.38) * 2.2))
                else:
                    cv.px(x, y, bayer_pick(x, y, C_OX_DARK, C_ICHOR, t * 2.6))
        cv.outline_external(C_INK)
        frames.append(cv)
    return build_sheet(frames)


# ==============================================================================
# 11. TELEGRAPH GLINT SHEET (native 32x32 x 8 -> 512x64)
#     f0..f3 PARRYABLE cold cyan/bone 4-point star
#     f4..f7 UNPARRYABLE jagged arterial-crimson warning sigil/crackle
# ==============================================================================


def _draw_razor_star4(cv: Canvas, cx: float, cy: float, arm: float, waist: float, diag: float) -> None:
    # Cardinal razor needle star polygon (8 vertices)
    pts = [
        (cx, cy - arm),
        (cx + waist, cy - waist),
        (cx + arm, cy),
        (cx + waist, cy + waist),
        (cx, cy + arm),
        (cx - waist, cy + waist),
        (cx - arm, cy),
        (cx - waist, cy - waist),
    ]
    cv.poly(
        pts,
        C_CYAN,
        fill_fn=lambda x, y: C_SPEC
        if math.hypot(x - cx, y - cy) < arm * 0.42 or (abs(x - cx) < 0.8 and abs(y - cy) < arm * 0.78) or (abs(y - cy) < 0.8 and abs(x - cx) < arm * 0.78)
        else (C_CYAN if math.hypot(x - cx, y - cy) < arm * 0.85 else C_BONE_HI),
    )
    if diag > 0:
        d = int(round(diag))
        for k in range(1, d + 1):
            col = C_SPEC if k <= 2 else C_CYAN
            for sx, sy in ((-1, -1), (1, -1), (-1, 1), (1, 1)):
                cv.px(int(round(cx)) + sx * k, int(round(cy)) + sy * k, col)


def _draw_unparryable_sigil(cv: Canvas, cx: float, cy: float, size: float, phase: int) -> None:
    """Angular jagged arterial X-fang hazard glyph (unmistakably NOT a 4-point star!)."""
    # Outer jagged X-slashes rotated 45 deg + vertical threat chevrons
    for ang_base in (math.pi * 0.25, math.pi * 0.75, math.pi * 1.25, math.pi * 1.75):
        a = ang_base + (0.08 if phase % 2 == 1 else -0.05)
        ca, sa = math.cos(a), math.sin(a)
        nx, ny = -sa, ca
        pts = [
            (cx + ca * 2.0 + nx * 2.4, cy + sa * 2.0 + ny * 2.4),
            (cx + ca * size * 0.58 + nx * 3.1, cy + sa * size * 0.58 + ny * 3.1),
            (cx + ca * size, cy + sa * size),
            (cx + ca * size * 0.62 - nx * 2.0, cy + sa * size * 0.62 - ny * 2.0),
            (cx + ca * 2.0 - nx * 1.6, cy + sa * 2.0 - ny * 1.6),
        ]
        cv.poly(
            pts,
            C_ARTERIAL,
            fill_fn=lambda x, y, sz=size: C_BONE_HI
            if 2.2 < math.hypot(x - cx, y - cy) < sz * 0.44 and (x + y) % 3 == 0
            else (C_ARTERIAL if math.hypot(x - cx, y - cy) < sz * 0.80 else C_ICHOR),
        )
    # Notched hollow diamond warning core (crisp exclamation-eye geometry)
    outer = [(cx, cy - size * 0.48), (cx + size * 0.48, cy), (cx, cy + size * 0.48), (cx - size * 0.48, cy)]
    cv.poly(outer, C_ARTERIAL)
    inner = [(cx, cy - size * 0.24), (cx + size * 0.24, cy), (cx, cy + size * 0.24), (cx - size * 0.24, cy)]
    cv.poly(inner, C_INK)
    # Hot bone center vertical threat slit inside dark core
    for dy in range(-int(size * 0.16), int(size * 0.17)):
        cv.px(int(round(cx)), int(round(cy)) + dy, C_BONE_HI if dy != 0 else C_ARTERIAL)
    # Jagged electric crackle bolts radiating off cardinal gaps
    if phase in (1, 2):
        for sx, sy in ((0, -1), (0, 1), (-1, 0), (1, 0)):
            x0, y0 = int(round(cx + sx * size * 0.56)), int(round(cy + sy * size * 0.56))
            jog = 2 if (phase == 1) else -2
            mx, my = x0 + sx * 3 + sy * jog, y0 + sy * 3 + sx * jog
            ex, ey = x0 + sx * 6 - sy * (jog // 2), y0 + sy * 6 - sx * (jog // 2)
            cv.line(x0, y0, mx, my, C_BONE_HI if phase == 1 else C_ARTERIAL)
            cv.line(mx, my, ex, ey, C_ARTERIAL)


def make_telegraph_glint_sheet() -> Image.Image:
    frames: list[Canvas] = []
    # f0..f3: PARRYABLE cold pale-cyan / bone 4-point star
    for arm, waist, diag in ((7.5, 2.0, 2), (14.2, 3.3, 6), (11.5, 2.6, 5), (6.5, 1.8, 1)):
        cv = Canvas(32, 32)
        _draw_razor_star4(cv, 15.5, 15.5, arm, waist, diag)
        if arm >= 11.0:
            # Subtle diamond pulse halo
            r = int(round(arm * 0.56))
            for k in range(r + 1):
                for sx, sy in ((1, 1), (1, -1), (-1, 1), (-1, -1)):
                    px_x, px_y = 15 + sx * k + (1 if sx > 0 else 0), 15 + sy * (r - k) + (1 if sy > 0 else 0)
                    if k % 2 == 0 and cv.get(px_x, px_y) == -1:
                        cv.px(px_x, px_y, C_CYAN)
        cv.outline_external(C_INK)
        frames.append(cv)

    # f4..f7: UNPARRYABLE jagged arterial-crimson warning sigil
    for pi, sz in enumerate((8.5, 13.8, 12.6, 8.8)):
        cv = Canvas(32, 32)
        _draw_unparryable_sigil(cv, 15.5, 15.5, sz, pi)
        cv.outline_external(C_INK)
        frames.append(cv)
    return build_sheet(frames)


# ==============================================================================
# 12. HIT SPARKS SHEET (native 32x32 x 12 -> 768x64)
#     f0..f3 ichor/chitin hit burst (directional RIGHT)
#     f4..f7 PARRY CLANG metallic-cyan starburst
#     f8..f11 concrete/stone dust impact burst
# ==============================================================================


def make_hit_sparks_sheet() -> Image.Image:
    frames: list[Canvas] = []
    # f0..f3: directional ichor/chitin hit burst radiating RIGHT from (6, 16)
    for fi in range(4):
        cv = Canvas(32, 32)
        ox, oy = 6.0, 15.5
        if fi == 0:
            _draw_razor_star4(cv, 9.0, 15.5, 6.0, 2.1, 2)
            # Replace cyan from helper with hot bone/arterial for ichor burst
            cv.buf[cv.buf == C_SPEC] = C_BONE_HI
            cv.buf[cv.buf == C_CYAN] = C_ARTERIAL
        rays = [(-0.85, 0.72), (-0.42, 1.0), (-0.05, 1.15), (0.38, 0.92), (0.78, 0.68), (-1.18, 0.48), (1.15, 0.44)]
        for ri, (ang, spd) in enumerate(rays):
            d_head = (4.5 + fi * 6.2) * spd
            d_tail = max(1.0, d_head - (6.8 - fi * 1.1))
            hx, hy = ox + math.cos(ang) * d_head, oy + math.sin(ang) * d_head
            tx, ty = ox + math.cos(ang) * d_tail, oy + math.sin(ang) * d_tail
            col = C_ARTERIAL if ri % 3 != 1 else C_BONE_HI
            if fi >= 2 and ri % 2 == 0:
                col = C_ICHOR
            cv.thick_line(tx, ty, hx, hy, 1.1 if fi <= 1 else 0.7, col)
            if ri % 3 == 1 and fi >= 1:
                # Chitin shard wedge
                cv.px(int(round(hx + 1)), int(round(hy)), C_BONE_MD)
            if fi == 1 and ri in (1, 2, 3):
                cv.px(int(round(hx)), int(round(hy)), C_BONE_HI)
        if fi >= 2:
            for k in range(5):
                dx = int(round(ox + 9 + fi * 4 + hash2d(k, fi, 120) * 8))
                dy = int(round(oy + (hash2d(fi, k, 121) - 0.5) * 20))
                cv.px(dx, dy, C_ARTERIAL if k % 2 == 0 else C_ICHOR)
        cv.outline_external(C_INK)
        frames.append(cv)

    # f4..f7: PARRY CLANG blinding metallic-cyan starburst
    for fi in range(4):
        cv = Canvas(32, 32)
        cx, cy = 15.5, 15.5
        if fi == 0:
            _draw_razor_star4(cv, cx, cy, 10.0, 2.8, 5)
            cv.disc(cx, cy, 2.4, C_SPEC)
        elif fi == 1:
            _draw_razor_star4(cv, cx, cy, 14.5, 3.6, 10)
            # Shockwave broken metallic ring arcs
            for y in range(32):
                for x in range(32):
                    d = math.hypot(x - cx, y - cy)
                    a = math.atan2(y - cy, x - cx)
                    if 8.4 <= d <= 10.6 and abs(math.sin(a * 2.0 + 0.5)) > 0.30:
                        cv.px(x, y, C_CYAN if d > 9.4 else C_IRON_LT)
            cv.disc(cx, cy, 3.0, C_SPEC)
        elif fi == 2:
            # Long razor metallic needles streaking diagonally outward
            for i in range(10):
                ang = i * (math.tau / 10.0) + 0.22
                r0 = 4.2 + (i % 2) * 2.0
                r1 = 13.8 if i % 2 == 0 else 10.5
                cv.line(
                    int(round(cx + math.cos(ang) * r0)),
                    int(round(cy + math.sin(ang) * r0)),
                    int(round(cx + math.cos(ang) * r1)),
                    int(round(cy + math.sin(ang) * r1)),
                    C_SPEC if i % 3 == 0 else (C_CYAN if i % 3 == 1 else C_IRON_LT),
                )
            cv.stamp_star4(15, 15, 4, 4, C_SPEC, C_CYAN)
        else:
            # Lingering cold cyan + steel spark flecks
            for i in range(12):
                ang = i * (math.tau / 12.0) + 0.45
                rad = 8.0 + (i % 3) * 3.0
                px_x, px_y = int(round(cx + math.cos(ang) * rad)), int(round(cy + math.sin(ang) * rad))
                cv.px(px_x, px_y, C_CYAN if i % 2 == 0 else C_IRON_LT)
                if i % 3 == 0:
                    cv.px(px_x, px_y - 1, C_SPEC)
        cv.outline_external(C_INK)
        frames.append(cv)

    # f8..f11: asymmetric billowing rock-impact dust plume (single sculpted wedge!)
    for fi in range(4):
        cv = Canvas(32, 32)
        ox, oy = 5.0, 16.0
        scale = 0.72 + fi * 0.34
        for y in range(32):
            for x in range(32):
                dx = (x - (ox + 4.0 + fi * 3.8)) / (9.5 * scale)
                dy = (y - oy) / (7.5 * scale)
                ang = math.atan2(dy, dx)
                # Forward billowing asymmetric fan lobe shape (not 3 separate balls!)
                lobe = 1.0 + 0.24 * math.sin(ang * 5.0 + fi) + 0.16 * math.cos(ang * 3.0 - 0.6)
                d = math.hypot(dx, dy) / lobe
                if dx < -0.55 or d > 1.0:
                    continue
                if fi == 2 and d > 0.62 and not bayer(x, y, 0.56):
                    continue
                if fi == 3 and (d < 0.36 or not bayer(x, y, 0.42 * (1.0 - d + 0.3))):
                    continue
                if d < 0.42 and dy < 0.15:
                    cv.px(x, y, C_BONE_HI if fi == 0 else C_BONE_MD)
                elif d < 0.76:
                    cv.px(x, y, bayer_pick(x, y, C_IRON_LT, C_BONE_MD, clamp(0.55 - fi * 0.15, 0.1, 0.7)))
                else:
                    cv.px(x, y, bayer_pick(x, y, C_IRON_DK, C_IRON_LT, 0.44))
        # Sharp flying stone grit chips
        for ci, ang in enumerate((-0.85, -0.30, 0.22, 0.78)):
            dist = 5.0 + fi * 6.0 + ci * 0.9
            gx = int(round(ox + math.cos(ang) * dist))
            gy = int(round(oy + math.sin(ang) * dist + fi * fi * 0.5))
            cv.px(gx, gy, C_BONE_HI if ci % 2 == 0 else C_BONE_MD)
            if fi <= 2:
                cv.px(gx + 1, gy, C_IRON_LT)
        cv.outline_external(C_INK)
        frames.append(cv)
    return build_sheet(frames)


# ==============================================================================
# 13. STAGGER HALO SHEET (native 48x20 x 4 -> 384x40)
#     Orbiting fractured bone-splinter / cold-cyan vulnerability halo (ZERO cartoon!)
# ==============================================================================


def make_stagger_halo_sheet() -> Image.Image:
    frames: list[Canvas] = []
    cx, cy = 23.5, 9.5
    rx, ry = 18.0, 5.2
    for fi in range(4):
        cv = Canvas(48, 20)
        phase = fi * (math.tau / 16.0)
        # Back-half thin broken cold-cyan fracture filament (depth behind skull/crest)
        for i in range(64):
            a = i * (math.tau / 64.0)
            if math.sin(a) >= 0.0:
                continue
            if int(i + fi * 2) % 7 in (0, 1):
                continue
            px_x = int(round(cx + math.cos(a) * rx))
            px_y = int(round(cy + math.sin(a) * ry))
            cv.px(px_x, px_y, C_IRON_LT if i % 2 == 0 else C_CYAN)

        # 6 orbiting jagged fractured bone-splinters depth-sorted back-to-front
        splinters: list[tuple[float, float]] = []
        for k in range(6):
            ang = phase + k * (math.tau / 6.0)
            splinters.append((math.sin(ang), ang))
        splinters.sort(key=lambda t: t[0])

        for depth, ang in splinters:
            sx = cx + math.cos(ang) * rx
            sy = cy + math.sin(ang) * ry
            front = depth >= 0.0
            tilt = math.cos(ang) * 0.45
            # Asymmetric jagged tooth-bone shard polygon
            len_h = 4.6 if front else 3.2
            len_w = 2.4 if front else 1.7
            pts_local = [(-len_w, -len_h * 0.3), (0.0, -len_h), (len_w * 0.8, -len_h * 0.2), (len_w * 0.4, len_h * 0.8), (-len_w * 0.6, len_h * 0.6)]
            pts = [(sx + rxp, sy + ryp) for rxp, ryp in (rot_pt(x, y, tilt) for x, y in pts_local)]
            cv.poly(
                pts,
                C_BONE_HI if front else C_BONE_MD,
                fill_fn=lambda x, y, front=front, sy=sy: (
                    (C_SPEC if y < sy - 1 else C_BONE_HI) if front else (C_BONE_MD if y < sy else C_IRON_LT)
                ),
            )
            # Cold cyan glint pulsing on alternating front splinters
            if front and (int(round(ang * 3 + fi)) % 2 == 0):
                cv.stamp_star4(int(round(sx)), int(round(sy - 1)), 2, 2, C_SPEC, C_CYAN)

        # Front-half cold-cyan crackling ring arc (crisp 2px height glow)
        for i in range(64):
            a = i * (math.tau / 64.0)
            if math.sin(a) < 0.0:
                continue
            if int(i + fi * 2) % 9 in (0, 1):
                continue
            px_x = int(round(cx + math.cos(a) * rx))
            px_y = int(round(cy + math.sin(a) * ry))
            cv.px(px_x, px_y, C_SPEC if i % 6 == 0 else C_CYAN)
            if i % 3 != 0:
                cv.px(px_x, px_y + 1, C_CYAN)
        cv.outline_external(C_INK)
        frames.append(cv)
    return build_sheet(frames)


# ==============================================================================
# 14. PARRY WARD SHEET (native 48x48 x 4 -> 384x96)
#     f0..f1 crisp steel-cyan parry crescent ward facing RIGHT
#     f2..f3 converging focus-heal sigil ring
# ==============================================================================


def make_parry_ward_sheet() -> Image.Image:
    frames: list[Canvas] = []
    # f0: taut steel-cyan kinetic parry crescent shield facing RIGHT
    c0 = Canvas(48, 48)

    def pw0(x: int, y: int, u: float, v: float) -> int:
        # Steel rib notches dividing the ward into armored energy plates
        if v > 0.78:
            return C_SPEC if u > 0.15 and u < 0.85 else C_CYAN
        if v > 0.50:
            if abs(math.sin(u * math.pi * 6.0)) < 0.16:
                return C_SPEC
            return bayer_pick(x, y, C_CYAN, C_SPEC, (v - 0.50) * 1.9)
        if v > 0.25:
            return bayer_pick(x, y, C_IRON_LT, C_CYAN, (v - 0.25) * 3.0)
        return bayer_pick(x, y, C_IRON_DK, C_IRON_LT, v * 3.6)

    draw_crescent_field(
        c0,
        cx=12.0,
        cy=23.5,
        rx_outer=26.0,
        ry_outer=21.0,
        ang_start=-1.18,
        ang_end=1.18,
        max_thick=0.34,
        taper_pow=0.52,
        shade_fn=pw0,
    )
    # Forward parry boss glint on shield apex
    c0.stamp_star4(38, 24, 3, 3, C_SPEC, C_CYAN)
    c0.outline_external(C_INK)
    frames.append(c0)

    # f1: flaring counter-deflection ward pulse + outward shock chevrons
    c1 = Canvas(48, 48)

    def pw1(x: int, y: int, u: float, v: float) -> int:
        if v > 0.72:
            return C_SPEC
        if v > 0.42:
            return bayer_pick(x, y, C_CYAN, C_SPEC, (v - 0.42) * 2.5)
        if v > 0.16:
            return bayer_pick(x, y, C_IRON_LT, C_CYAN, (v - 0.16) * 3.1)
        if not bayer(x, y, v * 5.0):
            return -1
        return C_IRON_DK

    draw_crescent_field(
        c1,
        cx=11.0,
        cy=23.5,
        rx_outer=29.0,
        ry_outer=22.0,
        ang_start=-1.26,
        ang_end=1.26,
        max_thick=0.40,
        taper_pow=0.46,
        shade_fn=pw1,
    )
    # Deflection shock chevron arrows pushing rightward
    for cy_off in (-11, 0, 11):
        ax = 43 if cy_off == 0 else 39
        ay = 24 + cy_off
        c1.line(ax - 3, ay - 3, ax, ay, C_SPEC if cy_off == 0 else C_CYAN)
        c1.line(ax - 3, ay + 3, ax, ay, C_SPEC if cy_off == 0 else C_CYAN)
    c1.stamp_star4(40, 24, 4, 4, C_SPEC, C_CYAN, diag=3)
    c1.outline_external(C_INK)
    frames.append(c1)

    # f2: wide converging focus-heal sigil ring
    c2 = Canvas(48, 48)
    cx, cy = 23.5, 23.5
    for y in range(48):
        for x in range(48):
            d = math.hypot(x - cx, y - cy)
            a = math.atan2(y - cy, x - cx)
            if 17.5 <= d <= 20.5:
                if abs(math.sin(a * 4.0)) > 0.15:
                    c2.px(x, y, C_SPEC if d > 19.6 else (C_CYAN if abs(math.sin(a * 8.0)) > 0.35 else C_BONE_HI))
            elif 14.0 <= d <= 16.0 and bayer(x, y, 0.35):
                c2.px(x, y, C_CYAN)
    # 4 inward-pointing focus needles converging on center
    for sx, sy in ((0, -1), (0, 1), (-1, 0), (1, 0)):
        tip_x, tip_y = int(round(cx + sx * 9)), int(round(cy + sy * 9))
        tail_x, tail_y = int(round(cx + sx * 22)), int(round(cy + sy * 22))
        c2.line(tail_x, tail_y, tip_x, tip_y, C_BONE_HI)
        c2.px(tip_x, tip_y, C_SPEC)
        c2.px(tip_x + sx * 2 + sy * 2, tip_y + sy * 2 + sx * 2, C_CYAN)
        c2.px(tip_x + sx * 2 - sy * 2, tip_y + sy * 2 - sx * 2, C_CYAN)
    c2.stamp_star4(23, 23, 3, 3, C_SPEC, C_CYAN)
    c2.outline_external(C_INK)
    frames.append(c2)

    # f3: tightened luminous focus-heal sigil lock core
    c3 = Canvas(48, 48)
    for y in range(48):
        for x in range(48):
            d = math.hypot(x - cx, y - cy)
            a = math.atan2(y - cy, x - cx)
            if 10.5 <= d <= 14.2:
                c3.px(x, y, C_SPEC if d > 13.0 else (C_CYAN if bayer(x, y, 0.72) else C_BONE_HI))
            elif 15.8 <= d <= 17.0 and abs(math.sin(a * 4.0 + math.pi * 0.25)) > 0.45:
                c3.px(x, y, C_CYAN)
    # Tight diamond aperture inside ring
    dia = [(cx, cy - 8.5), (cx + 8.5, cy), (cx, cy + 8.5), (cx - 8.5, cy)]
    c3.poly(dia, C_CYAN, fill_fn=lambda x, y: C_SPEC if math.hypot(x - cx, y - cy) < 5.0 else (C_CYAN if math.hypot(x - cx, y - cy) < 7.2 else -1))
    c3.stamp_star4(23, 23, 5, 5, C_SPEC, C_CYAN, diag=4)
    c3.outline_external(C_INK)
    frames.append(c3)
    return build_sheet(frames)


# ==============================================================================
# 15-17. ZERO-TEXT ETCHED BUNKER WALL STENCILS (native 96x60 -> 192x120)
# ==============================================================================

# Minimal crisp 5x5 stamped mechanical keycap glyph stamps (A, D, W, _bar)
GLYPHS_5X5: dict[str, tuple[str, ...]] = {
    "A": (
        ".###.",
        "#...#",
        "#####",
        "#...#",
        "#...#",
    ),
    "D": (
        "####.",
        "#...#",
        "#...#",
        "#...#",
        "####.",
    ),
    "W": (
        "#...#",
        "#...#",
        "#.#.#",
        "##.##",
        "#...#",
    ),
    "_": (
        ".....",
        ".....",
        "#...#",
        "#####",
        ".....",
    ),
}


def _draw_keycap_notch(cv: Canvas, x: int, y: int, glyph: str, wide: bool = False) -> None:
    w = 19 if wide else 11
    h = 11
    # Chamfered dark iron recessed frame + chalk top/left etched rim
    cv.rect(x + 1, y, x + w - 2, y + h - 1, C_IRON_DK)
    cv.rect(x, y + 1, x + w - 1, y + h - 2, C_IRON_DK)
    # Etched chalk bevel border
    cv.line(x + 1, y, x + w - 2, y, C_BONE_HI)
    cv.line(x, y + 1, x, y + h - 2, C_BONE_HI)
    cv.line(x + 1, y + h - 1, x + w - 2, y + h - 1, C_IRON_LT)
    cv.line(x + w - 1, y + 1, x + w - 1, y + h - 2, C_IRON_LT)
    # Stamp glyph centered inside keycap
    pat = GLYPHS_5X5[glyph]
    gx = x + (w - 5) // 2
    gy = y + 3
    if wide and glyph == "_":
        # Wide mechanical spacebar notch glyph
        cv.line(x + 3, y + 5, x + 3, y + 7, C_BONE_HI)
        cv.line(x + w - 4, y + 5, x + w - 4, y + 7, C_BONE_HI)
        cv.line(x + 3, y + 7, x + w - 4, y + 7, C_BONE_HI)
        cv.line(x + 3, y + 6, x + w - 4, y + 6, C_BONE_MD)
    else:
        for ry, row in enumerate(pat):
            for rx, ch in enumerate(row):
                if ch == "#":
                    cv.px(gx + rx, gy + ry, C_BONE_HI)


def _draw_stencil_brackets_and_scratches(cv: Canvas, seed: int) -> None:
    # Broken corner industrial stencil framing brackets
    brackets = [
        ((3, 3), (12, 3), (3, 12)),
        ((92, 3), (83, 3), (92, 12)),
        ((3, 56), (12, 56), (3, 47)),
        ((92, 56), (83, 56), (92, 47)),
    ]
    for c, h_end, v_end in brackets:
        cv.line(c[0], c[1], h_end[0], h_end[1], C_BONE_MD)
        cv.line(c[0], c[1], v_end[0], v_end[1], C_BONE_MD)
    # Subtle rust scratch streaks around frame edges
    cv.line(15, 5, 22, 10, C_ICHOR)
    cv.line(74, 52, 84, 48, C_OX_LIT)
    cv.line(8, 29, 13, 34, C_ICHOR)
    cv.line(82, 12, 88, 17, C_OX_LIT)
    # Lightly erode chalk pixels back to transparent for authentic bunker stencil wear
    for y in range(cv.h):
        for x in range(cv.w):
            v = cv.get(x, y)
            if v in (C_BONE_MD, C_BONE_HI) and hash2d(x, y, seed) > 0.965:
                cv.px(x, y, -1)
            elif v == C_BONE_HI and hash2d(x, y, seed + 5) > 0.93:
                cv.px(x, y, C_BONE_MD)
    # Faint diagonal chalk scrape scratches across open backdrop
    for i in range(6):
        sx = int(10 + hash2d(i, seed, 2) * 70)
        sy = int(8 + hash2d(seed, i, 3) * 42)
        if cv.get(sx, sy) == -1:
            cv.px(sx, sy, C_ICHOR if i % 2 == 0 else C_OX_LIT)
            if cv.get(sx + 1, sy + 1) == -1:
                cv.px(sx + 1, sy + 1, C_OX_MID)


def _draw_bold_arrow(cv: Canvas, x0: int, y0: int, x1: int, y1: int, head_len: int = 5, col: int = C_BONE_HI) -> None:
    cv.thick_line(x0, y0, x1, y1, 1.0, col)
    ang = math.atan2(y1 - y0, x1 - x0)
    for da in (2.42, -2.42):
        ax = int(round(x1 + math.cos(ang + da) * head_len))
        ay = int(round(y1 + math.sin(ang + da) * head_len))
        cv.thick_line(x1, y1, ax, ay, 0.85, col)


def make_signpost_r1_move() -> Image.Image:
    cv = Canvas(96, 60)
    # Left half: horizontal movement arrows + [A] / [D] stamped keycaps (ZERO humans!)
    _draw_bold_arrow(cv, 22, 17, 8, 17, head_len=5, col=C_BONE_HI)
    _draw_bold_arrow(cv, 33, 17, 47, 17, head_len=5, col=C_BONE_HI)
    _draw_keycap_notch(cv, 14, 24, "A")
    _draw_keycap_notch(cv, 30, 24, "D")
    # Floor baseline ticks beneath horizontal arrows
    for x in range(8, 49, 4):
        cv.line(x, 40, x + 2, 40, C_BONE_MD)
    # Vertical etched divider bar
    for y in range(10, 49, 3):
        cv.line(52, y, 52, y + 1, C_IRON_LT)

    # Right half: stone-step ledge diagram + dashed upward jump arc + [W] / [_]
    steps = [(57, 34, 67, 40), (67, 27, 77, 40), (77, 20, 88, 40)]
    for x0, y0, x1, y1 in steps:
        cv.rect(x0, y0, x1, y1, C_IRON_DK)
        cv.line(x0, y0, x1, y0, C_BONE_HI)
        cv.line(x0, y0, x0, y1, C_BONE_MD)
        cv.line(x0 + 1, y0 + 2, x1 - 1, y0 + 2, C_IRON_LT)
    arc = quad_bezier((58, 31), (60, 6), (82, 14), steps=28)
    for i, (ax, ay) in enumerate(arc[:-1]):
        if (i // 2) % 2 == 0:
            cv.px(int(round(ax)), int(round(ay)), C_BONE_HI)
            cv.px(int(round(ax)), int(round(ay)) + 1, C_BONE_MD)
    ex, ey = int(round(arc[-1][0])), int(round(arc[-1][1]))
    _draw_bold_arrow(cv, int(round(arc[-4][0])), int(round(arc[-4][1])), ex, ey, head_len=4, col=C_BONE_HI)
    # Stamped [W] + wide [_] mechanical keycaps cleanly spaced below stairs
    _draw_keycap_notch(cv, 57, 43, "W")
    _draw_keycap_notch(cv, 70, 43, "_", wide=True)

    _draw_stencil_brackets_and_scratches(cv, seed=1501)
    cv.outline_external(C_INK)
    return cv.to_rgba_2x()


def make_signpost_p1_wallkick() -> Image.Image:
    cv = Canvas(96, 60)
    # Left and right vertical bunker wall shafts (inset cleanly from corner brackets)
    for x0, x1, inner_x, side in ((16, 26, 26, 1), (70, 80, 70, -1)):
        cv.rect(x0, 9, x1, 49, C_IRON_DK)
        cv.line(inner_x, 9, inner_x, 49, C_BONE_HI)
        cv.line(x0 if side == 1 else x1, 9, x0 if side == 1 else x1, 49, C_IRON_LT)
        for y in range(15, 48, 8):
            cv.line(x0 + 1, y, x1 - 1, y, C_OX_MID)
        for y in (12, 28, 44):
            cv.px((x0 + x1) // 2, y, C_BONE_MD)
    # Clean non-overlapping zigzag wall-kick rebound path shooting out the top
    vertices = [(48, 40), (28, 33), (68, 25), (28, 16), (54, 7)]
    for i in range(len(vertices) - 1):
        x0, y0 = vertices[i]
        x1, y1 = vertices[i + 1]
        is_last = i == len(vertices) - 2
        if is_last:
            _draw_bold_arrow(cv, x0, y0, x1, y1, head_len=5, col=C_BONE_HI)
        else:
            steps = 20
            for s in range(steps):
                t = s / steps
                px_x = int(round(lerp(x0, x1, t)))
                px_y = int(round(lerp(y0, y1, t)))
                if s < 14 and s % 2 == 0:
                    cv.px(px_x, px_y, C_BONE_MD)
                    cv.px(px_x, px_y + 1, C_BONE_HI)
            sx = int(round(lerp(x0, x1, 0.72)))
            sy = int(round(lerp(y0, y1, 0.72)))
            _draw_bold_arrow(cv, sx, sy, x1, y1, head_len=4, col=C_BONE_HI)
    for vx, vy, sgn in ((27, 33, 1), (69, 25, -1), (27, 16, 1)):
        cv.line(vx + sgn * 1, vy - 3, vx + sgn * 4, vy - 5, C_ICHOR)
        cv.line(vx + sgn * 1, vy + 3, vx + sgn * 4, vy + 5, C_BONE_HI)
        cv.px(vx, vy, C_ARTERIAL)
    # Cleanly spaced [W] / [_] keycap icons below shaft opening
    _draw_keycap_notch(cv, 32, 43, "W")
    _draw_keycap_notch(cv, 45, 43, "_", wide=True)

    _draw_stencil_brackets_and_scratches(cv, seed=1602)
    cv.outline_external(C_INK)
    return cv.to_rgba_2x()


def make_signpost_p2_combat() -> Image.Image:
    cv = Canvas(96, 60)
    # TOP HALF: etched polearm blade + crescent slash colliding with cracked non-human carapace!
    # Polearm shaft + barbed bone blade pointing RIGHT (weapon only — zero human!)
    cv.thick_line(8, 22, 29, 12, 0.9, C_IRON_LT)
    cv.line(8, 21, 29, 11, C_BONE_MD)
    blade_pts = [(26, 13), (38, 7), (35, 13), (28, 16)]
    cv.poly(blade_pts, C_BONE_HI, fill_fn=lambda x, y: C_SPEC if y <= 10 else C_BONE_MD)
    # Crescent slash arc sweeping into carapace impact point
    slash_pts = quad_bezier((19, 7), (43, 6), (40, 27), steps=24)
    for i, (ax, ay) in enumerate(slash_pts):
        col = C_BONE_HI if i > 8 else C_BONE_MD
        cv.thick_line(ax, ay, ax + 1.0, ay, 0.8 if 4 < i < 20 else 0.4, col)

    # Cracked non-human chitinous carapace shell on upper-right (domed segmented beetle shell)
    shell_pts = [(54, 27), (56, 17), (63, 10), (74, 10), (82, 15), (85, 25), (80, 28), (58, 28)]
    cv.poly(
        shell_pts,
        C_OX_MID,
        fill_fn=lambda x, y: C_BONE_MD
        if (y == 11 and x < 74)
        else (C_OX_LIT if y < 17 else (C_OX_DARK if x > 74 else C_OX_MID)),
    )
    # Chitin segment ridges
    cv.line(60, 12, 59, 27, C_OX_DEEP)
    cv.line(69, 10, 70, 27, C_OX_DEEP)
    cv.line(78, 13, 80, 27, C_OX_DEEP)
    # Sharp diagonal crack fracturing carapace face + bone splinter ticks
    cv.line(55, 18, 63, 19, C_BONE_HI)
    cv.line(63, 19, 68, 14, C_BONE_HI)
    cv.line(68, 14, 72, 21, C_BONE_HI)
    cv.line(63, 19, 66, 25, C_INK)
    for sx, sy, tx, ty in ((52, 13, 47, 9), (51, 20, 45, 21), (53, 25, 48, 27)):
        cv.line(sx, sy, tx, ty, C_BONE_HI)

    # Subtle horizontal chalk divider separating attack & parry diagrams
    for x in range(10, 86, 4):
        cv.line(x, 32, x + 2, 32, C_IRON_LT)

    # BOTTOM HALF: incoming jagged arterial strike deflected by cyan 4-point parry star!
    # Incoming jagged threat claw/spike arrow coming from right toward center parry point (45, 46)
    _draw_bold_arrow(cv, 84, 46, 54, 46, head_len=6, col=C_ARTERIAL)
    cv.line(76, 42, 69, 46, C_ICHOR)
    cv.line(76, 50, 69, 46, C_ICHOR)
    # Shield/deflection crescent curve facing right on left side of star
    for i in range(18):
        a = lerp(-1.1, 1.1, i / 17.0)
        dx = int(round(27 + math.cos(a) * 14))
        dy = int(round(46 + math.sin(a) * 9))
        cv.px(dx, dy, C_CYAN)
        cv.px(dx - 1, dy, C_IRON_LT)
    # Blazing cyan 4-point parry star dead-center at deflection point (46, 46)
    _draw_razor_star4(cv, 46.0, 46.0, 9.5, 2.5, 4)
    # Rebound bounce chevron deflecting strike back right-upward
    _draw_bold_arrow(cv, 54, 41, 66, 36, head_len=4, col=C_CYAN)
    # Small etched left weapon brace handle/bar behind ward
    cv.line(13, 50, 29, 43, C_BONE_MD)
    cv.line(13, 51, 29, 44, C_IRON_LT)

    _draw_stencil_brackets_and_scratches(cv, seed=1703)
    cv.outline_external(C_INK)
    return cv.to_rgba_2x()


# ==============================================================================
# ASSET REGISTRY, VALIDATION GATE & CONTACT SHEET
# ==============================================================================

ASSETS: list[tuple[str, tuple[int, int], int, Callable[[], Image.Image]]] = [
    ("melee_slash_sheet.png", (512, 96), 4, make_melee_slash_sheet),
    ("pebble_sheet.png", (128, 32), 4, make_pebble_sheet),
    ("pebble_crate_sheet.png", (160, 64), 2, make_pebble_crate_sheet),
    ("poison_dart_sheet.png", (96, 24), 2, make_poison_dart_sheet),
    ("rubble_boulder_sheet.png", (384, 96), 4, make_rubble_boulder_sheet),
    ("beak_shockwave_sheet.png", (320, 64), 4, make_beak_shockwave_sheet),
    ("wing_sever_arc_sheet.png", (960, 120), 4, make_wing_sever_arc_sheet),
    ("eagle_shadow_sheet.png", (768, 48), 4, make_eagle_shadow_sheet),
    ("debris_chips_sheet.png", (96, 24), 4, make_debris_chips_sheet),
    ("sonic_ring_sheet.png", (384, 96), 4, make_sonic_ring_sheet),
    ("telegraph_glint_sheet.png", (512, 64), 8, make_telegraph_glint_sheet),
    ("hit_sparks_sheet.png", (768, 64), 12, make_hit_sparks_sheet),
    ("stagger_halo_sheet.png", (384, 40), 4, make_stagger_halo_sheet),
    ("parry_ward_sheet.png", (384, 96), 4, make_parry_ward_sheet),
    ("signpost_r1_move.png", (192, 120), 1, make_signpost_r1_move),
    ("signpost_p1_wallkick.png", (192, 120), 1, make_signpost_p1_wallkick),
    ("signpost_p2_combat.png", (192, 120), 1, make_signpost_p2_combat),
]


def validate_png(path: Path, expected_size: tuple[int, int]) -> dict[str, object]:
    img = Image.open(path)
    assert img.mode == "RGBA", f"{path.name}: expected RGBA, got {img.mode}"
    assert img.size == expected_size, f"{path.name}: expected {expected_size}, got {img.size}"

    arr = np.array(img, dtype=np.uint8)
    alpha = arr[:, :, 3]
    unique_alpha = set(int(v) for v in np.unique(alpha))
    assert unique_alpha == {0, 255}, f"{path.name}: alpha must be strictly {{0, 255}}, got {sorted(unique_alpha)}"

    # Ensure transparent pixels are strictly (0, 0, 0, 0) so only 1 transparent tuple exists
    trans_mask = alpha == 0
    assert np.all(arr[trans_mask, :3] == 0), f"{path.name}: non-zero RGB in transparent pixels"

    opaque_rgb = arr[alpha == 255, :3]
    assert opaque_rgb.shape[0] > 0, f"{path.name}: empty image"
    assert int(np.sum(trans_mask)) > 0, f"{path.name}: all-opaque image"

    unique_rgb = {tuple(int(v) for v in row) for row in np.unique(opaque_rgb, axis=0)}
    # <= 15 unique opaque RGB colors ensures <= 16 RGBA entries incl. transparent for asset_report.py
    assert len(unique_rgb) <= 15, f"{path.name}: {len(unique_rgb)} opaque colors > 15 cap"

    allowed = SPECTRAL_18_SET if path.name in SPECTRAL_SHEETS else BASE_16_SET
    off_pal = unique_rgb - allowed
    assert not off_pal, f"{path.name}: off-palette colors found: {sorted(off_pal)}"

    return {
        "name": path.name,
        "size": img.size,
        "opaque_colors": len(unique_rgb),
        "opaque_px": int(opaque_rgb.shape[0]),
        "total_px": int(arr.shape[0] * arr.shape[1]),
        "pct_opaque": round(100.0 * opaque_rgb.shape[0] / (arr.shape[0] * arr.shape[1]), 1),
    }


def make_checker(w: int, h: int, tile: int = 8) -> Image.Image:
    ys, xs = np.indices((h, w))
    grid = ((xs // tile) + (ys // tile)) % 2
    bg = np.zeros((h, w, 4), dtype=np.uint8)
    bg[grid == 0] = (10, 8, 12, 255)   # #0A080C
    bg[grid == 1] = (22, 18, 26, 255)  # subtle dark checker contrast
    return Image.fromarray(bg, mode="RGBA")


def build_preview(stats: list[dict[str, object]]) -> None:
    PREVIEW_PNG.parent.mkdir(parents=True, exist_ok=True)
    font = ImageFont.load_default()
    sheet_w = 1120
    pad_x = 18
    row_items: list[tuple[dict[str, object], Image.Image, int, int]] = []

    y_cursor = 54
    for st, (name, (ew, eh), hframes, _) in zip(stats, ASSETS):
        img = Image.open(OUT_DIR / name)
        # Upscale small sheets cleanly with integer NEAREST for crystal-clear QA review
        if ew <= 160 and eh <= 32:
            disp_scale = 3
        elif ew <= 192 and eh <= 120:
            disp_scale = 2
        elif ew > 900:
            disp_scale = 1
        else:
            disp_scale = 1
        dw, dh = ew * disp_scale, eh * disp_scale
        if dw > sheet_w - 2 * pad_x:
            disp = img.resize((sheet_w - 2 * pad_x, max(1, int(eh * (sheet_w - 2 * pad_x) / ew))), Image.Resampling.NEAREST)
        else:
            disp = img.resize((dw, dh), Image.Resampling.NEAREST)
        row_items.append((st, disp, hframes, disp_scale))
        y_cursor += 20 + disp.height + 18

    total_h = y_cursor + 24
    canvas = make_checker(sheet_w, total_h, tile=10)
    draw = ImageDraw.Draw(canvas)
    draw.rectangle((0, 0, sheet_w, 42), fill=(16, 10, 14, 255))
    draw.text(
        (pad_x, 14),
        "PHASE E VFX & STENCIL CONTACT SHEET  |  17 RGBA PNGs  |  <=15 Opaque RGB (<=16 RGBA incl. alpha)  |  2x NEAREST  |  ZERO HUMANS",
        fill=(216, 228, 222, 255),
        font=font,
    )

    y = 54
    for st, disp, hframes, disp_scale in row_items:
        label = (
            f"{st['name']}  |  {st['size'][0]}x{st['size'][1]}  |  hframes={hframes}  |  "
            f"opaque_colors={st['opaque_colors']}/15  |  fill={st['pct_opaque']}%  |  preview={disp_scale}x"
        )
        draw.text((pad_x, y), label, fill=(154, 148, 132, 255), font=font)
        y += 18
        # Draw subtle dark frame box and faint cell dividers
        bx0, by0 = pad_x - 1, y - 1
        bx1, by1 = pad_x + disp.width, y + disp.height
        draw.rectangle((bx0, by0, bx1, by1), outline=(70, 69, 75, 255))
        canvas.alpha_composite(disp, dest=(pad_x, y))
        if hframes > 1:
            cell_w = disp.width / hframes
            for f in range(1, hframes):
                cx = int(round(pad_x + f * cell_w))
                draw.line((cx, y, cx, y + disp.height), fill=(75, 31, 39, 140))
        y += disp.height + 20

    canvas.convert("RGB").save(PREVIEW_PNG)


def main() -> None:
    OUT_DIR.mkdir(parents=True, exist_ok=True)
    stats: list[dict[str, object]] = []
    for name, expected_size, _hframes, fn in ASSETS:
        out_path = OUT_DIR / name
        img = fn()
        img.save(out_path, optimize=True)
        st = validate_png(out_path, expected_size)
        stats.append(st)
        print(
            f"OK  {st['name']:28s} {st['size'][0]:3d}x{st['size'][1]:<3d} "
            f"opaque_rgb={st['opaque_colors']:2d}/15 fill={st['pct_opaque']:5.1f}%"
        )

    build_preview(stats)
    print(f"\nPREVIEW: {PREVIEW_PNG}")
    print(f"PASSED: all {len(stats)}/17 Phase E VFX PNGs validated.")


if __name__ == "__main__":
    main()
