shader_type canvas_item;

uniform vec4 fog_color : source_color = vec4(0.32, 0.42, 0.39, 1.0);
uniform float fog_alpha : hint_range(0.0, 1.0) = 0.42;
uniform float pixel_size : hint_range(1.0, 8.0) = 3.0;
uniform float step_fps : hint_range(0.0, 24.0) = 6.0;
uniform int bayer_mode : hint_range(2, 4) = 4;
uniform vec2 rect_size = vec2(1440.0, 800.0);
uniform vec4 light0 = vec4(0.25, 0.80, 0.35, 0.80);
uniform vec4 light1 = vec4(0.55, 0.80, 0.35, 0.80);
uniform vec4 light2 = vec4(0.80, 0.80, 0.30, 0.60);
uniform vec4 light3 = vec4(0.50, 0.80, 0.00, 0.00);

float hash21(vec2 p) {
	p = fract(p * vec2(127.1, 311.7));
	p += dot(p, p + 34.12);
	return fract(p.x * p.y);
}

float value_noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	float a = hash21(i);
	float b = hash21(i + vec2(1.0, 0.0));
	float c = hash21(i + vec2(0.0, 1.0));
	float d = hash21(i + vec2(1.0, 1.0));
	return mix(mix(a, b, u.x), mix(c, d, u.x), u.y);
}

float fbm2(vec2 p) {
	float v = 0.5 * value_noise(p);
	v += 0.3 * value_noise(p * 2.03 + vec2(11.3, 7.1));
	v += 0.2 * value_noise(p * 4.07 + vec2(3.7, 19.2));
	return v;
}

float bayer2(vec2 cell) {
	int x = int(mod(cell.x, 2.0));
	int y = int(mod(cell.y, 2.0));
	int idx = x + y * 2;
	if (idx == 0) return 0.0 / 4.0;
	if (idx == 1) return 2.0 / 4.0;
	if (idx == 2) return 3.0 / 4.0;
	return 1.0 / 4.0;
}

float bayer4(vec2 cell) {
	int x = int(mod(cell.x, 4.0));
	int y = int(mod(cell.y, 4.0));
	int idx = x + y * 4;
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

float eval_light(vec4 lgt, vec2 uv, float aspect) {
	if (lgt.w <= 0.001 || lgt.z <= 0.001) {
		return 0.0;
	}
	vec2 d = uv - lgt.xy;
	d.x *= aspect;
	float dist = length(d);
	return clamp(1.0 - dist / lgt.z, 0.0, 1.0) * lgt.w;
}

void fragment() {
	vec2 safe_rect = max(rect_size, vec2(16.0));
	vec2 cell = floor(UV * safe_rect / max(pixel_size, 1.0));
	vec2 q_uv = (cell * max(pixel_size, 1.0)) / safe_rect;
	vec2 world_px = q_uv * safe_rect;

	float q_time = step_fps > 0.0 ? floor(TIME * step_fps) / step_fps : TIME;
	float n1 = fbm2(world_px / 560.0 + vec2(q_time * 12.0 / 560.0, 0.0));
	float n2 = fbm2(world_px / 380.0 - vec2(q_time * 13.0 / 380.0, q_time * 2.0 / 380.0));
	float density = clamp((n1 * 0.55 + n2 * 0.45) * smoothstep(0.20, 0.95, q_uv.y), 0.0, 1.0);

	float aspect = safe_rect.x / safe_rect.y;
	float lit = 0.10;
	lit += eval_light(light0, q_uv, aspect);
	lit += eval_light(light1, q_uv, aspect);
	lit += eval_light(light2, q_uv, aspect);
	lit += eval_light(light3, q_uv, aspect);
	lit = clamp(lit, 0.10, 1.4);

	float raw_val = clamp(density * lit, 0.0, 1.0);
	float dither = bayer_mode <= 2 ? bayer2(cell) : bayer4(cell);
	float level = floor(raw_val * 14.0 + dither) / 14.0;
	float out_alpha = clamp(level * fog_alpha, 0.0, 0.75);

	COLOR = vec4(fog_color.rgb, out_alpha);
}
