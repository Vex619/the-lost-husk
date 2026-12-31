shader_type canvas_item;

uniform float memory_stage : hint_range(0.0, 1.0) = 0.0;
uniform float assimilation : hint_range(0.0, 1.0) = 0.0;
uniform float step_fps : hint_range(1.0, 12.0) = 6.0;
uniform vec4 stain_color : source_color = vec4(0.290, 0.125, 0.161, 1.0);
uniform vec4 cold_color : source_color = vec4(0.133, 0.188, 0.169, 1.0);

float bayer2x2(vec2 cell) {
	int x = int(mod(floor(cell.x), 2.0));
	int y = int(mod(floor(cell.y), 2.0));
	int idx = y * 2 + x;
	if (idx == 0) return 0.0 / 4.0;
	if (idx == 1) return 2.0 / 4.0;
	if (idx == 2) return 3.0 / 4.0;
	return 1.0 / 4.0;
}

void fragment() {
	float stage = clamp(memory_stage, 0.0, 1.0);
	if (stage <= 0.01) {
		COLOR = vec4(0.0);
	} else {
		vec4 src = texture(TEXTURE, UV);
		float safe_t = floor(mod(TIME, 3600.0) * step_fps) / step_fps;
		float pulse = 0.90 + 0.10 * sin(safe_t * 2.1 + UV.y * 6.0);
		vec2 cell = floor(UV * vec2(246.0, 246.0));
		float b = bayer2x2(cell);
		float mask = step(b * 0.85, stage * pulse);
		vec3 tint = mix(cold_color.rgb, stain_color.rgb, clamp(assimilation, 0.0, 1.0));
		vec3 rgb = mix(src.rgb, tint, 0.52);
		float alpha = src.a * mask * clamp(stage * 0.92, 0.0, 0.92);
		COLOR = vec4(rgb, alpha);
	}
}
