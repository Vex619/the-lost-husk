shader_type canvas_item;
render_mode unshaded;
// Pillar 1B — 1-Quad Depth-Parallax Recessed Architectural Chambers (2D Interior Mapping).
// Renders subtle, camera-parallaxed vaulted recesses, deep dungeon chambers, and rare dim
// observation slits behind PixelBackdrop architecture on a single quad (zero Blender, zero meshes).
// Uses inward ray bias (+ rd * 1e-3) and sign-preserving epsilon guard from Recipe 1B.

global uniform vec4 husk_camera_world;  // xy = cam center, zw = room_size
global uniform vec4 husk_lantern_world; // xy = lantern world pos, z = radius, w = energy
global uniform vec4 husk_lantern_color; // rgb = color, a = xdim collapse
global uniform vec4 husk_flash_world;   // xy = flash pos, z = radius, w = intensity
global uniform vec4 husk_flash_color;   // rgb = flash color, a = wetness

uniform vec2 rect_size = vec2(1440.0, 800.0);
uniform vec2 cell_grid = vec2(6.0, 3.0);
uniform float parallax_depth : hint_range(0.05, 0.6) = 0.24;
uniform float lit_probability : hint_range(0.0, 0.6) = 0.22;
uniform float layer_alpha : hint_range(0.0, 0.55) = 0.22;
uniform float pixel_size : hint_range(1.0, 6.0) = 2.0;
uniform vec4 recess_wall_color : source_color = vec4(0.11, 0.05, 0.075, 1.0);
uniform vec4 slit_warm_color : source_color = vec4(0.29, 0.13, 0.16, 1.0);   // #4A2029 oxblood
uniform vec4 slit_cold_color : source_color = vec4(0.196, 0.259, 0.231, 1.0); // #32423B verdigris

varying vec2 v_world_pos;

float hash31(vec3 p) {
	p = fract(p * 0.1031);
	p += dot(p, p.yzx + 33.33);
	return fract((p.x + p.y) * p.z);
}

void vertex() {
	v_world_pos = (MODEL_MATRIX * vec4(VERTEX, 0.0, 1.0)).xy;
}

void fragment() {
	vec2 safe_rect = max(rect_size, vec2(64.0));
	float px = max(pixel_size, 1.0);
	vec2 cell = floor(UV * safe_rect / px);
	vec2 q_world = (cell + 0.5) * px;
	vec2 q_uv = clamp(q_world / safe_rect, vec2(0.0), vec2(1.0));

	// Keep upper crushing lintel and lower floor apron pitch-dark (Visual Bible 02)
	float vertical_band = smoothstep(0.10, 0.22, q_uv.y) * smoothstep(0.92, 0.78, q_uv.y);
	if (vertical_band <= 0.01 || layer_alpha <= 0.001) {
		COLOR = vec4(0.0);
	} else {
		// 2D camera-relative view ray for exact unit-cell ray-box intersection
		vec2 cam_delta = (q_world - husk_camera_world.xy) / max(safe_rect.y, 1.0);
		vec3 rd = normalize(vec3(cam_delta * parallax_depth * 2.2, 1.0));

		// Inward ray bias prevents floor() boundary Z-flicker (Recipe 1B)
		vec3 pos = vec3(q_uv * cell_grid, 0.0) + rd * 1e-3;
		vec3 room_id = floor(pos);
		vec3 local = fract(pos);

		// Arched/grated aperture mask per bay so interior only peeks through recessed bays
		vec2 luv = local.xy;
		vec2 frame_d = min(luv, 1.0 - luv);
		float is_frame = step(min(frame_d.x, frame_d.y), 0.14);
		float arch_top = step(0.18 + 0.18 * (2.0 * luv.x - 1.0) * (2.0 * luv.x - 1.0), luv.y);
		float mullion = step(abs(fract(luv.x * 3.0) - 0.5), 0.055);
		float open_mask = (1.0 - is_frame) * arch_top * (1.0 - mullion * 0.65);

		if (open_mask <= 0.05) {
			COLOR = vec4(0.0);
		} else {
			// Sign-preserving epsilon guard for exact ray-box intersection
			vec3 safe_rd = rd + mix(vec3(-1e-5), vec3(1e-5), step(vec3(0.0), rd));
			vec3 inv_rd = 1.0 / safe_rd;
			vec3 box_bound = step(vec3(0.0), rd);
			vec3 t_axes = (box_bound - local) * inv_rd;
			float t_hit = min(min(t_axes.x, t_axes.y), t_axes.z);

			vec3 hit = local + rd * t_hit;
			float depth_shade = clamp(1.0 - t_hit * 0.58, 0.14, 1.0);
			float surface_tone = mix(0.45, 1.0, smoothstep(0.08, 0.92, 1.0 - hit.y));

			float seed = hash31(vec3(room_id.xy, 3.7));
			float is_lit = step(1.0 - lit_probability, seed);
			float flicker = 0.88 + 0.12 * sin(floor(mod(TIME, 3600.0) * 6.0) / 6.0 * (1.5 + seed * 1.8) + seed * 19.0);
			vec3 slit_col = mix(slit_cold_color.rgb, slit_warm_color.rgb, step(0.55, fract(seed * 17.3)));

			// Recessed vaulted depth ribs & soft arched atmospheric glow (no rectangular floating stickers)
			float vault_ribs = smoothstep(0.06, 0.0, abs(fract(hit.x * 2.0) - 0.5)) * 0.45;
			float deep_glow = exp(-length((hit.xy - vec2(0.5, 0.42)) * vec2(1.8, 2.2)) * 3.2) * is_lit;
			vec3 col = recess_wall_color.rgb * surface_tone * depth_shade * (0.85 + 0.35 * vault_ribs);
			col += slit_col * deep_glow * (0.38 + 0.20 * flicker) * depth_shade;

			// Subtle bounce from lightning/combat flashes into deep recesses
			if (husk_flash_world.w > 0.01 && husk_flash_world.z > 1.0) {
				float fd = length(husk_flash_world.xy - q_world);
				float fu = clamp(1.0 - fd / max(husk_flash_world.z, 32.0), 0.0, 1.0);
				col += husk_flash_color.rgb * (fu * fu) * husk_flash_world.w * 0.20 * depth_shade;
			}

			// Quiet lantern rim spill into near vaulted bays
			float xdim = clamp(husk_lantern_color.a, 0.0, 1.0);
			if (husk_lantern_world.w > 0.01 && husk_lantern_world.z > 1.0) {
				float ld = length(husk_lantern_world.xy - q_world);
				float lu = clamp(1.0 - ld / max(husk_lantern_world.z * 1.15, 32.0), 0.0, 1.0);
				col += husk_lantern_color.rgb * (lu * lu) * husk_lantern_world.w * 0.09 * (1.0 - xdim * 0.85);
			}

			float soft_arch = smoothstep(0.12, 0.28, min(frame_d.x, frame_d.y));
			float out_a = open_mask * soft_arch * vertical_band * layer_alpha * (0.58 + 0.42 * deep_glow);
			COLOR = vec4(clamp(col, vec3(0.0), vec3(0.58)), clamp(out_a, 0.0, 0.42));
		}
	}
}
