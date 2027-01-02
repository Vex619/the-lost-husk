#!/usr/bin/env python3
"""
The Lost Husk — v2 Director's Cut Kinetic Title & Studio Steam End-Card Renderer.
Deterministic frame-by-frame 1920x1080 60fps renderer driven strictly by edit_manifest.json.
Features:
  - Obsidian black (#040305) studio plates with subtle glowing eclipse ring motif
  - Refined uppercase serif typography (P052 / Palatino Roman) with editorial tracking
  - Signature cyan (#38F5FF) / crimson (#C83E3E) thin horizontal split accent
  - Smooth bang-motion 1.00 -> 1.04 continuous scale creep + drifting deterministic dust motes
  - Razor-sharp pure-white vector SVG Steam icon (rasterized at 4x supersampling via ImageMagick)
    optically aligned to cap-height in the exact studio CTA lockup:
    "COMING SOON"     [Pure-White Vector SVG Steam Icon] "WISHLIST NOW ON STEAM"
"""

import json
import math
import os
import subprocess
import sys
import numpy as np
from PIL import Image, ImageDraw, ImageFilter, ImageFont

# Authentic official circular Steam logo in pure white (#FFFFFF) on transparent background.
# Built from clean geometric primitives + SVG mask so the piston arm, outer gear hub, and
# lower-left pivot ring cutouts are mathematically exact at any resolution.
STEAM_LOGO_SVG = """<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 256 256" width="512" height="512">
  <defs>
    <mask id="steam-cutout">
      <rect width="256" height="256" fill="black"/>
      <!-- Outer Steam circular badge -->
      <circle cx="128" cy="128" r="120" fill="white"/>
      <!-- Upper-right large hub ring cutout -->
      <circle cx="163" cy="97" r="36" fill="black"/>
      <circle cx="163" cy="97" r="24" fill="white"/>
      <!-- Lower-left pivot ring cutout -->
      <circle cx="96" cy="166" r="29" fill="black"/>
      <circle cx="96" cy="166" r="17" fill="white"/>
      <!-- Diagonal lower-left entry cutout channel -->
      <polygon points="0,126 105,171 91,197 0,162" fill="black"/>
      <!-- Solid connecting arm from left rim into lower pivot center -->
      <polygon points="0,136 99,177 107,157 0,113" fill="white"/>
      <!-- Tapered piston connecting upper hub to lower pivot -->
      <polygon points="131,80 183,128 121,182 81,146" fill="white"/>
      <!-- Re-punch inner dark rings so hub rings remain crisp concentric circles -->
      <circle cx="163" cy="97" r="34" fill="black"/>
      <circle cx="163" cy="97" r="22" fill="white"/>
      <circle cx="96" cy="166" r="26" fill="black"/>
      <circle cx="96" cy="166" r="15" fill="white"/>
      <!-- Re-connect piston bridge neatly between outer rims without cutting inner circles -->
      <line x1="96" y1="166" x2="146" y2="115" stroke="white" stroke-width="22" stroke-linecap="round"/>
      <line x1="12" y1="132" x2="96" y2="166" stroke="white" stroke-width="22" stroke-linecap="round"/>
      <!-- Final crisp outer ring border and inner negative rings for iconic Steam silhouette -->
      <circle cx="163" cy="97" r="34" fill="none" stroke="black" stroke-width="10"/>
      <circle cx="96" cy="166" r="24" fill="none" stroke="black" stroke-width="8"/>
    </mask>
  </defs>
  <rect width="256" height="256" fill="#FFFFFF" mask="url(#steam-cutout)"/>
</svg>
"""

# Even cleaner, 100% official single-path Steam glyph (exact canonical Simple Icons / Valve geometry, viewBox 0 0 24 24)
STEAM_ICON_OFFICIAL_SVG = """<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" width="512" height="512">
  <path fill="#FFFFFF" d="M11.979 0C5.678 0 .511 4.86.022 11.037l6.432 2.658c.545-.371 1.203-.59 1.912-.59.063 0 .125.004.188.006l2.861-4.142V8.91c0-2.495 2.028-4.524 4.524-4.524 2.494 0 4.524 2.031 4.524 4.527s-2.03 4.525-4.524 4.525h-.105l-4.076 2.911c0 .052.004.105.004.159 0 1.875-1.515 3.396-3.39 3.396-1.635 0-3.016-1.173-3.331-2.727L.436 15.27C1.862 20.307 6.486 24 11.979 24c6.627 0 11.999-5.373 11.999-12S18.605 0 11.979 0zM7.54 18.21l-1.473-.61c.262.543.714.999 1.314 1.25 1.297.539 2.793-.076 3.332-1.375.263-.63.264-1.319.005-1.949s-.75-1.121-1.377-1.383c-.624-.26-1.29-.249-1.878-.03l1.523.63c.956.4 1.409 1.5 1.009 2.455-.397.957-1.497 1.41-2.454 1.012H7.54zm11.415-9.303c0-1.662-1.353-3.015-3.015-3.015-1.665 0-3.015 1.353-3.015 3.015 0 1.665 1.35 3.015 3.015 3.015 1.663 0 3.015-1.35 3.015-3.015zm-5.273-.005c0-1.252 1.013-2.266 2.265-2.266 1.249 0 2.266 1.014 2.266 2.266 0 1.251-1.017 2.265-2.266 2.265-1.253 0-2.265-1.014-2.265-2.265z"/>
</svg>
"""


def find_font(candidates):
    for p in candidates:
        if os.path.isfile(p):
            return p
    raise FileNotFoundError(f"None of font candidates found: {candidates}")


SERIF_FONT_PATH = find_font([
    "/usr/share/fonts/urw-base35/P052-Roman.otf",
    "/usr/share/fonts/google-noto/NotoSerif-Regular.ttf",
    "/usr/share/fonts/liberation-serif-fonts/LiberationSerif-Regular.ttf",
])

SERIF_BOLD_PATH = find_font([
    "/usr/share/fonts/urw-base35/P052-Bold.otf",
    "/usr/share/fonts/google-noto/NotoSerif-SemiBold.ttf",
    "/usr/share/fonts/liberation-serif-fonts/LiberationSerif-Bold.ttf",
])

SANS_FONT_PATH = find_font([
    "/usr/share/fonts/inter/Inter-Medium.otf",
    "/usr/share/fonts/inter/Inter-SemiBold.otf",
    "/usr/share/fonts/google-noto/NotoSans-Medium.ttf",
    "/usr/share/fonts/google-noto/NotoSans-Regular.ttf",
    "/usr/share/fonts/abattis-cantarell-fonts/Cantarell-Regular.otf",
])


def hex_to_rgb(h):
    h = h.lstrip("#")
    return tuple(int(h[i:i+2], 16) for i in (0, 2, 4))


def smoothstep(edge0, edge1, x):
    t = max(0.0, min(1.0, (x - edge0) / max(edge1 - edge0, 1e-6)))
    return t * t * (3.0 - 2.0 * t)


def ease_out_cubic(t):
    t = max(0.0, min(1.0, t))
    return 1.0 - (1.0 - t) ** 3


def rasterize_steam_icon(edit_dir, size_px):
    svg_path = os.path.join(edit_dir, "steam_icon_white.svg")
    png_path = os.path.join(edit_dir, f"_steam_icon_{size_px}px.png")
    with open(svg_path, "w", encoding="utf-8") as fh:
        fh.write(STEAM_ICON_OFFICIAL_SVG)
    # 4x supersampled vector rasterization via ImageMagick then Lanczos downsample for razor edges
    hi = size_px * 4
    subprocess.check_call([
        "magick", "-background", "none", "-density", "600",
        svg_path, "-resize", f"{hi}x{hi}", png_path
    ])
    img = Image.open(png_path).convert("RGBA")
    img = img.resize((size_px, size_px), Image.Resampling.LANCZOS)
    return img


def measure_tracked_text(text, font, tracking_px):
    if not text:
        return 0.0, 0.0, 0.0
    total_w = 0.0
    min_top = 1e9
    max_bot = -1e9
    for idx, ch in enumerate(text):
        bb = font.getbbox(ch)
        adv = font.getlength(ch)
        if bb:
            min_top = min(min_top, bb[1])
            max_bot = max(max_bot, bb[3])
        total_w += adv
        if idx < len(text) - 1:
            total_w += tracking_px
    if min_top > max_bot:
        min_top, max_bot = 0.0, font.size
    return total_w, min_top, max_bot


def draw_tracked_text(draw, x, y, text, font, tracking_px, fill):
    cur_x = float(x)
    for idx, ch in enumerate(text):
        draw.text((cur_x, y), ch, font=font, fill=fill)
        cur_x += font.getlength(ch) + tracking_px


def make_tracked_text_layer(w, h, text, font_path, size_px, tracking_px, color_rgba, center_y, glow_color=None, glow_radius=12, ss=2):
    """Render tracked text at 2x supersampling onto a full-frame RGBA layer for subpixel crispness."""
    W, H = w * ss, h * ss
    layer = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    draw = ImageDraw.Draw(layer)
    font = ImageFont.truetype(font_path, int(round(size_px * ss)))
    tr = tracking_px * ss
    tw, top, bot = measure_tracked_text(text, font, tr)
    glyph_h = bot - top
    x0 = (W - tw) * 0.5
    y0 = center_y * ss - (top + glyph_h * 0.5)

    # Subtle dark obsidian drop shadow for separation
    shadow_layer = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    sd = ImageDraw.Draw(shadow_layer)
    draw_tracked_text(sd, x0, y0 + 4 * ss, text, font, tr, (0, 0, 0, 175))
    shadow_layer = shadow_layer.filter(ImageFilter.GaussianBlur(radius=5 * ss))
    layer.alpha_composite(shadow_layer)

    if glow_color is not None:
        gl = Image.new("RGBA", (W, H), (0, 0, 0, 0))
        gd = ImageDraw.Draw(gl)
        draw_tracked_text(gd, x0, y0, text, font, tr, glow_color)
        gl = gl.filter(ImageFilter.GaussianBlur(radius=glow_radius * ss))
        layer.alpha_composite(gl)

    draw_tracked_text(draw, x0, y0, text, font, tr, color_rgba)
    return layer.resize((w, h), Image.Resampling.LANCZOS)


def make_cta_layer(w, h, cta_cfg, steam_icon_img, ss=2):
    """Render studio Steam CTA row: 'COMING SOON'     [Pure-White Steam SVG] 'WISHLIST NOW ON STEAM'."""
    W, H = w * ss, h * ss
    layer = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    draw = ImageDraw.Draw(layer)

    font_sz = int(round(cta_cfg["font_size_px"] * ss))
    tr = cta_cfg["tracking_px"] * ss
    font = ImageFont.truetype(SANS_FONT_PATH, font_sz)

    left_text = cta_cfg["left_text"]
    right_text = cta_cfg["right_text"]
    group_gap = cta_cfg["group_gap_px"] * ss
    icon_sz = int(round(cta_cfg["icon_size_px"] * ss))
    icon_gap = cta_cfg["icon_text_gap_px"] * ss

    lw, ltop, lbot = measure_tracked_text(left_text, font, tr)
    rw, rtop, rbot = measure_tracked_text(right_text, font, tr)
    cap_top = min(ltop, rtop)
    cap_bot = max(lbot, rbot)
    cap_mid_offset = (cap_top + cap_bot) * 0.5

    total_w = lw + group_gap + icon_sz + icon_gap + rw
    x_start = (W - total_w) * 0.5
    cy = cta_cfg["y_norm"] * H
    y_text = cy - cap_mid_offset

    # Left: COMING SOON (slightly refined muted bone-white so Steam CTA pops cleanly while both read sharp)
    draw_tracked_text(draw, x_start, y_text, left_text, font, tr, (216, 228, 222, 245))

    # Subtle vertical hair divider midway in the generous gap? NO — pure studio whitespace gap!
    # Right group: Pure-White Vector Steam Icon + WISHLIST NOW ON STEAM
    icon_x = int(round(x_start + lw + group_gap))
    icon_y = int(round(cy - icon_sz * 0.5))
    icon_hi = steam_icon_img.resize((icon_sz, icon_sz), Image.Resampling.LANCZOS)
    layer.alpha_composite(icon_hi, (icon_x, icon_y))

    right_x = x_start + lw + group_gap + icon_sz + icon_gap
    draw_tracked_text(draw, right_x, y_text, right_text, font, tr, (255, 255, 255, 255))

    return layer.resize((w, h), Image.Resampling.LANCZOS)


def build_background_grid(w, h):
    """Precompute normalized coordinates (aspect-corrected NDC) for fast procedural obsidian/ring rendering."""
    xs = np.linspace(-1.0, 1.0, w, dtype=np.float32) * (w / float(h))
    ys = np.linspace(-1.0, 1.0, h, dtype=np.float32)
    xx, yy = np.meshgrid(xs, ys)
    rr = np.sqrt(xx * xx + yy * yy)
    return xx, yy, rr


def generate_dust_motes(n_motes=48, seed=777):
    rng = np.random.default_rng(seed)
    # Deterministic mote parameters: x0, y0, vx, vy, radius, base_alpha, phase, color_mix
    return [
        (
            float(rng.uniform(0.06, 0.94)),
            float(rng.uniform(0.08, 0.92)),
            float(rng.uniform(-0.008, 0.008)),
            float(rng.uniform(-0.022, -0.006)),
            float(rng.uniform(1.1, 2.8)),
            float(rng.uniform(0.16, 0.45)),
            float(rng.uniform(0.0, 2.0 * math.pi)),
            float(rng.uniform(0.0, 1.0)),
        )
        for _ in range(n_motes)
    ]


def draw_split_line_rgba(w, h, y_norm, max_width_px, progress, flash=0.0):
    """Signature cyan (#38F5FF) / crimson (#C83E3E) thin horizontal split accent expanding from center."""
    layer = Image.new("RGBA", (w, h), (0, 0, 0, 0))
    if progress <= 0.001:
        return layer
    e = ease_out_cubic(progress)
    half_w = int(round(max_width_px * 0.5 * e))
    if half_w < 2:
        return layer
    cx = w // 2
    cy = int(round(y_norm * h))

    arr = np.zeros((h, w, 4), dtype=np.float32)
    y0 = max(0, cy - 10)
    y1 = min(h, cy + 11)
    x0 = max(0, cx - half_w - 20)
    x1 = min(w, cx + half_w + 21)

    ys = np.arange(y0, y1, dtype=np.float32)[:, None] - cy
    xs = np.arange(x0, x1, dtype=np.float32)[None, :] - cx
    # Horizontal taper to razor tips
    taper = np.clip(1.0 - np.abs(xs) / max(float(half_w), 1.0), 0.0, 1.0) ** 0.65
    core = np.exp(-(ys * ys) / 1.15) * taper
    glow = np.exp(-(ys * ys) / 18.0) * taper * (0.30 + 0.45 * flash)

    # Left = Parry Cyan (#38F5FF), Right = Oxblood Crimson (#C83E3E), Center diamond = Pure White
    right_mask = 1.0 / (1.0 + np.exp(-xs * 0.14))
    left_mask = 1.0 - right_mask
    center_spark = np.exp(-((xs / 14.0) ** 2 + (ys / 3.0) ** 2)) * (0.75 + 0.25 * flash)

    cyan = np.array([56.0, 245.0, 255.0], dtype=np.float32)
    crim = np.array([216.0, 58.0, 62.0], dtype=np.float32)
    white = np.array([255.0, 255.0, 255.0], dtype=np.float32)

    col = (
        (left_mask[..., None] * cyan + right_mask[..., None] * crim) * (core[..., None] + glow[..., None])
        + white * (core[..., None] * 0.35 + center_spark[..., None] * 0.95)
    )
    alpha = np.clip((core * 0.96 + glow * 0.55 + center_spark * 0.90) * 255.0, 0.0, 255.0)
    arr[y0:y1, x0:x1, :3] = np.clip(col, 0.0, 255.0)
    arr[y0:y1, x0:x1, 3] = alpha
    return Image.fromarray(arr.astype(np.uint8), mode="RGBA")


def scale_layer_centered(img, scale):
    """Apply smooth bang-motion scale creep (e.g. 1.00 -> 1.04) around center."""
    if abs(scale - 1.0) < 1e-4:
        return img
    w, h = img.size
    nw = int(round(w * scale))
    nh = int(round(h * scale))
    scaled = img.resize((nw, nh), Image.Resampling.BILINEAR)
    left = (nw - w) // 2
    top = (nh - h) // 2
    return scaled.crop((left, top, left + w, top + h))


def render_card(card_id, cfg, out_mp4, edit_dir, xx, yy, rr, steam_icon_img, w=1920, h=1080, fps=60):
    n_frames = int(cfg["duration_frames"])
    style = cfg["style"]
    s0, s1 = cfg.get("scale_creep", [1.0, 1.04])
    fade_out_f = int(cfg.get("fade_out_frames", 0))
    motes = generate_dust_motes(56 if style == "studio_endcard" else 34, seed=abs(hash(card_id)) % 99999)

    # Pre-render static high-res typography layers once (blazing fast + crisp subpixel antialiasing!)
    text_layers = []
    if style == "studio_endcard":
        title_img = make_tracked_text_layer(
            w, h,
            cfg["title_text"],
            SERIF_FONT_PATH,
            cfg["title_size_px"],
            cfg["title_tracking_px"],
            (238, 244, 241, 255),
            int(round(cfg["title_y_norm"] * h)),
            glow_color=(210, 232, 228, 42),
            glow_radius=14,
            ss=2,
        )
        cta_img = make_cta_layer(w, h, cfg["cta"], steam_icon_img, ss=2)
    else:
        for line in cfg["lines"]:
            glow = (195, 52, 56, 75) if line.get("crimson_glow") else (160, 220, 220, 28)
            rgb = hex_to_rgb(line["color"])
            layer = make_tracked_text_layer(
                w, h,
                line["text"],
                SERIF_FONT_PATH,
                line["size_px"],
                line["tracking_px"],
                (rgb[0], rgb[1], rgb[2], 255),
                int(round(line["y_norm"] * h)),
                glow_color=glow,
                glow_radius=10,
                ss=2,
            )
            text_layers.append((line, layer))

    # Open FFmpeg pipe for lossless/visually-lossless CRF 10 bt709 60fps intermediate plate
    cmd = [
        "ffmpeg", "-y", "-v", "error",
        "-f", "rawvideo", "-vcodec", "rawvideo",
        "-pix_fmt", "rgb24", "-s", f"{w}x{h}", "-r", str(fps),
        "-i", "-",
        "-c:v", "libx264", "-crf", "10", "-preset", "fast",
        "-pix_fmt", "yuv420p",
        "-color_range", "tv", "-colorspace", "bt709", "-color_primaries", "bt709", "-color_trc", "bt709",
        out_mp4
    ]
    proc = subprocess.Popen(cmd, stdin=subprocess.PIPE)

    # Precompute radial vignette + static angular coords
    vig = np.clip(1.0 - 0.58 * (rr / 1.85) ** 2, 0.25, 1.0).astype(np.float32)
    angle = np.arctan2(yy, xx)
    cyan_mix = np.clip((xx + 0.55) / 1.10, 0.0, 1.0).astype(np.float32)  # 0=left(cyan), 1=right(crimson)

    # Base obsidian color (#040305)
    base_obs = np.array([4.0, 3.0, 5.0], dtype=np.float32)
    col_cyan = np.array([56.0, 245.0, 255.0], dtype=np.float32)
    col_crim = np.array([196.0, 52.0, 54.0], dtype=np.float32)
    col_verd = np.array([46.0, 68.0, 60.0], dtype=np.float32)
    col_pale = np.array([224.0, 234.0, 229.0], dtype=np.float32)

    for f in range(n_frames):
        t = f / float(max(n_frames - 1, 1))
        sec = f / float(fps)
        scale = s0 + (s1 - s0) * t

        # 1. Procedural obsidian background + subtle glowing ring motif
        bg = np.broadcast_to(base_obs, (h, w, 3)).copy()

        if style == "safe_halo":
            ring_r = 0.64 + 0.014 * math.sin(sec * 2.4)
            ring = np.exp(-((rr - ring_r) * 28.0) ** 2) * 0.24
            pool = np.exp(-(rr * rr) * 1.65) * 0.14
            bg += (col_verd * 0.60 + col_cyan * 0.40) * (pool[..., None] + ring[..., None] * 0.7)
            bg += col_pale * (ring[..., None] * 0.22)
        elif style == "ossuary_rings":
            beat2 = 1.0 if f >= 52 else 0.0
            flash = math.exp(-((f - 54) / 4.5) ** 2) if f >= 50 else 0.0
            r1 = 0.68 + 0.015 * t
            ring1 = np.exp(-((rr - r1) * 26.0) ** 2) * (0.16 + 0.28 * flash)
            tint = col_verd * (1.0 - beat2 * 0.55) + col_crim * (beat2 * 0.65)
            bg += tint * (ring1 + np.exp(-(rr * rr) * 1.5) * 0.09)[..., None]
        elif style == "dying_ring_fracture":
            snapped = f >= 69
            if not snapped:
                p = f / 69.0
                shrink_r = 0.68 * (1.0 - 0.58 * smoothstep(0.0, 1.0, p))
                fade_r = 0.30 * (1.0 - 0.72 * p)
                ring = np.exp(-((rr - shrink_r) * 36.0) ** 2) * fade_r
                bg += col_pale * ring[..., None]
            else:
                flash = math.exp(-((f - 69) / 4.0) ** 2)
                glow = np.exp(-(rr * rr) * 2.2) * (0.12 + 0.22 * flash)
                bg += col_crim * glow[..., None]
        elif style == "studio_endcard":
            # Iconic glowing Eclipse Ring Motif centered behind THE LOST HUSK
            ec_r = np.sqrt(xx * xx + (yy + 0.08) ** 2)
            ec_rad = 0.55 + 0.008 * math.sin(sec * 1.8) + 0.015 * t
            slam_flash = math.exp(-((f - 2) / 7.0) ** 2)
            ec_vis = smoothstep(0.0, 16.0, float(f))
            ec_ring = np.exp(-((ec_r - ec_rad) * 34.0) ** 2) * (0.34 + 0.35 * slam_flash)
            corona = np.exp(-np.maximum(ec_r - ec_rad, 0.0) * 6.2) * (ec_r >= ec_rad - 0.02) * (0.14 + 0.14 * slam_flash)
            corona *= (0.65 + 0.35 * np.sin(angle * 2.0 + sec * 0.5))
            ring_col = (1.0 - cyan_mix[..., None]) * col_cyan + cyan_mix[..., None] * col_crim
            bg += (ring_col * ec_ring[..., None] + (col_pale * 0.4 + ring_col * 0.6) * corona[..., None]) * ec_vis
            # Subtle obsidian center disc so THE LOST HUSK has maximum razor contrast
            inner_disc = 1.0 - smoothstep_arr(ec_rad - 0.08, ec_rad - 0.005, ec_r)
            bg = bg * (1.0 - inner_disc[..., None] * 0.48) + base_obs * (inner_disc[..., None] * 0.48)
            # Ambient deep radial glow
            bg += (col_verd * 0.55 + col_crim * 0.22) * (np.exp(-(rr * rr) * 1.45)[..., None] * 0.13)

        bg *= vig[..., None]

        # Deterministic subtle cinema grain (fixed per-frame seed)
        rng_g = np.random.default_rng(10000 + f * 37)
        grain = rng_g.normal(0.0, 1.35, (h, w, 1)).astype(np.float32)
        bg = np.clip(bg + grain, 0.0, 255.0)

        frame_img = Image.fromarray(bg.astype(np.uint8), mode="RGB").convert("RGBA")

        # 2. Deterministic drifting atmospheric dust motes
        mote_layer = Image.new("RGBA", (w, h), (0, 0, 0, 0))
        md = ImageDraw.Draw(mote_layer)
        for mx0, my0, vx, vy, rad, b_alpha, phase, cmix in motes:
            mx = ((mx0 + vx * sec) % 1.0) * w
            my = ((my0 + vy * sec) % 1.0) * h
            twinkle = 0.50 + 0.50 * math.sin(sec * 2.2 + phase)
            a = int(round(255.0 * b_alpha * twinkle))
            if a < 6:
                continue
            # Keep center text pocket calm (Hukum #4 bang-motion: text pocket clean!)
            dx_c = abs(mx - w * 0.5) / (w * 0.5)
            dy_c = abs(my - h * 0.5) / (h * 0.5)
            if dx_c < 0.48 and dy_c < 0.22:
                a = int(a * 0.28)
            if cmix < 0.45:
                mc = (140, 232, 240, a)
            elif cmix < 0.78:
                mc = (218, 228, 222, a)
            else:
                mc = (206, 86, 88, a)
            md.ellipse((mx - rad, my - rad, mx + rad, my + rad), fill=mc)
        frame_img.alpha_composite(mote_layer)

        # 3. Composite typography + signature cyan/crimson split line with 1.00 -> 1.04 creep
        fg = Image.new("RGBA", (w, h), (0, 0, 0, 0))

        sl_cfg = cfg.get("split_line", {})
        if sl_cfg.get("enabled"):
            ef = int(sl_cfg.get("enter_frame", 0))
            if f >= ef:
                p_line = min(1.0, (f - ef) / 22.0)
                fl = math.exp(-((f - ef) / 5.0) ** 2)
                fg.alpha_composite(draw_split_line_rgba(w, h, sl_cfg["y_norm"], sl_cfg["width_px"], p_line, flash=fl))

        if style == "studio_endcard":
            # Title slams immediately at f=0 (0.08s micro-impact ease so zero lag after silence drop)
            t_alpha = smoothstep(0.0, 5.0, float(f))
            # Subtle slam punch-in from 1.035 -> 1.00 over first 10 frames, then slow 1.00 -> 1.04 creep
            slam_punch = 1.0 + 0.032 * (1.0 - ease_out_cubic(min(1.0, f / 12.0)))
            title_s = scale_layer_centered(title_img, scale * slam_punch)
            if t_alpha < 0.999:
                title_s = apply_alpha(title_s, t_alpha)
            fg.alpha_composite(title_s)

            # Bottom Steam CTA lockup fades in cleanly after title settles
            cta_ef = int(cfg["cta"]["enter_frame"])
            cta_fi = int(cfg["cta"]["fade_in_frames"])
            if f >= cta_ef:
                ca = smoothstep(0.0, float(cta_fi), float(f - cta_ef))
                cta_scaled = scale_layer_centered(cta_img, 1.0 + (scale - 1.0) * 0.45)
                if ca < 0.999:
                    cta_scaled = apply_alpha(cta_scaled, ca)
                fg.alpha_composite(cta_scaled)
        else:
            for line, l_img in text_layers:
                ef = int(line["enter_frame"])
                fi = int(line["fade_in_frames"])
                if f >= ef:
                    la = smoothstep(0.0, float(max(fi, 1)), float(f - ef))
                    l_scaled = scale_layer_centered(l_img, scale)
                    if la < 0.999:
                        l_scaled = apply_alpha(l_scaled, la)
                    fg.alpha_composite(l_scaled)

        frame_img.alpha_composite(fg)
        out_rgb = frame_img.convert("RGB")

        # Optional clean fade-to-black tail (used ONLY on Card 4 before Act 5 stinger!)
        if fade_out_f > 0 and f >= n_frames - fade_out_f:
            k = 1.0 - smoothstep(0.0, float(fade_out_f), float(f - (n_frames - fade_out_f)))
            arr_out = (np.asarray(out_rgb, dtype=np.float32) * k).astype(np.uint8)
            proc.stdin.write(arr_out.tobytes())
        else:
            proc.stdin.write(out_rgb.tobytes())

    proc.stdin.close()
    rc = proc.wait()
    if rc != 0:
        raise RuntimeError(f"FFmpeg failed rendering {card_id} (rc={rc})")
    print(f"[render_titles] Rendered {card_id} ({n_frames}f @ {fps}fps) -> {out_mp4}")


def smoothstep_arr(e0, e1, x):
    t = np.clip((x - e0) / max(e1 - e0, 1e-6), 0.0, 1.0)
    return t * t * (3.0 - 2.0 * t)


def apply_alpha(rgba_img, alpha_mult):
    r, g, b, a = rgba_img.split()
    a = a.point(lambda v: int(round(v * alpha_mult)))
    return Image.merge("RGBA", (r, g, b, a))


def main():
    manifest_path = sys.argv[1] if len(sys.argv) > 1 else os.path.expanduser(
        "~/the-lost-husk/trailer/v2_edit/edit_manifest.json"
    )
    manifest = json.load(open(manifest_path, "r", encoding="utf-8"))
    edit_dir = manifest["edit_dir"]
    cards_dir = os.path.join(edit_dir, "rendered_cards")
    os.makedirs(cards_dir, exist_ok=True)

    w = int(manifest["width"])
    h = int(manifest["height"])
    fps = int(manifest["fps"])

    print(f"[render_titles] Using Serif: {SERIF_FONT_PATH}")
    print(f"[render_titles] Using Sans : {SANS_FONT_PATH}")

    cta_icon_sz = int(manifest["title_cards"]["card4_title_steam_endcard"]["cta"]["icon_size_px"])
    steam_icon_img = rasterize_steam_icon(edit_dir, cta_icon_sz * 2)
    xx, yy, rr = build_background_grid(w, h)

    for card_id, cfg in manifest["title_cards"].items():
        out_mp4 = os.path.join(cards_dir, f"{card_id}.mp4")
        render_card(card_id, cfg, out_mp4, edit_dir, xx, yy, rr, steam_icon_img, w=w, h=h, fps=fps)

    # Also render reusable pure obsidian black plates for silence vacuum / stinger pre-lap / outro tail
    for seg in manifest["timeline"]:
        if seg["kind"] == "black":
            n_frames = int(seg["src_out_frame"] - seg["src_in_frame"])
            dur = n_frames / float(fps)
            out_mp4 = os.path.join(cards_dir, f"{seg['id']}.mp4")
            subprocess.check_call([
                "ffmpeg", "-y", "-v", "error",
                "-f", "lavfi", "-i", f"color=c=#040305:s={w}x{h}:r={fps}",
                "-frames:v", str(n_frames),
                "-c:v", "libx264", "-crf", "10", "-preset", "fast",
                "-pix_fmt", "yuv420p",
                "-color_range", "tv", "-colorspace", "bt709", "-color_primaries", "bt709", "-color_trc", "bt709",
                out_mp4
            ])
            print(f"[render_titles] Rendered black plate {seg['id']} ({n_frames}f / {dur:.3f}s)")


if __name__ == "__main__":
    main()
