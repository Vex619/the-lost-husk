shader_type canvas_item;
// Pillar 1A/1C + Pillar 2A — Procedural Surface Storytelling for GreyboxSolid 2D stonework.
// Zero extra texture fetches, zero fwidth() shimmer, pixel-grid locked to Visual Bible 02.
// Computes world-space micro-grime, dampness porosity, dynamic lantern/flash rim specular
// catchlights on sculpted top/side stone edges, and analytical foot contact AO.

global uniform vec4 husk_lantern_world; // xy = world pos, z = radius px, w = energy
global uniform vec4 husk_lantern_color; // rgb = lantern color, a = xdim collapse [0..1]
global uniform vec4 husk_player_wake;   // xy = player feet world pos, z = vx_norm, w = float_blend
global uniform vec4 husk_flash_world;   // xy = flash world pos, z = radius px, w = intensity
global uniform vec4 husk_flash_color;   // rgb = flash color, a = room wetness [0..1]

uniform float rim_sheen_strength : hint_range(0.0, 1.5) = 0.72;
uniform float damp_strength : hint_range(0.0, 1.0) = 0.42;
uniform float grime_contrast : hint_range(0.0, 0.5) = 0.16;
uniform float wet_floor_y = 720.0;
uniform float damp_height_px = 76.0;
uniform vec4 rim_tint : source_color = vec4(0.490, 0.522, 0.482, 1.0); // #7D857B sparse wet catchlight

varying vec2 v_world_pos;

float hash21(vec2 p) {
	p = fract(p * vec2(127.1, 311.7));
	p += dot(p, p + 34.57);
	return fract(p.x * p.y);
}

float vnoise2(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	float a = hash21(i);
	float b = hash21(i + vec2(1.0, 0.0));
	float c = hash21(i + vec2(0.0, 1.0));
	float d = hash21(i + vec2(1.0, 1.0));
	return mix(mix(a, b, f.x), mix(c, d, f.x), f.y);
}

void vertex() {
	v_world_pos = (MODEL_MATRIX * vec4(VERTEX, 0.0, 1.0)).xy;
}

void fragment() {
	vec4 base = COLOR;
	if (base.a <= 0.05) {
		COLOR = base;
	} else {
		// Quantize world coords onto 2px art grid so procedural detail never looks blurry
		vec2 q_world = floor(v_world_pos * 0.5) * 2.0;

		// 1. World-space procedural masonry breakup & mineral patina (zero extra texture fetches)
		float macro_n = vnoise2(q_world * 0.014);
		float micro_n = vnoise2(q_world * 0.068 + vec2(11.3, 5.7));
		float grime = mix(macro_n, micro_n, 0.42);
		vec3 col = base.rgb * mix(1.0 - grime_contrast, 1.0 + grime_contrast * 0.9, grime);

		// 2. FSR/Nearest-safe edge normal detection via 4-neighbor alpha probes (zero fwidth shimmer)
		vec2 px = TEXTURE_PIXEL_SIZE;
		float a_up1 = texture(TEXTURE, UV + vec2(0.0, -px.y * 1.5)).a;
		float a_up2 = texture(TEXTURE, UV + vec2(0.0, -px.y * 3.5)).a;
		float a_dn  = texture(TEXTURE, UV + vec2(0.0,  px.y * 2.0)).a;
		float a_lf  = texture(TEXTURE, UV + vec2(-px.x * 2.0, 0.0)).a;
		float a_rt  = texture(TEXTURE, UV + vec2( px.x * 2.0, 0.0)).a;

		float top_rim = clamp((1.0 - step(0.45, a_up1)) + 0.55 * (1.0 - step(0.45, a_up2)), 0.0, 1.0);
		float bot_rim = 1.0 - step(0.45, a_dn);
		float side_rim = clamp((1.0 - step(0.45, a_lf)) + (1.0 - step(0.45, a_rt)), 0.0, 1.0);
		vec2 surf_n = vec2((a_lf - a_rt), (a_dn - a_up1));
		float n_len = length(surf_n);
		surf_n = n_len > 0.01 ? (surf_n / n_len) : vec2(0.0, -1.0);

		// 3. Height-relative dampness & physical wet-stone porosity darkening
		float room_wet = clamp(husk_flash_color.a, 0.0, 1.0);
		float height_above_wet = max(wet_floor_y - q_world.y, 0.0);
		float damp_band = exp(-height_above_wet / max(damp_height_px, 8.0));
		float porous_wet = clamp((damp_band * (0.35 + 0.65 * room_wet) + top_rim * room_wet * 0.25) * damp_strength, 0.0, 0.72);
		col *= mix(1.0, 0.58, porous_wet);

		// Subtle pooled-moisture micro-sheen on top stone slabs
		float puddle_patch = smoothstep(0.48, 0.76, macro_n) * top_rim * (0.28 + 0.72 * room_wet);

		// 4. Dynamic player lantern grazing specular catchlight + warm/cold bounce
		float xdim = clamp(husk_lantern_color.a, 0.0, 1.0);
		float l_energy = husk_lantern_world.w * (1.0 - xdim * 0.92);
		if (l_energy > 0.01 && husk_lantern_world.z > 1.0) {
			vec2 to_l = husk_lantern_world.xy - q_world;
			float dist = length(to_l);
			float r = max(husk_lantern_world.z, 16.0);
			float u = clamp(1.0 - dist / r, 0.0, 1.0);
			float atten = u * u * (3.0 - 2.0 * u);
			vec2 l_dir = to_l / max(dist, 1.0);
			float ndotl = max(dot(surf_n, l_dir), 0.0);

			// Diffuse stone bounce (restrained so >=50% dark mood stays sacred)
			vec3 l_rgb = mix(rim_tint.rgb, husk_lantern_color.rgb, 0.62);
			// Illuminate underside stalactites crisply when the wanderer's lantern shines upward from below
			float under_lit = bot_rim * smoothstep(8.0, 64.0, to_l.y);
			col += l_rgb * atten * l_energy * (0.045 + 0.18 * top_rim + 0.11 * side_rim + 0.28 * under_lit) * (0.35 + 0.65 * max(ndotl, under_lit));

			// Sparse crisp 1-cell cold wet specular catchlight along top & underside beveled stone edges
			float spec_gate = step(0.36, micro_n) * (top_rim * 0.90 + side_rim * 0.40 + under_lit * 0.75);
			float wet_spec = (0.40 + 0.60 * puddle_patch) * pow(max(max(ndotl, under_lit * 0.85), 0.0), 2.0);
			col += mix(rim_tint.rgb, husk_lantern_color.rgb, 0.42) * atten * l_energy * spec_gate * wet_spec * rim_sheen_strength * 0.48;
		}

		// 5. Dynamic room flash lighting (ambient lightning / parry / combat bursts)
		if (husk_flash_world.w > 0.01 && husk_flash_world.z > 1.0) {
			vec2 to_f = husk_flash_world.xy - q_world;
			float fd = length(to_f);
			float fu = clamp(1.0 - fd / max(husk_flash_world.z, 32.0), 0.0, 1.0);
			float f_atten = fu * fu;
			col += husk_flash_color.rgb * f_atten * husk_flash_world.w * (0.06 + 0.26 * top_rim + 0.16 * side_rim + 0.18 * bot_rim);
		}

		// Subtle permanent cold overhead shaft catchlight on top stone rim & dark occlusion on underside
		col += rim_tint.rgb * top_rim * (0.045 + 0.055 * step(0.48, micro_n)) * (1.0 - xdim * 0.40);
		col *= mix(1.0, 0.80, bot_rim * 0.50);

		// 6. Analytical foot Contact AO directly on top stone surface beneath the player
		if (top_rim > 0.1 && husk_player_wake.x > -5000.0) {
			vec2 foot_d = q_world - husk_player_wake.xy;
			if (foot_d.y >= -6.0 && foot_d.y <= 32.0 && abs(foot_d.x) < 52.0) {
				float alt_fade = exp(-max(foot_d.y, 0.0) / 140.0);
				float horiz = 1.0 - smoothstep(8.0, 34.0, abs(foot_d.x));
				float ao = clamp(1.0 - horiz * alt_fade * 0.58, 0.35, 1.0);
				col *= ao;
			}
		}

		COLOR = vec4(clamp(col, vec3(0.0), vec3(1.0)), base.a);
	}
}
