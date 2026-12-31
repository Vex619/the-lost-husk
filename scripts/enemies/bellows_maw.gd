class_name BellowsMaw
extends XDimensionCreature
## Wall-mounted pressure valve ambusher in X-Dimension (Compendium §3.2, P17).
## Dormant while Light > 0; at Zero-Light cycles IDLE -> INHALE_CHARGE (low_inhale)
## -> FIRE_DEBRIS (compressed horizontal debris band) -> RECOVER, always preserving
## an open escape lane above/below the firing corridor.
## Strictly typed GDScript 2.0, zero coroutines.

enum MawState {
	IDLE,
	INHALE_CHARGE,
	FIRE_DEBRIS,
	RECOVER,
}

const IDLE_SEC: float = 1.60
const INHALE_SEC: float = 0.68
const FIRE_SEC: float = 0.24
const RECOVER_SEC: float = 1.35
const MAX_ACTIVE_DEBRIS: int = 6
const DEBRIS_HIT_RADIUS_PX: float = 24.0
const INHALE_PULL_RANGE_PX: float = 240.0
const INHALE_PULL_SPEED: float = 75.0
const DEBRIS_OUTLINE_COL: Color = Color(0.05, 0.06, 0.06, 0.92)
const DEBRIS_FILL_COL: Color = Color(0.90, 0.95, 0.92, 0.95)
const SUCTION_COL: Color = Color(0.84, 0.90, 0.88, 0.78)

@export var fire_direction: Vector2 = Vector2(-1.0, 0.0)
@export var debris_speed: float = 440.0
@export var debris_range_px: float = 560.0
@export var escape_lane_clearance_px: float = 160.0

var maw_state: MawState = MawState.IDLE

var _state_timer: float = IDLE_SEC
var _fire_sub_timer: float = 0.0
var _shots_this_volley: int = 0
var _fire_count: int = 0
var _debris_list: Array[Dictionary] = []
var _inhale_phase: float = 0.0


func _init() -> void:
	motion_mode = CharacterBody2D.MOTION_MODE_FLOATING
	creature_id = &"bellows_maw"
	max_health = 85.0
	move_speed = 0.0
	light_reward = 17.0
	knockback_resistance = 1.0
	activation_cue = &"low_inhale"
	passive_habit = PassiveHabit.SLEEP
	passive_step_fps = 3.0
	hostile_step_fps = 7.5


func _on_creature_ready() -> void:
	motion_mode = CharacterBody2D.MOTION_MODE_FLOATING
	_update_facing_visual()
	if _stepper != null:
		_stepper.set_cycle(PackedInt32Array([0, 1]))
	queue_redraw()


func _update_facing_visual() -> void:
	if _sprite != null:
		_sprite.flip_h = fire_direction.x > 0.0


func _on_became_hostile() -> void:
	maw_state = MawState.IDLE
	_state_timer = 0.25
	_shots_this_volley = 0
	queue_redraw()


func _on_became_passive() -> void:
	maw_state = MawState.IDLE
	_state_timer = IDLE_SEC
	_shots_this_volley = 0
	if _stepper != null:
		_stepper.set_cycle(PackedInt32Array([0, 1]))
	queue_redraw()


func _physics_process(delta: float) -> void:
	if _dead or x_mode == XMode.DEAD:
		return
	_tick_common(delta)
	_step_debris(delta)

	if x_mode == XMode.STAGGERED:
		if _stepper != null:
			_stepper.set_locked_frame(5)
	elif x_mode == XMode.PASSIVE:
		if _stepper != null:
			_stepper.set_cycle(PackedInt32Array([0, 1]))
	elif x_mode == XMode.HOSTILE:
		_step_hostile(delta)

	queue_redraw()


func _step_hostile(delta: float) -> void:
	var dir: Vector2 = fire_direction.normalized() if fire_direction.length_squared() > 0.0001 else Vector2.LEFT
	var pl: PlayerFSM = _find_player()
	var has_pl: bool = pl != null and is_instance_valid(pl)

	match maw_state:
		MawState.IDLE:
			_state_timer = maxf(0.0, _state_timer - delta)
			if _stepper != null:
				_stepper.set_cycle(PackedInt32Array([0, 1]))
			if _state_timer <= 0.0:
				maw_state = MawState.INHALE_CHARGE
				_state_timer = INHALE_SEC
				_inhale_phase = 0.0
				_play_xdim_cue(&"low_inhale", -6.0, 0.90)
				if _stepper != null:
					_stepper.set_cycle(PackedInt32Array([2, 3]))
					_stepper.set_telegraph_rim(HOSTILE_RIM_COLOR, 0.36 if _is_reduce_flashing() else 0.85)
		MawState.INHALE_CHARGE:
			_inhale_phase += delta * 6.0
			_state_timer = maxf(0.0, _state_timer - delta)
			# Gentle horizontal suction toward maw along firing corridor
			if has_pl:
				var pl_off: Vector2 = pl.global_position - global_position
				if absf(pl_off.y) <= 92.0 and pl_off.dot(dir) > 0.0 and pl_off.length() <= INHALE_PULL_RANGE_PX:
					pl.velocity.x -= dir.x * INHALE_PULL_SPEED * delta * 6.0
			if _state_timer <= 0.0:
				maw_state = MawState.FIRE_DEBRIS
				_state_timer = FIRE_SEC
				_fire_sub_timer = 0.0
				_shots_this_volley = 0
				if _stepper != null:
					_stepper.set_locked_frame(4)
		MawState.FIRE_DEBRIS:
			_state_timer = maxf(0.0, _state_timer - delta)
			_fire_sub_timer -= delta
			if _shots_this_volley < 2 and _fire_sub_timer <= 0.0:
				_fire_sub_timer = 0.11
				var lane_y: float = -18.0 if _shots_this_volley == 0 else 18.0
				_spawn_debris(dir, lane_y)
				_shots_this_volley += 1
			if _state_timer <= 0.0:
				maw_state = MawState.RECOVER
				_state_timer = RECOVER_SEC
				if _stepper != null:
					_stepper.set_locked_frame(5)
				_apply_mode_visuals()
		MawState.RECOVER:
			_state_timer = maxf(0.0, _state_timer - delta)
			if _state_timer <= 0.0:
				maw_state = MawState.IDLE
				_state_timer = IDLE_SEC

	_check_player_contact(44.0)


func _spawn_debris(dir: Vector2, lane_offset_y: float) -> void:
	if _debris_list.size() >= MAX_ACTIVE_DEBRIS:
		_debris_list.remove_at(0)
	var spawn_pos: Vector2 = global_position + dir * 42.0 + Vector2(0.0, lane_offset_y)
	_debris_list.append({
		"pos": spawn_pos,
		"vel": dir * debris_speed,
		"traveled": 0.0,
	})
	_fire_count += 1
	_play_xdim_cue(&"stone_scrape", -8.0, 1.30)


func _step_debris(delta: float) -> void:
	if _debris_list.is_empty():
		return
	var pl: PlayerFSM = _find_player()
	var has_pl: bool = pl != null and is_instance_valid(pl)
	var pl_center: Vector2 = pl.global_position + Vector2(0.0, -32.0) if has_pl else Vector2.INF
	var world: World2D = get_world_2d()
	var i: int = _debris_list.size() - 1
	while i >= 0:
		var d: Dictionary = _debris_list[i]
		var prev_p: Vector2 = d["pos"] as Vector2
		var vel: Vector2 = d["vel"] as Vector2
		var step_v: Vector2 = vel * delta
		var next_p: Vector2 = prev_p + step_v
		var traveled: float = float(d["traveled"]) + step_v.length()
		var remove: bool = traveled >= debris_range_px

		if not remove and world != null and world.direct_space_state != null:
			var excl: Array[RID] = [get_rid()]
			var q := PhysicsRayQueryParameters2D.create(prev_p, next_p, 1, excl)
			q.collide_with_bodies = true
			q.collide_with_areas = false
			var hit: Dictionary = world.direct_space_state.intersect_ray(q)
			if not hit.is_empty() and (hit.get("collider") is StaticBody2D or hit.get("collider") is TileMapLayer):
				remove = true

		if not remove and has_pl and next_p.distance_squared_to(pl_center) <= DEBRIS_HIT_RADIUS_PX * DEBRIS_HIT_RADIUS_PX:
			if pl.has_method(&"take_heart_damage"):
				pl.call(&"take_heart_damage", contact_damage_hearts, next_p)
			remove = true

		if remove:
			_debris_list.remove_at(i)
		else:
			d["pos"] = next_p
			d["traveled"] = traveled
			_debris_list[i] = d
		i -= 1


func _draw() -> void:
	if _dead or x_mode == XMode.DEAD:
		return
	var dir: Vector2 = fire_direction.normalized() if fire_direction.length_squared() > 0.0001 else Vector2.LEFT

	# Suction rings during low_inhale windup
	if maw_state == MawState.INHALE_CHARGE:
		var t: float = 1.0 - clampf(_state_timer / INHALE_SEC, 0.0, 1.0)
		for k: int in range(3):
			var phase: float = fmod(t * 2.2 + float(k) * 0.33, 1.0)
			var dist: float = lerpf(118.0, 26.0, phase)
			var rad: float = lerpf(32.0, 10.0, phase)
			var ring_c: Vector2 = dir * dist
			var col := Color(SUCTION_COL.r, SUCTION_COL.g, SUCTION_COL.b, (1.0 - absf(phase - 0.5) * 1.6) * 0.85)
			draw_line(ring_c + Vector2(0.0, -rad), ring_c + Vector2(0.0, rad), col, 2.0)

	# Draw flying compressed debris slugs in local space (convex diamonds)
	for d: Dictionary in _debris_list:
		var lp: Vector2 = (d["pos"] as Vector2) - global_position
		var diam := PackedVector2Array([
			lp + Vector2(-9.0, 0.0),
			lp + Vector2(0.0, -7.0),
			lp + Vector2(9.0, 0.0),
			lp + Vector2(0.0, 7.0),
		])
		draw_colored_polygon(diam, DEBRIS_FILL_COL)
		draw_polyline(PackedVector2Array([diam[0], diam[1], diam[2], diam[3], diam[0]]), DEBRIS_OUTLINE_COL, 1.6)


func get_maw_state() -> int:
	return int(maw_state)


func get_fire_count() -> int:
	return _fire_count


func get_active_debris_count() -> int:
	return _debris_list.size()


func get_escape_lane_clearance_px() -> float:
	return escape_lane_clearance_px


func is_inhaling() -> bool:
	return maw_state == MawState.INHALE_CHARGE
