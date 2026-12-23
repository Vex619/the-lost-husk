class_name LevelController
extends Node2D
## Coordinates environment sanity darkness shader, shockwave rings,
## chromatic aberration kicks, flash, hitstop, and pixel-snapped camera shake.

const BASE_ABERRATION: float = 0.004
const MAX_RINGS: int = 4
const TRAUMA_DECAY_PER_SEC: float = 2.4
const KICK_DECAY_PER_SEC: float = 18.0
const MAX_TRAUMA_OFFSET_PX: float = 18.0
const MAX_KICK_PX: float = 12.0
const REDUCED_FLASH_MAX: float = 0.10
const CAMERA_BASE_LOCAL_POS: Vector2 = Vector2(0.0, -80.0)
const LOOK_AHEAD_X_PX: float = 68.0
const LOOK_DOWN_FALL_Y_PX: float = 48.0
const LOOK_AHEAD_RATE_X: float = 4.6
const LOOK_AHEAD_RATE_Y: float = 3.8

@export var player: PlayerFSM = null
@export var darkness_rect: ColorRect = null
@export var camera_shake_max_offset: float = 8.0
@export var camera_shake_frequency: float = 42.0

var _shake_phase: float = 0.0
var _player_camera: Camera2D = null
var _cam_look_ahead: Vector2 = Vector2.ZERO

var _trauma: float = 0.0
var _kick_offset: Vector2 = Vector2.ZERO
var _aberration_kick: float = 0.0
var _flash: float = 0.0
var _impact_shake_amp: float = 0.0
var _rings: Array[Vector4] = []
var _sanity_pulse_phase: float = 0.0
var _hitstop_timer: float = 0.0
var _hitstop_active: bool = false
var _wet_floor_world_y: float = -1.0
var _wet_strength: float = 0.0
var _grace_grayscale: float = 0.0


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	if player != null:
		_player_camera = player.get_node_or_null("Camera2D") as Camera2D
		player.sanity_changed.connect(_on_sanity_changed)
		_apply_sanity_to_shader(player.get_sanity_ratio())


func _exit_tree() -> void:
	if _hitstop_active and is_inside_tree():
		var ui: Node = get_node_or_null("/root/UIManager")
		if ui == null or not bool(ui.call(&"is_gameplay_paused")):
			get_tree().paused = false
		_hitstop_active = false


func _process(delta: float) -> void:
	if player == null:
		return

	_update_player_screen_pos()
	_update_wet_floor_uniform()

	var raw_delta: float = delta / maxf(Engine.time_scale, 0.0001)

	# Real-time decay runs even during hitstop so screen shake never freezes off-center.
	_trauma = maxf(0.0, _trauma - TRAUMA_DECAY_PER_SEC * raw_delta)
	_kick_offset *= exp(-KICK_DECAY_PER_SEC * raw_delta)
	if _kick_offset.length_squared() < 0.01:
		_kick_offset = Vector2.ZERO
	_flash *= exp(-7.0 * raw_delta)
	if _flash < 0.001:
		_flash = 0.0
	_aberration_kick *= exp(-6.0 * raw_delta)
	if _aberration_kick < 0.0001:
		_aberration_kick = 0.0
	_impact_shake_amp *= exp(-9.0 * raw_delta)
	if _impact_shake_amp < 0.1:
		_impact_shake_amp = 0.0

	if _hitstop_timer > 0.0:
		_hitstop_timer -= raw_delta
		_upload_post_uniforms()
		_update_camera_shake(raw_delta)
		if _hitstop_timer <= 0.0:
			_hitstop_timer = 0.0
			_hitstop_active = false
			if is_inside_tree():
				var ui: Node = get_node_or_null("/root/UIManager")
				if ui == null or not bool(ui.call(&"is_gameplay_paused")):
					get_tree().paused = false
		return

	_advance_rings(delta)
	var target_gray: float = 1.0 if player.is_in_grace_phase() else 0.0
	_grace_grayscale = move_toward(_grace_grayscale, target_gray, 5.0 * delta)
	_upload_post_uniforms()
	step_camera_look_ahead(delta)
	_update_camera_shake(raw_delta)


func reset_camera_look_ahead() -> void:
	_cam_look_ahead = Vector2.ZERO
	if _player_camera == null and player != null:
		_player_camera = player.get_node_or_null("Camera2D") as Camera2D
	if _player_camera != null:
		_player_camera.position = CAMERA_BASE_LOCAL_POS


func get_camera_look_ahead() -> Vector2:
	return _cam_look_ahead


func step_camera_look_ahead(delta: float) -> Vector2:
	if _player_camera == null or player == null:
		return Vector2.ZERO
	if not _player_camera.position_smoothing_enabled:
		_cam_look_ahead = Vector2.ZERO
		_player_camera.position = CAMERA_BASE_LOCAL_POS
		return Vector2.ZERO
	var target_x: float = signf(player.velocity.x) * LOOK_AHEAD_X_PX if absf(player.velocity.x) > 30.0 else player.facing_direction * (LOOK_AHEAD_X_PX * 0.45)
	var target_y: float = LOOK_DOWN_FALL_Y_PX if player.velocity.y > 260.0 else (-30.0 if player.velocity.y < -160.0 and player.is_transformed() and player.get_active_form() == &"bat" else 0.0)
	var ax: float = 1.0 - exp(-LOOK_AHEAD_RATE_X * maxf(delta, 0.0))
	var ay: float = 1.0 - exp(-LOOK_AHEAD_RATE_Y * maxf(delta, 0.0))
	_cam_look_ahead.x = lerpf(_cam_look_ahead.x, target_x, ax)
	_cam_look_ahead.y = lerpf(_cam_look_ahead.y, target_y, ay)
	_player_camera.position = CAMERA_BASE_LOCAL_POS + Vector2(roundf(_cam_look_ahead.x), roundf(_cam_look_ahead.y))
	return _cam_look_ahead


func add_trauma(amount: float, kick_dir: Vector2 = Vector2.ZERO) -> void:
	if amount > 0.0:
		_trauma = clampf(_trauma + amount, 0.0, 1.0)
	if kick_dir.length_squared() > 0.0001:
		var n_dir: Vector2 = kick_dir.normalized()
		var impulse_px: float = clampf(maxf(amount, 0.25) * MAX_KICK_PX, 2.0, MAX_KICK_PX)
		_kick_offset = (_kick_offset + n_dir * impulse_px).limit_length(MAX_KICK_PX)


func get_trauma() -> float:
	return _trauma


func trigger_shockwave_world(world_pos: Vector2, strength: float = 0.028) -> void:
	var screen_uv: Vector2 = _world_to_screen_uv(world_pos)
	_rings.append(Vector4(screen_uv.x, screen_uv.y, 0.0, strength))
	while _rings.size() > MAX_RINGS:
		_rings.remove_at(0)


func trigger_impact(
	world_pos: Vector2,
	ring_strength: float,
	ab_kick: float,
	flash_kick: float,
	shake_px: float,
	hitstop_sec: float = 0.0,
	kick_dir: Vector2 = Vector2.ZERO
) -> void:
	if ring_strength > 0.0:
		trigger_shockwave_world(world_pos, ring_strength)
	_aberration_kick = maxf(_aberration_kick, ab_kick)
	var eff_flash: float = minf(flash_kick, REDUCED_FLASH_MAX) if _is_reduce_flashing() else flash_kick
	_flash = maxf(_flash, eff_flash)
	if shake_px > 0.0:
		add_trauma(clampf(shake_px / 18.0, 0.0, 1.0), kick_dir)
		_impact_shake_amp = maxf(_impact_shake_amp, shake_px)
	elif kick_dir.length_squared() > 0.0001:
		add_trauma(0.0, kick_dir)
	if hitstop_sec > 0.0 and is_inside_tree():
		_hitstop_timer = maxf(_hitstop_timer, hitstop_sec)
		_hitstop_active = true
		get_tree().paused = true
	_upload_post_uniforms()
	_update_camera_shake(0.0)


func set_wet_floor(world_y: float, strength: float) -> void:
	_wet_floor_world_y = world_y
	_wet_strength = clampf(strength, 0.0, 1.0)


func get_active_ring_count() -> int:
	return _rings.size()


func is_hitstop_active() -> bool:
	return _hitstop_active


func _on_sanity_changed(current_sanity: float, max_sanity: float) -> void:
	var ratio: float = 0.0
	if max_sanity > 0.0:
		ratio = clampf(current_sanity / max_sanity, 0.0, 1.0)
	_apply_sanity_to_shader(ratio)


func _apply_sanity_to_shader(ratio: float) -> void:
	if darkness_rect == null:
		return
	var mat: ShaderMaterial = darkness_rect.material as ShaderMaterial
	if mat != null:
		mat.set_shader_parameter(&"sanity", ratio)


func _advance_rings(delta: float) -> void:
	var kept: Array[Vector4] = []
	for rg in _rings:
		var next_r: float = rg.z + 1.5 * delta
		var next_s: float = rg.w * exp(-3.2 * delta)
		if next_s >= 0.0005 and next_r <= 2.0:
			kept.append(Vector4(rg.x, rg.y, next_r, next_s))
	_rings = kept


func _upload_post_uniforms() -> void:
	if darkness_rect == null:
		return
	var mat: ShaderMaterial = darkness_rect.material as ShaderMaterial
	if mat == null:
		return

	var sanity_ab: float = 0.0
	if player != null and player.sanity < 40.0:
		_sanity_pulse_phase += 0.08
		var t: float = clampf((40.0 - player.sanity) / 40.0, 0.0, 1.0)
		sanity_ab = t * (0.004 + 0.003 * (0.5 + 0.5 * sin(_sanity_pulse_phase)))

	mat.set_shader_parameter(&"aberration", clampf(BASE_ABERRATION + _aberration_kick + sanity_ab, 0.0, 0.08))
	var out_flash: float = minf(_flash, REDUCED_FLASH_MAX) if _is_reduce_flashing() else _flash
	mat.set_shader_parameter(&"flash", clampf(out_flash, 0.0, 1.0))
	mat.set_shader_parameter(&"grace_grayscale", clampf(_grace_grayscale, 0.0, 1.0))

	var ring_names: Array[StringName] = [&"ring0", &"ring1", &"ring2", &"ring3"]
	for i in range(MAX_RINGS):
		var val: Vector4 = _rings[i] if i < _rings.size() else Vector4(0.5, 0.5, 0.0, 0.0)
		mat.set_shader_parameter(ring_names[i], val)


func _update_wet_floor_uniform() -> void:
	if darkness_rect == null:
		return
	var mat: ShaderMaterial = darkness_rect.material as ShaderMaterial
	if mat == null:
		return
	if _wet_floor_world_y <= 0.0 or _wet_strength <= 0.0:
		mat.set_shader_parameter(&"wet_strength", 0.0)
		return
	var uv: Vector2 = _world_to_screen_uv(Vector2(player.global_position.x, _wet_floor_world_y))
	mat.set_shader_parameter(&"wet_floor_y", clampf(uv.y, 0.0, 1.2))
	mat.set_shader_parameter(&"wet_strength", _wet_strength)


func _world_to_screen_uv(world_pos: Vector2) -> Vector2:
	var viewport_size: Vector2 = get_viewport_rect().size
	if viewport_size.x <= 0.0 or viewport_size.y <= 0.0:
		return Vector2(0.5, 0.5)
	var screen_origin: Vector2 = get_viewport().get_canvas_transform() * world_pos
	return Vector2(
		clampf(screen_origin.x / viewport_size.x, 0.0, 1.0),
		clampf(screen_origin.y / viewport_size.y, 0.0, 1.0)
	)


func _update_player_screen_pos() -> void:
	if darkness_rect == null:
		return
	var mat: ShaderMaterial = darkness_rect.material as ShaderMaterial
	if mat == null:
		return
	var viewport_size: Vector2 = get_viewport_rect().size
	if viewport_size.x <= 0.0 or viewport_size.y <= 0.0:
		return
	var screen_origin: Vector2 = player.get_global_transform_with_canvas().origin
	var norm_pos := Vector2(
		clampf(screen_origin.x / viewport_size.x, 0.0, 1.0),
		clampf(screen_origin.y / viewport_size.y, 0.0, 1.0)
	)
	mat.set_shader_parameter(&"player_screen_pos", norm_pos)


func _update_camera_shake(delta: float) -> void:
	if _player_camera == null:
		return
	var shake_scale: float = _get_shake_strength()
	if shake_scale <= 0.0001:
		_player_camera.offset = Vector2.ZERO
		return
	var low_sanity: bool = player != null and player.sanity < 20.0
	if _trauma <= 0.0001 and _kick_offset.length() <= 0.1 and not low_sanity:
		_player_camera.offset = Vector2.ZERO
		return

	var total_amp: float = (_trauma * _trauma) * MAX_TRAUMA_OFFSET_PX
	if low_sanity:
		var intensity: float = clampf((20.0 - player.sanity) / 20.0, 0.0, 1.0)
		total_amp = maxf(total_amp, camera_shake_max_offset * intensity)

	var shake_vec: Vector2 = Vector2.ZERO
	if total_amp > 0.05:
		_shake_phase += delta * camera_shake_frequency
		var sx: float = 0.58 * sin(_shake_phase) + 0.27 * sin(_shake_phase * 2.13 + 1.1) + 0.15 * sin(_shake_phase * 3.71 + 2.4)
		var sy: float = 0.54 * cos(_shake_phase * 1.37 + 0.4) + 0.30 * sin(_shake_phase * 2.57 + 1.9) + 0.16 * cos(_shake_phase * 4.07 + 0.8)
		shake_vec = Vector2(sx, sy) * total_amp

	var combined: Vector2 = (shake_vec + _kick_offset) * shake_scale
	_player_camera.offset = Vector2(roundf(combined.x), roundf(combined.y))


func _get_shake_strength() -> float:
	var gs: Node = get_node_or_null("/root/GameState")
	if gs == null:
		return 1.0
	return maxf(0.0, float(gs.get(&"shake_strength")))


func _is_reduce_flashing() -> bool:
	var gs: Node = get_node_or_null("/root/GameState")
	if gs == null:
		return false
	return bool(gs.get(&"reduce_flashing"))
