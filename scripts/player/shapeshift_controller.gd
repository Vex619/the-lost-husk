class_name ShapeshiftController
extends Node
## Dedicated modular shapeshift controller mounted as a child of PlayerFSM.
##
## Manages roach, bat, mole, and rat transformations, shrunken hitboxes,
## surface crawling, 360-degree flight, subterranean burrowing, sonar reveal,
## melee form attacks, and Visual Bible 02 perception overlays.
## Strict GDScript 2.0 static typing, zero coroutines.

const FORM_DURATION: float = 10.0
const SHAPESHIFT_LIGHT_COST: float = 15.0
const TRANSFORM_COOLDOWN: float = 3.0
const ELIGIBLE_FORMS: Array[StringName] = [&"roach", &"bat", &"mole", &"rat"]
const ROACH_SPEED: float = 210.0
const BAT_FLIGHT_SPEED: float = 280.0
const MOLE_SPEED: float = 230.0
const RAT_SPEED: float = 460.0
const RAT_JUMP_VELOCITY: float = -600.0
const FORM_ATTACK_DAMAGE: float = 22.0
const FORM_ATTACK_COOLDOWN: float = 0.45

const FORM_ATTACK_RADIUS: float = 76.0
const FORM_ANIM_FPS: float = 7.0
const FORM_ANIM_FRAMES: int = 3
const ROACH_AIR_GRAVITY: float = 420.0
const ROACH_MAX_FALL_SPEED: float = 240.0
const ROACH_RAY_DIST: float = 30.0
const ROACH_CENTER_OFFSET: float = 12.0
const NORMAL_CAPSULE_RADIUS: float = 16.0
const NORMAL_CAPSULE_HEIGHT: float = 72.0
const NORMAL_CAPSULE_POS: Vector2 = Vector2(0.0, -36.0)
const DEFAULT_ROOM_SIZE: Vector2 = Vector2(2400.0, 1200.0)
const FORM_SPRITE_MODULATE: Color = Color(0.82, 1.0, 0.98, 1.0)
const MOLE_BURROW_MODULATE: Color = Color(0.55, 0.72, 0.70, 0.85)

const COL_VOID: Color = Color("#040305")
const COL_BONE: Color = Color("#7D857B")
const COL_VERDIGRIS: Color = Color("#32423B")
const COL_CRIMSON: Color = Color("#A63434")
const COL_LIGHT: Color = Color("#38F5FF")

const FORM_SHEETS: Dictionary[StringName, Dictionary] = {
	&"roach": {
		"path": "res://assets/art/ch01/enemies/roach_sheet.png",
		"hframes": 5,
		"radius": 10.0,
		"height": 24.0,
		"pos": Vector2(0.0, -12.0),
		"floating": true,
	},
	&"bat": {
		"path": "res://assets/art/ch01/enemies/bat_sheet.png",
		"hframes": 5,
		"radius": 12.0,
		"height": 24.0,
		"pos": Vector2(0.0, 0.0),
		"floating": true,
	},
	&"mole": {
		"path": "res://assets/art/ch01/enemies/mole_sheet.png",
		"hframes": 6,
		"radius": 14.0,
		"height": 32.0,
		"pos": Vector2(0.0, -16.0),
		"floating": true,
	},
	&"rat": {
		"path": "res://assets/art/ch01/enemies/regular_rat_sheet.png",
		"hframes": 5,
		"radius": 12.0,
		"height": 26.0,
		"pos": Vector2(0.0, -13.0),
		"floating": false,
	},
}

signal shapeshift_activated(form: StringName)
signal shapeshift_ended(previous_form: StringName, by_damage: bool)
signal form_state_changed(active_form: StringName, time_left: float, cooldown_left: float)

var active_form: StringName = &""
var form_time_remaining: float = 0.0
var transform_cooldown_remaining: float = 0.0
var is_burrowing: bool = false

var _player: CharacterBody2D = null
var _collision_shape: CollisionShape2D = null
var _capsule: CapsuleShape2D = null
var _normal_sprite: AnimatedSprite2D = null
var _form_sprite: Sprite2D = null
var _overlay: PerceptionOverlay = null
var _normal_radius: float = NORMAL_CAPSULE_RADIUS
var _normal_height: float = NORMAL_CAPSULE_HEIGHT
var _normal_col_pos: Vector2 = NORMAL_CAPSULE_POS
var _surface_normal: Vector2 = Vector2.UP
var _roach_attached: bool = true
var _corner_cooldown: float = 0.0
var _facing_sign: float = 1.0
var _attack_cd: float = 0.0
var _anim_accum: float = 0.0
var _anim_frame_idx: int = 0
var _perceived_count: int = 0


class PerceptionOverlay extends Node2D:
	var form: StringName = &""
	var targets: Array[Dictionary] = []
	var pulse_phase: float = 0.0
	var slash_timer: float = 0.0
	var slash_dir: Vector2 = Vector2.RIGHT
	var slash_offset: Vector2 = Vector2.ZERO

	func clear_targets() -> void:
		if form == &"" and targets.is_empty() and slash_timer <= 0.0:
			return
		form = &""
		targets.clear()
		slash_timer = 0.0
		queue_redraw()

	func update_view(p_form: StringName, p_targets: Array[Dictionary], delta: float) -> void:
		form = p_form
		targets = p_targets
		pulse_phase = fmod(pulse_phase + delta * 1.4, 1.0)
		if slash_timer > 0.0:
			slash_timer = maxf(0.0, slash_timer - delta)
		queue_redraw()

	func trigger_slash(dir: Vector2, offset: Vector2) -> void:
		slash_dir = dir.normalized() if dir.length_squared() > 0.001 else Vector2.RIGHT
		slash_offset = offset
		slash_timer = 0.14
		queue_redraw()

	func _draw() -> void:
		if form == &"":
			return

		if form == &"bat":
			var sonar_r: float = 28.0 + pulse_phase * 220.0
			var sonar_a: float = (1.0 - pulse_phase) * 0.42
			var pulse_col := Color(COL_LIGHT.r, COL_LIGHT.g, COL_LIGHT.b, sonar_a)
			draw_arc(Vector2.ZERO, sonar_r, 0.0, TAU, 24, pulse_col, 2.0)

		for entry: Dictionary in targets:
			var world_pos: Vector2 = entry["pos"] as Vector2
			var group_name: StringName = entry["group"] as StringName
			var lp: Vector2 = world_pos - global_position
			lp = Vector2(roundf(lp.x), roundf(lp.y))
			match form:
				&"roach":
					_draw_crack_brackets(lp)
				&"bat":
					_draw_sonar_marker(lp, group_name == &"phantom_hunter")
				&"mole":
					_draw_buried_diamond(lp)
				&"rat":
					_draw_trail_ring(lp, group_name == &"rat_prey")
				_:
					pass

		if slash_timer > 0.0:
			var t: float = clampf(slash_timer / 0.14, 0.0, 1.0)
			var ang: float = slash_dir.angle()
			var col_rim := Color(COL_LIGHT.r, COL_LIGHT.g, COL_LIGHT.b, t * 0.9)
			var col_bg := Color(COL_BONE.r, COL_BONE.g, COL_BONE.b, t * 0.55)
			draw_arc(slash_offset, 38.0, ang - 0.95, ang + 0.95, 10, col_bg, 6.0)
			draw_arc(slash_offset, 40.0, ang - 0.85, ang + 0.85, 10, col_rim, 2.0)

	func _draw_crack_brackets(lp: Vector2) -> void:
		var hs: float = 16.0
		var arm: float = 6.0
		var col: Color = COL_LIGHT
		# Crisp pixel corner brackets
		draw_line(lp + Vector2(-hs, -hs), lp + Vector2(-hs + arm, -hs), col, 2.0)
		draw_line(lp + Vector2(-hs, -hs), lp + Vector2(-hs, -hs + arm), col, 2.0)
		draw_line(lp + Vector2(hs, -hs), lp + Vector2(hs - arm, -hs), col, 2.0)
		draw_line(lp + Vector2(hs, -hs), lp + Vector2(hs, -hs + arm), col, 2.0)
		draw_line(lp + Vector2(-hs, hs), lp + Vector2(-hs + arm, hs), col, 2.0)
		draw_line(lp + Vector2(-hs, hs), lp + Vector2(-hs, hs - arm), col, 2.0)
		draw_line(lp + Vector2(hs, hs), lp + Vector2(hs - arm, hs), col, 2.0)
		draw_line(lp + Vector2(hs, hs), lp + Vector2(hs, hs - arm), col, 2.0)

	func _draw_sonar_marker(lp: Vector2, is_threat: bool) -> void:
		var ring_r: float = 14.0 + pulse_phase * 14.0
		var base_col: Color = COL_CRIMSON if is_threat else COL_LIGHT
		var echo_col := Color(base_col.r, base_col.g, base_col.b, (1.0 - pulse_phase) * 0.7)
		draw_arc(lp, ring_r, 0.0, TAU, 16, echo_col, 2.0)
		draw_arc(lp, 10.0, 0.0, TAU, 12, base_col, 2.0)

	func _draw_buried_diamond(lp: Vector2) -> void:
		var pts := PackedVector2Array([
			lp + Vector2(0.0, -14.0),
			lp + Vector2(14.0, 0.0),
			lp + Vector2(0.0, 14.0),
			lp + Vector2(-14.0, 0.0),
			lp + Vector2(0.0, -14.0),
		])
		draw_polyline(pts, COL_VOID, 4.0)
		draw_polyline(pts, COL_LIGHT, 2.0)
		draw_rect(Rect2(lp - Vector2(2.0, 2.0), Vector2(4.0, 4.0)), COL_BONE)

	func _draw_trail_ring(lp: Vector2, is_prey: bool) -> void:
		var ring_col: Color = COL_CRIMSON if is_prey else COL_BONE
		draw_arc(lp, 11.0 + sin(pulse_phase * TAU) * 2.5, 0.0, TAU, 12, ring_col, 2.0)
		draw_rect(Rect2(lp - Vector2(2.0, 2.0), Vector2(4.0, 4.0)), COL_CRIMSON if is_prey else COL_LIGHT)


func setup(p_player: CharacterBody2D) -> void:
	_player = p_player
	if _player == null:
		return

	_collision_shape = _player.get_node_or_null("CollisionShape2D") as CollisionShape2D
	if _collision_shape != null and _collision_shape.shape is CapsuleShape2D:
		_capsule = _collision_shape.shape as CapsuleShape2D
		_normal_radius = NORMAL_CAPSULE_RADIUS
		_normal_height = NORMAL_CAPSULE_HEIGHT
		_normal_col_pos = NORMAL_CAPSULE_POS
		_capsule.radius = _normal_radius
		_capsule.height = _normal_height
		_collision_shape.position = _normal_col_pos

	var anim_val: Variant = _player.get(&"animated_sprite")
	if anim_val is AnimatedSprite2D:
		_normal_sprite = anim_val as AnimatedSprite2D
	else:
		_normal_sprite = _player.get_node_or_null("AnimatedSprite2D") as AnimatedSprite2D

	var existing_sprite: Node = _player.get_node_or_null("FormSprite")
	if existing_sprite is Sprite2D:
		_form_sprite = existing_sprite as Sprite2D
	else:
		_form_sprite = Sprite2D.new()
		_form_sprite.name = &"FormSprite"
		_player.add_child(_form_sprite)
	_form_sprite.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_form_sprite.visible = false
	_form_sprite.modulate = FORM_SPRITE_MODULATE
	_form_sprite.z_index = 2

	var existing_overlay: Node = _player.get_node_or_null("PerceptionOverlay")
	if existing_overlay is PerceptionOverlay:
		_overlay = existing_overlay as PerceptionOverlay
	else:
		_overlay = PerceptionOverlay.new()
		_overlay.name = &"PerceptionOverlay"
		_player.add_child(_overlay)
	_overlay.z_index = 6


func try_toggle_shapeshift() -> bool:
	if _player == null:
		return false
	if is_transformed():
		revert_to_normal(false)
		return true
	if transform_cooldown_remaining > 0.0:
		return false
	if _player.has_method(&"is_in_grace_phase") and bool(_player.call(&"is_in_grace_phase")):
		return false

	var gs: Node = get_node_or_null("/root/GameState")
	if gs == null:
		return false
	var stored_val: Variant = gs.get(&"last_consumed_form")
	if stored_val == null:
		return false
	var stored: StringName = StringName(stored_val)
	if not (stored in ELIGIBLE_FORMS):
		return false

	var current_sanity: float = float(_player.get(&"sanity"))
	if current_sanity < SHAPESHIFT_LIGHT_COST:
		return false

	if _player.has_method(&"set_sanity"):
		_player.call(&"set_sanity", current_sanity - SHAPESHIFT_LIGHT_COST)

	active_form = stored
	form_time_remaining = FORM_DURATION
	_surface_normal = Vector2.UP
	_roach_attached = true
	_corner_cooldown = 0.0
	is_burrowing = false
	_anim_accum = 0.0
	_anim_frame_idx = 0
	var f_val: Variant = _player.get(&"facing_direction")
	_facing_sign = -1.0 if (f_val is float and float(f_val) < 0.0) else 1.0

	if _normal_sprite != null:
		_normal_sprite.visible = false

	var spec: Dictionary = FORM_SHEETS[active_form]
	_apply_form_sprite(spec)
	_apply_capsule_shape(
		float(spec["radius"]),
		float(spec["height"]),
		spec["pos"] as Vector2
	)

	var use_floating: bool = bool(spec["floating"])
	_player.motion_mode = CharacterBody2D.MOTION_MODE_FLOATING if use_floating else CharacterBody2D.MOTION_MODE_GROUNDED
	_player.collision_mask = 1
	_player.velocity = Vector2.ZERO

	_update_perception_overlay(0.0)
	if _has_sfx_stream(&"mv_shapeshift_morph"):
		_play_sfx(&"mv_shapeshift_morph", -9.0, 0.06, 1.0)
	else:
		_play_sfx(&"turn_whip", -12.0, 0.06, 0.85)

	var gs_rec: Node = get_node_or_null("/root/GameState")
	if gs_rec != null and gs_rec.has_method(&"record_shapeshift"):
		gs_rec.call(&"record_shapeshift", active_form)
	shapeshift_activated.emit(active_form)
	form_state_changed.emit(active_form, form_time_remaining, 0.0)
	return true


func revert_to_normal(by_damage: bool = false) -> void:
	if not is_transformed():
		return
	var prev: StringName = active_form
	active_form = &""
	form_time_remaining = 0.0
	is_burrowing = false
	_surface_normal = Vector2.UP
	_roach_attached = true
	_corner_cooldown = 0.0
	_perceived_count = 0

	if _player != null:
		_player.motion_mode = CharacterBody2D.MOTION_MODE_GROUNDED
		_player.collision_mask = 1
		_nudge_out_of_solid(prev)

	if _capsule != null and _collision_shape != null:
		_capsule.radius = _normal_radius
		_capsule.height = _normal_height
		_collision_shape.position = _normal_col_pos

	if _form_sprite != null:
		_form_sprite.visible = false
		_form_sprite.rotation = 0.0
		_form_sprite.flip_h = false
		_form_sprite.position = Vector2.ZERO
		_form_sprite.modulate = FORM_SPRITE_MODULATE

	if _normal_sprite != null:
		_normal_sprite.visible = true

	_clear_sonar_reveal_all()
	if _overlay != null:
		_overlay.clear_targets()

	transform_cooldown_remaining = TRANSFORM_COOLDOWN
	if _has_sfx_stream(&"mv_shapeshift_morph"):
		_play_sfx(&"mv_shapeshift_morph", -14.0, 0.05, 0.84)
	shapeshift_ended.emit(prev, by_damage)
	form_state_changed.emit(&"", 0.0, transform_cooldown_remaining)


func step_physics(delta: float) -> bool:
	if _player == null:
		return false

	_attack_cd = maxf(0.0, _attack_cd - delta)
	_corner_cooldown = maxf(0.0, _corner_cooldown - delta)

	if not is_transformed():
		if transform_cooldown_remaining > 0.0:
			transform_cooldown_remaining = maxf(0.0, transform_cooldown_remaining - delta)
			form_state_changed.emit(&"", 0.0, transform_cooldown_remaining)
		return false

	form_time_remaining -= delta
	if form_time_remaining <= 0.0:
		revert_to_normal(false)
		return false

	match active_form:
		&"roach":
			_step_roach(delta)
		&"bat":
			_step_bat(delta)
		&"mole":
			_step_mole(delta)
		&"rat":
			_step_rat(delta)
		_:
			pass

	if _is_action_just_pressed(&"attack"):
		_try_form_attack()

	_step_form_animation(delta)
	_update_perception_overlay(delta)
	form_state_changed.emit(active_form, form_time_remaining, 0.0)
	return true


func is_transformed() -> bool:
	return active_form != &""


func get_active_form() -> StringName:
	return active_form


func is_mole_burrowing() -> bool:
	return active_form == &"mole" and is_burrowing


func get_surface_normal() -> Vector2:
	return _surface_normal


func get_perceived_target_count() -> int:
	return _perceived_count


func get_form_sprite() -> Sprite2D:
	return _form_sprite


func try_form_attack_now() -> int:
	return _try_form_attack()


func _step_roach(delta: float) -> void:
	var ix: float = _get_axis(&"move_left", &"move_right")
	var iy: float = _get_axis(&"move_up", &"move_down")
	var excl: Array[RID] = [_player.get_rid()]
	var world: World2D = _player.get_world_2d()
	var space: PhysicsDirectSpaceState2D = world.direct_space_state if world != null else null

	if not _roach_attached:
		_player.velocity.y = minf(_player.velocity.y + ROACH_AIR_GRAVITY * delta, ROACH_MAX_FALL_SPEED)
		_player.velocity.x = ix * ROACH_SPEED * 0.7
		if absf(ix) > 0.05:
			_facing_sign = signf(ix)
			_player.set(&"facing_direction", _facing_sign)
		_player.move_and_slide()
		if _player.get_slide_collision_count() > 0:
			for i in range(_player.get_slide_collision_count()):
				var col: KinematicCollision2D = _player.get_slide_collision(i)
				if _is_solid_collider(col.get_collider()):
					_surface_normal = _snap_cardinal(col.get_normal())
					_roach_attached = true
					_corner_cooldown = 0.12
					break
		_apply_roach_orientation()
		return

	var on_horizontal: bool = absf(_surface_normal.y) > 0.5
	var move_dir: Vector2 = Vector2(ix, 0.0) if on_horizontal else Vector2(0.0, iy)

	if not on_horizontal and absf(iy) < 0.05 and (ix * _surface_normal.x) > 0.1:
		# Detach cleanly when pushing directly away from a wall.
		_roach_attached = false
		_player.velocity = Vector2(_surface_normal.x * ROACH_SPEED * 0.6, -40.0)
		_apply_roach_orientation()
		return

	if move_dir.length_squared() > 0.001:
		if on_horizontal:
			_facing_sign = signf(ix)
		else:
			_facing_sign = signf(iy) if _surface_normal.x < 0.0 else -signf(iy)
		_player.set(&"facing_direction", signf(ix) if absf(ix) > 0.05 else _facing_sign)

	var center: Vector2 = _player.global_position + Vector2(0.0, -ROACH_CENTER_OFFSET)
	if space != null and _corner_cooldown <= 0.0:
		if move_dir.length_squared() > 0.001:
			var ahead_q := PhysicsRayQueryParameters2D.create(center, center + move_dir * ROACH_RAY_DIST, 1, excl)
			var ahead_hit: Dictionary = space.intersect_ray(ahead_q)
			if not ahead_hit.is_empty():
				var hit_n: Vector2 = _snap_cardinal(ahead_hit["normal"] as Vector2)
				if hit_n != _surface_normal:
					_surface_normal = hit_n
					_corner_cooldown = 0.12
					on_horizontal = absf(_surface_normal.y) > 0.5
					move_dir = Vector2(ix, 0.0) if on_horizontal else Vector2(0.0, iy)

		var down_q := PhysicsRayQueryParameters2D.create(center, center - _surface_normal * ROACH_RAY_DIST, 1, excl)
		var down_hit: Dictionary = space.intersect_ray(down_q)
		if down_hit.is_empty():
			var rs_r: Vector2 = _get_room_size()
			var floor_brink_y: float = rs_r.y - 96.0
			if rs_r.y > 0.0 and _surface_normal == Vector2.UP and _player.global_position.y >= floor_brink_y:
				_roach_attached = false
				_apply_roach_orientation()
				return
			if move_dir.length_squared() > 0.001:
				var back_origin: Vector2 = center - move_dir * 18.0
				var back_q := PhysicsRayQueryParameters2D.create(back_origin, back_origin - _surface_normal * ROACH_RAY_DIST, 1, excl)
				var back_hit: Dictionary = space.intersect_ray(back_q)
				if not back_hit.is_empty():
					var cand_n: Vector2 = _snap_cardinal(move_dir)
					if rs_r.y > 0.0 and cand_n == Vector2.DOWN and _player.global_position.y >= floor_brink_y:
						_roach_attached = false
						_apply_roach_orientation()
						return
					_surface_normal = cand_n
					_corner_cooldown = 0.16
					on_horizontal = absf(_surface_normal.y) > 0.5
					move_dir = Vector2(ix, 0.0) if on_horizontal else Vector2(0.0, iy)
				else:
					_roach_attached = false
					_apply_roach_orientation()
					return
			else:
				_roach_attached = false
				_apply_roach_orientation()
				return

	_player.velocity = move_dir * ROACH_SPEED - _surface_normal * 36.0
	_player.move_and_slide()

	if _corner_cooldown <= 0.0:
		for i in range(_player.get_slide_collision_count()):
			var col: KinematicCollision2D = _player.get_slide_collision(i)
			if _is_solid_collider(col.get_collider()):
				var n: Vector2 = _snap_cardinal(col.get_normal())
				if n != _surface_normal:
					_surface_normal = n
					_corner_cooldown = 0.12
					break

	_apply_roach_orientation()


func _apply_roach_orientation() -> void:
	if _form_sprite == null:
		return
	var rot: float = 0.0
	if _surface_normal.x > 0.5:
		rot = PI * 0.5
	elif _surface_normal.y > 0.5:
		rot = PI
	elif _surface_normal.x < -0.5:
		rot = -PI * 0.5
	_form_sprite.rotation = rot
	_form_sprite.flip_h = _facing_sign < 0.0


func _step_bat(_delta: float) -> void:
	var ix: float = _get_axis(&"move_left", &"move_right")
	var up_pressed: bool = _is_action_pressed(&"move_up") or _is_action_pressed(&"jump")
	var down_pressed: bool = _is_action_pressed(&"move_down")
	var iy: float = (1.0 if down_pressed else 0.0) - (1.0 if up_pressed else 0.0)
	var dir := Vector2(ix, iy)
	if dir.length_squared() > 1.0:
		dir = dir.normalized()
	_player.velocity = dir * BAT_FLIGHT_SPEED
	_player.move_and_slide()
	if absf(ix) > 0.05:
		_facing_sign = signf(ix)
		_player.set(&"facing_direction", _facing_sign)
	if _form_sprite != null:
		_form_sprite.rotation = 0.0
		_form_sprite.flip_h = _facing_sign < 0.0

	_set_room_phantoms_sonar_revealed(true)


func _step_mole(delta: float) -> void:
	var ix: float = _get_axis(&"move_left", &"move_right")
	var iy: float = _get_axis(&"move_up", &"move_down")
	var holding_down: bool = _is_action_pressed(&"move_down")
	var holding_up: bool = _is_action_pressed(&"move_up")

	if absf(ix) > 0.05:
		_facing_sign = signf(ix)
		_player.set(&"facing_direction", _facing_sign)

	if holding_down or is_burrowing:
		is_burrowing = true
		_player.collision_mask = 0
		var move_vec := Vector2(ix, iy)
		if move_vec.length_squared() > 1.0:
			move_vec = move_vec.normalized()
		var rs: Vector2 = _get_room_size()
		var next_pos: Vector2 = _player.global_position + move_vec * MOLE_SPEED * delta
		next_pos.x = clampf(next_pos.x, 96.0, maxf(96.0, rs.x - 96.0))
		next_pos.y = clampf(next_pos.y, 96.0, maxf(96.0, rs.y - 32.0))
		_player.global_position = next_pos
		_player.velocity = move_vec * MOLE_SPEED

		if not holding_down and holding_up and _is_point_clear_solid(next_pos + Vector2(0.0, -16.0)):
			is_burrowing = false
			_player.collision_mask = 1
	else:
		_player.collision_mask = 1
		if not _player.is_on_floor():
			_player.velocity += _player.get_gravity() * delta
		_player.velocity.x = ix * MOLE_SPEED
		_player.move_and_slide()

	if _form_sprite != null:
		_form_sprite.rotation = 0.0
		_form_sprite.flip_h = _facing_sign < 0.0
		_form_sprite.modulate = MOLE_BURROW_MODULATE if is_burrowing else FORM_SPRITE_MODULATE


func _step_rat(delta: float) -> void:
	var ix: float = _get_axis(&"move_left", &"move_right")
	if not _player.is_on_floor():
		_player.velocity += _player.get_gravity() * delta
	if _is_action_just_pressed(&"jump") and _player.is_on_floor():
		_player.velocity.y = RAT_JUMP_VELOCITY
	_player.velocity.x = ix * RAT_SPEED
	_player.move_and_slide()
	if absf(ix) > 0.05:
		_facing_sign = signf(ix)
		_player.set(&"facing_direction", _facing_sign)
	if _form_sprite != null:
		_form_sprite.rotation = 0.0
		_form_sprite.flip_h = _facing_sign < 0.0


func _try_form_attack() -> int:
	if _player == null or not is_transformed() or _attack_cd > 0.0:
		return 0
	_attack_cd = FORM_ATTACK_COOLDOWN

	var spec: Dictionary = FORM_SHEETS[active_form]
	var center_offset: Vector2 = spec["pos"] as Vector2
	var attack_origin: Vector2 = _player.global_position + center_offset
	var hit_count: int = 0
	var room: Node = _player.get_parent()
	if room != null:
		for child in room.get_children():
			if child == _player or not (child is Node2D):
				continue
			if not child.has_method(&"take_damage"):
				continue
			if child.has_method(&"is_dead") and bool(child.call(&"is_dead")):
				continue
			if child.has_method(&"is_dissolving") and bool(child.call(&"is_dissolving")):
				continue
			var target: Node2D = child as Node2D
			var d_center: float = attack_origin.distance_to(target.global_position + Vector2(0.0, -24.0))
			var d_base: float = attack_origin.distance_to(target.global_position)
			if minf(d_center, d_base) <= FORM_ATTACK_RADIUS:
				target.call(&"take_damage", FORM_ATTACK_DAMAGE)
				if target.has_method(&"apply_knockback"):
					var push_dir: Vector2 = (target.global_position - _player.global_position)
					if push_dir.length_squared() < 1.0:
						push_dir = Vector2(_facing_sign, 0.0)
					else:
						push_dir = push_dir.normalized()
					target.call(&"apply_knockback", push_dir * 260.0 + Vector2(0.0, -100.0))
				hit_count += 1

	if _overlay != null:
		_overlay.trigger_slash(Vector2(_facing_sign, 0.0), center_offset)
	_play_sfx(&"melee_slash", -8.0, 0.08, 1.25)
	return hit_count


func _step_form_animation(delta: float) -> void:
	if _form_sprite == null:
		return
	var moving: bool = _player.velocity.length_squared() > 25.0 or active_form == &"bat"
	if moving:
		_anim_accum += delta * FORM_ANIM_FPS
		while _anim_accum >= 1.0:
			_anim_accum -= 1.0
			_anim_frame_idx = (_anim_frame_idx + 1) % FORM_ANIM_FRAMES
	else:
		_anim_frame_idx = 0
	var max_f: int = maxi(_form_sprite.hframes - 1, 0)
	_form_sprite.frame = clampi(_anim_frame_idx, 0, max_f)


func _update_perception_overlay(delta: float) -> void:
	var groups: Array[StringName] = _get_perception_groups(active_form)
	var found: Array[Dictionary] = []
	var room: Node = _player.get_parent() if _player != null else null
	if is_inside_tree() and get_tree() != null:
		for g: StringName in groups:
			for n: Node in get_tree().get_nodes_in_group(g):
				if not (n is Node2D):
					continue
				if room != null and n.get_parent() != room and not room.is_ancestor_of(n):
					continue
				if n.has_method(&"is_dead") and bool(n.call(&"is_dead")):
					continue
				found.append({
					"pos": (n as Node2D).global_position,
					"group": g,
				})
	_perceived_count = found.size()
	if _overlay != null:
		_overlay.update_view(active_form, found, delta)


func _get_perception_groups(form: StringName) -> Array[StringName]:
	match form:
		&"roach":
			return [&"secret_crack"]
		&"bat":
			return [&"sound_object", &"hidden_path", &"phantom_hunter"]
		&"mole":
			return [&"buried_secret"]
		&"rat":
			return [&"food_trail", &"hidden_cache", &"rat_prey"]
		_:
			return []


func _set_room_phantoms_sonar_revealed(revealed: bool) -> void:
	if not is_inside_tree() or get_tree() == null or _player == null:
		return
	var room: Node = _player.get_parent()
	for n: Node in get_tree().get_nodes_in_group(&"phantom_hunter"):
		if room != null and n.get_parent() != room and not room.is_ancestor_of(n):
			continue
		if n.has_method(&"set_sonar_revealed"):
			n.call(&"set_sonar_revealed", revealed)


func _clear_sonar_reveal_all() -> void:
	if not is_inside_tree() or get_tree() == null:
		return
	for n: Node in get_tree().get_nodes_in_group(&"phantom_hunter"):
		if n.has_method(&"set_sonar_revealed"):
			n.call(&"set_sonar_revealed", false)


func _apply_form_sprite(spec: Dictionary) -> void:
	if _form_sprite == null:
		return
	var tex_path: String = String(spec["path"])
	if ResourceLoader.exists(tex_path):
		var tex: Texture2D = load(tex_path) as Texture2D
		if tex != null:
			_form_sprite.texture = tex
	_form_sprite.hframes = int(spec["hframes"])
	_form_sprite.vframes = 1
	_form_sprite.frame = 0
	_form_sprite.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_form_sprite.position = spec["pos"] as Vector2
	_form_sprite.rotation = 0.0
	_form_sprite.flip_h = _facing_sign < 0.0
	_form_sprite.modulate = FORM_SPRITE_MODULATE
	_form_sprite.visible = true


func _apply_capsule_shape(radius: float, height: float, pos: Vector2) -> void:
	if _capsule != null and _collision_shape != null:
		_capsule.radius = radius
		_capsule.height = height
		_collision_shape.position = pos


func _nudge_out_of_solid(prev_form: StringName = &"") -> void:
	if _player == null:
		return
	if _is_stand_clear(_player.global_position):
		return
	var origin: Vector2 = _player.global_position
	var world: World2D = _player.get_world_2d()
	if prev_form == &"roach":
		var dx: float = 12.0
		var excl: Array[RID] = [_player.get_rid()]
		while dx <= 180.0:
			for sgn: float in [-1.0, 1.0]:
				var h_cand := Vector2(origin.x + sgn * dx, origin.y)
				if _is_stand_clear(h_cand):
					if world != null:
						var h_floor_q := PhysicsRayQueryParameters2D.create(h_cand + Vector2(0.0, -12.0), h_cand + Vector2(0.0, 48.0), 1, excl)
						var h_hit: Dictionary = world.direct_space_state.intersect_ray(h_floor_q)
						if not h_hit.is_empty():
							_player.global_position = Vector2(h_cand.x, (h_hit["position"] as Vector2).y)
							return
					else:
						_player.global_position = h_cand
						return
			dx += 12.0
	var step: float = 8.0
	var max_rise: float = 240.0
	var offset: float = step
	while offset <= max_rise:
		var candidate := Vector2(origin.x, origin.y - offset)
		if _is_stand_clear(candidate):
			_player.global_position = candidate
			if world != null:
				var excl: Array[RID] = [_player.get_rid()]
				var down_q := PhysicsRayQueryParameters2D.create(candidate + Vector2(0.0, -12.0), candidate + Vector2(0.0, 24.0), 1, excl)
				var hit: Dictionary = world.direct_space_state.intersect_ray(down_q)
				if not hit.is_empty():
					_player.global_position.y = (hit["position"] as Vector2).y
			return
		offset += step

	var rs: Vector2 = _get_room_size()
	_player.global_position.y = minf(_player.global_position.y, maxf(96.0, rs.y - 80.0))


func _is_stand_clear(foot_pos: Vector2) -> bool:
	return (
		_is_point_clear_solid(foot_pos + Vector2(0.0, -12.0))
		and _is_point_clear_solid(foot_pos + Vector2(0.0, -36.0))
		and _is_point_clear_solid(foot_pos + Vector2(0.0, -64.0))
	)


func _is_point_clear_solid(point: Vector2) -> bool:
	if _player == null:
		return true
	var world: World2D = _player.get_world_2d()
	if world == null:
		return true
	var query := PhysicsPointQueryParameters2D.new()
	query.position = point
	query.collision_mask = 1
	query.exclude = [_player.get_rid()]
	query.collide_with_bodies = true
	query.collide_with_areas = false
	var hits: Array[Dictionary] = world.direct_space_state.intersect_point(query, 1)
	return hits.is_empty()


func _get_room_size() -> Vector2:
	if _player != null:
		var room: Node = _player.get_parent()
		if room != null:
			var val: Variant = room.get(&"room_size")
			if val is Vector2:
				var rs: Vector2 = val as Vector2
				if rs.x > 0.0 and rs.y > 0.0:
					return rs
	return DEFAULT_ROOM_SIZE


func _is_solid_collider(obj: Object) -> bool:
	return obj is StaticBody2D or obj is TileMapLayer


func _snap_cardinal(n: Vector2) -> Vector2:
	if absf(n.x) >= absf(n.y):
		return Vector2.RIGHT if n.x >= 0.0 else Vector2.LEFT
	return Vector2.DOWN if n.y >= 0.0 else Vector2.UP


func _get_axis(neg_action: StringName, pos_action: StringName) -> float:
	var neg: float = 1.0 if _is_action_pressed(neg_action) else 0.0
	var pos: float = 1.0 if _is_action_pressed(pos_action) else 0.0
	return pos - neg


func _is_action_pressed(action: StringName) -> bool:
	if not InputMap.has_action(action):
		return false
	return Input.is_action_pressed(action)


func _is_action_just_pressed(action: StringName) -> bool:
	if not InputMap.has_action(action):
		return false
	return Input.is_action_just_pressed(action)


func _has_sfx_stream(sfx_name: StringName) -> bool:
	var ad: Node = get_node_or_null("/root/AudioDirector")
	return ad != null and ad.has_method(&"get_stream") and ad.call(&"get_stream", sfx_name) != null


func _play_sfx(sfx_name: StringName, volume_db: float, jitter: float, pitch_scale: float) -> void:
	var ad: Node = get_node_or_null("/root/AudioDirector")
	if ad != null and ad.has_method(&"play_sfx"):
		ad.call(&"play_sfx", sfx_name, volume_db, jitter, &"SFX", pitch_scale)
