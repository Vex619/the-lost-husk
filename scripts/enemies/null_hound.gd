class_name NullHound
extends XDimensionCreature
## Acoustic predator for the X-Dimension (Compendium §4-§6, §10).
## Listens to LightTrailManager sound events with strict intensity priority in
## PATROL/TRIANGULATE_LOCK and commits to a strictly non-homing parabolic POUNCE.
## Strictly typed GDScript 2.0, zero coroutines.

enum HoundState {
	PATROL,
	TRIANGULATE_LOCK,
	POUNCE,
	RECOVER,
}

const PATROL_HALF_SPAN: float = 120.0
const PATROL_SPEED_RATIO: float = 0.42
const PASSIVE_LISTEN_HOLD_SEC: float = 1.10
const RECOVER_DURATION_SEC: float = 0.75
const POUNCE_MIN_TARGET_SEC: float = 0.12
const POUNCE_MIN_FLOOR_SEC: float = 0.15
const POUNCE_MIN_VX: float = 220.0
const POUNCE_DIVISOR_SEC: float = 0.42
const POUNCE_REACH_EPS_PX: float = 14.0
const CONTACT_DIST_PX: float = 46.0
const SOUND_POLL_MAX_AGE_SEC: float = 2.0
const SOUND_DEDUP_AGE_EPS: float = 0.25
const SOUND_DEDUP_POS_EPS_SQ: float = 16.0
const MAX_FALL_SPEED: float = 960.0
const GROUND_DECEL: float = 720.0
const ARC_HEAD_OFFSET: Vector2 = Vector2(18.0, -42.0)

const FRAME_RECOVER: int = 3
const FRAME_LOCK: int = 4
const FRAME_POUNCE: int = 5

@export var hearing_range_px: float = 780.0
@export var lock_duration_sec: float = 0.48
@export var pounce_speed: float = 470.0
@export var pounce_arc_vy: float = -240.0
@export var pounce_max_sec: float = 0.62

var _hound_state: HoundState = HoundState.PATROL
var _state_timer: float = 0.0
var _pounce_elapsed: float = 0.0
var _pounce_vx: float = 0.0
var _pounce_start_dir_x: float = 1.0
var _patrol_dir: float = 1.0
var _passive_listen_timer: float = 0.0
var _prev_x_mode: XMode = XMode.PASSIVE

var _last_heard_pos: Vector2 = Vector2.ZERO
var _last_heard_kind: StringName = &""
var _last_heard_intensity: float = 0.0
var _has_heard_event: bool = false
var _last_event_age: float = 99.0
var _committed_pounce_target: Vector2 = Vector2.ZERO

var _connected_ltm: LightTrailManager = null
var _ltm_connected: bool = false


func _init() -> void:
	creature_id = &"null_hound"
	max_health = 70.0
	move_speed = 155.0
	light_reward = 16.0
	activation_cue = &"dry_click"
	passive_habit = PassiveHabit.GROOM
	motion_mode = CharacterBody2D.MOTION_MODE_GROUNDED


func _on_creature_ready() -> void:
	motion_mode = CharacterBody2D.MOTION_MODE_GROUNDED
	_prev_x_mode = x_mode
	_ensure_ltm_connected()
	_set_passive_cycle()
	queue_redraw()


func _exit_tree() -> void:
	if _connected_ltm != null and is_instance_valid(_connected_ltm):
		var cb: Callable = Callable(self, &"_on_sound_event_emitted")
		if _connected_ltm.is_connected(&"sound_event_emitted", cb):
			_connected_ltm.disconnect(&"sound_event_emitted", cb)
	_connected_ltm = null
	_ltm_connected = false
	super._exit_tree()


func _on_became_hostile() -> void:
	_hound_state = HoundState.PATROL
	_state_timer = 0.0
	_pounce_elapsed = 0.0
	_pounce_vx = 0.0
	_passive_listen_timer = 0.0
	_prev_x_mode = x_mode
	_set_hostile_patrol_cycle()
	queue_redraw()


func _on_became_passive() -> void:
	_hound_state = HoundState.PATROL
	_state_timer = 0.0
	_pounce_elapsed = 0.0
	_pounce_vx = 0.0
	_passive_listen_timer = 0.0
	velocity.x = 0.0
	_prev_x_mode = x_mode
	_set_passive_cycle()
	queue_redraw()


func _on_fatal_damage(from_xdim_blast: bool) -> void:
	_hound_state = HoundState.PATROL
	_state_timer = 0.0
	queue_redraw()
	super._on_fatal_damage(from_xdim_blast)


func _physics_process(delta: float) -> void:
	if _dead or x_mode == XMode.DEAD:
		return
	_ensure_ltm_connected()
	_tick_common(delta)
	if _has_heard_event:
		_last_event_age += delta

	if _prev_x_mode == XMode.STAGGERED and x_mode != XMode.STAGGERED:
		_hound_state = HoundState.PATROL
		_state_timer = 0.0
		_pounce_elapsed = 0.0
		_pounce_vx = 0.0
		if x_mode == XMode.HOSTILE:
			_set_hostile_patrol_cycle()
		else:
			_set_passive_cycle()
		queue_redraw()
	_prev_x_mode = x_mode

	if x_mode == XMode.STAGGERED:
		velocity.x = move_toward(velocity.x, 0.0, GROUND_DECEL * delta)
		velocity.y = minf(velocity.y + get_gravity().y * delta, MAX_FALL_SPEED)
		move_and_slide()
		_enforce_safe_light_boundary(false)
		return

	if x_mode == XMode.PASSIVE:
		_process_passive(delta)
		return

	_process_hostile(delta)


func _process_passive(delta: float) -> void:
	_poll_latest_sound_if_patrol()
	if _passive_listen_timer > 0.0:
		_passive_listen_timer = maxf(0.0, _passive_listen_timer - delta)
		velocity.x = move_toward(velocity.x, 0.0, GROUND_DECEL * delta)
	else:
		_step_patrol_motion(move_speed * PATROL_SPEED_RATIO)
	velocity.y = minf(velocity.y + get_gravity().y * delta, MAX_FALL_SPEED)
	move_and_slide()
	if _enforce_safe_light_boundary(false):
		_patrol_dir = _facing_sign
		_apply_facing()


func _process_hostile(delta: float) -> void:
	match _hound_state:
		HoundState.PATROL:
			_poll_latest_sound_if_patrol()
			# Polling may immediately transition into TRIANGULATE_LOCK.
			if _hound_state == HoundState.TRIANGULATE_LOCK:
				velocity.x = 0.0
				velocity.y = minf(velocity.y + get_gravity().y * delta, MAX_FALL_SPEED)
				move_and_slide()
				_check_player_contact(CONTACT_DIST_PX)
				queue_redraw()
				return
			_step_patrol_motion(move_speed * 0.58)
			velocity.y = minf(velocity.y + get_gravity().y * delta, MAX_FALL_SPEED)
			move_and_slide()
			_check_player_contact(CONTACT_DIST_PX)

		HoundState.TRIANGULATE_LOCK:
			velocity.x = 0.0
			velocity.y = minf(velocity.y + get_gravity().y * delta, MAX_FALL_SPEED)
			move_and_slide()
			_check_player_contact(CONTACT_DIST_PX)
			_state_timer = maxf(0.0, _state_timer - delta)
			queue_redraw()
			if _state_timer <= 0.0:
				_launch_committed_pounce()

		HoundState.POUNCE:
			# STRICT NON-HOMING INVARIANT: never read player position or alter _pounce_vx / _committed_pounce_target.
			_pounce_elapsed += delta
			velocity.x = _pounce_vx
			velocity.y = minf(velocity.y + get_gravity().y * delta, MAX_FALL_SPEED)
			move_and_slide()
			_check_player_contact(CONTACT_DIST_PX)
			var rem_dx: float = _committed_pounce_target.x - global_position.x
			var passed_target: bool = _pounce_elapsed >= POUNCE_MIN_TARGET_SEC and (rem_dx * _pounce_start_dir_x <= POUNCE_REACH_EPS_PX)
			var landed: bool = _pounce_elapsed >= POUNCE_MIN_FLOOR_SEC and is_on_floor()
			var hit_wall: bool = is_on_wall()
			var timed_out: bool = _pounce_elapsed >= pounce_max_sec
			if passed_target or landed or hit_wall or timed_out:
				_enter_recover()

		HoundState.RECOVER:
			velocity.x = move_toward(velocity.x, 0.0, GROUND_DECEL * delta)
			velocity.y = minf(velocity.y + get_gravity().y * delta, MAX_FALL_SPEED)
			move_and_slide()
			_check_player_contact(CONTACT_DIST_PX)
			_state_timer = maxf(0.0, _state_timer - delta)
			if _state_timer <= 0.0:
				_hound_state = HoundState.PATROL
				_set_hostile_patrol_cycle()
				queue_redraw()


func _step_patrol_motion(speed: float) -> void:
	var offset_x: float = global_position.x - _home_pos.x
	if offset_x >= PATROL_HALF_SPAN:
		_patrol_dir = -1.0
	elif offset_x <= -PATROL_HALF_SPAN:
		_patrol_dir = 1.0
	elif is_on_wall():
		_patrol_dir = -_patrol_dir
	velocity.x = _patrol_dir * speed
	_facing_sign = _patrol_dir
	_apply_facing()


func _launch_committed_pounce() -> void:
	_committed_pounce_target = _last_heard_pos
	var dx: float = _committed_pounce_target.x - global_position.x
	var dir_x: float = 1.0 if dx >= 0.0 else -1.0
	var dist_x: float = absf(dx)
	_pounce_vx = dir_x * minf(pounce_speed, maxf(dist_x / POUNCE_DIVISOR_SEC, POUNCE_MIN_VX))
	_pounce_start_dir_x = dir_x
	_pounce_elapsed = 0.0
	_facing_sign = dir_x
	_apply_facing()
	velocity = Vector2(_pounce_vx, pounce_arc_vy)
	_hound_state = HoundState.POUNCE
	if _stepper != null:
		_stepper.set_locked_frame(FRAME_POUNCE)
	queue_redraw()


func _enter_recover() -> void:
	_hound_state = HoundState.RECOVER
	_state_timer = RECOVER_DURATION_SEC
	_pounce_elapsed = 0.0
	velocity.x = 0.0
	if _stepper != null:
		_stepper.set_locked_frame(FRAME_RECOVER)
	queue_redraw()


func notify_sound_event(world_pos: Vector2, intensity: float, kind: StringName) -> void:
	_handle_sound_event(world_pos, intensity, kind, 0.0)


func _on_sound_event_emitted(world_pos: Vector2, intensity: float, kind: StringName) -> void:
	_handle_sound_event(world_pos, intensity, kind, 0.0)


func _poll_latest_sound_if_patrol() -> void:
	if _hound_state != HoundState.PATROL:
		return
	var ltm: LightTrailManager = _get_light_trail_manager()
	if ltm == null or not is_instance_valid(ltm):
		return
	var ev: Dictionary = ltm.get_latest_sound_event(SOUND_POLL_MAX_AGE_SEC, global_position, hearing_range_px)
	if ev.is_empty():
		return
	var pos_val: Variant = ev.get("pos", Vector2.INF)
	if not (pos_val is Vector2):
		return
	var ev_pos: Vector2 = pos_val as Vector2
	var ev_intensity: float = float(ev.get("intensity", 0.0))
	var ev_age: float = float(ev.get("age", 0.0))
	var kind_val: Variant = ev.get("kind", &"")
	var ev_kind: StringName = kind_val as StringName if kind_val is StringName else StringName(str(kind_val))
	if not ev_pos.is_finite() or ev_intensity <= 0.0:
		return
	if _has_heard_event:
		var same_pos: bool = ev_pos.distance_squared_to(_last_heard_pos) <= SOUND_DEDUP_POS_EPS_SQ
		var same_kind: bool = ev_kind == _last_heard_kind
		var same_int: bool = absf(ev_intensity - _last_heard_intensity) <= 0.02
		var same_age: bool = absf(ev_age - _last_event_age) <= SOUND_DEDUP_AGE_EPS
		if same_pos and same_kind and same_int and same_age:
			return
	_handle_sound_event(ev_pos, ev_intensity, ev_kind, ev_age)


func _handle_sound_event(world_pos: Vector2, intensity: float, kind: StringName, ev_age: float) -> void:
	if _dead or x_mode == XMode.DEAD or x_mode == XMode.STAGGERED:
		return
	if not world_pos.is_finite() or intensity <= 0.0:
		return
	if world_pos.distance_squared_to(global_position) > hearing_range_px * hearing_range_px:
		return

	if x_mode == XMode.PASSIVE:
		_last_heard_pos = world_pos
		_last_heard_kind = kind
		_last_heard_intensity = intensity
		_has_heard_event = true
		_last_event_age = ev_age
		_facing_sign = 1.0 if world_pos.x >= global_position.x else -1.0
		_passive_listen_timer = PASSIVE_LISTEN_HOLD_SEC
		_apply_facing()
		return

	# HOSTILE priority rule: NEVER overwrite during POUNCE or RECOVER.
	if _hound_state == HoundState.POUNCE or _hound_state == HoundState.RECOVER:
		return
	if _hound_state == HoundState.TRIANGULATE_LOCK and intensity <= _last_heard_intensity:
		return

	var was_locked: bool = _hound_state == HoundState.TRIANGULATE_LOCK
	_last_heard_pos = world_pos
	_last_heard_kind = kind
	_last_heard_intensity = intensity
	_has_heard_event = true
	_last_event_age = ev_age
	_hound_state = HoundState.TRIANGULATE_LOCK
	_state_timer = lock_duration_sec
	velocity.x = 0.0
	_facing_sign = 1.0 if world_pos.x >= global_position.x else -1.0
	_apply_facing()
	if _stepper != null:
		_stepper.set_locked_frame(FRAME_LOCK)
	_play_xdim_cue(activation_cue, -9.0, 1.08 if was_locked else 1.0)
	queue_redraw()


func _ensure_ltm_connected() -> void:
	if _ltm_connected and _connected_ltm != null and is_instance_valid(_connected_ltm):
		return
	_ltm_connected = false
	_connected_ltm = null
	var ltm: LightTrailManager = _get_light_trail_manager()
	if ltm == null or not is_instance_valid(ltm):
		return
	var cb: Callable = Callable(self, &"_on_sound_event_emitted")
	if not ltm.is_connected(&"sound_event_emitted", cb):
		ltm.connect(&"sound_event_emitted", cb)
	_connected_ltm = ltm
	_ltm_connected = true


func _set_passive_cycle() -> void:
	if _stepper != null:
		_stepper.set_cycle(PackedInt32Array([0, 1]))


func _set_hostile_patrol_cycle() -> void:
	if _stepper != null:
		_stepper.set_cycle(PackedInt32Array([1, 2]))


func _apply_facing() -> void:
	if _sprite != null:
		_sprite.flip_h = _facing_sign < 0.0


func _draw() -> void:
	if _dead or _hound_state != HoundState.TRIANGULATE_LOCK:
		return
	var head_local: Vector2 = Vector2(ARC_HEAD_OFFSET.x * _facing_sign, ARC_HEAD_OFFSET.y)
	var target_local: Vector2 = _last_heard_pos - global_position
	var to_target: Vector2 = target_local - head_local
	var dist: float = to_target.length()
	if dist <= 4.0:
		return

	var dir: Vector2 = to_target / dist
	var perp: Vector2 = Vector2(-dir.y, dir.x)
	var ang: float = dir.angle()
	var t: float = 1.0 - clampf(_state_timer / maxf(lock_duration_sec, 0.01), 0.0, 1.0)
	var reduce_flash: bool = _is_reduce_flashing()
	var base_alpha: float = 0.26 if reduce_flash else (0.34 + 0.34 * t)
	var arc_col: Color = Color(0.86, 0.92, 0.90, base_alpha)
	var dim_col: Color = Color(0.76, 0.84, 0.82, base_alpha * 0.62)

	var spread: float = lerpf(0.62, 0.22, t)
	var r1: float = lerpf(56.0, 32.0, t)
	var r2: float = lerpf(86.0, 50.0, t)
	draw_arc(head_local, r1, ang - spread, ang + spread, 18, arc_col, 1.8)
	draw_arc(head_local, r2, ang - spread * 0.82, ang + spread * 0.82, 18, dim_col, 1.3)

	var ray_len: float = minf(dist, 220.0)
	var ray_end: Vector2 = head_local + dir * ray_len
	draw_line(head_local + dir * 20.0, ray_end, dim_col, 1.2)

	var tick_distances: PackedFloat32Array = PackedFloat32Array([r1, r2, minf(ray_len, 130.0)])
	for i: int in range(tick_distances.size()):
		var d: float = tick_distances[i]
		if d > ray_len + 2.0:
			continue
		var p: Vector2 = head_local + dir * d
		var half_tick: float = 5.0 if i < 2 else 4.0
		draw_line(p - perp * half_tick, p + perp * half_tick, arc_col, 1.4)

	var mark_pos: Vector2 = target_local if dist <= 360.0 else ray_end
	draw_circle(mark_pos, 3.5, arc_col)


func get_last_heard_pos() -> Vector2:
	return _last_heard_pos


func get_committed_pounce_target() -> Vector2:
	return _committed_pounce_target


func get_last_heard_kind() -> StringName:
	return _last_heard_kind


func is_pouncing() -> bool:
	return _hound_state == HoundState.POUNCE


func get_hound_state() -> HoundState:
	return _hound_state


func get_pounce_vx() -> float:
	return _pounce_vx
