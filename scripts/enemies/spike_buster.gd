class_name SpikeBuster
extends XDimensionCreature
## Grounded mineral crawler (Compendium §4-§6, P6/P14/P22).
## Inflates, anchors, and emits an 8-ray radial spike burst.
## On fatal damage, enters a delayed death fuse (death_rattle) whose detonation
## damages both the player and nearby X-Dimension creatures.
## Strictly typed GDScript 2.0, zero coroutines.

enum BusterState {
	CRAWL,
	INFLATE_ANCHOR,
	RADIAL_BURST,
	RECOVER,
	DEATH_FUSE,
	DETONATED,
}

const PATROL_HALF_WIDTH_PX: float = 110.0
const INFLATE_SEC: float = 0.65
const BURST_SEC: float = 0.22
const RECOVER_SEC: float = 0.95
const CONTACT_DIST_PX: float = 44.0
const BLAST_KNOCKBACK_PX: float = 260.0
const GRAVITY_FALLBACK: float = 980.0
const SPIKE_RAY_COUNT: int = 8
const BODY_CENTER_OFFSET: Vector2 = Vector2(0.0, -28.0)
const SPIKE_CORE_COLOR: Color = Color(0.92, 0.96, 0.94, 0.96)
const SPIKE_OUTLINE_COLOR: Color = Color(0.05, 0.06, 0.06, 0.92)

@export var attack_range_px: float = 210.0
@export var burst_radius_px: float = 135.0
@export var death_blast_radius_px: float = 195.0
@export var death_blast_enemy_damage: float = 55.0
@export var death_fuse_sec: float = 0.85

var buster_state: BusterState = BusterState.CRAWL

var _state_timer: float = 0.0
var _patrol_dir: float = 1.0
var _burst_damage_done: bool = false
var _last_blast_hits: int = 0
var _fuse_elapsed: float = 0.0


func _init() -> void:
	motion_mode = CharacterBody2D.MOTION_MODE_GROUNDED
	creature_id = &"spike_buster"
	max_health = 85.0
	move_speed = 88.0
	light_reward = 18.0
	knockback_resistance = 0.45
	activation_cue = &"low_inhale"
	passive_habit = PassiveHabit.SLEEP
	passive_step_fps = 4.5
	hostile_step_fps = 9.0


func _on_creature_ready() -> void:
	motion_mode = CharacterBody2D.MOTION_MODE_GROUNDED
	if _stepper != null:
		_stepper.set_cycle(PackedInt32Array([0, 1]))


func _on_became_hostile() -> void:
	if buster_state == BusterState.DEATH_FUSE or buster_state == BusterState.DETONATED:
		return
	buster_state = BusterState.CRAWL
	_state_timer = 0.0
	_burst_damage_done = false
	if _stepper != null:
		_stepper.set_locked_frame(2)
	queue_redraw()


func _on_became_passive() -> void:
	if buster_state == BusterState.DEATH_FUSE or buster_state == BusterState.DETONATED:
		return
	buster_state = BusterState.CRAWL
	_state_timer = 0.0
	_burst_damage_done = false
	if _stepper != null:
		_stepper.set_cycle(PackedInt32Array([0, 1]))
	queue_redraw()


func take_damage(amount: float, from_xdim_blast: bool = false) -> void:
	if _dead or x_mode == XMode.DEAD or buster_state == BusterState.DEATH_FUSE or buster_state == BusterState.DETONATED:
		return
	super.take_damage(amount, from_xdim_blast)


func _on_fatal_damage(_from_blast: bool) -> void:
	if _dead or buster_state == BusterState.DEATH_FUSE or buster_state == BusterState.DETONATED:
		return
	buster_state = BusterState.DEATH_FUSE
	_state_timer = maxf(death_fuse_sec, 0.05)
	_fuse_elapsed = 0.0
	velocity.x = 0.0
	_play_xdim_cue(&"death_rattle", -4.0, 1.0)
	if _stepper != null:
		_stepper.set_locked_frame(5)
		var rim_strength: float = 0.35 if _is_reduce_flashing() else 0.90
		_stepper.set_telegraph_rim(HOSTILE_RIM_COLOR, rim_strength)
	queue_redraw()


func _physics_process(delta: float) -> void:
	if _dead or x_mode == XMode.DEAD:
		return

	if buster_state == BusterState.DEATH_FUSE:
		_apply_gravity(delta)
		velocity.x = 0.0
		move_and_slide()
		_fuse_elapsed += delta
		_state_timer = maxf(0.0, _state_timer - delta)
		queue_redraw()
		if _state_timer <= 0.0:
			_detonate_death_blast()
		return

	_tick_common(delta)
	_apply_gravity(delta)

	if x_mode == XMode.STAGGERED:
		velocity.x = move_toward(velocity.x, 0.0, 320.0 * delta)
		move_and_slide()
		_enforce_safe_light_boundary(false)
	elif x_mode == XMode.PASSIVE:
		_step_passive(delta)
	elif x_mode == XMode.HOSTILE:
		_step_hostile(delta)

	if _sprite != null and absf(velocity.x) > 3.0:
		_facing_sign = 1.0 if velocity.x >= 0.0 else -1.0
		_sprite.flip_h = _facing_sign < 0.0


func _apply_gravity(delta: float) -> void:
	if not is_on_floor():
		var g: float = maxf(get_gravity().y, GRAVITY_FALLBACK)
		velocity.y = minf(velocity.y + g * delta, 900.0)
	elif velocity.y > 0.0:
		velocity.y = 0.0


func _step_passive(delta: float) -> void:
	if global_position.x >= _home_pos.x + PATROL_HALF_WIDTH_PX:
		_patrol_dir = -1.0
	elif global_position.x <= _home_pos.x - PATROL_HALF_WIDTH_PX:
		_patrol_dir = 1.0
	velocity.x = move_toward(velocity.x, _patrol_dir * move_speed * 0.45, 280.0 * delta)
	if _stepper != null:
		_stepper.set_cycle(PackedInt32Array([0, 1]))
	move_and_slide()
	_enforce_safe_light_boundary(false)


func _step_hostile(delta: float) -> void:
	var pl: PlayerFSM = _find_player()
	var has_pl: bool = pl != null and is_instance_valid(pl)

	match buster_state:
		BusterState.CRAWL:
			if has_pl:
				var dx: float = pl.global_position.x - global_position.x
				if absf(dx) > 4.0:
					_facing_sign = 1.0 if dx >= 0.0 else -1.0
					if _sprite != null:
						_sprite.flip_h = _facing_sign < 0.0
				velocity.x = move_toward(velocity.x, _facing_sign * move_speed, 360.0 * delta)
				if _stepper != null:
					_stepper.set_locked_frame(2)
				if global_position.distance_to(pl.global_position) <= attack_range_px:
					buster_state = BusterState.INFLATE_ANCHOR
					_state_timer = INFLATE_SEC
					velocity.x = 0.0
					_play_xdim_cue(&"low_inhale", -7.0, 0.94)
					if _stepper != null:
						_stepper.set_locked_frame(3)
						var rim_strength: float = 0.36 if _is_reduce_flashing() else 0.78
						_stepper.set_telegraph_rim(HOSTILE_RIM_COLOR, rim_strength)
					queue_redraw()
			else:
				if global_position.x >= _home_pos.x + PATROL_HALF_WIDTH_PX:
					_patrol_dir = -1.0
				elif global_position.x <= _home_pos.x - PATROL_HALF_WIDTH_PX:
					_patrol_dir = 1.0
				velocity.x = move_toward(velocity.x, _patrol_dir * move_speed * 0.65, 300.0 * delta)
				if _stepper != null:
					_stepper.set_locked_frame(2)
		BusterState.INFLATE_ANCHOR:
			_state_timer = maxf(0.0, _state_timer - delta)
			velocity.x = 0.0
			queue_redraw()
			if _state_timer <= 0.0:
				buster_state = BusterState.RADIAL_BURST
				_state_timer = BURST_SEC
				_burst_damage_done = false
				velocity.x = 0.0
				if _stepper != null:
					_stepper.set_locked_frame(4)
				queue_redraw()
		BusterState.RADIAL_BURST:
			_state_timer = maxf(0.0, _state_timer - delta)
			velocity.x = 0.0
			if not _burst_damage_done:
				_burst_damage_done = true
				_play_creature_sfx(&"flesh_impact", -7.0, 1.15)
				if has_pl and global_position.distance_to(pl.global_position) <= burst_radius_px:
					if pl.has_method(&"take_heart_damage"):
						pl.call(&"take_heart_damage", contact_damage_hearts, global_position)
			queue_redraw()
			if _state_timer <= 0.0:
				buster_state = BusterState.RECOVER
				_state_timer = RECOVER_SEC
				if _stepper != null:
					_stepper.set_locked_frame(2)
				_apply_mode_visuals()
				queue_redraw()
		BusterState.RECOVER:
			_state_timer = maxf(0.0, _state_timer - delta)
			velocity.x = move_toward(velocity.x, 0.0, 420.0 * delta)
			if _state_timer <= 0.0:
				buster_state = BusterState.CRAWL
		_:
			pass

	move_and_slide()
	_enforce_safe_light_boundary(false)
	_check_player_contact(CONTACT_DIST_PX)


func _detonate_death_blast() -> void:
	if _dead or buster_state == BusterState.DETONATED:
		return
	buster_state = BusterState.DETONATED
	_last_blast_hits = 0
	_play_xdim_cue(&"death_rattle", -2.0, 0.76)
	_play_creature_sfx(&"flesh_impact", -4.0, 0.85)

	var pl: PlayerFSM = _find_player()
	if pl != null and is_instance_valid(pl):
		if global_position.distance_to(pl.global_position) <= death_blast_radius_px:
			if pl.has_method(&"take_heart_damage"):
				pl.call(&"take_heart_damage", contact_damage_hearts, global_position)

	if is_inside_tree() and get_tree() != null:
		var my_parent: Node = get_parent()
		var nodes: Array[Node] = get_tree().get_nodes_in_group(&"x_dim_creature")
		for other: Node in nodes:
			if other == self or other == null or not is_instance_valid(other):
				continue
			if other.get_parent() != my_parent:
				continue
			if not (other is Node2D):
				continue
			if other.has_method(&"is_dead") and bool(other.call(&"is_dead")):
				continue
			if other.has_method(&"is_in_death_fuse") and bool(other.call(&"is_in_death_fuse")):
				continue
			if other.has_method(&"has_detonated") and bool(other.call(&"has_detonated")):
				continue
			var other_2d: Node2D = other as Node2D
			if global_position.distance_to(other_2d.global_position) <= death_blast_radius_px:
				var diff: Vector2 = other_2d.global_position - global_position
				var dir: Vector2 = diff.normalized() if diff.length_squared() > 0.001 else Vector2.UP
				if other_2d.has_method(&"take_damage"):
					other_2d.call(&"take_damage", death_blast_enemy_damage, true)
				if other_2d.has_method(&"apply_knockback"):
					other_2d.call(&"apply_knockback", dir * BLAST_KNOCKBACK_PX)
				_last_blast_hits += 1

	queue_redraw()
	_enter_death()


func _draw() -> void:
	if _dead or x_mode == XMode.DEAD:
		return
	var center: Vector2 = BODY_CENTER_OFFSET

	if buster_state == BusterState.INFLATE_ANCHOR:
		var t_inf: float = 1.0 - clampf(_state_timer / INFLATE_SEC, 0.0, 1.0)
		var ring_r: float = lerpf(24.0, burst_radius_px * 0.90, t_inf)
		draw_arc(center, ring_r, 0.0, TAU, 24, Color(HOSTILE_RIM_COLOR.r, HOSTILE_RIM_COLOR.g, HOSTILE_RIM_COLOR.b, 0.52), 1.5)
	elif buster_state == BusterState.RADIAL_BURST:
		var t_burst: float = 1.0 - clampf(_state_timer / BURST_SEC, 0.0, 1.0)
		var ray_len: float = lerpf(32.0, burst_radius_px, minf(t_burst * 1.45, 1.0))
		draw_arc(center, ray_len * 0.92, 0.0, TAU, 24, HOSTILE_RIM_COLOR, 1.5)
		for i: int in range(SPIKE_RAY_COUNT):
			var ang: float = (TAU * float(i)) / float(SPIKE_RAY_COUNT)
			var dir := Vector2(cos(ang), sin(ang))
			var perp := Vector2(-dir.y, dir.x)
			var base: Vector2 = center + dir * 16.0
			var tip: Vector2 = center + dir * ray_len
			var outer_tri := PackedVector2Array([base + perp * 7.5, tip, base - perp * 7.5])
			var inner_tri := PackedVector2Array([base + perp * 4.5, center + dir * (ray_len * 0.92), base - perp * 4.5])
			draw_colored_polygon(outer_tri, SPIKE_OUTLINE_COLOR)
			draw_colored_polygon(inner_tri, SPIKE_CORE_COLOR)
	elif buster_state == BusterState.DEATH_FUSE:
		var pulse: float = 0.72 if _is_reduce_flashing() else (0.52 + 0.48 * absf(sin(_fuse_elapsed * 22.0)))
		var t_fuse: float = 1.0 - clampf(_state_timer / maxf(death_fuse_sec, 0.05), 0.0, 1.0)
		var blast_r: float = lerpf(24.0, death_blast_radius_px * 0.95, t_fuse)
		draw_arc(center, blast_r, 0.0, TAU, 28, Color(HOSTILE_RIM_COLOR.r, HOSTILE_RIM_COLOR.g, HOSTILE_RIM_COLOR.b, pulse), 2.5)
		draw_circle(center, 10.0 + t_fuse * 8.0, SPIKE_OUTLINE_COLOR)
		draw_circle(center, 7.0 + t_fuse * 6.0, Color(SPIKE_CORE_COLOR.r, SPIKE_CORE_COLOR.g, SPIKE_CORE_COLOR.b, pulse))


func is_in_death_fuse() -> bool:
	return buster_state == BusterState.DEATH_FUSE


func has_detonated() -> bool:
	return buster_state == BusterState.DETONATED


func get_last_blast_hits() -> int:
	return _last_blast_hits


func get_buster_state() -> BusterState:
	return buster_state
