class_name SegmentChoir
extends XDimensionCreature
## Aerial looping X-Dimension hunter (Compendium §4-§6, P5/P25/P26).
## Displays countable pale vulnerable segments during telegraph/stagger;
## pebbles stagger and drop it to melee-punishable height while still settling
## as recoverable pickups (receive_pebble_hit returns false).
## Strictly typed GDScript 2.0, zero coroutines.

enum ChoirState {
	LOOP_CRUISE,
	EXPOSE_TELEGRAPH,
	LOW_PASS_SWOOP,
	RECOVER_ASCEND,
	STAGGER_DROP,
}

const EXPOSE_TELEGRAPH_SEC: float = 0.55
const LOW_PASS_DURATION_SEC: float = 0.85
const RECOVER_DURATION_SEC: float = 0.65
const STAGGER_DROP_SEC: float = 2.1
const SWOOP_COOLDOWN_SEC: float = 2.4
const CONTACT_DIST_PX: float = 46.0
const NODE_CORE_COLOR: Color = Color(0.94, 0.97, 0.95, 0.96)
const NODE_OUTLINE_COLOR: Color = Color(0.05, 0.06, 0.06, 0.92)
const BRACE_LINE_COLOR: Color = Color(0.86, 0.92, 0.90, 0.78)

@export var orbit_rx: float = 165.0
@export var orbit_ry: float = 58.0
@export var swoop_drop_px: float = 140.0
@export var vulnerable_segment_count: int = 2

var choir_state: ChoirState = ChoirState.LOOP_CRUISE
var segments_exposed: bool = false

var _state_timer: float = 0.0
var _swoop_cooldown: float = SWOOP_COOLDOWN_SEC
var _loop_phase: float = 0.0
var _swoop_start_x: float = 0.0
var _swoop_target_x: float = 0.0
var _swoop_start_y: float = 0.0
var _swoop_bottom_y: float = 0.0
var _swoop_dir: float = 1.0


func _init() -> void:
	motion_mode = CharacterBody2D.MOTION_MODE_FLOATING
	creature_id = &"segment_choir"
	max_health = 75.0
	move_speed = 185.0
	light_reward = 16.0
	activation_cue = &"segment_rattle"
	passive_habit = PassiveHabit.PATROL
	passive_step_fps = 4.5
	hostile_step_fps = 9.0


func _on_creature_ready() -> void:
	motion_mode = CharacterBody2D.MOTION_MODE_FLOATING
	if _stepper != null:
		_stepper.set_cycle(PackedInt32Array([0, 1]))


func _on_became_hostile() -> void:
	choir_state = ChoirState.LOOP_CRUISE
	segments_exposed = false
	_state_timer = 0.0
	_swoop_cooldown = SWOOP_COOLDOWN_SEC
	if _stepper != null:
		_stepper.set_cycle(PackedInt32Array([0, 1]))
	queue_redraw()


func _on_became_passive() -> void:
	choir_state = ChoirState.LOOP_CRUISE
	segments_exposed = false
	_state_timer = 0.0
	_swoop_cooldown = SWOOP_COOLDOWN_SEC
	if _stepper != null:
		_stepper.set_cycle(PackedInt32Array([0, 1]))
	queue_redraw()


func _on_damaged(amount: float, _from_blast: bool) -> void:
	if segments_exposed or choir_state == ChoirState.STAGGER_DROP:
		health = maxf(0.0, health - 0.5 * amount)


func receive_pebble_hit(_damage: float, _pebble: Node = null) -> bool:
	if _dead or x_mode == XMode.DEAD:
		return false
	segments_exposed = true
	choir_state = ChoirState.STAGGER_DROP
	_state_timer = STAGGER_DROP_SEC
	_swoop_cooldown = SWOOP_COOLDOWN_SEC
	apply_stun(STAGGER_DROP_SEC)
	if _stepper != null:
		_stepper.set_locked_frame(5)
		var rim_strength: float = 0.42 if _is_reduce_flashing() else 0.85
		_stepper.set_telegraph_rim(HOSTILE_RIM_COLOR, rim_strength)
	_play_xdim_cue(&"segment_rattle", -7.0, 1.15)
	queue_redraw()
	return false


func _physics_process(delta: float) -> void:
	if _dead or x_mode == XMode.DEAD:
		return
	_tick_common(delta)

	if choir_state == ChoirState.STAGGER_DROP:
		_step_stagger_drop(delta)
	elif x_mode == XMode.STAGGERED:
		velocity = velocity.move_toward(Vector2.ZERO, 360.0 * delta)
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
	_loop_phase += delta * 1.05
	var offset := Vector2(sin(_loop_phase) * orbit_rx, sin(_loop_phase * 2.0) * orbit_ry * 0.65)
	var target: Vector2 = _home_pos + offset
	var desired: Vector2 = (target - global_position) * 2.8
	velocity = velocity.move_toward(desired.limit_length(move_speed * 0.72), 420.0 * delta)
	if _stepper != null:
		_stepper.set_cycle(PackedInt32Array([0, 1]))
	move_and_slide()
	_enforce_safe_light_boundary(true)


func _step_stagger_drop(delta: float) -> void:
	_state_timer = maxf(0.0, _state_timer - delta)
	var pl: PlayerFSM = _find_player()
	var target_y: float = (pl.global_position.y - 46.0) if (pl != null and is_instance_valid(pl)) else (_home_pos.y + swoop_drop_px * 0.7)
	velocity.x = move_toward(velocity.x, 0.0, 380.0 * delta)
	velocity.y = clampf((target_y - global_position.y) * 5.0, -move_speed, move_speed * 1.35)
	move_and_slide()
	_enforce_safe_light_boundary(true)
	queue_redraw()
	if _state_timer <= 0.0:
		segments_exposed = false
		if x_mode == XMode.HOSTILE:
			choir_state = ChoirState.RECOVER_ASCEND
			_state_timer = RECOVER_DURATION_SEC
		else:
			choir_state = ChoirState.LOOP_CRUISE
			_state_timer = 0.0
		if _stepper != null:
			_stepper.set_cycle(PackedInt32Array([0, 1]))
		_apply_mode_visuals()
		queue_redraw()


func _step_hostile(delta: float) -> void:
	_loop_phase += delta * 1.65
	var pl: PlayerFSM = _find_player()
	var has_pl: bool = pl != null and is_instance_valid(pl)
	var anchor: Vector2 = Vector2(pl.global_position.x, pl.global_position.y - swoop_drop_px) if has_pl else _home_pos

	match choir_state:
		ChoirState.LOOP_CRUISE:
			_swoop_cooldown = maxf(0.0, _swoop_cooldown - delta)
			var offset := Vector2(sin(_loop_phase) * orbit_rx, sin(_loop_phase * 2.0) * orbit_ry * 0.45)
			var desired: Vector2 = ((anchor + offset) - global_position) * 3.4
			velocity = velocity.move_toward(desired.limit_length(move_speed), 520.0 * delta)
			if _stepper != null:
				_stepper.set_cycle(PackedInt32Array([0, 1]))
			if _swoop_cooldown <= 0.0:
				_enter_expose_telegraph()
		ChoirState.EXPOSE_TELEGRAPH:
			_state_timer = maxf(0.0, _state_timer - delta)
			velocity = velocity.move_toward(Vector2.ZERO, 480.0 * delta)
			if has_pl:
				var dx: float = pl.global_position.x - global_position.x
				if absf(dx) > 4.0:
					_facing_sign = 1.0 if dx >= 0.0 else -1.0
					if _sprite != null:
						_sprite.flip_h = _facing_sign < 0.0
			queue_redraw()
			if _state_timer <= 0.0:
				_enter_low_pass_swoop(pl if has_pl else null)
		ChoirState.LOW_PASS_SWOOP:
			_state_timer = maxf(0.0, _state_timer - delta)
			var t: float = 1.0 - clampf(_state_timer / LOW_PASS_DURATION_SEC, 0.0, 1.0)
			var tx: float = lerpf(_swoop_start_x, _swoop_target_x, t)
			var ty: float = lerpf(_swoop_start_y, _swoop_bottom_y, sin(t * PI))
			var safe_dt: float = maxf(delta, 0.001)
			velocity = ((Vector2(tx, ty) - global_position) / safe_dt).limit_length(move_speed * 2.1)
			queue_redraw()
			if _state_timer <= 0.0:
				choir_state = ChoirState.RECOVER_ASCEND
				segments_exposed = false
				_state_timer = RECOVER_DURATION_SEC
				if _stepper != null:
					_stepper.set_cycle(PackedInt32Array([0, 1]))
				_apply_mode_visuals()
				queue_redraw()
		ChoirState.RECOVER_ASCEND:
			_state_timer = maxf(0.0, _state_timer - delta)
			var rec_desired: Vector2 = (anchor - global_position) * 3.0
			velocity = velocity.move_toward(rec_desired.limit_length(move_speed * 1.15), 500.0 * delta)
			if _stepper != null:
				_stepper.set_cycle(PackedInt32Array([0, 1]))
			if _state_timer <= 0.0:
				choir_state = ChoirState.LOOP_CRUISE
				_swoop_cooldown = SWOOP_COOLDOWN_SEC
		_:
			choir_state = ChoirState.LOOP_CRUISE

	move_and_slide()
	_enforce_safe_light_boundary(true)
	_check_player_contact(CONTACT_DIST_PX)


func _enter_expose_telegraph() -> void:
	choir_state = ChoirState.EXPOSE_TELEGRAPH
	segments_exposed = true
	_state_timer = EXPOSE_TELEGRAPH_SEC
	_play_xdim_cue(&"segment_rattle", -8.0, 1.02)
	if _stepper != null:
		_stepper.set_locked_frame(4)
		var rim_strength: float = 0.42 if _is_reduce_flashing() else 0.85
		_stepper.set_telegraph_rim(HOSTILE_RIM_COLOR, rim_strength)
	queue_redraw()


func _enter_low_pass_swoop(pl: PlayerFSM) -> void:
	var target_px: float = pl.global_position.x if pl != null else (_home_pos.x + _facing_sign * 140.0)
	_swoop_dir = 1.0 if target_px >= global_position.x else -1.0
	_swoop_start_x = global_position.x
	_swoop_target_x = target_px + _swoop_dir * 140.0
	_swoop_start_y = global_position.y
	_swoop_bottom_y = (pl.global_position.y - 34.0) if pl != null else (_home_pos.y + swoop_drop_px * 0.65)
	choir_state = ChoirState.LOW_PASS_SWOOP
	_state_timer = LOW_PASS_DURATION_SEC
	segments_exposed = true
	if _stepper != null:
		_stepper.set_cycle(PackedInt32Array([2, 3]))
	queue_redraw()


func _draw() -> void:
	if _dead or x_mode == XMode.DEAD:
		return
	if not segments_exposed and choir_state != ChoirState.STAGGER_DROP:
		return
	var count: int = maxi(vulnerable_segment_count, 1)
	var spacing: float = 26.0
	if count > 1:
		var half_span: float = float(count - 1) * 0.5 * spacing
		draw_line(Vector2(-half_span, 2.0), Vector2(half_span, 2.0), NODE_OUTLINE_COLOR, 4.0)
		draw_line(Vector2(-half_span, 2.0), Vector2(half_span, 2.0), BRACE_LINE_COLOR, 1.5)
	for i: int in range(count):
		var ox: float = (float(i) - float(count - 1) * 0.5) * spacing * _facing_sign
		var pos := Vector2(ox, 2.0)
		draw_circle(pos, 11.0, NODE_OUTLINE_COLOR)
		draw_circle(pos, 8.0, NODE_CORE_COLOR)
		draw_arc(pos, 12.5, 0.0, TAU, 16, HOSTILE_RIM_COLOR, 1.5)
		draw_line(pos + Vector2(-4.0, 0.0), pos + Vector2(4.0, 0.0), NODE_OUTLINE_COLOR, 1.5)


func are_segments_exposed() -> bool:
	return segments_exposed


func get_vulnerable_segment_count() -> int:
	return vulnerable_segment_count


func is_stagger_dropped() -> bool:
	return choir_state == ChoirState.STAGGER_DROP


func get_choir_state() -> ChoirState:
	return choir_state
