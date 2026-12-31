shader_type canvas_item;
render_mode unshaded;

uniform sampler2D screen_tex : hint_screen_texture, filter_linear;

uniform float sanity : hint_range(0.0, 1.0) = 1.0;
uniform vec2 player_screen_pos = vec2(0.5, 0.5);
uniform vec2 camera_offset_px = vec2(0.0, 0.0);

uniform float min_radius : hint_range(0.05, 0.5) = 0.14;
uniform float max_radius : hint_range(0.2, 1.5) = 0.72;
uniform float edge_softness : hint_range(0.05, 0.6) = 0.28;
uniform vec4 darkness_color : source_color = vec4(0.020, 0.024, 0.027, 0.97);
uniform vec4 inner_corona_color : source_color = vec4(0.106, 0.478, 0.294, 1.0);
uniform vec4 toxic_tint : source_color = vec4(0.227, 1.0, 0.612, 1.0);
uniform float toxic_edge_strength : hint_range(0.0, 1.0) = 0.28;

uniform float dither_strength_high : hint_range(0.0, 1.0) = 0.18;
uniform float dither_strength_low : hint_range(0.0, 1.0) = 0.62;
uniform float dither_pixel_scale : hint_range(0.5, 6.0) = 1.04;
uniform float fisheye_min : hint_range(0.0, 0.3) = 0.03;
uniform float fisheye_max : hint_range(0.0, 0.3) = 0.14;
uniform float tear_strength : hint_range(0.0, 0.05) = 0.014;

uniform float aberration : hint_range(0.0, 0.08) = 0.004;
uniform float flash : hint_range(0.0, 1.0) = 0.0;
uniform float grain_strength : hint_range(0.0, 0.08) = 0.015;
uniform float ring_width : hint_range(0.01, 0.15) = 0.055;
uniform vec4 ring0 = vec4(0.5, 0.5, 0.0, 0.0);
uniform vec4 ring1 = vec4(0.5, 0.5, 0.0, 0.0);
uniform vec4 ring2 = vec4(0.5, 0.5, 0.0, 0.0);
uniform vec4 ring3 = vec4(0.5, 0.5, 0.0, 0.0);
uniform float wet_floor_y : hint_range(0.0, 1.2) = 1.1;
uniform float wet_strength : hint_range(0.0, 1.0) = 0.0;

// Live world wake ripples on wet floors (xy = screen uv, z = phase 0..1, w = strength)
uniform vec4 wake_ripple0 = vec4(0.5, 0.5, 1.0, 0.0);
uniform vec4 wake_ripple1 = vec4(0.5, 0.5, 1.0, 0.0);
uniform vec4 wake_ripple2 = vec4(0.5, 0.5, 1.0, 0.0);
uniform vec4 wake_ripple3 = vec4(0.5, 0.5, 1.0, 0.0);

uniform float glitch_impulse : hint_range(0.0, 1.0) = 0.0;
uniform float dread_override : hint_range(0.0, 1.0) = 0.0;
uniform float grace_grayscale : hint_range(0.0, 1.0) = 0.0;
uniform float assimilation_vein : hint_range(0.0, 1.0) = 0.0;
uniform float witness_clarity : hint_range(0.0, 1.0) = 0.0;

const int MAX_TRAILS = 16;

uniform float x_dim_collapse : hint_range(0.0, 1.0) = 0.0;
uniform float x_dim_exterior_desat : hint_range(0.0, 1.0) = 0.94;
uniform float x_dim_exterior_dark : hint_range(0.0, 1.0) = 0.52;
uniform vec4 checkpoint_beacon = vec4(0.5, 0.5, 0.0, 0.0);
uniform int trail_count = 0;
uniform vec4 trail_ab[16];
uniform vec4 trail_meta[16];

void apply_ring(vec4 rg, vec2 uv_in, float aspect, inout vec2 uv_out, inout float ring_ab) {
	if (rg.w <= 0.0001) {
		return;
	}
	float eased_s = rg.w * min(1.0, rg.z / 0.08);
	vec2 e = uv_in - rg.xy;
	e.x *= aspect;
	float d = length(e);
	float w = max(ring_width, 0.005);
	float g = exp(-pow((d - rg.z) / w, 2.0)) * eased_s;
	vec2 dir = e / max(d, 0.0001);
	uv_out -= (dir / vec2(aspect, 1.0)) * g;
	ring_ab += g * 0.04;
}

float hash21(vec2 p) {
	p = fract(p * vec2(123.34, 456.21));
	p += dot(p, p + 45.32);
	return fract(p.x * p.y);
}

// Jorge Jimenez Interleaved Gradient Noise (Recipe 4B / math_equations_bible.md §4)
float ign(vec2 frag_coord) {
	vec3 magic = vec3(0.06711056, 0.00583715, 52.9829189);
	return fract(magic.z * fract(dot(frag_coord, magic.xy)));
}

// Procedural concentric ambient drip ripples on wet puddle floor (adapted from Recipe 1A)
float puddle_drip_ripples(vec2 uv, float t) {
	vec2 cell = floor(uv);
	vec2 local = fract(uv) - 0.5;
	float seed = hash21(cell + vec2(3.7, 1.9));
	float phase = fract(t * (0.42 + seed * 0.35) + seed);
	float dist = length(local * vec2(1.0, 2.6));
	float ring = sin((dist - phase * 0.45) * 44.0) * exp(-dist * 7.2) * (1.0 - phase);
	return ring * step(dist, 0.46) * step(0.45, seed);
}

float eval_wake_ripple(vec4 rip, vec2 uv, float aspect) {
	if (rip.w <= 0.001) {
		return 0.0;
	}
	vec2 d = uv - rip.xy;
	d.x *= aspect;
	d.y *= 3.2; // perspective foreshortening along wet floor plane
	float dist = length(d);
	float rad = 0.015 + rip.z * 0.14;
	float wave = sin((dist - rad) * 95.0) * exp(-abs(dist - rad) * 32.0);
	return wave * rip.w;
}

const float BAYER4_TBL[16] = {
	0.0 / 16.0, 8.0 / 16.0, 2.0 / 16.0, 10.0 / 16.0,
	12.0 / 16.0, 4.0 / 16.0, 14.0 / 16.0, 6.0 / 16.0,
	3.0 / 16.0, 11.0 / 16.0, 1.0 / 16.0, 9.0 / 16.0,
	15.0 / 16.0, 7.0 / 16.0, 13.0 / 16.0, 5.0 / 16.0
};

float bayer4x4(vec2 cell) {
	int x = int(mod(floor(cell.x), 4.0)) & 3;
	int y = int(mod(floor(cell.y), 4.0)) & 3;
	return BAYER4_TBL[y * 4 + x];
}

// Gentle AgX-inspired shadow-toe filmic contrast (keeps dark oxblood deep, avoids milky shadows)
vec3 agx_shadow_grade(vec3 c) {
	vec3 lifted = max(c, vec3(0.0));
	float luma = dot(lifted, vec3(0.2126, 0.7152, 0.0722));
	// Deepen low-mid shadow toe gently while rolling off peak highlights cleanly
	float toe = smoothstep(0.0, 0.14, luma);
	vec3 graded = lifted * mix(0.90, 1.06, toe);
	// Soft AgX-like highlight shoulder so cyan lantern / lightning glints glow cleanly
	vec3 shoulder = graded / (1.0 + max(graded - vec3(0.86), vec3(0.0)) * 0.45);
	return clamp(shoulder, vec3(0.0), vec3(1.0));
}

void fragment() {
	float s = clamp(sanity, 0.0, 1.0);
	float g_imp = clamp(glitch_impulse, 0.0, 1.0);
	float dread = clamp(dread_override, 0.0, 1.0);
	float g_gray = clamp(grace_grayscale, 0.0, 1.0);
	float a_vein = clamp(assimilation_vein, 0.0, 1.0);
	float w_clar = clamp(witness_clarity, 0.0, 1.0);
	float t_safe = mod(TIME, 3600.0);
	float aspect = SCREEN_PIXEL_SIZE.y / max(SCREEN_PIXEL_SIZE.x, 0.00001);

	// Subtle analog barrel/fisheye edge warp ramping up as sanity drops
	float fisheye_amount = mix(fisheye_max, fisheye_min, s);
	vec2 centered = SCREEN_UV - vec2(0.5);
	float r2 = dot(centered, centered);
	vec2 u = vec2(0.5) + centered * (1.0 + fisheye_amount * r2 * 2.2);

	// Micro horizontal scanline tear bursts when sanity < 25%
	if (s < 0.25) {
		float low_t = clamp((0.25 - s) / 0.25, 0.0, 1.0);
		float burst_tick = floor(t_safe * 9.0);
		float burst_gate = step(0.58, hash21(vec2(burst_tick, 3.71)));
		float band = floor(u.y * 44.0);
		float band_hash = hash21(vec2(band, burst_tick));
		float tear_mask = step(0.84 - low_t * 0.10, band_hash) * burst_gate;
		float tear_dir = (hash21(vec2(band + 17.0, burst_tick)) - 0.5) * 2.0;
		u.x += tear_dir * tear_strength * (0.45 + 0.55 * low_t) * tear_mask;
	}

	// Event-gated Hyperglitch block-slice UV tear (strictly zero when glitch_impulse == 0.0)
	float torn_band = 0.0;
	float g_shift_dir = 0.0;
	if (g_imp > 0.001) {
		float g_tick = floor(t_safe * 22.0);
		float slice_id = floor(u.y * 20.0);
		float slice_rnd = hash21(vec2(slice_id, g_tick + 7.13));
		float sub_rnd = hash21(vec2(floor(u.y * 54.0), g_tick + 19.31));
		torn_band = max(step(0.68 - g_imp * 0.30, slice_rnd), step(0.86 - g_imp * 0.18, sub_rnd));
		g_shift_dir = (hash21(vec2(slice_id + 31.0, g_tick)) - 0.5) * 2.0;
		u.x += g_shift_dir * 0.048 * g_imp * torn_band;
	}

	float ring_ab = 0.0;
	apply_ring(ring0, u, aspect, u, ring_ab);
	apply_ring(ring1, u, aspect, u, ring_ab);
	apply_ring(ring2, u, aspect, u, ring_ab);
	apply_ring(ring3, u, aspect, u, ring_ab);

	// Physical wet-floor puddle distortion + ambient drip ripples + live wake ripples (Recipe 1A)
	float wet_ramp = 0.0;
	float wet_ripple_sum = 0.0;
	if (wet_strength > 0.001 && u.y > wet_floor_y + 0.004) {
		wet_ramp = clamp((u.y - (wet_floor_y + 0.004)) * 28.0, 0.0, 1.0);
		vec2 puddle_uv = vec2((u.x * aspect) * 5.2 + camera_offset_px.x * 0.004, (u.y - wet_floor_y) * 14.0);
		float drip_r = puddle_drip_ripples(puddle_uv, t_safe);
		float wake_r = 0.0;
		wake_r += eval_wake_ripple(wake_ripple0, u, aspect);
		wake_r += eval_wake_ripple(wake_ripple1, u, aspect);
		wake_r += eval_wake_ripple(wake_ripple2, u, aspect);
		wake_r += eval_wake_ripple(wake_ripple3, u, aspect);
		wet_ripple_sum = clamp(drip_r * 0.65 + wake_r * 1.15, -1.2, 1.2);
		float shimmer = (sin(280.0 * u.y + 3.0 * t_safe) + sin(118.0 * u.y - 1.6 * t_safe)) * 0.00085;
		u.x += (shimmer + wet_ripple_sum * 0.0028) * wet_strength * wet_ramp;
	}

	u = clamp(u, vec2(0.0), vec2(1.0));
	vec2 off = (u - vec2(0.5)) * (aberration + ring_ab);
	if (g_imp > 0.001) {
		float split_x = (0.012 + 0.022 * torn_band) * g_imp;
		off.x += split_x * (g_shift_dir >= 0.0 ? 1.0 : -1.0);
	}
	vec3 col;
	if (abs(off.x) + abs(off.y) < 0.00055) {
		col = texture(screen_tex, u).rgb;
	} else {
		float r_ch = texture(screen_tex, clamp(u + off, vec2(0.0), vec2(1.0))).r;
		float g_ch = texture(screen_tex, u).g;
		float b_ch = texture(screen_tex, clamp(u - off, vec2(0.0), vec2(1.0))).b;
		col = vec3(r_ch, g_ch, b_ch);
	}

	if (g_imp > 0.001 && torn_band > 0.5) {
		// Harsh #C93636 / #3AFF9C chromatic rupture accent on torn bands (never pure-white strobe)
		vec3 rupture_col = g_shift_dir >= 0.0 ? vec3(0.788, 0.212, 0.212) : vec3(0.227, 1.0, 0.612);
		col = mix(col, max(col * 0.85, rupture_col * (0.28 + 0.22 * g_imp)), 0.34 * g_imp);
	}

	// Physical wet-floor puddle reflection, porosity darkening & broken lantern specular glint
	if (wet_ramp > 0.001) {
		float depth_fade = clamp(1.0 - (u.y - wet_floor_y) * 3.8, 0.12, 1.0);
		vec2 ref_uv = vec2(clamp(u.x + wet_ripple_sum * 0.0035, 0.0, 1.0), clamp(2.0 * wet_floor_y - u.y, 0.0, 1.0));
		vec3 ref_col = texture(screen_tex, ref_uv).rgb;
		// Porosity absorption keeps puddles dark and grounded rather than mirror chrome
		col *= mix(1.0, 0.78, wet_strength * wet_ramp * 0.55);
		float fresnel_like = mix(0.24, 0.42, wet_ramp) * depth_fade;
		col = mix(col, max(col, ref_col * 0.92), fresnel_like * wet_strength * wet_ramp);
		// Broken specular lantern streak & ripple catchlights on water surface
		float dx_p = abs(u.x - player_screen_pos.x) * aspect;
		float spec_streak = exp(-dx_p * dx_p * 34.0) * depth_fade * clamp(s, 0.15, 1.0) * (1.0 - clamp(x_dim_collapse, 0.0, 1.0));
		float ripple_glint = max(wet_ripple_sum, 0.0) * (0.45 + 0.85 * spec_streak);
		col += vec3(0.22, 0.82, 0.84) * (spec_streak * 0.09 + ripple_glint * 0.14) * wet_strength * wet_ramp;
	}

	// Apply AgX-inspired shadow-toe grading before dual-world split
	col = agx_shadow_grade(col);

	// Dual-world split: Normal world inside Light radius; monochrome X-Dimension exterior outside.
	// At Zero-Light (x_dim_collapse == 1.0), safe boundary collapses into deep monochrome darkness.
	float x_collapse = max(clamp(x_dim_collapse, 0.0, 1.0), g_gray);
	vec2 delta = u - player_screen_pos;
	delta.x *= aspect;
	float dist = length(delta);

	// Subtle organic lantern breath on radius (preserves exact mean radius for fairness)
	float radius = mix(min_radius, max_radius, s) * (1.0 + 0.012 * sin(t_safe * 2.4) * (1.0 - x_collapse));
	if (dread > 0.001) {
		radius = mix(radius, min_radius * 1.12, dread * 0.65);
	}
	float outer_mask = smoothstep(radius * 0.88, radius + edge_softness * 0.65, dist);
	float deep_outer = smoothstep(radius + edge_softness * 0.55, radius + edge_softness * 1.85, dist);
	float boundary_band = clamp(outer_mask * (1.0 - outer_mask) * 4.0, 0.0, 1.0);

	vec3 raw_col = col;
	float x_luma = dot(raw_col, vec3(0.299, 0.587, 0.114));
	// S-curve monochrome silhouette legibility in X-Dimension (Pillar 4.2 non-color separation)
	float mono_v = clamp(pow(max(x_luma, 0.0), 0.88) * 1.14 + 0.022, 0.0, 1.0);
	vec3 xdim_mono = vec3(mono_v * 0.93, mono_v * 0.98, mono_v * 1.03);
	float mono_blend = clamp(max(outer_mask * x_dim_exterior_desat, x_collapse), 0.0, 1.0);
	col = mix(raw_col, xdim_mono, mono_blend);

	float normal_dark = clamp(outer_mask * x_dim_exterior_dark + deep_outer * 0.24, 0.0, darkness_color.a);
	float collapse_dark = clamp(smoothstep(0.060, 0.24, dist) * 0.89 + 0.03, 0.0, 0.93);
	float dark_factor = mix(normal_dark, collapse_dark, x_collapse);

	// Soft subtle lantern warm-cyan inner atmospheric lift near the player (never washes walls)
	float inner_glow = (1.0 - smoothstep(0.0, max(radius * 0.58, 0.06), dist)) * s * (1.0 - x_collapse) * (1.0 - dread * 0.65);
	col += vec3(0.008, 0.026, 0.028) * inner_glow;

	float corona_weight = boundary_band * toxic_edge_strength * mix(1.25, 0.42, s) * (1.0 - x_collapse);
	if (dread > 0.001) {
		corona_weight *= (1.0 - dread * 0.72);
	}
	vec3 corona_rgb = mix(inner_corona_color.rgb, toxic_tint.rgb, clamp((1.0 - s) * 0.38, 0.0, 0.38));
	if (a_vein > 0.001) {
		corona_rgb = mix(corona_rgb, vec3(0.290, 0.125, 0.161), a_vein * 0.65);
	}

	// Analytical checkpoint beacon cutout keeps Light Checkpoints faintly readable in darkness.
	float cb_cut = 0.0;
	float cb_core = 0.0;
	if (checkpoint_beacon.w > 0.001 && checkpoint_beacon.z > 0.001) {
		vec2 cb_d = u - checkpoint_beacon.xy;
		cb_d.x *= aspect;
		float cb_dist = length(cb_d);
		float cb_rad = max(checkpoint_beacon.z, 0.01);
		cb_core = 1.0 - smoothstep(cb_rad * 0.14, cb_rad, cb_dist);
		float cb_halo = 1.0 - smoothstep(cb_rad * 0.32, cb_rad * 1.70, cb_dist);
		cb_cut = clamp((cb_core * 0.88 + cb_halo * 0.38) * checkpoint_beacon.w, 0.0, 0.92);
	}

	// Analytical temporary combat light trails (fixed array cap, single pass, zero blur).
	float trail_reveal = 0.0;
	float trail_core = 0.0;
	int active_trails = min(trail_count, MAX_TRAILS);
	if (active_trails > 0) {
		for (int i = 0; i < MAX_TRAILS; i++) {
			if (i >= active_trails) {
				break;
			}
			float t_int = trail_meta[i].y;
			float t_rad = trail_meta[i].x;
			if (t_int <= 0.001 || t_rad <= 0.0005) {
				continue;
			}
			vec2 a = trail_ab[i].xy;
			vec2 b = trail_ab[i].zw;
			vec2 pa = u - a;
			vec2 ba = b - a;
			pa.x *= aspect;
			ba.x *= aspect;
			float ba_len2 = dot(ba, ba);
			float h = ba_len2 > 1e-6 ? clamp(dot(pa, ba) / ba_len2, 0.0, 1.0) : 0.0;
			float seg_d = length(pa - ba * h);
			float falloff = 1.0 - smoothstep(t_rad * 0.25, t_rad, seg_d);
			float core_f = 1.0 - smoothstep(0.0, t_rad * 0.45, seg_d);
			trail_reveal = max(trail_reveal, falloff * t_int);
			trail_core = max(trail_core, core_f * t_int);
		}
	}

	vec3 vig_base = darkness_color.rgb;
	if (w_clar > 0.001) {
		vig_base = mix(vig_base, vec3(0.086, 0.129, 0.118), w_clar * 0.38);
	}
	vec3 vig_rgb = mix(vig_base, corona_rgb, clamp(corona_weight, 0.0, 0.55));
	float vig_alpha = clamp(dark_factor * darkness_color.a + corona_weight * 0.20, 0.0, 1.0);
	float reveal_cut = clamp(max(cb_cut, trail_reveal * 0.92), 0.0, 0.94);
	vig_alpha *= (1.0 - reveal_cut);
	col = mix(col, vig_rgb, vig_alpha);

	if (cb_core > 0.001) {
		vec3 shrine_lit = mix(col, raw_col, cb_core * 0.72 * checkpoint_beacon.w);
		col = shrine_lit + vec3(0.05, 0.22, 0.17) * cb_core * checkpoint_beacon.w;
	}
	if (trail_core > 0.001) {
		col += vec3(0.16, 0.19, 0.21) * trail_core * (0.45 + 0.55 * x_collapse);
	}

	// Phase H assimilation veins strictly masked to outer vignette ring (6 FPS stepped).
	if (a_vein > 0.001) {
		float outer_mask_v = smoothstep(0.32, 0.85, dark_factor);
		float step_t = floor(t_safe * 6.0) / 6.0;
		vec2 v_cell = floor((u * vec2(160.0, 90.0)) + vec2(0.0, step_t * 0.4));
		float n_a = hash21(v_cell * 0.37 + vec2(1.7, 3.1));
		float ridge = sin(v_cell.x * 0.22 + n_a * 4.2) * cos(v_cell.y * 0.28 - n_a * 3.5);
		float vein = step(0.54 - a_vein * 0.22, ridge);
		vec3 vein_col = mix(vec3(0.216, 0.098, 0.129), vec3(0.290, 0.125, 0.161), n_a);
		col = mix(col, vein_col, vein * outer_mask_v * a_vein * 0.72);
	}

	// Phase H witness clarity cools midtones toward clinical verdigris-ash.
	if (w_clar > 0.001) {
		float w_luma = dot(col, vec3(0.299, 0.587, 0.114));
		vec3 cold_ash = mix(vec3(w_luma * 0.78, w_luma * 0.88, w_luma * 0.86), vec3(0.086, 0.129, 0.118), 0.16);
		col = mix(col, cold_ash, w_clar * 0.22);
	}

	// Dread override drains color toward cold lifeless funeral ash even at full sanity
	if (dread > 0.001) {
		float luma = dot(col, vec3(0.299, 0.587, 0.114));
		vec3 ash = vec3(luma * 0.82, luma * 0.86, luma * 0.85);
		col = mix(col, ash, dread * 0.76);
		col *= (1.0 - dread * 0.18);
	}

	// Hybrid IGN + Low-Sanity Bayer Dithering:
	// Kills 8-bit dark banding cleanly at healthy sanity (zero moire against dither_fog!)
	// while preserving dread/low-sanity analog Bayer crawl as sanity drops below 45%.
	float dither_strength = mix(dither_strength_low * 0.78, dither_strength_high * 0.35, s);
	if (x_collapse > 0.001) {
		dither_strength = mix(dither_strength, 0.14, x_collapse);
	}
	if (dread > 0.001) {
		dither_strength = max(dither_strength, mix(dither_strength_high, dither_strength_low * 0.85, dread));
	}
	vec2 px_scale = vec2(max(dither_pixel_scale, 1.0));
	float crawl_blend = max(smoothstep(0.35, 0.14, s), dread);
	float ign_val = ign(FRAGCOORD.xy);
	float b_world = bayer4x4((FRAGCOORD.xy + camera_offset_px) / px_scale);
	float b_pat = crawl_blend > 0.005
		? mix(b_world, bayer4x4(FRAGCOORD.xy / px_scale + vec2(floor(t_safe * 6.0), floor(t_safe * 4.0))), crawl_blend)
		: b_world;
	float b_val = mix(ign_val, b_pat, max(crawl_blend, 0.25)) - 0.5;

	float levels = mix(9.0, 24.0, s);
	if (dread > 0.001) {
		levels = mix(levels, 8.0, dread * 0.85);
	}
	if (g_imp > 0.001 && torn_band > 0.5) {
		levels = mix(levels, 3.0, g_imp);
		dither_strength = max(dither_strength, 0.88 * g_imp);
	}
	vec3 dithered = floor((col + vec3(b_val / levels)) * levels + 0.5) / levels;
	col = mix(col, dithered, dither_strength);

	// Banding-free Jorge Jimenez IGN micro-dither (+/- 0.75 LSB of 8-bit) on final dark gradients
	float ign_lsb = (ign_val - 0.5) * (1.5 / 255.0);
	vec2 cell = floor(SCREEN_UV / max(SCREEN_PIXEL_SIZE * 1.04, vec2(0.0001)));
	float grain = (hash21(cell + vec2(fract(t_safe * 37.0), fract(t_safe * 19.0))) - 0.5) * 2.0 * (grain_strength * 0.78);
	col += vec3(grain + ign_lsb);
	col += vec3(0.75, 0.96, 0.88) * flash;

	COLOR = vec4(clamp(col, vec3(0.0), vec3(1.0)), 1.0);
}
