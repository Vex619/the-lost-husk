shader_type canvas_item;

uniform float hit_flash : hint_range(0.0, 1.0) = 0.0;
uniform vec4 flash_color : source_color = vec4(0.847, 0.894, 0.871, 1.0);
uniform vec4 rim_color : source_color = vec4(0.220, 0.961, 1.0, 1.0);
uniform float rim_strength : hint_range(0.0, 1.0) = 0.0;
uniform float stagger_desat : hint_range(0.0, 1.0) = 0.0;

void fragment() {
	vec4 tex = texture(TEXTURE, UV);
	// In Godot 4 canvas_item shaders, COLOR is already texture(TEXTURE, UV) * vertex_color/modulate.
	vec3 rgb = COLOR.rgb;
	float alpha = COLOR.a;

	if (rim_strength > 0.01 && tex.a > 0.1) {
		vec2 px = TEXTURE_PIXEL_SIZE;
		float a_l = texture(TEXTURE, UV + vec2(-px.x, 0.0)).a;
		float a_r = texture(TEXTURE, UV + vec2(px.x, 0.0)).a;
		float a_u = texture(TEXTURE, UV + vec2(0.0, -px.y)).a;
		float a_d = texture(TEXTURE, UV + vec2(0.0, px.y)).a;
		float min_neighbor = min(min(a_l, a_r), min(a_u, a_d));
		float edge_mask = 1.0 - step(0.1, min_neighbor);
		rgb = mix(rgb, rim_color.rgb, edge_mask * clamp(rim_strength, 0.0, 1.0));
	}

	if (stagger_desat > 0.001) {
		float luma = dot(rgb, vec3(0.299, 0.587, 0.114));
		vec3 cold_ash = vec3(luma * 0.82, luma * 0.89, luma * 0.94);
		rgb = mix(rgb, cold_ash, clamp(stagger_desat, 0.0, 1.0));
	}

	if (hit_flash > 0.001) {
		rgb = mix(rgb, flash_color.rgb, clamp(hit_flash, 0.0, 1.0));
	}

	COLOR = vec4(rgb, alpha);
}
