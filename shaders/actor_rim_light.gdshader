shader_type canvas_item;
// Pillar 4.2 — Non-Color Silhouette Readability & Lantern Rim Light for the Wanderer.
// Uses strict 4-neighbor TEXTURE_PIXEL_SIZE edge detection (zero fwidth shimmer) so the
// player's cloaked silhouette always separates cleanly from pitch-dark oxblood masonry
// and monochrome X-Dimension voids, with billowing updraft rim sheen during Cloak Float.

global uniform vec4 husk_lantern_world; // xy = world pos, z = radius px, w = energy
global uniform vec4 husk_lantern_color; // rgb = lantern color, a = xdim collapse [0..1]
global uniform vec4 husk_flash_world;   // xy = flash world pos, z = radius px, w = intensity
global uniform vec4 husk_flash_color;   // rgb = flash color, a = room wetness

uniform float rim_intensity : hint_range(0.0, 1.5) = 0.62;
uniform float float_glow_strength : hint_range(0.0, 1.0) = 0.0;
uniform float facing_sign : hint_range(-1.0, 1.0) = 1.0;
uniform vec4 crown_rim_color : source_color = vec4(0.58, 0.66, 0.64, 1.0);
uniform vec4 float_rim_color : source_color = vec4(0.22, 0.96, 1.0, 1.0);

varying vec2 v_world_pos;

void vertex() {
	v_world_pos = (MODEL_MATRIX * vec4(VERTEX, 0.0, 1.0)).xy;
}

void fragment() {
	// COLOR already includes texture(TEXTURE, UV) * modulate (hurt/poison/stun flashes preserved!)
	vec4 base = COLOR;
	vec4 tex = texture(TEXTURE, UV);
	if (tex.a <= 0.08) {
		COLOR = base;
	} else {
		vec2 px = TEXTURE_PIXEL_SIZE;
		float a_l = texture(TEXTURE, UV + vec2(-px.x, 0.0)).a;
		float a_r = texture(TEXTURE, UV + vec2( px.x, 0.0)).a;
		float a_u = texture(TEXTURE, UV + vec2(0.0, -px.y)).a;
		float a_d = texture(TEXTURE, UV + vec2(0.0,  px.y)).a;

		float edge_l = 1.0 - step(0.15, a_l);
		float edge_r = 1.0 - step(0.15, a_r);
		float edge_u = 1.0 - step(0.15, a_u);
		float edge_d = 1.0 - step(0.15, a_d);
		float any_edge = clamp(edge_l + edge_r + edge_u + edge_d, 0.0, 1.0);

		vec3 rgb = base.rgb;
		float xdim = clamp(husk_lantern_color.a, 0.0, 1.0);

		// 1. Directional silhouette rim facing the trailing lantern + crown rim from overhead shafts
		// Lantern hangs slightly behind facing_sign (-facing_sign side)
		float lantern_side_edge = facing_sign >= 0.0 ? edge_l : edge_r;
		float l_energy = clamp(husk_lantern_world.w, 0.0, 1.5);
		float rim_l = (lantern_side_edge * 0.85 + edge_u * 0.65) * clamp(l_energy, 0.25, 1.2) * (1.0 - xdim * 0.72);
		rgb = mix(rgb, husk_lantern_color.rgb, clamp(rim_l * rim_intensity * 0.48, 0.0, 0.58));

		// 2. Cold non-color crown/silhouette edge separation (critical in monochrome Zero-Light X-Dim!)
		float xdim_boost = mix(0.24, 0.52, xdim);
		float silhouette_rim = (edge_u * 0.90 + any_edge * 0.35) * xdim_boost * rim_intensity;
		rgb = mix(rgb, crown_rim_color.rgb, clamp(silhouette_rim, 0.0, 0.52));

		// 3. Ambient lightning / combat flash bounce onto actor edge
		if (husk_flash_world.w > 0.01 && husk_flash_world.z > 1.0) {
			float fd = length(husk_flash_world.xy - v_world_pos);
			float fu = clamp(1.0 - fd / max(husk_flash_world.z, 32.0), 0.0, 1.0);
			rgb += husk_flash_color.rgb * (fu * fu) * husk_flash_world.w * (0.08 + 0.38 * any_edge);
		}

		// 4. Cloak-Float billowing updraft hem sheen (highlights bottom & side cloak contours)
		if (float_glow_strength > 0.01) {
			float pulse = 0.82 + 0.18 * sin(TIME * 9.5 + UV.x * 18.0);
			float hem_edge = clamp(edge_d * 1.0 + (edge_l + edge_r) * 0.55, 0.0, 1.0);
			vec3 f_col = mix(crown_rim_color.rgb, float_rim_color.rgb, 1.0 - xdim * 0.75);
			rgb = mix(rgb, f_col, clamp(hem_edge * float_glow_strength * pulse * 0.62, 0.0, 0.68));
		}

		COLOR = vec4(clamp(rgb, vec3(0.0), vec3(1.5)), base.a);
	}
}
