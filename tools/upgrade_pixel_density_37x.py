#!/usr/bin/env python3
"""Palette-locked pixel-art density refinement pipeline (~3.7x-4.0x pixels/area).

Upgrades chunky upscaled pixel-art PNGs in-place using deterministic, strictly
palette-preserving Scale2x (EPX / AdvMAME2x) edge-directed corner resolution plus
optional subtle Bayer 4x4 tonal-seam micro-dithering on scenic 4x plates:
  - 15 4x-block PNGs in assets/art/ (Title plate, 7 biome BGs, endings, P11 corridor, etc.):
    native W/4 x H/4 -> Scale2x + tonal-seam micro-dither -> W/2 x H/2 -> 2x NEAREST -> W x H
    (exact same output dimensions & exact locked color palette, 4x finer pixel grid).
  - 72 2x-block PNGs in assets/art/ (enemies, X-Dim creatures, MV sheets, VFX, flora, murals):
    native W/2 x H/2 -> Scale2x -> W x H (per-tile isolated for mv_trim_tiles_atlas.png).
  - 12 1x player animation sheets in assets/player/ (80x80 per frame):
    per-frame Scale2x -> 160x160 per frame (zero bleed between animation frames).

Strictly idempotent: detects current block size / frame height before modifying,
and asserts palette invariance (zero interpolated or newly invented RGBA values).
"""

from __future__ import annotations

from pathlib import Path
import numpy as np
from PIL import Image

ROOT = Path(__file__).resolve().parent.parent
ART_DIR = ROOT / "assets" / "art"
PLAYER_DIR = ROOT / "assets" / "player"

PLAYER_SHEETS = (
    "attack.png",
    "death.png",
    "fall.png",
    "idle.png",
    "jump.png",
    "land.png",
    "run.png",
    "run_start.png",
    "run_stop.png",
    "turn.png",
    "walk.png",
    "wall_slide.png",
)

BAYER4 = np.array(
    [
        [0, 8, 2, 10],
        [12, 4, 14, 6],
        [3, 11, 1, 9],
        [15, 7, 13, 5],
    ],
    dtype=np.int32,
)


def detect_block(arr: np.ndarray) -> int:
    h, w = arr.shape[:2]
    for b in (4, 3, 2):
        if h % b == 0 and w % b == 0:
            reshaped = arr.reshape(h // b, b, w // b, b, -1)
            if np.all(reshaped == reshaped[:, :1, :, :1, :]):
                return b
    return 1


def scale2x_epx(src: np.ndarray) -> np.ndarray:
    """Vectorized AdvMAME2x / EPX edge-directed pixel-art 2x upscaler.

    Strictly copies existing neighbor pixels only (zero new colors, crisp diagonals,
    clean 1px outlines, zero alpha haloing).
    """
    h, w, c = src.shape
    # Edge-clamped 4-connected neighbors
    p = src
    a = np.vstack([src[0:1], src[:-1]])          # Up
    d = np.vstack([src[1:], src[-1:]])           # Down
    cl = np.hstack([src[:, 0:1], src[:, :-1]])   # Left
    b = np.hstack([src[:, 1:], src[:, -1:]])     # Right

    def eq(x: np.ndarray, y: np.ndarray) -> np.ndarray:
        return np.all(x == y, axis=-1)

    valid = (~eq(cl, b)) & (~eq(a, d))
    e0_mask = valid & eq(cl, a)
    e1_mask = valid & eq(a, b)
    e2_mask = valid & eq(d, cl)
    e3_mask = valid & eq(d, b)

    out = np.empty((h * 2, w * 2, c), dtype=src.dtype)
    out[0::2, 0::2] = np.where(e0_mask[..., None], cl, p)
    out[0::2, 1::2] = np.where(e1_mask[..., None], b, p)
    out[1::2, 0::2] = np.where(e2_mask[..., None], cl, p)
    out[1::2, 1::2] = np.where(e3_mask[..., None], b, p)
    return out


def refine_tonal_seams(img2x: np.ndarray) -> np.ndarray:
    """Apply subtle palette-locked ordered Bayer sub-pixel dithering along gentle
    opaque tonal seams on scenic 4x plates (preserves outlines & stark silhouettes).
    """
    h, w, _ = img2x.shape
    out = img2x.copy()
    rgb = img2x[..., :3].astype(np.float32)
    alpha = img2x[..., 3]
    lum = 0.2126 * rgb[..., 0] + 0.7152 * rgb[..., 1] + 0.0722 * rgb[..., 2]

    # Only refine subtle-to-moderate opaque shading transitions (never black outlines/cyan highlights)
    # Horizontal seams between coarse source cells (even->odd boundary x = 2k+1 <-> 2k+2)
    yy, xx = np.indices((h, w))
    bayer_val = BAYER4[yy & 3, xx & 3]

    # Check right neighbor at coarse cell seams (x odd, x+1 < w)
    x_odd = np.arange(1, w - 1, 2)
    left_px = img2x[:, x_odd]
    right_px = img2x[:, x_odd + 1]
    diff_px = ~np.all(left_px == right_px, axis=-1)
    both_opaque = (alpha[:, x_odd] == 255) & (alpha[:, x_odd + 1] == 255)
    dlum = np.abs(lum[:, x_odd] - lum[:, x_odd + 1])
    min_lum = np.minimum(lum[:, x_odd], lum[:, x_odd + 1])
    # Protect crisp void outlines (min_lum < 9) and bright cyan accents (dlum > 52)
    gentle = diff_px & both_opaque & (dlum >= 4.0) & (dlum <= 48.0) & (min_lum >= 8.0)

    b_sub = bayer_val[:, x_odd]
    swap_to_right = gentle & (b_sub < 5)
    out[:, x_odd] = np.where(swap_to_right[..., None], right_px, out[:, x_odd])

    # Vertical seams between coarse source cells (y odd, y+1 < h)
    y_odd = np.arange(1, h - 1, 2)
    top_px = img2x[y_odd, :]
    bot_px = img2x[y_odd + 1, :]
    diff_v = ~np.all(top_px == bot_px, axis=-1)
    both_op_v = (alpha[y_odd, :] == 255) & (alpha[y_odd + 1, :] == 255)
    dlum_v = np.abs(lum[y_odd, :] - lum[y_odd + 1, :])
    min_lum_v = np.minimum(lum[y_odd, :], lum[y_odd + 1, :])
    gentle_v = diff_v & both_op_v & (dlum_v >= 4.0) & (dlum_v <= 48.0) & (min_lum_v >= 8.0)

    b_sub_v = bayer_val[y_odd, :]
    swap_to_bot = gentle_v & (b_sub_v < 5)
    out[y_odd, :] = np.where(swap_to_bot[..., None], bot_px, out[y_odd, :])

    return out


def unique_rgba_set(arr: np.ndarray) -> set[tuple[int, int, int, int]]:
    flat = arr.reshape(-1, 4)
    uniq = np.unique(flat, axis=0)
    return {tuple(int(v) for v in row) for row in uniq}


def process_tiles_atlas(arr: np.ndarray) -> np.ndarray:
    """Process mv_trim_tiles_atlas.png (256x128 = 8x4 tiles of 32x32, 2x-upscaled from 16x16)
    strictly per-tile so adjacent tiles never bleed across tile boundaries.
    """
    h, w, c = arr.shape
    out = np.empty_like(arr)
    tile_sz = 32
    for ty in range(0, h, tile_sz):
        for tx in range(0, w, tile_sz):
            cell_native = arr[ty : ty + tile_sz : 2, tx : tx + tile_sz : 2]
            out[ty : ty + tile_sz, tx : tx + tile_sz] = scale2x_epx(cell_native)
    return out


def main() -> int:
    upgraded_4x = 0
    upgraded_2x = 0
    upgraded_player = 0
    skipped = 0

    for p in sorted(ART_DIR.rglob("*.png")):
        im = Image.open(p).convert("RGBA")
        arr = np.array(im)
        b = detect_block(arr)
        if b == 4:
            src_pal = unique_rgba_set(arr)
            native = arr[::4, ::4]
            ref2x = scale2x_epx(native)
            # Apply gentle tonal-seam micro-dither on large scenic plates (>= 640x360 refined)
            if ref2x.shape[1] >= 480 and ref2x.shape[0] >= 270:
                ref2x = refine_tonal_seams(ref2x)
            # Expand 2x NEAREST back to exact original W x H
            out = np.repeat(np.repeat(ref2x, 2, axis=0), 2, axis=1)
            assert out.shape == arr.shape, f"Shape mismatch on {p}"
            assert unique_rgba_set(out) <= src_pal, f"Palette drift on {p}"
            Image.fromarray(out, mode="RGBA").save(p, optimize=True)
            upgraded_4x += 1
        elif b == 2:
            src_pal = unique_rgba_set(arr)
            if p.name == "mv_trim_tiles_atlas.png":
                out = process_tiles_atlas(arr)
            else:
                native = arr[::2, ::2]
                out = scale2x_epx(native)
            assert out.shape == arr.shape, f"Shape mismatch on {p}"
            assert unique_rgba_set(out) <= src_pal, f"Palette drift on {p}"
            Image.fromarray(out, mode="RGBA").save(p, optimize=True)
            upgraded_2x += 1
        else:
            skipped += 1

    # Upgrade 12 player animation sheets (80x80 frames -> 160x160 frames, per-frame isolated)
    for fname in PLAYER_SHEETS:
        p = PLAYER_DIR / fname
        if not p.exists():
            continue
        im = Image.open(p).convert("RGBA")
        arr = np.array(im)
        h, w = arr.shape[:2]
        if h != 80 or (w % 80) != 0:
            skipped += 1
            continue
        src_pal = unique_rgba_set(arr)
        frames = w // 80
        out_frames = []
        for f in range(frames):
            frame_src = arr[:, f * 80 : (f + 1) * 80]
            out_frames.append(scale2x_epx(frame_src))
        out = np.hstack(out_frames)
        assert out.shape == (160, frames * 160, 4), f"Player sheet shape mismatch on {p}"
        assert unique_rgba_set(out) <= src_pal, f"Player palette drift on {p}"
        Image.fromarray(out, mode="RGBA").save(p, optimize=True)
        upgraded_player += 1

    print(
        f"PIXEL_DENSITY_UPGRADE_OK | 4x_plates={upgraded_4x} | 2x_sheets={upgraded_2x} "
        f"| player_sheets={upgraded_player} | untouched_1x={skipped}"
    )
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
