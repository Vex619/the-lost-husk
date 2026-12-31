class_name SeamEater
extends XDimensionCreature
## Architectural seam-ambush predator for the X-Dimension (Compendium §4-§6, §10).
## Glides along a configurable world-space seam line, telegraphs a directional
## fracture tell, snaps off the seam within ±45 degrees of strike_normal, then
## cleanly retreats back to its snap origin and pauses for a punishable recover.
## Strictly typed GDScript 2.0, zero coroutines.

enum SeamState {
	SEAM_GLIDE,
	CRACK_TELL,
	SNAP,
	RETREAT,
	RECOVER,
}

const PASSIVE_SPEED_RATIO: float = 0.52
const HOSTILE_ALONG_RANGE_PX: float = 135.0
const HOSTILE_NORMAL_MIN_PX: float = -20.0
const HOSTILE_NORMAL_EXTRA_PX: float = 35.0
const SNAP_MAX_ANGLE_RAD: float = PI * 0.25
const RECOVER_DURATION_SEC: float = 0.55
const CONTACT_DIST_PX: float = 44.0
const STAGGER_DAMP: float = 680.0
const STALK_STOP_EPS_PX: float = 4.0

const FRAME_STALK: int = 2
const FRAME_TELL: int = 3
const FRAME_SNAP: int = 4
const FRAME_RETREAT: int = 5

@export var seam_axis: Vector2 = Vector2.RIGHT
@export var seam_span_px: float = 180.0
@export var strike_normal: Vector2 = Vector2.UP
@export var snap_distance_px: float = 150.0
@export var crack_tell_sec: float = 0.50
@export var snap_duration_sec: float = 0.22
@export var retreat_duration_sec: float = 0.65

var _seam_state: SeamState = SeamState.SEAM_GLIDE
var _seam_anchor: Vector2 = Vector2.ZERO
var _axis: Vector2 = Vector2.RIGHT
var _normal: Vector2 = Vector2.UP
var _glide_dir: float = 1.0
var _snap_origin: Vector2 = Vector2.ZERO
var _snap_dir: Vector2 = Vector2.UP
var _retreat_start: Vector2 = Vector2.ZERO
var _state_timer: float = 0.0
var _snap_elapsed: float = 0.0
var _retreat_elapsed: float = 0.0
var _attack_cooldown: float = 0.0
var _prev_x_mode: XMode = XMode.PASSIVE


func _init() -> void:
	creature_id = &"seam_eater"
	max_health = 65.0
	move_speed = 135.0
	light_reward = 15.0
	activation_cue = &"stone_scrape"
	passive_habit = PassiveHabit.PATROL
	motion_mode = CharacterBody2D.MOTION_MODE_FLOATING


func _on_creature_ready() -> void:
	motion_mode = CharacterBody2D.MOTION_MODE_FLOATING
	_seam_anchor = global_position
	_axis = seam_axis.normalized() if seam_axis.length_squared() > 0.0001 else Vector2.RIGHT
	_normal = strike_normal.normalized() if strike_normal.length_squared() > 0.0001 else Vector2.UP
	_snap_dir = _normal
	_snap_origin = _seam_anchor
	_glide_dir = 1.0
	_prev_x_mode = x_mode
	_apply_seam_visual_rotation()
	_set_passive_cycle()
	queue_redraw()


func _on_became_hostile() -> void:
	_seam_state = SeamState.SEAM_GLIDE
	_state_timer = 0.0
	_snap_elapsed = 0.0
	_retreat_elapsed = 0.0
	_attack_cooldown = 0.0
	_prev_x_mode = x_mode
	if _stepper != null:
		_stepper.set_locked_frame(FRAME_STALK)
	queue_redraw()


func _on_became_passive() -> void:
	_seam_state = SeamState.SEAM_GLIDE
	_state_timer = 0.0
	_snap_elapsed = 0.0
	_retreat_elapsed = 0.0
	_attack_cooldown = 0.0
	velocity = Vector2.ZERO
	var clamped_along: float = clampf((global_position - _seam_anchor).dot(_axis), -seam_span_px, seam_span_px)
	global_position = _seam_anchor + _axis * clamped_along
	_prev_x_mode = x_mode
	_set_passive_cycle()
	queue_redraw()


func _on_fatal_damage(from_xdim_blast: bool) -> void:
	_seam_state = SeamState.SEAM_GLIDE
	_state_timer = 0.0
	queue_redraw()
	super._on_fatal_damage(from_xdim_blast)


func _physics_process(delta: float) -> void:
	if _dead or x_mode == XMode.DEAD:
		return
	_tick_common(delta)
	_attack_cooldown = maxf(0.0, _attack_cooldown - delta)

	if _prev_x_mode == XMode.STAGGERED and x_mode != XMode.STAGGERED:
		var seam_proj: Vector2 = _project_clamped_to_seam(global_position)
		if x_mode == XMode.HOSTILE:
			if global_position.distance_squared_to(seam_proj) > 9.0:
				_snap_origin = seam_proj
				_enter_retreat()
			else:
				_seam_state = SeamState.SEAM_GLIDE
				if _stepper != null:
					_stepper.set_locked_frame(FRAME_STALK)
		else:
			global_position = seam_proj
			_seam_state = SeamState.SEAM_GLIDE
			_set_passive_cycle()
	_prev_x_mode = x_mode

	if x_mode == XMode.STAGGERED:
		velocity = velocity.move_toward(Vector2.ZERO, STAGGER_DAMP * delta)
		move_and_slide()
		_enforce_safe_light_boundary(false)
		queue_redraw()
		return

	if x_mode == XMode.PASSIVE:
		_process_passive(delta)
		queue_redraw()
		return

	_process_hostile(delta)
	queue_redraw()


func _process_passive(_delta: float) -> void:
	var along: float = (global_position - _seam_anchor).dot(_axis)
	if along >= seam_span_px:
		_glide_dir = -1.0
	elif along <= -seam_span_px:
		_glide_dir = 1.0
	velocity = _axis * (_glide_dir * move_speed * PASSIVE_SPEED_RATIO)
	_facing_sign = _glide_dir
	_apply_facing()
	move_and_slide()
	var clamped_pos: Vector2 = _project_clamped_to_seam(global_position)
	global_position = clamped_pos
	if _enforce_safe_light_boundary(false):
		var after_clamp: Vector2 = _project_clamped_to_seam(global_position)
		if not _is_point_inside_safe_light(after_clamp, boundary_padding_px - 2.0):
			global_position = after_clamp
		_glide_dir = _facing_sign
		_apply_facing()


func _process_hostile(delta: float) -> void:
	match _seam_state:
		SeamState.SEAM_GLIDE:
			if _stepper != null:
				_stepper.set_locked_frame(FRAME_STALK)
			var pl: PlayerFSM = _find_player()
			if pl != null and is_instance_valid(pl):
				var cur_along: float = (global_position - _seam_anchor).dot(_axis)
				var desired_along: float = clampf((pl.global_position - _seam_anchor).dot(_axis), -seam_span_px, seam_span_px)
				var step_delta: float = desired_along - cur_along
				if absf(step_delta) > STALK_STOP_EPS_PX:
					var dir_sign: float = 1.0 if step_delta >= 0.0 else -1.0
					velocity = _axis * (dir_sign * move_speed)
					_facing_sign = dir_sign
					_apply_facing()
					move_and_slide()
				else:
					velocity = Vector2.ZERO
				global_position = _project_clamped_to_seam(global_position)

				var rel: Vector2 = pl.global_position - global_position
				var along_delta: float = rel.dot(_axis)
				var normal_delta: float = rel.dot(_normal)
				var in_along: bool = absf(along_delta) <= HOSTILE_ALONG_RANGE_PX
				var in_normal: bool = normal_delta >= HOSTILE_NORMAL_MIN_PX and normal_delta <= snap_distance_px + HOSTILE_NORMAL_EXTRA_PX
				if _attack_cooldown <= 0.0 and in_along and in_normal:
					_begin_crack_tell(pl.global_position)
			else:
				velocity = Vector2.ZERO
			_check_player_contact(CONTACT_DIST_PX)

		SeamState.CRACK_TELL:
			velocity = Vector2.ZERO
			_state_timer = maxf(0.0, _state_timer - delta)
			_check_player_contact(CONTACT_DIST_PX)
			if _state_timer <= 0.0:
				_seam_state = SeamState.SNAP
				_state_timer = snap_duration_sec
				_snap_elapsed = 0.0
				if _stepper != null:
					_stepper.set_locked_frame(FRAME_SNAP)

		SeamState.SNAP:
			_snap_elapsed += delta
			var dur: float = maxf(snap_duration_sec, 0.01)
			var t: float = clampf(_snap_elapsed / dur, 0.0, 1.0)
			var snap_speed: float = snap_distance_px / dur
			velocity = _snap_dir * snap_speed
			move_and_slide()
			var traveled: float = (global_position - _snap_origin).dot(_snap_dir)
			if traveled > snap_distance_px:
				global_position = _snap_origin + _snap_dir * snap_distance_px
			_check_player_contact(CONTACT_DIST_PX)
			if t >= 1.0 or traveled >= snap_distance_px:
				_enter_retreat()

		SeamState.RETREAT:
			_retreat_elapsed += delta
			var dur_r: float = maxf(retreat_duration_sec, 0.01)
			var tr: float = clampf(_retreat_elapsed / dur_r, 0.0, 1.0)
			var ease_t: float = 1.0 - (1.0 - tr) * (1.0 - tr)
			var target_pos: Vector2 = _retreat_start.lerp(_snap_origin, ease_t)
			if delta > 0.0:
				velocity = (target_pos - global_position) / delta
			global_position = target_pos
			if tr >= 1.0:
				global_position = _snap_origin
				velocity = Vector2.ZERO
				_seam_state = SeamState.RECOVER
				_state_timer = RECOVER_DURATION_SEC
				_attack_cooldown = RECOVER_DURATION_SEC
				if _stepper != null:
					_stepper.set_locked_frame(FRAME_RETREAT)

		SeamState.RECOVER:
			velocity = Vector2.ZERO
			_state_timer = maxf(0.0, _state_timer - delta)
			if _state_timer <= 0.0:
				_seam_state = SeamState.SEAM_GLIDE
				_attack_cooldown = 0.0
				if _stepper != null:
					_stepper.set_locked_frame(FRAME_STALK)


func _begin_crack_tell(player_world_pos: Vector2) -> void:
	_snap_origin = _project_clamped_to_seam(global_position)
	global_position = _snap_origin
	var to_player: Vector2 = player_world_pos - _snap_origin
	var raw_dir: Vector2 = to_player.normalized() if to_player.length_squared() > 0.001 else _normal
	var base_angle: float = _normal.angle()
	var signed_off: float = clampf(wrapf(raw_dir.angle() - base_angle, -PI, PI), -SNAP_MAX_ANGLE_RAD, SNAP_MAX_ANGLE_RAD)
	_snap_dir = Vector2.from_angle(base_angle + signed_off).normalized()
	_facing_sign = 1.0 if _snap_dir.dot(_axis) >= 0.0 else -1.0
	_apply_facing()
	velocity = Vector2.ZERO
	_seam_state = SeamState.CRACK_TELL
	_state_timer = crack_tell_sec
	if _stepper != null:
		_stepper.set_locked_frame(FRAME_TELL)
	_play_xdim_cue(activation_cue, -8.5, 1.0)


func _enter_retreat() -> void:
	_retreat_start = global_position
	_retreat_elapsed = 0.0
	_state_timer = retreat_duration_sec
	_seam_state = SeamState.RETREAT
	if _stepper != null:
		_stepper.set_locked_frame(FRAME_RETREAT)


func _project_clamped_to_seam(world_pos: Vector2) -> Vector2:
	var along: float = clampf((world_pos - _seam_anchor).dot(_axis), -seam_span_px, seam_span_px)
	return _seam_anchor + _axis * along


func _set_passive_cycle() -> void:
	if _stepper != null:
		_stepper.set_cycle(PackedInt32Array([0, 1]))


func _apply_facing() -> void:
	if _sprite != null:
		_sprite.flip_h = _facing_sign < 0.0


func _apply_seam_visual_rotation() -> void:
	if _sprite != null:
		_sprite.rotation = _normal.angle() + PI * 0.5


func _draw() -> void:
	if _dead:
		return
	var anchor_local: Vector2 = _seam_anchor - global_position
	var seam_a: Vector2 = anchor_local - _axis * seam_span_px
	var seam_b: Vector2 = anchor_local + _axis * seam_span_px
	var seam_glow: Color = Color(0.76, 0.82, 0.80, 0.14)
	var seam_core: Color = Color(0.80, 0.86, 0.84, 0.34)
	draw_line(seam_a, seam_b, seam_glow, 4.0)
	draw_line(seam_a, seam_b, seam_core, 1.5)

	# Crisp deterministic architectural crack ticks along the seam.
	var tick_count: int = 5
	for i: int in range(tick_count):
		var frac: float = lerpf(-0.75, 0.75, float(i) / float(tick_count - 1))
		var base_p: Vector2 = anchor_local + _axis * (seam_span_px * frac)
		var sign_n: float = 1.0 if (i % 2 == 0) else -1.0
		var tip_p: Vector2 = base_p + _normal * (5.0 * sign_n) + _axis * 4.0
		draw_line(base_p, tip_p, seam_core, 1.0)

	if _seam_state == SeamState.CRACK_TELL or _seam_state == SeamState.SNAP:
		var origin_local: Vector2 = _snap_origin - global_position
		var tip_local: Vector2 = origin_local + _snap_dir * snap_distance_px
		var reduce_flash: bool = _is_reduce_flashing()
		var t: float = 1.0
		if _seam_state == SeamState.CRACK_TELL:
			t = 1.0 - clampf(_state_timer / maxf(crack_tell_sec, 0.01), 0.0, 1.0)
		var max_alpha: float = 0.56 if reduce_flash else 0.88
		var guide_col: Color = Color(0.86, 0.92, 0.90, max_alpha * 0.35)
		var bright_col: Color = Color(0.92, 0.97, 0.96, max_alpha * (0.65 + 0.35 * t))
		var perp: Vector2 = Vector2(-_snap_dir.y, _snap_dir.x)
		var active_len: float = snap_distance_px * (lerpf(0.32, 1.0, t) if _seam_state == SeamState.CRACK_TELL else 1.0)
		var active_end: Vector2 = origin_local + _snap_dir * active_len

		draw_line(origin_local, tip_local, guide_col, 1.4)
		draw_line(origin_local, active_end, bright_col, 3.2 if _seam_state == SeamState.SNAP else 2.2)
		var mid_p: Vector2 = origin_local + _snap_dir * (active_len * 0.55)
		draw_line(mid_p, mid_p + perp * 7.0 - _snap_dir * 8.0, bright_col, 1.3)
		draw_line(mid_p, mid_p - perp * 7.0 - _snap_dir * 8.0, bright_col, 1.3)
		draw_circle(tip_local, 3.5, bright_col)


func get_seam_anchor() -> Vector2:
	return _seam_anchor


func is_snapping() -> bool:
	return _seam_state == SeamState.SNAP


func is_retreating() -> bool:
	return _seam_state == SeamState.RETREAT


func get_seam_state() -> SeamState:
	return _seam_state
