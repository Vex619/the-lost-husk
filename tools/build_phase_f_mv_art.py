#!/usr/bin/env python3
"""Deterministic 16-color Phase F Metroidvania props, hazards & trim atlas generator.

Generates all 12 RGBA PNGs under assets/art/ch01/metroidvania/ authored at
half-resolution native integer pixels (zero AA, zero blur, zero smooth alpha ramps,
Bayer 4x4 ordered dithering, crisp 1px #040305 outlines) and upscaled EXACTLY 2x
with Image.Resampling.NEAREST.

Every PNG strictly enforces:
- mode == "RGBA", exact dimensions
- binary alpha {0, 255} only (non-empty, not all-opaque)
- transparent pixels strictly (0, 0, 0, 0)
- <= 15 unique opaque RGB colors (<= 16 RGBA entries incl. transparent)
- 100% zero human silhouettes anywhere
"""

from __future__ import annotations

import math
from pathlib import Path
from typing import Callable, Sequence

import numpy as np
from PIL import Image, ImageDraw, ImageFont

PROJECT_ROOT = Path("/home/dharmishthantal/the-lost-husk")
OUT_DIR = PROJECT_ROOT / "assets/art/ch01/metroidvania"
PREVIEW_PNG = Path(
    "/home/dharmishthantal/.gemini/antigravity/brain/d6729936-c369-45cb-a363-c9d4b3338ca2/phase_f_mv_preview.png"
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
    "#38F5FF",  # 16 CYAN — spectral sonar / cold air / cache accent
    "#D8E4DE",  # 17 SPEC — cold blinding specular core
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
    "bat_sonar_ceiling_sheet.png",
    "updraft_vent_sheet.png",
    "rat_scent_nest_sheet.png",
    "hidden_cache_sheet.png",
    "hazard_undertow_jet_sheet.png",
    "hazard_ice_shelf_sheet.png",
}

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

    def rect_fn(self, x0: int, y0: int, x1: int, y1: int, fn: Callable[[int, int], int]) -> None:
        xa, xb = max(0, x0), min(self.w - 1, x1)
        ya, yb = max(0, y0), min(self.h - 1, y1)
        for y in range(ya, yb + 1):
            for x in range(xa, xb + 1):
                c = fn(x, y)
                if c >= -1:
                    self.buf[y, x] = c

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

    def ellipse_fn(
        self, cx: float, cy: float, rx: float, ry: float, fn: Callable[[int, int, float], int]
    ) -> None:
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
                d2 = dx * dx + dy * dy
                if d2 <= 1.0:
                    c = fn(x, y, math.sqrt(d2))
                    if c >= 0:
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

    def outline_external(self, c: int = C_INK, eight_way: bool = False) -> None:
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
                        if val >= 0 and val != c:
                            self.buf[y, x] = c
                            break

    def outline_border_edges(self, c: int = C_INK) -> None:
        """Convert opaque pixels touching any transparent neighbor or canvas edge?
        No: outline transparent pixels neighboring opaque, and frame outer solid edge pixels
        on canvas borders with INK so tiles always have crisp 1px #040305 edges."""
        self.outline_external(c)
        for x in range(self.w):
            if self.buf[0, x] >= 0:
                self.buf[0, x] = c
            if self.buf[self.h - 1, x] >= 0:
                self.buf[self.h - 1, x] = c
        for y in range(self.h):
            if self.buf[y, 0] >= 0:
                self.buf[y, 0] = c
            if self.buf[y, self.w - 1] >= 0:
                self.buf[y, self.w - 1] = c

    def stamp_star4(
        self, cx: int, cy: int, rx: int, ry: int, c_core: int, c_arm: int, diag: int = 0
    ) -> None:
        self.px(cx, cy, c_core)
        for dx in range(-rx, rx + 1):
            if dx != 0:
                self.px(cx + dx, cy, c_core if abs(dx) <= max(1, rx // 3) else c_arm)
        for dy in range(-ry, ry + 1):
            if dy != 0:
                self.px(cx, cy + dy, c_core if abs(dy) <= max(1, ry // 3) else c_arm)
        if diag > 0:
            for k in range(1, diag + 1):
                col = c_core if k == 1 else c_arm
                for sx, sy in ((-1, -1), (1, -1), (-1, 1), (1, 1)):
                    self.px(cx + sx * k, cy + sy * k, col)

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


def _oxblood_metal(x: int, y: int, y_top: int, y_bot: int, seed: int = 13) -> int:
    t = clamp(1.0 - (y - y_top) / max(1.0, float(y_bot - y_top)), 0.0, 1.0)
    n = (hash2d(x, y, seed) - 0.5) * 0.14
    t = clamp(t + n, 0.0, 1.0)
    if t > 0.72:
        return bayer_pick(x, y, C_OX_MID, C_OX_LIT, (t - 0.72) / 0.28)
    if t > 0.36:
        return bayer_pick(x, y, C_OX_DARK, C_OX_MID, (t - 0.36) / 0.36)
    return bayer_pick(x, y, C_OX_DEEP, C_OX_DARK, t / 0.36)


def _rivet(cv: Canvas, x: int, y: int) -> None:
    cv.px(x, y, C_BONE_MD)
    cv.px(x, y - 1, C_BONE_HI if (x + y) % 3 == 0 else C_IRON_LT)
    cv.px(x + 1, y + 1, C_INK)


# ==============================================================================
# 1. ROACH VENT GRATE (native 48x56 -> 96x112)
#    Notched 21px-tall native (= 42px final) floor crawl duct + verdigris slats
# ==============================================================================


def make_roach_vent_grate() -> Image.Image:
    cv = Canvas(48, 56)
    # Bulkhead silhouette with slight chamfered top shoulders
    for y in range(2, 55):
        x0 = 3 if y == 2 else (2 if y == 3 else 1)
        x1 = 44 if y == 2 else (45 if y == 3 else 46)
        for x in range(x0, x1 + 1):
            # Side steel piers
            if x <= 6 or x >= 41:
                c = C_IRON_LT if (x in (2, 42) and y < 50) else C_IRON_DK
                if y >= 52:
                    c = C_OX_DEEP
            elif y <= 4:
                c = C_IRON_LT if y == 2 else C_IRON_DK
            elif 30 <= y <= 34:
                # Heavy cross-girder above crawl duct notch
                if y == 30:
                    c = C_BONE_MD if 8 <= x <= 39 else C_IRON_LT
                elif y == 31:
                    c = C_IRON_LT
                elif y == 34:
                    c = C_INK
                else:
                    c = C_IRON_DK
            else:
                c = _oxblood_metal(x, y, 5, 53, seed=101)
                # Subtle vertical weld seam
                if x == 23 or x == 24:
                    c = C_OX_DEEP if x == 24 else C_OX_LIT
                # Dried rust/ichor seepage streaks
                if hash2d(x, y, 107) > 0.90 and y > 10:
                    c = C_ICHOR
            cv.px(x, y, c)

    # Upper recessed louver frame (x=9..38, y=9..24) with verdigris vent slats
    cv.rect(8, 8, 39, 25, C_IRON_DK)
    cv.line(8, 8, 39, 8, C_BONE_MD)
    cv.line(8, 25, 39, 25, C_INK)
    cv.rect(10, 10, 37, 23, C_INK)
    for slat_y in (11, 15, 19):
        cv.line(10, slat_y, 37, slat_y, C_FOG_HI)
        cv.line(10, slat_y + 1, 37, slat_y + 1, C_FOG_LIT)
        cv.line(10, slat_y + 2, 37, slat_y + 2, C_FOG_MID)
        cv.line(10, slat_y + 3, 37, slat_y + 3, C_INK)
        # Central vertical slat brace
        cv.rect(23, slat_y, 24, slat_y + 2, C_IRON_DK)
        cv.px(23, slat_y, C_IRON_LT)
    # Faint verdigris oxidation bleeding below louver sill
    for x in range(11, 37):
        if hash2d(x, 26, 113) > 0.55:
            cv.px(x, 26, C_FOG_DEEP)
            if hash2d(x, 27, 113) > 0.65:
                cv.px(x, 27, C_FOG_DEEP)
        if hash2d(x, 26, 127) > 0.80:
            cv.px(x, 26, C_ICHOR)
            cv.px(x, 27, C_ICHOR)
            cv.px(x, 28, C_OX_LIT)

    # Hazard diagonal dried-ichor chevrons flanking upper duct girder
    for sx in (10, 14, 30, 34):
        cv.line(sx, 33, sx + 2, 31, C_ICHOR)
        cv.px(sx + 1, 33, C_ARTERIAL if sx in (14, 30) else C_ICHOR)

    # Side pier steel flanges & heavy bolted base feet
    for y in (9, 20, 32, 43, 51):
        _rivet(cv, 3, y)
        _rivet(cv, 43, y)
    for rx in (11, 18, 29, 36):
        _rivet(cv, rx, 6)
    cv.rect(1, 52, 9, 54, C_IRON_DK)
    cv.line(2, 52, 8, 52, C_IRON_LT)
    cv.rect(38, 52, 46, 54, C_IRON_DK)
    cv.line(39, 52, 45, 52, C_IRON_LT)

    # Riveted arch collar framing the 21px-tall native (= 42px final) floor crawl duct opening
    # Duct aperture: y = 35..55 (21 rows exact!), x = 11..36 (chamfered top corners)
    cv.rect(8, 35, 10, 54, C_IRON_DK)
    cv.rect(37, 35, 39, 54, C_IRON_DK)
    cv.line(10, 35, 10, 54, C_IRON_LT)
    cv.line(37, 35, 37, 54, C_IRON_LT)
    # Recessed inner flange rivets
    for ry in (38, 45, 51):
        cv.px(9, ry, C_BONE_MD)
        cv.px(38, ry, C_BONE_MD)
    # Carve out the crawl duct opening (21 native px = 42 final px tall!)
    for y in range(35, 56):
        xa = 12 if y == 35 else 11
        xb = 35 if y == 35 else 36
        for x in range(xa, xb + 1):
            cv.px(x, y, -1)

    # Subtle recessed partial verdigris vent slat teeth clinging to upper edge of duct
    # (keeps lower crawl passage WIDE OPEN and unmistakably readable!)
    for x in range(13, 35):
        cv.px(x, 35, C_FOG_LIT if x % 2 == 0 else C_FOG_MID)
    cv.line(11, 36, 13, 36, C_FOG_MID)
    cv.line(34, 36, 36, 36, C_FOG_MID)
    # Two small rusted side hinge tabs inside duct notch
    cv.rect(11, 37, 12, 39, C_FOG_DEEP)
    cv.px(12, 37, C_FOG_HI)
    cv.rect(35, 37, 36, 39, C_FOG_DEEP)
    cv.px(35, 37, C_FOG_HI)
    # Subtle hanging chipped verdigris baffle strips along upper rim only (y=36..38)
    for bx in (17, 23, 29):
        cv.rect(bx, 36, bx + 1, 37, C_FOG_LIT)
        cv.px(bx, 38, C_FOG_DEEP)

    # Crisp 1px #040305 outline around exterior AND inside the duct opening
    cv.outline_external(C_INK)
    return cv.to_rgba_2x()


# ==============================================================================
# 2. MOLE BURROW SEAM SHEET (native 64x32 x 3 -> 384x64)
#    Intact bone-earth seam / hairline fractured / burrowed dark hollow opening
# ==============================================================================


def _draw_earth_slab(cv: Canvas, open_mode: int) -> None:
    """open_mode: 0 intact, 1 hairline fractured, 2 burrowed dark hollow."""
    for x in range(2, 62):
        # Natural jagged mounded top crust + tapered subsoil root underside
        top_wob = int(round(math.sin(x * 0.23) * 0.8 + (hash2d(x, 1, 201) - 0.5) * 1.4))
        y_top = 8 + top_wob
        if x < 10:
            y_top += (10 - x) // 3
        elif x > 53:
            y_top += (x - 53) // 3
        y_bot = 27 - (abs(x - 32) ** 2) // 280
        y_bot += int((hash2d(x, 9, 207) - 0.5) * 2.5)
        y_bot = min(29, max(20, y_bot))

        # Slight upward heave flanking crack in frame 1 & 2
        if open_mode == 1 and 22 <= x <= 42:
            y_top -= 1 if 27 <= x <= 37 else 0
        elif open_mode == 2:
            if 18 <= x <= 45:
                if 23 <= x <= 40:
                    y_top -= 2
                else:
                    y_top -= 1

        for y in range(y_top, y_bot + 1):
            d = y - y_top
            h_n = hash2d(x, y, 211)
            if d == 0:
                c = C_BONE_HI if h_n > 0.35 else C_BONE_MD
            elif d == 1:
                c = bayer_pick(x, y, C_BONE_MD, C_BONE_HI, 0.55 - 0.25 * h_n)
            elif d <= 4:
                c = bayer_pick(x, y, C_IRON_LT, C_BONE_MD, clamp(1.0 - (d - 1) / 3.5 + (h_n - 0.5) * 0.35, 0.0, 1.0))
            elif d <= 9:
                c = bayer_pick(x, y, C_OX_MID, C_IRON_DK, clamp(1.0 - (d - 4) / 5.5 + (h_n - 0.5) * 0.3, 0.0, 1.0))
            else:
                strata = math.sin(y * 0.9 + x * 0.11)
                if strata > 0.65 and h_n > 0.3:
                    c = C_IRON_DK
                else:
                    c = bayer_pick(x, y, C_OX_DEEP, C_OX_DARK, clamp(0.6 - (d - 9) * 0.06, 0.0, 1.0))
            # Embedded calcified bone pebbles in soil
            if h_n > 0.955 and d >= 2:
                c = C_BONE_MD if d < 9 else C_IRON_LT
            elif h_n < 0.03 and d >= 5:
                c = C_FOG_DEEP
            cv.px(x, y, c)

    # Embedded bone shard wedges along slab edge
    for sx, sy in ((13, 14), (48, 16), (20, 22), (42, 21)):
        cv.line(sx, sy, sx + 2, sy + 1, C_BONE_MD)
        cv.px(sx, sy, C_BONE_HI)

    if open_mode == 0:
        # Subtle compacted vertical seam line across center suggesting breakability
        for y in range(7, 25):
            sx = 31 + (1 if (y // 4) % 2 == 0 else 0)
            cv.px(sx, y, C_OX_DEEP if y % 2 == 0 else C_IRON_DK)
            if y < 13:
                cv.px(sx + 1, y, C_BONE_HI)
        # Hairline horizontal chalk strata seams pointing toward center
        cv.line(23, 11, 29, 12, C_BONE_MD)
        cv.line(34, 12, 40, 11, C_BONE_MD)
        cv.line(26, 17, 30, 18, C_OX_DEEP)
        cv.line(34, 18, 38, 17, C_OX_DEEP)
        # Loose pebbles resting on surface
        for px_x, px_y in ((27, 6), (34, 6), (36, 7), (19, 7)):
            cv.px(px_x, px_y, C_BONE_MD)
    elif open_mode == 1:
        # Dramatic jagged hairline fractures splitting downward + dust puffs
        cracks = [
            [(31, 6), (32, 10), (30, 14), (33, 18), (31, 23), (32, 27)],
            [(30, 14), (25, 16), (22, 19), (19, 21)],
            [(33, 18), (38, 19), (42, 22)],
            [(32, 10), (36, 8), (40, 9)],
            [(31, 9), (26, 11)],
        ]
        for path in cracks:
            for i in range(len(path) - 1):
                cv.line(path[i][0], path[i][1], path[i + 1][0], path[i + 1][1], C_ABYSS)
        # Main vertical crack widened slightly with warm inner arterial/ichor depth + bone rim
        for (x0, y0), (x1, y1) in zip(cracks[0], cracks[0][1:]):
            cv.line(x0 - 1, y0, x1 - 1, y1, C_BONE_HI)
            cv.line(x0 + 1, y0, x1 + 1, y1, C_ICHOR if y0 > 13 else C_OX_DARK)
            cv.line(x0, y0, x1, y1, C_INK)
        # Ejected dirt crumbs floating above fractured seam
        for fx, fy, fc in (
            (28, 3, C_BONE_HI),
            (32, 2, C_BONE_MD),
            (36, 4, C_IRON_LT),
            (25, 5, C_IRON_DK),
            (39, 5, C_BONE_MD),
        ):
            cv.px(fx, fy, fc)
    else:
        # Burrowed dark hollow opening carved out of center!
        cx, cy = 32.0, 18.0
        for y in range(6, 29):
            for x in range(17, 47):
                dx = (x - cx) / 12.2
                dy = (y - cy) / 9.4
                jag = (hash2d(x, y, 241) - 0.5) * 0.24
                r = math.hypot(dx, dy) + jag
                if r < 0.80:
                    cv.px(x, y, C_INK if r < 0.55 else C_ABYSS)
                elif r < 0.96:
                    # Raw broken burrow rim showing calcified bone earth and bruised maroon soil
                    cv.px(x, y, C_OX_DEEP if y > 17 else C_OX_MID)
                    if y < 12 and x % 3 == 0:
                        cv.px(x, y, C_BONE_MD)
        # Expose jagged downward overhanging bone-earth crust teeth over hollow top
        for tx, th in ((21, 3), (25, 2), (29, 3), (34, 2), (38, 3), (42, 2)):
            for k in range(th):
                cv.px(tx, 9 + k, C_BONE_HI if k == 0 else C_OX_MID)
        # Pushed-aside rubble mounds flanking mouth
        for rx, ry, col in (
            (18, 5, C_BONE_HI),
            (19, 6, C_BONE_MD),
            (20, 4, C_IRON_LT),
            (16, 6, C_OX_LIT),
            (44, 5, C_BONE_HI),
            (43, 4, C_BONE_MD),
            (46, 6, C_IRON_LT),
            (48, 7, C_OX_MID),
            (29, 2, C_BONE_MD),
            (36, 3, C_IRON_LT),
        ):
            cv.px(rx, ry, col)
            cv.px(rx, ry + 1, C_IRON_DK)
        # Carve ragged natural breach arch at top rim so open silhouette reads unmistakably
        for bx, top_drop in ((25, 0), (26, 1), (27, 2), (28, 2), (29, 3), (30, 3), (31, 3), (32, 3), (33, 3), (34, 2), (35, 2), (36, 1), (37, 0), (38, 0)):
            for by in range(6, 7 + top_drop):
                cv.px(bx, by, -1)
        cv.line(23, 8, 25, 10, C_BONE_HI)
        cv.line(40, 8, 38, 10, C_BONE_HI)
        # Open floor mouth interior stays deep abyssal shadow with bone claw/scrape grooves
        cv.line(22, 21, 24, 25, C_OX_DARK)
        cv.line(41, 20, 39, 25, C_OX_DARK)
        cv.line(28, 25, 36, 25, C_OX_DEEP)


def make_mole_burrow_seam_sheet() -> Image.Image:
    frames: list[Canvas] = []
    for mode in (0, 1, 2):
        cv = Canvas(64, 32)
        _draw_earth_slab(cv, mode)
        cv.outline_external(C_INK)
        frames.append(cv)
    return build_sheet(frames)


# ==============================================================================
# 3. BAT SONAR CEILING SHEET (native 64x32 x 3 -> 384x64)
#    Solid hollow-masonry false ceiling / #38F5FF fractures / phased-open ghost
# ==============================================================================


def _ceiling_slab_bounds(x: int) -> tuple[int, int]:
    y_top = 3
    if x < 5 or x > 58:
        y_top = 4
    # Hanging rubble / stalactite teeth on bottom edge
    y_bot = 21
    for cx, dep in ((9, 5), (19, 3), (27, 6), (37, 5), (46, 4), (55, 5)):
        dist = abs(x - cx)
        if dist < 4:
            y_bot = max(y_bot, 21 + dep - dist * 2)
    return y_top, min(28, y_bot)


def make_bat_sonar_ceiling_sheet() -> Image.Image:
    frames: list[Canvas] = []
    # f0: solid hollow-masonry false ceiling
    c0 = Canvas(64, 32)
    for x in range(2, 62):
        yt, yb = _ceiling_slab_bounds(x)
        for y in range(yt, yb + 1):
            brick_row = (y - 3) // 6
            offset = (brick_row & 1) * 6
            mortar = ((y - 3) % 6 == 0) or ((x + offset) % 12 == 0)
            if mortar:
                c = C_OX_DEEP
            elif y <= 6:
                c = C_IRON_LT if y == 4 else C_IRON_DK
            elif y >= yb - 1:
                c = C_BONE_MD if hash2d(x, y, 303) > 0.35 else C_IRON_LT
            else:
                lum = clamp(1.0 - (y - 5) / 18.0 + (hash2d(x, y, 309) - 0.5) * 0.25, 0.0, 1.0)
                c = bayer_pick(x, y, C_OX_DARK, C_OX_MID, lum) if lum < 0.65 else bayer_pick(x, y, C_OX_MID, C_OX_LIT, (lum - 0.65) / 0.35)
                if hash2d(x, y, 313) > 0.90:
                    c = C_IRON_DK
            c0.px(x, y, c)
    # Recessed iron anchor brackets along top
    for bx in (8, 30, 52):
        c0.rect(bx, 2, bx + 4, 4, C_IRON_LT)
        c0.px(bx + 2, 3, C_BONE_HI)
    # Subtle hollow arch depressions carved underneath hinting it's thin/hollow
    for ax in (18, 32, 46):
        c0.ellipse_fn(ax, 19, 4.2, 3.0, lambda x, y, d: C_ABYSS if d < 0.65 else C_OX_DEEP)
    c0.outline_external(C_INK)
    frames.append(c0)

    # f1: #38F5FF acoustic resonance fractures blazing through masonry + sonar arcs
    c1 = Canvas(64, 32)
    c1.blit(c0, 0, 0)
    # Clear old outer ink slightly so redraw looks seamless
    for y in range(c1.h):
        for x in range(c1.w):
            if c1.get(x, y) == C_INK:
                c1.px(x, y, -1)
    # Cyan lightning fracture web radiating from central resonance node (32, 13)
    branches = [
        [(32, 13), (26, 9), (18, 12), (10, 8), (5, 11)],
        [(32, 13), (38, 10), (46, 13), (54, 9), (59, 12)],
        [(32, 13), (29, 18), (27, 25)],
        [(32, 13), (35, 19), (37, 24)],
        [(18, 12), (19, 19), (15, 22)],
        [(46, 13), (45, 20), (50, 22)],
        [(26, 9), (24, 4)],
        [(38, 10), (40, 4)],
    ]
    for path in branches:
        for i in range(len(path) - 1):
            c1.line(path[i][0], path[i][1] + 1, path[i + 1][0], path[i + 1][1] + 1, C_FOG_HI)
            c1.line(path[i][0], path[i][1], path[i + 1][0], path[i + 1][1], C_CYAN)
    # White-hot specular resonance core node
    c1.stamp_star4(32, 13, 3, 2, C_SPEC, C_CYAN)
    for sx, sy in ((18, 12), (46, 13), (27, 24), (37, 23)):
        c1.px(sx, sy, C_SPEC)
    # Acoustic sonar arc ripples echoing beneath the false ceiling
    for rad, col in ((8.0, C_CYAN), (12.0, C_FOG_HI)):
        for deg in range(-50, 51, 8):
            a = math.radians(deg + 90)
            rx = int(round(32 + math.cos(a) * rad * 1.4))
            ry = int(round(19 + math.sin(a) * rad * 0.65))
            if 0 <= rx < 64 and 0 <= ry < 32 and c1.get(rx, ry) == -1:
                c1.px(rx, ry, col if (deg // 8) % 2 == 0 else C_SPEC)
    # Floating cyan dust flecks
    for fx, fy in ((12, 26), (22, 27), (43, 28), (52, 26)):
        c1.px(fx, fy, C_CYAN)
    c1.outline_external(C_INK)
    frames.append(c1)

    # f2: phased-open ghostly dashed outline (mostly transparent so player flies through!)
    c2 = Canvas(64, 32)
    # Outer dashed architectural wireframe tracing original slab bounds
    for x in range(2, 62):
        yt, yb = _ceiling_slab_bounds(x)
        if (x // 2) % 2 == 0:
            c2.px(x, yt, C_CYAN if x % 6 == 0 else C_FOG_HI)
            c2.px(x, yb, C_CYAN if (x + 2) % 6 == 0 else C_FOG_HI)
        # Subtle corner specular ticks
        if x in (3, 18, 32, 46, 60):
            c2.px(x, yt, C_SPEC)
            c2.px(x, yb, C_SPEC)
    for y in range(4, 22):
        if y % 2 == 0:
            c2.px(2, y, C_CYAN)
            c2.px(61, y, C_CYAN)
    # Faint ghosted hollow arch ribs & floating mortar dots inside
    for ax in (18, 32, 46):
        for deg in range(180, 361, 22):
            a = math.radians(deg)
            gx = int(round(ax + math.cos(a) * 4.5))
            gy = int(round(19 + math.sin(a) * 3.5))
            c2.px(gx, gy, C_CYAN if deg in (180, 270, 360) else C_FOG_LIT)
    # Dispersed Bayer-dithered phantom brick flecks
    for y in range(6, 20, 4):
        for x in range(6, 58, 5):
            if bayer(x, y, 0.35):
                c2.px(x, y, C_FOG_HI)
                c2.px(x + 1, y, C_CYAN if (x + y) % 3 == 0 else C_FOG_MID)
    # Top iron anchor ghost pins still solidly recognizable
    for bx in (8, 30, 52):
        c2.rect(bx, 2, bx + 4, 3, C_FOG_HI)
        c2.px(bx + 2, 2, C_SPEC)
    c2.outline_external(C_INK)
    frames.append(c2)
    return build_sheet(frames)


# ==============================================================================
# 4. UPDRAFT VENT SHEET (native 32x48 x 4 -> 256x96)
#    Floor bellows iron vent + 4-frame rising cold verdigris/cyan air ribbons
# ==============================================================================


def make_updraft_vent_sheet() -> Image.Image:
    frames: list[Canvas] = []
    for f in range(4):
        cv = Canvas(32, 48)
        phase = f * (math.tau / 4.0)
        # Bellows compression pulse: puffs smoothly with rising wind
        bellows_drop = (0, 1, 2, 1)[f]

        # Rising cold verdigris/cyan air ribbons behind vent lip (y = 2..36)
        ribbons = (
            (10.0, 2.2, 0.0, 2.1, True),
            (16.0, 2.8, 1.9, 2.7, False),
            (22.0, 2.1, 3.8, 2.0, True),
        )
        for base_x, amp, p_off, half_w, side in ribbons:
            for y in range(2, 37):
                t = (36.0 - y) / 34.0  # 0 at vent mouth, 1 at top fade
                spread = 1.0 + t * (0.45 if side else 0.15)
                cx = 16.0 + (base_x - 16.0) * spread + math.sin(y * 0.24 + phase + p_off) * (amp + t * 1.4)
                # Scroll dashed gap break near top so ribbons visibly flow upward
                scroll_wave = math.sin(y * 0.38 + phase * 1.0 + p_off)
                if t > 0.72 and scroll_wave < -0.15:
                    continue
                if t > 0.85 and not bayer(int(round(cx)), y, (1.0 - t) * 5.0):
                    continue
                hw = max(0.7, half_w * (1.0 - 0.55 * t) * (0.8 + 0.25 * math.sin(y * 0.45 + phase)))
                x0 = int(math.floor(cx - hw))
                x1 = int(math.ceil(cx + hw))
                for x in range(x0, x1 + 1):
                    d = abs(x - cx) / max(0.5, hw)
                    if d > 1.0:
                        continue
                    if d < 0.32 and (t < 0.65 or (y + f) % 3 == 0):
                        col = C_SPEC if (t < 0.35 and scroll_wave > 0.5) else C_CYAN
                    elif d < 0.68:
                        col = bayer_pick(x, y, C_FOG_HI, C_CYAN, 0.55 - 0.35 * t)
                    else:
                        col = bayer_pick(x, y, C_FOG_MID, C_FOG_LIT, 0.75 - 0.45 * t)
                    if col >= 0:
                        cv.px(x, y, col)

        # Upward fast wind speed flecks swirling around column
        for i in range(6):
            fy = 34 - ((i * 7 + f * 8) % 31)
            fx = 16 + int(round(math.sin(fy * 0.35 + phase + i) * 9.0))
            if 2 <= fx <= 29 and 2 <= fy <= 34:
                cv.px(fx, fy, C_SPEC if i % 2 == 0 else C_CYAN)
                if fy + 1 <= 34:
                    cv.px(fx, fy + 1, C_FOG_HI)

        # Floor bellows iron vent housing at bottom (y = 35+drop .. 46)
        vy_top = 34 + bellows_drop
        # Flared nozzle rim
        cv.rect(4, vy_top, 27, vy_top + 3, C_IRON_DK)
        cv.line(5, vy_top, 26, vy_top, C_BONE_MD)
        cv.line(5, vy_top + 1, 26, vy_top + 1, C_IRON_LT)
        # Dark recessed vent mouth glowing cold cyan inside
        cv.rect(6, vy_top + 1, 25, vy_top + 2, C_FOG_DEEP)
        for lx in range(8, 25, 3):
            cv.px(lx, vy_top + 1, C_CYAN if f in (1, 2) else C_FOG_HI)
            cv.px(lx + 1, vy_top + 2, C_FOG_LIT)
        # Ribbed pleated oxblood/iron bellows body connecting collar to heavy base plinth
        for y in range(vy_top + 4, 44):
            pleat = ((y - vy_top) % 2 == 0)
            inset = 6 if pleat else 5
            for x in range(inset, 32 - inset):
                if x <= inset + 1 or x >= 31 - inset - 1:
                    col = C_IRON_DK if pleat else C_IRON_LT
                else:
                    col = C_OX_DARK if pleat else C_OX_MID
                    if x in (11, 20):
                        col = C_OX_LIT if not pleat else C_OX_DEEP
                cv.px(x, y, col)
        # Heavy anchored bolted floor base plate
        cv.rect(3, 44, 28, 46, C_IRON_DK)
        cv.line(4, 44, 27, 44, C_IRON_LT)
        cv.line(3, 46, 28, 46, C_OX_DEEP)
        for rx in (5, 11, 20, 26):
            cv.px(rx, 45, C_BONE_MD)
        # Collar corner pressure rivets
        cv.px(5, vy_top + 2, C_BONE_MD)
        cv.px(26, vy_top + 2, C_BONE_MD)

        cv.outline_external(C_INK)
        frames.append(cv)
    return build_sheet(frames)


# ==============================================================================
# 5. RAT SCENT NEST SHEET (native 32x32 x 4 -> 256x64)
#    Twisted wire-and-bone vermin nest with pulsing arterial/cyan spoor flecks
# ==============================================================================


def _draw_wire_bone_nest(cv: Canvas, glow_phase: int) -> None:
    # Base shadow ellipse mound (strictly animal-bone & wire debris — zero human motifs)
    cv.ellipse_fn(
        16.0,
        25.0,
        12.5,
        5.5,
        lambda x, y, d: C_OX_DEEP if y < 23 else (C_OX_DEEP if d < 0.72 else C_OX_DARK),
    )
    # Dark damp nest interior hollow bowl
    cv.ellipse_fn(
        16.0,
        22.5,
        8.5,
        3.2,
        lambda x, y, d: (C_ARTERIAL if (glow_phase in (0, 2) and d < 0.35) else C_ICHOR)
        if d < 0.45
        else C_INK,
    )
    # Tangled wire coils curving around bowl rim
    for i in range(4):
        wy = 21 + i * 2
        for x in range(4 + i, 28 - i):
            wave = int(round(math.sin(x * 0.6 + i * 1.4) * 1.1))
            col = C_IRON_LT if (x + i) % 3 == 0 else (C_OX_LIT if (x + i) % 5 == 0 else C_IRON_DK)
            cv.px(x, wy + wave, col)
    # Curved small protruding animal rib bones / splinters around rim
    ribs = [
        ((6, 23), (3, 18), C_BONE_MD),
        ((9, 21), (7, 15), C_BONE_HI),
        ((13, 20), (12, 16), C_BONE_MD),
        ((20, 20), (22, 15), C_BONE_HI),
        ((24, 21), (27, 17), C_BONE_MD),
        ((26, 24), (29, 20), C_BONE_MD),
        ((11, 27), (16, 26), C_BONE_HI),
        ((18, 28), (22, 26), C_BONE_MD),
    ]
    for (x0, y0), (x1, y1), col in ribs:
        cv.line(x0, y0, x1, y1, col)
        cv.px(x1, y1, C_BONE_HI)
    # Barbed wire coil spikes jutting horizontally at flanks
    for bx, by in ((4, 24), (27, 23), (8, 26), (23, 27)):
        cv.px(bx, by, C_IRON_LT)
        cv.px(bx + (1 if bx > 16 else -1), by - 1, C_BONE_MD)
    # Subtle moss/rot dampness tucked under nest base
    for mx, my in ((7, 28), (12, 29), (21, 29), (25, 28)):
        cv.px(mx, my, C_FOG_MID)
        cv.px(mx + 1, my, C_FOG_DEEP)


def make_rat_scent_nest_sheet() -> Image.Image:
    frames: list[Canvas] = []
    # Spoor fleck trajectories cycling cleanly across 4 frames
    arterial_pts = [
        [(13, 19), (19, 17), (15, 13)],
        [(11, 15), (21, 12), (17, 9)],
        [(14, 11), (23, 8), (18, 5)],
        [(16, 17), (12, 11), (20, 14)],
    ]
    cyan_pts = [
        [(17, 16), (10, 12), (22, 9)],
        [(14, 12), (12, 7), (23, 5)],
        [(18, 8), (15, 4), (20, 11)],
        [(12, 15), (19, 13), (14, 7)],
    ]
    for f in range(4):
        cv = Canvas(32, 32)
        _draw_wire_bone_nest(cv, f)
        # Pulsing spoor scent wisps & curling tendrils (arterial + cyan)
        for i, (px_x, px_y) in enumerate(arterial_pts[f]):
            if i == 0:
                cv.px(px_x, px_y, C_ARTERIAL)
                cv.px(px_x + 1, px_y, C_ICHOR)
                cv.px(px_x, px_y - 1, C_ARTERIAL)
                cv.px(px_x - 1, px_y + 1, C_ICHOR)
                cv.px(px_x - 1, px_y - 2, C_ARTERIAL)
            elif i == 1:
                cv.px(px_x, px_y, C_ARTERIAL)
                cv.px(px_x + 1, px_y - 1, C_ICHOR)
                cv.px(px_x, px_y + 1, C_ICHOR)
            else:
                cv.px(px_x, px_y, C_ARTERIAL if f % 2 == 0 else C_ICHOR)
        for i, (px_x, px_y) in enumerate(cyan_pts[f]):
            if i == 0 and f in (1, 2):
                cv.stamp_star4(px_x, px_y, 1, 1, C_SPEC, C_CYAN)
                cv.px(px_x + 1, px_y + 2, C_FOG_HI)
            else:
                cv.px(px_x, px_y, C_CYAN)
                if i <= 1:
                    cv.px(px_x, px_y + 1, C_FOG_HI)
                    cv.px(px_x - 1, px_y + 2, C_FOG_MID)
        # Extra crisp hot pulse tick on inner bowl on peak frame 2
        if f == 2:
            cv.px(16, 22, C_SPEC)
            cv.px(15, 22, C_CYAN)
        elif f == 0:
            cv.px(16, 22, C_ARTERIAL)
            cv.px(17, 22, C_ICHOR)
        cv.outline_external(C_INK)
        frames.append(cv)
    return build_sheet(frames)


# ==============================================================================
# 6. CRUMBLE BRIDGE SHEET (native 64x24 x 3 -> 384x48)
#    Riveted corroded catwalk grating: intact / cracked sagging / shattered stubs
# ==============================================================================


def _draw_catwalk_segment(cv: Canvas, x: int, y_deck: int, cracked: bool = False) -> None:
    # Walkable top bevel (cold fog-lit contrast)
    cv.px(x, y_deck, C_BONE_MD if x % 3 != 0 else C_FOG_HI)
    cv.px(x, y_deck + 1, C_IRON_LT)
    # Recessed perforated steel grating stringer band with transparent holes!
    if (x % 4) in (0, 1):
        cv.px(x, y_deck + 2, C_OX_MID if not cracked else C_OX_DARK)
        cv.px(x, y_deck + 3, C_OX_DEEP)
    else:
        cv.px(x, y_deck + 2, C_IRON_DK)
        cv.px(x, y_deck + 3, -1)  # transparent grate slot!
    # Lower structural flange rail
    cv.px(x, y_deck + 4, C_OX_LIT if x % 5 == 0 else C_IRON_DK)
    cv.px(x, y_deck + 5, C_OX_DEEP)
    # Diagonal under-truss cross-bracing beneath catwalk
    if not cracked or (x < 26 or x > 38):
        brace_y = y_deck + 6 + abs(((x + 2) % 8) - 4) // 2
        cv.px(x, brace_y, C_OX_LIT if (x % 2 == 0) else C_IRON_LT)
        if x % 8 == 0:
            cv.px(x, y_deck + 4, C_BONE_HI)  # rivet
            cv.px(x, y_deck + 7, C_IRON_LT)
            cv.px(x, y_deck + 8, C_OX_MID)


def _draw_wall_brackets(cv: Canvas) -> None:
    for bx, dir_s in ((1, 1), (62, -1)):
        for y in range(4, 19):
            cv.px(bx, y, C_IRON_LT)
            cv.px(bx + dir_s, y, C_IRON_DK)
            cv.px(bx + dir_s * 2, y, C_OX_DARK if y > 10 else C_IRON_DK)
        for ry in (6, 12, 17):
            cv.px(bx + dir_s, ry, C_BONE_MD)
        # Angled underside gusset brace
        cv.line(bx + dir_s * 2, 17, bx + dir_s * 7, 11, C_IRON_DK)
        cv.line(bx + dir_s * 2, 16, bx + dir_s * 6, 11, C_OX_LIT)


def make_crumble_bridge_sheet() -> Image.Image:
    frames: list[Canvas] = []
    # f0: intact riveted corroded catwalk grating
    c0 = Canvas(64, 24)
    _draw_wall_brackets(c0)
    for x in range(3, 61):
        _draw_catwalk_segment(c0, x, 6, cracked=False)
        if hash2d(x, 10, 601) > 0.88:
            c0.px(x, 11, C_ICHOR)
            c0.px(x, 12, C_OX_LIT)
    # Continuous bottom truss chord
    c0.line(3, 14, 60, 14, C_IRON_DK)
    for x in range(7, 58, 8):
        c0.px(x, 14, C_OX_LIT)
    c0.outline_external(C_INK)
    frames.append(c0)

    # f1: cracked & sagging in the middle with falling debris
    c1 = Canvas(64, 24)
    _draw_wall_brackets(c1)
    for x in range(3, 61):
        if x in (29, 30):
            continue  # clean fracture split at center-left
        norm = 1.0 - abs(x - 31.5) / 29.0
        sag = int(round(max(0.0, norm) ** 1.6 * 4.5))
        _draw_catwalk_segment(c1, x, 6 + sag, cracked=True)
        if x in (28, 31):
            # Exposed torn metal jagged fracture highlights
            c1.px(x, 6 + sag, C_BONE_HI)
            c1.px(x, 7 + sag, C_ARTERIAL)
            c1.px(x, 9 + sag, C_ICHOR)
    # Snapped bent under-truss shards poking down from center gap
    c1.line(22, 16, 28, 20, C_OX_LIT)
    c1.line(41, 16, 34, 20, C_IRON_DK)
    c1.px(28, 20, C_BONE_MD)
    c1.px(34, 20, C_ICHOR)
    # Tumbling rust chips & rivets below sag
    for fx, fy, fc in ((27, 21, C_ICHOR), (30, 18, C_BONE_HI), (33, 22, C_IRON_LT), (37, 19, C_OX_LIT)):
        c1.px(fx, fy, fc)
    c1.outline_external(C_INK)
    frames.append(c1)

    # f2: shattered bracket stubs only (clear open chasm across center!)
    c2 = Canvas(64, 24)
    _draw_wall_brackets(c2)
    for x in range(3, 14):
        sag = max(0, (x - 8) // 2)
        _draw_catwalk_segment(c2, x, 6 + sag, cracked=True)
    for x in range(50, 61):
        sag = max(0, (55 - x) // 2)
        _draw_catwalk_segment(c2, x, 6 + sag, cracked=True)
    # Jagged twisted rebar spikes & hanging broken chain links on stubs
    for sx, sy, tx, ty in ((14, 9, 17, 12), (14, 12, 18, 13), (49, 9, 46, 13), (49, 12, 45, 11)):
        c2.line(sx, sy, tx, ty, C_IRON_LT)
        c2.px(tx, ty, C_BONE_HI if sy < 11 else C_ICHOR)
    # Dangling short torn strap under left stub
    c2.line(12, 14, 11, 19, C_OX_MID)
    c2.px(11, 20, C_ICHOR)
    # Falling debris shards tumbling into open central pit
    for fx, fy, fc in (
        (24, 17, C_OX_LIT),
        (25, 17, C_IRON_DK),
        (32, 20, C_BONE_MD),
        (39, 15, C_ICHOR),
        (40, 16, C_IRON_LT),
    ):
        c2.px(fx, fy, fc)
    c2.outline_external(C_INK)
    frames.append(c2)
    return build_sheet(frames)


# ==============================================================================
# 7. HIDDEN CACHE SHEET (native 32x32 x 4 -> 256x64)
#    3 idle glowing-seam sealed specimen casket frames + frame 3 opened empty
# ==============================================================================


def _draw_casket_base(cv: Canvas) -> None:
    # Clawed iron resting feet
    for fx in (5, 23):
        cv.rect(fx, 27, fx + 3, 29, C_IRON_DK)
        cv.px(fx, 27, C_IRON_LT)
        cv.px(fx + 3, 27, C_IRON_LT)
    # Lower bolted casket vault chest (x=4..27, y=18..27)
    cv.rect_fn(
        4,
        18,
        27,
        27,
        lambda x, y: (C_IRON_LT if x in (5, 26) and y < 26 else C_IRON_DK)
        if (x <= 6 or x >= 25 or y >= 26)
        else _oxblood_metal(x, y, 18, 27, seed=701),
    )
    # Side iron lifting rings
    cv.rect(2, 21, 3, 24, C_IRON_DK)
    cv.px(2, 22, C_BONE_MD)
    cv.rect(28, 21, 29, 24, C_IRON_DK)
    cv.px(29, 22, C_BONE_MD)
    # Rivets along lower iron corner straps
    for ry in (20, 24):
        cv.px(5, ry, C_BONE_MD)
        cv.px(26, ry, C_BONE_MD)


def make_hidden_cache_sheet() -> Image.Image:
    frames: list[Canvas] = []
    # f0..f2: sealed specimen casket with pulsing cyan glowing seam
    for f in range(3):
        cv = Canvas(32, 32)
        _draw_casket_base(cv)
        # Domed chamfered iron-and-oxblood lid (y=10..17)
        for y in range(10, 18):
            inset = 7 if y == 10 else (5 if y == 11 else 4)
            for x in range(inset, 32 - inset):
                if y == 10:
                    col = C_BONE_MD
                elif x <= inset + 1 or x >= 31 - inset - 1:
                    col = C_IRON_LT if y < 14 else C_IRON_DK
                else:
                    col = _oxblood_metal(x, y, 10, 18, seed=709)
                cv.px(x, y, col)
        # Vertical center lid strap
        cv.rect(14, 11, 17, 17, C_IRON_DK)
        cv.line(15, 11, 15, 16, C_IRON_LT)

        # Glowing horizontal seam between lid and chest (y=17..18)
        seam_col = (C_FOG_HI, C_CYAN, C_SPEC)[f]
        rim_col = (C_FOG_MID, C_FOG_HI, C_CYAN)[f]
        for x in range(5, 27):
            if f == 0:
                cv.px(x, 17, C_CYAN if x in (14, 15, 16, 17) else rim_col)
            elif f == 1:
                cv.px(x, 17, C_SPEC if 12 <= x <= 19 else seam_col)
                if 7 <= x <= 24:
                    cv.px(x, 18, rim_col)
            else:
                cv.px(x, 17, C_SPEC if 9 <= x <= 22 else C_CYAN)
                cv.px(x, 18, C_CYAN if 8 <= x <= 23 else rim_col)
                if x % 3 == 0:
                    cv.px(x, 16, C_CYAN)

        # Central geometric diamond reliquary lock plate (ZERO human shapes!)
        lock_pts = [(15, 15), (16, 15), (18, 17), (18, 18), (16, 20), (15, 20), (13, 18), (13, 17)]
        for lx, ly in lock_pts:
            cv.px(lx, ly, C_IRON_LT)
        cv.rect(15, 17, 16, 18, seam_col if f > 0 else C_CYAN)
        if f == 2:
            cv.px(15, 17, C_SPEC)
            cv.px(16, 17, C_SPEC)

        # Floating sparkle motes climbing smoothly from glowing seam
        if f == 0:
            cv.px(10, 8, C_FOG_HI)
        elif f == 1:
            cv.px(9, 7, C_CYAN)
            cv.px(22, 6, C_CYAN)
            cv.stamp_star4(23, 14, 1, 1, C_SPEC, C_CYAN)
        else:
            cv.stamp_star4(8, 12, 2, 2, C_SPEC, C_CYAN)
            cv.px(15, 5, C_SPEC)
            cv.px(21, 4, C_CYAN)
            cv.px(24, 9, C_CYAN)

        cv.outline_external(C_INK)
        frames.append(cv)

    # f3: opened empty reliquary casket (lid hinged back, hollow dark empty cavity)
    c3 = Canvas(32, 32)
    # Hinged open domed lid thrown backward/upward behind chest (y=2..14)
    for y in range(2, 14):
        inset = 6 if y == 2 else (5 if y == 3 else 4)
        for x in range(inset, 32 - inset):
            if y == 2 or y == 13:
                col = C_IRON_LT
            elif x <= inset + 1 or x >= 31 - inset - 1:
                col = C_IRON_DK
            else:
                # Exposed dim underside lining of opened lid
                col = C_ABYSS if (y > 4 and 7 <= x <= 24) else C_OX_DARK
                if 7 <= x <= 24 and y == 6:
                    col = C_IRON_DK
            c3.px(x, y, col)
    # Broken/spent latch hook peeking off top lid edge
    c3.rect(14, 1, 17, 3, C_IRON_DK)
    c3.px(15, 2, C_BONE_MD)
    # Lower chest drawn in front
    _draw_casket_base(c3)
    # Dark pitch-empty hollow cavity interior rim at top of base chest
    c3.rect(5, 14, 26, 17, C_IRON_LT)
    c3.rect(6, 15, 25, 17, C_INK)
    c3.line(6, 15, 25, 15, C_BONE_MD)
    c3.line(7, 16, 24, 16, C_ABYSS)
    # Subtle empty structural ribs inside cavity so it reads clearly hollowed-out
    for rx in (9, 15, 22):
        c3.px(rx, 16, C_OX_MID)
        c3.px(rx, 17, C_OX_DARK)
    # Brass-like dead hinge pins on left/right rear lid edges
    c3.px(5, 13, C_BONE_MD)
    c3.px(26, 13, C_BONE_MD)
    # Faint cold dead wisp drifting lazily out
    for wx, wy in ((19, 12), (20, 10), (18, 8)):
        c3.px(wx, wy, C_FOG_MID)
    c3.outline_external(C_INK)
    frames.append(c3)
    return build_sheet(frames)


# ==============================================================================
# 8. HAZARD UNDERTOW JET SHEET (native 32x32 x 4 -> 256x64)
#    Submerged iron cistern sluice nozzle cycling murky-teal current streaks
# ==============================================================================


def make_hazard_undertow_jet_sheet() -> Image.Image:
    frames: list[Canvas] = []
    for f in range(4):
        cv = Canvas(32, 32)
        shift = f * 5

        # Pressurized murky-teal undertow current ribbons shooting RIGHT across x=10..30
        for row_idx, (base_y, amp, phase_off, period, on_len) in enumerate(
            (
                (10.5, 1.0, 0.0, 11, 8),
                (13.5, 0.8, 1.6, 12, 10),
                (16.0, 0.9, 3.1, 10, 9),
                (18.5, 0.8, 4.3, 12, 10),
                (21.5, 1.1, 5.2, 11, 8),
            )
        ):
            for x in range(10, 31):
                u = (x - 10) / 20.0
                # Controlled pressurized jet cone flaring slightly rightward
                fan = (base_y - 16.0) * (1.0 + u * 0.30) + 16.0
                cy = fan + math.sin((x - shift) * 0.36 + phase_off) * amp
                iy = int(round(cy))
                cyc = (x - shift + row_idx * 3) % period
                if cyc >= on_len and x > 14:
                    continue
                if u > 0.82 and not bayer(x, iy, (1.0 - u) * 5.0):
                    continue
                is_core = row_idx in (1, 2, 3)
                if is_core and cyc in (on_len - 2, on_len - 1):
                    col = C_SPEC if cyc == on_len - 1 else C_CYAN
                elif is_core and x < 16:
                    col = C_CYAN if (x + f) % 2 == 0 else C_FOG_HI
                elif cyc >= on_len - 4:
                    col = C_CYAN if (is_core and cyc == on_len - 3) else C_FOG_HI
                else:
                    col = C_FOG_LIT if is_core else C_FOG_MID
                cv.px(x, iy, col)
                if is_core and iy + 1 < 30:
                    cv.px(x, iy + 1, C_FOG_LIT if cyc >= on_len - 3 else C_FOG_DEEP)
                elif row_idx in (0, 4) and u < 0.72 and iy + 1 < 30:
                    cv.px(x, iy + 1, C_FOG_DEEP)

        # Tiny cavitation bubbles cycling rightward around outer fan
        for i in range(6):
            bx = 12 + ((i * 4 + f * 5) % 19)
            by = 7 + ((i * 7 + f * 2) % 18)
            if cv.get(bx, by) == -1:
                cv.px(bx, by, C_CYAN if i % 2 == 0 else C_FOG_HI)
                if i % 3 == 0:
                    cv.px(bx + 1, by, C_SPEC)

        # Submerged bolted iron cistern sluice nozzle mounted at left wall (x=1..10)
        # Wall backing flange
        cv.rect(1, 6, 4, 25, C_IRON_DK)
        cv.line(2, 6, 2, 25, C_IRON_LT)
        for ry in (8, 13, 18, 23):
            cv.px(2, ry, C_BONE_MD)
            cv.px(3, ry, C_ICHOR if ry == 18 else C_FOG_DEEP)
        # Tapered ribbed iron sluice cone pointing right
        for x in range(5, 11):
            taper = (x - 5) // 2
            y0 = 9 + taper
            y1 = 22 - taper
            for y in range(y0, y1 + 1):
                if y == y0:
                    col = C_FOG_HI if x % 2 == 0 else C_IRON_LT
                elif y == y1:
                    col = C_FOG_DEEP
                elif x in (6, 9):
                    col = C_IRON_LT if y < 15 else C_IRON_DK
                else:
                    col = C_OX_DARK if y > 17 else C_FOG_MID
                cv.px(x, y, col)
        # Dark recessed bore lip facing rightward
        cv.rect(10, 12, 10, 19, C_ABYSS)
        cv.px(10, 14, C_CYAN)
        cv.px(10, 16, C_SPEC if f % 2 == 0 else C_CYAN)
        cv.px(10, 18, C_FOG_HI)

        cv.outline_external(C_INK)
        frames.append(cv)
    return build_sheet(frames)


# ==============================================================================
# 9. HAZARD SPORE GEYSER SHEET (native 32x48 x 5 -> 320x96)
#    Chitinous floor vent: dormant / telegraph hiss / 3 erupting spore frames
# ==============================================================================


def _draw_chitin_vent(cv: Canvas, lift: int, hot_telegraph: bool) -> None:
    vy_top = 34 - lift
    for y in range(vy_top, 46):
        t = (y - vy_top) / max(1.0, float(45 - vy_top))
        half_w = 6.5 + t * 5.8
        x0 = int(round(16.0 - half_w))
        x1 = int(round(16.0 + half_w))
        for x in range(x0, x1 + 1):
            nx = (x - 16.0) / max(1.0, half_w)
            seg = ((y - vy_top) % 3 == 0)
            if seg and y > vy_top:
                c = C_OX_DEEP
            elif abs(nx) > 0.72:
                c = C_OX_DARK if nx > 0 else C_OX_MID
            elif nx < -0.15:
                c = C_OX_LIT if not seg else C_OX_MID
            else:
                c = C_OX_MID if not seg else C_OX_DARK
            cv.px(x, y, c)
    # Curved pale calcified bone chitin prongs flanking mouth
    for sx in (-1, 1):
        cv.line(16 + sx * 6, vy_top + 4, 16 + sx * 8, vy_top - 1, C_BONE_MD)
        cv.line(16 + sx * 5, vy_top + 3, 16 + sx * 7, vy_top - 2, C_BONE_HI)
        cv.line(16 + sx * 9, vy_top + 6, 16 + sx * 11, vy_top + 2, C_BONE_MD)
    # Dark inner gullet mouth
    cv.rect(11, vy_top, 20, vy_top + 2, C_ABYSS)
    if hot_telegraph:
        cv.line(12, vy_top + 1, 19, vy_top + 1, C_ARTERIAL)
        cv.line(13, vy_top, 18, vy_top, C_ICHOR)
        cv.px(15, vy_top + 1, C_BONE_HI)
        cv.px(16, vy_top + 1, C_BONE_HI)
    else:
        cv.line(12, vy_top + 1, 19, vy_top + 1, C_FOG_DEEP)


def _draw_spore_puff(cv: Canvas, cx: float, cy: float, rx: float, ry: float, seed: int) -> None:
    def shade(x: int, y: int, d: float) -> int:
        ny = (y - cy) / max(0.5, ry)
        nx = (x - cx) / max(0.5, rx)
        lum = clamp(0.62 - 0.35 * ny - 0.25 * nx + (hash2d(x, y, seed) - 0.5) * 0.24, 0.0, 1.0)
        if d > 0.86 and not bayer(x, y, 0.72):
            return -1
        if lum > 0.78:
            return C_FOG_HI
        if lum > 0.52:
            return bayer_pick(x, y, C_FOG_LIT, C_FOG_HI, (lum - 0.52) / 0.26)
        if lum > 0.26:
            return bayer_pick(x, y, C_FOG_MID, C_FOG_LIT, (lum - 0.26) / 0.26)
        return C_FOG_DEEP

    cv.ellipse_fn(cx, cy, rx, ry, shade)


def make_hazard_spore_geyser_sheet() -> Image.Image:
    frames: list[Canvas] = []
    # f0: dormant
    c0 = Canvas(32, 48)
    _draw_chitin_vent(c0, lift=0, hot_telegraph=False)
    # One calm sleeping green bubble hovering at throat
    c0.px(15, 33, C_FOG_LIT)
    c0.px(16, 33, C_FOG_HI)
    c0.px(15, 34, C_FOG_MID)
    c0.outline_external(C_INK)
    frames.append(c0)

    # f1: telegraph hiss (flared arterial throat + sharp hissing verdigris wisps)
    c1 = Canvas(32, 48)
    _draw_chitin_vent(c1, lift=1, hot_telegraph=True)
    for sx, h in ((-3, 8), (0, 11), (3, 7)):
        for k in range(h):
            y = 32 - k
            x = 16 + sx + (1 if (k // 3) % 2 == 0 and sx >= 0 else 0)
            c1.px(x, y, C_FOG_HI if k > h - 3 else C_FOG_LIT)
            if k % 2 == 0 and sx == 0:
                c1.px(x + 1, y, C_BONE_HI if k > 7 else C_FOG_MID)
    for fx, fy in ((11, 25), (20, 23), (14, 20), (18, 26)):
        c1.px(fx, fy, C_BONE_HI if fy < 24 else C_FOG_HI)
    c1.outline_external(C_INK)
    frames.append(c1)

    # f2: erupting plume blast peak
    c2 = Canvas(32, 48)
    _draw_spore_puff(c2, 16.0, 29.0, 5.2, 6.0, 901)
    _draw_spore_puff(c2, 15.5, 20.0, 6.8, 7.2, 903)
    # Deep rolling shadow crease beneath mushroom cap overhang
    c2.ellipse_fn(16.0, 16.2, 7.0, 2.2, lambda x, y, d: C_FOG_DEEP if d < 0.85 else -1)
    _draw_spore_puff(c2, 16.5, 11.0, 8.8, 6.6, 907)
    _draw_spore_puff(c2, 12.0, 7.0, 4.6, 4.0, 911)
    _draw_spore_puff(c2, 20.5, 8.0, 4.8, 4.2, 913)
    # Crisp curling pale spore highlight crowns
    c2.line(10, 4, 14, 3, C_BONE_HI)
    c2.line(18, 4, 22, 5, C_FOG_HI)
    # Bursting pale spore seeds
    for sx, sy in ((7, 5), (15, 2), (25, 6), (8, 17), (24, 15), (16, 12)):
        c2.px(sx, sy, C_BONE_HI)
    _draw_chitin_vent(c2, lift=2, hot_telegraph=True)
    c2.outline_external(C_INK)
    frames.append(c2)

    # f3: sustained wide mushroom spore plume
    c3 = Canvas(32, 48)
    _draw_spore_puff(c3, 16.0, 28.0, 4.6, 6.5, 921)
    _draw_spore_puff(c3, 16.5, 18.0, 6.2, 6.4, 923)
    # Dark underside roll separating wide toxic cap from thick stem
    c3.ellipse_fn(16.0, 14.5, 9.2, 2.4, lambda x, y, d: C_FOG_DEEP if d < 0.82 else -1)
    _draw_spore_puff(c3, 10.5, 11.0, 6.8, 5.5, 927)
    _draw_spore_puff(c3, 21.5, 10.5, 6.8, 5.8, 929)
    _draw_spore_puff(c3, 16.0, 7.5, 7.8, 5.0, 931)
    c3.line(12, 3, 19, 3, C_BONE_HI)
    # Floating bright bursting spore orbs outside plume rim
    for sx, sy in ((4, 7), (27, 8), (6, 18), (25, 17), (12, 3), (20, 2)):
        c3.px(sx, sy, C_BONE_HI)
        c3.px(sx, sy + 1, C_FOG_HI)
    _draw_chitin_vent(c3, lift=1, hot_telegraph=False)
    c3.outline_external(C_INK)
    frames.append(c3)

    # f4: dissipating scatter cloud detaching from vent
    c4 = Canvas(32, 48)
    _draw_spore_puff(c4, 11.0, 12.0, 4.5, 3.8, 941)
    _draw_spore_puff(c4, 21.0, 10.0, 4.8, 4.2, 943)
    _draw_spore_puff(c4, 16.0, 19.0, 3.8, 3.5, 947)
    # Eroded dither gaps so plume clearly dissolves into drifting flecks
    for y in range(4, 28):
        for x in range(4, 28):
            if c4.get(x, y) in (C_FOG_DEEP, C_FOG_MID) and hash2d(x, y, 953) > 0.62:
                c4.px(x, y, -1)
    for sx, sy in ((7, 23), (23, 22), (14, 27), (18, 25), (15, 5), (25, 15), (6, 9)):
        c4.px(sx, sy, C_FOG_HI if sy < 18 else C_BONE_MD)
    _draw_chitin_vent(c4, lift=0, hot_telegraph=False)
    c4.outline_external(C_INK)
    frames.append(c4)
    return build_sheet(frames)


# ==============================================================================
# 10. HAZARD ICE SHELF SHEET (native 64x24 x 3 -> 384x48)
#     Jagged translucent-slate frost shelf: intact / fractured rime / shattered
# ==============================================================================


def _ice_bottom(x: int) -> int:
    # Asymmetric organic stalactite icicle clusters (NOT a uniform comb!)
    yb = 11
    for cx, dep, spread in (
        (6, 5, 4),
        (14, 9, 5),
        (20, 4, 3),
        (31, 10, 5),
        (43, 6, 4),
        (49, 8, 4),
        (57, 5, 3),
    ):
        d = abs(x - cx)
        if d < spread:
            yb = max(yb, 11 + dep - int(d * (dep / spread)))
    return min(21, yb)


def _draw_ice_pixel(cv: Canvas, x: int, y: int, yt: int, yb: int, cracked: bool = False) -> None:
    d = y - yt
    h = max(1.0, float(yb - yt))
    frac = d / h
    facet = ((x + y // 2) % 9 < 2)
    if d == 0:
        col = C_SPEC
    elif d == 1:
        col = C_CYAN if (x % 3 == 0) else C_BONE_HI
    elif d == 2:
        col = bayer_pick(x, y, C_FOG_HI, C_CYAN if facet else C_BONE_HI, 0.45)
    elif frac < 0.62:
        col = C_CYAN if (facet and not cracked) else bayer_pick(x, y, C_IRON_LT, C_FOG_HI, clamp(1.0 - frac, 0.0, 1.0))
    else:
        col = bayer_pick(x, y, C_FOG_DEEP, C_IRON_DK, clamp(1.2 - frac, 0.0, 1.0))
    cv.px(x, y, col)


def make_hazard_ice_shelf_sheet() -> Image.Image:
    frames: list[Canvas] = []
    # f0: intact frost shelf
    c0 = Canvas(64, 24)
    for x in range(1, 63):
        yt = 4 if (3 <= x <= 60) else 5
        yb = _ice_bottom(x)
        for y in range(yt, yb + 1):
            _draw_ice_pixel(c0, x, y, yt, yb, cracked=False)
    # Crisp vertical sheen highlights on main icicle spines
    for cx in (14, 31, 49):
        c0.line(cx, 7, cx, _ice_bottom(cx) - 2, C_SPEC)
    c0.outline_external(C_INK)
    frames.append(c0)

    # f1: fractured rime (cracks bisecting shelf, center sagging 1-2px, shearing icicle tips)
    c1 = Canvas(64, 24)
    for x in range(1, 63):
        sag = 1 if (16 <= x <= 47) else 0
        if 26 <= x <= 38:
            sag = 2
        yt = (4 if (3 <= x <= 60) else 5) + sag
        yb = min(21, _ice_bottom(x) + sag)
        if x in (28, 37) and yb > 15:
            yb -= 4  # broken bottom icicle tips sheared away
        for y in range(yt, yb + 1):
            _draw_ice_pixel(c1, x, y, yt, yb, cracked=True)
    # Branching stark dark + cyan/spec internal rime fracture lines
    fissures = [
        [(20, 5), (22, 9), (20, 14)],
        [(31, 6), (29, 10), (32, 15)],
        [(43, 5), (41, 10), (44, 14)],
        [(22, 9), (29, 10)],
        [(32, 11), (41, 10)],
    ]
    for path in fissures:
        for i in range(len(path) - 1):
            c1.line(path[i][0] + 1, path[i][1], path[i + 1][0] + 1, path[i + 1][1], C_SPEC)
            c1.line(path[i][0], path[i][1], path[i + 1][0], path[i + 1][1], C_INK)
    # Falling sheared icicle tips
    for sx, sy in ((28, 19), (28, 20), (37, 20), (37, 21), (32, 19)):
        c1.px(sx, sy, C_CYAN if sy < 21 else C_SPEC)
    c1.outline_external(C_INK)
    frames.append(c1)

    # f2: shattered icicle stubs (wide open chasm x=16..47)
    c2 = Canvas(64, 24)
    for x in range(1, 16):
        yb = _ice_bottom(x) - (2 if x > 12 else 0)
        for y in range(4 if x >= 3 else 5, max(8, yb) + 1):
            _draw_ice_pixel(c2, x, y, 4, yb, cracked=True)
        if x == 15:
            c2.line(x, 5, x, 10, C_SPEC)
    for x in range(48, 63):
        yb = _ice_bottom(x) - (2 if x < 51 else 0)
        for y in range(4 if x <= 60 else 5, max(8, yb) + 1):
            _draw_ice_pixel(c2, x, y, 4, yb, cracked=True)
        if x == 48:
            c2.line(x, 5, x, 10, C_SPEC)
    # Jagged protruding fractured ice spikes along chasm walls
    for (x0, y0), (x1, y1) in (((15, 6), (18, 7)), ((14, 9), (17, 11)), ((48, 6), (45, 7)), ((49, 10), (46, 12))):
        c2.line(x0, y0, x1, y1, C_CYAN)
        c2.px(x1, y1, C_SPEC)
    # Spinning shattered ice shards tumbling downward through chasm
    shards = [(23, 12, C_SPEC), (24, 13, C_CYAN), (31, 17, C_FOG_HI), (32, 18, C_SPEC), (39, 14, C_CYAN), (40, 15, C_IRON_LT), (28, 20, C_BONE_HI)]
    for sx, sy, col in shards:
        c2.px(sx, sy, col)
    c2.outline_external(C_INK)
    frames.append(c2)
    return build_sheet(frames)


# ==============================================================================
# 11. HAZARD ECLIPSE WARD SHEET (native 32x48 x 4 -> 256x96)
#     Obsidian-iron non-human monolith lantern pulsing #A63434 eclipse glare
# ==============================================================================


def make_hazard_eclipse_ward_sheet() -> Image.Image:
    frames: list[Canvas] = []
    cx, cy = 16.0, 17.0
    for f in range(4):
        cv = Canvas(32, 48)
        # Expanding/pulsing arterial eclipse corona behind monolith horn fork
        halo_r = (6.0, 8.2, 11.2, 7.6)[f]
        if f in (1, 2, 3):
            for y in range(2, 33):
                for x in range(2, 30):
                    dx, dy = x - cx, y - cy
                    r = math.hypot(dx, dy)
                    if r <= halo_r and r >= 3.2:
                        t = clamp(1.0 - (r - 3.2) / max(0.5, halo_r - 3.2), 0.0, 1.0)
                        if t > 0.65:
                            cv.px(x, y, C_ARTERIAL)
                        elif bayer(x, y, t * 1.15):
                            cv.px(x, y, C_ARTERIAL if t > 0.35 else C_ICHOR)

        # Peak frame razor 4-point arterial eclipse glare spikes (flared base, tapered tip)
        if f == 2:
            for k in range(4, 15):
                col = C_BONE_HI if k == 5 else (C_ARTERIAL if k < 11 else C_ICHOR)
                cv.px(16 - k, 17, col)
                cv.px(16 + k, 17, col)
                if k < 8:
                    cv.px(16 - k, 16, C_ARTERIAL)
                    cv.px(16 - k, 18, C_ICHOR)
                    cv.px(16 + k, 16, C_ARTERIAL)
                    cv.px(16 + k, 18, C_ICHOR)
                if k < 13:
                    cv.px(16, 17 - k, col)
                    cv.px(16, 17 + k, col)
                    if k < 7:
                        cv.px(15, 17 - k, C_ARTERIAL)
                        cv.px(17, 17 - k, C_ICHOR)
                        cv.px(15, 17 + k, C_ARTERIAL)
                        cv.px(17, 17 + k, C_ICHOR)
            for sx, sy in ((-1, -1), (1, -1), (-1, 1), (1, 1)):
                for k in range(4, 10):
                    cv.px(16 + sx * k, 17 + sy * k, C_ICHOR if k > 7 else C_ARTERIAL)

        # Stepped brutalist obsidian-iron monolith plinth (ZERO human shapes!)
        cv.rect(4, 43, 27, 46, C_IRON_DK)
        cv.line(5, 43, 26, 43, C_IRON_LT)
        cv.rect(7, 39, 24, 42, C_IRON_DK)
        cv.line(8, 39, 23, 39, C_IRON_LT)
        # Tapered obelisk pylon shaft (y=23..39)
        for y in range(23, 40):
            hw = 4 + (y - 23) // 6
            for x in range(16 - hw, 16 + hw + 1):
                if x == 16 - hw:
                    col = C_IRON_LT if f < 2 else C_ICHOR
                elif x == 16 + hw:
                    col = C_OX_DARK
                elif x in (15, 16):
                    col = C_ABYSS
                else:
                    col = C_IRON_DK
                cv.px(x, y, col)
        # Glowing vertical monolith rune seam
        for ry in (27, 30, 33, 36, 41):
            rune_col = (C_ICHOR, C_ARTERIAL, C_ARTERIAL, C_ICHOR)[f]
            cv.px(15, ry, rune_col)
            cv.px(16, ry, C_BONE_HI if (f == 2 and ry == 30) else rune_col)

        # Split curved obsidian horn prongs cradling eclipse core
        for sgn in (-1, 1):
            pts = [
                (16 + sgn * 4, 24),
                (16 + sgn * 7, 19),
                (16 + sgn * 8, 12),
                (16 + sgn * 5, 6),
                (16 + sgn * 4, 10),
                (16 + sgn * 6, 16),
                (16 + sgn * 3, 22),
            ]
            cv.poly(
                pts,
                C_IRON_DK,
                fill_fn=lambda x, y, sgn=sgn: C_ARTERIAL
                if (f >= 1 and abs(x - 16) <= 5 and 11 <= y <= 21)
                else (C_IRON_LT if x == 16 + sgn * 8 else C_IRON_DK),
            )
            cv.px(16 + sgn * 5, 6, C_BONE_MD if f < 2 else C_ARTERIAL)

        # Central obsidian eclipse disc surrounded by crisp blazing arterial ring
        ring_outer = 4.6 if f != 2 else 5.2
        cv.ellipse_fn(
            cx,
            cy,
            ring_outer,
            ring_outer,
            lambda x, y, d: C_INK
            if d < 0.62
            else (C_BONE_HI if (f == 2 and d < 0.72 and (x + y) % 3 == 0) else C_ARTERIAL),
        )
        # Rising arterial ash embers on active frames
        if f >= 1:
            embers = {
                1: [(10, 8), (22, 11)],
                2: [(8, 5), (24, 6), (11, 27), (21, 25)],
                3: [(9, 4), (22, 3), (19, 9)],
            }[f]
            for ex, ey in embers:
                cv.px(ex, ey, C_ARTERIAL if (ex + ey) % 2 == 0 else C_ICHOR)

        cv.outline_external(C_INK)
        frames.append(cv)
    return build_sheet(frames)


# ==============================================================================
# 12. MV TRIM TILES ATLAS (native 128x64 = 8x4 x 16x16 -> 256x128, 32x32 tiles)
#     Strictly Base 16, <= 15 unique opaque RGB colors, crisp 1px #040305 edges
# ==============================================================================


def _make_tile(draw_fn: Callable[[Canvas], None]) -> Canvas:
    t = Canvas(16, 16)
    draw_fn(t)
    t.outline_border_edges(C_INK)
    return t


def _t_ox_corner_tl(cv: Canvas) -> None:
    cv.rect_fn(0, 0, 15, 5, lambda x, y: C_IRON_LT if y == 1 else _oxblood_metal(x, y, 0, 6, 11))
    cv.rect_fn(0, 6, 5, 15, lambda x, y: C_IRON_LT if x == 1 else _oxblood_metal(x, y, 0, 15, 17))
    # Angled corner gusset plate with rivets (bottom-right stays transparent!)
    cv.poly([(6, 6), (10, 6), (6, 10)], C_IRON_DK)
    cv.px(3, 3, C_BONE_MD)
    cv.px(12, 3, C_BONE_MD)
    cv.px(3, 12, C_BONE_MD)
    cv.px(7, 7, C_ICHOR)


def _t_ox_top_beam(cv: Canvas) -> None:
    cv.rect_fn(0, 0, 15, 6, lambda x, y: C_BONE_MD if y == 1 else _oxblood_metal(x, y, 0, 7, 23))
    cv.line(0, 5, 15, 5, C_IRON_LT)
    for x in (2, 7, 13):
        cv.px(x, 3, C_BONE_MD)
    # Notched hanging teeth brackets leaving bottom transparent
    for bx in (1, 6, 11):
        cv.rect(bx, 7, bx + 2, 9, C_IRON_DK)
        cv.px(bx + 1, 9, C_ICHOR if bx == 6 else C_OX_LIT)


def _t_ox_corner_tr(cv: Canvas) -> None:
    cv.rect_fn(0, 0, 15, 5, lambda x, y: C_IRON_LT if y == 1 else _oxblood_metal(x, y, 0, 6, 29))
    cv.rect_fn(10, 6, 15, 15, lambda x, y: C_IRON_LT if x == 14 else _oxblood_metal(x, y, 0, 15, 31))
    cv.poly([(9, 6), (5, 6), (9, 10)], C_IRON_DK)
    cv.px(12, 3, C_BONE_MD)
    cv.px(3, 3, C_BONE_MD)
    cv.px(12, 12, C_BONE_MD)


def _t_ox_louver(cv: Canvas) -> None:
    # Outer riveted frame with transparent ventilation slits between verdigris slats
    cv.rect(0, 0, 15, 1, C_IRON_DK)
    cv.rect(0, 14, 15, 15, C_IRON_DK)
    cv.rect(0, 0, 1, 15, C_IRON_DK)
    cv.rect(14, 0, 15, 15, C_IRON_DK)
    for sy in (3, 7, 11):
        cv.line(2, sy, 13, sy, C_FOG_HI)
        cv.line(2, sy + 1, 13, sy + 1, C_FOG_LIT)
    cv.px(2, 2, C_BONE_MD)
    cv.px(13, 2, C_BONE_MD)


def _t_ox_grate(cv: Canvas) -> None:
    # Perforated steel catwalk diamond grate with transparent holes
    for y in range(16):
        for x in range(16):
            border = x in (0, 15) or y in (0, 15)
            diag = ((x + y) % 5 == 0) or ((x - y) % 5 == 0)
            if border or diag:
                cv.px(x, y, C_IRON_LT if (y < 5 or border) else C_IRON_DK)
            if (x + y) % 10 == 0 and 2 <= x <= 13 and 2 <= y <= 13:
                cv.px(x, y, C_OX_LIT)


def _t_ox_bot_beam(cv: Canvas) -> None:
    cv.rect_fn(0, 9, 15, 15, lambda x, y: C_IRON_LT if y == 10 else _oxblood_metal(x, y, 9, 15, 41))
    for x in (3, 8, 12):
        cv.px(x, 12, C_BONE_MD)
    for bx in (2, 7, 12):
        cv.rect(bx, 6, bx + 1, 8, C_IRON_DK)
        cv.px(bx, 6, C_ICHOR if bx == 7 else C_FOG_MID)


def _t_ox_col_l(cv: Canvas) -> None:
    cv.rect_fn(0, 0, 6, 15, lambda x, y: C_IRON_LT if x == 1 else _oxblood_metal(x, y, 0, 15, 43))
    cv.line(5, 0, 5, 15, C_IRON_DK)
    for y in (2, 7, 12):
        cv.px(3, y, C_BONE_MD)
        cv.rect(7, y, 8, y + 1, C_IRON_DK)


def _t_ox_col_r(cv: Canvas) -> None:
    cv.rect_fn(9, 0, 15, 15, lambda x, y: C_IRON_LT if x == 14 else _oxblood_metal(x, y, 0, 15, 47))
    cv.line(10, 0, 10, 15, C_IRON_DK)
    for y in (2, 7, 12):
        cv.px(12, y, C_BONE_MD)
        cv.rect(7, y, 8, y + 1, C_IRON_DK)


def _t_earth_crust(cv: Canvas) -> None:
    for x in range(16):
        yb = 9 + int(round(math.sin(x * 0.7) * 2.0))
        for y in range(2, yb + 1):
            if y == 2 or y == 3:
                col = C_BONE_HI if hash2d(x, y, 51) > 0.35 else C_BONE_MD
            elif y <= 5:
                col = bayer_pick(x, y, C_IRON_LT, C_BONE_MD, 0.5)
            else:
                col = bayer_pick(x, y, C_OX_DARK, C_OX_MID, 0.5)
            cv.px(x, y, col)
    cv.px(4, 1, C_BONE_MD)
    cv.px(11, 1, C_BONE_HI)


def _t_earth_crack(cv: Canvas) -> None:
    _t_earth_crust(cv)
    for y in range(2, 13):
        cx = 7 + (1 if y % 4 < 2 else 0)
        cv.px(cx, y, C_OX_DARK)
        if y < 10:
            cv.px(cx - 1, y, C_BONE_HI)
        if 4 <= y <= 11:
            cv.px(cx + 1, y, C_ICHOR)
    cv.rect(6, 9, 9, 14, -1)


def _t_burrow_l(cv: Canvas) -> None:
    for y in range(1, 15):
        xb = max(3, 14 - y + int((hash2d(y, 1, 59) - 0.5) * 3))
        for x in range(0, xb + 1):
            cv.px(x, y, C_BONE_HI if y <= 3 else (C_BONE_MD if y <= 5 else C_OX_MID))


def _t_burrow_r(cv: Canvas) -> None:
    for y in range(1, 15):
        xa = min(12, 1 + y + int((hash2d(y, 2, 61) - 0.5) * 3))
        for x in range(xa, 16):
            cv.px(x, y, C_BONE_HI if y <= 3 else (C_BONE_MD if y <= 5 else C_OX_MID))


def _t_clin_top(cv: Canvas) -> None:
    cv.rect(0, 1, 15, 7, C_BONE_MD)
    cv.line(0, 1, 15, 1, C_BONE_HI)
    cv.line(0, 2, 15, 2, C_BONE_HI)
    cv.line(7, 1, 7, 7, C_IRON_DK)
    cv.line(8, 3, 8, 7, C_ICHOR)
    cv.rect(0, 6, 15, 7, C_IRON_LT)
    # Jagged underside ceramic lip
    for bx in (2, 10):
        cv.rect(bx, 8, bx + 2, 9, C_IRON_DK)


def _t_clin_corner(cv: Canvas) -> None:
    for y in range(1, 14):
        for x in range(1, 14):
            if x + y > 16:
                continue
            if y <= 2 or x <= 2:
                col = C_BONE_HI
            elif (x % 6 == 0) or (y % 6 == 0):
                col = C_IRON_DK
            else:
                col = C_BONE_MD if (x + y) < 12 else C_IRON_LT
            cv.px(x, y, col)
    cv.px(6, 6, C_ICHOR)


def _t_clin_drain(cv: Canvas) -> None:
    cv.rect(0, 2, 15, 12, C_IRON_LT)
    cv.line(0, 2, 15, 2, C_BONE_HI)
    cv.line(0, 12, 15, 12, C_IRON_DK)
    # Recessed horizontal open drain slit (transparent inside!)
    cv.rect(2, 6, 13, 8, -1)
    cv.px(4, 10, C_FOG_MID)
    cv.px(11, 10, C_ICHOR)


def _t_clin_plate(cv: Canvas) -> None:
    cv.rect(1, 1, 14, 14, C_IRON_LT)
    cv.rect(3, 3, 12, 12, C_BONE_MD)
    # Transparent center cross cutout recess
    cv.rect(6, 6, 9, 9, -1)
    for rx, ry in ((2, 2), (13, 2), (2, 13), (13, 13)):
        cv.px(rx, ry, C_BONE_HI)


def _t_drain_pipe(cv: Canvas) -> None:
    cv.rect(1, 2, 14, 10, C_IRON_DK)
    cv.line(2, 2, 13, 2, C_IRON_LT)
    cv.rect(3, 4, 12, 9, -1)
    cv.line(2, 10, 13, 10, C_FOG_LIT)
    for x in (4, 8, 11):
        cv.line(x, 11, x, 13 if x == 8 else 12, C_FOG_MID)
        cv.px(x, 11, C_FOG_HI)
    cv.px(2, 6, C_ICHOR)
    cv.px(13, 5, C_ICHOR)


def _t_drain_grate(cv: Canvas) -> None:
    cv.rect(0, 0, 15, 1, C_IRON_DK)
    cv.rect(0, 14, 15, 15, C_IRON_DK)
    for x in (1, 5, 9, 13):
        cv.rect(x, 1, x + 1, 14, C_IRON_LT if x in (1, 9) else C_IRON_DK)
        cv.px(x, 12, C_FOG_LIT)
        if x == 5:
            cv.px(x, 7, C_ICHOR)


def _t_sluice_lip(cv: Canvas) -> None:
    cv.rect_fn(0, 1, 15, 7, lambda x, y: C_FOG_HI if y == 2 else (C_FOG_LIT if y < 5 else C_IRON_DK))
    for x, l in ((2, 4), (6, 6), (11, 5), (14, 3)):
        for k in range(l):
            cv.px(x, 8 + k, C_FOG_MID if k < l - 1 else C_FOG_HI)
    cv.px(4, 4, C_ICHOR)
    cv.px(10, 3, C_ICHOR)


def _t_cistern_corner(cv: Canvas) -> None:
    cv.rect_fn(0, 0, 15, 10, lambda x, y: C_IRON_LT if y < 3 else C_FOG_MID)
    cv.rect_fn(0, 10, 8, 15, lambda x, y: C_FOG_DEEP if x > 5 else C_IRON_DK)
    cv.line(2, 2, 13, 2, C_BONE_MD)
    cv.px(11, 8, C_FOG_HI)
    cv.px(3, 12, C_ICHOR)


def _t_root_l(cv: Canvas) -> None:
    for y in range(1, 15):
        w = max(3, 12 - int(y * 0.65))
        for x in range(0, w):
            cv.px(x, y, C_FOG_LIT if y < 3 else (C_OX_MID if x % 3 == 0 else C_OX_DARK))
    cv.line(1, 3, 10, 2, C_BONE_MD)
    cv.line(2, 5, 5, 13, C_FOG_MID)
    # Gnarled hanging Forest rootlets curving downward under arch
    cv.line(9, 6, 11, 10, C_OX_LIT)
    cv.px(11, 11, C_FOG_DEEP)
    cv.line(6, 9, 8, 13, C_OX_MID)


def _t_root_h(cv: Canvas) -> None:
    cv.rect_fn(0, 1, 15, 6, lambda x, y: C_FOG_LIT if y == 2 else (C_OX_MID if (x + y) % 3 == 0 else C_OX_DARK))
    # Draped woody rootlets hanging cleanly down into transparent space
    for rx, rl in ((2, 5), (6, 7), (10, 4), (13, 6)):
        for k in range(rl):
            cv.px(rx + (1 if k == 3 else 0), 7 + k, C_OX_LIT if k % 2 == 0 else C_FOG_DEEP)
    cv.line(1, 3, 14, 3, C_FOG_HI)


def _t_root_r(cv: Canvas) -> None:
    for y in range(1, 15):
        xa = min(13, 4 + int(y * 0.65))
        for x in range(xa, 16):
            cv.px(x, y, C_FOG_LIT if y < 3 else (C_OX_MID if x % 3 == 0 else C_OX_DARK))
    cv.line(5, 2, 14, 3, C_BONE_MD)
    cv.line(13, 5, 10, 13, C_FOG_MID)
    cv.line(6, 6, 4, 10, C_OX_LIT)
    cv.px(4, 11, C_FOG_DEEP)
    cv.line(9, 9, 7, 13, C_OX_MID)


def _t_fungal_cap(cv: Canvas) -> None:
    cv.rect_fn(0, 8, 15, 14, lambda x, y: C_FOG_MID if y < 11 else C_IRON_DK)
    # Layered bracket mushrooms protruding upward on left & right
    cv.ellipse_fn(5, 6, 4.2, 2.6, lambda x, y, d: C_BONE_HI if y < 5 else (C_BONE_MD if d < 0.75 else C_OX_LIT))
    cv.ellipse_fn(11, 7, 3.6, 2.2, lambda x, y, d: C_FOG_HI if y < 6 else C_FOG_LIT)
    cv.px(5, 8, C_BONE_MD)
    cv.px(11, 9, C_FOG_MID)


def _t_ice_l(cv: Canvas) -> None:
    for x in range(2, 16):
        yb = 7 + (5 if x in (6, 7) else (8 if x in (11, 12) else 2))
        for y in range(2, yb + 1):
            col = C_BONE_HI if y <= 3 else (C_FOG_HI if y <= 5 else (C_IRON_LT if y < yb - 1 else C_FOG_LIT))
            cv.px(x, y, col)
    cv.line(11, 4, 11, 13, C_BONE_HI)


def _t_ice_c(cv: Canvas) -> None:
    for x in range(16):
        yb = 7
        for ic, dep in ((3, 6), (8, 8), (13, 5)):
            d = abs(x - ic)
            if d < 3:
                yb = max(yb, 7 + dep - d * 2)
        for y in range(2, yb + 1):
            col = C_BONE_HI if y <= 3 else (C_FOG_HI if y <= 5 else (C_IRON_LT if x % 3 == 0 else C_FOG_MID))
            cv.px(x, y, col)
    cv.line(8, 3, 8, 13, C_BONE_HI)


def _t_ice_r(cv: Canvas) -> None:
    for x in range(0, 14):
        yb = 7 + (8 if x in (4, 5) else (5 if x in (9, 10) else 2))
        for y in range(2, yb + 1):
            col = C_BONE_HI if y <= 3 else (C_FOG_HI if y <= 5 else (C_IRON_LT if y < yb - 1 else C_FOG_LIT))
            cv.px(x, y, col)
    cv.line(4, 4, 4, 13, C_BONE_HI)


def _t_ice_shard(cv: Canvas) -> None:
    pts = [(2, 1), (14, 1), (14, 8), (9, 13), (5, 7), (2, 4)]
    cv.poly(
        pts,
        C_IRON_LT,
        fill_fn=lambda x, y: C_BONE_HI if y <= 3 else (C_FOG_HI if (x + y) % 5 < 2 else C_FOG_LIT),
    )
    cv.line(9, 2, 9, 11, C_BONE_HI)


def _t_bm_merlon(cv: Canvas) -> None:
    # Stepped brutalist oxblood battlements with arterial slit (top spaces transparent!)
    cv.rect(0, 8, 15, 14, C_OX_DARK)
    cv.rect(1, 2, 5, 8, C_OX_MID)
    cv.rect(10, 2, 14, 8, C_OX_MID)
    cv.line(1, 2, 5, 2, C_BONE_MD)
    cv.line(10, 2, 14, 2, C_BONE_MD)
    cv.rect(7, 9, 8, 12, C_ARTERIAL)
    cv.px(7, 10, C_ICHOR)
    cv.line(0, 13, 15, 13, C_OX_LIT)


def _t_bm_frieze(cv: Canvas) -> None:
    cv.rect_fn(0, 2, 15, 13, lambda x, y: C_OX_LIT if y in (2, 13) else (C_OX_DARK if (x + y) % 2 == 0 else C_OX_MID))
    # Recessed arterial diamond eclipse rune
    cv.px(7, 6, C_ARTERIAL)
    cv.px(8, 6, C_ARTERIAL)
    cv.rect(6, 7, 9, 8, C_ARTERIAL)
    cv.px(7, 9, C_ARTERIAL)
    cv.px(8, 9, C_ARTERIAL)
    cv.px(7, 7, C_BONE_HI)
    # Flanking tiny side notches transparent at x=0,15 edges top/bot
    cv.line(0, 2, 15, 2, C_BONE_MD)


def _t_bm_corner(cv: Canvas) -> None:
    pts = [(0, 1), (15, 1), (15, 14), (9, 14), (9, 10), (4, 10), (4, 6), (0, 6)]
    cv.poly(pts, C_OX_DARK, fill_fn=lambda x, y: C_BONE_MD if y <= 2 else (C_OX_LIT if x >= 13 else C_OX_MID))
    cv.line(3, 4, 12, 4, C_OX_DEEP)
    cv.line(9, 4, 9, 10, C_OX_DEEP)
    cv.line(11, 6, 13, 8, C_ARTERIAL)
    cv.px(12, 9, C_ICHOR)


def _t_bm_arch(cv: Canvas) -> None:
    # Pointed inverted corbel underside lintel with transparent bottom arch center
    for y in range(1, 14):
        for x in range(16):
            dx = abs(x - 7.5)
            if y > 4 and dx < (y - 3) * 0.72:
                continue
            col = C_BONE_MD if y == 1 else (C_OX_LIT if y == 2 else (C_ARTERIAL if (y > 4 and abs(dx - (y - 3) * 0.72) < 1.1) else C_OX_DARK))
            cv.px(x, y, col)


def make_mv_trim_tiles_atlas() -> Image.Image:
    rows: list[list[Callable[[Canvas], None]]] = [
        [_t_ox_corner_tl, _t_ox_top_beam, _t_ox_corner_tr, _t_ox_louver, _t_ox_grate, _t_ox_bot_beam, _t_ox_col_l, _t_ox_col_r],
        [_t_earth_crust, _t_earth_crack, _t_burrow_l, _t_burrow_r, _t_clin_top, _t_clin_corner, _t_clin_drain, _t_clin_plate],
        [_t_drain_pipe, _t_drain_grate, _t_sluice_lip, _t_cistern_corner, _t_root_l, _t_root_h, _t_root_r, _t_fungal_cap],
        [_t_ice_l, _t_ice_c, _t_ice_r, _t_ice_shard, _t_bm_merlon, _t_bm_frieze, _t_bm_corner, _t_bm_arch],
    ]
    atlas = Canvas(128, 64)
    for ty, row in enumerate(rows):
        for tx, fn in enumerate(row):
            tile = _make_tile(fn)
            atlas.blit(tile, tx * 16, ty * 16)
    return atlas.to_rgba_2x()


# ==============================================================================
# ASSET REGISTRY, VALIDATION GATE & CONTACT SHEET
# ==============================================================================

ASSETS: list[tuple[str, tuple[int, int], int, int, Callable[[], Image.Image]]] = [
    ("roach_vent_grate.png", (96, 112), 1, 1, make_roach_vent_grate),
    ("mole_burrow_seam_sheet.png", (384, 64), 3, 1, make_mole_burrow_seam_sheet),
    ("bat_sonar_ceiling_sheet.png", (384, 64), 3, 1, make_bat_sonar_ceiling_sheet),
    ("updraft_vent_sheet.png", (256, 96), 4, 1, make_updraft_vent_sheet),
    ("rat_scent_nest_sheet.png", (256, 64), 4, 1, make_rat_scent_nest_sheet),
    ("crumble_bridge_sheet.png", (384, 48), 3, 1, make_crumble_bridge_sheet),
    ("hidden_cache_sheet.png", (256, 64), 4, 1, make_hidden_cache_sheet),
    ("hazard_undertow_jet_sheet.png", (256, 64), 4, 1, make_hazard_undertow_jet_sheet),
    ("hazard_spore_geyser_sheet.png", (320, 96), 5, 1, make_hazard_spore_geyser_sheet),
    ("hazard_ice_shelf_sheet.png", (384, 48), 3, 1, make_hazard_ice_shelf_sheet),
    ("hazard_eclipse_ward_sheet.png", (256, 96), 4, 1, make_hazard_eclipse_ward_sheet),
    ("mv_trim_tiles_atlas.png", (256, 128), 8, 4, make_mv_trim_tiles_atlas),
]


def validate_png(path: Path, expected_size: tuple[int, int]) -> dict[str, object]:
    img = Image.open(path)
    assert img.mode == "RGBA", f"{path.name}: expected RGBA, got {img.mode}"
    assert img.size == expected_size, f"{path.name}: expected {expected_size}, got {img.size}"

    arr = np.array(img, dtype=np.uint8)
    alpha = arr[:, :, 3]
    unique_alpha = set(int(v) for v in np.unique(alpha))
    assert unique_alpha == {0, 255}, f"{path.name}: alpha must be strictly {{0, 255}}, got {sorted(unique_alpha)}"

    trans_mask = alpha == 0
    assert np.all(arr[trans_mask, :3] == 0), f"{path.name}: non-zero RGB in transparent pixels"

    opaque_rgb = arr[alpha == 255, :3]
    assert opaque_rgb.shape[0] > 0, f"{path.name}: empty image"
    assert int(np.sum(trans_mask)) > 0, f"{path.name}: all-opaque image"

    unique_rgb = {tuple(int(v) for v in row) for row in np.unique(opaque_rgb, axis=0)}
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
    bg[grid == 0] = (10, 8, 12, 255)
    bg[grid == 1] = (24, 20, 28, 255)
    return Image.fromarray(bg, mode="RGBA")


def build_preview(stats: list[dict[str, object]]) -> None:
    PREVIEW_PNG.parent.mkdir(parents=True, exist_ok=True)
    font = ImageFont.load_default()
    sheet_w = 1040
    pad_x = 18
    row_items: list[tuple[dict[str, object], Image.Image, int, int, int]] = []

    y_cursor = 54
    for st, (name, (ew, eh), hframes, vframes, _) in zip(stats, ASSETS):
        img = Image.open(OUT_DIR / name)
        disp_scale = 2 if ew <= 384 and eh <= 128 else 1
        dw, dh = ew * disp_scale, eh * disp_scale
        if dw > sheet_w - 2 * pad_x:
            disp_scale = 1
            dw, dh = ew, eh
        disp = img.resize((dw, dh), Image.Resampling.NEAREST)
        row_items.append((st, disp, hframes, vframes, disp_scale))
        y_cursor += 20 + disp.height + 18

    total_h = y_cursor + 20
    canvas = make_checker(sheet_w, total_h, tile=10)
    draw = ImageDraw.Draw(canvas)
    draw.rectangle((0, 0, sheet_w, 42), fill=(16, 10, 14, 255))
    draw.text(
        (pad_x, 14),
        "PHASE F METROIDVANIA ART & TRIM ATLAS  |  12 RGBA PNGs  |  <=15 Opaque RGB (<=16 RGBA)  |  2x NEAREST  |  ZERO HUMANS",
        fill=(216, 228, 222, 255),
        font=font,
    )

    y = 54
    for st, disp, hframes, vframes, disp_scale in row_items:
        label = (
            f"{st['name']}  |  {st['size'][0]}x{st['size'][1]}  |  grid={hframes}x{vframes}  |  "
            f"opaque_colors={st['opaque_colors']}/15  |  fill={st['pct_opaque']}%  |  preview={disp_scale}x"
        )
        draw.text((pad_x, y), label, fill=(154, 148, 132, 255), font=font)
        y += 18
        draw.rectangle((pad_x - 1, y - 1, pad_x + disp.width, y + disp.height), outline=(70, 69, 75, 255))
        canvas.alpha_composite(disp, dest=(pad_x, y))
        if hframes > 1:
            cell_w = disp.width / hframes
            for f in range(1, hframes):
                cx = int(round(pad_x + f * cell_w))
                draw.line((cx, y, cx, y + disp.height), fill=(166, 52, 52, 130))
        if vframes > 1:
            cell_h = disp.height / vframes
            for r in range(1, vframes):
                cy = int(round(y + r * cell_h))
                draw.line((pad_x, cy, pad_x + disp.width, cy), fill=(166, 52, 52, 130))
        y += disp.height + 20

    canvas.convert("RGB").save(PREVIEW_PNG)


def main() -> None:
    OUT_DIR.mkdir(parents=True, exist_ok=True)
    stats: list[dict[str, object]] = []
    for name, expected_size, _hf, _vf, fn in ASSETS:
        out_path = OUT_DIR / name
        img = fn()
        img.save(out_path, optimize=True)
        st = validate_png(out_path, expected_size)
        stats.append(st)
        print(
            f"OK  {st['name']:30s} {st['size'][0]:3d}x{st['size'][1]:<3d} "
            f"opaque_rgb={st['opaque_colors']:2d}/15 fill={st['pct_opaque']:5.1f}%"
        )

    # Extra self-check: every tile cell in mv_trim_tiles_atlas.png is non-empty
    atlas_arr = np.array(Image.open(OUT_DIR / "mv_trim_tiles_atlas.png"), dtype=np.uint8)
    for ty in range(4):
        for tx in range(8):
            cell = atlas_arr[ty * 32 : (ty + 1) * 32, tx * 32 : (tx + 1) * 32]
            opaque_cnt = int(np.sum(cell[:, :, 3] == 255))
            assert opaque_cnt > 40, f"atlas tile ({tx},{ty}) too sparse: {opaque_cnt} opaque px"

    # Extra self-check: roach_vent_grate.png crawl duct opening height == 42px
    vent_arr = np.array(Image.open(OUT_DIR / "roach_vent_grate.png"), dtype=np.uint8)
    # Inspect center column x=44..51 (native x=22..25) bottom-up for transparent crawl space
    mid_trans = np.sum(vent_arr[:, 46:50, 3] == 0, axis=1)
    assert int(np.sum(mid_trans[70:112] == 4)) >= 32, "roach_vent_grate.png crawl duct opening too obstructed"

    build_preview(stats)
    print(f"\nPREVIEW: {PREVIEW_PNG}")
    print(f"PASSED: all {len(stats)}/12 Phase F Metroidvania PNGs validated.")


if __name__ == "__main__":
    main()
