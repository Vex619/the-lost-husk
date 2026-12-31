shader_type canvas_item;
// Upgraded with igpu-60fps-godot-architect §3.1 (Quadratic Cantilever Wind + Arc-Length
// Preservation) & §3.2 (3-op Wrapped-Normal Backlit SSS) + Pillar 2B Player Wake Parting.
// Preserves all legacy uniforms verbatim for verify_ch01_visuals.gd and all 30 rooms.

global uniform vec4 husk_lantern_world; // xy = lantern world pos, z = radius, w = energy
global uniform vec4 husk_lantern_color; // rgb = color, a = xdim collapse
global uniform vec4 husk_player_wake;   // xy = player feet world pos, z = vx_norm, w = float_blend

uniform float sway_amp : hint_range(0.0, 24.0) = 4.0;
uniform float sway_speed : hint_range(0.0, 6.0) = 1.1;
uniform float breath_amp : hint_range(0.0, 0.25) = 0.03;
uniform float phase_offset : hint_range(0.0, 62.83) = 0.0;
uniform float height_ref : hint_range(16.0, 512.0) = 110.0;
uniform float step_fps : hint_range(0.0, 24.0) = 6.0;
uniform float snap_px : hint_range(1.0, 8.0) = 2.0;
uniform float wake_push_px : hint_range(0.0, 24.0) = 11.0;
uniform float sss_strength : hint_range(0.0, 1.0) = 0.36;

varying vec2 v_world_pos;
varying float v_flex;

void vertex() {
	float h_ref = max(height_ref, 1.0);
	float flex = clamp(abs(VERTEX.y) / h_ref, 0.0, 1.6);
	v_flex = clamp(flex, 0.0, 1.0);

	vec2 world_origin = (MODEL_MATRIX * vec4(0.0, 0.0, 0.0, 1.0)).xy;
	vec2 world_v = (MODEL_MATRIX * vec4(VERTEX, 0.0, 1.0)).xy;

	// 1. Quadratic cantilever wind + traveling gust wave (math_equations_bible.md §3.1)
	float t_mod = mod(TIME, 3600.0);
	float q_time = step_fps > 0.0 ? floor(t_mod * step_fps) / step_fps : t_mod;
	float gust = sin(q_time * sway_speed * 0.78 + world_origin.x * 0.0085 + phase_offset);
	float flutter = sin(q_time * sway_speed * 1.45 + phase_offset * 1.7 + VERTEX.y * 0.015);
	float horiz_sway = (gust * 0.68 + flutter * 0.32) * sway_amp * flex * flex;
	float breath = sin(q_time * sway_speed * 0.72 + phase_offset + 1.1) * breath_amp * flex;

	// 2. Player wake & Cloak-Float proximity parting (Pillar 2B)
	float wake_bend_x = 0.0;
	if (sway_amp > 0.05 && wake_push_px > 0.01 && husk_player_wake.x > -5000.0) {
		vec2 to_prop = world_v - (husk_player_wake.xy + vec2(0.0, -34.0));
		float dist = length(to_prop);
		float wake_r = mix(86.0, 132.0, clamp(husk_player_wake.w, 0.0, 1.0));
		if (dist < wake_r) {
			float prox = 1.0 - smoothstep(10.0, wake_r, dist);
			float push_dir = abs(to_prop.x) > 3.0 ? sign(to_prop.x) : (abs(husk_player_wake.z) > 0.05 ? sign(husk_player_wake.z) : 1.0);
			float boost = 0.55 + 0.55 * abs(husk_player_wake.z) + 0.65 * clamp(husk_player_wake.w, 0.0, 1.0);
			wake_bend_x = push_dir * prox * prox * wake_push_px * boost * flex * flex;
		}
	}

	float total_dx = horiz_sway + wake_bend_x + VERTEX.x * breath;
	// Arc-length preservation prevents rubber-stretching on cantilevered stems/tendons
	float sign_y = VERTEX.y >= 0.0 ? -1.0 : 1.0;
	float arc_comp_y = sign_y * (total_dx * total_dx) / max(2.0 * h_ref, 32.0);
	vec2 disp = vec2(total_dx, VERTEX.y * (breath * 0.65) + arc_comp_y);

	float s_px = max(snap_px, 1.0);
	vec2 snapped = floor(disp / s_px + 0.5) * s_px;
	VERTEX += snapped;
	v_world_pos = (MODEL_MATRIX * vec4(VERTEX, 0.0, 1.0)).xy;
}

void fragment() {
	vec4 col = COLOR;
	if (col.a <= 0.05 || sss_strength <= 0.001) {
		COLOR = col;
	} else {
		// 3. 3-op wrapped-normal backlit Subsurface Scattering from the player's lantern (§3.2)
		float xdim = clamp(husk_lantern_color.a, 0.0, 1.0);
		float l_energy = husk_lantern_world.w * (1.0 - xdim * 0.90);
		if (l_energy > 0.01 && husk_lantern_world.z > 1.0) {
			vec2 to_l = husk_lantern_world.xy - v_world_pos;
			float dist = length(to_l);
			float r = max(husk_lantern_world.z * 0.92, 24.0);
			float u = clamp(1.0 - dist / r, 0.0, 1.0);
			float atten = u * u;
			// Thinner tips (higher v_flex) transmit more backlit verdigris/cyan SSS glow
			float sss = atten * atten * (0.25 + 0.75 * v_flex) * l_energy * sss_strength;
			vec3 sss_tint = mix(vec3(0.196, 0.259, 0.231), husk_lantern_color.rgb, 0.45);
			col.rgb += sss_tint * sss * (0.35 + 0.65 * max(col.r, max(col.g, col.b)));
		}
		COLOR = vec4(clamp(col.rgb, vec3(0.0), vec3(1.0)), col.a);
	}
}
