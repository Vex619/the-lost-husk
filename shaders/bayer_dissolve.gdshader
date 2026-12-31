shader_type canvas_item;

uniform float progress : hint_range(0.0, 1.0) = 0.0;
uniform float edge_width : hint_range(0.01, 0.4) = 0.14;
uniform vec4 burn_color : source_color = vec4(0.106, 0.478, 0.294, 1.0);
uniform vec4 hot_color : source_color = vec4(0.227, 1.0, 0.612, 1.0);
uniform float pixel_scale : hint_range(0.5, 8.0) = 1.04;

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

float hash21(vec2 p) {
	p = fract(p * vec2(127.1, 311.7));
	p += dot(p, p + 34.5);
	return fract(p.x * p.y);
}

void fragment() {
	vec4 base = texture(TEXTURE, UV) * COLOR;
	if (base.a <= 0.001) {
		discard;
	}
	if (progress <= 0.0001) {
		COLOR = base;
	} else {
		vec2 cell = floor(FRAGCOORD.xy / max(pixel_scale, 1.0));
		float thresh = mix(bayer4x4(cell), hash21(floor(cell * 0.5)), 0.35);
		float cutoff = progress * (1.0 + edge_width);
		if (thresh < cutoff - edge_width) {
			discard;
		}
		float edge_t = clamp((cutoff - thresh) / max(edge_width, 0.001), 0.0, 1.0);
		vec3 edge_col = mix(burn_color.rgb, hot_color.rgb, smoothstep(0.35, 0.95, edge_t));
		COLOR = vec4(mix(base.rgb, edge_col, smoothstep(0.0, 0.65, edge_t)), base.a);
	}
}
