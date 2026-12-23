#!/usr/bin/env python3
"""Hand-drawn ink-etching & 3-frame line-boil sprite-sheet generator.
Uses pycairo bezier flexible-nib ink contours, directional crosshatching,
stippling, wet specular sheen, and re-seeded 3-frame line-boil (anidoodle style).
"""
import math
import os
import random
import cairo

OUT_ROOT = "/home/dharmishthantal/the-lost-husk/assets/art/ch01"


def hex_rgba(h, a=1.0):
    h = h.lstrip("#")
    return (int(h[0:2], 16) / 255.0, int(h[2:4], 16) / 255.0, int(h[4:6], 16) / 255.0, a)


def trace_smooth_poly(ctx, pts, rng, jitter=1.4, closed=False):
    jp = [(x + (rng.random() - 0.5) * jitter, y + (rng.random() - 0.5) * jitter) for (x, y) in pts]
    ctx.new_path()
    ctx.move_to(jp[0][0], jp[0][1])
    for i in range(1, len(jp) - 1):
        mx = (jp[i][0] + jp[i + 1][0]) * 0.5
        my = (jp[i][1] + jp[i + 1][1]) * 0.5
        ctx.curve_to(jp[i][0], jp[i][1], jp[i][0], jp[i][1], mx, my)
    ctx.line_to(jp[-1][0], jp[-1][1])
    if closed:
        ctx.close_path()
    return jp


def fill_ink_shape(ctx, pts, rng, fill, jitter=1.3):
    jp = trace_smooth_poly(ctx, pts, rng, jitter=jitter, closed=True)
    if isinstance(fill, cairo.Pattern):
        ctx.set_source(fill)
    else:
        ctx.set_source_rgba(*fill)
    ctx.fill()
    return jp


def ink_path(ctx, pts, rng, width=2.4, color=(0.02, 0.024, 0.027, 1.0), jitter=1.4, closed=False, passes=2):
    ctx.set_line_cap(cairo.LINE_CAP_ROUND)
    ctx.set_line_join(cairo.LINE_JOIN_ROUND)
    for p in range(passes):
        trace_smooth_poly(ctx, pts, rng, jitter=jitter * (1.0 if p == 0 else 1.35), closed=closed)
        ctx.set_source_rgba(*color)
        ctx.set_line_width(width * (1.0 if p == 0 else 0.55))
        ctx.stroke()


def crosshatch_poly(ctx, pts, rng, spacing=5.0, angle=0.65, color=(0.54, 0.58, 0.55, 0.36), width=1.05, cross=True):
    ctx.save()
    ctx.new_path()
    ctx.move_to(pts[0][0], pts[0][1])
    for x, y in pts[1:]:
        ctx.line_to(x, y)
    ctx.close_path()
    ctx.clip()

    xs = [p[0] for p in pts]
    ys = [p[1] for p in pts]
    cx = (min(xs) + max(xs)) * 0.5
    cy = (min(ys) + max(ys)) * 0.5
    diag = math.hypot(max(xs) - min(xs), max(ys) - min(ys)) * 0.65
    angles = [angle, angle + 1.18] if cross else [angle]
    ctx.set_line_cap(cairo.LINE_CAP_ROUND)
    for ai, a in enumerate(angles):
        cos_a, sin_a = math.cos(a), math.sin(a)
        nx, ny = -sin_a, cos_a
        ctx.set_source_rgba(*color)
        ctx.set_line_width(width * (1.0 if ai == 0 else 0.78))
        step = spacing * (1.0 if ai == 0 else 1.35)
        d = -diag
        while d <= diag:
            if rng.random() >= 0.12:
                sx = cx + nx * d - cos_a * diag + (rng.random() - 0.5) * 2.0
                sy = cy + ny * d - sin_a * diag + (rng.random() - 0.5) * 2.0
                ex = cx + nx * d + cos_a * diag + (rng.random() - 0.5) * 2.0
                ey = cy + ny * d + sin_a * diag + (rng.random() - 0.5) * 2.0
                mx = (sx + ex) * 0.5 + nx * (rng.random() - 0.5) * 3.0
                my = (sy + ey) * 0.5 + ny * (rng.random() - 0.5) * 3.0
                ctx.move_to(sx, sy)
                ctx.curve_to(mx, my, mx, my, ex, ey)
                ctx.stroke()
            d += step
    ctx.restore()


def stipple(ctx, cx, cy, rx, ry, count, rng, color):
    ctx.set_source_rgba(*color)
    for _ in range(count):
        a = rng.random() * math.tau
        r = math.sqrt(rng.random())
        s = 0.9 + rng.random() * 1.5
        ctx.rectangle(cx + math.cos(a) * rx * r, cy + math.sin(a) * ry * r, s, s)
    ctx.fill()


# 1. Drooping ink-cap mushroom (3-frame line-boil, 192x256 per frame)
def draw_ink_cap(ctx, ox, frame):
    rng = random.Random(1001 + frame * 7717)
    ctx.save()
    ctx.translate(ox, 0)
    stalk = [
        (74, 250), (83, 212), (86, 165), (90, 118), (94, 84),
        (106, 84), (108, 128), (106, 174), (110, 216), (124, 250),
        (104, 242), (96, 250), (88, 242),
    ]
    sp = fill_ink_shape(ctx, stalk, rng, hex_rgba("#161b19"), jitter=1.9)
    crosshatch_poly(ctx, sp, rng, spacing=4.4, angle=1.4, color=(0.50, 0.55, 0.52, 0.42), cross=False)
    ink_path(ctx, stalk, rng, width=2.8, color=hex_rgba("#050607"), closed=True, jitter=1.8)
    ink_path(ctx, [(88, 234), (90, 178), (93, 124), (96, 94)], rng, width=1.8, color=hex_rgba("#8A948E", 0.58), jitter=1.2, passes=1)

    gills = [(38, 126), (62, 102), (98, 96), (134, 102), (156, 126), (132, 136), (98, 125), (64, 136)]
    g = cairo.RadialGradient(98, 118, 6, 98, 118, 56)
    g.add_color_stop_rgba(0, *hex_rgba("#3AFF9C", 0.80))
    g.add_color_stop_rgba(0.55, *hex_rgba("#1B7A4B", 0.90))
    g.add_color_stop_rgba(1, 0.05, 0.19, 0.12, 0.95)
    fill_ink_shape(ctx, gills, rng, g, jitter=1.6)
    for i in range(-7, 8):
        ink_path(ctx, [(98 + i * 2.2, 98), (98 + i * 7.5, 128 + (abs(i) % 2) * 3)], rng, width=1.0, color=(0.02, 0.02, 0.03, 0.72), jitter=0.9, passes=1)

    cap = [
        (26, 132), (32, 82), (56, 44), (98, 26), (140, 44), (164, 82), (170, 132),
        (152, 116), (144, 150), (130, 116), (116, 140), (102, 112), (86, 148), (70, 116), (52, 146), (42, 118),
    ]
    cp = fill_ink_shape(ctx, cap, rng, hex_rgba("#0d100f"), jitter=2.2)
    crosshatch_poly(ctx, cp, rng, spacing=4.8, angle=0.55, color=hex_rgba("#8A948E", 0.38), cross=True)
    crosshatch_poly(ctx, cp, rng, spacing=7.0, angle=-0.9, color=(0.02, 0.02, 0.03, 0.65), cross=False)
    ink_path(ctx, cap, rng, width=3.1, color=hex_rgba("#050607"), closed=True, jitter=2.1)
    ink_path(ctx, [(46, 68), (72, 42), (98, 32), (126, 44), (148, 68)], rng, width=1.9, color=hex_rgba("#8A948E", 0.62), jitter=1.4, passes=1)

    for dx, dy in [(52, 160), (86, 166), (144, 164)]:
        off = (frame * 5) % 14
        ctx.save()
        ctx.translate(dx, dy + off)
        ctx.scale(1.0, 1.8)
        ctx.arc(0, 0, 2.8, 0, math.tau)
        ctx.set_source_rgba(*hex_rgba("#050607", 0.96))
        ctx.fill()
        ctx.restore()
    stipple(ctx, 98, 76, 46, 32, 70, rng, hex_rgba("#8A948E", 0.24))
    ctx.restore()


# 2. Spine-fern (3-frame line-boil, 192x224 per frame)
def draw_spine_fern(ctx, ox, frame):
    rng = random.Random(2002 + frame * 7717)
    ctx.save()
    ctx.translate(ox, 0)
    for lean, h, w in [(-54, 158, 20), (4, 196, 24), (58, 148, 19)]:
        pts = [(96, 218)]
        segs = 7
        for s in range(1, segs + 1):
            t = s / segs
            cx, cy = 96 + lean * t * t, 216 - h * t
            tooth = w * (1 - t * 0.55)
            pts.extend([(cx - tooth, cy + 8), (cx - 3, cy - 2)])
        pts.append((96 + lean, 216 - h - 10))
        for s in range(segs, 0, -1):
            t = s / segs
            cx, cy = 96 + lean * t * t, 216 - h * t
            tooth = w * (1 - t * 0.55)
            pts.extend([(cx + 3, cy - 2), (cx + tooth, cy + 8)])
        fp = fill_ink_shape(ctx, pts, rng, hex_rgba("#0f1412"), jitter=1.9)
        crosshatch_poly(ctx, fp, rng, spacing=4.6, angle=0.85, color=hex_rgba("#8A948E", 0.40), cross=False)
        ink_path(ctx, pts, rng, width=2.2, color=hex_rgba("#050607"), closed=True, jitter=1.8)
        ink_path(ctx, [(96, 214), (96 + lean * 0.25, 216 - h * 0.5), (96 + lean, 216 - h - 4)], rng, width=1.6, color=hex_rgba("#8A948E", 0.60), jitter=1.2, passes=1)
    for nx, ny, nr in [(84, 206, 6.0), (98, 200, 7.5), (112, 208, 5.5)]:
        ctx.arc(nx + (rng.random() - 0.5), ny, nr, 0, math.tau)
        ctx.set_source_rgba(*hex_rgba("#1B7A4B"))
        ctx.fill_preserve()
        ctx.set_source_rgba(*hex_rgba("#050607"))
        ctx.set_line_width(1.6)
        ctx.stroke()
        ctx.arc(nx - 1.5, ny - 1.5, nr * 0.4, 0, math.tau)
        ctx.set_source_rgba(*hex_rgba("#3AFF9C", 0.72))
        ctx.fill()
    ctx.restore()


# 3. Molar-pitcher (3-frame line-boil, 192x224 per frame)
def draw_molar_pitcher(ctx, ox, frame):
    rng = random.Random(3003 + frame * 7717)
    ctx.save()
    ctx.translate(ox, 0)
    body = [
        (76, 218), (52, 168), (44, 114), (54, 62), (44, 46), (76, 36),
        (118, 36), (148, 46), (138, 66), (148, 120), (136, 174), (114, 218),
    ]
    bp = fill_ink_shape(ctx, body, rng, hex_rgba("#141917"), jitter=2.1)
    crosshatch_poly(ctx, bp, rng, spacing=4.5, angle=0.72, color=hex_rgba("#8A948E", 0.42), cross=True)
    for v in range(4):
        vx = 68 + v * 18
        ink_path(ctx, [(vx, 198), (vx + (rng.random() - 0.5) * 14, 140), (vx + (rng.random() - 0.5) * 16, 88)], rng, width=1.6, color=hex_rgba("#8F2424", 0.62), jitter=1.6, passes=1)
    ink_path(ctx, body, rng, width=3.0, color=hex_rgba("#050607"), closed=True, jitter=2.0)

    maw = [(60, 50), (96, 38), (132, 50), (122, 82), (96, 92), (70, 82)]
    fill_ink_shape(ctx, maw, rng, hex_rgba("#6e1c1c"), jitter=1.5)
    crosshatch_poly(ctx, maw, rng, spacing=4.0, angle=1.2, color=(0.08, 0.02, 0.02, 0.65), cross=False)

    ctx.save()
    ctx.translate(96, 76)
    ctx.scale(22, 7)
    ctx.arc(0, 0, 1.0, 0, math.tau)
    ctx.set_source_rgba(*hex_rgba("#1B7A4B", 0.85))
    ctx.fill()
    ctx.restore()
    ctx.save()
    ctx.translate(92, 75)
    ctx.scale(9, 2.8)
    ctx.arc(0, 0, 1.0, 0, math.tau)
    ctx.set_source_rgba(*hex_rgba("#3AFF9C", 0.65))
    ctx.fill()
    ctx.restore()

    for i in range(6):
        tx = 60 + i * 14.5
        th = 14 + (i % 2) * 6
        tooth = [(tx - 5, 52), (tx - 3, 52 - th), (tx + 3, 52 - th + 2), (tx + 5, 52)]
        fill_ink_shape(ctx, tooth, rng, hex_rgba("#828b86"), jitter=1.1)
        ink_path(ctx, tooth, rng, width=1.8, color=hex_rgba("#050607"), closed=True, jitter=1.1, passes=1)

    lid = [(50, 38), (76, 12), (116, 10), (142, 34), (114, 24), (78, 26)]
    lp = fill_ink_shape(ctx, lid, rng, hex_rgba("#0d1110"), jitter=1.7)
    crosshatch_poly(ctx, lp, rng, spacing=4.5, angle=0.4, color=hex_rgba("#8A948E", 0.36), cross=False)
    ink_path(ctx, lid, rng, width=2.4, color=hex_rgba("#050607"), closed=True, jitter=1.6)
    ctx.restore()


# 4. Weeping spore-bladder (3-frame line-boil, 192x192 per frame)
def draw_spore_bladder(ctx, ox, frame):
    rng = random.Random(4004 + frame * 7717)
    ctx.save()
    ctx.translate(ox, 0)
    roots = [(28, 188), (58, 152), (134, 152), (164, 188), (122, 174), (96, 186), (70, 174)]
    fill_ink_shape(ctx, roots, rng, hex_rgba("#0a0c0b"), jitter=1.8)
    ink_path(ctx, roots, rng, width=2.4, color=hex_rgba("#050607"), closed=True, jitter=1.6)

    pts = []
    for i in range(16):
        a = (i / 16.0) * math.tau
        lump = 1.0 + 0.12 * math.sin(a * 3.0 + 0.7)
        pts.append((96 + math.cos(a) * 60 * lump, 106 + math.sin(a) * 66 * lump))
    sp = fill_ink_shape(ctx, pts, rng, hex_rgba("#151a18"), jitter=2.1)
    crosshatch_poly(ctx, sp, rng, spacing=4.8, angle=0.6, color=hex_rgba("#8A948E", 0.38), cross=True)

    g = cairo.RadialGradient(96, 100, 6, 96, 100, 44)
    g.add_color_stop_rgba(0, *hex_rgba("#8F2424", 0.80))
    g.add_color_stop_rgba(0.65, 0.38, 0.09, 0.09, 0.48)
    g.add_color_stop_rgba(1, 0.08, 0.10, 0.09, 0.0)
    ctx.arc(96, 100, 44, 0, math.tau)
    ctx.set_source(g)
    ctx.fill()

    for k in range(7):
        a = (k / 7.0) * math.tau + 0.2
        ink_path(ctx, [
            (96 + math.cos(a) * 14, 102 + math.sin(a) * 14),
            (96 + math.cos(a + 0.15) * 34, 102 + math.sin(a + 0.15) * 34),
            (96 + math.cos(a - 0.1) * 52, 102 + math.sin(a - 0.1) * 52),
        ], rng, width=1.4, color=hex_rgba("#8F2424", 0.74), jitter=1.4, passes=1)
    for px, py, pr in [(78, 92, 6.0), (108, 86, 7.5), (96, 114, 5.5)]:
        ctx.arc(px, py, pr, 0, math.tau)
        ctx.set_source_rgba(*hex_rgba("#1B7A4B"))
        ctx.fill_preserve()
        ctx.set_source_rgba(*hex_rgba("#050607"))
        ctx.set_line_width(1.6)
        ctx.stroke()
        ctx.arc(px - 1.5, py - 1.5, pr * 0.42, 0, math.tau)
        ctx.set_source_rgba(*hex_rgba("#3AFF9C", 0.78))
        ctx.fill()
    ink_path(ctx, pts, rng, width=3.0, color=hex_rgba("#050607"), closed=True, jitter=2.0)
    ctx.restore()


# 5. Bloodshot milky sclera (96x64)
def draw_eye_sclera(ctx):
    rng = random.Random(5005)
    almond = [(6, 32), (22, 14), (48, 8), (74, 14), (90, 32), (74, 50), (48, 56), (22, 50)]
    g = cairo.RadialGradient(48, 32, 6, 48, 32, 42)
    g.add_color_stop_rgba(0, *hex_rgba("#a4ada7"))
    g.add_color_stop_rgba(0.65, *hex_rgba("#6c7670"))
    g.add_color_stop_rgba(1, *hex_rgba("#242927"))
    fill_ink_shape(ctx, almond, rng, g, jitter=0.7)

    ctx.save()
    ctx.new_path()
    ctx.move_to(almond[0][0], almond[0][1])
    for x, y in almond[1:]:
        ctx.line_to(x, y)
    ctx.close_path()
    ctx.clip()
    for v in [
        [(8, 32), (20, 26), (30, 29)], [(10, 36), (22, 40), (32, 37)], [(14, 24), (24, 20), (33, 23)],
        [(88, 32), (75, 27), (65, 30)], [(86, 36), (74, 41), (64, 38)], [(82, 23), (72, 19), (63, 23)],
    ]:
        ink_path(ctx, v, rng, width=1.15, color=hex_rgba("#8F2424", 0.75), jitter=0.8, passes=1)
    ctx.restore()
    ink_path(ctx, almond, rng, width=2.2, color=hex_rgba("#050607"), closed=True, jitter=0.7, passes=2)


# 6. Contracted uncanny pupil (32x32)
def draw_eye_pupil(ctx):
    g = cairo.RadialGradient(16, 16, 3, 16, 16, 13)
    g.add_color_stop_rgba(0, *hex_rgba("#050607"))
    g.add_color_stop_rgba(0.58, 0.05, 0.11, 0.08, 1.0)
    g.add_color_stop_rgba(0.84, *hex_rgba("#1B7A4B"))
    g.add_color_stop_rgba(1, *hex_rgba("#050607"))
    ctx.arc(16, 16, 13, 0, math.tau)
    ctx.set_source(g)
    ctx.fill()
    ctx.arc(16, 16, 7.2, 0, math.tau)
    ctx.set_source_rgba(0.012, 0.016, 0.020, 1.0)
    ctx.fill()
    ctx.arc(12.5, 12.2, 2.2, 0, math.tau)
    ctx.set_source_rgba(0.84, 0.94, 0.88, 0.92)
    ctx.fill()
    ctx.arc(19.5, 19.2, 1.1, 0, math.tau)
    ctx.set_source_rgba(*hex_rgba("#3AFF9C", 0.6))
    ctx.fill()
    ctx.arc(16, 16, 12.6, 0, math.tau)
    ctx.set_source_rgba(*hex_rgba("#050607"))
    ctx.set_line_width(1.6)
    ctx.stroke()


# 7. 3-frame wet eyelid blink sheet (288x64)
def draw_eye_lids(ctx):
    for f in range(3):
        rng = random.Random(7007 + f * 3331)
        ctx.save()
        ctx.translate(f * 96, 0)
        top_open = [(2, 32), (20, 10), (48, 4), (76, 10), (94, 32)]
        bot_open = [(2, 32), (20, 54), (48, 60), (76, 54), (94, 32)]
        if f == 0:
            sh = [(6, 32), (22, 12), (48, 7), (74, 12), (90, 32), (74, 18), (48, 13), (22, 18)]
            fill_ink_shape(ctx, sh, rng, hex_rgba("#050607", 0.86), jitter=0.7)
            ink_path(ctx, top_open, rng, width=2.8, color=hex_rgba("#050607"), jitter=0.8)
            ink_path(ctx, bot_open, rng, width=2.0, color=hex_rgba("#141716"), jitter=0.8)
            ink_path(ctx, [(16, 11), (48, 2), (80, 11)], rng, width=1.3, color=hex_rgba("#8A948E", 0.48), jitter=0.7, passes=1)
        elif f == 1:
            droop = [(2, 32), (18, 8), (48, 3), (78, 8), (94, 32), (74, 30), (48, 32), (22, 30)]
            dp = fill_ink_shape(ctx, droop, rng, hex_rgba("#141817"), jitter=0.9)
            crosshatch_poly(ctx, dp, rng, spacing=4.0, angle=0.3, color=hex_rgba("#8A948E", 0.36), cross=False)
            ink_path(ctx, [(4, 32), (48, 33), (92, 32)], rng, width=2.8, color=hex_rgba("#050607"), jitter=0.8)
            ink_path(ctx, bot_open, rng, width=2.2, color=hex_rgba("#050607"), jitter=0.8)
        else:
            shut = [(2, 32), (18, 8), (48, 3), (78, 8), (94, 32), (78, 56), (48, 61), (18, 56)]
            sp = fill_ink_shape(ctx, shut, rng, hex_rgba("#111514"), jitter=0.9)
            crosshatch_poly(ctx, sp, rng, spacing=3.8, angle=0.45, color=hex_rgba("#8A948E", 0.38), cross=True)
            ink_path(ctx, shut, rng, width=2.4, color=hex_rgba("#050607"), closed=True, jitter=0.8)
            ink_path(ctx, [(8, 33), (32, 36), (64, 36), (88, 33)], rng, width=3.2, color=hex_rgba("#050607"), jitter=0.8)
            ink_path(ctx, [(22, 24), (48, 22), (74, 24)], rng, width=1.2, color=hex_rgba("#8A948E", 0.45), jitter=0.7, passes=1)
            ink_path(ctx, [(26, 44), (48, 46), (70, 44)], rng, width=1.2, color=hex_rgba("#8A948E", 0.38), jitter=0.7, passes=1)
        ctx.restore()


# 8. Lab specimen culture jar (3-frame line-boil, 128x192 per frame)
def draw_specimen_jar(ctx, ox, frame):
    rng = random.Random(8008 + frame * 7717)
    ctx.save()
    ctx.translate(ox, 0)
    base = [(22, 186), (24, 176), (26, 168), (64, 168), (102, 168), (104, 176), (106, 186), (64, 186)]
    cap = [(26, 30), (29, 20), (32, 12), (64, 12), (96, 12), (99, 20), (102, 30), (64, 30)]
    fill_ink_shape(ctx, base, rng, hex_rgba("#151918"), jitter=1.1)
    fill_ink_shape(ctx, cap, rng, hex_rgba("#151918"), jitter=1.1)

    cyl = [(28, 30), (64, 30), (100, 30), (100, 99), (100, 168), (64, 168), (28, 168), (28, 99)]
    fg = cairo.LinearGradient(28, 30, 100, 168)
    fg.add_color_stop_rgba(0, 0.08, 0.30, 0.19, 0.72)
    fg.add_color_stop_rgba(0.5, *hex_rgba("#1B7A4B", 0.84))
    fg.add_color_stop_rgba(1, 0.04, 0.15, 0.10, 0.90)
    fill_ink_shape(ctx, cyl, rng, fg, jitter=1.0)

    bob = math.sin(frame * 2.1) * 2.5
    spec = [
        (48, 72 + bob), (66, 56 + bob), (82, 70 + bob), (78, 96 + bob),
        (84, 124 + bob), (68, 144 + bob), (48, 134 + bob), (52, 108 + bob), (44, 92 + bob),
    ]
    spp = fill_ink_shape(ctx, spec, rng, hex_rgba("#0b0e0d"), jitter=1.4)
    crosshatch_poly(ctx, spp, rng, spacing=4.0, angle=0.7, color=hex_rgba("#8F2424", 0.54), cross=False)
    ink_path(ctx, spec, rng, width=2.2, color=hex_rgba("#050607"), closed=True, jitter=1.3)
    ink_path(ctx, [(64, 140 + bob), (60, 156), (68, 168)], rng, width=1.8, color=hex_rgba("#8F2424", 0.85), jitter=1.2, passes=1)
    ctx.arc(62, 76 + bob, 3.2, 0, math.tau)
    ctx.set_source_rgba(*hex_rgba("#3AFF9C", 0.88))
    ctx.fill()

    for b in range(5):
        bx = 38 + ((b * 17 + frame * 5) % 52)
        by = 152 - ((b * 29 + frame * 16) % 108)
        ctx.arc(bx, by, 2.2 + (b % 2), 0, math.tau)
        ctx.set_source_rgba(*hex_rgba("#3AFF9C", 0.58))
        ctx.set_line_width(1.1)
        ctx.stroke()

    ink_path(ctx, [(34, 38), (34, 160)], rng, width=2.2, color=hex_rgba("#8A948E", 0.58), jitter=0.9, passes=1)
    ink_path(ctx, [(88, 54), (74, 72), (82, 86)], rng, width=1.2, color=(0.78, 0.86, 0.82, 0.45), jitter=0.7, passes=1)
    ink_path(ctx, cyl, rng, width=2.8, color=hex_rgba("#050607"), closed=True, jitter=1.2)
    ink_path(ctx, base, rng, width=2.6, color=hex_rgba("#050607"), closed=True, jitter=1.2)
    ink_path(ctx, cap, rng, width=2.6, color=hex_rgba("#050607"), closed=True, jitter=1.2)
    ctx.restore()


# 9. Hanging surgical hooks & drainage tubing (3-frame line-boil, 160x256 per frame)
def draw_surgical_hooks(ctx, ox, frame):
    rng = random.Random(9009 + frame * 7717)
    ctx.save()
    ctx.translate(ox, 0)
    bar = [(16, 4), (144, 4), (140, 18), (20, 18)]
    fill_ink_shape(ctx, bar, rng, hex_rgba("#161a19"), jitter=1.2)
    ink_path(ctx, bar, rng, width=2.5, color=hex_rgba("#050607"), closed=True, jitter=1.2)

    ink_path(ctx, [(36, 16), (26, 86), (54, 146), (42, 206)], rng, width=5.5, color=hex_rgba("#0d1110"), jitter=1.5, passes=1)
    ink_path(ctx, [(36, 16), (26, 86), (54, 146), (42, 206)], rng, width=1.6, color=hex_rgba("#8A948E", 0.45), jitter=1.2, passes=1)
    ink_path(ctx, [(122, 16), (134, 78), (108, 132), (116, 188)], rng, width=4.5, color=hex_rgba("#0d1110"), jitter=1.5, passes=1)

    for hx, hy in [(68, 152), (96, 204)]:
        for y in range(18, hy - 26, 16):
            ctx.save()
            ctx.translate(hx + (rng.random() - 0.5) * 1.4, y + 7)
            ctx.scale(3.8, 7.5)
            ctx.arc(0, 0, 1.0, 0, math.tau)
            ctx.restore()
            ctx.set_source_rgba(*hex_rgba("#59635F"))
            ctx.set_line_width(2.0)
            ctx.stroke()
        hook_pts = [(hx, hy - 28), (hx, hy), (hx + 14, hy + 18), (hx + 28, hy + 8), (hx + 24, hy - 8)]
        ink_path(ctx, hook_pts, rng, width=4.4, color=hex_rgba("#050607"), jitter=1.3, passes=2)
        ink_path(ctx, hook_pts, rng, width=1.6, color=hex_rgba("#7a847f"), jitter=1.0, passes=1)
        ink_path(ctx, [(hx + 16, hy + 16), (hx + 27, hy + 6), (hx + 24, hy - 6)], rng, width=2.2, color=hex_rgba("#8F2424", 0.85), jitter=0.9, passes=1)
    ctx.restore()


# 10. Cracked clinical containment plaque (256x128)
def draw_containment_plaque(ctx):
    rng = random.Random(10101)
    plate = [(10, 12), (244, 10), (248, 114), (12, 118)]
    pp = fill_ink_shape(ctx, plate, rng, hex_rgba("#161b19"), jitter=1.5)
    crosshatch_poly(ctx, pp, rng, spacing=5.5, angle=0.4, color=hex_rgba("#8A948E", 0.34), cross=True)
    ink_path(ctx, plate, rng, width=3.2, color=hex_rgba("#050607"), closed=True, jitter=1.4)
    ink_path(ctx, [(20, 22), (236, 20), (238, 106), (22, 108)], rng, width=1.4, color=hex_rgba("#8A948E", 0.52), closed=True, jitter=1.1, passes=1)
    for rx, ry in [(24, 24), (232, 24), (24, 104), (232, 104)]:
        ctx.arc(rx, ry, 4, 0, math.tau)
        ctx.set_source_rgba(*hex_rgba("#050607"))
        ctx.fill()
    ink_path(ctx, [(56, 36), (34, 88), (78, 88), (56, 36)], rng, width=2.4, color=hex_rgba("#1B7A4B"), jitter=1.1, passes=2)
    ink_path(ctx, [(56, 50), (56, 72)], rng, width=2.4, color=hex_rgba("#3AFF9C"), jitter=0.7, passes=1)
    for i in range(12):
        tx = 104 + i * 10
        ink_path(ctx, [(tx, 40), (tx - 2, 76)], rng, width=1.6, color=hex_rgba("#8A948E", 0.62), jitter=1.0, passes=1)
    ink_path(ctx, [(156, 12), (148, 52), (164, 84), (154, 116)], rng, width=2.2, color=hex_rgba("#050607"), jitter=1.2, passes=2)
    ink_path(ctx, [(188, 32), (202, 74), (198, 98)], rng, width=5.0, color=hex_rgba("#8F2424", 0.55), jitter=1.8, passes=1)


JOBS = [
    ("flora/ink_cap_boil.png", 576, 256, lambda c: [draw_ink_cap(c, f * 192, f) for f in range(3)]),
    ("flora/spine_fern_boil.png", 576, 224, lambda c: [draw_spine_fern(c, f * 192, f) for f in range(3)]),
    ("flora/molar_pitcher_boil.png", 576, 224, lambda c: [draw_molar_pitcher(c, f * 192, f) for f in range(3)]),
    ("flora/spore_bladder_boil.png", 576, 192, lambda c: [draw_spore_bladder(c, f * 192, f) for f in range(3)]),
    ("eyes/eye_sclera.png", 96, 64, draw_eye_sclera),
    ("eyes/eye_pupil.png", 32, 32, draw_eye_pupil),
    ("eyes/eye_lids_sheet.png", 288, 64, draw_eye_lids),
    ("lab/specimen_jar_boil.png", 384, 192, lambda c: [draw_specimen_jar(c, f * 128, f) for f in range(3)]),
    ("lab/surgical_hooks_boil.png", 480, 256, lambda c: [draw_surgical_hooks(c, f * 160, f) for f in range(3)]),
    ("lab/containment_plaque.png", 256, 128, draw_containment_plaque),
]

for rel, w, h, fn in JOBS:
    surf = cairo.ImageSurface(cairo.FORMAT_ARGB32, w, h)
    ctx = cairo.Context(surf)
    ctx.set_antialias(cairo.ANTIALIAS_BEST)
    fn(ctx)
    dest = os.path.join(OUT_ROOT, rel)
    os.makedirs(os.path.dirname(dest), exist_ok=True)
    surf.write_to_png(dest)

print("HAND_DRAWN_CAIRO_SHEETS_OK:", len(JOBS))
