class_name WickLeech
extends XDimensionCreature
## Pale trail-tracking parasite (Compendium §4-§6, P14/P16).
## Passively drifts toward active combat trails while respecting the safe-Light
## boundary; at Zero-Light it visibly pauses before tracking the newest trail
## back to its origin and lashing.
## Strictly typed GDScript 2.0, zero coroutines.

enum LeechState {
	DRIFT,
	TRACK_DELAY,
	TRACK_ORIGIN,
	LASH,
	RECOVER,
}

const LASH_DURATION_SEC: float = 0.26
const RECOVER_DURATION_SEC: float = 0.65
const LASH_TRIGGER_DIST_PX: float = 64.0
const CONTACT_DIST_PX: float = 40.0
const FILAMENT_COLOR: Color = Color(0.88, 0.94, 0.92, 0.85)
const FILAMENT_OUTLINE_COLOR: Color = Color(0.05, 0.06, 0.06, 0.72)

@export var tracking_delay_sec: float = 0.45
@export var trail_detect_range_px: float = 680.0
@export var lash_speed: float = 340.0

var leech_state: LeechState = LeechState.DRIFT

var _state_timer: float = 0.0
var _drift_phase: float = 0.0
var _tracked_origin: Vector2 = Vector2.ZERO
var _tracked_end: Vector2 = Vector2.ZERO
var _has_tracked_trail: bool = false
var _lash_dir: Vector2 = Vector2.RIGHT
var _ltm_bound: LightTrailManager = null
var _ltm_connected: bool = false


func _init() -> void:
	motion_mode = CharacterBody2D.MOTION_MODE_FLOATING
	creature_id = &"wick_leech"
	max_health = 55.0
	move_speed = 160.0
	light_reward = 14.0
	activation_cue = &"low_inhale"
	passive_habit = PassiveHabit.FEED
	passive_step_fps = 4.5
	hostile_step_fps = 9.0


func _on_creature_ready() -> void:
	motion_mode = CharacterBody2D.MOTION_MODE_FLOATING
	_bind_light_trail_manager()
	if _stepper != null:
		_stepper.set_cycle(PackedInt32Array([0, 1]))


func _exit_tree() -> void:
	_unbind_light_trail_manager()
	super._exit_tree()


func _on_became_hostile() -> void:
	leech_state = LeechState.DRIFT
	_state_timer = 0.0
	if _stepper != null:
		_stepper.set_cycle(PackedInt32Array([0, 1]))
	queue_redraw()


func _on_became_passive() -> void:
	leech_state = LeechState.DRIFT
	_state_timer = 0.0
	_has_tracked_trail = false
	if _stepper != null:
		_stepper.set_cycle(PackedInt32Array([0, 1]))
	queue_redraw()


func _bind_light_trail_manager() -> void:
	if _ltm_connected and _ltm_bound != null and is_instance_valid(_ltm_bound):
		return
	if _ltm_connected:
		_ltm_connected = false
		_ltm_bound = null
	var ltm: LightTrailManager = _get_light_trail_manager()
	if ltm == null or not is_instance_valid(ltm):
		return
	var cb := Callable(self, &"_on_trail_registered")
	if not ltm.is_connected(&"trail_registered", cb):
		ltm.connect(&"trail_registered", cb)
	_ltm_bound = ltm
	_ltm_connected = true


func _unbind_light_trail_manager() -> void:
	if _ltm_bound != null and is_instance_valid(_ltm_bound):
		var cb := Callable(self, &"_on_trail_registered")
		if _ltm_bound.is_connected(&"trail_registered", cb):
			_ltm_bound.disconnect(&"trail_registered", cb)
	_ltm_bound = null
	_ltm_connected = false


func _on_trail_registered(start_world: Vector2, end_world: Vector2, _radius_px: float, _source_kind: StringName) -> void:
	if _dead or x_mode == XMode.DEAD:
		return
	if not _is_trail_in_range(start_world, end_world):
		return
	if x_mode == XMode.HOSTILE:
		if leech_state == LeechState.DRIFT or leech_state == LeechState.RECOVER:
			_begin_track_delay(start_world, end_world)
	elif x_mode == XMode.PASSIVE:
		_tracked_origin = start_world
		_tracked_end = end_world
		_has_tracked_trail = true


func _is_trail_in_range(start_world: Vector2, end_world: Vector2) -> bool:
	var mid: Vector2 = (start_world + end_world) * 0.5
	var d: float = minf(
		global_position.distance_to(start_world),
		minf(global_position.distance_to(end_world), global_position.distance_to(mid))
	)
	return d <= trail_detect_range_px


func _begin_track_delay(start_world: Vector2, end_world: Vector2) -> void:
	_tracked_origin = start_world
	_tracked_end = end_world
	_has_tracked_trail = true
	leech_state = LeechState.TRACK_DELAY
	_state_timer = maxf(tracking_delay_sec, 0.05)
	velocity *= 0.25
	_play_xdim_cue(&"low_inhale", -7.0, 1.28)
	if _stepper != null:
		_stepper.set_locked_frame(4)
		var rim_strength: float = 0.36 if _is_reduce_flashing() else 0.78
		_stepper.set_telegraph_rim(HOSTILE_RIM_COLOR, rim_strength)
	queue_redraw()


func _poll_newest_trail() -> Dictionary:
	var ltm: LightTrailManager = _get_light_trail_manager()
	if ltm == null or not is_instance_valid(ltm):
		return {}
	return ltm.get_newest_active_trail()


func _physics_process(delta: float) -> void:
	if _dead or x_mode == XMode.DEAD:
		return
	if not _ltm_connected or _ltm_bound == null or not is_instance_valid(_ltm_bound):
		_bind_light_trail_manager()
	_tick_common(delta)

	if x_mode == XMode.STAGGERED:
		velocity = velocity.move_toward(Vector2.ZERO, 340.0 * delta)
		move_and_slide()
		_enforce_safe_light_boundary(true)
	elif x_mode == XMode.PASSIVE:
		_step_passive(delta)
	elif x_mode == XMode.HOSTILE:
		_step_hostile(delta)

	if _sprite != null and absf(velocity.x) > 4.0:
		_facing_sign = 1.0 if velocity.x >= 0.0 else -1.0
		_sprite.flip_h = _facing_sign < 0.0


func _step_passive(delta: float) -> void:
	_drift_phase += delta * 1.15
	var target: Vector2 = _home_pos + Vector2(sin(_drift_phase) * 58.0, cos(_drift_phase * 1.4) * 32.0)
	var trail: Dictionary = _poll_newest_trail()
	if not trail.is_empty():
		var start_v: Vector2 = trail["start"] as Vector2
		var end_v: Vector2 = trail["end"] as Vector2
		if _is_trail_in_range(start_v, end_v):
			_tracked_origin = start_v
			_tracked_end = end_v
			_has_tracked_trail = true
			target = end_v
		else:
			_has_tracked_trail = false
	else:
		_has_tracked_trail = false

	var desired: Vector2 = (target - global_position) * 2.4
	velocity = velocity.move_toward(desired.limit_length(move_speed * 0.65), 320.0 * delta)
	if _stepper != null:
		_stepper.set_cycle(PackedInt32Array([0, 1]))
	move_and_slide()
	_enforce_safe_light_boundary(true)


func _step_hostile(delta: float) -> void:
	_drift_phase += delta * 1.55
	var pl: PlayerFSM = _find_player()
	var has_pl: bool = pl != null and is_instance_valid(pl)

	match leech_state:
		LeechState.DRIFT:
			var trail: Dictionary = _poll_newest_trail()
			if not trail.is_empty():
				var start_v: Vector2 = trail["start"] as Vector2
				var end_v: Vector2 = trail["end"] as Vector2
				if _is_trail_in_range(start_v, end_v):
					_begin_track_delay(start_v, end_v)
			if leech_state == LeechState.DRIFT:
				var anchor: Vector2 = (pl.global_position + Vector2(0.0, -96.0)) if has_pl else _home_pos
				var drift_target: Vector2 = anchor + Vector2(sin(_drift_phase) * 95.0, cos(_drift_phase * 1.3) * 44.0)
				var desired: Vector2 = (drift_target - global_position) * 2.2
				velocity = velocity.move_toward(desired.limit_length(move_speed * 0.78), 360.0 * delta)
				if _stepper != null:
					_stepper.set_cycle(PackedInt32Array([0, 1]))
		LeechState.TRACK_DELAY:
			_state_timer = maxf(0.0, _state_timer - delta)
			velocity = velocity.move_toward(Vector2.ZERO, 360.0 * delta)
			var dx: float = _tracked_origin.x - global_position.x
			if absf(dx) > 2.0:
				_facing_sign = 1.0 if dx >= 0.0 else -1.0
				if _sprite != null:
					_sprite.flip_h = _facing_sign < 0.0
			queue_redraw()
			if _state_timer <= 0.0:
				leech_state = LeechState.TRACK_ORIGIN
				if _stepper != null:
					_stepper.set_cycle(PackedInt32Array([2, 3]))
				_apply_mode_visuals()
		LeechState.TRACK_ORIGIN:
			var to_origin: Vector2 = _tracked_origin - global_position
			var dist_origin: float = to_origin.length()
			var dir: Vector2 = (to_origin / dist_origin) if dist_origin > 0.001 else Vector2(_facing_sign, 0.0)
			velocity = velocity.move_toward(dir * (move_speed * 1.25), 540.0 * delta)
			queue_redraw()
			var near_player: bool = has_pl and global_position.distance_to(pl.global_position) <= LASH_TRIGGER_DIST_PX
			if dist_origin <= LASH_TRIGGER_DIST_PX or near_player:
				leech_state = LeechState.LASH
				_state_timer = LASH_DURATION_SEC
				if dist_origin > 2.0:
					_lash_dir = to_origin / dist_origin
				elif has_pl and global_position.distance_squared_to(pl.global_position) > 4.0:
					_lash_dir = (pl.global_position - global_position).normalized()
				else:
					_lash_dir = Vector2(_facing_sign, 0.0)
				velocity = _lash_dir * lash_speed
				if _stepper != null:
					_stepper.set_locked_frame(5)
				queue_redraw()
		LeechState.LASH:
			_state_timer = maxf(0.0, _state_timer - delta)
			velocity = _lash_dir * lash_speed
			queue_redraw()
			if _state_timer <= 0.0:
				leech_state = LeechState.RECOVER
				_state_timer = RECOVER_DURATION_SEC
				_has_tracked_trail = false
				velocity *= 0.2
				if _stepper != null:
					_stepper.set_cycle(PackedInt32Array([0, 1]))
				_apply_mode_visuals()
				queue_redraw()
		LeechState.RECOVER:
			_state_timer = maxf(0.0, _state_timer - delta)
			velocity = velocity.move_toward(Vector2.ZERO, 300.0 * delta)
			var rec_trail: Dictionary = _poll_newest_trail()
			if not rec_trail.is_empty():
				var r_start: Vector2 = rec_trail["start"] as Vector2
				var r_end: Vector2 = rec_trail["end"] as Vector2
				if _is_trail_in_range(r_start, r_end):
					_begin_track_delay(r_start, r_end)
			if leech_state == LeechState.RECOVER and _state_timer <= 0.0:
				leech_state = LeechState.DRIFT
				if _stepper != null:
					_stepper.set_cycle(PackedInt32Array([0, 1]))
		_:
			leech_state = LeechState.DRIFT

	move_and_slide()
	_enforce_safe_light_boundary(true)
	_check_player_contact(CONTACT_DIST_PX)


func _draw() -> void:
	if _dead or x_mode == XMode.DEAD:
		return
	if not _has_tracked_trail:
		return
	if leech_state != LeechState.TRACK_DELAY and leech_state != LeechState.TRACK_ORIGIN and leech_state != LeechState.LASH:
		return
	var local_target: Vector2 = to_local(_tracked_origin)
	draw_line(Vector2.ZERO, local_target, FILAMENT_OUTLINE_COLOR, 3.5)
	draw_line(Vector2.ZERO, local_target, FILAMENT_COLOR, 1.5)
	draw_arc(local_target, 9.0, 0.0, TAU, 16, FILAMENT_OUTLINE_COLOR, 3.0)
	draw_arc(local_target, 9.0, 0.0, TAU, 16, FILAMENT_COLOR, 1.5)


func get_tracked_trail_origin() -> Vector2:
	return _tracked_origin


func is_tracking_trail() -> bool:
	return _has_tracked_trail and (
		leech_state == LeechState.TRACK_DELAY
		or leech_state == LeechState.TRACK_ORIGIN
		or leech_state == LeechState.LASH
	)


func get_tracking_delay_remaining() -> float:
	return _state_timer if leech_state == LeechState.TRACK_DELAY else 0.0


func get_leech_state() -> LeechState:
	return leech_state
