class_name BorrowedFace
extends XDimensionCreature
## Delayed mirror mimic in X-Dimension (Compendium §3.2, P21).
## Passively mirrors the player's last pose and facing outside safe Light.
## At Zero-Light records player actions (melee, shard, pebble, jump) into a
## delayed queue and executes a non-instant echo copy after copy_delay_sec so
## players can bait a safe action and reposition before it fires.
## Strictly typed GDScript 2.0, zero coroutines.

const GRAVITY_FALLBACK: float = 980.0
const JUMP_ECHO_VEL_Y: float = -460.0
const BOLT_SPEED: float = 380.0
const BOLT_RANGE_PX: float = 460.0
const MELEE_ECHO_RANGE_PX: float = 82.0
const ECHO_OUTLINE_COL: Color = Color(0.05, 0.06, 0.06, 0.90)
const ECHO_FILL_COL: Color = Color(0.92, 0.96, 0.94, 0.92)

@export var copy_delay_sec: float = 0.70
@export var action_queue_max: int = 8

var _mimicked_pose: StringName = &"idle"
var _action_queue: Array[Dictionary] = []
var _last_copied_action: StringName = &""
var _copied_action_count: int = 0
var _player_connected: Node = null
var _prev_player_state: int = -1
var _echo_clock: float = 0.0
var _slash_visual_timer: float = 0.0
var _slash_dir: Vector2 = Vector2.RIGHT
var _echo_bolts: Array[Dictionary] = []


func _init() -> void:
	motion_mode = CharacterBody2D.MOTION_MODE_GROUNDED
	creature_id = &"borrowed_face"
	max_health = 78.0
	move_speed = 155.0
	light_reward = 18.0
	knockback_resistance = 0.25
	activation_cue = &"dry_click"
	passive_habit = PassiveHabit.GROOM
	passive_step_fps = 4.0
	hostile_step_fps = 8.0


func _on_creature_ready() -> void:
	motion_mode = CharacterBody2D.MOTION_MODE_GROUNDED
	_connect_player_signals()
	if _stepper != null:
		_stepper.set_locked_frame(0)
	queue_redraw()


func _exit_tree() -> void:
	_disconnect_player_signals()
	super._exit_tree()


func _connect_player_signals() -> void:
	var pl: PlayerFSM = _find_player()
	if pl == null or pl == _player_connected:
		return
	_disconnect_player_signals()
	_player_connected = pl
	if pl.has_signal(&"melee_attack_triggered"):
		var cb_m := Callable(self, &"_on_player_melee")
		if not pl.is_connected(&"melee_attack_triggered", cb_m):
			pl.connect(&"melee_attack_triggered", cb_m)
	if pl.has_signal(&"shard_attack_triggered"):
		var cb_s := Callable(self, &"_on_player_shard")
		if not pl.is_connected(&"shard_attack_triggered", cb_s):
			pl.connect(&"shard_attack_triggered", cb_s)
	if pl.has_signal(&"pebble_thrown"):
		var cb_p := Callable(self, &"_on_player_pebble")
		if not pl.is_connected(&"pebble_thrown", cb_p):
			pl.connect(&"pebble_thrown", cb_p)


func _disconnect_player_signals() -> void:
	if _player_connected == null or not is_instance_valid(_player_connected):
		_player_connected = null
		return
	for pair: Array in [
		[&"melee_attack_triggered", &"_on_player_melee"],
		[&"shard_attack_triggered", &"_on_player_shard"],
		[&"pebble_thrown", &"_on_player_pebble"],
	]:
		var sig: StringName = pair[0] as StringName
		var cb := Callable(self, pair[1] as StringName)
		if _player_connected.has_signal(sig) and _player_connected.is_connected(sig, cb):
			_player_connected.disconnect(sig, cb)
	_player_connected = null


func _on_player_melee(dir: Vector2) -> void:
	var f: float = 1.0 if dir.x >= 0.0 else -1.0
	var p: Vector2 = _player_connected.global_position if _player_connected != null else global_position
	record_player_action(&"melee", p, f)


func _on_player_shard(facing: float) -> void:
	var p: Vector2 = _player_connected.global_position if _player_connected != null else global_position
	record_player_action(&"shard", p, facing)


func _on_player_pebble(_pebble: Node2D) -> void:
	var f: float = 1.0
	var p: Vector2 = global_position
	if _player_connected != null:
		p = _player_connected.global_position
		f = float(_player_connected.get(&"facing_direction"))
	record_player_action(&"pebble", p, f)


func record_player_action(action_kind: StringName, world_pos: Vector2, facing: float) -> void:
	_mimicked_pose = action_kind
	_facing_sign = 1.0 if facing >= 0.0 else -1.0
	if _sprite != null:
		_sprite.flip_h = _facing_sign < 0.0
	_apply_pose_frame(action_kind)
	if x_mode != XMode.HOSTILE or _dead:
		return
	if _action_queue.size() >= action_queue_max:
		_action_queue.remove_at(0)
	_action_queue.append({
		"kind": action_kind,
		"pos": world_pos,
		"facing": _facing_sign,
		"due_at": _echo_clock + maxf(copy_delay_sec, 0.15),
	})


func _apply_pose_frame(pose: StringName) -> void:
	if _stepper == null:
		return
	match pose:
		&"run":
			_stepper.set_locked_frame(1)
		&"jump":
			_stepper.set_locked_frame(2)
		&"melee":
			_stepper.set_locked_frame(3)
		&"shard", &"pebble":
			_stepper.set_locked_frame(4)
		&"stagger":
			_stepper.set_locked_frame(5)
		_:
			_stepper.set_locked_frame(0)


func _on_became_hostile() -> void:
	_action_queue.clear()
	_connect_player_signals()
	queue_redraw()


func _on_became_passive() -> void:
	_action_queue.clear()
	_slash_visual_timer = 0.0
	_echo_bolts.clear()
	queue_redraw()


func _physics_process(delta: float) -> void:
	if _dead or x_mode == XMode.DEAD:
		return
	_echo_clock += delta
	_slash_visual_timer = maxf(0.0, _slash_visual_timer - delta)
	_tick_common(delta)
	_apply_gravity(delta)
	_connect_player_signals()
	_poll_player_pose()
	_step_echo_bolts(delta)

	if x_mode == XMode.STAGGERED:
		velocity.x = move_toward(velocity.x, 0.0, 340.0 * delta)
		_apply_pose_frame(&"stagger")
		move_and_slide()
		_enforce_safe_light_boundary(false)
	elif x_mode == XMode.PASSIVE:
		velocity.x = move_toward(velocity.x, 0.0, 380.0 * delta)
		move_and_slide()
		_enforce_safe_light_boundary(false)
	elif x_mode == XMode.HOSTILE:
		_step_hostile(delta)

	queue_redraw()


func _apply_gravity(delta: float) -> void:
	if not is_on_floor():
		var g: float = maxf(get_gravity().y, GRAVITY_FALLBACK)
		velocity.y = minf(velocity.y + g * delta, 900.0)
	elif velocity.y > 0.0:
		velocity.y = 0.0


func _poll_player_pose() -> void:
	var pl: PlayerFSM = _find_player()
	if pl == null or not is_instance_valid(pl):
		return
	var st: int = int(pl.get(&"current_state"))
	if st != _prev_player_state:
		if st == int(PlayerFSM.State.JUMP):
			record_player_action(&"jump", pl.global_position, float(pl.get(&"facing_direction")))
		elif st == int(PlayerFSM.State.RUN) and _action_queue.is_empty():
			_mimicked_pose = &"run"
			_apply_pose_frame(&"run")
		elif st == int(PlayerFSM.State.IDLE) and _action_queue.is_empty():
			_mimicked_pose = &"idle"
			_apply_pose_frame(&"idle")
		_prev_player_state = st
	if x_mode == XMode.PASSIVE:
		var dx: float = pl.global_position.x - global_position.x
		if absf(dx) > 6.0:
			_facing_sign = 1.0 if dx >= 0.0 else -1.0
			if _sprite != null:
				_sprite.flip_h = _facing_sign < 0.0


func _step_hostile(delta: float) -> void:
	if not _action_queue.is_empty() and _echo_clock >= float(_action_queue[0]["due_at"]):
		var act: Dictionary = _action_queue.pop_front()
		_execute_copied_action(act)
	else:
		var pl: PlayerFSM = _find_player()
		if pl != null and is_instance_valid(pl):
			var dx: float = pl.global_position.x - global_position.x
			if absf(dx) > 100.0:
				_facing_sign = 1.0 if dx >= 0.0 else -1.0
				velocity.x = move_toward(velocity.x, _facing_sign * move_speed * 0.65, 320.0 * delta)
			else:
				velocity.x = move_toward(velocity.x, 0.0, 360.0 * delta)
			if _sprite != null:
				_sprite.flip_h = _facing_sign < 0.0

	move_and_slide()
	_enforce_safe_light_boundary(false)
	_check_player_contact(38.0)


func _execute_copied_action(act: Dictionary) -> void:
	var kind: StringName = act["kind"] as StringName
	var f: float = float(act["facing"])
	_facing_sign = 1.0 if f >= 0.0 else -1.0
	if _sprite != null:
		_sprite.flip_h = _facing_sign < 0.0
	_last_copied_action = kind
	_copied_action_count += 1
	_apply_pose_frame(kind)
	_play_xdim_cue(&"dry_click", -7.0, 0.85)

	var pl: PlayerFSM = _find_player()
	match kind:
		&"melee":
			_slash_dir = Vector2(_facing_sign, 0.0)
			_slash_visual_timer = 0.28
			velocity.x = _facing_sign * move_speed * 1.45
			if pl != null and is_instance_valid(pl):
				var d: Vector2 = pl.global_position - global_position
				if absf(d.x) <= MELEE_ECHO_RANGE_PX and absf(d.y) <= 64.0 and d.x * _facing_sign >= -16.0:
					if pl.has_method(&"take_heart_damage"):
						pl.call(&"take_heart_damage", contact_damage_hearts, global_position)
		&"jump":
			if is_on_floor():
				velocity.y = JUMP_ECHO_VEL_Y
			velocity.x = _facing_sign * move_speed * 1.15
		&"shard", &"pebble":
			_echo_bolts.append({
				"pos": global_position + Vector2(_facing_sign * 26.0, -34.0),
				"vel": Vector2(_facing_sign * BOLT_SPEED, 0.0),
				"traveled": 0.0,
			})


func _step_echo_bolts(delta: float) -> void:
	if _echo_bolts.is_empty():
		return
	var pl: PlayerFSM = _find_player()
	var has_pl: bool = pl != null and is_instance_valid(pl)
	var pl_c: Vector2 = pl.global_position + Vector2(0.0, -32.0) if has_pl else Vector2.INF
	var i: int = _echo_bolts.size() - 1
	while i >= 0:
		var b: Dictionary = _echo_bolts[i]
		var step_v: Vector2 = (b["vel"] as Vector2) * delta
		var p: Vector2 = (b["pos"] as Vector2) + step_v
		var tr: float = float(b["traveled"]) + step_v.length()
		var drop: bool = tr >= BOLT_RANGE_PX
		if not drop and has_pl and p.distance_squared_to(pl_c) <= 26.0 * 26.0:
			if pl.has_method(&"take_heart_damage"):
				pl.call(&"take_heart_damage", contact_damage_hearts, p)
			drop = true
		if drop:
			_echo_bolts.remove_at(i)
		else:
			b["pos"] = p
			b["traveled"] = tr
			_echo_bolts[i] = b
		i -= 1


func _draw() -> void:
	if _dead or x_mode == XMode.DEAD:
		return
	# Queued action echo ring preview while waiting to execute delayed copy
	if not _action_queue.is_empty() and x_mode == XMode.HOSTILE:
		var next_due: float = float(_action_queue[0]["due_at"])
		var frac: float = clampf(1.0 - (next_due - _echo_clock) / maxf(copy_delay_sec, 0.01), 0.0, 1.0)
		draw_arc(Vector2(0.0, -38.0), lerpf(34.0, 14.0, frac), 0.0, TAU, 16, ECHO_FILL_COL, 1.8)

	if _slash_visual_timer > 0.0:
		var cx: float = _slash_dir.x * 46.0
		var quad := PackedVector2Array([
			Vector2(cx - 12.0, -56.0),
			Vector2(cx + 16.0, -40.0),
			Vector2(cx + 12.0, -16.0),
			Vector2(cx - 14.0, -28.0),
		])
		draw_colored_polygon(quad, ECHO_FILL_COL)
		draw_polyline(PackedVector2Array([quad[0], quad[1], quad[2], quad[3], quad[0]]), ECHO_OUTLINE_COL, 1.6)

	for b: Dictionary in _echo_bolts:
		var lp: Vector2 = (b["pos"] as Vector2) - global_position
		draw_circle(lp, 7.0, ECHO_OUTLINE_COL)
		draw_circle(lp, 5.0, ECHO_FILL_COL)


func get_mimicked_pose() -> StringName:
	return _mimicked_pose


func get_queued_action_count() -> int:
	return _action_queue.size()


func get_last_copied_action() -> StringName:
	return _last_copied_action


func get_copied_action_count() -> int:
	return _copied_action_count
