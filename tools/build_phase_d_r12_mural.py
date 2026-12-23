#!/usr/bin/env python3
"""Deterministic 16-color non-human R12 Containment Rib Arch mural generator.

Replaces the legacy 7-hooded-human mural in assets/art/ch01/murals/containment_rib_arch.png
with a 100% non-human bio-horror observation gallery authored at 480x270 native integer
pixel resolution (Bayer 4x4 ordered dithering, crisp 1px #040305 outlines, zero AA, zero
smooth gradients) and upscaled EXACTLY 2x NEAREST to 960x540 RGBA.

Socket alignment with scenes/rooms/ch01/R12.tscn (ContainmentRibArch):
- 7 WatchingEye nodes at eye_sockets = (-270 + i * 90, -102) relative to center (480, 270).
- In 960x540 output coords: (210 + i * 90, 168) for i in 0..6.
- In 480x270 native coords: (105 + i * 45, 84) for i in 0..6.
"""

from __future__ import annotations

import math
import random
from pathlib import Path
from typing import Sequence

import numpy as np
from PIL import Image, ImageDraw, ImageFont

PROJECT_ROOT = Path("/home/dharmishthantal/the-lost-husk")
OUT_PNG = PROJECT_ROOT / "assets/art/ch01/murals/containment_rib_arch.png"
PREVIEW_PNG = Path(
    "/home/dharmishthantal/.gemini/antigravity/brain/d6729936-c369-45cb-a363-c9d4b3338ca2/phase_d_r12_mural_preview.png"
)

# Native and output dimensions
NATIVE_W, NATIVE_H = 480, 270
UPSCALE = 2
OUT_W, OUT_H = NATIVE_W * UPSCALE, NATIVE_H * UPSCALE  # 960x540

# Exact 7 WatchingEye socket centers
NATIVE_SOCKETS: list[tuple[int, int]] = [(105 + i * 45, 84) for i in range(7)]
OUT_SOCKETS: list[tuple[int, int]] = [(210 + i * 90, 168) for i in range(7)]

# Observation slit bounds (native 480x270)
SLIT_X0, SLIT_X1 = 74, 406
SLIT_Y0, SLIT_Y1 = 54, 128

# Central arena opening must remain strictly transparent below y >= 136, x: 56..424
OPEN_X0, OPEN_X1 = 56, 424
OPEN_Y0 = 136

# Riveted steel mullion centers (symmetric around x=240, clearing every bay center)
MULLION_XS: list[int] = [127, 172, 217, 263, 308, 353]

# Exact Visual Bible 02 palette (16 opaque RGB colors max)
PALETTE_HEX: list[str] = [
    "#040305",  # 0 pitch void / crisp 1px outlines / ocular pit core
    "#0A080C",  # 1 abyssal shadow / deep recessed cavity
    "#140B10",  # 2 dark oxblood-plum backdrop shadow
    "#261118",  # 3 dark oxblood iron / chitin shadow
    "#381820",  # 4 mid oxblood armor / carapace
    "#4B1F27",  # 5 lit oxblood plate bevel / rib highlight
    "#17221E",  # 6 deep corpse-fog slate-teal glass
    "#22302B",  # 7 mid corpse-fog observation glass
    "#31443D",  # 8 lit corpse-fog mist / glass pool
    "#4B5A53",  # 9 pale fog glass crack / cold specular edge
    "#2C2A2E",  # 10 dark riveted steel / mullion / hose core
    "#46454B",  # 11 lit steel bevel / rivet cap / glass glint
    "#6D6A62",  # 12 calcified prehistoric bone midtone
    "#9A9484",  # 13 calcified bone ridge highlight
    "#692125",  # 14 dried oxblood / coagulated ichor seepage
    "#A63434",  # 15 restrained wet ichor edge / arterial bead
]

PALETTE_NAMES: list[str] = [
    "VOID/INK",
    "ABYSS",
    "OX_DEEP",
    "OX_DARK",
    "OX_MID",
    "OX_LIT",
    "FOG_DEEP",
    "FOG_MID",
    "FOG_LIT",
    "FOG_HI",
    "IRON_DK",
    "IRON_LT",
    "BONE_MD",
    "BONE_HI",
    "ICHOR",
    "ARTERIAL",
]


def hex_to_rgb(h: str) -> tuple[int, int, int]:
    h = h.lstrip("#")
    return (int(h[0:2], 16), int(h[2:4], 16), int(h[4:6], 16))


PALETTE_RGB: list[tuple[int, int, int]] = [hex_to_rgb(h) for h in PALETTE_HEX]
PALETTE_ARR = np.array(PALETTE_RGB, dtype=np.uint8)
PALETTE_SET = set(PALETTE_RGB)

# Color index aliases for readable drawing code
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

# Standard 4x4 ordered Bayer threshold matrix (values 0..15)
BAYER_4X4: tuple[tuple[int, ...], ...] = (
    (0, 8, 2, 10),
    (12, 4, 14, 6),
    (3, 11, 1, 9),
    (15, 7, 13, 5),
)


def bayer(x: int, y: int, t: float) -> bool:
    """Ordered 4x4 Bayer threshold test. t in [0.0, 1.0]."""
    return (BAYER_4X4[y & 3][x & 3] + 0.5) / 16.0 < t


def bayer_pick(x: int, y: int, c_lo: int, c_hi: int, t: float) -> int:
    """Pick between two discrete palette colors using Bayer 4x4 ordered dithering."""
    if t <= 0.0:
        return c_lo
    if t >= 1.0:
        return c_hi
    return c_hi if bayer(x, y, t) else c_lo


def clamp(v: float, lo: float, hi: float) -> float:
    return lo if v < lo else (hi if v > hi else v)


def smoothstep(edge0: float, edge1: float, x: float) -> float:
    if edge1 == edge0:
        return 0.0
    t = clamp((x - edge0) / (edge1 - edge0), 0.0, 1.0)
    return t * t * (3.0 - 2.0 * t)


def hash2d(x: int, y: int, seed: int = 0) -> float:
    """Deterministic integer hash returning [0.0, 1.0)."""
    n = (x * 374761393 + y * 668265263 + seed * 2147483647) & 0xFFFFFFFF
    n = ((n ^ (n >> 13)) * 1274126177) & 0xFFFFFFFF
    n = n ^ (n >> 16)
    return (n & 0xFFFFFF) / float(0x1000000)


class PixelCanvas:
    """Indexed integer pixel canvas where -1 means strictly transparent."""

    def __init__(self, w: int, h: int) -> None:
        self.w = w
        self.h = h
        self.buf = np.full((h, w), -1, dtype=np.int16)

    def in_bounds(self, x: int, y: int) -> bool:
        return 0 <= x < self.w and 0 <= y < self.h

    def px(self, x: int, y: int, c: int) -> None:
        if 0 <= x < self.w and 0 <= y < self.h:
            self.buf[y, x] = c

    def get(self, x: int, y: int) -> int:
        if 0 <= x < self.w and 0 <= y < self.h:
            return int(self.buf[y, x])
        return -1

    def rect(self, x0: int, y0: int, x1: int, y1: int, c: int) -> None:
        xa = max(0, x0)
        xb = min(self.w - 1, x1)
        ya = max(0, y0)
        yb = min(self.h - 1, y1)
        if xa <= xb and ya <= yb:
            self.buf[ya : yb + 1, xa : xb + 1] = c

    def line(self, x0: int, y0: int, x1: int, y1: int, c: int) -> None:
        """Crisp integer Bresenham line."""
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

    def disc(self, cx: int, cy: int, r: int, c: int) -> None:
        if r <= 0:
            self.px(cx, cy, c)
            return
        r2 = r * r
        for dy in range(-r, r + 1):
            for dx in range(-r, r + 1):
                if dx * dx + dy * dy <= r2:
                    self.px(cx + dx, cy + dy, c)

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
        clip_rect: tuple[int, int, int, int] | None = None,
    ) -> list[tuple[int, int]]:
        """Un-antialiased scanline polygon fill; returns filled pixel coords."""
        n = len(pts)
        if n < 3:
            return []
        ys = [p[1] for p in pts]
        y_min = max(0, int(math.floor(min(ys))))
        y_max = min(self.h - 1, int(math.ceil(max(ys))))
        if clip_rect:
            cx0, cy0, cx1, cy1 = clip_rect
            y_min = max(y_min, cy0)
            y_max = min(y_max, cy1)
        filled: list[tuple[int, int]] = []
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
                if clip_rect:
                    xa = max(xa, clip_rect[0])
                    xb = min(xb, clip_rect[2])
                for x in range(xa, xb + 1):
                    self.px(x, y, c)
                    filled.append((x, y))
        return filled

    def stroke_poly(
        self,
        pts: Sequence[tuple[float, float]],
        c: int,
        closed: bool = True,
        clip_rect: tuple[int, int, int, int] | None = None,
    ) -> None:
        count = len(pts) if closed else len(pts) - 1
        for i in range(count):
            x0, y0 = int(round(pts[i][0])), int(round(pts[i][1]))
            x1, y1 = int(round(pts[(i + 1) % len(pts)][0])), int(round(pts[(i + 1) % len(pts)][1]))
            dx = abs(x1 - x0)
            dy = -abs(y1 - y0)
            sx = 1 if x0 < x1 else -1
            sy = 1 if y0 < y1 else -1
            err = dx + dy
            x, y = x0, y0
            while True:
                if clip_rect is None or (clip_rect[0] <= x <= clip_rect[2] and clip_rect[1] <= y <= clip_rect[3]):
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

    def to_rgba(self) -> Image.Image:
        rgba = np.zeros((self.h, self.w, 4), dtype=np.uint8)
        mask = self.buf >= 0
        rgba[mask, :3] = PALETTE_ARR[self.buf[mask]]
        rgba[mask, 3] = 255
        return Image.fromarray(rgba, mode="RGBA")


def quad_bezier(
    p0: tuple[float, float],
    p1: tuple[float, float],
    p2: tuple[float, float],
    steps: int = 24,
) -> list[tuple[float, float]]:
    pts: list[tuple[float, float]] = []
    for i in range(steps + 1):
        t = i / steps
        mt = 1.0 - t
        x = mt * mt * p0[0] + 2.0 * mt * t * p1[0] + t * t * p2[0]
        y = mt * mt * p0[1] + 2.0 * mt * t * p1[1] + t * t * p2[1]
        pts.append((x, y))
    return pts


def cubic_bezier(
    p0: tuple[float, float],
    p1: tuple[float, float],
    p2: tuple[float, float],
    p3: tuple[float, float],
    steps: int = 28,
) -> list[tuple[float, float]]:
    pts: list[tuple[float, float]] = []
    for i in range(steps + 1):
        t = i / steps
        mt = 1.0 - t
        x = mt**3 * p0[0] + 3 * mt**2 * t * p1[0] + 3 * mt * t**2 * p2[0] + t**3 * p3[0]
        y = mt**3 * p0[1] + 3 * mt**2 * t * p1[1] + 3 * mt * t**2 * p2[1] + t**3 * p3[1]
        pts.append((x, y))
    return pts


def outline_region(cv: PixelCanvas, pixels: set[tuple[int, int]], c: int = C_INK) -> None:
    """Apply crisp 1px 4-connected ink outline inside/around a pixel set."""
    to_ink: list[tuple[int, int]] = []
    for x, y in pixels:
        for dx, dy in ((-1, 0), (1, 0), (0, -1), (0, 1)):
            nx, ny = x + dx, y + dy
            if (nx, ny) not in pixels:
                to_ink.append((x, y))
                break
    for x, y in to_ink:
        cv.px(x, y, c)


def draw_rivet(cv: PixelCanvas, x: int, y: int, bright: bool = True) -> None:
    cv.px(x, y, C_IRON_LT if bright else C_IRON_DK)
    cv.px(x + 1, y + 1, C_INK)


def draw_thick_ribbon(
    cv: PixelCanvas,
    pts: Sequence[tuple[float, float]],
    w_start: float,
    w_end: float,
    fill_fn,
    outline: bool = True,
    clip_rect: tuple[int, int, int, int] | None = None,
) -> set[tuple[int, int]]:
    """Build a crisp tapered polygon from a centerline curve and shade pixel-by-pixel."""
    left: list[tuple[float, float]] = []
    right: list[tuple[float, float]] = []
    n = len(pts)
    for i in range(n):
        t = i / max(1, n - 1)
        half_w = 0.5 * (w_start + (w_end - w_start) * t)
        p_prev = pts[max(0, i - 1)]
        p_next = pts[min(n - 1, i + 1)]
        tx = p_next[0] - p_prev[0]
        ty = p_next[1] - p_prev[1]
        length = math.hypot(tx, ty) or 1.0
        nx, ny = -ty / length, tx / length
        left.append((pts[i][0] + nx * half_w, pts[i][1] + ny * half_w))
        right.append((pts[i][0] - nx * half_w, pts[i][1] - ny * half_w))
    poly = left + list(reversed(right))

    # Track exact rasterized pixels for clean normal-offset shading + crisp 1px ink outline
    tmp = PixelCanvas(cv.w, cv.h)
    filled = tmp.poly(poly, 1, clip_rect=clip_rect)
    pix_set = set(filled)
    if not pix_set:
        return pix_set

    # Map each pixel to nearest polyline parameter (t, signed lateral offset)
    for x, y in filled:
        best_d2 = 1e18
        best_t = 0.0
        best_side = 0.0
        for i in range(n):
            dx = x - pts[i][0]
            dy = y - pts[i][1]
            d2 = dx * dx + dy * dy
            if d2 < best_d2:
                best_d2 = d2
                best_t = i / max(1, n - 1)
                p_prev = pts[max(0, i - 1)]
                p_next = pts[min(n - 1, i + 1)]
                tx = p_next[0] - p_prev[0]
                ty = p_next[1] - p_prev[1]
                length = math.hypot(tx, ty) or 1.0
                nx, ny = -ty / length, tx / length
                best_side = dx * nx + dy * ny
        half_w = max(0.5, 0.5 * (w_start + (w_end - w_start) * best_t))
        u = clamp(best_side / half_w, -1.0, 1.0)
        c = fill_fn(x, y, best_t, u)
        cv.px(x, y, c)

    if outline:
        for x, y in pix_set:
            if (
                (x - 1, y) not in pix_set
                or (x + 1, y) not in pix_set
                or (x, y - 1) not in pix_set
                or (x, y + 1) not in pix_set
            ):
                cv.px(x, y, C_INK)
    return pix_set


def draw_bone_blade(
    cv: PixelCanvas,
    pts: Sequence[tuple[float, float]],
    w_start: float,
    w_end: float,
    light_side: float = 1.0,
    seed: int = 0,
    clip_rect: tuple[int, int, int, int] | None = None,
) -> set[tuple[int, int]]:
    """Draw a calcified prehistoric mandible / baleen rib blade with 1px ink outline."""

    def shade(x: int, y: int, t: float, u: float) -> int:
        # Subtle cross-grain fossilized notches along length
        notch = math.sin(t * 20.0 + seed * 1.7)
        val = u * light_side
        if val > 0.36 - 0.14 * (1.0 - t) and notch > -0.65:
            return bayer_pick(x, y, C_BONE_MD, C_BONE_HI, clamp((val - 0.22) * 1.6, 0.0, 1.0))
        if val > -0.18:
            if notch < -0.82 and t > 0.15 and t < 0.85:
                return C_IRON_DK
            return bayer_pick(x, y, C_IRON_DK, C_BONE_MD, clamp((val + 0.32) * 1.7, 0.0, 1.0))
        if val > -0.58:
            return bayer_pick(x, y, C_OX_DARK, C_IRON_DK, clamp((val + 0.68) * 2.1, 0.0, 1.0))
        return bayer_pick(x, y, C_ABYSS, C_OX_DARK, clamp((val + 0.95) * 2.0, 0.0, 1.0))

    return draw_thick_ribbon(cv, pts, w_start, w_end, shade, outline=True, clip_rect=clip_rect)


def draw_ribbed_hose(
    cv: PixelCanvas,
    pts: Sequence[tuple[float, float]],
    width: float,
    mode: str = "iron",
    freq: float = 18.0,
    clip_rect: tuple[int, int, int, int] | None = None,
    bleed_idx: int = -1,
) -> set[tuple[int, int]]:
    """Draw a segmented bronchial tube, ligament cable, or bone-ringed siphon."""

    def shade(x: int, y: int, t: float, u: float) -> int:
        ring = math.sin(t * freq)
        is_groove = ring < -0.58
        if mode == "iron":
            if is_groove:
                return C_INK if u < 0.1 else C_ABYSS
            if u > 0.22:
                return bayer_pick(x, y, C_IRON_DK, C_IRON_LT, clamp(u * 0.95 + (0.25 if ring > 0.45 else 0.0), 0.0, 1.0))
            if u > -0.35:
                return bayer_pick(x, y, C_ABYSS, C_IRON_DK, clamp((u + 0.45) * 1.35, 0.0, 1.0))
            return C_ABYSS
        elif mode == "ligament":
            if is_groove:
                return C_OX_DEEP
            if u > 0.30:
                return bayer_pick(x, y, C_OX_MID, C_OX_LIT, clamp(u * 0.9 + (0.2 if ring > 0.3 else 0.0), 0.0, 1.0))
            if u > -0.20:
                return bayer_pick(x, y, C_OX_DARK, C_OX_MID, clamp((u + 0.35) * 1.4, 0.0, 1.0))
            return C_OX_DEEP
        else:  # "trachea" (calcified cartilage rings over dark oxblood hose)
            if is_groove:
                return C_OX_DEEP
            if ring > 0.35:
                return bayer_pick(x, y, C_BONE_MD, C_BONE_HI, clamp(u * 0.8 + 0.35, 0.0, 1.0))
            if u > 0.15:
                return bayer_pick(x, y, C_OX_MID, C_BONE_MD, clamp(u * 0.65, 0.0, 1.0))
            return bayer_pick(x, y, C_OX_DEEP, C_OX_DARK, clamp((u + 0.7) * 1.1, 0.0, 1.0))

    pix = draw_thick_ribbon(cv, pts, width, max(2.2, width * 0.85), shade, outline=True, clip_rect=clip_rect)
    if bleed_idx >= 0 and len(pts) > bleed_idx:
        bx, by = int(round(pts[bleed_idx][0])), int(round(pts[bleed_idx][1]))
        cv.px(bx, by, C_ICHOR)
        cv.px(bx, by + 1, C_ICHOR)
        if clip_rect is None or by + 2 <= clip_rect[3]:
            cv.px(bx, by + 2, C_ARTERIAL)
    return pix


# ==============================================================================
# ARCH GEOMETRY FUNCTIONS
# ==============================================================================


def arch_outer_top_y(x: int) -> float:
    """Continuous monumental Gothic-industrial vaulted arch profile (never kinks at shoulders)."""
    nx = abs(x - 240.0) / 222.0  # 0 at center, 1 at x=18 or x=462
    if nx >= 1.0:
        return 134.0
    # Broad cathedral-vault curve that wraps thickly above the entire observation slit (y:54, x:74..406)
    # At x=74/406 (nx=0.748): y ~= 39 (15px hood thickness above slit). At x=240: y ~= 7.
    return 9.0 + 117.0 * (nx**4.6) - 2.5 * math.exp(-((nx / 0.14) ** 2))


def is_in_arch_body(x: int, y: int) -> bool:
    """True for pixels belonging to the vaulted iron-and-bone containment arch shell."""
    if y < 0 or y >= NATIVE_H or x < 18 or x > 462:
        return False
    # Lower side buttress piers strictly outside the transparent arena opening (x: 56..424)
    if y >= OPEN_Y0:
        # Stepped armored base plinth flaring outward only (keeps inner wall clean at x=55 / 425)
        if y >= 254:
            if 10 <= x <= 55 or 425 <= x <= 470:
                return True
        if y >= 240:
            if 14 <= x <= 55 or 425 <= x <= 466:
                return True
        return (18 <= x <= 55) or (425 <= x <= 462)
    # Catwalk horizontal lip band y: 126..135 spans x: 18..462
    if 126 <= y <= 135:
        return 18 <= x <= 462
    # Continuous vaulted hood embracing the entire observation slit without shoulder gap
    return y >= arch_outer_top_y(x)


# ==============================================================================
# LAYER 1: OBSERVATION SLIT CORPSE-FOG GLASS BACKDROP
# ==============================================================================


def draw_observation_glass(cv: PixelCanvas) -> None:
    """Glaze the recessed observation slit (74..406, 54..128) in Bayer-dithered corpse-fog."""
    for y in range(SLIT_Y0, SLIT_Y1 + 1):
        # Vertical glow sits slightly low-middle behind the suspended pods
        v_norm = (y - SLIT_Y0) / max(1.0, SLIT_Y1 - SLIT_Y0)
        vert_glow = math.exp(-(((v_norm - 0.56) / 0.36) ** 2))
        top_shadow = smoothstep(0.0, 0.24, v_norm)
        bot_shadow = smoothstep(1.0, 0.80, v_norm)
        for x in range(SLIT_X0, SLIT_X1 + 1):
            # Soft rolling fog waves using deterministic trig + micro hash
            wave1 = math.sin(x * 0.048 + y * 0.082) * 0.5 + 0.5
            wave2 = math.sin(x * 0.095 - y * 0.13 + 1.4) * 0.5 + 0.5
            wave3 = math.cos(x * 0.025 + 0.6) * 0.5 + 0.5
            fog = 0.52 * wave1 + 0.28 * wave2 + 0.20 * wave3

            # Brighter misty pool centered near each specimen bay interior
            bay_glow = 0.0
            for sx, _ in NATIVE_SOCKETS:
                d = abs(x - sx) / 24.0
                if d < 1.0:
                    bay_glow = max(bay_glow, 1.0 - d * d)

            # Deeply shadow behind outer corner edges & right under lintel overhang
            lum = (0.18 + 0.50 * vert_glow + 0.22 * fog + 0.18 * bay_glow) * top_shadow * (0.45 + 0.55 * bot_shadow)
            # Subtle background tank depth arch silhouettes recessed in the fog
            if abs((x - 105) % 45 - 22) <= 2 and y < 118:
                lum *= 0.68
            if 64 <= y <= 67 or 106 <= y <= 108:
                lum *= 0.78
            # Faint diagonal glass sheen bands (Bayer-dithered, crisp stepping)
            diag = (x * 0.45 + y * 0.9) % 72.0
            if 10.0 <= diag <= 15.0:
                lum += 0.12

            # Discretize across corpse-fog ramp: #0A080C -> #17221E -> #22302B -> #31443D -> rare #4B5A53
            if lum < 0.18:
                c = bayer_pick(x, y, C_ABYSS, C_FOG_DEEP, clamp(lum / 0.18, 0.0, 1.0))
            elif lum < 0.44:
                c = bayer_pick(x, y, C_FOG_DEEP, C_FOG_MID, clamp((lum - 0.18) / 0.26, 0.0, 1.0))
            elif lum < 0.78:
                c = bayer_pick(x, y, C_FOG_MID, C_FOG_LIT, clamp((lum - 0.44) / 0.34, 0.0, 1.0))
            else:
                c = bayer_pick(x, y, C_FOG_LIT, C_FOG_HI, clamp((lum - 0.78) / 0.42, 0.0, 1.0))
            cv.px(x, y, c)

    # Dark interior catwalk rail silhouette & recessed pressure pipes behind the glass
    for y_pipe, col_a, col_b in ((62, C_ABYSS, C_FOG_DEEP), (112, C_FOG_DEEP, C_IRON_DK)):
        for x in range(SLIT_X0, SLIT_X1 + 1):
            cv.px(x, y_pipe, col_a)
            cv.px(x, y_pipe + 1, bayer_pick(x, y_pipe + 1, col_a, col_b, 0.45))


def draw_glass_cracks(cv: PixelCanvas) -> None:
    """Crisp pixel spiderweb fractures placed off-center so ocular pits stay clean."""
    clip = (SLIT_X0 + 1, SLIT_Y0 + 1, SLIT_X1 - 1, SLIT_Y1 - 1)
    cracks: list[tuple[int, int, list[tuple[float, float]]]] = [
        # (origin_x, origin_y, list of (angle_rad, length_px))
        (91, 68, [(-2.6, 14), (-0.7, 13), (0.8, 18), (2.2, 16), (1.3, 25)]),
        (162, 111, [(-2.4, 15), (-1.2, 17), (-0.2, 12), (0.9, 13), (2.5, 16)]),
        (206, 65, [(-2.7, 12), (-1.8, 10), (0.4, 12), (1.7, 15), (2.8, 18)]),
        (274, 110, [(-2.3, 16), (-1.1, 14), (0.2, 12), (1.1, 14), (2.6, 18)]),
        (319, 66, [(-2.5, 13), (-0.5, 14), (0.6, 19), (2.1, 15)]),
        (390, 104, [(-2.8, 16), (-1.6, 22), (-0.6, 12), (1.2, 15), (2.3, 14)]),
    ]
    rng = random.Random(12120)
    for ox, oy, rays in cracks:
        # Impact stress pit
        cv.px(ox, oy, C_INK)
        cv.px(ox + 1, oy, C_FOG_HI)
        for ang, length in rays:
            # Jagged 2-segment crack path
            mid_len = length * rng.uniform(0.42, 0.58)
            mid_ang = ang + rng.uniform(-0.22, 0.22)
            mx = int(round(ox + math.cos(mid_ang) * mid_len))
            my = int(round(oy + math.sin(mid_ang) * mid_len))
            ex = int(round(ox + math.cos(ang) * length))
            ey = int(round(oy + math.sin(ang) * length))
            # Dark shadow edge underneath + bright pale fog specular pixel edge
            for p0, p1 in (((ox, oy), (mx, my)), ((mx, my), (ex, ey))):
                sx0, sy0 = p0
                sx1, sy1 = p1
                dx, dy = abs(sx1 - sx0), -abs(sy1 - sy0)
                ix, iy = (1 if sx0 < sx1 else -1), (1 if sy0 < sy1 else -1)
                err = dx + dy
                x, y = sx0, sy0
                while True:
                    if clip[0] <= x <= clip[2] and clip[1] <= y <= clip[3]:
                        cv.px(x, y, C_FOG_HI)
                        if y + 1 <= clip[3]:
                            cv.px(x, y + 1, C_FOG_DEEP)
                    if x == sx1 and y == sy1:
                        break
                    e2 = 2 * err
                    if e2 >= dy:
                        err += dy
                        x += ix
                    if e2 <= dx:
                        err += dx
                        y += iy
            # Tiny fork spur
            if length >= 16:
                fang = ang + rng.choice((-0.55, 0.55))
                fx = int(round(mx + math.cos(fang) * 6))
                fy = int(round(my + math.sin(fang) * 6))
                if clip[0] <= fx <= clip[2] and clip[1] <= fy <= clip[3]:
                    cv.line(mx, my, fx, fy, C_FOG_LIT)


# ==============================================================================
# LAYER 2: 7 ASYMMETRIC NON-HUMAN OCULAR CALYCES / CHITINOUS RIB-PODS
# ==============================================================================


def draw_ocular_pit(cv: PixelCanvas, cx: int, cy: int, rx: float, ry: float, tilt: float = 0.0) -> None:
    """Deep dark recessed ocular pit centered precisely on (cx, cy), luminance << 35."""
    cos_t, sin_t = math.cos(tilt), math.sin(tilt)
    x0, x1 = cx - int(rx) - 4, cx + int(rx) + 4
    y0, y1 = cy - int(ry) - 4, cy + int(ry) + 4
    for y in range(y0, y1 + 1):
        for x in range(x0, x1 + 1):
            dx = x - cx
            dy = y - cy
            ux = dx * cos_t + dy * sin_t
            uy = -dx * sin_t + dy * cos_t
            d = math.sqrt((ux / rx) ** 2 + (uy / ry) ** 2)
            if d <= 0.72:
                cv.px(x, y, C_INK)
            elif d <= 0.94:
                cv.px(x, y, bayer_pick(x, y, C_INK, C_ABYSS, (d - 0.72) / 0.22))
            elif d <= 1.18:
                cv.px(x, y, bayer_pick(x, y, C_ABYSS, C_OX_DEEP, (d - 0.94) / 0.24))
            elif d <= 1.36:
                cv.px(x, y, bayer_pick(x, y, C_OX_DEEP, C_OX_DARK, (d - 1.18) / 0.18))
    # Guarantee absolute pitch-dark core right under the WatchingEye mount
    for dy in range(-2, 3):
        for dx in range(-3, 4):
            cv.px(cx + dx, cy + dy, C_INK)


def draw_chitin_pod_body(
    cv: PixelCanvas,
    cx: int,
    cy: int,
    poly_offsets: Sequence[tuple[float, float]],
    seed: int,
    clip_rect: tuple[int, int, int, int],
) -> set[tuple[int, int]]:
    """Irregular angular chitinous carapace housing around the socket (strictly non-human)."""
    pts = [(cx + dx, cy + dy) for dx, dy in poly_offsets]
    tmp = PixelCanvas(cv.w, cv.h)
    filled = tmp.poly(pts, 1, clip_rect=clip_rect)
    pix_set = set(filled)
    for x, y in filled:
        # Directional light from top-outer crest + faceted armor plates
        ny = (y - (cy - 14.0)) / 28.0
        nx = (x - cx) / 20.0
        grain = hash2d(x // 2, y // 2, seed) * 0.14
        val = (1.0 - clamp(ny, 0.0, 1.0)) * 0.75 + (1.0 - min(1.0, abs(nx))) * 0.25 + grain
        # Recessed horizontal chitin segment seams
        if (y - cy) in (-9, 6, 13) and hash2d(x, y, seed + 9) > 0.25:
            cv.px(x, y, C_ABYSS)
        elif val > 0.78:
            cv.px(x, y, bayer_pick(x, y, C_OX_MID, C_OX_LIT, (val - 0.72) * 2.5))
        elif val > 0.46:
            cv.px(x, y, bayer_pick(x, y, C_OX_DARK, C_OX_MID, (val - 0.44) * 2.6))
        elif val > 0.22:
            cv.px(x, y, bayer_pick(x, y, C_OX_DEEP, C_OX_DARK, (val - 0.20) * 3.0))
        else:
            cv.px(x, y, bayer_pick(x, y, C_ABYSS, C_OX_DEEP, val * 4.0))
    # Crisp 1px outer contour
    for x, y in pix_set:
        if (
            (x - 1, y) not in pix_set
            or (x + 1, y) not in pix_set
            or (x, y - 1) not in pix_set
            or (x, y + 1) not in pix_set
        ):
            cv.px(x, y, C_INK)
    return pix_set


def draw_specimen_bay(cv: PixelCanvas, idx: int, cx: int, cy: int) -> None:
    """Build one of 7 bespoke asymmetric NON-HUMAN ocular calyx pods."""
    # Bay clip prevents overlapping into adjacent bay mullions unnecessarily
    bay_left = SLIT_X0 + 1 if idx == 0 else MULLION_XS[idx - 1] + 2
    bay_right = SLIT_X1 - 1 if idx == 6 else MULLION_XS[idx] - 2
    clip = (bay_left, SLIT_Y0 + 1, bay_right, SLIT_Y1 - 1)
    is_center = idx == 3
    seed = 700 + idx * 97

    # 1. Rear support hoses, diagonal suspension tendons & bronchial siphons
    hose_specs: list[list[tuple[int, int, str, float, float, float, float, float, float, int]]] = [
        # Bay 0: heavily braced to left corner gusset, thick curved right siphon
        [
            (cx - 20, SLIT_Y0, "iron", cx - 12, 68, cx - 5, 76, 3.5, 16.0, -1),
            (cx + 12, SLIT_Y0, "ligament", cx + 8, 66, cx + 4, 76, 3.0, 14.0, -1),
            (cx - 2, cy + 7, "trachea", cx - 11, cy + 20, cx - 18, SLIT_Y1, 4.2, 22.0, 16),
            (cx + 6, cy + 8, "iron", cx + 16, cy + 16, cx + 18, SLIT_Y1, 3.8, 19.0, -1),
            (cx - 10, cy + 4, "ligament", cx - 22, cy + 11, bay_left, cy + 26, 2.8, 15.0, 10),
        ],
        # Bay 1: low-slung crab-like wide horizontal pod, looping catenary cords
        [
            (cx - 16, SLIT_Y0, "iron", cx - 13, 66, cx - 9, 77, 3.2, 16.0, -1),
            (cx + 15, SLIT_Y0, "trachea", cx + 12, 68, cx + 10, 76, 3.8, 20.0, -1),
            (cx - 12, cy + 6, "ligament", cx - 16, cy + 25, cx - 2, SLIT_Y1, 3.2, 15.0, 12),
            (cx + 4, cy + 9, "iron", cx + 8, cy + 22, cx + 18, SLIT_Y1, 3.6, 20.0, -1),
            (cx - 16, cy + 1, "ligament", bay_left, cy - 2, bay_left, cy + 16, 2.6, 13.0, -1),
        ],
        # Bay 2: hanging diagonal sickle-pod, weeping severed hose on right
        [
            (cx - 11, SLIT_Y0, "trachea", cx - 16, 65, cx - 12, 77, 4.0, 21.0, -1),
            (cx + 18, SLIT_Y0, "iron", cx + 14, 64, cx + 8, 76, 3.0, 16.0, -1),
            (cx - 8, cy + 8, "iron", cx - 16, cy + 18, cx - 17, SLIT_Y1, 4.0, 21.0, -1),
            (cx + 2, cy + 9, "ligament", cx + 1, cy + 23, cx + 9, cy + 31, 3.2, 14.0, 20),  # dangling severed stump
            (cx + 10, cy + 4, "trachea", bay_right, cy + 12, cx + 19, SLIT_Y1, 3.4, 18.0, -1),
        ],
        # Bay 3: sovereign central apex calyx — wider splayed fossilized rib-crown & dual conduits
        [
            (cx - 18, SLIT_Y0, "iron", cx - 16, 64, cx - 11, 76, 4.0, 18.0, -1),
            (cx + 18, SLIT_Y0, "iron", cx + 16, 64, cx + 11, 76, 4.0, 18.0, -1),
            (cx - 7, cy + 9, "trachea", cx - 18, cy + 18, cx - 19, SLIT_Y1, 4.6, 24.0, 18),
            (cx + 7, cy + 9, "trachea", cx + 17, cy + 20, cx + 19, SLIT_Y1, 4.6, 24.0, 14),
            (cx, cy + 10, "ligament", cx - 4, cy + 25, cx + 2, SLIT_Y1, 3.6, 15.0, 19),
        ],
        # Bay 4: twisted right-heavy carapace, coiled ligament cord
        [
            (cx - 18, SLIT_Y0, "iron", cx - 14, 67, cx - 8, 76, 3.0, 16.0, -1),
            (cx + 12, SLIT_Y0, "trachea", cx + 15, 65, cx + 12, 77, 4.2, 22.0, -1),
            (cx - 12, cy + 7, "ligament", cx - 19, cy + 22, cx - 10, SLIT_Y1, 3.4, 16.0, 15),
            (cx + 8, cy + 8, "iron", cx + 17, cy + 15, cx + 18, SLIT_Y1, 4.2, 20.0, -1),
            (cx - 3, cy + 10, "ligament", cx + 4, cy + 28, cx + 11, SLIT_Y1, 2.8, 15.0, -1),
        ],
        # Bay 5: armored clamped lantern-pod with broad sweeping right siphon
        [
            (cx - 14, SLIT_Y0, "iron", cx - 10, 64, cx - 9, 75, 4.2, 16.0, -1),
            (cx + 16, SLIT_Y0, "iron", cx + 12, 65, cx + 9, 75, 3.8, 16.0, -1),
            (cx - 11, cy + 5, "trachea", cx - 18, cy + 18, cx - 16, SLIT_Y1, 3.8, 19.0, 12),
            (cx + 4, cy + 9, "ligament", cx + 15, cy + 20, bay_right, cy + 32, 3.4, 17.0, 17),
            (cx - 1, cy + 9, "iron", cx - 5, cy + 24, cx + 3, SLIT_Y1, 3.4, 21.0, -1),
        ],
        # Bay 6: corner-fused bone-clamp pod with severed hoses draining right
        [
            (cx - 15, SLIT_Y0, "ligament", cx - 11, 66, cx - 8, 77, 3.4, 16.0, -1),
            (cx + 19, SLIT_Y0, "iron", cx + 15, 65, cx + 11, 75, 4.0, 18.0, -1),
            (cx - 10, cy + 8, "iron", cx - 17, cy + 22, cx - 13, SLIT_Y1, 4.0, 19.0, -1),
            (cx + 9, cy + 7, "trachea", cx + 22, cy + 16, bay_right, cy + 29, 4.0, 20.0, 15),
            (cx + 1, cy + 9, "ligament", cx + 3, cy + 24, cx + 10, cy + 32, 3.0, 14.0, 21),
        ],
    ]
    for spec in hose_specs[idx]:
        x0, y0, mode, mx, my, x2, y2, w, freq, bidx = spec
        pts = quad_bezier((x0, y0), (mx, my), (x2, y2), steps=26)
        draw_ribbed_hose(cv, pts, w, mode=mode, freq=freq, clip_rect=clip, bleed_idx=bidx)

    # Extra hanging drip under severed ligament stumps in bays 2 & 6
    if idx == 2:
        cv.line(cx + 9, cy + 32, cx + 9, cy + 36, C_ICHOR)
        cv.px(cx + 9, cy + 37, C_ARTERIAL)
    if idx == 6:
        cv.line(cx + 10, cy + 33, cx + 10, cy + 37, C_ICHOR)
        cv.px(cx + 10, cy + 38, C_ARTERIAL)

    # 2. Jagged asymmetric chitinous carapace pod shapes (strictly spiky/wide/alien, NO round head/shoulders!)
    # Varied width, offset height, and bone armor silhouette per bay so none read as copy-pasted.
    pod_shapes: list[list[tuple[float, float]]] = [
        [(-19, -4), (-10, -13), (5, -9), (16, -2), (12, 9), (2, 13), (-9, 9), (-17, 5)],
        [(-20, -1), (-13, -8), (2, -10), (17, -6), (20, 2), (11, 10), (-6, 12), (-18, 7)],
        [(-15, -13), (-1, -11), (13, -6), (17, 3), (8, 12), (-4, 10), (-15, 6), (-19, -4)],
        [(-20, -8), (-11, -16), (0, -10), (11, -16), (20, -8), (17, 5), (9, 14), (-9, 14), (-17, 5)],
        [(-14, -7), (1, -13), (16, -9), (19, 1), (13, 12), (1, 11), (-12, 8), (-19, 2)],
        [(-19, -5), (-9, -11), (8, -12), (18, -3), (15, 6), (6, 11), (-8, 10), (-16, 4)],
        [(-16, -6), (-5, -12), (11, -11), (19, -3), (16, 7), (7, 13), (-6, 10), (-15, 4)],
    ]
    draw_chitin_pod_body(cv, cx, cy, pod_shapes[idx], seed, clip)

    # Extra asymmetric calcified shell crest plating on each pod so bright bone pops against oxblood
    crest_offsets: list[tuple[tuple[float, float], tuple[float, float], tuple[float, float], float]] = [
        ((-12, -8), (-4, -12), (8, -7), 3.4),
        ((-14, -5), (1, -9), (13, -5), 3.6),
        ((-11, -10), (0, -9), (12, -4), 3.8),
        ((-14, -11), (0, -8), (14, -11), 4.0),
        ((-10, -7), (3, -11), (14, -6), 3.6),
        ((-12, -7), (4, -10), (14, -5), 3.4),
        ((-11, -8), (4, -10), (15, -5), 3.6),
    ]
    cp0, cp1, cp2, cw = crest_offsets[idx]
    draw_bone_blade(
        cv,
        quad_bezier((cx + cp0[0], cy + cp0[1]), (cx + cp1[0], cy + cp1[1]), (cx + cp2[0], cy + cp2[1]), steps=16),
        cw,
        cw * 0.65,
        light_side=1.0,
        seed=seed + 31,
        clip_rect=clip,
    )

    # 3. Calcified avian/baleen curved bone mandibles flaring asymmetrically around the pit
    # Format: (p0, p1, p2, w_start, w_end, light_side)
    mandible_sets: list[list[tuple[tuple[float, float], tuple[float, float], tuple[float, float], float, float, float]]] = [
        # Bay 0: broken upper-right stub, sweeping lower-left sickle jaw, splayed left cheek-fins
        [
            ((-10, -4), (-20, -14), (-26, -19), 5.6, 1.4, 1.0),
            ((-11, 2), (-22, 6), (-20, 17), 5.2, 1.2, 1.0),
            ((9, -5), (15, -12), (17, -11), 4.8, 2.2, 1.0),  # snapped stub
            ((10, 4), (19, 10), (15, 20), 4.6, 1.2, -1.0),
            ((-5, -9), (-9, -18), (-1, -24), 4.2, 1.2, 1.0),
        ],
        # Bay 1: twin wide horizontal crab-like chelicerae + swept dorsal antler spurs
        [
            ((-11, -3), (-21, -8), (-21, -18), 5.4, 1.2, 1.0),
            ((11, -3), (20, -9), (19, -19), 5.0, 1.2, 1.0),
            ((-10, 5), (-19, 11), (-10, 18), 4.8, 1.2, -1.0),
            ((10, 4), (20, 9), (14, 17), 5.2, 1.2, -1.0),
            ((3, -9), (10, -18), (4, -24), 3.6, 1.1, 1.0),
        ],
        # Bay 2: asymmetric crescent baleen crest overhanging left + long right avian beak-hook
        [
            ((-8, -7), (-18, -19), (-5, -24), 6.2, 1.3, 1.0),
            ((-12, 1), (-20, 5), (-18, 16), 4.4, 1.2, 1.0),
            ((10, -2), (20, -5), (19, -15), 5.0, 1.3, 1.0),
            ((9, 5), (19, 13), (12, 23), 5.4, 1.2, -1.0),
            ((-7, 8), (-11, 16), (-5, 21), 3.8, 1.1, 1.0),
        ],
        # Bay 3: sovereign central 6-prong fossilized rib-crown flaring wide outward
        [
            ((-12, -5), (-20, -15), (-18, -24), 6.2, 1.3, 1.0),
            ((12, -5), (21, -14), (19, -23), 6.0, 1.3, 1.0),
            ((-13, 0), (-21, 1), (-20, 12), 5.2, 1.3, 1.0),
            ((13, 0), (21, 2), (19, 14), 5.4, 1.3, -1.0),
            ((-9, 7), (-17, 17), (-8, 25), 5.0, 1.2, -1.0),
            ((9, 7), (16, 17), (9, 24), 4.8, 1.2, -1.0),
        ],
        # Bay 4: sharp downward-hooked avian beak-spurs + cracked left horn
        [
            ((-11, -5), (-18, -11), (-15, -16), 4.6, 2.0, 1.0),  # snapped left
            ((9, -7), (19, -18), (8, -24), 6.0, 1.2, 1.0),
            ((-12, 3), (-19, 10), (-14, 21), 5.0, 1.2, -1.0),
            ((11, 2), (20, 7), (17, 18), 5.2, 1.2, -1.0),
            ((0, -9), (-6, -18), (-1, -25), 3.8, 1.1, 1.0),
        ],
        # Bay 5: fan of 3 right baleen fins vs 2 jagged left stubs
        [
            ((10, -6), (19, -15), (17, -23), 5.2, 1.2, 1.0),
            ((12, 0), (21, -2), (20, 9), 4.8, 1.2, 1.0),
            ((9, 6), (18, 14), (11, 21), 4.4, 1.2, -1.0),
            ((-11, -4), (-19, -9), (-17, -14), 4.8, 1.8, 1.0),
            ((-10, 4), (-20, 8), (-16, 17), 5.0, 1.2, -1.0),
        ],
        # Bay 6: heavy curved right-leaning visor crest + pincer lower jaws
        [
            ((-10, -6), (-20, -16), (-12, -23), 5.6, 1.3, 1.0),
            ((8, -6), (19, -15), (26, -18), 6.0, 1.3, 1.0),
            ((-11, 4), (-18, 13), (-9, 21), 4.8, 1.2, -1.0),
            ((11, 3), (20, 9), (16, 20), 5.4, 1.2, -1.0),
            ((2, 9), (5, 17), (1, 23), 3.4, 1.1, -1.0),
        ],
    ]
    for mi, (p0, p1, p2, ws, we, lside) in enumerate(mandible_sets[idx]):
        pts = quad_bezier(
            (cx + p0[0], cy + p0[1]),
            (cx + p1[0], cy + p1[1]),
            (cx + p2[0], cy + p2[1]),
            steps=22,
        )
        draw_bone_blade(cv, pts, ws, we, light_side=lside, seed=seed + mi * 17, clip_rect=clip)

    # 4. Crisp recessed dark ocular pit centered EXACTLY on (cx, cy) so WatchingEye embeds cleanly
    pit_rx = 8.4 if is_center else 7.4
    pit_ry = 5.4 if is_center else 4.8
    pit_tilt = (-0.08, 0.06, -0.05, 0.0, 0.09, -0.07, 0.05)[idx]
    draw_ocular_pit(cv, cx, cy, pit_rx, pit_ry, tilt=pit_tilt)

    # 5. Crisp continuous calcified bony socket rim hugging the recessed ocular pit
    pit_rx_int = 8 if is_center else 7
    brow_y = cy - (6 if is_center else 5)
    for bx in range(cx - pit_rx_int, cx + pit_rx_int + 1):
        u = (bx - cx) / max(1.0, float(pit_rx_int))
        curve = int(round((u * u) * 2.2))
        cv.px(bx, brow_y + curve - 1, C_INK)
        cv.px(bx, brow_y + curve, C_BONE_HI if abs(u) < 0.48 else C_BONE_MD)
    lower_y = cy + (6 if is_center else 5)
    for bx in range(cx - pit_rx_int + 1, cx + pit_rx_int):
        u = (bx - cx) / max(1.0, float(pit_rx_int - 1))
        curve = -int(round((u * u) * 1.8))
        cv.px(bx, lower_y + curve, C_BONE_MD if abs(u) < 0.42 else C_IRON_LT)
        cv.px(bx, lower_y + curve + 1, C_ABYSS)

    # Tiny restrained coagulated ichor bead on socket underside
    cv.px(cx + (-3 if idx % 2 == 0 else 4), lower_y + 1, C_ICHOR)
    if idx in (0, 2, 3, 4, 6):
        cv.px(cx + (5 if idx % 2 == 0 else -5), lower_y + 2, C_ICHOR)
        if idx in (0, 3, 4):
            cv.px(cx + (5 if idx % 2 == 0 else -5), lower_y + 3, C_ARTERIAL)


# ==============================================================================
# LAYER 3: RIVETED STEEL MULLIONS & CORNER GUSSETS
# ==============================================================================


def draw_mullions_and_gussets(cv: PixelCanvas) -> None:
    """Vertical riveted steel mullions separating the 7 bays, plus corner armored gussets."""
    # Flanking inner corner gussets framing bay 0 & bay 6 symmetrically around x=240
    for is_left in (True, False):
        x_edge = SLIT_X0 if is_left else SLIT_X1
        sgn = 1 if is_left else -1
        # Slanted riveted steel gusset at upper corners
        upper = [
            (x_edge, SLIT_Y0),
            (x_edge + sgn * 14, SLIT_Y0),
            (x_edge + sgn * 6, SLIT_Y0 + 18),
            (x_edge, SLIT_Y0 + 28),
        ]
        # Slanted riveted gusset at lower corners
        lower = [
            (x_edge, SLIT_Y1),
            (x_edge + sgn * 12, SLIT_Y1),
            (x_edge + sgn * 5, SLIT_Y1 - 20),
            (x_edge, SLIT_Y1 - 30),
        ]
        for poly in (upper, lower):
            filled = cv.poly(poly, C_OX_DARK)
            pset = set(filled)
            for x, y in filled:
                edge_dist = abs(x - x_edge)
                if edge_dist <= 2:
                    cv.px(x, y, C_IRON_DK)
                elif edge_dist >= 6 and y < SLIT_Y0 + 12:
                    cv.px(x, y, C_IRON_LT)
                else:
                    cv.px(x, y, bayer_pick(x, y, C_OX_DARK, C_IRON_DK, 0.45))
            for x, y in pset:
                if (x - 1, y) not in pset or (x + 1, y) not in pset or (x, y - 1) not in pset or (x, y + 1) not in pset:
                    cv.px(x, y, C_INK)
        draw_rivet(cv, x_edge + sgn * 3, SLIT_Y0 + 5)
        draw_rivet(cv, x_edge + sgn * 3, SLIT_Y1 - 6)

    # 6 vertical riveted mullions between bays
    for mx in MULLION_XS:
        for y in range(SLIT_Y0, SLIT_Y1 + 1):
            cv.px(mx - 2, y, C_INK)
            cv.px(mx - 1, y, C_IRON_DK)
            cv.px(mx, y, C_IRON_LT if (y % 6 != 0 and y % 6 != 1) else C_IRON_DK)
            cv.px(mx + 1, y, C_ABYSS if y % 4 == 0 else C_OX_DARK)
            cv.px(mx + 2, y, C_INK)
        # Clamped cross-collars & rivets along each mullion
        for cy in (SLIT_Y0 + 2, 74, 96, SLIT_Y1 - 4):
            cv.rect(mx - 3, cy, mx + 3, cy + 3, C_INK)
            cv.rect(mx - 2, cy + 1, mx + 2, cy + 2, C_IRON_DK)
            cv.px(mx - 1, cy + 1, C_IRON_LT)
            cv.px(mx + 1, cy + 1, C_IRON_LT)


# ==============================================================================
# LAYER 4: VAULTED OXBLOOD-IRON CONTAINMENT ARCH SHELL, BONE RIBS & CATWALK LIP
# ==============================================================================


def draw_arch_shell(cv: PixelCanvas) -> None:
    """Paint the monumental riveted oxblood-iron vaulted arch with Bayer 4x4 dithering."""
    for y in range(NATIVE_H):
        for x in range(NATIVE_W):
            if not is_in_arch_body(x, y):
                continue
            # Do NOT overwrite the recessed observation slit interior
            if SLIT_X0 <= x <= SLIT_X1 and SLIT_Y0 <= y <= SLIT_Y1:
                continue

            top = arch_outer_top_y(x)
            dist_top = y - top
            nx = abs(x - 240.0) / 222.0

            # Base oxblood armor shading — lit along upper curved dome rim, dark under-vault
            if y < 56:
                lum = clamp(1.0 - dist_top / 42.0, 0.0, 1.0) * (1.0 - 0.30 * nx)
            elif y < 126:
                # Flanking armored bulkhead piers framing the observation slit
                edge_x = (x - 18.0) / 56.0 if x < 240 else (462.0 - x) / 56.0
                lum = 0.25 + 0.55 * (1.0 - clamp(edge_x, 0.0, 1.0)) * 0.7
            else:
                # Lower support buttress piers (y >= 136)
                edge_x = (x - 18.0) / 37.0 if x < 240 else (462.0 - x) / 37.0
                pier_mid = 1.0 - abs(edge_x - 0.35) * 1.4
                lum = clamp(0.18 + 0.48 * pier_mid - ((y - 136.0) / 220.0) * 0.22, 0.0, 1.0)

            # Subtle masonry / riveted plate seam modulation
            n = hash2d(x // 2, y // 2, 42) * 0.14
            val = clamp(lum + n - 0.07, 0.0, 1.0)

            if val > 0.76:
                c = bayer_pick(x, y, C_OX_MID, C_OX_LIT, (val - 0.72) * 3.0)
            elif val > 0.45:
                c = bayer_pick(x, y, C_OX_DARK, C_OX_MID, (val - 0.43) * 2.8)
            elif val > 0.20:
                c = bayer_pick(x, y, C_OX_DEEP, C_OX_DARK, (val - 0.18) * 3.4)
            else:
                c = bayer_pick(x, y, C_ABYSS, C_OX_DEEP, val * 4.5)
            cv.px(x, y, c)

    # Radial armored plate seams across upper vaulted dome
    for sx in (68, 108, 148, 192, 240, 288, 332, 372, 412):
        tx = sx + (sx - 240) * 0.18
        ty = arch_outer_top_y(int(clamp(tx, 20, 460)))
        pts = quad_bezier((sx, 48), ((sx + tx) * 0.5, (48 + ty) * 0.5), (tx, ty + 1), steps=18)
        for px, py in pts:
            ix, iy = int(round(px)), int(round(py))
            if is_in_arch_body(ix, iy) and not (SLIT_X0 <= ix <= SLIT_X1 and SLIT_Y0 <= iy <= SLIT_Y1):
                cv.px(ix, iy, C_INK)
                cv.px(ix + 1, iy, C_OX_LIT if abs(sx - 240) < 120 else C_OX_MID)

    # Horizontal armor plate seams, iron collar bands & riveted straps along both piers
    for side in (0, 1):
        px0, px1 = (18, 55) if side == 0 else (425, 462)
        inner_pipe_x = 49 if side == 0 else 431
        for by in (152, 178, 204, 230, 250):
            for x in range(px0 + 1, px1):
                cv.px(x, by - 1, C_OX_LIT if by < 230 else C_IRON_LT)
                cv.px(x, by, C_INK)
                cv.px(x, by + 1, C_IRON_DK)
                cv.px(x, by + 2, C_IRON_DK)
                cv.px(x, by + 3, C_INK)
            for rx in range(px0 + 5, px1 - 4, 8):
                draw_rivet(cv, rx, by + 1)

        # Heavy inner vertical recessed drain pipe tucked safely inside pier width
        for y in range(136, 268):
            cv.px(inner_pipe_x - 3, y, C_INK)
            cv.px(inner_pipe_x - 2, y, C_IRON_DK)
            cv.px(inner_pipe_x - 1, y, C_IRON_LT if y % 7 > 1 else C_IRON_DK)
            cv.px(inner_pipe_x, y, C_IRON_DK)
            cv.px(inner_pipe_x + 1, y, C_ABYSS)
            cv.px(inner_pipe_x + 2, y, C_INK)
        # Subtle dried ichor drip down the inner drainage pipe
        drip_len = 36 if side == 0 else 28
        for y in range(136, 136 + drip_len):
            cv.px(inner_pipe_x - 1, y, C_ICHOR if y < 136 + drip_len - 4 else C_ARTERIAL)

        # Flanking bulkhead pressure hatches beside observation slit (x: 56..73 & 407..424)
        hx = 65 if side == 0 else 415
        for hy in (74, 108):
            cv.ellipse(hx, hy, 5.5, 5.5, C_INK)
            cv.ellipse(hx, hy, 4.2, 4.2, C_IRON_DK)
            cv.ellipse(hx, hy, 2.5, 2.5, C_OX_DEEP)
            cv.px(hx - 1, hy - 2, C_IRON_LT)
            cv.px(hx + 2, hy + 2, C_ABYSS)


def draw_vault_bone_ribs(cv: PixelCanvas) -> None:
    """Monumental curved riveted iron ribs fused with calcified prehistoric avian/baleen bone ridges.

    Every single rib & buttress spur is rooted firmly INSIDE the vaulted arch shell (zero floating parts).
    """
    # Outer riveted heavy arch rim tracing the continuous vault curve seamlessly
    for x in range(19, 462):
        ty = int(round(arch_outer_top_y(x)))
        if ty <= 125 and is_in_arch_body(x, ty):
            cv.px(x, ty, C_INK)
            cv.px(x, ty + 1, C_OX_LIT if abs(x - 240) < 170 else C_IRON_LT)
            cv.px(x, ty + 2, C_IRON_DK)
            cv.px(x, ty + 3, C_IRON_DK if x % 9 != 0 else C_INK)
            cv.px(x, ty + 4, C_ABYSS)
            if x % 18 == 0 and ty + 2 < 120:
                draw_rivet(cv, x, ty + 2)

    # 8 sweeping arched iron-and-bone ribs curving tightly over the dome (rooted into slit lintel -> dome rim)
    rib_anchors = [
        (72, -1.0, 1.15),
        (127, -0.76, 1.05),
        (172, -0.44, 1.00),
        (217, -0.17, 0.98),
        (263, 0.17, 0.98),
        (308, 0.44, 1.00),
        (353, 0.76, 1.05),
        (408, 1.0, 1.15),
    ]
    for i, (ax, flare, scale_w) in enumerate(rib_anchors):
        # Outer rib roots sit cleanly ON the sloped vault rim (never floating off the shoulder!)
        ex = clamp(ax + flare * 32.0, 48.0, 432.0)
        ey = arch_outer_top_y(int(round(ex)))
        mx = ax + flare * 19.0
        # Slight upward arch bow so ribs curve organically like leviathan thoracic arches
        my = max(ey + 2.0, (50.0 + ey) * 0.5 - 6.0)
        # Only draw the curved bone ridge inside the arch vault bounds (clipped cleanly so no thin spikes jut out)
        # Slight proud calcified knuckle crest (2-3 px) at the outer rim where the rib welds into the iron fascia
        pts = quad_bezier((ax, 50), (mx, my), (ex, ey - 2.0), steps=28)
        lside = -1.0 if flare < 0 else 1.0
        draw_bone_blade(cv, pts, 9.2 * scale_w, 4.4, light_side=lside, seed=300 + i * 29)
        # Twin riveted dark steel clamping straps holding each calcified rib to the vaulted iron shell
        for strap_idx in (7, 17):
            sx, sy = int(round(pts[strap_idx][0])), int(round(pts[strap_idx][1]))
            cv.rect(sx - 4, sy - 2, sx + 4, sy + 2, C_INK)
            cv.rect(sx - 3, sy - 1, sx + 3, sy + 1, C_IRON_DK)
            cv.px(sx - 2, sy - 1, C_IRON_LT)
            cv.px(sx + 2, sy - 1, C_IRON_LT)

    # Central fossilized dorsal keystone arch crest tucked snugly over apex (broad curved baleen ridge, not a thin stick)
    for sgn in (-1, 1):
        arch_crest = quad_bezier(
            (240 + sgn * 4, 46),
            (240 + sgn * 22, 16),
            (240 + sgn * 56, arch_outer_top_y(240 + sgn * 56) - 1.0),
            steps=24,
        )
        draw_bone_blade(cv, arch_crest, 8.2, 3.0, light_side=1.0, seed=940 + sgn)
    # Central riveted keystone boss at apex (x=240, y=10..42)
    boss_pts = [
        (232, 46), (230, 22), (236, 7), (240, 3), (244, 7), (250, 22), (248, 46),
    ]
    bfilled = cv.poly(boss_pts, C_IRON_DK)
    bset = set(bfilled)
    for x, y in bfilled:
        if 237 <= x <= 243 and y < 38:
            cv.px(x, y, bayer_pick(x, y, C_BONE_MD, C_BONE_HI, clamp(1.0 - (y - 4) / 36.0, 0.0, 1.0)))
        else:
            cv.px(x, y, bayer_pick(x, y, C_IRON_DK, C_IRON_LT, clamp(1.0 - abs(x - 240) / 10.0, 0.0, 1.0)))
    outline_region(cv, bset, C_INK)
    draw_rivet(cv, 234, 16)
    draw_rivet(cv, 245, 16)
    draw_rivet(cv, 234, 34)
    draw_rivet(cv, 245, 34)

    # Flanking curved shoulder buttress ribs hugging tightly along the sloped arch cheeks (x: 24..72 & 408..456)
    for is_left in (True, False):
        sgn = -1.0 if is_left else 1.0
        # Curved sweeping shoulder armor rib firmly attached to the outer vaulted slope
        sx0 = 70.0 if is_left else 410.0
        sx1 = 22.0 if is_left else 458.0
        smx = 42.0 if is_left else 438.0
        shoulder_rib = quad_bezier(
            (sx0, arch_outer_top_y(int(sx0)) + 2.0),
            (smx, arch_outer_top_y(int(smx)) + 4.0),
            (sx1, 124.0),
            steps=26,
        )
        draw_bone_blade(cv, shoulder_rib, 8.6, 6.2, light_side=1.0 if is_left else -1.0, seed=410 + (0 if is_left else 7))

        # Lower pier curved calcified vertebra straps wrapped across the iron column face (firmly rooted!)
        base_x = 34.0 if is_left else 446.0
        for j, y0 in enumerate((146, 174, 200, 226)):
            spur = quad_bezier(
                (base_x, y0 + 8),
                (base_x + sgn * 10.0, y0 + 2),
                (base_x + sgn * 17.0, y0 - 8),
                steps=16,
            )
            draw_bone_blade(cv, spur, 6.6, 2.2, light_side=1.0 if is_left else -1.0, seed=500 + j * 19 + (0 if is_left else 5))

        # Heavy fused curved baleen haunch bracket tucked strictly inside pier width (x<=55 / x>=425)
        hx0 = 26.0 if is_left else 454.0
        hx1 = 54.0 if is_left else 426.0
        haunch = quad_bezier((hx0, 176), (hx0 + (-sgn) * 16.0, 147), (hx1, 136), steps=18)
        draw_bone_blade(cv, haunch, 7.6, 4.4, light_side=-sgn, seed=620 + (0 if is_left else 9))

        # Riveted foot plinth cap anchoring each pier solidly to bottom frame
        px0, px1 = (11, 54) if is_left else (426, 469)
        cv.rect(px0, 254, px1, 256, C_IRON_LT)
        cv.rect(px0, 257, px1, 267, C_OX_DARK)
        for rx in range(px0 + 4, px1 - 3, 10):
            draw_rivet(cv, rx, 260)


def draw_slit_frame_and_catwalk(cv: PixelCanvas) -> None:
    """Heavy horizontal brow lintel (y: 46..54) & riveted catwalk lip (y: 126..135) with ichor seepage."""
    # Heavy overhanging brow lintel above observation slit — integrated smoothly inside the vault arch
    for x in range(SLIT_X0 - 4, SLIT_X1 + 5):
        cv.px(x, SLIT_Y0 - 6, C_INK)
        cv.px(x, SLIT_Y0 - 5, C_IRON_LT if x % 8 not in (0, 1) else C_IRON_DK)
        cv.px(x, SLIT_Y0 - 4, C_IRON_DK)
        cv.px(x, SLIT_Y0 - 3, C_OX_DARK if x % 12 != 0 else C_ABYSS)
        cv.px(x, SLIT_Y0 - 2, C_ABYSS)
        cv.px(x, SLIT_Y0 - 1, C_INK)
        cv.px(x, SLIT_Y0, C_INK)
    for rx in range(SLIT_X0, SLIT_X1 + 1, 15):
        draw_rivet(cv, rx, SLIT_Y0 - 4)

    # Vertical heavy ink casing along left & right observation slit jambs
    for x_edge in (SLIT_X0 - 1, SLIT_X1 + 1):
        for y in range(SLIT_Y0 - 1, SLIT_Y1 + 2):
            cv.px(x_edge, y, C_INK)
            cv.px(x_edge + (-1 if x_edge < 240 else 1), y, C_IRON_DK)
            cv.px(x_edge + (-2 if x_edge < 240 else 2), y, C_IRON_LT)
            cv.px(x_edge + (-3 if x_edge < 240 else 3), y, C_INK)

    # Heavy riveted catwalk ledge lip below observation slit (y: 126..135)
    for x in range(18, 463):
        in_opening = OPEN_X0 <= x <= OPEN_X1
        # Crisp bright sill top highlight broken by rust/seepage pits
        h = hash2d(x, 126, 88)
        top_c = C_BONE_MD if (in_opening and h > 0.72) else (C_IRON_LT if h > 0.25 else C_IRON_DK)
        cv.px(x, 126, C_INK)
        cv.px(x, 127, top_c)
        cv.px(x, 128, C_IRON_DK if h > 0.18 else C_OX_DARK)
        # Riveted recessed plate face
        slot = in_opening and (x % 9 in (2, 3, 4))
        cv.px(x, 129, C_ABYSS if slot else C_OX_MID)
        cv.px(x, 130, C_INK if slot else C_OX_DARK)
        cv.px(x, 131, C_ABYSS if slot else C_OX_DARK)
        cv.px(x, 132, C_IRON_DK if (x % 18 not in (0, 1)) else C_OX_DEEP)
        cv.px(x, 133, C_ABYSS)
        cv.px(x, 134, C_OX_DEEP)
        cv.px(x, 135, C_INK)

    # Bolts aligned beneath mullions & evenly along piers
    for bx in list(range(24, 460, 14)):
        draw_rivet(cv, bx, 130)

    # Subtle dried oxblood / ichor seepage pooling along the riveted catwalk ledge (y: 126..135)
    rng = random.Random(12136)
    seep_centers = [96, 108, 128, 154, 173, 198, 218, 237, 246, 263, 289, 309, 332, 353, 371, 386]
    for scx in seep_centers:
        spread = rng.randint(4, 10)
        for dx in range(-spread, spread + 1):
            x = scx + dx
            if not (OPEN_X0 <= x <= OPEN_X1):
                continue
            falloff = 1.0 - abs(dx) / (spread + 1.0)
            depth = int(round(falloff * rng.uniform(3.0, 7.5)))
            for dy in range(depth):
                y = 127 + dy
                if y > 134:
                    break
                if dy == depth - 1 and falloff > 0.65 and rng.random() < 0.36:
                    cv.px(x, y, C_ARTERIAL)
                else:
                    cv.px(x, y, bayer_pick(x, y, C_OX_DEEP, C_ICHOR, clamp(falloff * 1.15, 0.0, 1.0)))


def finalize_silhouette_and_opening(cv: PixelCanvas) -> None:
    """Enforce strictly transparent arena opening (x:56..424, y>=136) and crisp 1px outer ink border."""
    # Guarantee lower central arena opening is 100% transparent alpha=0
    cv.buf[OPEN_Y0:, OPEN_X0 : OPEN_X1 + 1] = -1

    # Crisp 1px #040305 outline around every opaque edge touching transparency
    mask = cv.buf >= 0
    edge = np.zeros_like(mask)
    edge[1:, :] |= mask[1:, :] & ~mask[:-1, :]
    edge[:-1, :] |= mask[:-1, :] & ~mask[1:, :]
    edge[:, 1:] |= mask[:, 1:] & ~mask[:, :-1]
    edge[:, :-1] |= mask[:, :-1] & ~mask[:, 1:]
    # Outer canvas edges
    edge[0, :] |= mask[0, :]
    edge[-1, :] |= mask[-1, :]
    edge[:, 0] |= mask[:, 0]
    edge[:, -1] |= mask[:, -1]
    cv.buf[edge] = C_INK


# ==============================================================================
# BUILD, ASSERT & PREVIEW
# ==============================================================================


def luminance(rgb: tuple[int, int, int]) -> float:
    return 0.2126 * rgb[0] + 0.7152 * rgb[1] + 0.0722 * rgb[2]


def verify_output(out_img: Image.Image) -> dict[str, object]:
    # 1. Exact dimensions & mode
    assert out_img.size == (OUT_W, OUT_H), f"Expected {(OUT_W, OUT_H)}, got {out_img.size}"
    assert out_img.mode == "RGBA", f"Expected RGBA, got {out_img.mode}"

    arr = np.array(out_img)
    alpha_vals = set(int(v) for v in np.unique(arr[:, :, 3]))
    # 2. Strict binary alpha
    assert alpha_vals <= {0, 255}, f"Non-binary alpha values found: {sorted(alpha_vals)}"

    # Check central arena opening is strictly alpha == 0
    # In 2x upscaled coords: x: 56*2..425*2-1 = 112..849, y >= 136*2 = 272
    open_patch = arr[OPEN_Y0 * UPSCALE :, OPEN_X0 * UPSCALE : (OPEN_X1 + 1) * UPSCALE, 3]
    assert np.all(open_patch == 0), f"Arena opening contains non-transparent pixels: {int(np.count_nonzero(open_patch))}"

    # 3. Unique opaque RGB colors <= 16 and strictly inside Visual Bible 02 palette
    opaque_rgb = arr[arr[:, :, 3] == 255][:, :3]
    unique_colors = set(map(tuple, np.unique(opaque_rgb, axis=0).tolist()))
    assert len(unique_colors) <= 16, f"Too many opaque RGB colors: {len(unique_colors)} > 16"
    outside = unique_colors - PALETTE_SET
    assert not outside, f"Colors outside locked Visual Bible 02 palette: {sorted(outside)}"

    # 4. All 7 socket centers have alpha == 255 and average 3x3 luminance < 35
    socket_stats: list[tuple[int, int, int, float]] = []
    for sx, sy in OUT_SOCKETS:
        a = int(arr[sy, sx, 3])
        assert a == 255, f"Socket {(sx, sy)} alpha is {a}, expected 255"
        patch = arr[sy - 1 : sy + 2, sx - 1 : sx + 2, :]
        assert np.all(patch[:, :, 3] == 255), f"Socket {(sx, sy)} 3x3 neighborhood has transparent pixel"
        lums = [luminance((int(p[0]), int(p[1]), int(p[2]))) for p in patch.reshape(-1, 4)]
        mean_lum = sum(lums) / len(lums)
        assert mean_lum < 35.0, f"Socket {(sx, sy)} mean 3x3 luminance {mean_lum:.2f} >= 35.0"
        socket_stats.append((sx, sy, a, mean_lum))

    # Color pixel counts (on 960x540 output)
    color_counts: dict[str, int] = {}
    vals, cnts = np.unique(opaque_rgb, axis=0, return_counts=True)
    count_map = {tuple(v.tolist()): int(c) for v, c in zip(vals, cnts)}
    for hx, rgb in zip(PALETTE_HEX, PALETTE_RGB):
        color_counts[hx] = count_map.get(rgb, 0)

    return {
        "size": out_img.size,
        "mode": out_img.mode,
        "alpha_vals": sorted(alpha_vals),
        "unique_colors": len(unique_colors),
        "opaque_pixels": int(opaque_rgb.shape[0]),
        "socket_stats": socket_stats,
        "color_counts": color_counts,
    }


def load_font(size: int) -> ImageFont.FreeTypeFont | ImageFont.ImageFont:
    for path in (
        "/usr/share/fonts/dejavu-sans-mono-fonts/DejaVuSansMono-Bold.ttf",
        "/usr/share/fonts/dejavu-sans-mono-fonts/DejaVuSansMono.ttf",
        "/usr/share/fonts/liberation-mono/LiberationMono-Bold.ttf",
        "/usr/share/fonts/truetype/dejavu/DejaVuSansMono-Bold.ttf",
    ):
        p = Path(path)
        if p.exists():
            return ImageFont.truetype(str(p), size)
    return ImageFont.load_default()


def build_preview(native_img: Image.Image, out_img: Image.Image, stats: dict[str, object]) -> None:
    """Save 1280x720 annotated preview: full mural on #140B10, 3x crop of 3 bays w/ crosshairs, palette strip."""
    pw, ph = 1280, 720
    canvas = Image.new("RGB", (pw, ph), hex_to_rgb("#0A080C"))
    draw = ImageDraw.Draw(canvas)

    f_title = load_font(15)
    f_med = load_font(12)
    f_sm = load_font(10)

    bg_rgb = hex_to_rgb("#140B10")
    border_rgb = hex_to_rgb("#46454B")
    hi_rgb = hex_to_rgb("#9A9484")
    muted_rgb = hex_to_rgb("#6D6A62")
    cross_rgb = hex_to_rgb("#A63434")

    # Header bar
    draw.rectangle([0, 0, pw, 28], fill=hex_to_rgb("#140B10"))
    draw.line([0, 28, pw, 28], fill=border_rgb, width=1)
    draw.text(
        (16, 6),
        "R12 CONTAINMENT RIB ARCH  |  NON-HUMAN 16-COLOR OBSERVATION GALLERY  |  480x270 -> 960x540 (2x NEAREST)",
        fill=hi_rgb,
        font=f_title,
    )

    # Panel A: Full mural composited over #140B10 backdrop (exact 1.5x of native = 720x405 NEAREST)
    full_comp = Image.new("RGBA", out_img.size, (*bg_rgb, 255))
    full_comp.alpha_composite(out_img)
    full_disp = full_comp.convert("RGB").resize((720, 405), resample=Image.Resampling.NEAREST)
    ax0, ay0 = 16, 46
    draw.text((ax0, ay0 - 14), "FULL MURAL OVER #140B10 BACKDROP  (960x540 displayed at 720x405)", fill=muted_rgb, font=f_sm)
    draw.rectangle([ax0 - 1, ay0 - 1, ax0 + 720, ay0 + 405], outline=border_rgb, width=1)
    canvas.paste(full_disp, (ax0, ay0))

    # Subtle outer tick guides showing central arena transparency region x:56..424, y>=136
    ox_l = ax0 + int(round(56 * 1.5))
    ox_r = ax0 + int(round(424 * 1.5))
    oy_t = ay0 + int(round(136 * 1.5))
    draw.line([ox_l, oy_t, ox_r, oy_t], fill=hex_to_rgb("#4B5A53"), width=1)
    draw.text((ox_l + 6, oy_t + 6), "TRANSPARENT ARENA OPENING (alpha = 0, x:56..424, y>=136)", fill=hex_to_rgb("#4B5A53"), font=f_sm)

    # Panel B: Exact 3x NEAREST zoomed crop of 3 adjacent bays (Bays 2, 3, 4: x=169..311, y=50..136 -> 142x86 native -> 426x258)
    cx0, cy0, cx1, cy1 = 169, 50, 311, 136  # 142 x 86 native px
    zoom_native = Image.new("RGBA", native_img.size, (*bg_rgb, 255))
    zoom_native.alpha_composite(native_img)
    crop_3x = zoom_native.crop((cx0, cy0, cx1, cy1)).convert("RGB").resize(
        ((cx1 - cx0) * 3, (cy1 - cy0) * 3), resample=Image.Resampling.NEAREST
    )
    bx0, by0 = 768, 46
    draw.text((bx0, by0 - 14), "3x NATIVE ZOOM  |  BAYS 2, 3, 4 WITH WATCHINGEYE SOCKET CROSSHAIRS", fill=muted_rgb, font=f_sm)
    draw.rectangle([bx0 - 1, by0 - 1, bx0 + crop_3x.width, by0 + crop_3x.height], outline=border_rgb, width=1)
    canvas.paste(crop_3x, (bx0, by0))

    # Draw crisp socket crosshairs on bays 2, 3, 4 in the 3x zoom crop
    for bay_i in (2, 3, 4):
        sx, sy = NATIVE_SOCKETS[bay_i]
        # Center of upscaled 3x pixel (sx, sy)
        px = bx0 + (sx - cx0) * 3 + 1
        py = by0 + (sy - cy0) * 3 + 1
        r_in, r_out = 5, 18
        draw.line([px - r_out, py, px - r_in, py], fill=cross_rgb, width=1)
        draw.line([px + r_in, py, px + r_out, py], fill=cross_rgb, width=1)
        draw.line([px, py - r_out, px, py - r_in], fill=cross_rgb, width=1)
        draw.line([px, py + r_in, px, py + r_out], fill=cross_rgb, width=1)
        draw.text((px - 22, by0 + 6), f"BAY {bay_i} ({sx},{sy})", fill=hi_rgb, font=f_sm)

    # Panel C: Assertions & Socket Telemetry (right column beneath 3x crop)
    tx0, ty0 = 768, by0 + crop_3x.height + 14
    draw.rectangle([tx0, ty0, tx0 + 496, ty0 + 133], fill=hex_to_rgb("#140B10"), outline=border_rgb, width=1)
    draw.text((tx0 + 10, ty0 + 8), "VERIFICATION TELEMETRY (ALL ASSERTIONS PASS)", fill=hi_rgb, font=f_med)
    draw.text(
        (tx0 + 10, ty0 + 28),
        f"Output: {stats['size'][0]}x{stats['size'][1]} {stats['mode']}  |  Alpha set: {stats['alpha_vals']}  |  Colors: {stats['unique_colors']}/16",
        fill=hex_to_rgb("#4B5A53"),
        font=f_sm,
    )
    draw.text((tx0 + 10, ty0 + 46), f"Opaque px: {stats['opaque_pixels']:,} / {OUT_W * OUT_H:,}  |  Zero AA / Bayer 4x4", fill=muted_rgb, font=f_sm)

    # Socket table (two columns)
    sock_stats: list[tuple[int, int, int, float]] = stats["socket_stats"]  # type: ignore[assignment]
    for i, (osx, osy, oa, lum) in enumerate(sock_stats):
        col = i // 4
        row = i % 4
        draw.text(
            (tx0 + 10 + col * 242, ty0 + 66 + row * 15),
            f"S{i} ({osx:3d},{osy:3d}) a={oa} 3x3L={lum:4.1f} <35",
            fill=hi_rgb,
            font=f_sm,
        )

    # Panel D: Full 16-Color Visual Bible 02 Palette Strip (bottom full width)
    px0, py0 = 16, 474
    draw.rectangle([px0, py0, pw - 16, ph - 14], fill=hex_to_rgb("#140B10"), outline=border_rgb, width=1)
    draw.text(
        (px0 + 12, py0 + 10),
        f"LOCKED VISUAL BIBLE 02 PALETTE  -  {stats['unique_colors']} UNIQUE OPAQUE RGB COLORS (MAX 16)",
        fill=hi_rgb,
        font=f_med,
    )
    color_counts: dict[str, int] = stats["color_counts"]  # type: ignore[assignment]
    total_opaque = max(1, int(stats["opaque_pixels"]))  # type: ignore[arg-type]

    cols = 8
    cell_w = 152
    cell_h = 84
    gx0, gy0 = px0 + 16, py0 + 38
    for i, (hx, name) in enumerate(zip(PALETTE_HEX, PALETTE_NAMES)):
        c_idx = i % cols
        r_idx = i // cols
        sx = gx0 + c_idx * cell_w
        sy = gy0 + r_idx * (cell_h + 10)
        rgb = hex_to_rgb(hx)
        cnt = color_counts[hx]
        pct = 100.0 * cnt / total_opaque
        draw.rectangle([sx, sy, sx + 138, sy + 44], fill=rgb, outline=border_rgb, width=1)
        draw.text((sx + 2, sy + 48), f"{i:02d} {hx} {name}", fill=hi_rgb, font=f_sm)
        draw.text((sx + 2, sy + 62), f"{cnt:6d} px ({pct:4.1f}%)", fill=muted_rgb, font=f_sm)

    PREVIEW_PNG.parent.mkdir(parents=True, exist_ok=True)
    canvas.save(PREVIEW_PNG, format="PNG")


def generate() -> None:
    cv = PixelCanvas(NATIVE_W, NATIVE_H)

    # Layer 1: Recessed observation slit glazed in Bayer 4x4 corpse-fog + fractures
    draw_observation_glass(cv)
    draw_glass_cracks(cv)

    # Layer 2: 7 bespoke asymmetric NON-HUMAN calcified ocular calyces / rib-pods
    for i, (sx, sy) in enumerate(NATIVE_SOCKETS):
        draw_specimen_bay(cv, i, sx, sy)

    # Layer 3: Riveted steel mullions separating the 7 bays + corner gussets
    draw_mullions_and_gussets(cv)

    # Layer 4: Vaulted oxblood-iron arch shell, sweeping bone ribs, brow lintel & catwalk lip
    draw_arch_shell(cv)
    draw_vault_bone_ribs(cv)
    draw_slit_frame_and_catwalk(cv)

    # Layer 5: Enforce transparent central opening (x:56..424, y>=136) + crisp 1px outer ink outline
    finalize_silhouette_and_opening(cv)

    native_img = cv.to_rgba()
    # Upscale EXACTLY 2x NEAREST -> 960x540 RGBA
    out_img = native_img.resize((OUT_W, OUT_H), resample=Image.Resampling.NEAREST)

    stats = verify_output(out_img)

    OUT_PNG.parent.mkdir(parents=True, exist_ok=True)
    out_img.save(OUT_PNG, format="PNG")

    build_preview(native_img, out_img, stats)

    print(f"OK: {OUT_PNG}")
    print(f"Preview: {PREVIEW_PNG}")
    print(f"Size: {stats['size']} {stats['mode']} | Alpha: {stats['alpha_vals']} | Unique RGB: {stats['unique_colors']}/16")
    print(f"Opaque pixels: {stats['opaque_pixels']}")
    for sx, sy, a, lum in stats["socket_stats"]:  # type: ignore[union-attr]
        print(f"  Socket ({sx:3d}, {sy:3d}): alpha={a}, mean_3x3_lum={lum:.2f}")


if __name__ == "__main__":
    generate()
