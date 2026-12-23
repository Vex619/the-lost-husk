#!/usr/bin/env python3
"""Hand-drawn inked entity sprite-sheet generator for Order #003.
Matches tools/build_hand_drawn_art.py pycairo flexible-nib ink + crosshatching aesthetic.
Outputs transparent RGBA PNG sheets to assets/art/ch01/enemies/:
  - husk_crawler_sheet.png     (5 frames x 128x96 = 640x96)
  - weeping_watcher_sheet.png  (4 frames x 112x240 = 448x240)
  - flayed_archivist_sheet.png (6 frames x 240x240 = 1440x240)
  - hallucination_stings.png   (2 frames x 256x256 = 512x256)
"""
import math
import os
import random
import cairo

OUT_DIR = "/home/dharmishthantal/the-lost-husk/assets/art/ch01/enemies"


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


def draw_circle_poly(cx, cy, rx, ry, segs=16):
    return [(cx + math.cos(i * math.tau / segs) * rx, cy + math.sin(i * math.tau / segs) * ry) for i in range(segs)]


# ==============================================================================
# 1. HUSK CRAWLER (5 frames x 128x96): 0-3 uneven scuttling gait, 4 hurt recoil
# ==============================================================================
def draw_husk_crawler_frame(ctx, ox, frame):
    rng = random.Random(3101 + frame * 523)
    ctx.save()
    ctx.translate(ox, 0)

    is_hurt = (frame == 4)
    bob = [0.0, 5.0, -3.0, 3.0, -7.0][frame]
    hunch = [0.0, 4.0, -4.0, 2.0, -10.0][frame]
    # Legs stride offsets (4 bent arachnid-knuckle legs)
    leg_phases = [
        [(-10, 0), (-4, -8), (6, -3), (12, 0)],
        [(-4, -7), (4, 0), (10, -7), (4, 0)],
        [(6, 0), (10, -6), (-2, 0), (-6, -6)],
        [(0, -6), (-8, 0), (4, -5), (10, 0)],
        [(-14, -9), (-6, -12), (8, -11), (15, -6)],
    ][frame]

    ink = hex_rgba("#050607")
    body_dark = hex_rgba("#101413")
    bone = hex_rgba("#8A948E", 0.85)
    bone_hi = hex_rgba("#B6C0BA", 0.72)
    rot_dim = hex_rgba("#1B7A4B", 0.92)
    rot_hi = hex_rgba("#3AFF9C", 0.88)
    gore = hex_rgba("#8F2424", 0.92)
    gore_hi = hex_rgba("#C93636", 0.92)

    # Back-side spindly legs
    back_bases = [(42, 54 + bob), (64, 52 + bob)]
    for i, (bx, by) in enumerate(back_bases):
        dx, dy = leg_phases[i]
        knee = (bx + dx * 0.5 - 8, by - 16 + dy * 0.4)
        foot = (bx + dx - 14, 90 + dy)
        ink_path(ctx, [(bx, by), knee, foot], rng, width=3.4, color=hex_rgba("#090C0B"), jitter=1.3, passes=2)
        ink_path(ctx, [(bx, by), knee], rng, width=1.2, color=hex_rgba("#59635F", 0.55), jitter=0.8, passes=1)

    # Hunched chitin/ribbed carapace torso (facing RIGHT)
    torso = [
        (24, 62 + bob),
        (30, 42 + bob + hunch * 0.4),
        (50, 30 + bob + hunch * 0.5),
        (74, 34 + bob + hunch * 0.2),
        (92, 48 + bob),
        (86, 66 + bob),
        (58, 70 + bob),
        (32, 68 + bob),
    ]
    tp = fill_ink_shape(ctx, torso, rng, body_dark, jitter=1.5)
    crosshatch_poly(ctx, tp, rng, spacing=4.2, angle=0.55, color=hex_rgba("#76827B", 0.45), width=1.0, cross=True)
    ink_path(ctx, torso, rng, width=2.8, color=ink, closed=True, jitter=1.4)

    # Exposed jagged spine ridges + bioluminescent spore pustules along back
    for si, (sx, sy) in enumerate([(38, 37), (52, 31), (66, 33), (78, 40)]):
        sy_cur = sy + bob + hunch * 0.35
        ridge = [(sx - 4, sy_cur + 5), (sx + 1, sy_cur - 7), (sx + 6, sy_cur + 4)]
        fill_ink_shape(ctx, ridge, rng, hex_rgba("#232927"), jitter=0.9)
        ink_path(ctx, ridge, rng, width=1.5, color=bone_hi, jitter=0.8, passes=1)
        if si in (1, 2):
            g = cairo.RadialGradient(sx + 1, sy_cur + 4, 1, sx + 1, sy_cur + 4, 8)
            g.add_color_stop_rgba(0, *(gore_hi if is_hurt else rot_hi))
            g.add_color_stop_rgba(0.65, *(gore if is_hurt else rot_dim))
            g.add_color_stop_rgba(1, 0.04, 0.08, 0.06, 0.0)
            fill_ink_shape(ctx, draw_circle_poly(sx + 1, sy_cur + 4, 6.5, 5.5, 10), rng, g, jitter=0.8)

    # Exposed curved bone ribs along flank
    for ri in range(4):
        rx = 42 + ri * 10
        ry_top = 42 + bob + ri * 1.4
        ink_path(
            ctx,
            [(rx, ry_top), (rx - 3, ry_top + 11), (rx + 2, ry_top + 20)],
            rng,
            width=2.1,
            color=bone if not is_hurt else gore_hi,
            jitter=0.9,
            passes=1,
        )

    # Hurt fracture / arterial split across torso
    if is_hurt:
        ink_path(ctx, [(36, 46 + bob), (56, 52 + bob), (76, 44 + bob)], rng, width=2.6, color=gore_hi, jitter=1.1, passes=2)
        ink_path(ctx, [(52, 34 + bob), (60, 50 + bob), (54, 66 + bob)], rng, width=1.8, color=rot_hi, jitter=1.0, passes=1)

    # Dragging cracked skull-head (facing RIGHT, recoiled up on hurt)
    hx = 94 + (4 if frame in (0, 2) else 0) - (6 if is_hurt else 0)
    hy = 52 + bob - (12 if is_hurt else 0)
    skull = [
        (hx - 14, hy - 10),
        (hx + 2, hy - 14),
        (hx + 16, hy - 5),
        (hx + 18, hy + 8),
        (hx + 6, hy + 13),
        (hx - 10, hy + 10),
    ]
    sp = fill_ink_shape(ctx, skull, rng, hex_rgba("#2B312E"), jitter=1.2)
    crosshatch_poly(ctx, sp, rng, spacing=3.8, angle=-0.7, color=hex_rgba("#090C0B", 0.55), width=0.9, cross=False)
    ink_path(ctx, skull, rng, width=2.4, color=ink, closed=True, jitter=1.1)
    # Pale upper skull highlight rim
    ink_path(ctx, [(hx - 11, hy - 9), (hx + 2, hy - 12), (hx + 13, hy - 5)], rng, width=1.7, color=bone_hi, jitter=0.7, passes=1)
    # Sunken glowing slit eye
    eye_col = gore_hi if is_hurt else rot_hi
    fill_ink_shape(ctx, draw_circle_poly(hx + 6, hy - 2, 4.2, 3.0, 10), rng, ink, jitter=0.5)
    fill_ink_shape(ctx, draw_circle_poly(hx + 7, hy - 2, 2.0, 1.5, 8), rng, eye_col, jitter=0.3)
    # Split jaw / teeth
    jaw_drop = 9 if is_hurt else (4 if frame % 2 == 1 else 2)
    ink_path(ctx, [(hx + 2, hy + 10), (hx + 15, hy + 10 + jaw_drop), (hx + 10, hy + 15 + jaw_drop)], rng, width=2.0, color=bone, jitter=0.8, passes=1)

    # Front-side crooked knuckle legs (foreground high-contrast)
    front_bases = [(46, 58 + bob), (76, 58 + bob)]
    for i, (bx, by) in enumerate(front_bases):
        dx, dy = leg_phases[i + 2]
        knee = (bx + dx * 0.6 + (10 if i == 1 else -4), by - 14 + dy * 0.5)
        foot = (bx + dx + (16 if i == 1 else -8), 91 + dy)
        ink_path(ctx, [(bx, by), knee, foot], rng, width=4.0, color=ink, jitter=1.3, passes=2)
        ink_path(ctx, [(bx, by), knee, foot], rng, width=1.4, color=bone, jitter=0.8, passes=1)

    # Ground shadow contact wisps
    stipple(ctx, 64, 91, 34, 3, 24, rng, hex_rgba("#050607", 0.55))
    ctx.restore()


# ==============================================================================
# 2. WEEPING WATCHER (4 frames x 112x240): 0-2 motionless stare, 3 unhinged jaw
# ==============================================================================
def draw_weeping_watcher_frame(ctx, ox, frame):
    rng = random.Random(4201 + frame * 619)
    ctx.save()
    ctx.translate(ox, 0)

    is_snap = (frame == 3)
    tilt = [-0.035, 0.0, 0.045, -0.06][frame]

    ink = hex_rgba("#050607")
    shroud = hex_rgba("#0D100F", 0.96)
    bone = hex_rgba("#8A948E", 0.78)
    bone_hi = hex_rgba("#C2CCC6", 0.80)
    gore = hex_rgba("#8F2424", 0.88)

    # Impossibly tall gaunt shrouded body (root at bottom y=236)
    body = [
        (44, 68), (68, 68),
        (76, 98), (72, 146), (78, 198), (82, 234),
        (68, 224), (62, 236), (54, 222), (46, 235), (36, 224), (30, 234),
        (36, 186), (40, 140), (36, 96),
    ]
    bp = fill_ink_shape(ctx, body, rng, shroud, jitter=1.6)
    crosshatch_poly(ctx, bp, rng, spacing=4.6, angle=1.48, color=hex_rgba("#59635F", 0.36), width=0.95, cross=False)
    crosshatch_poly(ctx, bp, rng, spacing=7.0, angle=0.55, color=hex_rgba("#8A948E", 0.20), width=0.8, cross=False)
    ink_path(ctx, body, rng, width=2.8, color=ink, closed=True, jitter=1.5)

    # Subtle vertical pale rim highlight on left edge so silhouette reads in darkness
    ink_path(ctx, [(40, 74), (37, 118), (41, 168), (34, 222)], rng, width=1.6, color=hex_rgba("#8A948E", 0.55), jitter=1.1, passes=1)
    ink_path(ctx, [(70, 74), (74, 122), (71, 174)], rng, width=1.1, color=hex_rgba("#59635F", 0.42), jitter=1.1, passes=1)

    # Sunken rib impressions through skin-stretched shroud
    for ry in (92, 104, 116, 128):
        ink_path(ctx, [(45, ry), (56, ry + 3), (67, ry)], rng, width=1.3, color=hex_rgba("#6E7872", 0.45), jitter=0.9, passes=1)

    # Elongated arms hanging impossibly low past knees with thin splayed fingers
    for side, ax, bx in [(-1, 38, 26), (1, 74, 86)]:
        elbow_x = ax + side * (7 if not is_snap else 12)
        hand_x = bx + side * (2 if not is_snap else 7)
        hand_y = 198 if not is_snap else 184
        ink_path(ctx, [(ax, 76), (elbow_x, 138), (hand_x, hand_y)], rng, width=4.6, color=ink, jitter=1.3, passes=2)
        ink_path(ctx, [(ax, 76), (elbow_x, 138), (hand_x, hand_y)], rng, width=1.3, color=bone, jitter=0.9, passes=1)
        for fi in (-5, 0, 5):
            ink_path(ctx, [(hand_x, hand_y), (hand_x + fi, hand_y + 18 + abs(fi))], rng, width=1.5, color=ink, jitter=0.8, passes=1)
            ink_path(ctx, [(hand_x, hand_y), (hand_x + fi, hand_y + 16)], rng, width=0.8, color=bone, jitter=0.6, passes=1)

    # Head with subtle tilt (frames 0-2) or violent unhinged-jaw snap (frame 3)
    ctx.save()
    ctx.translate(56, 52)
    ctx.rotate(tilt)
    if not is_snap:
        head = [
            (-16, -24), (-4, -32), (8, -31), (17, -20),
            (16, 2), (9, 18), (0, 22), (-10, 18), (-16, 2),
        ]
    else:
        head = [
            (-18, -28), (-4, -36), (10, -35), (19, -22),
            (18, 4), (13, 38), (0, 44), (-13, 38), (-18, 4),
        ]
    hp = fill_ink_shape(ctx, head, rng, hex_rgba("#272C2A"), jitter=1.1)
    crosshatch_poly(ctx, hp, rng, spacing=3.5, angle=0.85, color=hex_rgba("#090B0A", 0.55), width=0.9, cross=True)
    ink_path(ctx, head, rng, width=2.4, color=ink, closed=True, jitter=1.0)
    # Pale cranium rim
    ink_path(ctx, [(-15, -20), (-4, -30), (9, -29), (16, -18)], rng, width=1.8, color=bone_hi, jitter=0.7, passes=1)

    # Deep hollow eye sockets + pinprick pale staring pupils + black tear tracks
    for ex in (-7, 7):
        rx = 5.4 if is_snap else 4.2
        ry = 6.2 if is_snap else 4.8
        fill_ink_shape(ctx, draw_circle_poly(ex, -8, rx, ry, 12), rng, ink, jitter=0.5)
        if is_snap:
            ink_path(ctx, draw_circle_poly(ex, -8, rx + 1.0, ry + 1.0, 12), rng, width=1.4, color=bone_hi, closed=True, jitter=0.4, passes=1)
            fill_ink_shape(ctx, draw_circle_poly(ex, -8, 1.8, 1.8, 8), rng, hex_rgba("#E4ECE7", 0.95), jitter=0.2)
        else:
            fill_ink_shape(ctx, draw_circle_poly(ex, -8, 1.5, 1.5, 8), rng, bone_hi, jitter=0.2)
        # Black weeping tear streaks down cheeks
        ink_path(ctx, [(ex, -2), (ex + (0.8 if ex > 0 else -0.8), 10), (ex, 19)], rng, width=2.0, color=ink, jitter=0.8, passes=1)

    if is_snap:
        # Unhinged cavernous jaw lined with needle-thin bone teeth & arterial gullet streak
        mouth = [(-10, 4), (0, 2), (10, 4), (9, 34), (0, 39), (-9, 34)]
        fill_ink_shape(ctx, mouth, rng, ink, jitter=0.8)
        ink_path(ctx, [(0, 10), (0, 34)], rng, width=4.5, color=gore, jitter=0.9, passes=1)
        ink_path(ctx, mouth, rng, width=1.8, color=bone_hi, closed=True, jitter=0.7, passes=1)
        for tx in (-7, -3.5, 0, 3.5, 7):
            ink_path(ctx, [(tx, 4), (tx * 0.9, 11)], rng, width=1.2, color=bone_hi, jitter=0.4, passes=1)
            ink_path(ctx, [(tx, 34), (tx * 0.9, 27)], rng, width=1.2, color=bone_hi, jitter=0.4, passes=1)
    else:
        # Thin trembling sealed seam mouth
        ink_path(ctx, [(-6, 10), (0, 12), (6, 10)], rng, width=1.6, color=ink, jitter=0.6, passes=1)
    ctx.restore()
    ctx.restore()


# ==============================================================================
# 3. FLAYED ARCHIVIST MINI-BOSS (6 frames x 240x240)
#    0: STALK_A, 1: STALK_B, 2: TELEGRAPH (split ribcage #C93636 core),
#    3: LUNGE_CLEAVE, 4: SPORE_SLAM, 5: RECOVER
# ==============================================================================
def draw_flayed_archivist_frame(ctx, ox, frame):
    rng = random.Random(6301 + frame * 977)
    ctx.save()
    ctx.translate(ox, 0)

    ink = hex_rgba("#050607")
    coat = hex_rgba("#121615")
    bone = hex_rgba("#9AA49E", 0.90)
    bone_hi = hex_rgba("#D8E2DC", 0.92)
    gore = hex_rgba("#8F2424", 0.95)
    gore_hi = hex_rgba("#C93636", 1.0)
    gore_hot = hex_rgba("#FF6262", 0.95)
    rot_dim = hex_rgba("#1B7A4B", 0.92)
    rot_hi = hex_rgba("#3AFF9C", 0.95)

    # Base pose parameters (facing RIGHT so flip_h works cleanly like BunkerBrute/HuskCrawler)
    # Foot ground line y = 230
    if frame == 0:  # STALK A (uneven limp)
        tx, ty, lean = 116, 118, 0.14
        l_foot, r_foot = (88, 228), (138, 228)
        shoulder = (tx - 16, ty - 14)
        elbow = (tx - 38, ty + 18)
        cleaver_base, cleaver_tip = (76, 158), (28, 224)
        rib_split = 0.0
    elif frame == 1:  # STALK B (dragging buckle)
        tx, ty, lean = 122, 126, 0.22
        l_foot, r_foot = (104, 228), (146, 224)
        shoulder = (tx - 14, ty - 12)
        elbow = (tx - 34, ty + 20)
        cleaver_base, cleaver_tip = (86, 166), (40, 226)
        rib_split = 0.0
    elif frame == 2:  # TELEGRAPH (hunched ribcage splits open exposing #C93636 core + high-contrast rim)
        tx, ty, lean = 116, 110, -0.08
        l_foot, r_foot = (80, 228), (144, 228)
        shoulder = (tx - 24, ty - 22)
        elbow = (tx - 48, ty - 46)
        cleaver_base, cleaver_tip = (84, 52), (168, 22)
        rib_split = 1.0
    elif frame == 3:  # LUNGE_CLEAVE (horizontal lunge slash right)
        tx, ty, lean = 128, 124, 0.36
        l_foot, r_foot = (68, 228), (136, 228)
        shoulder = (tx + 12, ty - 16)
        elbow = (tx + 36, ty - 6)
        cleaver_base, cleaver_tip = (176, 120), (232, 114)
        rib_split = 0.55
    elif frame == 4:  # SPORE_SLAM (heavy crouch slamming cleaver into floor + spore burst)
        tx, ty, lean = 114, 150, 0.32
        l_foot, r_foot = (74, 228), (140, 228)
        shoulder = (tx + 16, ty - 12)
        elbow = (tx + 36, ty + 10)
        cleaver_base, cleaver_tip = (160, 182), (218, 226)
        rib_split = 0.35
    else:  # 5: RECOVER (staggered on knee, vulnerable)
        tx, ty, lean = 114, 156, 0.28
        l_foot, r_foot = (84, 228), (140, 228)
        shoulder = (tx + 14, ty - 12)
        elbow = (tx + 32, ty + 12)
        cleaver_base, cleaver_tip = (156, 186), (186, 228)
        rib_split = 0.25

    # Ground shadow
    stipple(ctx, 118, 229, 64, 5, 40, rng, hex_rgba("#050607", 0.6))

    # Telegraph aura halo behind torso so #C93636 telegraph pops crisply even in darkness
    if frame == 2:
        g = cairo.RadialGradient(tx + 8, ty + 4, 8, tx + 8, ty + 4, 84)
        g.add_color_stop_rgba(0, *hex_rgba("#C93636", 0.55))
        g.add_color_stop_rgba(0.55, *hex_rgba("#8F2424", 0.25))
        g.add_color_stop_rgba(1, 0.0, 0.0, 0.0, 0.0)
        ctx.set_source(g)
        ctx.arc(tx + 8, ty + 4, 84, 0, math.tau)
        ctx.fill()

    # Legs (asymmetrical gnarled clinical trousers + exposed ankle bone)
    pelvis = (tx - 6, ty + 46)
    l_knee = ((pelvis[0] + l_foot[0]) * 0.5 - 12, (pelvis[1] + l_foot[1]) * 0.5 - 4)
    r_knee = ((pelvis[0] + r_foot[0]) * 0.5 + 14, (pelvis[1] + r_foot[1]) * 0.5 - 6)
    for knee, foot in [(l_knee, l_foot), (r_knee, r_foot)]:
        ink_path(ctx, [pelvis, knee, foot], rng, width=11.0, color=ink, jitter=1.6, passes=2)
        ink_path(ctx, [pelvis, knee, foot], rng, width=6.5, color=coat, jitter=1.2, passes=1)
        ink_path(ctx, [knee, foot], rng, width=1.8, color=bone, jitter=0.9, passes=1)

    # Tattered clinical archivist apron / coat tails
    apron = [
        (tx - 34, ty + 20), (tx + 30, ty + 24),
        (tx + 38, ty + 82), (tx + 18, ty + 96), (tx + 8, ty + 80),
        (tx - 10, ty + 98), (tx - 26, ty + 84), (tx - 42, ty + 92),
    ]
    ap = fill_ink_shape(ctx, apron, rng, hex_rgba("#141918", 0.96), jitter=1.8)
    crosshatch_poly(ctx, ap, rng, spacing=5.2, angle=1.42, color=hex_rgba("#6E7872", 0.34), width=1.0, cross=False)
    ink_path(ctx, apron, rng, width=2.8, color=ink, closed=True, jitter=1.5)

    # Hunched torso + shoulders
    ctx.save()
    ctx.translate(tx, ty)
    ctx.rotate(lean)

    torso = [
        (-36, -34), (-14, -50), (18, -46), (38, -24),
        (34, 24), (16, 48), (-20, 46), (-36, 18),
    ]
    tp = fill_ink_shape(ctx, torso, rng, coat, jitter=1.8)
    crosshatch_poly(ctx, tp, rng, spacing=4.6, angle=0.62, color=hex_rgba("#76827B", 0.38), width=1.05, cross=True)
    ink_path(ctx, torso, rng, width=3.2, color=ink, closed=True, jitter=1.5)
    # High-contrast upper rim (brighter on TELEGRAPH so it reads immediately)
    rim_col = bone_hi if frame == 2 else hex_rgba("#8A948E", 0.65)
    rim_w = 2.8 if frame == 2 else 1.8
    ink_path(ctx, [(-34, -26), (-14, -48), (18, -44), (35, -22)], rng, width=rim_w, color=rim_col, jitter=1.0, passes=1)

    # Dorsal surgical spine-hooks protruding from hunched back
    for hx, hy in [(-24, -42), (-10, -48), (4, -46)]:
        ink_path(ctx, [(hx, hy), (hx - 9, hy - 15), (hx - 2, hy - 19)], rng, width=2.4, color=bone, jitter=0.8, passes=1)

    # Split ribcage + exposed arterial core (#C93636 on TELEGRAPH, muted otherwise)
    if rib_split > 0.0:
        cavity_w = 12.0 + 18.0 * rib_split
        cavity_h = 26.0 + 12.0 * rib_split
        cavity = [
            (2 - cavity_w * 0.45, -cavity_h * 0.75),
            (6 + cavity_w * 0.55, -cavity_h * 0.65),
            (10 + cavity_w * 0.65, 0),
            (6 + cavity_w * 0.50, cavity_h * 0.72),
            (2 - cavity_w * 0.40, cavity_h * 0.75),
            (-2 - cavity_w * 0.50, 0),
        ]
        fill_ink_shape(ctx, cavity, rng, hex_rgba("#2B0909", 0.96), jitter=1.1)
        g_core = cairo.RadialGradient(6, -2, 2, 6, -2, cavity_w * 0.95)
        if frame == 2:
            g_core.add_color_stop_rgba(0, *gore_hot)
            g_core.add_color_stop_rgba(0.45, *gore_hi)
            g_core.add_color_stop_rgba(1, *gore)
        else:
            g_core.add_color_stop_rgba(0, *gore_hi)
            g_core.add_color_stop_rgba(1, *hex_rgba("#4A1111", 0.9))
        fill_ink_shape(ctx, draw_circle_poly(6, -2, cavity_w * 0.52, cavity_h * 0.48, 12), rng, g_core, jitter=1.2)
        # Splayed jagged rib bones pried outward on both sides of cavity
        for ri in range(-2, 3):
            ry = ri * 10.0
            splay = 12.0 + 16.0 * rib_split
            ink_path(ctx, [(-4, ry), (-4 - splay, ry - 5), (-8 - splay * 1.15, ry + 3)], rng, width=2.8, color=bone_hi if frame == 2 else bone, jitter=0.8, passes=1)
            ink_path(ctx, [(14, ry), (14 + splay, ry - 4), (18 + splay * 1.15, ry + 4)], rng, width=2.8, color=bone_hi if frame == 2 else bone, jitter=0.8, passes=1)
        # Arterial sinew strands crossing open chest
        for si in (-8, 0, 9):
            ink_path(ctx, [(-8, si), (8, si + 3), (22, si - 2)], rng, width=1.6, color=gore_hot if frame == 2 else gore_hi, jitter=1.0, passes=1)
    else:
        # Sutured closed sternum seam with subtle #8F2424 seepage
        ink_path(ctx, [(8, -26), (10, 0), (8, 28)], rng, width=3.0, color=gore, jitter=0.9, passes=1)
        for sy in (-20, -8, 4, 16):
            ink_path(ctx, [(0, sy), (18, sy + 2)], rng, width=2.0, color=bone, jitter=0.6, passes=1)

    # Crooked bone-mask / clinical head (tilted & gaunt)
    hx = 18 if frame != 2 else 10
    hy = -54 if frame != 2 else -62
    head = [
        (hx - 18, hy - 22), (hx, hy - 30), (hx + 18, hy - 20),
        (hx + 22, hy + 2), (hx + 12, hy + 18), (hx - 8, hy + 16), (hx - 20, hy),
    ]
    hp = fill_ink_shape(ctx, head, rng, hex_rgba("#29302D"), jitter=1.2)
    crosshatch_poly(ctx, hp, rng, spacing=3.8, angle=-0.65, color=hex_rgba("#080A09", 0.55), width=0.9, cross=True)
    ink_path(ctx, head, rng, width=2.6, color=ink, closed=True, jitter=1.1)
    ink_path(ctx, [(hx - 15, hy - 18), (hx, hy - 28), (hx + 16, hy - 18)], rng, width=2.0, color=bone_hi, jitter=0.7, passes=1)
    # Hollow visor eye-slits (glow #C93636 during TELEGRAPH/LUNGE, dim bone otherwise)
    eye_c = gore_hot if frame in (2, 3) else rot_hi
    for ex in (hx + 2, hx + 13):
        fill_ink_shape(ctx, draw_circle_poly(ex, hy - 4, 4.0, 3.2, 10), rng, ink, jitter=0.4)
        fill_ink_shape(ctx, draw_circle_poly(ex + 0.5, hy - 4, 2.0, 1.6, 8), rng, eye_c, jitter=0.2)
    # Stitched jaw braces
    ink_path(ctx, [(hx - 4, hy + 8), (hx + 16, hy + 6)], rng, width=2.2, color=ink, jitter=0.6, passes=1)
    for tx in (hx, hx + 6, hx + 12):
        ink_path(ctx, [(tx, hy + 3), (tx, hy + 12)], rng, width=1.4, color=bone_hi, jitter=0.4, passes=1)
    ctx.restore()

    # Weapon arm + jagged surgical bone-cleaver / rib-spreader
    ink_path(ctx, [shoulder, elbow, cleaver_base], rng, width=9.0, color=ink, jitter=1.4, passes=2)
    ink_path(ctx, [shoulder, elbow, cleaver_base], rng, width=4.2, color=hex_rgba("#2B312E"), jitter=1.0, passes=1)
    ink_path(ctx, [shoulder, elbow, cleaver_base], rng, width=1.4, color=bone, jitter=0.7, passes=1)

    # Cleaver blade polygon perpendicular to handle->tip vector
    vx = cleaver_tip[0] - cleaver_base[0]
    vy = cleaver_tip[1] - cleaver_base[1]
    vlen = max(math.hypot(vx, vy), 1.0)
    ux, uy = vx / vlen, vy / vlen
    nx, ny = -uy, ux
    blade = [
        (cleaver_base[0] + ux * 10 - nx * 4, cleaver_base[1] + uy * 10 - ny * 4),
        (cleaver_tip[0] - nx * 6, cleaver_tip[1] - ny * 6),
        (cleaver_tip[0] + ux * 12 + nx * 3, cleaver_tip[1] + uy * 12 + ny * 3),
        (cleaver_tip[0] - ux * 12 + nx * 18, cleaver_tip[1] - uy * 12 + ny * 18),
        (cleaver_base[0] + ux * 18 + nx * 14, cleaver_base[1] + uy * 18 + ny * 14),
    ]
    fill_ink_shape(ctx, blade, rng, hex_rgba("#38403D"), jitter=1.1)
    crosshatch_poly(ctx, blade, rng, spacing=4.0, angle=0.8, color=hex_rgba("#090B0A", 0.55), width=0.9, cross=False)
    ink_path(ctx, blade, rng, width=2.4, color=ink, closed=True, jitter=1.0)
    # Sharp bright bone-steel cutting edge + blood smear
    edge_col = gore_hot if frame in (2, 3) else bone_hi
    ink_path(ctx, [blade[1], blade[2], blade[3], blade[4]], rng, width=2.2, color=edge_col, jitter=0.7, passes=1)
    ink_path(ctx, [cleaver_base, (cleaver_base[0] - ux * 18, cleaver_base[1] - uy * 18)], rng, width=4.0, color=ink, jitter=0.8, passes=1)

    # Frame-specific combat FX baked into frame
    if frame == 3:
        # Lunge speed streaks & arterial spray
        for sy in (98, 114, 130):
            ink_path(ctx, [(24, sy), (88, sy + 2)], rng, width=2.2, color=gore_hi, jitter=1.2, passes=1)
            ink_path(ctx, [(16, sy + 6), (68, sy + 6)], rng, width=1.4, color=bone, jitter=1.0, passes=1)
    elif frame == 4:
        # Ground spore-slam shock arcs (#3AFF9C / #1B7A4B)
        for sx in (-66, -34, 34, 66):
            cx = 178 + sx * 0.7
            ink_path(ctx, [(cx, 228), (cx + sx * 0.35, 204 - abs(sx) * 0.25)], rng, width=3.2, color=rot_hi, jitter=1.5, passes=2)
            ink_path(ctx, [(cx, 228), (cx + sx * 0.25, 212)], rng, width=5.0, color=rot_dim, jitter=1.2, passes=1)
        stipple(ctx, 180, 218, 48, 14, 36, rng, rot_hi)

    ctx.restore()


# ==============================================================================
# 4. HALLUCINATION STINGS (2 frames x 256x256): stark 1-bit monochrome woodcut
#    0: Hollow staring face, 1: Split ribcage with skeletal hands prying open
# ==============================================================================
def draw_hallucination_stings(ctx):
    white = hex_rgba("#DCE4DF", 0.96)
    ink = hex_rgba("#050607", 0.98)

    # Frame 0: Hollow staring face emerging from jagged crosshatched ink
    rng = random.Random(8801)
    ctx.save()
    face = [
        (72, 42), (128, 22), (184, 42),
        (206, 108), (190, 184), (156, 232), (128, 240), (100, 232), (66, 184), (50, 108),
    ]
    fp = fill_ink_shape(ctx, face, rng, ink, jitter=2.8)
    crosshatch_poly(ctx, fp, rng, spacing=5.2, angle=0.52, color=white, width=1.15, cross=True)
    # Re-blacken hollow center planes
    fill_ink_shape(ctx, draw_circle_poly(128, 124, 52, 76, 16), rng, hex_rgba("#050607", 0.72), jitter=2.4)
    ink_path(ctx, face, rng, width=3.2, color=white, closed=True, jitter=2.5, passes=2)

    # Wide staring hollow eyes
    for ex in (96, 160):
        fill_ink_shape(ctx, draw_circle_poly(ex, 102, 22, 26, 14), rng, ink, jitter=1.6)
        ink_path(ctx, draw_circle_poly(ex, 102, 22, 26, 14), rng, width=2.6, color=white, closed=True, jitter=1.4, passes=2)
        fill_ink_shape(ctx, draw_circle_poly(ex, 102, 5.5, 5.5, 10), rng, white, jitter=0.5)
        fill_ink_shape(ctx, draw_circle_poly(ex, 102, 2.2, 2.2, 8), rng, ink, jitter=0.2)
    # Elongated vertical screaming abyss mouth
    mouth = [(104, 152), (128, 144), (152, 152), (146, 222), (128, 232), (110, 222)]
    fill_ink_shape(ctx, mouth, rng, ink, jitter=1.8)
    ink_path(ctx, mouth, rng, width=2.4, color=white, closed=True, jitter=1.4, passes=2)
    for tx in range(112, 146, 6):
        ink_path(ctx, [(tx, 150), (tx, 166)], rng, width=1.3, color=white, jitter=0.6, passes=1)
        ink_path(ctx, [(tx, 222), (tx, 208)], rng, width=1.3, color=white, jitter=0.6, passes=1)
    # Frantic pen-scratch fringe lines
    for _ in range(42):
        a = rng.random() * math.tau
        r0 = 84 + rng.random() * 20
        r1 = r0 + 18 + rng.random() * 26
        ink_path(ctx, [(128 + math.cos(a) * r0, 128 + math.sin(a) * r0), (128 + math.cos(a) * r1, 128 + math.sin(a) * r1)], rng, width=1.2, color=white, jitter=1.4, passes=1)
    ctx.restore()

    # Frame 1 (x offset 256): Split ribcage pried open by skeletal hands
    rng = random.Random(8802)
    ctx.save()
    ctx.translate(256, 0)
    void_poly = [(68, 34), (128, 24), (188, 34), (214, 128), (188, 224), (128, 238), (68, 224), (42, 128)]
    vp = fill_ink_shape(ctx, void_poly, rng, ink, jitter=2.6)
    crosshatch_poly(ctx, vp, rng, spacing=5.6, angle=1.1, color=hex_rgba("#DCE4DF", 0.35), width=1.0, cross=True)
    # Spine column deep inside cavity
    for sy in range(46, 214, 20):
        fill_ink_shape(ctx, [(118, sy), (138, sy), (135, sy + 13), (121, sy + 13)], rng, white, jitter=0.9)
    # 6 pairs of splayed bone ribs curling outward
    for i in range(6):
        ry = 52 + i * 28
        spread = 36 + math.sin((i + 0.5) * math.pi / 6.0) * 48
        # Left rib
        ink_path(ctx, [(116, ry), (116 - spread * 0.7, ry - 10), (116 - spread, ry + 6), (116 - spread * 0.65, ry + 14)], rng, width=5.5, color=ink, jitter=1.2, passes=1)
        ink_path(ctx, [(116, ry), (116 - spread * 0.7, ry - 10), (116 - spread, ry + 6), (116 - spread * 0.65, ry + 14)], rng, width=2.8, color=white, jitter=1.0, passes=2)
        # Right rib
        ink_path(ctx, [(140, ry), (140 + spread * 0.7, ry - 10), (140 + spread, ry + 6), (140 + spread * 0.65, ry + 14)], rng, width=5.5, color=ink, jitter=1.2, passes=1)
        ink_path(ctx, [(140, ry), (140 + spread * 0.7, ry - 10), (140 + spread, ry + 6), (140 + spread * 0.65, ry + 14)], rng, width=2.8, color=white, jitter=1.0, passes=2)
    # Two gaunt skeletal hands gripping the outer ribs from within
    for side, hx in [(-1, 66), (1, 190)]:
        for fi in range(4):
            fy = 92 + fi * 18
            ink_path(ctx, [(hx - side * 26, fy + 6), (hx, fy), (hx + side * 16, fy - 4)], rng, width=3.0, color=white, jitter=0.9, passes=2)
    ctx.restore()


def save_sheet(name, w, h, draw_fn):
    os.makedirs(OUT_DIR, exist_ok=True)
    surf = cairo.ImageSurface(cairo.FORMAT_ARGB32, w, h)
    ctx = cairo.Context(surf)
    draw_fn(ctx)
    out_path = os.path.join(OUT_DIR, name)
    surf.write_to_png(out_path)
    print(f"WROTE {out_path} ({w}x{h})")


def main():
    save_sheet(
        "husk_crawler_sheet.png",
        128 * 5,
        96,
        lambda ctx: [draw_husk_crawler_frame(ctx, i * 128, i) for i in range(5)],
    )
    save_sheet(
        "weeping_watcher_sheet.png",
        112 * 4,
        240,
        lambda ctx: [draw_weeping_watcher_frame(ctx, i * 112, i) for i in range(4)],
    )
    save_sheet(
        "flayed_archivist_sheet.png",
        240 * 6,
        240,
        lambda ctx: [draw_flayed_archivist_frame(ctx, i * 240, i) for i in range(6)],
    )
    save_sheet("hallucination_stings.png", 256 * 2, 256, draw_hallucination_stings)


if __name__ == "__main__":
    main()
