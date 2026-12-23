#!/usr/bin/env python3
"""Hand-drawn inked asset generator for Order #004 (Nightmare Finale Edition).
Matches tools/build_entity_art.py pycairo flexible-nib ink + raw crosshatching style.
Generates 7 PNG assets under assets/art/ch01/{enemies,murals}/:
  1. enemies/spore_tick_sheet.png      (4 x 80x64 = 320x64)
  2. enemies/grafted_choir_sheet.png   (7 x 280x260 = 1960x260)
  3. enemies/rat_king_sheet.png        (6 x 240x192 = 1440x192)
  4. murals/containment_rib_arch.png   (960x540)
  5. murals/crypt_bone_pile.png        (520x220)
  6. murals/slumped_predecessor.png    (180x160)
  7. murals/false_horizon_shafts.png   (1280x720)
"""
import math
import os
import random
import cairo

ART_ROOT = "/home/dharmishthantal/the-lost-husk/assets/art/ch01"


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


def fill_ink_shape(ctx, pts, rng, fill, jitter=1.2):
    jp = trace_smooth_poly(ctx, pts, rng, jitter=jitter, closed=True)
    if isinstance(fill, cairo.Pattern):
        ctx.set_source(fill)
    else:
        ctx.set_source_rgba(*fill)
    ctx.fill()
    return jp


def ink_path(ctx, pts, rng, width=2.4, color=(0.02, 0.024, 0.027, 1.0), jitter=1.2, closed=False, passes=2):
    ctx.set_line_cap(cairo.LINE_CAP_ROUND)
    ctx.set_line_join(cairo.LINE_JOIN_ROUND)
    for p in range(passes):
        trace_smooth_poly(ctx, pts, rng, jitter=jitter * (1.0 if p == 0 else 1.35), closed=closed)
        ctx.set_source_rgba(*color)
        ctx.set_line_width(width * (1.0 if p == 0 else 0.55))
        ctx.stroke()


def crosshatch_poly(ctx, pts, rng, spacing=4.6, angle=0.65, color=(0.56, 0.61, 0.58, 0.42), width=1.0, cross=True):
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
            if rng.random() >= 0.14:
                sx = cx + nx * d - cos_a * diag + (rng.random() - 0.5) * 1.8
                sy = cy + ny * d - sin_a * diag + (rng.random() - 0.5) * 1.8
                ex = cx + nx * d + cos_a * diag + (rng.random() - 0.5) * 1.8
                ey = cy + ny * d + sin_a * diag + (rng.random() - 0.5) * 1.8
                mx = (sx + ex) * 0.5 + nx * (rng.random() - 0.5) * 2.4
                my = (sy + ey) * 0.5 + ny * (rng.random() - 0.5) * 2.4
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


def circle_poly(cx, cy, rx, ry, segs=16):
    return [(cx + math.cos(i * math.tau / segs) * rx, cy + math.sin(i * math.tau / segs) * ry) for i in range(segs)]


# ==============================================================================
# 1. SPORE TICK (4 frames x 80x64): 0-1 skitter, 2 lunge, 3 hurt
# ==============================================================================
def draw_spore_tick(ctx, ox, frame):
    rng = random.Random(10101 + frame * 313)
    ctx.save()
    ctx.translate(ox, 0)
    is_hurt = (frame == 3)
    is_lunge = (frame == 2)
    bob = [0.0, 4.0, -7.0, -5.0][frame]

    ink = hex_rgba("#050607")
    bone = hex_rgba("#8A948E", 0.85)
    rot_hi = hex_rgba("#3AFF9C", 0.90)
    rot_dim = hex_rgba("#1B7A4B", 0.92)
    gore_hi = hex_rgba("#C93636", 0.95)

    # 3 pairs of needle legs
    leg_x = [(22, 12), (38, 34), (54, 62)]
    for i, (bx, fx) in enumerate(leg_x):
        lift = -6 if ((frame + i) % 2 == 1) else 0
        if is_lunge:
            lift = -10
        knee = ((bx + fx) * 0.5, 34 + bob + lift * 0.5)
        foot = (fx + (6 if is_lunge else 0), 60 + lift)
        ink_path(ctx, [(bx, 42 + bob), knee, foot], rng, width=3.0, color=ink, jitter=1.0, passes=2)
        ink_path(ctx, [(bx, 42 + bob), knee], rng, width=1.1, color=bone, jitter=0.6, passes=1)

    # Swollen parasitic spore abdomen
    sac = circle_poly(32, 34 + bob, 19, 14, 14)
    g = cairo.RadialGradient(30, 30 + bob, 2, 32, 34 + bob, 20)
    g.add_color_stop_rgba(0, *(gore_hi if is_hurt else rot_hi))
    g.add_color_stop_rgba(0.55, *(hex_rgba("#8F2424", 0.92) if is_hurt else rot_dim))
    g.add_color_stop_rgba(1, *hex_rgba("#0E1411", 0.98))
    sp = fill_ink_shape(ctx, sac, rng, g, jitter=1.3)
    crosshatch_poly(ctx, sp, rng, spacing=4.2, angle=0.6, color=hex_rgba("#050607", 0.48), width=0.9, cross=True)
    ink_path(ctx, sac, rng, width=2.4, color=ink, closed=True, jitter=1.1)

    # Chitin head + pincers facing right
    hx = 58 + (4 if is_lunge else 0)
    hy = 40 + bob
    head = [(hx - 10, hy - 8), (hx + 6, hy - 7), (hx + 12, hy + 2), (hx + 4, hy + 9), (hx - 9, hy + 7)]
    fill_ink_shape(ctx, head, rng, hex_rgba("#1A201E"), jitter=0.9)
    ink_path(ctx, head, rng, width=2.0, color=ink, closed=True, jitter=0.8)
    fill_ink_shape(ctx, circle_poly(hx + 3, hy - 2, 2.2, 2.0, 8), rng, gore_hi if is_hurt else rot_hi, jitter=0.2)
    ink_path(ctx, [(hx + 9, hy + 2), (hx + 18, hy - 2)], rng, width=1.8, color=bone, jitter=0.5, passes=1)
    ink_path(ctx, [(hx + 8, hy + 6), (hx + 17, hy + 10)], rng, width=1.8, color=bone, jitter=0.5, passes=1)
    ctx.restore()


# ==============================================================================
# 2. GRAFTED CHOIR BOSS (7 frames x 280x260)
#    0,1: Phase 1 slumped weeping multi-limbed silhouette dragging IV/chains
#    2: Crouch pounce telegraph (#C93636)
#    3: Ballistic leap
#    4: Bile heave (#3AFF9C/#1B7A4B)
#    5: Phase 2 split-sternum exposed weeping core (#C93636)
#    6: Phase 2 shuddering roar
# ==============================================================================
def draw_grafted_choir(ctx, ox, frame):
    rng = random.Random(20201 + frame * 733)
    ctx.save()
    ctx.translate(ox, 0)

    ink = hex_rgba("#050607")
    coat = hex_rgba("#111514")
    bone = hex_rgba("#8F9993", 0.88)
    bone_hi = hex_rgba("#D6E0DA", 0.92)
    gore = hex_rgba("#8F2424", 0.95)
    gore_hi = hex_rgba("#C93636", 1.0)
    gore_hot = hex_rgba("#FF6A6A", 0.96)
    rot_hi = hex_rgba("#3AFF9C", 0.92)
    rot_dim = hex_rgba("#1B7A4B", 0.92)

    is_p2 = frame in (5, 6)
    is_tele = frame == 2
    is_leap = frame == 3
    is_bile = frame == 4

    # Ground shadow
    if not is_leap:
        stipple(ctx, 140, 248, 84, 6, 48, rng, hex_rgba("#050607", 0.62))

    # Crimson tension/rupture glow behind torso on Telegraph & Phase 2
    if is_tele or is_p2:
        gy = 148 if is_tele else 128
        g = cairo.RadialGradient(142, gy, 10, 142, gy, 98)
        g.add_color_stop_rgba(0, *hex_rgba("#C93636", 0.58 if is_p2 else 0.44))
        g.add_color_stop_rgba(0.6, *hex_rgba("#8F2424", 0.22))
        g.add_color_stop_rgba(1, 0, 0, 0, 0)
        ctx.set_source(g)
        ctx.arc(142, gy, 98, 0, math.tau)
        ctx.fill()

    # Body center & posture per frame (facing RIGHT)
    cx = [136, 142, 134, 146, 138, 138, 134][frame]
    cy = [138, 144, 166, 114, 152, 128, 118][frame]
    lean = [0.16, 0.24, 0.34, 0.48, 0.36, -0.06, -0.18][frame]

    # Dragging broken chains & IV stand metal behind silhouette
    chain_anchor = (cx - 32, cy + 28)
    for ci, (ex, ey) in enumerate([(34, 246), (56, 248), (22, 214 if is_leap else 244)]):
        mid = ((chain_anchor[0] + ex) * 0.5, (chain_anchor[1] + ey) * 0.5 + 16)
        ink_path(ctx, [chain_anchor, mid, (ex, ey)], rng, width=3.2, color=ink, jitter=2.2, passes=2)
        ink_path(ctx, [chain_anchor, mid, (ex, ey)], rng, width=1.2, color=bone, jitter=1.6, passes=1)
    # Bent IV metal pole strapped across back
    pole_a = (cx - 52, cy - 66)
    pole_b = (cx + 12, cy + 52)
    ink_path(ctx, [pole_a, pole_b], rng, width=4.6, color=ink, jitter=1.0, passes=2)
    ink_path(ctx, [pole_a, pole_b], rng, width=1.6, color=bone_hi, jitter=0.6, passes=1)
    # Hooked top bar of IV pole
    ink_path(ctx, [(pole_a[0] - 14, pole_a[1] + 8), pole_a, (pole_a[0] + 16, pole_a[1] - 6)], rng, width=2.6, color=bone, jitter=0.8, passes=1)

    # Legs (knotted multi-shinned fused legs)
    if not is_leap:
        feet = [(cx - 42, 246), (cx - 10, 248), (cx + 34, 246)]
    else:
        feet = [(cx - 72, 204), (cx - 46, 218), (cx + 52, 192)]
    for fx, fy in feet:
        knee = ((cx + fx) * 0.5 + (-10 if fx < cx else 12), (cy + 42 + fy) * 0.5 - 6)
        ink_path(ctx, [(cx, cy + 44), knee, (fx, fy)], rng, width=11.0, color=ink, jitter=1.6, passes=2)
        ink_path(ctx, [(cx, cy + 44), knee, (fx, fy)], rng, width=5.6, color=coat, jitter=1.1, passes=1)
        ink_path(ctx, [knee, (fx, fy)], rng, width=1.6, color=bone, jitter=0.8, passes=1)

    # Tattered Sector-4 clinical coat / shroud hem
    shroud = [
        (cx - 52, cy + 16), (cx + 46, cy + 18),
        (cx + 56, cy + 88), (cx + 30, cy + 102), (cx + 10, cy + 86),
        (cx - 14, cy + 104), (cx - 38, cy + 86), (cx - 60, cy + 96),
    ]
    sp = fill_ink_shape(ctx, shroud, rng, hex_rgba("#121716", 0.96), jitter=1.8)
    crosshatch_poly(ctx, sp, rng, spacing=5.2, angle=1.45, color=hex_rgba("#6E7872", 0.34), width=1.0, cross=False)
    ink_path(ctx, shroud, rng, width=2.8, color=ink, closed=True, jitter=1.5)

    # Multi-limbed fused upper torso
    ctx.save()
    ctx.translate(cx, cy)
    ctx.rotate(lean)
    torso = [
        (-52, -38), (-22, -62), (24, -56), (52, -26),
        (46, 30), (22, 54), (-26, 52), (-52, 22),
    ]
    tp = fill_ink_shape(ctx, torso, rng, coat, jitter=2.0)
    crosshatch_poly(ctx, tp, rng, spacing=4.6, angle=0.58, color=hex_rgba("#76827B", 0.38), width=1.0, cross=True)
    ink_path(ctx, torso, rng, width=3.2, color=ink, closed=True, jitter=1.5)
    # Upper bone-highlight rim
    ink_path(ctx, [(-48, -32), (-22, -60), (24, -54), (48, -24)], rng, width=2.4 if (is_tele or is_p2) else 1.7, color=bone_hi if (is_tele or is_p2) else bone, jitter=0.9, passes=1)

    # Phase 2 split sternum exposing weeping crimson core + tiny stitched hands vs Phase 1 weeping sutures
    if is_p2:
        cav = [(-18, -34), (16, -34), (32, 0), (18, 36), (-18, 36), (-30, 0)]
        fill_ink_shape(ctx, cav, rng, hex_rgba("#220707", 0.98), jitter=1.4)
        gc = cairo.RadialGradient(4, 0, 3, 4, 0, 34)
        gc.add_color_stop_rgba(0, *gore_hot)
        gc.add_color_stop_rgba(0.5, *gore_hi)
        gc.add_color_stop_rgba(1, *gore)
        fill_ink_shape(ctx, circle_poly(4, 0, 22, 26, 14), rng, gc, jitter=1.4)
        for ri in range(-2, 3):
            ry = ri * 12.0
            ink_path(ctx, [(-16, ry), (-42, ry - 6), (-48, ry + 5)], rng, width=3.0, color=bone_hi, jitter=0.9, passes=1)
            ink_path(ctx, [(20, ry), (46, ry - 5), (52, ry + 6)], rng, width=3.0, color=bone_hi, jitter=0.9, passes=1)
        # Tiny sewn hands gripping the split ribs
        for sy in (-12, 10):
            ink_path(ctx, [(-24, sy), (-8, sy - 4), (10, sy + 2)], rng, width=2.2, color=gore_hot, jitter=0.9, passes=1)
    else:
        # Stitched weeping chest seams + faint crimson seepage
        ink_path(ctx, [(4, -36), (8, 0), (4, 34)], rng, width=3.2, color=gore, jitter=1.0, passes=1)
        for sy in (-26, -12, 2, 16, 28):
            ink_path(ctx, [(-10, sy), (22, sy + 2)], rng, width=2.0, color=bone, jitter=0.7, passes=1)

    # Two grafted drooping human-skull heads (primary drooping right, secondary fused to left shoulder)
    heads = [
        (24, -68 if frame != 6 else -82, 1.0),
        (-24, -56 if frame != 6 else -68, 0.78),
    ]
    for hx, hy, sc in heads:
        hpoly = [
            (hx - 18 * sc, hy - 22 * sc), (hx, hy - 30 * sc), (hx + 18 * sc, hy - 18 * sc),
            (hx + 20 * sc, hy + 4 * sc), (hx + 10 * sc, hy + 20 * sc), (hx - 10 * sc, hy + 18 * sc), (hx - 20 * sc, hy + 2 * sc),
        ]
        hp = fill_ink_shape(ctx, hpoly, rng, hex_rgba("#2B322F"), jitter=1.1)
        crosshatch_poly(ctx, hp, rng, spacing=3.8, angle=-0.7, color=hex_rgba("#090B0A", 0.55), width=0.9, cross=True)
        ink_path(ctx, hpoly, rng, width=2.4, color=ink, closed=True, jitter=1.0)
        ink_path(ctx, [(hx - 14 * sc, hy - 20 * sc), (hx, hy - 28 * sc), (hx + 14 * sc, hy - 18 * sc)], rng, width=1.7, color=bone_hi, jitter=0.6, passes=1)
        # Weeping hollow eyes + black tears
        ec = gore_hot if (is_tele or is_p2) else hex_rgba("#D6E0DA", 0.88)
        for ex_o in (-6 * sc, 7 * sc):
            fill_ink_shape(ctx, circle_poly(hx + ex_o, hy - 4 * sc, 4.0 * sc, 4.6 * sc, 10), rng, ink, jitter=0.4)
            fill_ink_shape(ctx, circle_poly(hx + ex_o, hy - 4 * sc, 1.6 * sc, 1.6 * sc, 8), rng, ec, jitter=0.2)
            ink_path(ctx, [(hx + ex_o, hy), (hx + ex_o, hy + 16 * sc)], rng, width=1.8, color=ink, jitter=0.6, passes=1)
        # Open weeping mouth on roar/bile
        if frame in (4, 6):
            fill_ink_shape(ctx, circle_poly(hx + 2 * sc, hy + 11 * sc, 7 * sc, 9 * sc, 10), rng, ink, jitter=0.6)

    # 4 grafted arms (drooping in Phase 1, clawed forward in Telegraph/Leap, splayed in Phase 2)
    arm_sets = [
        [((-44, -22), (-68, 22), (-52, 76)), ((42, -16), (72, 26), (56, 82)), ((-28, -4), (-52, 42), (-30, 88)), ((28, 0), (58, 44), (44, 92))],
        [((-44, -20), (-64, 26), (-42, 82)), ((42, -14), (76, 20), (66, 74)), ((-28, -2), (-46, 46), (-22, 90)), ((28, 2), (62, 40), (54, 88))],
        [((-44, -20), (-74, -44), (-52, -78)), ((42, -16), (82, -38), (96, -12)), ((-28, 0), (-58, 36), (-26, 68)), ((28, 4), (72, 22), (92, 42))],
        [((-44, -22), (-82, -10), (-98, 22)), ((42, -18), (88, -28), (112, -12)), ((-28, 0), (-64, 24), (-84, 48)), ((28, 2), (82, 8), (110, 26))],
        [((-44, -18), (-66, 22), (-46, 72)), ((42, -14), (66, 28), (48, 76)), ((-28, 2), (-46, 44), (-22, 82)), ((28, 4), (56, 44), (36, 84))],
        [((-44, -24), (-84, -18), (-96, 18)), ((42, -20), (84, -18), (98, 16)), ((-28, 2), (-72, 34), (-64, 72)), ((28, 4), (74, 34), (66, 72))],
        [((-44, -28), (-88, -56), (-92, -88)), ((42, -24), (88, -54), (96, -84)), ((-28, 0), (-78, 18), (-94, 52)), ((28, 2), (80, 18), (96, 52))],
    ][frame]
    for sh, el, ha in arm_sets:
        ink_path(ctx, [sh, el, ha], rng, width=8.2, color=ink, jitter=1.4, passes=2)
        ink_path(ctx, [sh, el, ha], rng, width=3.4, color=hex_rgba("#232927"), jitter=1.0, passes=1)
        ink_path(ctx, [el, ha], rng, width=1.4, color=bone_hi if (is_tele or is_p2) else bone, jitter=0.7, passes=1)
        # Splayed jagged fingers
        for fi in (-8, 0, 8):
            ink_path(ctx, [ha, (ha[0] + fi, ha[1] + 14)], rng, width=1.5, color=gore_hot if is_tele else bone, jitter=0.6, passes=1)
    ctx.restore()

    # Bile heave stream on frame 4
    if is_bile:
        bile = [(164, 118), (218, 152), (266, 238), (208, 246), (176, 174)]
        gb = cairo.LinearGradient(168, 118, 248, 246)
        gb.add_color_stop_rgba(0, *rot_hi)
        gb.add_color_stop_rgba(0.6, *rot_dim)
        gb.add_color_stop_rgba(1, 0.06, 0.22, 0.14, 0.4)
        fill_ink_shape(ctx, bile, rng, gb, jitter=2.6)
        stipple(ctx, 224, 206, 38, 34, 42, rng, rot_hi)

    ctx.restore()


# ==============================================================================
# 3. RAT KING BOSS (6 frames x 240x192)
#    0,1: Starving wire-tangled fused skulls/tails
#    2: Coiled roll telegraph (#C93636)
#    3: Spinning roll charge
#    4: Tail whip
#    5: Bone-eruption slam
# ==============================================================================
def draw_rat_king(ctx, ox, frame):
    rng = random.Random(30301 + frame * 811)
    ctx.save()
    ctx.translate(ox, 0)

    ink = hex_rgba("#050607")
    fur = hex_rgba("#161A18")
    bone = hex_rgba("#9AA49E", 0.88)
    bone_hi = hex_rgba("#DCE4DF", 0.92)
    gore = hex_rgba("#8F2424", 0.94)
    gore_hi = hex_rgba("#C93636", 1.0)
    rot_hi = hex_rgba("#3AFF9C", 0.88)

    is_tele = (frame == 2)
    is_roll = (frame == 3)
    is_whip = (frame == 4)
    is_slam = (frame == 5)

    stipple(ctx, 120, 184, 78, 5, 36, rng, hex_rgba("#050607", 0.6))

    if is_tele:
        g = cairo.RadialGradient(120, 116, 10, 120, 116, 82)
        g.add_color_stop_rgba(0, *hex_rgba("#C93636", 0.56))
        g.add_color_stop_rgba(1, 0, 0, 0, 0)
        ctx.set_source(g)
        ctx.arc(120, 116, 82, 0, math.tau)
        ctx.fill()

    if is_roll or is_tele:
        # Coiled spiky skeletal wheel of fused skulls + knotted barbed wire/tails
        cx, cy = 120, 118
        r = 56 if is_roll else 52
        wheel = circle_poly(cx, cy, r, r, 18)
        wp = fill_ink_shape(ctx, wheel, rng, fur, jitter=3.6)
        crosshatch_poly(ctx, wp, rng, spacing=4.6, angle=0.7 + frame * 0.4, color=hex_rgba("#76827B", 0.42), width=1.0, cross=True)
        ink_path(ctx, wheel, rng, width=3.2, color=ink, closed=True, jitter=3.0)
        # Tangled crimson wire seams + jagged spine teeth around circumference
        for i in range(10):
            a = i * math.tau / 10.0 + (frame * 0.5)
            p0 = (cx + math.cos(a) * (r - 12), cy + math.sin(a) * (r - 12))
            p1 = (cx + math.cos(a + 0.16) * (r + 16), cy + math.sin(a + 0.16) * (r + 16))
            p2 = (cx + math.cos(a + 0.34) * (r - 6), cy + math.sin(a + 0.34) * (r - 6))
            ink_path(ctx, [p0, p1, p2], rng, width=2.4, color=gore_hi if is_tele else bone_hi, jitter=1.1, passes=1)
        # 4 glowing fused rodent eye-pairs spinning inside mass
        for i in range(4):
            a = i * math.tau / 4.0 + 0.4 + frame * 0.6
            ex = cx + math.cos(a) * 26
            ey = cy + math.sin(a) * 24
            fill_ink_shape(ctx, circle_poly(ex, ey, 4.0, 3.0, 8), rng, gore_hi, jitter=0.3)
        if is_roll:
            for sy in (84, 112, 140):
                ink_path(ctx, [(16, sy), (64, sy + 2)], rng, width=2.2, color=gore_hi, jitter=1.2, passes=1)
                ink_path(ctx, [(8, sy + 8), (52, sy + 8)], rng, width=1.4, color=bone, jitter=1.0, passes=1)
    else:
        bob = [0, 5, 0, 0, -4, -14][frame]
        # Tangled knotted tail-nest trailing behind (or lashing forward on frame 4)
        for ti in range(5):
            if is_whip:
                pts = [(96, 134 + ti * 5), (156, 118 + ti * 8), (230, 128 + (ti - 2) * 14)]
            else:
                pts = [(74, 136 + ti * 4), (42, 148 + ti * 6), (14, 168 - ti * 7)]
            ink_path(ctx, pts, rng, width=4.4, color=ink, jitter=2.4, passes=2)
            ink_path(ctx, pts, rng, width=1.6, color=gore if ti % 2 == 0 else bone, jitter=1.6, passes=1)

        # Hunched starving multi-spine body
        body = [
            (46, 152 + bob), (56, 102 + bob), (96, 74 + bob), (148, 80 + bob),
            (176, 116 + bob), (166, 158 + bob), (112, 166 + bob), (58, 162 + bob),
        ]
        bp = fill_ink_shape(ctx, body, rng, fur, jitter=2.2)
        crosshatch_poly(ctx, bp, rng, spacing=4.4, angle=0.55, color=hex_rgba("#7A857F", 0.44), width=1.0, cross=True)
        ink_path(ctx, body, rng, width=3.0, color=ink, closed=True, jitter=1.6)
        ink_path(ctx, [(58, 100 + bob), (96, 76 + bob), (148, 82 + bob)], rng, width=2.0, color=bone_hi, jitter=0.9, passes=1)

        # Exposed starving ribs & barbed wire wrapping torso
        for rx in (78, 96, 114, 132):
            ink_path(ctx, [(rx, 88 + bob), (rx - 4, 122 + bob), (rx + 3, 152 + bob)], rng, width=2.2, color=bone, jitter=1.0, passes=1)
        ink_path(ctx, [(62, 118 + bob), (112, 112 + bob), (164, 124 + bob)], rng, width=2.4, color=gore, jitter=1.4, passes=1)

        # 3 fused gnawing rodent skulls protruding right
        skulls = [(174, 108 + bob, 1.0), (156, 86 + bob, 0.78), (168, 136 + bob, 0.82)]
        for sx, sy, sc in skulls:
            sp = [
                (sx - 18 * sc, sy - 12 * sc), (sx + 4 * sc, sy - 14 * sc), (sx + 26 * sc, sy - 2 * sc),
                (sx + 22 * sc, sy + 10 * sc), (sx - 6 * sc, sy + 12 * sc),
            ]
            fill_ink_shape(ctx, sp, rng, hex_rgba("#2B322F"), jitter=1.0)
            ink_path(ctx, sp, rng, width=2.2, color=ink, closed=True, jitter=0.9)
            ink_path(ctx, [(sx - 12 * sc, sy - 10 * sc), (sx + 22 * sc, sy - 2 * sc)], rng, width=1.5, color=bone_hi, jitter=0.6, passes=1)
            fill_ink_shape(ctx, circle_poly(sx + 6 * sc, sy - 3 * sc, 3.0 * sc, 2.6 * sc, 8), rng, gore_hi, jitter=0.3)
            # Gnawing incisors
            ink_path(ctx, [(sx + 22 * sc, sy + 4 * sc), (sx + 24 * sc, sy + 14 * sc)], rng, width=1.8, color=bone_hi, jitter=0.4, passes=1)

        # Claws/legs
        for lx, dx in [(72, -10 if frame == 0 else 8), (112, 8 if frame == 0 else -8), (150, -6 if frame == 0 else 12)]:
            ink_path(ctx, [(lx, 154 + bob), (lx + dx * 0.5, 170), (lx + dx, 184)], rng, width=5.5, color=ink, jitter=1.1, passes=2)
            ink_path(ctx, [(lx, 154 + bob), (lx + dx, 184)], rng, width=1.6, color=bone, jitter=0.7, passes=1)

        # Frame 5: Bone-eruption spikes bursting upward around slam
        if is_slam:
            for bx in (44, 188, 214):
                spike = [(bx - 10, 186), (bx + 2, 124), (bx + 12, 186)]
                fill_ink_shape(ctx, spike, rng, hex_rgba("#B6C0BA", 0.92), jitter=1.2)
                ink_path(ctx, spike, rng, width=2.2, color=ink, closed=True, jitter=0.9)
                ink_path(ctx, [(bx, 186), (bx + 2, 134)], rng, width=1.8, color=rot_hi, jitter=0.8, passes=1)
    ctx.restore()


# ==============================================================================
# 4. CONTAINMENT RIB ARCH + CRACKED OBSERVATION GALLERY (960x540)
#    High cracked gallery window housing 7 motionless shadowed observer silhouettes
# ==============================================================================
def draw_containment_rib_arch(ctx):
    rng = random.Random(40401)
    ink = hex_rgba("#050607")
    stone = hex_rgba("#0E1211", 0.96)
    stone_hi = hex_rgba("#4E5854", 0.55)
    bone = hex_rgba("#8A948E", 0.52)

    # Outer domed rib-arch frame
    arch_outer = [
        (36, 536), (36, 200), (110, 96), (260, 34), (480, 18), (700, 34), (850, 96), (924, 200), (924, 536),
        (856, 536), (856, 240), (776, 146), (480, 92), (184, 146), (104, 240), (104, 536),
    ]
    ap = fill_ink_shape(ctx, arch_outer, rng, stone, jitter=1.8)
    crosshatch_poly(ctx, ap, rng, spacing=7.0, angle=0.52, color=hex_rgba("#59635F", 0.28), width=1.1, cross=True)
    ink_path(ctx, arch_outer, rng, width=3.4, color=ink, closed=True, jitter=1.6)

    # Heavy clinical iron ribs curving over dome
    for rx in (160, 290, 480, 670, 800):
        ink_path(ctx, [(rx, 536), (rx, 215), (480 + (rx - 480) * 0.72, 48)], rng, width=8.0, color=hex_rgba("#090C0B", 0.85), jitter=1.4, passes=1)
        ink_path(ctx, [(rx - 3, 536), (rx - 3, 215)], rng, width=1.5, color=stone_hi, jitter=0.9, passes=1)

    # Upper observation gallery window recess (x: 150..810, y: 112..252)
    win = [(150, 114), (810, 114), (810, 250), (150, 250)]
    gw = cairo.LinearGradient(480, 114, 480, 250)
    gw.add_color_stop_rgba(0, 0.08, 0.12, 0.11, 0.94)
    gw.add_color_stop_rgba(0.6, 0.14, 0.21, 0.18, 0.88)
    gw.add_color_stop_rgba(1, 0.05, 0.07, 0.07, 0.95)
    fill_ink_shape(ctx, win, rng, gw, jitter=1.0)
    ink_path(ctx, win, rng, width=4.0, color=ink, closed=True, jitter=1.1)

    # 7 motionless dark clinical observers behind the glass (centers at x = 210 + i*90, y = 178)
    for i in range(7):
        ox = 210 + i * 90
        oy = 186 + (i % 2) * 4
        # Shoulders & hooded/coat silhouette
        fig = [
            (ox - 28, 250), (ox - 24, oy + 12), (ox - 12, oy - 4), (ox + 12, oy - 4),
            (ox + 24, oy + 12), (ox + 28, 250),
        ]
        fill_ink_shape(ctx, fig, rng, hex_rgba("#070908", 0.96), jitter=1.1)
        head = circle_poly(ox, oy - 18, 13, 16, 12)
        fill_ink_shape(ctx, head, rng, hex_rgba("#090C0B", 0.98), jitter=0.9)
        ink_path(ctx, [(ox - 12, oy - 24), (ox, oy - 34), (ox + 12, oy - 24)], rng, width=1.4, color=bone, jitter=0.6, passes=1)

    # Vertical steel mullions & spiderweb cracks across observation glass
    for mx in range(150, 811, 90):
        ink_path(ctx, [(mx, 114), (mx, 250)], rng, width=3.2, color=ink, jitter=0.7, passes=1)
    for cx, cy in [(310, 152), (560, 198), (720, 146)]:
        for a in (0.2, 1.3, 2.4, 3.8, 5.1):
            ln = 24 + rng.random() * 44
            ink_path(ctx, [(cx, cy), (cx + math.cos(a) * ln, cy + math.sin(a) * ln)], rng, width=1.1, color=hex_rgba("#9AA49E", 0.48), jitter=1.4, passes=1)

    # Gallery catwalk ledge lip below window
    lip = [(136, 250), (824, 250), (836, 272), (124, 272)]
    fill_ink_shape(ctx, lip, rng, hex_rgba("#090B0B"), jitter=1.2)
    ink_path(ctx, [(136, 251), (824, 251)], rng, width=2.0, color=stone_hi, jitter=0.7, passes=1)


# ==============================================================================
# 5. CRYPT BONE PILE (520x220): wet ribs, cracked spectacles, tarnished rings, boots
# ==============================================================================
def draw_crypt_bone_pile(ctx):
    rng = random.Random(50501)
    ink = hex_rgba("#050607")
    mound_c = hex_rgba("#101412", 0.96)
    bone = hex_rgba("#8A948E", 0.85)
    bone_hi = hex_rgba("#C4CEC8", 0.84)
    brass = hex_rgba("#8E7D4B", 0.82)
    gore = hex_rgba("#8F2424", 0.72)

    mound = [
        (16, 214), (58, 156), (124, 108), (210, 68), (294, 62),
        (378, 94), (452, 144), (504, 214),
    ]
    mp = fill_ink_shape(ctx, mound, rng, mound_c, jitter=2.6)
    crosshatch_poly(ctx, mp, rng, spacing=5.2, angle=0.58, color=hex_rgba("#59635F", 0.36), width=1.0, cross=True)
    ink_path(ctx, mound, rng, width=3.0, color=ink, closed=True, jitter=2.0)

    # Tangled wet ribs & femurs poking out of mound
    for _ in range(22):
        bx = 64 + rng.random() * 390
        by = 98 + rng.random() * 102
        ang = rng.uniform(-1.2, 1.2)
        ln = rng.uniform(24, 56)
        p0 = (bx, by)
        p1 = (bx + math.cos(ang) * ln * 0.5, by + math.sin(ang) * ln * 0.5 - 8)
        p2 = (bx + math.cos(ang) * ln, by + math.sin(ang) * ln)
        ink_path(ctx, [p0, p1, p2], rng, width=5.0, color=ink, jitter=1.1, passes=1)
        ink_path(ctx, [p0, p1, p2], rng, width=2.4, color=bone, jitter=0.9, passes=1)

    # 3 sunken skulls nestled in mound
    for sx, sy, sc in [(164, 134, 1.0), (288, 106, 1.1), (368, 152, 0.92)]:
        sk = circle_poly(sx, sy, 17 * sc, 15 * sc, 12)
        fill_ink_shape(ctx, sk, rng, hex_rgba("#38403C"), jitter=1.0)
        ink_path(ctx, sk, rng, width=2.2, color=ink, closed=True, jitter=0.8)
        ink_path(ctx, [(sx - 12 * sc, sy - 8 * sc), (sx, sy - 14 * sc), (sx + 12 * sc, sy - 8 * sc)], rng, width=1.6, color=bone_hi, jitter=0.5, passes=1)
        fill_ink_shape(ctx, circle_poly(sx - 6 * sc, sy, 4 * sc, 4.5 * sc, 8), rng, ink, jitter=0.3)
        fill_ink_shape(ctx, circle_poly(sx + 6 * sc, sy, 4 * sc, 4.5 * sc, 8), rng, ink, jitter=0.3)

    # Personal relics: cracked round spectacles, tarnished rings, discarded leather boot
    # Cracked spectacles near left-center
    for lx in (212, 232):
        ink_path(ctx, circle_poly(lx, 176, 8, 8, 12), rng, width=1.8, color=bone_hi, closed=True, jitter=0.4, passes=1)
    ink_path(ctx, [(220, 176), (224, 176)], rng, width=1.5, color=bone_hi, jitter=0.3, passes=1)
    ink_path(ctx, [(207, 171), (217, 181)], rng, width=1.0, color=ink, jitter=0.3, passes=1)
    # Tarnished brass rings scattered in filth
    for rx, ry in [(256, 192), (318, 186), (144, 198), (398, 194)]:
        ink_path(ctx, circle_poly(rx, ry, 5.0, 3.6, 10), rng, width=2.0, color=brass, closed=True, jitter=0.3, passes=1)
    # Discarded slumped boot on right edge
    boot = [(412, 162), (434, 160), (438, 192), (464, 198), (462, 212), (410, 212)]
    fill_ink_shape(ctx, boot, rng, hex_rgba("#1E2220"), jitter=1.0)
    ink_path(ctx, boot, rng, width=2.2, color=ink, closed=True, jitter=0.8)
    ink_path(ctx, [(416, 164), (432, 162)], rng, width=1.5, color=bone, jitter=0.5, passes=1)
    # Faint wet arterial stain near center
    stipple(ctx, 272, 166, 46, 18, 38, rng, gore)


# ==============================================================================
# 6. SLUMPED PREDECESSOR (180x160): dead traveler in exact player cloak + dead pole
# ==============================================================================
def draw_slumped_predecessor(ctx):
    rng = random.Random(60601)
    ink = hex_rgba("#050607")
    cloak = hex_rgba("#121515")
    ash_hi = hex_rgba("#6E7773", 0.72)

    stipple(ctx, 90, 152, 64, 4, 34, rng, hex_rgba("#050607", 0.58))

    # Extinguished, cracked lantern pole lying fallen on floor (ZERO glow)
    ink_path(ctx, [(16, 148), (118, 114), (162, 102)], rng, width=4.0, color=ink, jitter=1.0, passes=2)
    ink_path(ctx, [(16, 148), (162, 102)], rng, width=1.2, color=ash_hi, jitter=0.7, passes=1)
    # Dead unlit glass lantern hanging limp on right end
    ink_path(ctx, [(154, 104), (156, 134)], rng, width=1.6, color=ink, jitter=0.6, passes=1)
    jar = [(149, 134), (163, 134), (161, 150), (151, 150)]
    fill_ink_shape(ctx, jar, rng, hex_rgba("#222625", 0.9), jitter=0.7)
    ink_path(ctx, jar, rng, width=1.8, color=ink, closed=True, jitter=0.5)
    ink_path(ctx, [(151, 138), (160, 146)], rng, width=1.0, color=ash_hi, jitter=0.4, passes=1)

    # Slumped, motionless tattered cloak seated on ground
    body = [
        (46, 152), (54, 104), (74, 72), (104, 76), (126, 108), (134, 152),
        (114, 146), (98, 154), (78, 146), (62, 154),
    ]
    bp = fill_ink_shape(ctx, body, rng, cloak, jitter=1.6)
    crosshatch_poly(ctx, bp, rng, spacing=4.6, angle=1.32, color=hex_rgba("#59635F", 0.36), width=0.95, cross=False)
    ink_path(ctx, body, rng, width=2.8, color=ink, closed=True, jitter=1.3)
    ink_path(ctx, [(56, 104), (76, 74), (102, 78)], rng, width=1.6, color=ash_hi, jitter=0.8, passes=1)

    # Wide-brimmed traveler hat tilted forward over dead face (matching player silhouette!)
    head = circle_poly(88, 66, 13, 13, 12)
    fill_ink_shape(ctx, head, rng, hex_rgba("#090B0B"), jitter=0.8)
    hat = [(50, 56), (92, 46), (132, 62), (128, 68), (90, 56), (52, 62)]
    fill_ink_shape(ctx, hat, rng, hex_rgba("#161B1A"), jitter=1.1)
    ink_path(ctx, hat, rng, width=2.4, color=ink, closed=True, jitter=0.9)
    ink_path(ctx, [(54, 56), (92, 48), (128, 61)], rng, width=1.6, color=ash_hi, jitter=0.6, passes=1)


# ==============================================================================
# 7. FALSE HORIZON SHAFTS (1280x720): endless sunken concrete bunker shafts, ZERO sky
# ==============================================================================
def draw_false_horizon_shafts(ctx):
    rng = random.Random(70701)
    W, H = 1280, 720
    # Cold dead ash mist gradient (zero sky blue, zero sun, pure claustrophobic funeral fog)
    bg = cairo.LinearGradient(0, 0, 0, H)
    bg.add_color_stop_rgba(0.0, 0.055, 0.062, 0.060, 1.0)
    bg.add_color_stop_rgba(0.45, 0.145, 0.162, 0.156, 1.0)
    bg.add_color_stop_rgba(0.72, 0.095, 0.106, 0.102, 1.0)
    bg.add_color_stop_rgba(1.0, 0.032, 0.036, 0.038, 1.0)
    ctx.set_source(bg)
    ctx.rectangle(0, 0, W, H)
    ctx.fill()

    # Vanishing point dead center-right: endless identical concrete bunker monoliths & shaft tiers
    vx, vy = 640.0, 345.0

    # Far receding ash-fog mega-pillars (depth layers 0=farthest -> 3=closest)
    layers = [
        (16, 0.34, hex_rgba("#2B312F", 0.52), 18),
        (10, 0.56, hex_rgba("#1D2220", 0.72), 34),
        (7, 0.78, hex_rgba("#121615", 0.88), 58),
        (5, 1.0, hex_rgba("#080A0A", 0.98), 96),
    ]
    for count, depth, col, w_base in layers:
        for i in range(count):
            t = (i + 0.5) / float(count)
            px = t * W + (rng.random() - 0.5) * 45.0
            # Leave central sightline slightly clearer to show infinite abyss receding
            if abs(px - vx) < 85.0 * depth:
                continue
            pw = w_base * (0.75 + rng.random() * 0.5)
            pillar = [(px - pw * 0.5, 0), (px + pw * 0.5, 0), (px + pw * 0.5, H), (px - pw * 0.5, H)]
            pp = fill_ink_shape(ctx, pillar, rng, col, jitter=1.4)
            if depth >= 0.56:
                crosshatch_poly(ctx, pp, rng, spacing=8.0 / depth, angle=0.5, color=hex_rgba("#59635F", 0.18 * depth), width=0.9, cross=False)
            # Identical repeating horizontal bunker floor slabs & dead window slits on every tower
            step_y = int(42 + 44 * depth)
            for sy in range(20, H, step_y):
                ink_path(ctx, [(px - pw * 0.52, sy), (px + pw * 0.52, sy)], rng, width=2.2 * depth, color=hex_rgba("#040506", 0.85), jitter=0.9, passes=1)
                if depth >= 0.5:
                    # Tiny dead bunker shaft opening
                    sw = pw * 0.34
                    sh = step_y * 0.34
                    ctx.set_source_rgba(*hex_rgba("#040505", 0.92))
                    ctx.rectangle(px - sw * 0.5, sy + step_y * 0.3, sw, sh)
                    ctx.fill()

    # Receding horizontal catwalk bridges & hanging dead cables across the chasm
    for by in (120, 215, 310, 420, 535, 640):
        ink_path(ctx, [(0, by), (W, by + (rng.random() - 0.5) * 14)], rng, width=3.5 if abs(by - vy) > 120 else 1.8, color=hex_rgba("#0A0D0C", 0.82), jitter=1.6, passes=1)
    for _ in range(24):
        cx = rng.random() * W
        ink_path(ctx, [(cx, 0), (cx + (rng.random() - 0.5) * 28, H * rng.uniform(0.35, 0.95))], rng, width=1.4, color=hex_rgba("#060808", 0.72), jitter=2.4, passes=1)

    # Heavy ash-fog haze in the infinite center vanishing chasm (NO sky, NO warmth)
    g_fog = cairo.RadialGradient(vx, vy, 20, vx, vy, 460)
    g_fog.add_color_stop_rgba(0, 0.24, 0.27, 0.26, 0.52)
    g_fog.add_color_stop_rgba(0.55, 0.11, 0.125, 0.12, 0.22)
    g_fog.add_color_stop_rgba(1, 0.02, 0.024, 0.026, 0.78)
    ctx.set_source(g_fog)
    ctx.rectangle(0, 0, W, H)
    ctx.fill()

    # Jagged dark foreground concrete breach framing the view
    for side in (-1, 1):
        bx = 0 if side < 0 else W
        breach = [
            (bx, 0), (bx - side * 220, 0), (bx - side * 140, 140), (bx - side * 190, 310),
            (bx - side * 130, 510), (bx - side * 240, H), (bx, H),
        ]
        fill_ink_shape(ctx, breach, rng, hex_rgba("#040506", 0.98), jitter=3.0)
    # Top and bottom jagged overhang
    fill_ink_shape(ctx, [(0, 0), (W, 0), (W, 64), (860, 42), (640, 74), (360, 38), (0, 68)], rng, hex_rgba("#040506", 0.98), jitter=2.5)
    fill_ink_shape(ctx, [(0, H), (W, H), (W, H - 72), (880, H - 48), (620, H - 68), (340, H - 44), (0, H - 78)], rng, hex_rgba("#040506", 0.98), jitter=2.5)

    # Drifting dead ash stipples across entire panorama
    stipple(ctx, vx, vy, 600, 320, 320, rng, hex_rgba("#8A948E", 0.22))


def save_png(rel_path, w, h, draw_fn):
    out_path = os.path.join(ART_ROOT, rel_path)
    os.makedirs(os.path.dirname(out_path), exist_ok=True)
    surf = cairo.ImageSurface(cairo.FORMAT_ARGB32, w, h)
    ctx = cairo.Context(surf)
    draw_fn(ctx)
    surf.write_to_png(out_path)
    print(f"WROTE {out_path} ({w}x{h})")


def main():
    save_png("enemies/spore_tick_sheet.png", 80 * 4, 64, lambda ctx: [draw_spore_tick(ctx, i * 80, i) for i in range(4)])
    save_png("enemies/grafted_choir_sheet.png", 280 * 7, 260, lambda ctx: [draw_grafted_choir(ctx, i * 280, i) for i in range(7)])
    save_png("enemies/rat_king_sheet.png", 240 * 6, 192, lambda ctx: [draw_rat_king(ctx, i * 240, i) for i in range(6)])
    save_png("murals/containment_rib_arch.png", 960, 540, draw_containment_rib_arch)
    save_png("murals/crypt_bone_pile.png", 520, 220, draw_crypt_bone_pile)
    save_png("murals/slumped_predecessor.png", 180, 160, draw_slumped_predecessor)
    save_png("murals/false_horizon_shafts.png", 1280, 720, draw_false_horizon_shafts)


if __name__ == "__main__":
    main()
