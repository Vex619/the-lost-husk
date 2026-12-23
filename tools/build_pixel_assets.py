#!/usr/bin/env python3
"""Generate all crisp pixel-retro RGBA assets for The Lost Husk (Hollow Knight x Limbo).

Extracts the user's uploaded character idle, 6-frame walk, and 6-frame run spritesheets,
derives matching action states (jump, fall, wall_slide, attack, death, melee slash arc),
and paints bespoke pixel-art enemies and gothic bunker/cavern props.
"""

from __future__ import annotations

from collections import deque
from pathlib import Path
import math
import numpy as np
from PIL import Image, ImageDraw

PROJECT_ROOT = Path("/home/dharmishthantal/the-lost-husk")
UPLOAD_DIR = Path(
    "/home/dharmishthantal/.gemini/antigravity/brain/2571b916-223c-4566-be84-0c2bd45e3961/.user_uploaded"
)

PLAYER_IDLE_SRC = UPLOAD_DIR / "media_1797249705444_79e44630.jpg"
PLAYER_WALK_SRC = UPLOAD_DIR / "media_1797250465924_636e5391.jpg"
PLAYER_RUN_SRC = UPLOAD_DIR / "media_1797250468412_c75fddf3.jpg"

PLAYER_OUT = PROJECT_ROOT / "assets/player"
ENEMY_OUT = PROJECT_ROOT / "assets/enemies"
PROP_OUT = PROJECT_ROOT / "assets/props"

CELL = 80  # Native pixel-art frame cell for protagonist (80x80)


def ensure_dirs() -> None:
    PLAYER_OUT.mkdir(parents=True, exist_ok=True)
    ENEMY_OUT.mkdir(parents=True, exist_ok=True)
    PROP_OUT.mkdir(parents=True, exist_ok=True)


def chroma_key_strip(src_path: Path, expected_frames: int = 6) -> list[Image.Image]:
    """Extract frames from a #00FF00 green-screen strip with clean edge despill."""
    im = Image.open(src_path).convert("RGB")
    arr = np.array(im, dtype=np.int16)
    r, g, b = arr[:, :, 0], arr[:, :, 1], arr[:, :, 2]

    # Strong green screen detector + soft fringe detector
    green_dom = g - np.maximum(r, b)
    is_bg = (g > 135) & (green_dom > 55)
    # Remove tiny bottom-right Gemini sparkle
    is_bg[-72:, -72:] = True

    alpha = np.where(is_bg, 0, 255).astype(np.uint8)

    # Despill residual green bleed on dark outline edge pixels
    fringe = (~is_bg) & (green_dom > 20) & (b < 140)
    arr_out = arr.copy()
    arr_out[fringe, 1] = np.minimum(arr_out[fringe, 1], np.maximum(arr_out[fringe, 0], arr_out[fringe, 2]))
    # Kill isolated 1px bright green fringe specks adjacent to bg
    rgba = np.dstack([arr_out.astype(np.uint8), alpha])

    # Segment horizontal frames
    col_has = (alpha > 0).any(axis=0)
    cols = np.where(col_has)[0]
    runs: list[tuple[int, int]] = []
    for c in cols:
        if not runs or c > runs[-1][1] + 8:
            runs.append((int(c), int(c)))
        else:
            runs[-1] = (runs[-1][0], int(c))

    if len(runs) != expected_frames:
        # Fallback uniform split
        w = im.width // expected_frames
        runs = [(i * w, (i + 1) * w - 1) for i in range(expected_frames)]

    frames: list[Image.Image] = []
    for x0, x1 in runs:
        sub = rgba[:, x0 : x1 + 1]
        ys = np.where((sub[:, :, 3] > 0).any(axis=1))[0]
        if len(ys) == 0:
            frames.append(Image.new("RGBA", (CELL, CELL), (0, 0, 0, 0)))
            continue
        y0, y1 = int(ys[0]), int(ys[-1])
        crop = Image.fromarray(sub[y0 : y1 + 1, :], mode="RGBA")

        # Scale into 80x80 cell preserving aspect ratio with NEAREST for crisp pixel art
        target_h = 72
        scale = min(76.0 / crop.width, float(target_h) / crop.height)
        nw = max(1, int(round(crop.width * scale)))
        nh = max(1, int(round(crop.height * scale)))
        resized = crop.resize((nw, nh), Image.Resampling.NEAREST)

        # Clean stray semi-transparent / green pixels after resize
        r_arr = np.array(resized)
        g_excess = r_arr[:, :, 1].astype(np.int16) - np.maximum(
            r_arr[:, :, 0].astype(np.int16), r_arr[:, :, 2].astype(np.int16)
        )
        kill = (r_arr[:, :, 3] > 0) & (g_excess > 45) & (r_arr[:, :, 2] < 130)
        r_arr[kill, 3] = 0
        resized = Image.fromarray(r_arr, mode="RGBA")

        canvas = Image.new("RGBA", (CELL, CELL), (0, 0, 0, 0))
        ox = (CELL - nw) // 2
        oy = CELL - 2 - nh  # Feet anchored cleanly at y = 78
        canvas.paste(resized, (ox, oy), resized)
        frames.append(canvas)

    return frames


def extract_idle_sprite(src_path: Path) -> Image.Image:
    """Extract the main character from the light-grey parchment reference image."""
    im = Image.open(src_path).convert("RGB")
    arr = np.array(im, dtype=np.int16)
    h, w, _ = arr.shape

    # Background is light neutral grey ~210-235, low saturation
    lum = (arr[:, :, 0] + arr[:, :, 1] + arr[:, :, 2]) // 3
    sat = np.max(arr, axis=2) - np.min(arr, axis=2)
    bg_candidate = (lum > 175) & (sat < 26)

    visited = np.zeros((h, w), dtype=bool)
    q: deque[tuple[int, int]] = deque()
    for x in range(w):
        for y in (0, h - 1):
            if bg_candidate[y, x] and not visited[y, x]:
                visited[y, x] = True
                q.append((y, x))
    for y in range(h):
        for x in (0, w - 1):
            if bg_candidate[y, x] and not visited[y, x]:
                visited[y, x] = True
                q.append((y, x))

    while q:
        cy, cx = q.popleft()
        for ny, nx in ((cy - 1, cx), (cy + 1, cx), (cy, cx - 1), (cy, cx + 1)):
            if 0 <= ny < h and 0 <= nx < w and not visited[ny, nx] and bg_candidate[ny, nx]:
                visited[ny, nx] = True
                q.append((ny, nx))

    # Also remove enclosed light parchment between the legs at the bottom
    enclosed_parchment = (~visited) & (lum > 188) & (sat < 18)
    visited |= enclosed_parchment

    alpha = np.where(visited, 0, 255).astype(np.uint8)
    # Remove white/grey bottom bounding-box stroke if present below feet
    rgba = np.dstack([arr.astype(np.uint8), alpha])

    ys = np.where((alpha > 0).any(axis=1))[0]
    xs = np.where((alpha > 0).any(axis=0))[0]
    crop = Image.fromarray(rgba[ys[0] : ys[-1] + 1, xs[0] : xs[-1] + 1], mode="RGBA")

    scale = min(76.0 / crop.width, 72.0 / crop.height)
    nw = max(1, int(round(crop.width * scale)))
    nh = max(1, int(round(crop.height * scale)))
    resized = crop.resize((nw, nh), Image.Resampling.NEAREST)

    # Trim any horizontal dark baseline connecting the two feet on the bottom row
    ra = np.array(resized)
    if ra.shape[0] > 4:
        bottom_row = ra[-1, :, 3] > 0
        if bottom_row.sum() > nw * 0.28:
            ra[-2:, :, 3] = 0
    resized = Image.fromarray(ra, mode="RGBA")

    canvas = Image.new("RGBA", (CELL, CELL), (0, 0, 0, 0))
    ox = (CELL - nw) // 2
    oy = CELL - 2 - nh
    canvas.paste(resized, (ox, oy), resized)
    return canvas


def shift_img(img: Image.Image, dx: int, dy: int) -> Image.Image:
    out = Image.new("RGBA", img.size, (0, 0, 0, 0))
    out.paste(img, (dx, dy), img)
    return out


def save_strip(frames: list[Image.Image], path: Path) -> None:
    if not frames:
        return
    fw, fh = frames[0].size
    strip = Image.new("RGBA", (fw * len(frames), fh), (0, 0, 0, 0))
    for i, f in enumerate(frames):
        strip.paste(f, (i * fw, 0), f)
    strip.save(path)


def add_cyan_glow_dots(img: Image.Image, pts: list[tuple[int, int]], col=(56, 245, 255, 220)) -> Image.Image:
    out = img.copy()
    d = ImageDraw.Draw(out)
    for x, y in pts:
        if 1 <= x < out.width - 1 and 1 <= y < out.height - 1:
            d.point((x, y), fill=col)
    return out


def build_player_assets() -> None:
    walk_frames = chroma_key_strip(PLAYER_WALK_SRC, 6)
    run_frames = chroma_key_strip(PLAYER_RUN_SRC, 6)
    idle_base = extract_idle_sprite(PLAYER_IDLE_SRC)

    # 4-frame idle: gentle cloak breath + flickering lantern motes
    idle_frames = [
        idle_base,
        add_cyan_glow_dots(shift_img(idle_base, 0, -1), [(16, 46), (25, 36)]),
        add_cyan_glow_dots(idle_base, [(14, 42), (24, 33), (18, 52)]),
        add_cyan_glow_dots(shift_img(idle_base, 0, 1), [(17, 48), (23, 38)]),
    ]

    # Jump & Fall derived cleanly from run apex frames (exact silhouette, hat, lanterns)
    jump_frames = [
        shift_img(run_frames[1], 0, -3),
        add_cyan_glow_dots(shift_img(run_frames[2], 0, -4), [(12, 46), (22, 38)]),
    ]
    fall_frames = [
        shift_img(run_frames[4], 0, -2),
        add_cyan_glow_dots(shift_img(run_frames[5], 0, -1), [(12, 36), (20, 28)]),
    ]
    wall_frames = [
        shift_img(walk_frames[0], 3, -1),
        add_cyan_glow_dots(shift_img(walk_frames[2], 3, 0), [(16, 42), (24, 34)]),
    ]

    # 3-frame melee attack: windup -> forward lunge + cyan polearm sweep -> follow-through
    atk0 = shift_img(run_frames[0], -4, 0)
    atk1 = shift_img(run_frames[3], 5, -1)
    d1 = ImageDraw.Draw(atk1)
    # Polearm thrust + cyan lantern streak across front
    d1.line([(42, 44), (78, 34)], fill=(26, 30, 38, 255), width=2)
    d1.line([(46, 43), (78, 33)], fill=(56, 245, 255, 230), width=1)
    d1.arc([28, 12, 79, 68], start=-65, end=55, fill=(56, 245, 255, 220), width=3)
    d1.arc([34, 16, 77, 64], start=-55, end=45, fill=(220, 252, 255, 245), width=2)

    atk2 = shift_img(run_frames[4], 3, 0)
    d2 = ImageDraw.Draw(atk2)
    d2.arc([36, 18, 78, 66], start=-35, end=50, fill=(56, 245, 255, 130), width=2)
    attack_frames = [atk0, atk1, atk2]

    # 3-frame death: slump -> kneel -> collapsed cloak with dim embers
    death0 = shift_img(idle_base, -2, 6)
    death1 = idle_base.resize((CELL, int(CELL * 0.72)), Image.Resampling.NEAREST)
    d1c = Image.new("RGBA", (CELL, CELL), (0, 0, 0, 0))
    d1c.paste(death1, (0, CELL - death1.height - 2), death1)
    death2 = Image.new("RGBA", (CELL, CELL), (0, 0, 0, 0))
    dd = ImageDraw.Draw(death2)
    # Collapsed dark cloak mound + wide hat resting + dim cyan lantern ember
    dd.polygon([(12, 78), (24, 62), (44, 58), (62, 66), (70, 78)], fill=(12, 13, 18, 255))
    dd.polygon([(18, 78), (28, 66), (48, 64), (60, 78)], fill=(20, 22, 29, 255))
    dd.line([(20, 61), (54, 56)], fill=(30, 34, 42, 255), width=3)
    dd.rectangle([14, 71, 18, 76], fill=(40, 190, 200, 210))
    dd.point((16, 68), fill=(56, 245, 255, 140))
    death_frames = [death0, d1c, death2]

    save_strip(idle_frames, PLAYER_OUT / "idle.png")
    save_strip(walk_frames, PLAYER_OUT / "walk.png")
    save_strip(run_frames, PLAYER_OUT / "run.png")
    save_strip(jump_frames, PLAYER_OUT / "jump.png")
    save_strip(fall_frames, PLAYER_OUT / "fall.png")
    save_strip(wall_frames, PLAYER_OUT / "wall_slide.png")
    save_strip(attack_frames, PLAYER_OUT / "attack.png")
    save_strip(death_frames, PLAYER_OUT / "death.png")

    # 3-frame Hollow-Knight style curved pixel slash arc (96x96 per frame)
    slash_frames: list[Image.Image] = []
    for idx in range(3):
        f = Image.new("RGBA", (96, 96), (0, 0, 0, 0))
        d = ImageDraw.Draw(f)
        if idx == 0:
            # Bright wide crescent slash
            for w_off, col in [
                (8, (35, 185, 205, 110)),
                (5, (56, 245, 255, 210)),
                (2, (235, 254, 255, 255)),
            ]:
                d.arc([8, 6, 88, 90], start=-72, end=68, fill=col, width=w_off)
            # Trailing sparks
            for sx, sy in [(78, 24), (86, 46), (74, 72), (66, 16), (82, 60)]:
                d.rectangle([sx, sy, sx + 2, sy + 2], fill=(180, 252, 255, 240))
        elif idx == 1:
            for w_off, col in [
                (6, (35, 185, 205, 95)),
                (3, (56, 245, 255, 190)),
                (1, (220, 252, 255, 230)),
            ]:
                d.arc([12, 8, 92, 92], start=-58, end=74, fill=col, width=w_off)
            for sx, sy in [(84, 30), (90, 52), (76, 78), (70, 22)]:
                d.rectangle([sx, sy, sx + 1, sy + 1], fill=(56, 245, 255, 200))
        else:
            d.arc([16, 12, 93, 92], start=-35, end=76, fill=(56, 245, 255, 95), width=3)
            for sx, sy in [(86, 48), (82, 66), (72, 80)]:
                d.point((sx, sy), fill=(56, 245, 255, 130))
        slash_frames.append(f)
    save_strip(slash_frames, PLAYER_OUT / "slash_arc.png")


def build_enemy_assets() -> None:
    # 1. HuskCrawler: 4-frame chitinous Hollow-Knight x Limbo scuttler (64x48 per frame)
    crawler_frames: list[Image.Image] = []
    for i in range(4):
        f = Image.new("RGBA", (64, 48), (0, 0, 0, 0))
        d = ImageDraw.Draw(f)
        bob = -1 if i % 2 == 1 else 0
        # Spindly Limbo legs animated
        leg_shifts = [(-3, 2, -2, 3), (2, -3, 3, -2), (3, -1, 1, -3), (-1, 3, -3, 1)][i]
        leg_xs = [16, 26, 36, 46]
        for lx, sh in zip(leg_xs, leg_shifts):
            d.line([(lx, 34 + bob), (lx + sh - 2, 41), (lx + sh, 47)], fill=(8, 10, 14, 255), width=2)
        # Curved segmented carapace shell (Hollow Knight bug-husk)
        d.polygon(
            [(10, 36 + bob), (12, 22 + bob), (22, 13 + bob), (38, 12 + bob), (50, 20 + bob), (54, 34 + bob), (46, 38 + bob), (14, 38 + bob)],
            fill=(10, 12, 17, 255),
        )
        # Chitin highlight ribs (cold slate rim)
        d.arc([14, 13 + bob, 48, 36 + bob], start=195, end=345, fill=(52, 68, 86, 255), width=2)
        d.line([(24, 15 + bob), (22, 35 + bob)], fill=(34, 45, 58, 255), width=1)
        d.line([(36, 14 + bob), (34, 35 + bob)], fill=(34, 45, 58, 255), width=1)
        # Dorsal spikes
        d.polygon([(20, 14 + bob), (17, 8 + bob), (24, 13 + bob)], fill=(24, 30, 40, 255))
        d.polygon([(33, 12 + bob), (31, 6 + bob), (38, 12 + bob)], fill=(24, 30, 40, 255))
        # Glowing cyan eyes (facing right by default)
        d.rectangle([42, 24 + bob, 45, 27 + bob], fill=(56, 245, 255, 255))
        d.rectangle([47, 25 + bob, 49, 27 + bob], fill=(56, 245, 255, 255))
        d.point((43, 25 + bob), fill=(230, 254, 255, 255))
        crawler_frames.append(f)
    save_strip(crawler_frames, ENEMY_OUT / "husk_crawler.png")

    # 2. BunkerBrute: 4-frame towering False-Knight-inspired Containment Warden (112x112)
    # Frame 0: Idle, Frame 1: Telegraph (maul raised), Frame 2: Charge lunge, Frame 3: Slam down
    brute_frames: list[Image.Image] = []
    for state_idx in range(4):
        f = Image.new("RGBA", (112, 112), (0, 0, 0, 0))
        d = ImageDraw.Draw(f)
        lean = 0 if state_idx == 0 else (-4 if state_idx == 1 else (8 if state_idx == 2 else 6))
        drop = 0 if state_idx != 3 else 5

        # Heavy armored legs
        d.polygon([(32 + lean, 110), (36 + lean, 88 + drop), (48 + lean, 88 + drop), (46 + lean, 110)], fill=(12, 14, 20, 255))
        d.polygon([(62 + lean, 110), (60 + lean, 88 + drop), (74 + lean, 88 + drop), (78 + lean, 110)], fill=(12, 14, 20, 255))

        # Ragged Limbo-style shoulder mantle behind carapace
        d.polygon(
            [(14 + lean, 94 + drop), (18 + lean, 48 + drop), (44 + lean, 34 + drop), (26 + lean, 88 + drop), (20 + lean, 100 + drop)],
            fill=(7, 9, 13, 255),
        )
        # Massive curved segmented carapace torso (False Knight silhouette)
        body_pts = [
            (22 + lean, 88 + drop),
            (18 + lean, 58 + drop),
            (28 + lean, 34 + drop),
            (54 + lean, 26 + drop),
            (80 + lean, 36 + drop),
            (88 + lean, 62 + drop),
            (82 + lean, 90 + drop),
            (52 + lean, 94 + drop),
        ]
        d.polygon(body_pts, fill=(14, 17, 24, 255))
        # Shaded bone-slate belly plates with cracks
        for gy, col_p in [(52, (48, 58, 72, 255)), (66, (62, 74, 92, 255)), (80, (44, 54, 68, 255))]:
            d.arc([24 + lean, gy - 8 + drop, 82 + lean, gy + 10 + drop], start=15, end=165, fill=col_p, width=3)
        d.line([(48 + lean, 44 + drop), (44 + lean, 58 + drop), (50 + lean, 66 + drop)], fill=(6, 8, 12, 255), width=2)
        d.arc([20 + lean, 26 + drop, 86 + lean, 88 + drop], start=195, end=340, fill=(84, 102, 124, 255), width=2)

        # Horned armored helm (facing right)
        d.polygon(
            [(46 + lean, 34 + drop), (50 + lean, 14 + drop), (68 + lean, 12 + drop), (78 + lean, 24 + drop), (74 + lean, 40 + drop), (52 + lean, 40 + drop)],
            fill=(24, 29, 40, 255),
        )
        d.polygon([(50 + lean, 18 + drop), (38 + lean, 3 + drop), (56 + lean, 14 + drop)], fill=(66, 80, 98, 255))
        d.polygon([(66 + lean, 14 + drop), (76 + lean, 2 + drop), (72 + lean, 18 + drop)], fill=(66, 80, 98, 255))

        # Glowing visor slits (cyan normally, blood red on telegraph/slam)
        eye_col = (240, 76, 76, 255) if state_idx in (1, 3) else (56, 245, 255, 255)
        d.rectangle([62 + lean, 24 + drop, 67 + lean, 28 + drop], fill=eye_col)
        d.rectangle([70 + lean, 24 + drop, 74 + lean, 28 + drop], fill=eye_col)

        # Jagged spiked iron war-maul
        rim_m = (225, 82, 82, 255) if state_idx in (1, 3) else (88, 106, 128, 255)
        if state_idx == 1:
            hx, hy = 34, 16
            d.line([(66 + lean, 48), (hx, hy)], fill=(70, 80, 94, 255), width=4)
        elif state_idx == 3:
            hx, hy = 94, 92
            d.line([(66 + lean, 54 + drop), (hx, hy)], fill=(70, 80, 94, 255), width=4)
        else:
            hx, hy = 94 + lean // 2, 32 + drop
            d.line([(56 + lean, 54 + drop), (hx, hy)], fill=(66, 76, 90, 255), width=4)
        # Spiked polygonal iron mace head
        mace_pts = [
            (hx - 14, hy - 8), (hx - 6, hy - 15), (hx + 6, hy - 14), (hx + 15, hy - 6),
            (hx + 13, hy + 8), (hx + 4, hy + 14), (hx - 8, hy + 13), (hx - 15, hy + 4),
        ]
        d.polygon(mace_pts, fill=(28, 34, 44, 255), outline=rim_m)
        for sx, sy in [(hx - 18, hy - 2), (hx, hy - 19), (hx + 18, hy - 1), (hx + 1, hy + 18)]:
            d.polygon([(hx, hy), (sx, sy), (sx + 2, sy + 2)], fill=rim_m)

        brute_frames.append(f)
    save_strip(brute_frames, ENEMY_OUT / "bunker_brute.png")


def build_prop_assets() -> None:
    # 1. Hollow Knight Dirtmouth-style Ornate Iron Bench + Curved Lamppost (96x112)
    bl = Image.new("RGBA", (96, 112), (0, 0, 0, 0))
    d = ImageDraw.Draw(bl)
    # Tall curved gothic lamppost on left (x=20)
    d.rectangle([18, 24, 22, 110], fill=(16, 20, 28, 255))
    d.rectangle([14, 104, 26, 110], fill=(24, 30, 42, 255))
    d.line([(20, 26), (20, 12), (32, 8), (40, 14), (40, 24)], fill=(30, 38, 52, 255), width=2)
    # Decorative scroll curl on post
    d.arc([12, 14, 28, 30], start=120, end=340, fill=(44, 56, 72, 255), width=1)
    # Glowing cyan cage lantern hanging at (40, 24..38)
    d.ellipse([28, 16, 52, 44], fill=(56, 245, 255, 42))
    d.polygon([(35, 24), (45, 24), (43, 38), (37, 38)], fill=(40, 210, 225, 230))
    d.rectangle([38, 27, 42, 35], fill=(220, 254, 255, 255))
    d.rectangle([34, 22, 46, 25], fill=(18, 22, 30, 255))
    d.rectangle([36, 37, 44, 40], fill=(18, 22, 30, 255))

    # Ornate wrought-iron bench (x=34..90, y=82..110)
    # Backrest iron filigree
    d.line([(38, 80), (86, 80)], fill=(48, 60, 76, 255), width=2)
    d.line([(36, 94), (88, 94)], fill=(58, 72, 90, 255), width=3)
    for bx in range(42, 86, 8):
        d.line([(bx, 80), (bx, 94)], fill=(30, 38, 50, 255), width=1)
        d.arc([bx - 3, 81, bx + 5, 91], start=0, end=180, fill=(46, 58, 74, 255), width=1)
    # Curved iron armrests & legs
    d.arc([32, 84, 44, 102], start=90, end=270, fill=(40, 50, 64, 255), width=2)
    d.arc([80, 84, 92, 102], start=270, end=90, fill=(40, 50, 64, 255), width=2)
    d.line([(38, 95), (36, 110)], fill=(20, 25, 34, 255), width=3)
    d.line([(86, 95), (88, 110)], fill=(20, 25, 34, 255), width=3)
    bl.save(PROP_OUT / "bench_lantern.png")

    # 2. Carved Gothic Stone Door Archway (unlocked & locked) (80x144)
    for locked in (False, True):
        arch = Image.new("RGBA", (80, 144), (0, 0, 0, 0))
        d = ImageDraw.Draw(arch)
        # Recessed dark tunnel
        d.pieslice([12, 14, 68, 78], start=180, end=360, fill=(3, 5, 8, 255))
        d.rectangle([12, 46, 68, 142], fill=(3, 5, 8, 255))
        # Alpha-composited subtle mist glow inside dark archway
        mist_layer = Image.new("RGBA", (80, 144), (0, 0, 0, 0))
        md = ImageDraw.Draw(mist_layer)
        mist_col = (150, 38, 42, 42) if locked else (48, 220, 235, 42)
        md.pieslice([18, 22, 62, 74], start=180, end=360, fill=mist_col)
        md.rectangle([18, 48, 62, 142], fill=mist_col)
        arch = Image.alpha_composite(arch, mist_layer)
        d = ImageDraw.Draw(arch)
        # Carved weathered stone arch pillars
        stone = (18, 23, 32, 255)
        rim = (52, 66, 84, 255)
        d.arc([4, 6, 76, 86], start=180, end=360, fill=stone, width=11)
        d.arc([5, 7, 75, 85], start=185, end=355, fill=rim, width=2)
        d.rectangle([4, 46, 16, 143], fill=stone)
        d.rectangle([64, 46, 76, 143], fill=stone)
        d.line([(16, 46), (16, 143)], fill=rim, width=1)
        d.line([(64, 46), (64, 143)], fill=rim, width=1)
        # Carved keystone + cracked stone joints
        d.polygon([(34, 4), (46, 4), (44, 18), (36, 18)], fill=(42, 54, 70, 255))
        for yj in (64, 88, 112, 130):
            d.line([(4, yj), (15, yj)], fill=(8, 10, 14, 255), width=1)
            d.line([(65, yj), (76, yj)], fill=(8, 10, 14, 255), width=1)
        if locked:
            # Heavy iron grate bars
            for bx in (24, 34, 46, 56):
                d.line([(bx, 28), (bx, 142)], fill=(22, 26, 34, 255), width=3)
                d.line([(bx + 1, 28), (bx + 1, 142)], fill=(54, 44, 48, 255), width=1)
            d.line([(16, 82), (64, 82)], fill=(30, 34, 42, 255), width=4)
            d.ellipse([34, 76, 46, 88], fill=(195, 58, 58, 240))
        else:
            # Tiny floating cyan threshold wisps
            for wx, wy in [(32, 64), (48, 92), (38, 118), (44, 42)]:
                d.rectangle([wx, wy, wx + 2, wy + 2], fill=(120, 250, 255, 220))
        arch.save(PROP_OUT / ("door_arch_locked.png" if locked else "door_arch.png"))

    # 3. Ornate Mechanical Gear Switch (dormant & active) (64x72)
    for active in (False, True):
        gimg = Image.new("RGBA", (64, 72), (0, 0, 0, 0))
        d = ImageDraw.Draw(gimg)
        # Carved stone plinth
        d.polygon([(12, 70), (52, 70), (46, 48), (18, 48)], fill=(16, 20, 28, 255))
        d.line([(18, 48), (46, 48)], fill=(54, 68, 86, 255), width=2)
        # Cogwheel with 8 teeth centered at (32, 30)
        cx, cy, r_out, r_in = 32, 30, 21, 15
        cog_col = (34, 52, 60, 255) if active else (24, 28, 36, 255)
        rim_col = (56, 245, 255, 255) if active else (58, 70, 86, 255)
        for t in range(8):
            ang = t * math.pi / 4.0
            tx = int(round(cx + math.cos(ang) * r_out))
            ty = int(round(cy + math.sin(ang) * r_out))
            d.rectangle([tx - 3, ty - 3, tx + 3, ty + 3], fill=cog_col, outline=rim_col, width=1)
        d.ellipse([cx - r_in, cy - r_in, cx + r_in, cy + r_in], fill=cog_col, outline=rim_col, width=2)
        core_col = (180, 254, 255, 255) if active else (36, 42, 52, 255)
        d.ellipse([cx - 6, cy - 6, cx + 6, cy + 6], fill=core_col)
        if active:
            d.ellipse([cx - 12, cy - 12, cx + 12, cy + 12], outline=(56, 245, 255, 160), width=2)
        gimg.save(PROP_OUT / ("gear_active.png" if active else "gear_dormant.png"))

    # 4. Sanity Essence Vessel (40x48)
    sv = Image.new("RGBA", (40, 48), (0, 0, 0, 0))
    d = ImageDraw.Draw(sv)
    d.ellipse([4, 6, 36, 42], fill=(56, 245, 255, 45))
    d.polygon([(14, 14), (26, 14), (30, 26), (24, 40), (16, 40), (10, 26)], fill=(20, 32, 42, 240), outline=(80, 240, 250, 255))
    d.polygon([(17, 19), (23, 19), (25, 27), (20, 36), (15, 27)], fill=(56, 245, 255, 235))
    d.rectangle([18, 23, 22, 31], fill=(235, 255, 255, 255))
    d.rectangle([15, 10, 25, 14], fill=(42, 54, 68, 255))
    sv.save(PROP_OUT / "sanity_vessel.png")

    # 5. NPC Scientist (slumped dying researcher leaning on ruined slab, 88x72)
    sci_lo = Image.new("RGBA", (44, 36), (0, 0, 0, 0))
    dl = ImageDraw.Draw(sci_lo)
    # Ruined leaning stone block behind back
    dl.polygon([(2, 35), (4, 14), (11, 10), (16, 15), (17, 35)], fill=(18, 22, 30, 255))
    dl.line([(4, 14), (11, 10), (16, 15)], fill=(52, 66, 84, 255))
    # Slumped researcher torso & ragged pale-slate lab coat
    dl.polygon([(11, 35), (14, 16), (23, 14), (29, 22), (34, 32), (33, 35)], fill=(11, 14, 20, 255))
    dl.polygon([(14, 35), (16, 19), (24, 18), (28, 28), (27, 35)], fill=(52, 62, 76, 255))
    dl.line([(16, 19), (23, 18), (27, 25)], fill=(86, 102, 122, 255))
    # Hooded/masked bowed head + pale cracked cyan eyepiece
    dl.ellipse([17, 7, 26, 16], fill=(14, 18, 26, 255), outline=(70, 86, 106, 255))
    dl.rectangle([22, 11, 24, 12], fill=(56, 245, 255, 255))
    # Outstretched arm reaching toward fallen lantern
    dl.line([(25, 24), (32, 29)], fill=(38, 46, 58, 255), width=2)
    # Fallen iron lantern on floor
    dl.rectangle([35, 29, 39, 34], fill=(42, 52, 66, 255))
    dl.rectangle([36, 30, 38, 33], fill=(90, 248, 255, 255))
    sci = sci_lo.resize((88, 72), Image.Resampling.NEAREST)
    glow = Image.new("RGBA", (88, 72), (0, 0, 0, 0))
    ImageDraw.Draw(glow).ellipse([56, 46, 86, 72], fill=(56, 245, 255, 52))
    sci = Image.alpha_composite(glow, sci)
    sci.save(PROP_OUT / "npc_scientist.png")

    # 6. NPC Technician Voss (hooded cloaked watcher beside terminal, 64x80)
    voss = Image.new("RGBA", (64, 80), (0, 0, 0, 0))
    d = ImageDraw.Draw(voss)
    # Tattered hooded silhouette
    d.polygon([(18, 78), (22, 34), (32, 16), (42, 34), (48, 78), (38, 74), (32, 78), (26, 73)], fill=(10, 12, 18, 255))
    d.polygon([(24, 28), (32, 14), (40, 28), (36, 34), (28, 34)], fill=(20, 26, 36, 255), outline=(58, 72, 90, 255))
    d.line([(24, 38), (40, 38)], fill=(56, 245, 255, 190), width=2)
    d.rectangle([28, 24, 35, 27], fill=(56, 245, 255, 255))
    voss.save(PROP_OUT / "npc_voss.png")

    # 7. Hanging Iron Cage Lantern (32x64)
    hl = Image.new("RGBA", (32, 64), (0, 0, 0, 0))
    d = ImageDraw.Draw(hl)
    # Chain links down to lantern
    for cy in range(0, 34, 6):
        d.ellipse([14, cy, 18, cy + 5], outline=(38, 48, 62, 255), width=1)
    d.ellipse([4, 30, 28, 58], fill=(56, 245, 255, 52))
    d.polygon([(10, 36), (22, 36), (20, 52), (12, 52)], fill=(45, 215, 230, 235), outline=(22, 28, 38, 255))
    d.rectangle([14, 40, 18, 48], fill=(230, 254, 255, 255))
    d.rectangle([9, 34, 23, 37], fill=(18, 22, 30, 255))
    d.rectangle([11, 51, 21, 54], fill=(18, 22, 30, 255))
    hl.save(PROP_OUT / "hanging_lantern.png")


if __name__ == "__main__":
    ensure_dirs()
    build_player_assets()
    build_enemy_assets()
    build_prop_assets()
    print("PIXEL_ASSETS_BUILT_OK")
