class_name HollowDiver
extends XDimensionCreature
## Vertical shaft eel ambusher in X-Dimension (Compendium §3.2, P16/P22/P23).
## Passive coils inside vertical shaft bounds outside safe Light.
## Hostile locks the player's PREVIOUS position, renders a clear path-shadow and
## ripple preview, dives straight through without homing, rebounds off the opposite
## shaft surface, and pauses in a punishable rebound state (1.4x damage).
## Strictly typed GDScript 2.0, zero coroutines.

enum DiverState {
	STALK_PATROL,
	DIVE_PREVIEW,
	DIVE,
	REBOUND_PAUSE,
	REPOSITION,
}

const PATROL_COOLDOWN_SEC: float = 1.40
const DETECT_RANGE_PX: float = 560.0
const CONTACT_DIST_PX: float = 44.0
const PREVIEW_LINE_COL: Color = Color(0.92, 0.96, 0.94, 0.85)
const PREVIEW_SHADOW_COL: Color = Color(0.05, 0.06, 0.06, 0.58)
const REBOUND_PUNISH_BONUS: float = 0.40

@export var shaft_top_y: float = 160.0
@export var shaft_bottom_y: float = 640.0
@export var dive_speed: float = 540.0
@export var preview_duration: float = 0.58
@export var rebound_pause_sec: float = 1.15

var diver_state: DiverState = DiverState.STALK_PATROL

var _state_timer: float = 0.0
var _cooldown_timer: float = 0.65
var _coil_phase: float = 0.0
var _preview_target: Vector2 = Vector2.ZERO
var _rebound_target: Vector2 = Vector2.ZERO
var _dive_dir: Vector2 = Vector2.DOWN
var _dive_count: int = 0
var _anchor_y_top: bool = true


func _init() -> void:
	motion_mode = CharacterBody2D.MOTION_MODE_FLOATING
	creature_id = &"hollow_diver"
	max_health = 70.0
	move_speed = 165.0
	light_reward = 16.0
	knockback_resistance = 0.20
	activation_cue = &"stone_scrape"
	passive_habit = PassiveHabit.PATROL
	passive_step_fps = 4.0
	hostile_step_fps = 9.0


func _on_creature_ready() -> void:
	motion_mode = CharacterBody2D.MOTION_MODE_FLOATING
	if _stepper != null:
		_stepper.set_cycle(PackedInt32Array([0, 1]))
	queue_redraw()


func _on_became_hostile() -> void:
	diver_state = DiverState.STALK_PATROL
	_cooldown_timer = 0.25
	_state_timer = 0.0
	queue_redraw()


func _on_became_passive() -> void:
	diver_state = DiverState.STALK_PATROL
	_state_timer = 0.0
	if _stepper != null:
		_stepper.set_cycle(PackedInt32Array([0, 1]))
	queue_redraw()


func _on_damaged(amount: float, _from_blast: bool) -> void:
	if diver_state == DiverState.REBOUND_PAUSE:
		health = maxf(0.0, health - amount * REBOUND_PUNISH_BONUS)


func _physics_process(delta: float) -> void:
	if _dead or x_mode == XMode.DEAD:
		return
	_tick_common(delta)

	if x_mode == XMode.STAGGERED:
		velocity = velocity.move_toward(Vector2.ZERO, 300.0 * delta)
		if _stepper != null:
			_stepper.set_locked_frame(4)
		move_and_slide()
		_enforce_safe_light_boundary(true)
	elif x_mode == XMode.PASSIVE:
		_step_passive(delta)
	elif x_mode == XMode.HOSTILE:
		_step_hostile(delta)

	queue_redraw()


func _step_passive(delta: float) -> void:
	_coil_phase += delta * 1.25
	var target := Vector2(
		_home_pos.x + sin(_coil_phase * 1.1) * 26.0,
		clampf(_home_pos.y + sin(_coil_phase * 0.7) * 52.0, shaft_top_y, shaft_bottom_y)
	)
	velocity = ((target - global_position) * 2.4).limit_length(move_speed * 0.55)
	if _stepper != null:
		_stepper.set_cycle(PackedInt32Array([0, 1]))
	move_and_slide()
	_enforce_safe_light_boundary(true)


func _step_hostile(delta: float) -> void:
	var pl: PlayerFSM = _find_player()
	var has_pl: bool = pl != null and is_instance_valid(pl)

	match diver_state:
		DiverState.STALK_PATROL:
			_cooldown_timer = maxf(0.0, _cooldown_timer - delta)
			_coil_phase += delta * 1.8
			var patrol_y: float = shaft_top_y + 28.0 if _anchor_y_top else shaft_bottom_y - 28.0
			var target := Vector2(_home_pos.x + sin(_coil_phase) * 34.0, patrol_y)
			velocity = ((target - global_position) * 2.8).limit_length(move_speed)
			if _stepper != null:
				_stepper.set_cycle(PackedInt32Array([0, 1]))
			if _cooldown_timer <= 0.0 and has_pl and global_position.distance_to(pl.global_position) <= DETECT_RANGE_PX:
				_begin_dive_preview(pl.global_position + Vector2(0.0, -28.0))
		DiverState.DIVE_PREVIEW:
			_state_timer = maxf(0.0, _state_timer - delta)
			velocity = velocity.move_toward(Vector2.ZERO, 520.0 * delta)
			if _state_timer <= 0.0:
				diver_state = DiverState.DIVE
				_state_timer = 1.6
				_dive_count += 1
				if _stepper != null:
					_stepper.set_locked_frame(3)
		DiverState.DIVE:
			_state_timer = maxf(0.0, _state_timer - delta)
			velocity = _dive_dir * dive_speed
			move_and_slide()
			_check_player_contact(CONTACT_DIST_PX)
			var hit_bound: bool = false
			if _dive_dir.y >= 0.0 and global_position.y >= _rebound_target.y:
				hit_bound = true
			elif _dive_dir.y < 0.0 and global_position.y <= _rebound_target.y:
				hit_bound = true
			if hit_bound or _state_timer <= 0.0 or global_position.distance_to(_rebound_target) <= 28.0 or is_on_wall() or is_on_floor() or is_on_ceiling():
				diver_state = DiverState.REBOUND_PAUSE
				_state_timer = rebound_pause_sec
				velocity = Vector2.ZERO
				_anchor_y_top = not _anchor_y_top
				_play_xdim_cue(&"stone_scrape", -6.0, 0.88)
				if _stepper != null:
					_stepper.set_locked_frame(4)
					_stepper.set_telegraph_rim(HOSTILE_RIM_COLOR, 0.45 if _is_reduce_flashing() else 0.90)
			return
		DiverState.REBOUND_PAUSE:
			_state_timer = maxf(0.0, _state_timer - delta)
			velocity = Vector2.ZERO
			if _state_timer <= 0.0:
				diver_state = DiverState.REPOSITION
				_state_timer = 0.95
				if _stepper != null:
					_stepper.set_locked_frame(5)
				_apply_mode_visuals()
		DiverState.REPOSITION:
			_state_timer = maxf(0.0, _state_timer - delta)
			var dest_y: float = shaft_top_y + 28.0 if _anchor_y_top else shaft_bottom_y - 28.0
			var dest := Vector2(_home_pos.x, dest_y)
			velocity = ((dest - global_position) * 2.8).limit_length(move_speed * 1.1)
			if global_position.distance_to(dest) <= 26.0 or _state_timer <= 0.0:
				diver_state = DiverState.STALK_PATROL
				_cooldown_timer = PATROL_COOLDOWN_SEC

	move_and_slide()
	_enforce_safe_light_boundary(true)
	if diver_state != DiverState.REBOUND_PAUSE:
		_check_player_contact(CONTACT_DIST_PX)


func _begin_dive_preview(locked_player_pos: Vector2) -> void:
	_preview_target = locked_player_pos
	var delta_p: Vector2 = _preview_target - global_position
	if absf(delta_p.y) < 40.0:
		delta_p.y = 140.0 if _anchor_y_top else -140.0
	_dive_dir = delta_p.normalized()
	var end_y: float = shaft_bottom_y if _dive_dir.y >= 0.0 else shaft_top_y
	var t_end: float = (end_y - global_position.y) / _dive_dir.y if absf(_dive_dir.y) > 0.001 else 1.0
	t_end = clampf(t_end, 40.0, 900.0)
	_rebound_target = global_position + _dive_dir * t_end
	diver_state = DiverState.DIVE_PREVIEW
	_state_timer = preview_duration
	_play_xdim_cue(&"dry_click", -8.0, 1.08)
	if _stepper != null:
		_stepper.set_locked_frame(2)
		_stepper.set_telegraph_rim(HOSTILE_RIM_COLOR, 0.35 if _is_reduce_flashing() else 0.85)


func _draw() -> void:
	if _dead or x_mode == XMode.DEAD:
		return
	if diver_state == DiverState.DIVE_PREVIEW:
		var end_l: Vector2 = _rebound_target - global_position
		var tgt_l: Vector2 = _preview_target - global_position
		draw_line(Vector2.ZERO, end_l, PREVIEW_SHADOW_COL, 14.0)
		draw_line(Vector2.ZERO, end_l, PREVIEW_LINE_COL, 2.2)
		var pulse_t: float = 1.0 - clampf(_state_timer / maxf(preview_duration, 0.01), 0.0, 1.0)
		draw_arc(tgt_l, lerpf(36.0, 14.0, pulse_t), 0.0, TAU, 18, PREVIEW_LINE_COL, 2.0)
		draw_arc(end_l, 16.0 + 10.0 * pulse_t, 0.0, TAU, 16, PREVIEW_LINE_COL, 1.6)
	elif diver_state == DiverState.REBOUND_PAUSE:
		draw_arc(Vector2.ZERO, 38.0, 0.0, TAU, 20, PREVIEW_LINE_COL, 2.2)


func get_diver_state() -> int:
	return int(diver_state)


func is_preview_active() -> bool:
	return diver_state == DiverState.DIVE_PREVIEW


func is_in_rebound_pause() -> bool:
	return diver_state == DiverState.REBOUND_PAUSE


func get_preview_target() -> Vector2:
	return _preview_target


func get_dive_count() -> int:
	return _dive_count
