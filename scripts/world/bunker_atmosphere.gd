class_name BunkerAtmosphere
extends Node2D
## Biome-aware driver for the single-pass closed-form volumetric fog & god-rays
## shader, live LanternLight scattering, dynamic flash pulses, and wet-floor shimmer.

const FOG_SHADER: Shader = preload("res://shaders/dither_fog.gdshader")
const LIGHT_PARAMS: Array[StringName] = [&"light0", &"light1", &"light2", &"light3"]
const DEFAULT_PLAYER_LIGHT_COLOR: Color = Color(0.22, 0.96, 1.0, 1.0)
const DEFAULT_FLASH_COLOR: Color = Color(0.85, 0.94, 0.92, 1.0)
const REDUCED_FLASH_CAP: float = 0.38
const PLAYER_LIGHT_BASE_RADIUS_PX: float = 230.0
const PLAYER_LIGHT_FALLBACK_OFFSET: Vector2 = Vector2(0.0, -40.0)
const PIXEL_DENSITY_LINEAR: float = 1.9235384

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
var _biome_theme: StringName = &"oxblood_cistern"
var _fog_rect: ColorRect = null
var _fog_mat: ShaderMaterial = null
var _player_ref: Node2D = null
var _player_fsm: PlayerFSM = null
var _lantern_ref: PointLight2D = null
var _game_state: Node = null
var _player_light_active: bool = true
var _ambient_lightning: PixelLightning = null

var _flash_world_pos: Vector2 = Vector2.ZERO
var _flash_intensity: float = 0.0
var _flash_radius_px: float = 420.0
var _flash_color: Color = DEFAULT_FLASH_COLOR
var _flash_decay: float = 7.5


func _ready() -> void:
	_game_state = get_node_or_null("/root/GameState")
	var parent_node: Node = get_parent()
	_resolve_biome_theme(parent_node)
	_cache_player_refs(parent_node)

	_fog_rect = ColorRect.new()
	_fog_rect.name = &"FogOverlay"
	_fog_rect.position = Vector2.ZERO
	_fog_rect.size = room_size
	_fog_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE

	_fog_mat = ShaderMaterial.new()
	_fog_mat.shader = FOG_SHADER
	_fog_mat.set_shader_parameter(&"fog_alpha", fog_alpha)
	_fog_mat.set_shader_parameter(&"fog_color", fog_color)
	_fog_mat.set_shader_parameter(&"pixel_size", maxf(1.0, fog_pixel_size / PIXEL_DENSITY_LINEAR))
	_fog_mat.set_shader_parameter(&"bayer_mode", fog_bayer_mode)
	_fog_mat.set_shader_parameter(&"step_fps", fog_step_fps)
	_fog_mat.set_shader_parameter(&"rect_size", room_size)
	_upload_fog_lights(_fog_mat)
	_apply_biome_profile(_fog_mat)
	_upload_player_light()
	_upload_flash_light()

	_fog_rect.material = _fog_mat
	add_child(_fog_rect)

	var resolved_room_id: StringName = _resolve_room_id(parent_node)
	_ambient_lightning = PixelLightning.new()
	_ambient_lightning.name = &"AmbientLightning"
	_ambient_lightning.setup_biome(_biome_theme, room_size, resolved_room_id, self)
	add_child(_ambient_lightning)

	if wet_floor_world_y > 0.0 and parent_node is LevelController:
		(parent_node as LevelController).set_wet_floor(wet_floor_world_y, wet_strength)


func _process(delta: float) -> void:
	if _fog_mat == null:
		return
	var dt: float = maxf(delta, 0.0)
	_time += dt
	_upload_player_light()
	if _flash_intensity > 0.0:
		_flash_intensity *= exp(-_flash_decay * dt)
		if _is_reduce_flashing():
			_flash_intensity = minf(_flash_intensity, REDUCED_FLASH_CAP)
		if _flash_intensity < 0.002:
			_flash_intensity = 0.0
		_upload_flash_light()


func inject_flash_light(
	world_pos: Vector2,
	intensity: float = 0.85,
	radius_px: float = 420.0,
	col: Color = Color(0.85, 0.94, 0.92, 1.0),
	decay_rate: float = 7.5
) -> void:
	var capped: float = clampf(intensity, 0.0, 2.0)
	if _is_reduce_flashing():
		capped = minf(capped, REDUCED_FLASH_CAP)
	if capped <= 0.001:
		return
	_flash_world_pos = world_pos
	_flash_radius_px = maxf(radius_px, 16.0)
	_flash_color = col
	_flash_decay = maxf(decay_rate, 0.1)
	_flash_intensity = maxf(_flash_intensity, capped)
	if _is_reduce_flashing():
		_flash_intensity = minf(_flash_intensity, REDUCED_FLASH_CAP)
	_upload_flash_light()


func get_biome_theme() -> StringName:
	return _biome_theme


func get_active_flash_intensity() -> float:
	if _is_reduce_flashing():
		return minf(_flash_intensity, REDUCED_FLASH_CAP)
	return _flash_intensity


func get_active_flash_world_pos() -> Vector2:
	return _flash_world_pos


func trigger_ambient_lightning_now() -> bool:
	if _ambient_lightning == null or not is_instance_valid(_ambient_lightning):
		return false
	return _ambient_lightning.trigger_strike_now()


func _resolve_room_id(parent_node: Node) -> StringName:
	if parent_node == null:
		return &""
	var raw_id: Variant = parent_node.get(&"room_id")
	if raw_id is StringName and not (raw_id as StringName).is_empty():
		return raw_id as StringName
	if raw_id is String and not (raw_id as String).is_empty():
		return StringName(raw_id as String)
	return &""


func _resolve_biome_theme(parent_node: Node) -> void:
	if parent_node == null:
		return
	var backdrop: Node = parent_node.get_node_or_null("PixelBackdrop")
	if backdrop == null:
		return
	var raw_theme: Variant = backdrop.get(&"theme")
	if raw_theme is StringName and not (raw_theme as StringName).is_empty():
		_biome_theme = raw_theme as StringName
	elif raw_theme is String and not (raw_theme as String).is_empty():
		_biome_theme = StringName(raw_theme as String)


func _cache_player_refs(parent_node: Node) -> void:
	if parent_node == null:
		return
	if parent_node is LevelController:
		_player_ref = (parent_node as LevelController).player
	if _player_ref == null:
		_player_ref = parent_node.get_node_or_null("Player") as Node2D
	if _player_ref != null:
		if _player_ref is PlayerFSM:
			_player_fsm = _player_ref as PlayerFSM
			_lantern_ref = _player_fsm.lantern_light
		if _lantern_ref == null:
			_lantern_ref = _player_ref.get_node_or_null("LanternLight") as PointLight2D


func _upload_fog_lights(fog_mat: ShaderMaterial) -> void:
	var points: PackedVector2Array = fog_light_points
	if points.is_empty():
		var fallback := PackedVector2Array()
		for x0 in shaft_x_positions:
			fallback.append(Vector2(x0 + shaft_tilt * 0.85, room_size.y * 0.85))
		points = fallback

	var safe_w: float = maxf(room_size.x, 1.0)
	var safe_h: float = maxf(room_size.y, 1.0)
	for i in range(4):
		if i < points.size():
			var p: Vector2 = points[i]
			var ux: float = clampf(p.x / safe_w, 0.0, 1.0)
			var uy: float = clampf(p.y / safe_h, 0.0, 1.0)
			fog_mat.set_shader_parameter(LIGHT_PARAMS[i], Vector4(ux, uy, 0.36, 0.85))
		else:
			fog_mat.set_shader_parameter(LIGHT_PARAMS[i], Vector4(0.5, 0.5, 0.0, 0.0))


func _apply_biome_profile(fog_mat: ShaderMaterial) -> void:
	var scatter_col: Color = Color("#2C9B84")
	var shaft_tint: Color = Color("#5C8E82")
	var physics: Vector4 = Vector4(1.35, 3.0, 0.72, -0.25)
	var wind: Vector2 = Vector2(12.0, -2.0)
	var sparkle: float = 0.26
	var ign: float = 0.24

	match _biome_theme:
		&"oxblood_cistern":
			scatter_col = Color("#2C9B84")
			shaft_tint = Color("#5C8E82")
			physics = Vector4(1.35, 3.0, 0.72, -0.25)
			wind = Vector2(12.0, -2.0)
			sparkle = 0.26
			ign = 0.24
		&"oxblood_lab":
			scatter_col = Color("#38C8B4")
			shaft_tint = Color("#6CAFA6")
			physics = Vector4(1.45, 2.8, 0.74, -0.22)
			wind = Vector2(9.0, -1.5)
			sparkle = 0.22
			ign = 0.22
		&"oxblood_prison":
			scatter_col = Color("#327A6C")
			shaft_tint = Color("#4E7A74")
			physics = Vector4(1.60, 2.7, 0.70, -0.28)
			wind = Vector2(14.0, -2.0)
			sparkle = 0.28
			ign = 0.26
		&"oxblood_burrow":
			scatter_col = Color("#3D8C5E")
			shaft_tint = Color("#568262")
			physics = Vector4(1.75, 3.6, 0.68, -0.30)
			wind = Vector2(10.0, -3.5)
			sparkle = 0.34
			ign = 0.28
		&"lake_water":
			scatter_col = Color("#38D8E6")
			shaft_tint = Color("#64BDC6")
			physics = Vector4(1.55, 3.2, 0.76, -0.22)
			wind = Vector2(16.0, -2.5)
			sparkle = 0.26
			ign = 0.24
		&"forest_earth":
			scatter_col = Color("#44B878")
			shaft_tint = Color("#60A87A")
			physics = Vector4(1.50, 2.6, 0.72, -0.26)
			wind = Vector2(18.0, -4.5)
			sparkle = 0.38
			ign = 0.26
		&"ice_glacier":
			scatter_col = Color("#8CD4E8")
			shaft_tint = Color("#9ECEDB")
			physics = Vector4(1.40, 2.5, 0.78, -0.20)
			wind = Vector2(26.0, 2.0)
			sparkle = 0.58
			ign = 0.20
		&"blood_moon_sky":
			scatter_col = Color("#C9464E")
			shaft_tint = Color("#B86066")
			physics = Vector4(1.35, 2.9, 0.74, -0.24)
			wind = Vector2(-28.0, -2.0)
			sparkle = 0.30
			ign = 0.24
		_:
			pass

	var safe_w: float = maxf(room_size.x, 1.0)
	var mapped_alpha: float = 0.0
	if not shaft_x_positions.is_empty() and shaft_color.a > 0.001:
		mapped_alpha = clampf(shaft_color.a * 7.8, 0.24, 0.46)
	var base_rgb := Color(shaft_color.r, shaft_color.g, shaft_color.b, 1.0)
	var lift_t: float = clampf((0.48 - base_rgb.get_luminance()) / 0.34, 0.30, 0.78)
	var lifted: Color = base_rgb.lerp(shaft_tint, lift_t)
	var final_shaft_col := Color(lifted.r, lifted.g, lifted.b, mapped_alpha)

	var sx0: float = clampf(shaft_x_positions[0] / safe_w, 0.0, 1.0) if shaft_x_positions.size() > 0 else -1.0
	var sx1: float = clampf(shaft_x_positions[1] / safe_w, 0.0, 1.0) if shaft_x_positions.size() > 1 else -1.0
	var sx2: float = clampf(shaft_x_positions[2] / safe_w, 0.0, 1.0) if shaft_x_positions.size() > 2 else -1.0
	var sx3: float = clampf(shaft_x_positions[3] / safe_w, 0.0, 1.0) if shaft_x_positions.size() > 3 else -1.0

	fog_mat.set_shader_parameter(&"scatter_color", scatter_col)
	fog_mat.set_shader_parameter(&"shaft_color", final_shaft_col)
	fog_mat.set_shader_parameter(&"shaft_xs", Vector4(sx0, sx1, sx2, sx3))
	fog_mat.set_shader_parameter(
		&"shaft_geom",
		Vector4(shaft_top_width / safe_w, shaft_bottom_width / safe_w, shaft_tilt / safe_w, clampf(sparkle * 1.25, 0.24, 0.72))
	)
	fog_mat.set_shader_parameter(&"fog_physics", physics)
	fog_mat.set_shader_parameter(&"wind_vel", wind)
	fog_mat.set_shader_parameter(&"ign_blend", maxf(ign, 0.62))


func _upload_player_light() -> void:
	if _fog_mat == null:
		return
	if _player_ref == null or not is_instance_valid(_player_ref):
		if _player_light_active:
			_player_light_active = false
			_fog_mat.set_shader_parameter(&"player_light", Vector4(0.5, 0.5, 0.0, 0.0))
			_fog_mat.set_shader_parameter(&"player_light_color", DEFAULT_PLAYER_LIGHT_COLOR)
		return

	var light_pos: Vector2 = _player_ref.global_position + PLAYER_LIGHT_FALLBACK_OFFSET
	var lantern_energy: float = 0.85
	var lantern_col: Color = DEFAULT_PLAYER_LIGHT_COLOR
	if _lantern_ref != null and is_instance_valid(_lantern_ref):
		light_pos = _lantern_ref.global_position
		lantern_energy = maxf(0.0, _lantern_ref.energy) if (_lantern_ref.visible and _lantern_ref.enabled) else 0.0
		lantern_col = _lantern_ref.color

	var sanity_ratio: float = _player_fsm.get_sanity_ratio() if _player_fsm != null else 1.0
	var pulse: float = 1.0 + 0.045 * sin(_time * 2.6)
	var energy_norm: float = clampf(lantern_energy, 0.0, 2.0)
	var sanity_scale: float = lerpf(0.55, 1.05, sanity_ratio)
	var radius_px: float = PLAYER_LIGHT_BASE_RADIUS_PX * lerpf(0.72, 1.15, minf(energy_norm, 1.5) / 1.5) * sanity_scale * pulse
	var eff_energy: float = clampf(energy_norm * lerpf(0.50, 1.0, sanity_ratio) * 0.95 * pulse, 0.0, 1.6)
	if lantern_energy <= 0.001:
		radius_px = 0.0
		eff_energy = 0.0

	var safe_w: float = maxf(room_size.x, 1.0)
	var safe_h: float = maxf(room_size.y, 1.0)
	var local_pos: Vector2 = light_pos - global_position
	_player_light_active = true
	_fog_mat.set_shader_parameter(
		&"player_light",
		Vector4(local_pos.x / safe_w, local_pos.y / safe_h, radius_px / safe_h, eff_energy)
	)
	_fog_mat.set_shader_parameter(&"player_light_color", lantern_col)


func _upload_flash_light() -> void:
	if _fog_mat == null:
		return
	var safe_w: float = maxf(room_size.x, 1.0)
	var safe_h: float = maxf(room_size.y, 1.0)
	var eff_intensity: float = get_active_flash_intensity()
	if eff_intensity <= 0.001:
		_fog_mat.set_shader_parameter(&"flash_light", Vector4(0.5, 0.25, _flash_radius_px / safe_h, 0.0))
	else:
		var local_pos: Vector2 = _flash_world_pos - global_position
		_fog_mat.set_shader_parameter(
			&"flash_light",
			Vector4(local_pos.x / safe_w, local_pos.y / safe_h, _flash_radius_px / safe_h, eff_intensity)
		)
	_fog_mat.set_shader_parameter(&"flash_light_color", _flash_color)


func _is_reduce_flashing() -> bool:
	if _game_state == null:
		_game_state = get_node_or_null("/root/GameState")
	if _game_state == null:
		return false
	return bool(_game_state.get(&"reduce_flashing"))
