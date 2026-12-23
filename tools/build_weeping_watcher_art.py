#!/usr/bin/env python3
"""Generate non-human Weeping Watcher sprite sheet (448x240, 4 cells of 112x240)
and custom Visual Bible 02 app icon (256x256), strictly zero human silhouettes,
16-color Sadistic Oxblood & Corpse-Fog palette, crisp NEAREST upscaling.
"""
from pathlib import Path
from PIL import Image, ImageDraw
import math

ROOT = Path(__file__).resolve().parent.parent

# Visual Bible 02 ("Sadistic Oxblood & Corpse-Fog") exact 16-color palette
PAL = {
    "void": (4, 3, 5, 255),
    "shadow": (12, 6, 9, 255),
    "oxblood": (23, 10, 15, 255),
    "maroon": (38, 17, 24, 255),
    "rim": (55, 25, 33, 255),
    "seep": (74, 32, 41, 255),
    "plum": (36, 26, 36, 255),
    "bone": (125, 133, 123, 255),
    "body": (214, 222, 216, 255),
    "fog_deep": (13, 20, 18, 255),
    "fog_mid": (22, 33, 30, 255),
    "fog_light": (34, 48, 43, 255),
    "stone_rim": (50, 66, 59, 255),
    "chitin": (77, 71, 48, 255),
    "cyan": (56, 245, 255, 255),
    "warn": (166, 52, 52, 255),
}


def px(draw: ImageDraw.ImageDraw, x: int, y: int, col: tuple[int, int, int, int]) -> None:
    if 0 <= x < 56 and 0 <= y < 120:
        draw.point((x, y), fill=col)


def draw_watcher_cell(frame_idx: int) -> Image.Image:
    """56x120 native pixel cell -> 2x NEAREST to 112x240.
    Strictly non-human: rooted calcified gill-cocoon stalk (no head, shoulders, arms, or hands).
    Frames 0..2: slow rhythmic breathing & weeping gill-pores.
    Frame 3: vertical lengthwise split revealing interior crimson tendons, chitin barbs, and slit ocelli.
    """
    img = Image.new("RGBA", (56, 120), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)

    cx = 28
    sway = [0, 1, 0, 0][frame_idx]
    swell = [0.0, 1.4, -0.8, 3.2][frame_idx]
    is_split = (frame_idx == 3)

    # 1. Grounded weeping ichor pool + calcified basal anchor tendrils (y = 104..119)
    for y in range(114, 119):
        hw = 17 - (y - 114) * 2
        for x in range(cx - hw, cx + hw + 1):
            col = PAL["fog_deep"] if ((x + y) % 3 == 0) else PAL["shadow"]
            px(d, x, y, col)
    # Asymmetric spreading root-spurs gripping the masonry floor
    tendrils = [
        [(cx - 5, 102), (cx - 9, 108), (cx - 14, 113), (cx - 17, 116)],
        [(cx - 2, 104), (cx - 5, 110), (cx - 8, 115), (cx - 10, 117)],
        [(cx + 3, 103), (cx + 7, 109), (cx + 12, 114), (cx + 16, 116)],
        [(cx + 6, 101), (cx + 11, 107), (cx + 14, 112)],
        [(cx, 105), (cx + 1, 112), (cx - 1, 116)],
    ]
    for path in tendrils:
        for i in range(len(path) - 1):
            x0, y0 = path[i]
            x1, y1 = path[i + 1]
            steps = max(abs(x1 - x0), abs(y1 - y0), 1)
            for s in range(steps + 1):
                tx = int(round(x0 + (x1 - x0) * (s / steps)))
                ty = int(round(y0 + (y1 - y0) * (s / steps)))
                px(d, tx, ty, PAL["void"])
                px(d, tx, ty - 1, PAL["fog_light"] if s % 2 == 0 else PAL["chitin"])
                px(d, tx + 1, ty, PAL["oxblood"])

    # 2. Asymmetric calcified stalk + spindle cocoon body (y = 14..106)
    # Tapered organic pod: narrow stalk below, swollen asymmetrical ribbed husk mid-upper, pointed fibrous crown.
    for y in range(14, 106):
        t = (y - 14) / 92.0  # 0 at top tip, 1 at base
        # Organic pod profile (distinctly botanical/chitinous cocoon, zero humanoid neck/shoulders!)
        if t < 0.14:
            # Narrow pointed apical filament/bud
            hw = 1.5 + (t / 0.14) * 5.0
        elif t < 0.62:
            # Swollen asymmetric gill-sac belly
            u = (t - 0.14) / 0.48
            hw = 6.5 + math.sin(u * math.pi) * (8.5 + swell)
        else:
            # Narrow ribbed stalk descending into anchor roots
            u = (t - 0.62) / 0.38
            hw = 6.5 - u * 2.5 + math.sin(u * math.pi * 2.0) * 0.8

        # Gentle curved spine (non-human botanical curve)
        spine_x = cx + sway + int(round(math.sin(t * math.pi * 1.4) * 2.2))
        x_left = int(round(spine_x - hw))
        x_right = int(round(spine_x + hw * 0.92))  # slight natural asymmetry

        rib_band = ((y + frame_idx) % 7 == 0)
        for x in range(x_left, x_right + 1):
            # Outer dark outline
            if x == x_left or x == x_right or y in (14, 15):
                px(d, x, y, PAL["void"])
                continue
            rel = (x - x_left) / max(1, (x_right - x_left))

            if is_split and 22 <= y <= 88:
                # Lengthwise vertical fissure splitting the cocoon open
                seam_half = int(round(2.5 + math.sin(((y - 22) / 66.0) * math.pi) * 5.5))
                dist_seam = abs(x - spine_x)
                if dist_seam <= seam_half:
                    if dist_seam == seam_half:
                        # Jagged calcified chitin barbs lining the split edge
                        px(d, x, y, PAL["body"] if (y % 4 == 0) else PAL["bone"])
                    elif dist_seam <= 1 and (y % 9 in (2, 3, 4)):
                        # Interior slit ocelli along dark wet fissure
                        px(d, x, y, PAL["body"] if (dist_seam == 0 and y % 9 == 3) else PAL["warn"])
                    elif (x + y) % 5 == 0:
                        px(d, x, y, PAL["warn"])
                    elif dist_seam <= seam_half - 2:
                        px(d, x, y, PAL["shadow"])
                    else:
                        px(d, x, y, PAL["seep"])
                    continue

            # Layered calcified chitin shading (light-left / dark-oxblood-right + horizontal gill ribs)
            if rel < 0.22:
                col = PAL["bone"] if rib_band else PAL["stone_rim"]
            elif rel < 0.45:
                col = PAL["chitin"] if rib_band else PAL["fog_light"]
            elif rel < 0.72:
                col = PAL["fog_mid"] if not rib_band else PAL["rim"]
            else:
                col = PAL["oxblood"] if not rib_band else PAL["maroon"]

            # Subtle organic Bayer dither
            if ((x ^ y) & 1) == 0 and rel > 0.35 and rel < 0.78 and not rib_band:
                col = PAL["fog_deep"]
            px(d, x, y, col)

    # 3. Closed vertical gill-slits & weeping verdigris pores (frames 0..2)
    if not is_split:
        for y in range(26, 82):
            t = (y - 14) / 92.0
            spine_x = cx + sway + int(round(math.sin(t * math.pi * 1.4) * 2.2))
            if y % 11 in (0, 1, 2):
                # Closed calcified vertical pore seam
                px(d, spine_x, y, PAL["void"])
                px(d, spine_x - 1, y, PAL["seep"])
                if y % 11 == 1 and frame_idx == 1:
                    px(d, spine_x, y, PAL["bone"])
            elif y % 2 == 0:
                px(d, spine_x, y, PAL["shadow"])
        # Lateral gill-barbs protruding slightly from sides (insectoid/deep-sea, zero arms!)
        for gy in (34, 48, 62, 74):
            t = (gy - 14) / 92.0
            spine_x = cx + sway + int(round(math.sin(t * math.pi * 1.4) * 2.2))
            u = max(0.0, min(1.0, (t - 0.14) / 0.48))
            hw = int(round(6.5 + math.sin(u * math.pi) * (8.5 + swell)))
            # Short curved dorsal spines (2-3px)
            for side in (-1, 1):
                bx = spine_x + side * (hw + 1)
                px(d, bx, gy, PAL["void"])
                px(d, bx + side, gy - 1, PAL["chitin"])
                px(d, bx + side * 2, gy - 2, PAL["bone"] if gy in (34, 62) else PAL["stone_rim"])
    else:
        # Flared ribbed chitin plates & taut crimson sinew strands on Frame 3 split
        for gy in (30, 44, 58, 72):
            px(d, cx - 15, gy, PAL["chitin"])
            px(d, cx - 16, gy - 1, PAL["bone"])
            px(d, cx + 15, gy, PAL["chitin"])
            px(d, cx + 16, gy - 1, PAL["bone"])

    # 4. Hanging weeping droplets falling from gill-pores
    drip_offsets = [
        (cx - 5, 76 + frame_idx * 7),
        (cx + 4, 84 + ((frame_idx + 2) % 4) * 6),
        (cx - 1, 90 + ((frame_idx + 1) % 4) * 5),
    ]
    for dx, dy in drip_offsets:
        if dy < 115:
            px(d, dx, dy, PAL["fog_light"])
            px(d, dx, dy + 1, PAL["stone_rim"])

    # 5. Thin apical anchor filament reaching slightly upward (suggests hanging/rooted stalk)
    for ay in range(7, 15):
        px(d, cx + sway, ay, PAL["void"])
        if ay % 2 == 0:
            px(d, cx + sway - 1, ay, PAL["rim"])

    return img.resize((112, 240), Image.Resampling.NEAREST)


def build_weeping_watcher_sheet() -> Path:
    sheet = Image.new("RGBA", (448, 240), (0, 0, 0, 0))
    for i in range(4):
        cell = draw_watcher_cell(i)
        sheet.paste(cell, (i * 112, 0))
    out = ROOT / "assets/art/ch01/enemies/weeping_watcher_sheet.png"
    sheet.save(out)
    # Verify exact palette <= 16 colors
    colors = set(c for c in sheet.getdata() if c[3] > 0)
    assert sheet.size == (448, 240), f"Bad size: {sheet.size}"
    assert len(colors) <= 16, f"Exceeded 16 colors: {len(colors)}"
    print(f"WROTE {out} size={sheet.size} unique_opaque_colors={len(colors)}")
    return out


def build_app_icon() -> Path:
    """32x32 native pixel art -> 8x NEAREST to 256x256.
    Ossuary iron containment slit with twin cold cyan lantern bars (zero human silhouette).
    """
    img = Image.new("RGBA", (32, 32), PAL["void"])
    d = ImageDraw.Draw(img)

    # Oxblood outer masonry bevel
    d.rectangle([1, 1, 30, 30], fill=PAL["oxblood"], outline=PAL["rim"])
    d.rectangle([3, 3, 28, 28], fill=PAL["shadow"], outline=PAL["maroon"])

    # Iron containment housing (asymmetric bunker grate)
    d.rectangle([6, 5, 25, 26], fill=PAL["fog_deep"], outline=PAL["stone_rim"])
    # Corner rivets
    for rx, ry in [(4, 4), (27, 4), (4, 27), (27, 27)]:
        d.point((rx, ry), fill=PAL["bone"])
    # Subtle oxblood seepage along lower rim
    for sx in range(7, 25, 3):
        d.line([(sx, 25), (sx, 28)], fill=PAL["seep"])

    # Recessed lantern cage
    d.rectangle([9, 8, 22, 23], fill=PAL["void"], outline=PAL["fog_light"])
    # Dithered cyan halo inside recess
    for y in range(9, 23):
        for x in range(10, 22):
            if (x + y) % 2 == 0:
                d.point((x, y), fill=PAL["fog_mid"])

    # Twin cyan ossuary lantern vertical filaments (signature non-human motif from title plate)
    d.rectangle([12, 11, 13, 19], fill=PAL["cyan"])
    d.rectangle([18, 11, 19, 19], fill=PAL["cyan"])
    d.point((12, 11), fill=PAL["body"])
    d.point((18, 11), fill=PAL["body"])
    # Lower horizontal grate bar
    d.line([(9, 21), (22, 21)], fill=PAL["stone_rim"])

    out = ROOT / "assets/art/ch01/icon_husk.png"
    big = img.resize((256, 256), Image.Resampling.NEAREST)
    big.save(out)
    colors = set(big.getdata())
    assert big.size == (256, 256)
    assert len(colors) <= 16
    print(f"WROTE {out} size={big.size} colors={len(colors)}")
    return out


if __name__ == "__main__":
    build_weeping_watcher_sheet()
    build_app_icon()
