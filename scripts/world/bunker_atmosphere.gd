class_name BunkerAtmosphere
extends Node2D
## Renders breathing diagonal ceiling light shafts, dithered volumetric floor fog,
## and registers room wet-floor shimmer with LevelController.

const FOG_SHADER: Shader = preload("res://shaders/dither_fog.gdshader")

@export var room_size: Vector2 = Vector2(1440.0, 800.0)
@export var shaft_x_positions: PackedFloat32Array = PackedFloat32Array([320.0, 760.0, 1140.0])
@export var shaft_top_width: float = 95.0
@export var shaft_bottom_width: float = 210.0
@export var shaft_tilt: float = 110.0
@export var shaft_color: Color = Color(0.55, 0.72, 0.65, 0.075)
@export var fog_alpha: float = 0.40
@export var fog_color: Color = Color(0.32, 0.42, 0.39, 1.0)
@export var fog_pixel_size: float = 3.0
@export var fog_bayer_mode: int = 4
@export var fog_step_fps: float = 6.0
@export var fog_light_points: PackedVector2Array = PackedVector2Array()
@export var wet_floor_world_y: float = -1.0
@export var wet_strength: float = 0.0

var _time: float = 0.0
var _fog_rect: ColorRect = null


func _ready() -> void:
	var add_mat := CanvasItemMaterial.new()
	add_mat.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD
	material = add_mat

	_fog_rect = ColorRect.new()
	_fog_rect.name = &"FogOverlay"
	_fog_rect.position = Vector2.ZERO
	_fog_rect.size = room_size
	_fog_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE

	var fog_mat := ShaderMaterial.new()
	fog_mat.shader = FOG_SHADER
	fog_mat.set_shader_parameter(&"fog_alpha", fog_alpha)
	fog_mat.set_shader_parameter(&"fog_color", fog_color)
	fog_mat.set_shader_parameter(&"pixel_size", fog_pixel_size)
	fog_mat.set_shader_parameter(&"bayer_mode", fog_bayer_mode)
	fog_mat.set_shader_parameter(&"step_fps", fog_step_fps)
	fog_mat.set_shader_parameter(&"rect_size", room_size)
	_upload_fog_lights(fog_mat)
	_fog_rect.material = fog_mat
	add_child(_fog_rect)

	var parent_node: Node = get_parent()
	if wet_floor_world_y > 0.0 and parent_node is LevelController:
		(parent_node as LevelController).set_wet_floor(wet_floor_world_y, wet_strength)


func _process(delta: float) -> void:
	_time += delta
	queue_redraw()


func _draw() -> void:
	for i in range(shaft_x_positions.size()):
		var x0: float = shaft_x_positions[i]
		var breath: float = 0.65 + 0.35 * sin(_time * (0.7 + 0.17 * float(i)) + float(i) * 1.9)
		var col := Color(shaft_color.r, shaft_color.g, shaft_color.b, shaft_color.a * breath)
		var top_half: float = shaft_top_width * 0.5
		var bot_half: float = shaft_bottom_width * 0.5
		var pts := PackedVector2Array([
			Vector2(x0 - top_half, 0.0),
			Vector2(x0 + top_half, 0.0),
			Vector2(x0 + shaft_tilt + bot_half, room_size.y),
			Vector2(x0 + shaft_tilt - bot_half, room_size.y),
		])
		draw_colored_polygon(pts, col)


func _upload_fog_lights(fog_mat: ShaderMaterial) -> void:
	var points: PackedVector2Array = fog_light_points
	if points.is_empty():
		var fallback := PackedVector2Array()
		for x0 in shaft_x_positions:
			fallback.append(Vector2(x0 + shaft_tilt * 0.85, room_size.y * 0.85))
		points = fallback

	var names: Array[StringName] = [&"light0", &"light1", &"light2", &"light3"]
	for i in range(4):
		if i < points.size():
			var p: Vector2 = points[i]
			var ux: float = clampf(p.x / maxf(room_size.x, 1.0), 0.0, 1.0)
			var uy: float = clampf(p.y / maxf(room_size.y, 1.0), 0.0, 1.0)
			fog_mat.set_shader_parameter(names[i], Vector4(ux, uy, 0.36, 0.85))
		else:
			fog_mat.set_shader_parameter(names[i], Vector4(0.5, 0.5, 0.0, 0.0))
