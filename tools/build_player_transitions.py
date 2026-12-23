#!/usr/bin/env python3
"""Build Silksong-style player transition strips from existing walk/run sprites.

Outputs (80x80 RGBA cells, feet anchored at y=77, crisp binary alpha {0,255}):
  - assets/player/run_start.png  (240x80, 3f)
  - assets/player/run_stop.png   (240x80, 3f)
  - assets/player/turn.png       (160x80, 2f)
  - assets/player/land.png       (160x80, 2f)
"""
from __future__ import annotations

from collections import deque
from pathlib import Path
from typing import Callable

import numpy as np
from PIL import Image, ImageDraw

ROOT = Path(__file__).resolve().parent.parent
PLAYER_DIR = ROOT / "assets" / "player"
PREVIEW_PATH = Path(
    "/home/dharmishthantal/.gemini/antigravity/brain/"
    "d6729936-c369-45cb-a363-c9d4b338ca2/scratch/"
    "phase1_player_transitions_preview.png"
)

CELL = 80
TARGET_MAX_Y = 77

# Exact dark plum-charcoal cloak & accent tones sampled from walk/run strips
OUTLINE = (0, 0, 0, 255)
CLOAK_DARK = (21, 16, 22, 255)      # #151016
CLOAK_MID = (32, 27, 33, 255)       # #201B21
CLOAK_LIGHT = (35, 30, 36, 255)     # #231E24
CLOAK_RIM = (43, 36, 44, 255)       # #2B242C
POLE_CORE = (36, 30, 38, 255)       # #241E26
CHAIN_COL = (18, 13, 19, 255)       # #120D13
CYAN_WAKE = (56, 245, 255, 255)     # #38F5FF
CYAN_DIM = (54, 184, 188, 255)      # #36B8BC
CYAN_EYE = (84, 226, 220, 255)      # matches walk/run cyan eye glint


def load_frames(name: str) -> list[np.ndarray]:
    img = Image.open(PLAYER_DIR / f"{name}.png").convert("RGBA")
    arr = np.array(img, dtype=np.uint8)
    count = arr.shape[1] // CELL
    return [arr[:, i * CELL : (i + 1) * CELL].copy() for i in range(count)]


def binarize_alpha(arr: np.ndarray) -> np.ndarray:
    out = arr.copy()
    mask = out[:, :, 3] >= 128
    out[:, :, 3] = np.where(mask, 255, 0).astype(np.uint8)
    out[~mask, :3] = 0
    return out


def extract_lantern_patches(walk2: np.ndarray) -> tuple[np.ndarray, np.ndarray]:
    """Copy exact outer & inner cyan lanterns verbatim from walk[2]."""
    outer = walk2[41:55, 4:15].copy()
    # Trim inner lantern corner touching top-right of outer crop
    outer[0:2, 10:] = 0
    outer[2:4, 10:] = 0
    outer = binarize_alpha(outer)

    inner = walk2[33:44, 13:25].copy()
    # Trim outer lantern edge at bottom-left of inner crop
    inner[10:, 0:2] = 0
    inner = binarize_alpha(inner)
    return outer, inner


def extract_body(frame: np.ndarray, extra_keep_boxes: list[tuple[int, int, int, int]] | None = None) -> np.ndarray:
    """Isolate character body + hat + cloak + legs + right spear tip, stripping left rig."""
    src = binarize_alpha(frame)
    a = src[:, :, 3] > 0
    # Cut left pole/chains/lanterns cleanly outside body silhouette
    cut = np.zeros_like(a)
    cut[0:44, 0:26] = True
    cut[44:56, 0:16] = True
    # Keep back leg in run[0] (y>=58, x>=12) and any cloak tail pixels
    mask = a & (~cut)

    # Keep only components attached to torso or inside right spear tip / back leg regions
    h, w = mask.shape
    visited = np.zeros_like(mask)
    keep = np.zeros_like(mask)
    seeds = [(40, 35), (42, 40), (38, 45), (35, 38)]
    if extra_keep_boxes:
        for x0, y0, x1, y1 in extra_keep_boxes:
            box = mask[y0:y1, x0:x1]
            keep[y0:y1, x0:x1] |= box
    # Also retain bottom-right spear tip pixels connected near the right side
    keep[52:74, 58:80] |= mask[52:74, 58:80]

    q: deque[tuple[int, int]] = deque()
    for sx, sy in seeds:
        if 0 <= sx < w and 0 <= sy < h and mask[sy, sx] and not visited[sy, sx]:
            visited[sy, sx] = True
            q.append((sx, sy))
    # Also seed from largest opaque pixel in hat/head/feet region
    for y0, y1, x0, x1 in [(6, 22, 30, 62), (62, 78, 12, 66)]:
        ys, xs = np.where(mask[y0:y1, x0:x1])
        for ry, rx in zip(ys, xs):
            px, py = x0 + int(rx), y0 + int(ry)
            if not visited[py, px]:
                visited[py, px] = True
                q.append((px, py))

    while q:
        x, y = q.popleft()
        keep[y, x] = True
        for nx, ny in ((x - 1, y), (x + 1, y), (x, y - 1), (x, y + 1)):
            if 0 <= nx < w and 0 <= ny < h and mask[ny, nx] and not visited[ny, nx]:
                visited[ny, nx] = True
                q.append((nx, ny))

    # Strip any isolated pole stub sticking far left above shoulder (y<28, x<30)
    keep[0:28, 0:29] = False
    out = np.zeros_like(src)
    out[keep] = src[keep]
    return out


def shear_rows(arr: np.ndarray, dx_fn: Callable[[int], int]) -> np.ndarray:
    """Integer row-wise horizontal shear keeping edges crisp (zero resampling)."""
    h, w, _ = arr.shape
    out = np.zeros_like(arr)
    for y in range(h):
        dx = int(round(dx_fn(y)))
        for x in range(w):
            if arr[y, x, 3] > 0:
                nx = x + dx
                if 0 <= nx < w:
                    out[y, nx] = arr[y, x]
    # Close accidental 1px internal vertical holes introduced by adjacent 2px jumps
    a = out[:, :, 3] > 0
    for y in range(1, h - 1):
        for x in range(1, w - 1):
            if not a[y, x] and a[y, x - 1] and a[y, x + 1] and a[y - 1, x] and a[y + 1, x]:
                out[y, x] = out[y, x - 1]
    return out


def scale_anchored(arr: np.ndarray, sx: float, sy: float, anchor_x: float = 40.0, target_max_y: int = TARGET_MAX_Y) -> np.ndarray:
    """NEAREST-only scaling anchored strictly to (anchor_x, target_max_y)."""
    src = binarize_alpha(arr)
    ys, xs = np.where(src[:, :, 3] > 0)
    x0, x1 = int(xs.min()), int(xs.max())
    y0, y1 = int(ys.min()), int(ys.max())
    crop = Image.fromarray(src[y0 : y1 + 1, x0 : x1 + 1], mode="RGBA")
    nw = max(1, int(round(crop.width * sx)))
    nh = max(1, int(round(crop.height * sy)))
    resized = crop.resize((nw, nh), Image.Resampling.NEAREST)
    ra = binarize_alpha(np.array(resized, dtype=np.uint8))

    ox = int(round(anchor_x - (anchor_x - x0) * sx))
    oy = target_max_y - (nh - 1)

    canvas = np.zeros((CELL, CELL, 4), dtype=np.uint8)
    for y in range(nh):
        dy = oy + y
        if not (0 <= dy < CELL):
            continue
        for x in range(nw):
            dx = ox + x
            if 0 <= dx < CELL and ra[y, x, 3] > 0:
                canvas[dy, dx] = ra[y, x]
    return canvas


def anchor_max_y(arr: np.ndarray, target_max_y: int = TARGET_MAX_Y) -> np.ndarray:
    ys = np.where(arr[:, :, 3] > 0)[0]
    if len(ys) == 0:
        return arr
    shift = target_max_y - int(ys.max())
    if shift == 0:
        return arr
    out = np.zeros_like(arr)
    for y in range(CELL):
        ny = y + shift
        if 0 <= ny < CELL:
            out[ny] = arr[y]
    return out


def bresenham(x0: int, y0: int, x1: int, y1: int) -> list[tuple[int, int]]:
    pts: list[tuple[int, int]] = []
    dx, dy = abs(x1 - x0), -abs(y1 - y0)
    sx = 1 if x0 < x1 else -1
    sy = 1 if y0 < y1 else -1
    err = dx + dy
    x, y = x0, y0
    while True:
        pts.append((x, y))
        if x == x1 and y == y1:
            break
        e2 = 2 * err
        if e2 >= dy:
            err += dy
            x += sx
        if e2 <= dx:
            err += dx
            y += sy
    return pts


def draw_cloak_patch(
    arr: np.ndarray,
    poly: list[tuple[int, int]],
    behind: bool = True,
    rim_edge: str = "top",
) -> np.ndarray:
    """Extend cloak silhouette seamlessly with tattered shading and exterior-only outline."""
    base_solid = arr[:, :, 3] > 0
    layer = Image.new("RGBA", (CELL, CELL), (0, 0, 0, 0))
    ImageDraw.Draw(layer).polygon(poly, fill=CLOAK_MID)
    la = np.array(layer, dtype=np.uint8)
    patch_solid = la[:, :, 3] > 0
    # Only shade newly added pixels when compositing behind, or all patch pixels when in front
    draw_mask = patch_solid & (~base_solid) if behind else patch_solid
    combined = base_solid | patch_solid

    ys, xs = np.where(patch_solid)
    if len(ys):
        ymid = int(np.median(ys))
        for y, x in zip(ys, xs):
            if not draw_mask[y, x]:
                continue
            # Outline ONLY on true exterior boundary of combined silhouette (no internal seam!)
            is_ext_edge = (
                y == 0 or y == CELL - 1 or x == 0 or x == CELL - 1
                or not combined[y - 1, x] or not combined[y + 1, x]
                or not combined[y, x - 1] or not combined[y, x + 1]
            )
            if is_ext_edge:
                la[y, x] = OUTLINE
            elif rim_edge == "top" and y >= 2 and (not combined[y - 1, x] or not combined[y - 2, x]):
                la[y, x] = CLOAK_RIM
            elif rim_edge == "right" and x + 2 < CELL and (not combined[y, x + 1] or not combined[y, x + 2]):
                la[y, x] = CLOAK_RIM
            elif y > ymid + 1:
                la[y, x] = CLOAK_DARK if (x + y) % 3 != 0 else CLOAK_MID
            else:
                la[y, x] = CLOAK_LIGHT if (x + y) % 4 == 0 else CLOAK_MID

    out = arr.copy()
    out[draw_mask] = la[draw_mask]
    return binarize_alpha(out)


def draw_rig_behind(
    body: np.ndarray,
    pole_top: tuple[int, int],
    pole_shoulder: tuple[int, int],
    outer_patch: np.ndarray,
    outer_pos: tuple[int, int],
    inner_patch: np.ndarray,
    inner_pos: tuple[int, int],
    wake_pts: list[tuple[int, int, tuple[int, int, int, int]]] | None = None,
) -> np.ndarray:
    """Render unbroken polearm shaft + chains + verbatim lanterns strictly behind body."""
    rig = np.zeros((CELL, CELL, 4), dtype=np.uint8)

    # Diagonal polearm shaft (1px dark outline edge + 1px core highlight)
    ppts = bresenham(pole_top[0], pole_top[1], pole_shoulder[0], pole_shoulder[1])
    for x, y in ppts:
        if 0 <= x < CELL and 0 <= y < CELL:
            rig[y, x] = OUTLINE
        if 0 <= x < CELL and 0 <= y + 1 < CELL:
            rig[y + 1, x] = POLE_CORE

    # Interpolate chain anchors cleanly along the pole line so chains always touch pole
    def pole_pt(t: float) -> tuple[int, int]:
        return (
            int(round(pole_top[0] + (pole_shoulder[0] - pole_top[0]) * t)),
            int(round(pole_top[1] + (pole_shoulder[1] - pole_top[1]) * t)),
        )

    outer_attach = pole_pt(0.08)
    inner_attach = pole_pt(0.42)
    outer_hook = (outer_pos[0] + 6, outer_pos[1])
    inner_hook = (inner_pos[0] + 6, inner_pos[1])

    for a_pt, b_pt in ((outer_attach, outer_hook), (inner_attach, inner_hook)):
        for x, y in bresenham(a_pt[0], a_pt[1], b_pt[0], b_pt[1]):
            if 0 <= x < CELL and 0 <= y < CELL:
                rig[y, x] = CHAIN_COL

    # Stamp verbatim lanterns (opaque pixels only)
    for patch, (px, py) in ((outer_patch, outer_pos), (inner_patch, inner_pos)):
        ph, pw, _ = patch.shape
        for y in range(ph):
            dy = py + y
            if not (0 <= dy < CELL):
                continue
            for x in range(pw):
                dx = px + x
                if 0 <= dx < CELL and patch[y, x, 3] > 0:
                    rig[dy, dx] = patch[y, x]

    # Optional crisp 1px cyan wake/arc dots
    if wake_pts:
        for x, y, col in wake_pts:
            if 0 <= x < CELL and 0 <= y < CELL:
                rig[y, x] = col

    # Composite body ON TOP of rig so shoulder/cloak cleanly occlude shaft behind
    out = Image.fromarray(rig, mode="RGBA")
    out.alpha_composite(Image.fromarray(body, mode="RGBA"))
    return binarize_alpha(np.array(out, dtype=np.uint8))


def stamp_eyes(arr: np.ndarray, x: int, y: int) -> np.ndarray:
    """Replace blurred/compressed cyan head pixels with one crisp vertical eye slit."""
    out = arr.copy()
    # Clear old cyan eye pixels inside the head window to avoid doubled blobs
    for py in range(max(0, y - 3), min(CELL, y + 7)):
        for px in range(max(0, x - 5), min(CELL, x + 6)):
            r, g, b, a = out[py, px]
            if a > 0 and b > 120 and g > 120 and r < 140:
                out[py, px] = CLOAK_DARK
    pts = [
        (x, y, CYAN_WAKE),
        (x + 1, y, CYAN_EYE),
        (x, y + 2, CYAN_EYE),
        (x + 1, y + 2, CYAN_DIM),
        (x, y + 3, CYAN_DIM),
        (x + 1, y + 3, CYAN_DIM),
    ]
    for px, py, col in pts:
        if 0 <= px < CELL and 0 <= py < CELL:
            out[py, px] = col
    return out


def remove_stray_specks(arr: np.ndarray, protected: set[tuple[int, int]] | None = None) -> np.ndarray:
    """Drop accidental 1px isolated orphan pixels (outside intentional cyan wake dots)."""
    out = arr.copy()
    a = out[:, :, 3] > 0
    prot = protected or set()
    for y in range(CELL):
        for x in range(CELL):
            if not a[y, x] or (x, y) in prot:
                continue
            # Keep if any 8-neighbor is opaque
            y0, y1 = max(0, y - 1), min(CELL, y + 2)
            x0, x1 = max(0, x - 1), min(CELL, x + 2)
            if int(a[y0:y1, x0:x1].sum()) <= 1:
                out[y, x] = 0
    return out


def build_strips() -> dict[str, list[np.ndarray]]:
    walk = load_frames("walk")
    run = load_frames("run")
    walk0, walk2 = walk[0], walk[2]
    run0, run1 = run[0], run[1]

    outer_l, inner_l = extract_lantern_patches(walk2)
    b_walk0 = extract_body(walk0)
    b_walk2 = extract_body(walk2)
    b_run0 = extract_body(run0, extra_keep_boxes=[(12, 60, 26, 70)])
    b_run1 = extract_body(run1)

    # --- run_start (3f) ---
    # f0: Forward anticipation crouch (+3.5px upper shear, ~94% height dip, cloak trailing left)
    rs0 = scale_anchored(b_walk2, sx=1.02, sy=0.94, anchor_x=40.0)
    rs0 = shear_rows(rs0, lambda y: 3.5 * max(0.0, (58 - y) / 48.0))
    rs0 = draw_cloak_patch(rs0, [(16, 61), (26, 52), (34, 46), (37, 58), (30, 62), (24, 59), (20, 63)], behind=True)
    rs0 = anchor_max_y(rs0)
    rs0 = stamp_eyes(rs0, 48, 19)
    rs0 = draw_rig_behind(rs0, (7, 13), (35, 36), outer_l, (4, 44), inner_l, (14, 37))

    # f1: Explosive push-off (run[0] back leg thrust, forward lean, cloak trailing + 3 cyan wake px)
    rs1 = shear_rows(b_run0, lambda y: 2.0 * max(0.0, (52 - y) / 46.0))
    rs1 = draw_cloak_patch(rs1, [(13, 57), (22, 48), (33, 44), (36, 56), (26, 59), (19, 55)], behind=True)
    rs1 = anchor_max_y(rs1)
    rs1 = stamp_eyes(rs1, 49, 15)
    wake_rs1 = [
        (0, 44, CYAN_DIM),
        (1, 46, CYAN_WAKE),
        (11, 37, CYAN_WAKE),
    ]
    rs1 = draw_rig_behind(rs1, (6, 9), (33, 32), outer_l, (2, 40), inner_l, (12, 32), wake_rs1)
    rs1 = remove_stray_specks(rs1, {(x, y) for x, y, _ in wake_rs1})

    # f2: Driving lean into run stride (run[1] forward drive, flared cloak + 2 cyan wake px)
    rs2 = shear_rows(b_run1, lambda y: 2.0 * max(0.0, (54 - y) / 48.0))
    rs2 = draw_cloak_patch(rs2, [(14, 59), (23, 49), (33, 44), (35, 57), (25, 61), (19, 57)], behind=True)
    rs2 = anchor_max_y(rs2)
    rs2 = stamp_eyes(rs2, 49, 15)
    wake_rs2 = [
        (1, 45, CYAN_WAKE),
        (11, 36, CYAN_DIM),
    ]
    rs2 = draw_rig_behind(rs2, (6, 8), (33, 31), outer_l, (3, 41), inner_l, (13, 33), wake_rs2)
    rs2 = remove_stray_specks(rs2, {(x, y) for x, y, _ in wake_rs2})

    # --- run_stop (3f) ---
    # f0: Sharp heel-dig brake (-5px backward upper shear, lead foot braced, cloak billowed RIGHT, lanterns swung forward)
    st0 = shear_rows(b_walk0, lambda y: -5.0 * max(0.0, (56 - y) / 48.0))
    # Forward-billowed cloak hem wrapping right from inertia (seamless tattered swallowtails)
    st0 = draw_cloak_patch(
        st0,
        [(46, 45), (56, 47), (64, 51), (59, 55), (62, 59), (54, 57), (50, 62), (45, 58)],
        behind=False,
        rim_edge="right",
    )
    st0 = anchor_max_y(st0)
    st0 = stamp_eyes(st0, 42, 15)
    st0 = draw_rig_behind(st0, (12, 7), (33, 31), outer_l, (9, 42), inner_l, (19, 34))

    # f1: Recoil upright (-2px residual lean, 2px lower settle, cloak settling forward-down)
    st1 = scale_anchored(b_walk2, sx=1.0, sy=0.97, anchor_x=40.0)
    st1 = shear_rows(st1, lambda y: -2.0 * max(0.0, (54 - y) / 46.0))
    st1 = draw_cloak_patch(
        st1,
        [(46, 48), (54, 51), (59, 56), (55, 59), (52, 62), (46, 59)],
        behind=False,
        rim_edge="right",
    )
    st1 = anchor_max_y(st1)
    st1 = stamp_eyes(st1, 43, 17)
    st1 = draw_rig_behind(st1, (10, 9), (33, 33), outer_l, (7, 42), inner_l, (17, 34))

    # f2: Clean settle into upright idle silhouette matching walk/run scale (vertical damped lanterns)
    st2 = anchor_max_y(b_walk2.copy())
    st2 = stamp_eyes(st2, 45, 15)
    st2 = draw_rig_behind(st2, (9, 8), (33, 32), outer_l, (5, 42), inner_l, (14, 34))

    # --- turn (2f) ---
    # f0: Taut mid-stride pivot (coiled narrowed torso sx=0.80 + wide cloak whip flare left + cyan lantern arc)
    tn0 = scale_anchored(b_walk2, sx=0.80, sy=0.98, anchor_x=41.0)
    tn0 = draw_cloak_patch(
        tn0,
        [(13, 52), (18, 45), (27, 40), (37, 42), (38, 60), (31, 58), (27, 63), (22, 57), (16, 61), (19, 54)],
        behind=True,
    )
    tn0 = anchor_max_y(tn0)
    tn0 = stamp_eyes(tn0, 44, 16)
    wake_tn0 = [
        (1, 43, CYAN_DIM),
        (1, 46, CYAN_WAKE),
        (2, 49, CYAN_WAKE),
        (11, 38, CYAN_DIM),
    ]
    tn0 = draw_rig_behind(tn0, (12, 7), (35, 31), outer_l, (3, 42), inner_l, (13, 34), wake_tn0)
    tn0 = remove_stray_specks(tn0, {(x, y) for x, y, _ in wake_tn0})

    # f1: Snap-out lean into new facing direction (forward weight transfer, sweeping cloak behind)
    tn1 = shear_rows(b_run1, lambda y: 3.0 * max(0.0, (52 - y) / 46.0))
    tn1 = draw_cloak_patch(
        tn1,
        [(12, 56), (20, 48), (32, 44), (36, 56), (27, 61), (19, 58), (14, 62)],
        behind=True,
    )
    tn1 = anchor_max_y(tn1)
    tn1 = stamp_eyes(tn1, 50, 15)
    wake_tn1 = [
        (1, 44, CYAN_WAKE),
        (11, 36, CYAN_WAKE),
    ]
    tn1 = draw_rig_behind(tn1, (6, 8), (34, 31), outer_l, (3, 41), inner_l, (12, 33), wake_tn1)
    tn1 = remove_stray_specks(tn1, {(x, y) for x, y, _ in wake_tn1})

    # --- land (2f) ---
    # f0: Compressed landing squash (~88% height anchored strictly at y=77, skirt flared 4px wider, lanterns -3px down)
    ld0 = scale_anchored(b_walk2, sx=1.08, sy=0.88, anchor_x=40.0)
    ld0 = draw_cloak_patch(ld0, [(16, 62), (24, 52), (34, 48), (36, 61), (27, 60), (22, 64)], behind=True)
    ld0 = draw_cloak_patch(ld0, [(45, 48), (55, 52), (63, 62), (56, 60), (52, 64), (44, 61)], behind=True, rim_edge="right")
    ld0 = anchor_max_y(ld0)
    ld0 = stamp_eyes(ld0, 46, 22)
    ld0 = draw_rig_behind(ld0, (6, 17), (33, 39), outer_l, (3, 45), inner_l, (15, 37))

    # f1: Elastic recovery (~96% height anchored strictly at y=77, cloak settling, lanterns +2px up from squash)
    ld1 = scale_anchored(b_walk2, sx=1.03, sy=0.96, anchor_x=40.0)
    ld1 = draw_cloak_patch(ld1, [(19, 62), (26, 52), (35, 48), (37, 61), (28, 60), (24, 63)], behind=True)
    ld1 = draw_cloak_patch(ld1, [(45, 48), (54, 52), (60, 62), (53, 60), (50, 63), (44, 61)], behind=True, rim_edge="right")
    ld1 = anchor_max_y(ld1)
    ld1 = stamp_eyes(ld1, 45, 18)
    ld1 = draw_rig_behind(ld1, (8, 12), (33, 35), outer_l, (4, 43), inner_l, (14, 35))

    return {
        "run_start": [rs0, rs1, rs2],
        "run_stop": [st0, st1, st2],
        "turn": [tn0, tn1],
        "land": [ld0, ld1],
    }


def save_strip_and_verify(name: str, frames: list[np.ndarray]) -> list[tuple[int, int, int, int]]:
    strip = np.zeros((CELL, CELL * len(frames), 4), dtype=np.uint8)
    stats: list[tuple[int, int, int, int]] = []
    for i, f in enumerate(frames):
        f = binarize_alpha(f)
        alphas = set(int(v) for v in np.unique(f[:, :, 3]))
        assert alphas.issubset({0, 255}), f"{name}[{i}] has non-binary alpha: {alphas}"
        ys, xs = np.where(f[:, :, 3] > 0)
        assert len(ys) > 0, f"{name}[{i}] is empty"
        min_x, max_x, min_y, max_y = int(xs.min()), int(xs.max()), int(ys.min()), int(ys.max())
        assert 77 <= max_y <= 79, f"{name}[{i}] feet max_y={max_y} out of 77..79"
        stats.append((min_x, min_y, max_x, max_y))
        strip[:, i * CELL : (i + 1) * CELL] = f
    out_path = PLAYER_DIR / f"{name}.png"
    Image.fromarray(strip, mode="RGBA").save(out_path)
    return stats


def build_preview(strips: dict[str, list[np.ndarray]]) -> None:
    scale = 4
    cw, ch = CELL * scale, CELL * scale
    order = ["run_start", "run_stop", "turn", "land"]
    max_cols = max(len(strips[k]) for k in order)
    pad = 16
    label_h = 26
    sheet_w = pad + max_cols * (cw + pad)
    sheet_h = pad + len(order) * (ch + label_h + pad)
    sheet = Image.new("RGBA", (sheet_w, sheet_h), (19, 13, 20, 255))  # #130D14
    draw = ImageDraw.Draw(sheet)

    for r, name in enumerate(order):
        frames = strips[name]
        for c, f in enumerate(frames):
            x0 = pad + c * (cw + pad)
            y0 = pad + r * (ch + label_h + pad) + label_h
            # Slightly lighter slate backing tile for clear dark-cloak silhouette readability
            draw.rectangle([x0, y0, x0 + cw - 1, y0 + ch - 1], fill=(38, 28, 42, 255), outline=(74, 58, 78, 255))
            # y = 78 ground baseline guide (red-coral 1px line)
            draw.line([(x0, y0 + 78 * scale), (x0 + cw - 1, y0 + 78 * scale)], fill=(210, 72, 72, 255), width=2)
            big = Image.fromarray(f, mode="RGBA").resize((cw, ch), Image.Resampling.NEAREST)
            sheet.alpha_composite(big, (x0, y0))
            ys = np.where(f[:, :, 3] > 0)[0]
            h_px = int(ys.max()) - int(ys.min()) + 1
            draw.text(
                (x0 + 6, y0 - 18),
                f"{name}[{c}]  h={h_px}px  y={int(ys.min())}..{int(ys.max())}",
                fill=(220, 232, 228, 255),
            )

    PREVIEW_PATH.parent.mkdir(parents=True, exist_ok=True)
    sheet.save(PREVIEW_PATH)


def main() -> None:
    strips = build_strips()
    for name, frames in strips.items():
        stats = save_strip_and_verify(name, frames)
        print(f"{name}.png ({CELL * len(frames)}x{CELL}, {len(frames)}f):")
        for i, (x0, y0, x1, y1) in enumerate(stats):
            print(f"  f{i}: x={x0}..{x1} y={y0}..{y1} h={y1 - y0 + 1} max_y={y1}")
    build_preview(strips)
    print(f"preview: {PREVIEW_PATH}")


if __name__ == "__main__":
    main()
