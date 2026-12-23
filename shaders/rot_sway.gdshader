shader_type canvas_item;

uniform float sway_amp : hint_range(0.0, 24.0) = 4.0;
uniform float sway_speed : hint_range(0.0, 6.0) = 1.1;
uniform float breath_amp : hint_range(0.0, 0.25) = 0.03;
uniform float phase_offset : hint_range(0.0, 62.83) = 0.0;
uniform float height_ref : hint_range(16.0, 512.0) = 110.0;
uniform float step_fps : hint_range(0.0, 24.0) = 6.0;
uniform float snap_px : hint_range(1.0, 8.0) = 2.0;

void vertex() {
	float flex = clamp(abs(VERTEX.y) / max(height_ref, 1.0), 0.0, 1.6);
	float q_time = step_fps > 0.0 ? floor(TIME * step_fps) / step_fps : TIME;
	float t = q_time * sway_speed + phase_offset;
	float sway = sin(t + VERTEX.y * 0.015) * sway_amp * flex * flex;
	float breath = sin(t * 0.72 + 1.1) * breath_amp * flex;
	vec2 disp = vec2(sway + VERTEX.x * breath, VERTEX.y * (breath * 0.65));
	float s_px = max(snap_px, 1.0);
	VERTEX += floor(disp / s_px + 0.5) * s_px;
}
