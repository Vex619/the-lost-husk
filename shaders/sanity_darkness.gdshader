shader_type canvas_item;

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
uniform float dither_pixel_scale : hint_range(1.0, 6.0) = 2.0;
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

uniform float glitch_impulse : hint_range(0.0, 1.0) = 0.0;
uniform float dread_override : hint_range(0.0, 1.0) = 0.0;
uniform float grace_grayscale : hint_range(0.0, 1.0) = 0.0;
uniform float assimilation_vein : hint_range(0.0, 1.0) = 0.0;
uniform float witness_clarity : hint_range(0.0, 1.0) = 0.0;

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

float bayer4x4(vec2 cell) {
	int x = int(mod(floor(cell.x), 4.0));
	int y = int(mod(floor(cell.y), 4.0));
	int idx = y * 4 + x;
	if (idx == 0) return 0.0 / 16.0;
	if (idx == 1) return 8.0 / 16.0;
	if (idx == 2) return 2.0 / 16.0;
	if (idx == 3) return 10.0 / 16.0;
	if (idx == 4) return 12.0 / 16.0;
	if (idx == 5) return 4.0 / 16.0;
	if (idx == 6) return 14.0 / 16.0;
	if (idx == 7) return 6.0 / 16.0;
	if (idx == 8) return 3.0 / 16.0;
	if (idx == 9) return 11.0 / 16.0;
	if (idx == 10) return 1.0 / 16.0;
	if (idx == 11) return 9.0 / 16.0;
	if (idx == 12) return 15.0 / 16.0;
	if (idx == 13) return 7.0 / 16.0;
	if (idx == 14) return 13.0 / 16.0;
	return 5.0 / 16.0;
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
		float burst_tick = floor(TIME * 9.0);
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
		float g_tick = floor(TIME * 22.0);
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

	float wet_ramp = 0.0;
	if (wet_strength > 0.001 && u.y > wet_floor_y + 0.006) {
		wet_ramp = clamp((u.y - (wet_floor_y + 0.006)) * 26.0, 0.0, 1.0);
		float shimmer = (sin(310.0 * u.y + 3.2 * TIME) + sin(127.0 * u.y - 1.7 * TIME)) * 0.0011;
		u.x += shimmer * wet_strength * wet_ramp;
	}

	u = clamp(u, vec2(0.0), vec2(1.0));
	vec2 off = (u - vec2(0.5)) * (aberration + ring_ab);
	if (g_imp > 0.001) {
		float split_x = (0.012 + 0.022 * torn_band) * g_imp;
		off.x += split_x * (g_shift_dir >= 0.0 ? 1.0 : -1.0);
	}
	float r_ch = texture(screen_tex, clamp(u + off, vec2(0.0), vec2(1.0))).r;
	float g_ch = texture(screen_tex, u).g;
	float b_ch = texture(screen_tex, clamp(u - off, vec2(0.0), vec2(1.0))).b;
	vec3 col = vec3(r_ch, g_ch, b_ch);

	if (g_imp > 0.001 && torn_band > 0.5) {
		// Harsh #C93636 / #3AFF9C chromatic rupture accent on torn bands (never pure-white strobe)
		vec3 rupture_col = g_shift_dir >= 0.0 ? vec3(0.788, 0.212, 0.212) : vec3(0.227, 1.0, 0.612);
		col = mix(col, max(col * 0.85, rupture_col * (0.28 + 0.22 * g_imp)), 0.34 * g_imp);
	}

	if (wet_ramp > 0.001) {
		vec2 ref_uv = vec2(u.x, clamp(2.0 * wet_floor_y - u.y, 0.0, 1.0));
		vec3 ref_col = texture(screen_tex, ref_uv).rgb;
		col = mix(col, max(col, ref_col * 0.85), 0.22 * wet_strength * wet_ramp);
	}

	// Radial darkness vignette with #1B7A4B sickly inner corona
	vec2 delta = u - player_screen_pos;
	delta.x *= aspect;
	float dist = length(delta);

	float radius = mix(min_radius, max_radius, s);
	if (dread > 0.001) {
		radius = mix(radius, min_radius * 1.12, dread * 0.65);
	}
	if (g_gray > 0.001) {
		radius = mix(radius, min_radius * 0.78, g_gray);
	}
	float dark_factor = smoothstep(radius, radius + edge_softness, dist);
	float ring_band = clamp(dark_factor * (1.0 - dark_factor) * 4.0, 0.0, 1.0);
	float corona_weight = ring_band * toxic_edge_strength * mix(1.15, 0.32, s);
	if (dread > 0.001) {
		corona_weight *= (1.0 - dread * 0.72);
	}
	vec3 corona_rgb = mix(inner_corona_color.rgb, toxic_tint.rgb, clamp((1.0 - s) * 0.38, 0.0, 0.38));
	if (a_vein > 0.001) {
		corona_rgb = mix(corona_rgb, vec3(0.290, 0.125, 0.161), a_vein * 0.65);
	}

	vec3 vig_base = darkness_color.rgb;
	if (w_clar > 0.001) {
		vig_base = mix(vig_base, vec3(0.086, 0.129, 0.118), w_clar * 0.38);
	}
	vec3 vig_rgb = mix(vig_base, corona_rgb, clamp(corona_weight, 0.0, 0.55));
	float vig_alpha = clamp(dark_factor * darkness_color.a + corona_weight * 0.22, 0.0, 1.0);
	col = mix(col, vig_rgb, vig_alpha);

	// Phase H assimilation veins strictly masked to outer vignette ring (6 FPS stepped).
	if (a_vein > 0.001) {
		float outer_mask = smoothstep(0.32, 0.85, dark_factor);
		float step_t = floor(t_safe * 6.0) / 6.0;
		vec2 v_cell = floor((u * vec2(160.0, 90.0)) + vec2(0.0, step_t * 0.4));
		float n_a = hash21(v_cell * 0.37 + vec2(1.7, 3.1));
		float ridge = sin(v_cell.x * 0.22 + n_a * 4.2) * cos(v_cell.y * 0.28 - n_a * 3.5);
		float vein = step(0.54 - a_vein * 0.22, ridge);
		vec3 vein_col = mix(vec3(0.216, 0.098, 0.129), vec3(0.290, 0.125, 0.161), n_a);
		col = mix(col, vein_col, vein * outer_mask * a_vein * 0.72);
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

	// Zero-Light 5s grace phase forces cold grayscale emergency vision
	if (g_gray > 0.001) {
		float g_luma = dot(col, vec3(0.299, 0.587, 0.114));
		col = mix(col, vec3(g_luma * 0.86), g_gray * 0.96);
	}

	// 4x4 ordered Bayer dithering: world-pinned >= 35 sanity, screen-space crawl < 35 sanity (or dread_override > 0)
	float dither_strength = mix(dither_strength_low, dither_strength_high, s);
	if (dread > 0.001) {
		dither_strength = max(dither_strength, mix(dither_strength_high, dither_strength_low, dread));
	}
	vec2 px_scale = vec2(max(dither_pixel_scale, 1.0));
	vec2 world_cell = (FRAGCOORD.xy + camera_offset_px) / px_scale;
	vec2 screen_cell = FRAGCOORD.xy / px_scale + vec2(floor(TIME * 6.0), floor(TIME * 4.0));
	float crawl_blend = max(smoothstep(0.35, 0.14, s), dread);
	float b_world = bayer4x4(world_cell);
	float b_screen = bayer4x4(screen_cell);
	float b_val = mix(b_world, b_screen, crawl_blend) - 0.5;

	float levels = mix(6.0, 14.0, s);
	if (dread > 0.001) {
		levels = mix(levels, 6.0, dread * 0.85);
	}
	if (g_imp > 0.001 && torn_band > 0.5) {
		levels = mix(levels, 3.0, g_imp);
		dither_strength = max(dither_strength, 0.88 * g_imp);
	}
	vec3 dithered = floor((col + vec3(b_val / levels)) * levels + 0.5) / levels;
	col = mix(col, dithered, dither_strength);

	vec2 cell = floor(SCREEN_UV / max(SCREEN_PIXEL_SIZE * 2.0, vec2(0.0001)));
	float grain = (hash21(cell + vec2(fract(TIME * 37.0), fract(TIME * 19.0))) - 0.5) * 2.0 * grain_strength;
	col += vec3(grain);
	col += vec3(0.75, 0.96, 0.88) * flash;

	COLOR = vec4(clamp(col, vec3(0.0), vec3(1.0)), 1.0);
}
