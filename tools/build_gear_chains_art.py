#!/usr/bin/env python3
"""Generate hand-drawn horrific rusted iron gear chain overlays (Order #005C).

Matches tools/build_hand_drawn_art.py pycairo flexible-nib ink contour,
directional crosshatching, bone-grey specular highlights, and corroded
#5A1818 / #8F2424 rust-grime aesthetic.

Outputs transparent 256x256 RGBA PNGs under assets/art/ch01/props/:
  - gear_chains_locked.png  (asymmetric interlocking forged iron chains & barbed hooks)
  - gear_chains_broken.png  (snapped, drooping severed chain ends)
"""
import math
import os
import random
import cairo

OUT_DIR = "/home/dharmishthantal/the-lost-husk/assets/art/ch01/props"
SIZE = 256


def hex_rgba(h: str, a: float = 1.0) -> tuple[float, float, float, float]:
    h = h.lstrip("#")
    return (int(h[0:2], 16) / 255.0, int(h[2:4], 16) / 255.0, int(h[4:6], 16) / 255.0, a)


def jitter_pts(pts, rng: random.Random, amp: float):
    return [(x + (rng.random() - 0.5) * amp, y + (rng.random() - 0.5) * amp) for (x, y) in pts]


def trace_poly(ctx: cairo.Context, pts, closed: bool = True):
    ctx.new_path()
    ctx.move_to(pts[0][0], pts[0][1])
    for x, y in pts[1:]:
        ctx.line_to(x, y)
    if closed:
        ctx.close_path()


def ink_stroke_poly(ctx: cairo.Context, pts, rng: random.Random, width: float, color, closed: bool = True, passes: int = 2, jitter: float = 1.0):
    ctx.set_line_cap(cairo.LINE_CAP_ROUND)
    ctx.set_line_join(cairo.LINE_JOIN_ROUND)
    for p in range(passes):
        jp = jitter_pts(pts, rng, jitter * (1.0 if p == 0 else 1.4))
        trace_poly(ctx, jp, closed=closed)
        ctx.set_source_rgba(*color)
        ctx.set_line_width(width * (1.0 if p == 0 else 0.55))
        ctx.stroke()


def sample_quad_bezier(p0, p1, p2, steps: int):
    pts = []
    for i in range(steps + 1):
        t = i / float(steps)
        u = 1.0 - t
        x = u * u * p0[0] + 2.0 * u * t * p1[0] + t * t * p2[0]
        y = u * u * p0[1] + 2.0 * u * t * p1[1] + t * t * p2[1]
        pts.append((x, y))
    return pts


def draw_oval_link(
    ctx: cairo.Context,
    cx: float,
    cy: float,
    angle: float,
    rx: float,
    ry: float,
    rng: random.Random,
    edge_on: bool = False,
    broken_gap: bool = False,
):
    """Single hand-inked forged iron oval link (face-on hollow ring or edge-on connector bar)."""
    ctx.save()
    ctx.translate(cx, cy)
    ctx.rotate(angle + (rng.random() - 0.5) * 0.14)

    if edge_on:
        w = rx * 1.12
        h = ry * 0.44
        pts = [
            (-w, -h * 0.7), (-w * 0.6, -h), (w * 0.6, -h), (w, -h * 0.7),
            (w, h * 0.7), (w * 0.6, h), (-w * 0.6, h), (-w, h * 0.7),
        ]
        jp = jitter_pts(pts, rng, 0.85)
        ctx.save()
        ctx.translate(1.6, 2.2)
        trace_poly(ctx, jp, True)
        ctx.set_source_rgba(*hex_rgba("#050607", 0.86))
        ctx.fill()
        ctx.restore()

        grad = cairo.LinearGradient(0, -h, 0, h)
        grad.add_color_stop_rgba(0.0, *hex_rgba("#5C6662", 1.0))
        grad.add_color_stop_rgba(0.45, *hex_rgba("#272C2D", 1.0))
        grad.add_color_stop_rgba(1.0, *hex_rgba("#0B0E0F", 1.0))
        trace_poly(ctx, jp, True)
        ctx.set_source(grad)
        ctx.fill()

        if rng.random() < 0.72:
            ctx.set_source_rgba(*hex_rgba("#5A1818", 0.76))
            ctx.arc((rng.random() - 0.5) * w * 0.7, h * 0.22, h * 0.62, 0, math.tau)
            ctx.fill()

        # Crisp cold metallic edge highlight so chain reads clearly in bunker dark
        ctx.set_source_rgba(*hex_rgba("#9AA6A0", 0.82))
        ctx.set_line_width(1.45)
        ctx.move_to(-w * 0.65, -h * 0.52)
        ctx.line_to(w * 0.58, -h * 0.52)
        ctx.stroke()

        ctx.set_source_rgba(*hex_rgba("#050607", 0.85))
        ctx.set_line_width(1.0)
        for sx in (-w * 0.38, 0.0, w * 0.36):
            ctx.move_to(sx - 1.5, -h * 0.8)
            ctx.line_to(sx + 2.0, h * 0.8)
            ctx.stroke()

        ink_stroke_poly(ctx, pts, rng, width=2.2, color=hex_rgba("#050607", 1.0), closed=True, passes=2, jitter=0.9)
        ctx.restore()
        return

    segs = 22
    outer = []
    inner = []
    thickness = min(rx, ry) * 0.44
    a_start = 0.52 if broken_gap else 0.0
    a_end = math.tau - 0.52 if broken_gap else math.tau
    for i in range(segs + (1 if broken_gap else 0)):
        t = i / float(segs)
        ang = a_start + (a_end - a_start) * t
        wob = 1.0 + 0.06 * math.sin(ang * 3.0 + rng.random() * 0.8)
        outer.append((math.cos(ang) * rx * wob, math.sin(ang) * ry * wob))
        inner.append((math.cos(ang) * max(2.0, (rx - thickness) * wob), math.sin(ang) * max(1.5, (ry - thickness) * wob)))

    if broken_gap:
        ring_poly = outer + list(reversed(inner))
        ctx.save()
        ctx.translate(1.8, 2.5)
        trace_poly(ctx, ring_poly, True)
        ctx.set_source_rgba(*hex_rgba("#050607", 0.85))
        ctx.fill()
        ctx.restore()

        grad = cairo.LinearGradient(-rx, -ry, rx, ry)
        grad.add_color_stop_rgba(0.0, *hex_rgba("#5C6662", 1.0))
        grad.add_color_stop_rgba(0.6, *hex_rgba("#272C2D", 1.0))
        grad.add_color_stop_rgba(1.0, *hex_rgba("#121516", 1.0))
        trace_poly(ctx, ring_poly, True)
        ctx.set_source(grad)
        ctx.fill()
        # Bright torn metal shear tips
        for tip in (outer[0], outer[-1]):
            ctx.set_source_rgba(*hex_rgba("#AAB6B0", 0.92))
            ctx.arc(tip[0], tip[1], 2.2, 0, math.tau)
            ctx.fill()
        ink_stroke_poly(ctx, ring_poly, rng, width=2.1, color=hex_rgba("#050607", 1.0), closed=True, passes=2, jitter=0.85)
    else:
        ctx.save()
        ctx.translate(1.8, 2.4)
        ctx.set_fill_rule(cairo.FILL_RULE_EVEN_ODD)
        trace_poly(ctx, outer, True)
        ctx.move_to(inner[0][0], inner[0][1])
        for x, y in inner[1:]:
            ctx.line_to(x, y)
        ctx.close_path()
        ctx.set_source_rgba(*hex_rgba("#050607", 0.85))
        ctx.fill()
        ctx.restore()

        grad = cairo.LinearGradient(-rx, -ry, rx, ry)
        grad.add_color_stop_rgba(0.0, *hex_rgba("#626D68", 1.0))
        grad.add_color_stop_rgba(0.45, *hex_rgba("#2B3132", 1.0))
        grad.add_color_stop_rgba(1.0, *hex_rgba("#0E1112", 1.0))
        ctx.save()
        ctx.set_fill_rule(cairo.FILL_RULE_EVEN_ODD)
        trace_poly(ctx, outer, True)
        ctx.move_to(inner[0][0], inner[0][1])
        for x, y in inner[1:]:
            ctx.line_to(x, y)
        ctx.close_path()
        ctx.set_source(grad)
        ctx.fill_preserve()
        ctx.clip()

        for _ in range(3):
            ra = rng.random() * math.tau
            col = hex_rgba("#8F2424", 0.64) if rng.random() < 0.45 else hex_rgba("#5A1818", 0.80)
            ctx.set_source_rgba(*col)
            ctx.arc(math.cos(ra) * rx * 0.78, math.sin(ra) * ry * 0.78, 2.3 + rng.random() * 2.6, 0, math.tau)
            ctx.fill()

        ctx.set_source_rgba(*hex_rgba("#050607", 0.75))
        ctx.set_line_width(0.95)
        for k in range(8):
            a = k * (math.tau / 8.0) + rng.random() * 0.2
            ctx.move_to(math.cos(a) * (rx - thickness - 1), math.sin(a) * (ry - thickness - 1))
            ctx.line_to(math.cos(a + 0.14) * (rx + 1), math.sin(a + 0.14) * (ry + 1))
            ctx.stroke()
        ctx.restore()

        ink_stroke_poly(ctx, outer[11:18], rng, width=1.55, color=hex_rgba("#9AA6A0", 0.85), closed=False, passes=1, jitter=0.45)
        ink_stroke_poly(ctx, outer, rng, width=2.2, color=hex_rgba("#050607", 1.0), closed=True, passes=2, jitter=0.9)
        ink_stroke_poly(ctx, inner, rng, width=1.6, color=hex_rgba("#050607", 1.0), closed=True, passes=1, jitter=0.65)

    ctx.restore()


def draw_chain_strand(
    ctx: cairo.Context,
    curve_pts,
    rng: random.Random,
    rx: float = 13.0,
    ry: float = 8.4,
    spacing: float = 16.5,
    broken_end: bool = False,
):
    acc = [0.0]
    for i in range(1, len(curve_pts)):
        d = math.hypot(curve_pts[i][0] - curve_pts[i - 1][0], curve_pts[i][1] - curve_pts[i - 1][1])
        acc.append(acc[-1] + d)
    total = acc[-1]
    if total < 4.0:
        return

    n_links = max(2, int(total / spacing))
    placed = []
    for k in range(n_links):
        dist = (k + 0.5) * (total / n_links)
        idx = 0
        while idx < len(acc) - 2 and acc[idx + 1] < dist:
            idx += 1
        seg_len = max(1e-5, acc[idx + 1] - acc[idx])
        u = (dist - acc[idx]) / seg_len
        x = curve_pts[idx][0] + (curve_pts[idx + 1][0] - curve_pts[idx][0]) * u
        y = curve_pts[idx][1] + (curve_pts[idx + 1][1] - curve_pts[idx][1]) * u
        ang = math.atan2(curve_pts[idx + 1][1] - curve_pts[idx][1], curve_pts[idx + 1][0] - curve_pts[idx][0])
        is_brk = broken_end and k == n_links - 1
        # Force last broken link to be face-on split C-link so shear gap reads clearly
        edge_on = (k % 2 == 1) and not is_brk
        placed.append((x, y, ang, edge_on, is_brk))

    for x, y, ang, edge_on, is_brk in placed:
        if not edge_on:
            draw_oval_link(ctx, x, y, ang, rx, ry, rng, edge_on=False, broken_gap=is_brk)
    for x, y, ang, edge_on, is_brk in placed:
        if edge_on:
            draw_oval_link(ctx, x, y, ang, rx, ry, rng, edge_on=True, broken_gap=False)


def draw_barbed_hook(ctx: cairo.Context, x: float, y: float, angle: float, scale: float, rng: random.Random):
    """Long needle-curved surgical/butcher barbed iron hook riveted directly onto a chain link."""
    ctx.save()
    ctx.translate(x, y)
    ctx.rotate(angle)
    ctx.scale(scale, scale)

    # Slender tapered curved spike with sharp needle tip & wicked inner fishing-barb
    hook = [
        (-16, -3.5), (-4, -4.0), (10, -2.5), (22, 3.0), (30, 13.0),
        (28, 25.0), (17, 32.0), (5, 29.0), (0, 21.0), (4, 19.5),
        (10, 24.5), (19, 23.0), (22, 15.0), (16, 7.5), (8, 4.5),
        (5, 11.5), (0, 5.0), (-6, 3.5), (-16, 3.5),
    ]
    ctx.save()
    ctx.translate(2.0, 2.5)
    trace_poly(ctx, hook, True)
    ctx.set_source_rgba(*hex_rgba("#050607", 0.88))
    ctx.fill()
    ctx.restore()

    grad = cairo.LinearGradient(-16, -4, 30, 30)
    grad.add_color_stop_rgba(0.0, *hex_rgba("#6A746F", 1.0))
    grad.add_color_stop_rgba(0.5, *hex_rgba("#2B3030", 1.0))
    grad.add_color_stop_rgba(1.0, *hex_rgba("#121516", 1.0))
    trace_poly(ctx, hook, True)
    ctx.set_source(grad)
    ctx.fill()

    ctx.save()
    trace_poly(ctx, hook, True)
    ctx.clip()
    ctx.set_source_rgba(*hex_rgba("#8F2424", 0.80))
    ctx.arc(8, 26, 9.0, 0, math.tau)
    ctx.fill()
    ctx.set_source_rgba(*hex_rgba("#5A1818", 0.74))
    ctx.arc(24, 18, 8.0, 0, math.tau)
    ctx.fill()
    ctx.restore()

    ink_stroke_poly(ctx, [(-12, -2.5), (10, -1.2), (22, 5.0), (27, 16.0)], rng, width=1.6, color=hex_rgba("#A2AEA8", 0.88), closed=False, passes=1, jitter=0.45)
    ink_stroke_poly(ctx, hook, rng, width=2.2, color=hex_rgba("#050607", 1.0), closed=True, passes=2, jitter=0.75)

    # Riveted ring eyelet anchoring hook to chain
    ctx.set_source_rgba(*hex_rgba("#050607", 1.0))
    ctx.arc(-12, 0, 3.0, 0, math.tau)
    ctx.fill()
    ctx.restore()


def draw_shackle_clasp(ctx: cairo.Context, cx: float, cy: float, rng: random.Random):
    """Heavy corroded iron padlock-ring clamping the coiled strands off-center."""
    ctx.save()
    ctx.translate(cx, cy)
    outer = [(math.cos(a) * 20.0, math.sin(a) * 20.0) for a in [i * math.tau / 20.0 for i in range(20)]]
    inner = [(math.cos(a) * 10.5, math.sin(a) * 10.5) for a in [i * math.tau / 20.0 for i in range(20)]]

    ctx.save()
    ctx.translate(2.0, 3.0)
    ctx.set_fill_rule(cairo.FILL_RULE_EVEN_ODD)
    trace_poly(ctx, outer, True)
    ctx.move_to(inner[0][0], inner[0][1])
    for x, y in inner[1:]:
        ctx.line_to(x, y)
    ctx.close_path()
    ctx.set_source_rgba(*hex_rgba("#050607", 0.88))
    ctx.fill()
    ctx.restore()

    grad = cairo.RadialGradient(-6, -6, 3, 0, 0, 21)
    grad.add_color_stop_rgba(0.0, *hex_rgba("#6E7873", 1.0))
    grad.add_color_stop_rgba(0.55, *hex_rgba("#2B3031", 1.0))
    grad.add_color_stop_rgba(1.0, *hex_rgba("#121516", 1.0))
    ctx.save()
    ctx.set_fill_rule(cairo.FILL_RULE_EVEN_ODD)
    trace_poly(ctx, outer, True)
    ctx.move_to(inner[0][0], inner[0][1])
    for x, y in inner[1:]:
        ctx.line_to(x, y)
    ctx.close_path()
    ctx.set_source(grad)
    ctx.fill_preserve()
    ctx.clip()

    for gx, gy, gr, col in [(-12, 8, 7, "#5A1818"), (11, -9, 6, "#8F2424"), (5, 14, 6.5, "#5A1818")]:
        ctx.set_source_rgba(*hex_rgba(col, 0.74))
        ctx.arc(gx, gy, gr, 0, math.tau)
        ctx.fill()
    ctx.restore()

    for a in (0.35, 1.85, 3.45, 5.05):
        rx_p, ry_p = math.cos(a) * 15.2, math.sin(a) * 15.2
        ctx.set_source_rgba(*hex_rgba("#9AA6A0", 0.90))
        ctx.arc(rx_p, ry_p, 2.2, 0, math.tau)
        ctx.fill()
        ctx.set_source_rgba(*hex_rgba("#050607", 1.0))
        ctx.set_line_width(1.3)
        ctx.arc(rx_p, ry_p, 2.4, 0, math.tau)
        ctx.stroke()

    ink_stroke_poly(ctx, outer, rng, width=2.4, color=hex_rgba("#050607", 1.0), closed=True, passes=2, jitter=0.95)
    ink_stroke_poly(ctx, inner, rng, width=1.8, color=hex_rgba("#050607", 1.0), closed=True, passes=1, jitter=0.7)
    ctx.restore()


def draw_rust_drips(ctx: cairo.Context, origins, rng: random.Random):
    for ox, oy, length in origins:
        pts = [(ox, oy), (ox + (rng.random() - 0.5) * 2.4, oy + length * 0.55), (ox + (rng.random() - 0.5) * 1.4, oy + length)]
        ink_stroke_poly(ctx, pts, rng, width=1.9, color=hex_rgba("#5A1818", 0.80), closed=False, passes=1, jitter=0.4)
        ctx.set_source_rgba(*hex_rgba("#8F2424", 0.86))
        ctx.arc(pts[-1][0], pts[-1][1], 2.3, 0, math.tau)
        ctx.fill()
        ctx.set_source_rgba(*hex_rgba("#050607", 0.92))
        ctx.set_line_width(1.1)
        ctx.arc(pts[-1][0], pts[-1][1], 2.4, 0, math.tau)
        ctx.stroke()


def draw_snagged_wire(ctx: cairo.Context, p0, p1, p2, rng: random.Random):
    """Thin dark rusted wire/tendon snags wrapped tightly around iron links."""
    pts = sample_quad_bezier(p0, p1, p2, 14)
    ink_stroke_poly(ctx, pts, rng, width=1.8, color=hex_rgba("#5A1818", 0.78), closed=False, passes=1, jitter=1.1)
    ink_stroke_poly(ctx, pts, rng, width=0.9, color=hex_rgba("#050607", 0.90), closed=False, passes=1, jitter=0.7)


def build_locked(path: str):
    surf = cairo.ImageSurface(cairo.FORMAT_ARGB32, SIZE, SIZE)
    ctx = cairo.Context(surf)
    rng = random.Random(5511)

    # Asymmetric coiled shackle layout (ZERO straight X symmetry!)
    # 1. Lower collar chain hugging the underside of the gear teeth
    c_under = sample_quad_bezier((42, 162), (132, 224), (218, 174), 26)
    draw_chain_strand(ctx, c_under, rng, rx=12.5, ry=7.8, spacing=15.5)

    # 2. Steep oblique binding chain (upper-right crown -> lower-left plinth)
    c_vert = sample_quad_bezier((184, 24), (146, 134), (62, 234), 30)
    draw_chain_strand(ctx, c_vert, rng, rx=13.8, ry=8.6, spacing=16.8)

    # 3. Heavy sagging horizontal-diagonal cinch (left-upper rim -> sagging over hub -> right-mid anchor)
    c_cinch = sample_quad_bezier((26, 74), (118, 158), (232, 132), 30)
    draw_chain_strand(ctx, c_cinch, rng, rx=14.0, ry=8.8, spacing=17.0)

    # 4. Short biting side-tether from upper-left chain to upper crown tooth + riveted barbed hooks
    draw_barbed_hook(ctx, 64, 96, -0.55, 1.05, rng)    # anchored directly on c_cinch, biting upper-left tooth
    draw_barbed_hook(ctx, 186, 136, 1.12, 1.05, rng)   # anchored directly on c_cinch, biting right gear tooth
    draw_barbed_hook(ctx, 166, 62, 2.25, 0.92, rng)    # anchored on c_vert, biting upper-right rim

    # Snagged barbed wire wisps & corroded iron clasp off-center at (134, 142)
    draw_snagged_wire(ctx, (74, 112), (124, 96), (174, 116), rng)
    draw_snagged_wire(ctx, (96, 176), (146, 188), (196, 152), rng)
    draw_shackle_clasp(ctx, 134, 142, rng)
    draw_rust_drips(ctx, [(126, 162, 18), (186, 168, 15), (84, 198, 14)], rng)

    surf.write_to_png(path)
    print(f"WROTE {path}")


def build_broken(path: str):
    surf = cairo.ImageSurface(cairo.FORMAT_ARGB32, SIZE, SIZE)
    ctx = cairo.Context(surf)
    rng = random.Random(5512)

    # Center of wheel completely open so glowing #3AFF9C core & rotated teeth shine unimpeded!
    # 1. Left-upper severed chain hanging dead-vertical/slack down left side of plinth
    t_left = sample_quad_bezier((28, 76), (34, 144), (48, 214), 22)
    draw_chain_strand(ctx, t_left, rng, rx=13.4, ry=8.4, spacing=16.4, broken_end=True)

    # 2. Upper-right severed chain drooping down right rim with dangling barbed hook
    t_right = sample_quad_bezier((196, 36), (218, 102), (214, 174), 22)
    draw_chain_strand(ctx, t_right, rng, rx=13.4, ry=8.4, spacing=16.4, broken_end=True)
    draw_barbed_hook(ctx, 214, 182, 1.52, 1.0, rng)

    # 3. Collapsed broken under-chain slumped slack at the base of the plinth
    t_base = sample_quad_bezier((64, 224), (124, 242), (188, 228), 18)
    draw_chain_strand(ctx, t_base, rng, rx=12.2, ry=7.5, spacing=15.5, broken_end=True)

    draw_rust_drips(ctx, [(48, 220, 14), (214, 206, 16)], rng)

    surf.write_to_png(path)
    print(f"WROTE {path}")


def main():
    os.makedirs(OUT_DIR, exist_ok=True)
    build_locked(os.path.join(OUT_DIR, "gear_chains_locked.png"))
    build_broken(os.path.join(OUT_DIR, "gear_chains_broken.png"))


if __name__ == "__main__":
    main()
