@tool
class_name HandDrawnProp
extends Node2D
## Sprite2D-backed hand-drawn prop with stepped 6-FPS line-boil playback,
## optional rot_sway shader, strict background z_index presets, and
## embedded WatchingEye socket mounts for paintings/frescoes/pods.

enum LayerPreset {
	MURAL_FAR = -7,
	WALL_ART = -5,
	MID_PROP = -3,
	FLOOR_DRESSING = -2,
}

const ROT_SWAY_SHADER: Shader = preload("res://shaders/rot_sway.gdshader")
const WATCHING_EYE_SCENE: PackedScene = preload("res://scenes/environment/watching_eye.tscn")

@export var texture: Texture2D = null:
	set(value):
		texture = value
		if is_inside_tree():
			_rebuild()

@export var hframes: int = 1:
	set(value):
		hframes = maxi(1, value)
		if is_inside_tree():
			_rebuild()

@export var boil_fps: float = 6.0
@export var enable_sway: bool = false
@export var sway_amp: float = 3.2
@export var sway_speed: float = 1.0
@export var breath_amp: float = 0.025
@export var phase_offset: float = 0.0
@export var layer_preset: LayerPreset = LayerPreset.FLOOR_DRESSING:
	set(value):
		layer_preset = value
		z_index = int(layer_preset)

@export var biome_tag: StringName = &"civic"
@export var prop_scale: Vector2 = Vector2.ONE:
	set(value):
		prop_scale = value
		if is_inside_tree():
			_rebuild()

@export var anchor_bottom: bool = true:
	set(value):
		anchor_bottom = value
		if is_inside_tree():
			_rebuild()

@export var tint: Color = Color(1.0, 1.0, 1.0, 1.0):
	set(value):
		tint = value
		if _sprite != null:
			_sprite.modulate = tint

@export var eye_sockets: PackedVector2Array = PackedVector2Array()
@export var eye_scale: float = 0.34
@export var eye_seed_base: int = 1

var _sprite: Sprite2D = null
var _boil_accum: float = 0.0
var _frame_idx: int = 0


func _ready() -> void:
	z_index = int(layer_preset)
	_rebuild()


func _process(delta: float) -> void:
	if _sprite == null or hframes <= 1 or boil_fps <= 0.0:
		return
	_boil_accum += delta
	var step_dur: float = 1.0 / boil_fps
	if _boil_accum >= step_dur:
		_boil_accum = fmod(_boil_accum, step_dur)
		_frame_idx = (_frame_idx + 1) % hframes
		_sprite.frame = _frame_idx


func _rebuild() -> void:
	for child in get_children():
		if child.has_meta(&"hd_prop_part"):
			remove_child(child)
			child.queue_free()

	z_index = int(layer_preset)
	_sprite = Sprite2D.new()
	_sprite.name = &"ArtSprite"
	_sprite.texture = texture
	_sprite.hframes = hframes
	_sprite.frame = 0
	_sprite.scale = prop_scale
	_sprite.modulate = tint
	_sprite.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	if texture != null and anchor_bottom:
		var frame_h: float = float(texture.get_height()) * prop_scale.y
		_sprite.position = Vector2(0.0, -frame_h * 0.5)
	if enable_sway:
		var mat := ShaderMaterial.new()
		mat.shader = ROT_SWAY_SHADER
		mat.set_shader_parameter(&"sway_amp", sway_amp)
		mat.set_shader_parameter(&"sway_speed", sway_speed)
		mat.set_shader_parameter(&"breath_amp", breath_amp)
		mat.set_shader_parameter(&"phase_offset", phase_offset)
		mat.set_shader_parameter(&"height_ref", 140.0)
		_sprite.material = mat
	_sprite.set_meta(&"hd_prop_part", true)
	add_child(_sprite)

	# Mount WatchingEye nodes into painting/fresco/pod eye sockets (keeps z < 0)
	if not Engine.is_editor_hint():
		for i in range(eye_sockets.size()):
			var eye_inst: Node2D = WATCHING_EYE_SCENE.instantiate() as Node2D
			eye_inst.name = StringName("SocketEye%d" % i)
			eye_inst.position = Vector2(
				eye_sockets[i].x * prop_scale.x,
				eye_sockets[i].y * prop_scale.y
			) + _sprite.position
			eye_inst.scale = Vector2(eye_scale, eye_scale)
			eye_inst.z_index = 1
			eye_inst.set("eye_seed", eye_seed_base + i * 31)
			eye_inst.set_meta(&"hd_prop_part", true)
			add_child(eye_inst)
