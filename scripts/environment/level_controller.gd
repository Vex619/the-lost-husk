class_name LevelController
extends Node2D
## Coordinates environment sanity darkness shader, shockwave rings,
## chromatic aberration kicks, flash, hitstop, and pixel-snapped camera shake.

const BASE_ABERRATION: float = 0.004
const MAX_RINGS: int = 4
const TRAUMA_DECAY_PER_SEC: float = 2.4
const KICK_DECAY_PER_SEC: float = 18.0
const MAX_TRAUMA_OFFSET_PX: float = 18.0
const MAX_TRAUMA_ROLL_RAD: float = 0.026
const MAX_KICK_PX: float = 12.0
const REDUCED_FLASH_MAX: float = 0.10
const CAMERA_BASE_LOCAL_POS: Vector2 = Vector2(0.0, -80.0)
const LOOK_AHEAD_X_PX: float = 68.0
const LOOK_DOWN_FALL_Y_PX: float = 48.0
const LOOK_DOWN_FLOAT_Y_PX: float = 28.0
const LOOK_AHEAD_RATE_X: float = 4.6
const LOOK_AHEAD_RATE_Y: float = 3.8

@export var player: PlayerFSM = null
@export var darkness_rect: ColorRect = null
@export var camera_shake_max_offset: float = 8.0
@export var camera_shake_frequency: float = 42.0

var _shake_phase: float = 0.0
var _player_camera: Camera2D = null
var _cam_look_ahead: Vector2 = Vector2.ZERO
var _look_ahead_spring: SecondOrderDynamics = null
var _zoom_punch_spring: SecondOrderDynamics = null
var _zoom_punch_mult: float = 1.0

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
var _x_dim_collapse: float = 0.0
var light_trail_manager: LightTrailManager = null
var x_dim_director: XDimensionDirector = null
var world_wake_system: WorldWakeSystem = null
var _cinematic_cam_override: bool = false
var _cinematic_cam_world_pos: Vector2 = Vector2.ZERO
var _cinematic_cam_zoom: Vector2 = Vector2(0.85, 0.85)
var _cinematic_saved_smoothing: bool = true
var _cinematic_saved_drag_h: bool = true
var _cinematic_saved_drag_v: bool = true
var _cinematic_saved_top_level: bool = false
var _cinematic_saved_zoom: Vector2 = Vector2(0.85, 0.85)
var _cinematic_suppress_distortion: bool = false


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_look_ahead_spring = SecondOrderDynamics.new(1.85, 0.90, 0.0, Vector3.ZERO)
	_zoom_punch_spring = SecondOrderDynamics.new(5.5, 0.72, 0.0, Vector3(1.0, 0.0, 0.0))
	if player != null:
		_player_camera = player.get_node_or_null("Camera2D") as Camera2D
		if _player_camera != null:
			_player_camera.ignore_rotation = false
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
	if x_dim_director != null:
		_x_dim_collapse = x_dim_director.get_xdim_collapse()
	else:
		var gs_x: Node = get_node_or_null("/root/GameState")
		var target_x: float = 1.0 if (gs_x != null and bool(gs_x.get(&"x_dim_active"))) else 0.0
		_x_dim_collapse = move_toward(_x_dim_collapse, target_x, 2.2 * delta)
	_grace_grayscale = _x_dim_collapse
	_upload_post_uniforms()
	step_camera_look_ahead(delta)
	_update_camera_shake(raw_delta)


func reset_camera_look_ahead() -> void:
	_cam_look_ahead = Vector2.ZERO
	if _look_ahead_spring != null:
		_look_ahead_spring.reset_2d(Vector2.ZERO)
	if _zoom_punch_spring != null:
		_zoom_punch_spring.reset_scalar(1.0)
	_zoom_punch_mult = 1.0
	if _player_camera == null and player != null:
		_player_camera = player.get_node_or_null("Camera2D") as Camera2D
	if _player_camera != null:
		_player_camera.position = CAMERA_BASE_LOCAL_POS
		_player_camera.rotation = 0.0


func get_camera_look_ahead() -> Vector2:
	return _cam_look_ahead


func get_zoom_punch_mult() -> float:
	return _zoom_punch_mult


func step_camera_look_ahead(delta: float) -> Vector2:
	if _cinematic_cam_override:
		return Vector2.ZERO
	if _player_camera == null or player == null:
		return Vector2.ZERO
	if not _player_camera.position_smoothing_enabled:
		_cam_look_ahead = Vector2.ZERO
		if _look_ahead_spring != null:
			_look_ahead_spring.reset_2d(Vector2.ZERO)
		_player_camera.position = CAMERA_BASE_LOCAL_POS
		return Vector2.ZERO
	if _look_ahead_spring == null:
		_look_ahead_spring = SecondOrderDynamics.new(1.85, 0.90, 0.0, Vector3.ZERO)
	var target_x: float = signf(player.velocity.x) * LOOK_AHEAD_X_PX if absf(player.velocity.x) > 30.0 else player.facing_direction * (LOOK_AHEAD_X_PX * 0.45)
	var is_flt: bool = player.has_method(&"is_cloak_floating") and bool(player.call(&"is_cloak_floating"))
	var target_y: float = LOOK_DOWN_FLOAT_Y_PX if is_flt else (LOOK_DOWN_FALL_Y_PX if player.velocity.y > 260.0 else (-30.0 if player.velocity.y < -160.0 and player.is_transformed() and player.get_active_form() == &"bat" else 0.0))
	_cam_look_ahead = _look_ahead_spring.step_2d(maxf(delta, 0.0), Vector2(target_x, target_y))
	_player_camera.position = CAMERA_BASE_LOCAL_POS + Vector2(roundf(_cam_look_ahead.x), roundf(_cam_look_ahead.y))
	return _cam_look_ahead


func get_player_follow_world_pos() -> Vector2:
	if player == null:
		return Vector2.ZERO
	if _player_camera == null:
		_player_camera = player.get_node_or_null("Camera2D") as Camera2D
	var ref_zoom: Vector2 = _cinematic_saved_zoom if _cinematic_cam_override else (_player_camera.zoom if _player_camera != null else Vector2(0.85, 0.85))
	return _clamp_camera_center(player.global_position + CAMERA_BASE_LOCAL_POS, ref_zoom)


func set_cinematic_camera(
	active: bool,
	world_pos: Vector2 = Vector2.ZERO,
	cam_zoom: Vector2 = Vector2.ZERO,
	suppress_distortion: bool = false
) -> void:
	if _player_camera == null and player != null:
		_player_camera = player.get_node_or_null("Camera2D") as Camera2D
	if _player_camera == null:
		return
	if active:
		if not _cinematic_cam_override:
			_cinematic_saved_smoothing = _player_camera.position_smoothing_enabled
			_cinematic_saved_drag_h = _player_camera.drag_horizontal_enabled
			_cinematic_saved_drag_v = _player_camera.drag_vertical_enabled
			_cinematic_saved_top_level = _player_camera.top_level
			_cinematic_saved_zoom = _player_camera.zoom
			_cinematic_cam_zoom = _cinematic_saved_zoom
			_player_camera.position_smoothing_enabled = false
			_player_camera.drag_horizontal_enabled = false
			_player_camera.drag_vertical_enabled = false
			_player_camera.top_level = true
			_cinematic_cam_override = true
		_cinematic_suppress_distortion = suppress_distortion
		var req_zoom: Vector2 = cam_zoom if (cam_zoom.x > 0.0 and cam_zoom.y > 0.0) else _cinematic_cam_zoom
		_cinematic_cam_zoom = _fit_zoom_to_limits(req_zoom)
		_cinematic_cam_world_pos = _clamp_camera_center(world_pos, _cinematic_cam_zoom)
		_player_camera.zoom = _cinematic_cam_zoom
		_player_camera.global_position = Vector2(roundf(_cinematic_cam_world_pos.x), roundf(_cinematic_cam_world_pos.y))
		_player_camera.reset_smoothing()
		_player_camera.force_update_scroll()
	elif _cinematic_cam_override:
		_cinematic_cam_override = false
		_cinematic_suppress_distortion = false
		_player_camera.top_level = _cinematic_saved_top_level
		_player_camera.position = CAMERA_BASE_LOCAL_POS
		_player_camera.zoom = _cinematic_saved_zoom
		_player_camera.position_smoothing_enabled = _cinematic_saved_smoothing
		_player_camera.drag_horizontal_enabled = _cinematic_saved_drag_h
		_player_camera.drag_vertical_enabled = _cinematic_saved_drag_v
		reset_camera_look_ahead()
		_player_camera.reset_smoothing()
		_player_camera.force_update_scroll()


func _fit_zoom_to_limits(req_zoom: Vector2) -> Vector2:
	if _player_camera == null:
		return req_zoom
	var view_size: Vector2 = get_viewport_rect().size
	var room_w: float = float(_player_camera.limit_right - _player_camera.limit_left)
	var room_h: float = float(_player_camera.limit_bottom - _player_camera.limit_top)
	if view_size.x <= 0.0 or view_size.y <= 0.0 or room_w <= 0.0 or room_h <= 0.0:
		return req_zoom
	var min_z: float = maxf(view_size.x / room_w, view_size.y / room_h)
	var z: float = maxf(req_zoom.x, min_z)
	return Vector2(z, z)


func _clamp_camera_center(target_pos: Vector2, cam_zoom: Vector2) -> Vector2:
	if _player_camera == null:
		return target_pos
	var safe_zoom := Vector2(maxf(cam_zoom.x, 0.05), maxf(cam_zoom.y, 0.05))
	var view_size: Vector2 = get_viewport_rect().size
	if view_size.x <= 0.0 or view_size.y <= 0.0:
		return target_pos
	var half_view: Vector2 = view_size * 0.5 / safe_zoom
	var min_x: float = float(_player_camera.limit_left) + half_view.x
	var max_x: float = float(_player_camera.limit_right) - half_view.x
	var min_y: float = float(_player_camera.limit_top) + half_view.y
	var max_y: float = float(_player_camera.limit_bottom) - half_view.y
	var out_x: float = (float(_player_camera.limit_left) + float(_player_camera.limit_right)) * 0.5 if min_x >= max_x else clampf(target_pos.x, min_x, max_x)
	var out_y: float = (float(_player_camera.limit_top) + float(_player_camera.limit_bottom)) * 0.5 if min_y >= max_y else clampf(target_pos.y, min_y, max_y)
	return Vector2(out_x, out_y)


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
		if _zoom_punch_spring != null and _get_shake_strength() > 0.01 and not _cinematic_cam_override:
			var punch: float = clampf(shake_px / 22.0, 0.0, 1.0) * 0.55 * _get_shake_strength()
			_zoom_punch_spring.add_velocity_scalar(punch)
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

	var base_ab: float = BASE_ABERRATION * 0.25 if _cinematic_suppress_distortion else BASE_ABERRATION
	var sanity_ab: float = 0.0
	if not _cinematic_suppress_distortion and player != null and player.sanity < 40.0:
		_sanity_pulse_phase += 0.08
		var t: float = clampf((40.0 - player.sanity) / 40.0, 0.0, 1.0)
		sanity_ab = t * (0.004 + 0.003 * (0.5 + 0.5 * sin(_sanity_pulse_phase)))

	mat.set_shader_parameter(&"aberration", clampf(base_ab + _aberration_kick + sanity_ab, 0.0, 0.08))
	var out_flash: float = minf(_flash, REDUCED_FLASH_MAX) if _is_reduce_flashing() else _flash
	mat.set_shader_parameter(&"flash", clampf(out_flash, 0.0, 1.0))
	mat.set_shader_parameter(&"grace_grayscale", clampf(_grace_grayscale, 0.0, 1.0))
	mat.set_shader_parameter(&"x_dim_collapse", clampf(_x_dim_collapse, 0.0, 1.0))

	var vp_size: Vector2 = get_viewport_rect().size
	var canvas_xform: Transform2D = get_viewport().get_canvas_transform()
	if light_trail_manager != null:
		light_trail_manager.fill_shader_uniforms(canvas_xform, vp_size, mat)
	else:
		mat.set_shader_parameter(&"trail_count", 0)
	if x_dim_director != null:
		x_dim_director.upload_checkpoint_beacon(canvas_xform, vp_size, mat)
	else:
		mat.set_shader_parameter(&"checkpoint_beacon", Vector4(0.5, 0.5, 0.0, 0.0))
	if world_wake_system != null:
		world_wake_system.fill_ripple_uniforms(canvas_xform, vp_size, mat)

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
	var canvas_xform: Transform2D = get_viewport().get_canvas_transform()
	var light_center_world: Vector2 = player.global_position + Vector2(0.0, -40.0)
	var screen_origin: Vector2 = canvas_xform * light_center_world
	var norm_pos := Vector2(
		clampf(screen_origin.x / viewport_size.x, 0.0, 1.0),
		clampf(screen_origin.y / viewport_size.y, 0.0, 1.0)
	)
	mat.set_shader_parameter(&"player_screen_pos", norm_pos)

	var gs: Node = get_node_or_null("/root/GameState")
	if gs != null:
		if bool(gs.get(&"x_dim_active")) or player.sanity <= 0.0:
			gs.set(&"light_radius_px", 0.0)
		else:
			var min_r: float = float(mat.get_shader_parameter(&"min_radius"))
			var max_r: float = float(mat.get_shader_parameter(&"max_radius"))
			if min_r <= 0.0:
				min_r = 0.14
			if max_r <= 0.0:
				max_r = 0.72
			var r_uv: float = lerpf(min_r, max_r, player.get_sanity_ratio())
			var cam_scale_y: float = maxf(canvas_xform.y.length(), 0.05)
			gs.set(&"light_radius_px", (r_uv * viewport_size.y) / cam_scale_y)


func _update_camera_shake(delta: float) -> void:
	if _player_camera == null:
		return
	var shake_scale: float = _get_shake_strength()
	if _zoom_punch_spring != null:
		if shake_scale <= 0.0001 or _cinematic_cam_override:
			_zoom_punch_spring.reset_scalar(1.0)
			_zoom_punch_mult = 1.0
		else:
			_zoom_punch_mult = clampf(_zoom_punch_spring.step_scalar(delta, 1.0), 0.96, 1.055)
			if absf(_zoom_punch_mult - 1.0) < 0.0008 and absf(_zoom_punch_spring.get_velocity().x) < 0.01:
				_zoom_punch_mult = 1.0
				_zoom_punch_spring.reset_scalar(1.0)
	if shake_scale <= 0.0001:
		_player_camera.offset = Vector2.ZERO
		_player_camera.rotation = 0.0
		return
	var low_sanity: bool = player != null and player.sanity < 20.0
	if _trauma <= 0.0001 and _kick_offset.length() <= 0.1 and not low_sanity:
		_player_camera.offset = Vector2.ZERO
		_player_camera.rotation = 0.0
		return

	var trauma_sq: float = _trauma * _trauma
	var total_amp: float = trauma_sq * MAX_TRAUMA_OFFSET_PX
	if low_sanity:
		var intensity: float = clampf((20.0 - player.sanity) / 20.0, 0.0, 1.0)
		total_amp = maxf(total_amp, camera_shake_max_offset * intensity)

	var shake_vec: Vector2 = Vector2.ZERO
	var roll_rad: float = 0.0
	if total_amp > 0.05:
		_shake_phase += delta * camera_shake_frequency
		var sx: float = 0.58 * sin(_shake_phase) + 0.27 * sin(_shake_phase * 2.13 + 1.1) + 0.15 * sin(_shake_phase * 3.71 + 2.4)
		var sy: float = 0.54 * cos(_shake_phase * 1.37 + 0.4) + 0.30 * sin(_shake_phase * 2.57 + 1.9) + 0.16 * cos(_shake_phase * 4.07 + 0.8)
		shake_vec = Vector2(sx, sy) * total_amp
		roll_rad = sin(_shake_phase * 0.78 + 0.6) * MAX_TRAUMA_ROLL_RAD * trauma_sq * shake_scale

	var combined: Vector2 = (shake_vec + _kick_offset) * shake_scale
	_player_camera.offset = Vector2(roundf(combined.x), roundf(combined.y))
	_player_camera.rotation = 0.0 if _cinematic_cam_override else roll_rad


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
