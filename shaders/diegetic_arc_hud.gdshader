shader_type canvas_item;
// Pillar 6 — Diegetic SDF Arc HUD (adapted from Recipe 6 for world-anchored 2D cues).
// Crisp anti-aliased radial arc with zero-fill guard and subtle dark scrim (alpha <= 0.42).

uniform float fill_ratio : hint_range(0.0, 1.0) = 0.0;
uniform float inner_radius : hint_range(0.1, 0.48) = 0.34;
uniform float outer_radius : hint_range(0.15, 0.50) = 0.43;
uniform float arc_alpha : hint_range(0.0, 1.0) = 1.0;
uniform vec4 fill_color : source_color = vec4(0.220, 0.961, 1.0, 0.95);
uniform vec4 scrim_color : source_color = vec4(0.016, 0.012, 0.020, 0.42);
uniform vec4 tip_color : source_color = vec4(0.847, 0.894, 0.871, 1.0);

void fragment() {
	vec2 p = UV * 2.0 - 1.0;
	float r = length(p);
	float aa = 0.018;
	float ring = smoothstep(inner_radius - aa, inner_radius + aa, r)
	           * (1.0 - smoothstep(outer_radius - aa, outer_radius + aa, r));

	// Clockwise angle normalized [0..1] starting at 12 o'clock (-Y in canvas space)
	float angle = fract(atan(p.x, -p.y) / TAU);
	float ratio = clamp(fill_ratio, 0.0, 1.0);
	float filled = (1.0 - smoothstep(ratio - 0.008, ratio + 0.008, angle)) * step(0.001, ratio);
	float tip = exp(-pow((angle - ratio) / 0.025, 2.0)) * step(0.015, ratio) * step(ratio, 0.995);

	vec4 col = mix(scrim_color, fill_color, filled);
	col.rgb = mix(col.rgb, tip_color.rgb, tip * 0.72);
	COLOR = vec4(col.rgb, col.a * ring * clamp(arc_alpha, 0.0, 1.0));
}
