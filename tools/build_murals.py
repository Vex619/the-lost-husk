#!/usr/bin/env python3
"""Prepare and synthesize all 4 dark grotesque Chapter 01 mural/painting PNGs:
- lab_portrait_hollow.png (graded & vignetted from generated Goya oil portrait)
- lab_dissection_plate.png (graded & torn-edge alpha from generated copperplate)
- lab_specimen_portrait.png (Cairo + Pillow cracked impasto oil portrait of bandaged subject)
- civic_fresco_weeping.png (Cairo + Pillow peeling charcoal fresco of shrouded weeping figures)
"""
import math
import os
import random
import cairo
import numpy as np
from PIL import Image, ImageEnhance, ImageFilter

OUT_DIR = "/home/dharmishthantal/the-lost-husk/assets/art/ch01/murals"
ART_DIR = "/home/dharmishthantal/.gemini/antigravity/brain/2571b916-223c-4566-be84-0c2bd45e3961"
os.makedirs(OUT_DIR, exist_ok=True)


def add_torn_edge_alpha(img_rgba: Image.Image, margin: int = 18, seed: int = 7) -> Image.Image:
    w, h = img_rgba.size
    arr = np.array(img_rgba, dtype=np.float32)
    yy, xx = np.mgrid[0:h, 0:w].astype(np.float32)
    # Organic wavy torn edge distance
    wave_x = np.sin(yy * 0.045 + seed) * 5.0 + np.cos(yy * 0.13 + seed * 2.1) * 2.5
    wave_y = np.sin(xx * 0.045 + seed * 1.3) * 5.0 + np.cos(xx * 0.12 + seed * 0.7) * 2.5
    dx = np.minimum(xx + wave_x, (w - 1 - xx) - wave_x)
    dy = np.minimum(yy + wave_y, (h - 1 - yy) - wave_y)
    d = np.minimum(dx, dy)
    alpha = np.clip((d - 2.0) / float(margin), 0.0, 1.0)
    arr[:, :, 3] = arr[:, :, 3] * alpha
    return Image.fromarray(np.clip(arr, 0, 255).astype(np.uint8), "RGBA")


def add_frame_vignette_alpha(img_rgba: Image.Image, margin: int = 8) -> Image.Image:
    w, h = img_rgba.size
    arr = np.array(img_rgba, dtype=np.float32)
    yy, xx = np.mgrid[0:h, 0:w].astype(np.float32)
    dx = np.minimum(xx, w - 1 - xx)
    dy = np.minimum(yy, h - 1 - yy)
    d = np.minimum(dx, dy)
    alpha = np.clip(d / float(margin), 0.0, 1.0)
    arr[:, :, 3] = arr[:, :, 3] * alpha
    return Image.fromarray(np.clip(arr, 0, 255).astype(np.uint8), "RGBA")


def grade_low_key(src_path: str, dst_path: str, size: tuple[int, int], brightness: float, contrast: float, torn_margin: int, seed: int, framed: bool = False) -> None:
    im = Image.open(src_path).convert("RGBA").resize(size, Image.Resampling.LANCZOS)
    rgb = im.convert("RGB")
    rgb = ImageEnhance.Brightness(rgb).enhance(brightness)
    rgb = ImageEnhance.Contrast(rgb).enhance(contrast)
    arr = np.array(rgb, dtype=np.float32)
    arr[:, :, 0] *= 0.93
    arr[:, :, 1] *= 0.99
    arr[:, :, 2] *= 0.96
    graded = Image.fromarray(np.clip(arr, 0, 255).astype(np.uint8), "RGB").convert("RGBA")
    graded = add_frame_vignette_alpha(graded, margin=torn_margin) if framed else add_torn_edge_alpha(graded, margin=torn_margin, seed=seed)
    graded.save(dst_path)


def add_oil_craquelure(img_rgba: Image.Image, seed: int = 33, darkness: float = 0.78) -> Image.Image:
    w, h = img_rgba.size
    rng = np.random.default_rng(seed)
    arr = np.array(img_rgba, dtype=np.float32)
    # Canvas weave + fine paint grain
    yy, xx = np.mgrid[0:h, 0:w]
    weave = (np.sin(xx * 1.4) * np.sin(yy * 1.4)) * 4.5
    noise = rng.normal(0.0, 4.2, size=(h, w))
    delta = (weave + noise)[:, :, None]
    arr[:, :, :3] = np.clip(arr[:, :, :3] * darkness + delta, 0, 255)
    return Image.fromarray(arr.astype(np.uint8), "RGBA")


def build_specimen_portrait(dst_path: str) -> None:
    w, h = 384, 512
    surf = cairo.ImageSurface(cairo.FORMAT_ARGB32, w, h)
    ctx = cairo.Context(surf)
    ctx.set_antialias(cairo.ANTIALIAS_BEST)
    rng = random.Random(4404)

    # Decayed outer wooden frame
    ctx.set_source_rgba(0.055, 0.062, 0.058, 1.0)
    ctx.rectangle(0, 0, w, h)
    ctx.fill()
    # Recessed dark canvas
    g = cairo.RadialGradient(w * 0.5, h * 0.42, 24, w * 0.5, h * 0.46, 260)
    g.add_color_stop_rgba(0, 0.14, 0.16, 0.15, 1.0)
    g.add_color_stop_rgba(0.65, 0.045, 0.052, 0.050, 1.0)
    g.add_color_stop_rgba(1, 0.018, 0.022, 0.024, 1.0)
    ctx.set_source(g)
    ctx.rectangle(28, 28, w - 56, h - 56)
    ctx.fill()

    # Impasto dark brushwork background texture
    ctx.set_line_cap(cairo.LINE_CAP_ROUND)
    for _ in range(180):
        x0 = rng.uniform(32, w - 32)
        y0 = rng.uniform(32, h - 32)
        ang = rng.uniform(-0.8, 0.8)
        ln = rng.uniform(18, 64)
        tone = rng.uniform(0.02, 0.12)
        ctx.set_source_rgba(tone, tone * 1.08, tone * 1.02, rng.uniform(0.15, 0.42))
        ctx.set_line_width(rng.uniform(3.0, 11.0))
        ctx.move_to(x0, y0)
        ctx.line_to(x0 + math.cos(ang) * ln, y0 + math.sin(ang) * ln)
        ctx.stroke()

    # Hooded/bandaged shoulders silhouette
    ctx.new_path()
    ctx.move_to(48, h - 28)
    ctx.curve_to(74, 340, 124, 310, 192, 304)
    ctx.curve_to(262, 310, 312, 342, 336, h - 28)
    ctx.close_path()
    ctx.set_source_rgba(0.06, 0.072, 0.068, 1.0)
    ctx.fill_preserve()
    ctx.set_source_rgba(0.02, 0.024, 0.026, 1.0)
    ctx.set_line_width(3.0)
    ctx.stroke()

    # Bandaged elongated head wrapped in rotting parchment strips
    ctx.new_path()
    ctx.move_to(192, 102)
    ctx.curve_to(118, 108, 114, 212, 134, 282)
    ctx.curve_to(150, 334, 234, 334, 250, 282)
    ctx.curve_to(270, 212, 266, 108, 192, 102)
    ctx.close_path()
    hg = cairo.RadialGradient(184, 195, 18, 192, 215, 115)
    hg.add_color_stop_rgba(0, 0.44, 0.48, 0.46, 1.0)
    hg.add_color_stop_rgba(0.65, 0.24, 0.27, 0.26, 1.0)
    hg.add_color_stop_rgba(1, 0.06, 0.07, 0.07, 1.0)
    ctx.set_source(hg)
    ctx.fill_preserve()
    ctx.save()
    ctx.clip()

    # Criss-crossing linen bandage wraps + dried arterial rust seepage (#8F2424)
    for y in range(114, 330, 18):
        tilt = rng.uniform(-16, 16)
        ctx.set_source_rgba(0.04, 0.05, 0.05, 0.72)
        ctx.set_line_width(2.4)
        ctx.move_to(108, y)
        ctx.curve_to(164, y + tilt * 0.5, 220, y - tilt * 0.5, 276, y + tilt)
        ctx.stroke()
        ctx.set_source_rgba(0.54, 0.58, 0.55, 0.24)
        ctx.set_line_width(5.5)
        ctx.move_to(112, y - 5)
        ctx.line_to(272, y - 5 + tilt)
        ctx.stroke()

    # Subtle bruised arterial stain seeping through jaw/cheek gauze
    rg = cairo.RadialGradient(212, 258, 4, 212, 258, 48)
    rg.add_color_stop_rgba(0, 0.56, 0.14, 0.14, 0.62)
    rg.add_color_stop_rgba(1, 0.25, 0.06, 0.06, 0.0)
    ctx.set_source(rg)
    ctx.arc(212, 258, 48, 0, math.tau)
    ctx.fill()

    # Weeping ink tear streaks running down below hollow eye socket
    for tx in [176, 184, 192]:
        ctx.set_source_rgba(0.02, 0.024, 0.027, 0.82)
        ctx.set_line_width(rng.uniform(1.8, 3.6))
        ctx.move_to(tx, 224)
        ctx.curve_to(tx - 3, 260, tx + 2, 290, tx - 1, 326)
        ctx.stroke()

    # Deep hollow pitch-black eye socket at center-left (186, 214) -> local offset (-6, -42)
    ctx.save()
    ctx.translate(186, 214)
    ctx.scale(28, 17)
    ctx.arc(0, 0, 1.0, 0, math.tau)
    ctx.restore()
    ctx.set_source_rgba(0.012, 0.015, 0.018, 1.0)
    ctx.fill()

    ctx.restore()
    ctx.set_source_rgba(0.02, 0.024, 0.027, 1.0)
    ctx.set_line_width(3.0)
    ctx.stroke()

    # Mold patina in frame corners (#1B7A4B) + carved bevels + craquelure cracks
    for cx, cy in [(32, 32), (w - 32, 32), (32, h - 32), (w - 32, h - 32)]:
        mg = cairo.RadialGradient(cx, cy, 4, cx, cy, 72)
        mg.add_color_stop_rgba(0, 0.106, 0.478, 0.294, 0.30)
        mg.add_color_stop_rgba(1, 0.05, 0.12, 0.09, 0.0)
        ctx.set_source(mg)
        ctx.arc(cx, cy, 72, 0, math.tau)
        ctx.fill()

    for inset, col, lw in [(12, (0.14, 0.16, 0.15, 0.7), 3.0), (26, (0.02, 0.024, 0.027, 1.0), 4.0), (32, (0.20, 0.23, 0.21, 0.45), 1.4)]:
        ctx.set_source_rgba(*col)
        ctx.set_line_width(lw)
        ctx.rectangle(inset, inset, w - inset * 2, h - inset * 2)
        ctx.stroke()

    for _ in range(22):
        x = rng.uniform(36, w - 36)
        y = rng.uniform(36, h - 36)
        ctx.set_source_rgba(0.02, 0.024, 0.027, 0.65)
        ctx.set_line_width(0.9)
        ctx.move_to(x, y)
        for _ in range(4):
            x += rng.uniform(-24, 24)
            y += rng.uniform(-24, 24)
            ctx.line_to(x, y)
        ctx.stroke()

    buf = surf.get_data()
    im = Image.frombuffer("RGBA", (w, h), bytes(buf), "raw", "BGRA", 0, 1).copy()
    im = add_oil_craquelure(im, seed=44, darkness=0.84)
    im = add_frame_vignette_alpha(im, margin=8)
    im.save(dst_path)


def build_civic_fresco(dst_path: str) -> None:
    w, h = 512, 384
    surf = cairo.ImageSurface(cairo.FORMAT_ARGB32, w, h)
    ctx = cairo.Context(surf)
    ctx.set_antialias(cairo.ANTIALIAS_BEST)
    rng = random.Random(5505)

    # Crumbling plaster wash base
    bg = cairo.RadialGradient(w * 0.5, h * 0.48, 30, w * 0.5, h * 0.5, 290)
    bg.add_color_stop_rgba(0, 0.20, 0.23, 0.22, 0.92)
    bg.add_color_stop_rgba(0.65, 0.085, 0.10, 0.095, 0.85)
    bg.add_color_stop_rgba(1, 0.02, 0.024, 0.027, 0.0)
    ctx.set_source(bg)
    ctx.rectangle(0, 0, w, h)
    ctx.fill()

    # Subtle damp mold patches (#1B7A4B)
    for mx, my, mr in [(112, 260, 80), (402, 130, 74), (256, 310, 96)]:
        mg = cairo.RadialGradient(mx, my, 8, mx, my, mr)
        mg.add_color_stop_rgba(0, 0.106, 0.478, 0.294, 0.22)
        mg.add_color_stop_rgba(1, 0.05, 0.12, 0.09, 0.0)
        ctx.set_source(mg)
        ctx.arc(mx, my, mr, 0, math.tau)
        ctx.fill()

    # Three gaunt tall shrouded weeping figures fused into stone columns
    figures = [(134, 344, 0.88), (256, 352, 1.06), (378, 344, 0.88)]
    for idx, (fx, fy, sc) in enumerate(figures):
        ctx.save()
        ctx.translate(fx, fy)
        ctx.scale(sc, sc)
        # Shroud pillar robe
        ctx.new_path()
        ctx.move_to(-46, 0)
        ctx.curve_to(-42, -110, -34, -190, -24, -238)
        ctx.curve_to(-12, -264, 12, -264, 24, -238)
        ctx.curve_to(34, -190, 42, -110, 46, 0)
        ctx.close_path()
        ctx.set_source_rgba(0.05, 0.06, 0.058, 0.95)
        ctx.fill_preserve()
        ctx.set_source_rgba(0.38, 0.42, 0.40, 0.58)
        ctx.set_line_width(2.0)
        ctx.stroke()

        # Vertical charcoal drapery crosshatching folds
        for dx in range(-32, 34, 8):
            ctx.set_source_rgba(0.46, 0.50, 0.48, 0.28 if (dx % 16 == 0) else 0.14)
            ctx.set_line_width(1.3)
            ctx.move_to(dx * 0.65, -220)
            ctx.curve_to(dx * 0.8 + rng.uniform(-3, 3), -130, dx + rng.uniform(-3, 3), -55, dx * 1.1, -6)
            ctx.stroke()

        # Hollow bowed hood interior & pale sorrowful face plane
        ctx.arc(0, -206, 20, 0, math.tau)
        ctx.set_source_rgba(0.02, 0.024, 0.027, 1.0)
        ctx.fill()
        ctx.save()
        ctx.translate(0, -202)
        ctx.scale(13, 17)
        ctx.arc(0, 0, 1.0, 0, math.tau)
        ctx.restore()
        ctx.set_source_rgba(0.36, 0.40, 0.38, 0.75)
        ctx.fill()

        # Hollow dark eyes + weeping vertical ink tears
        if idx == 1:
            # Central figure: deeper fracture socket for WatchingEye at (256, 144) -> local (0, -48)
            ctx.save()
            ctx.translate(0, -204)
            ctx.scale(14, 9)
            ctx.arc(0, 0, 1.0, 0, math.tau)
            ctx.restore()
            ctx.set_source_rgba(0.015, 0.018, 0.020, 1.0)
            ctx.fill()
        else:
            for ex in [-5, 5]:
                ctx.arc(ex, -204, 3.0, 0, math.tau)
                ctx.set_source_rgba(0.02, 0.024, 0.027, 1.0)
                ctx.fill()
                ctx.set_source_rgba(0.02, 0.024, 0.027, 0.72)
                ctx.set_line_width(1.5)
                ctx.move_to(ex, -201)
                ctx.line_to(ex + rng.uniform(-2, 2), -162)
                ctx.stroke()
        ctx.restore()

    # Peeling plaster fracture lines across the entire fresco
    for _ in range(34):
        x = rng.uniform(34, w - 34)
        y = rng.uniform(34, h - 34)
        ctx.set_source_rgba(0.02, 0.024, 0.027, 0.72)
        ctx.set_line_width(rng.uniform(0.9, 2.0))
        ctx.move_to(x, y)
        for _ in range(5):
            x += rng.uniform(-32, 32)
            y += rng.uniform(-26, 26)
            ctx.line_to(x, y)
        ctx.stroke()

    buf = surf.get_data()
    im = Image.frombuffer("RGBA", (w, h), bytes(buf), "raw", "BGRA", 0, 1).copy()
    im = add_oil_craquelure(im, seed=55, darkness=0.86)
    im = add_torn_edge_alpha(im, margin=34, seed=55)
    im.save(dst_path)


grade_low_key(
    os.path.join(ART_DIR, "raw_lab_portrait_hollow_1797270060586.jpg"),
    os.path.join(OUT_DIR, "lab_portrait_hollow.png"),
    (384, 512),
    brightness=0.72,
    contrast=1.12,
    torn_margin=8,
    seed=11,
    framed=True,
)
grade_low_key(
    os.path.join(ART_DIR, "raw_lab_dissection_plate_1797270237808.jpg"),
    os.path.join(OUT_DIR, "lab_dissection_plate.png"),
    (384, 512),
    brightness=0.66,
    contrast=1.18,
    torn_margin=16,
    seed=22,
)
build_specimen_portrait(os.path.join(OUT_DIR, "lab_specimen_portrait.png"))
build_civic_fresco(os.path.join(OUT_DIR, "civic_fresco_weeping.png"))

print("MURALS_4_BUILT_OK")
