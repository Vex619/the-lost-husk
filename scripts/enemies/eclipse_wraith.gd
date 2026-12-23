class_name EclipseWraith
extends CharacterBody2D
## Blood-Moon flying sky predator (5 frames, 160x128, zero gravity).
## Hovers aloft above the player's X, flares crimson on telegraph, and performs a steep
## parabolic crescent swoop dropping 2 draining crimson ash cinders.

enum State {
	STALK_SKY,
	ECLIPSE_TELEGRAPH,
	CRESCENT_SWOOP,
	RECOVER_ASCEND,
	DEAD,
}

@export var stats: EnemyStats = null
@export var max_health: float = 50.0
@export var move_speed: float = 195.0
@export var hover_height: float = 210.0
@export var aggro_range_x: float = 620.0
@export var stalk_duration: float = 1.45
@export var telegraph_duration: float = 0.50
@export var swoop_duration: float = 0.78
@export var recover_duration: float = 0.95
@export var sanity_reward: float = 30.0
@export var contact_sanity_damage: float = 14.0
@export var cinder_sanity_damage: float = 9.0
@export var contact_poison_duration: float = 2.0

var current_state: State = State.STALK_SKY
var health: float = 50.0

var _direction: float = -1.0
var _anchor_y: float = 0.0
var _hover_phase: float = 0.0
var _state_timer: float = 0.0
var _swoop_elapsed: float = 0.0
var _swoop_start: Vector2 = Vector2.ZERO
var _swoop_end: Vector2 = Vector2.ZERO
var _swoop_peak_y: float = 0.0
var _cinders_dropped: int = 0
var _hurt_timer: float = 0.0
var _contact_timer: float = 0.0
var _ash_cinders: Array[Dictionary] = []

@onready var _sprite: Sprite2D = get_node_or_null("Sprite2D") as Sprite2D
@onready var _collider: CollisionShape2D = get_node_or_null("CollisionShape2D") as CollisionShape2D
@onready var _stepper: UncannyStepper = get_node_or_null("UncannyStepper") as UncannyStepper


func _ready() -> void:
	if stats != null:
		max_health = stats.max_hp
		move_speed = stats.move_speed
		sanity_reward = stats.sanity_reward
		telegraph_duration = stats.telegraph_time
		recover_duration = stats.recover_time
	health = max_health
	_anchor_y = global_position.y
	if _sprite != null:
		_sprite.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	if _stepper != null:
		_stepper.step_fps = stats.step_fps if stats != null else 7.0
	_enter_state(State.STALK_SKY)


func _exit_tree() -> void:
	_clear_cinders()


func _physics_process(delta: float) -> void:
	_update_cinders(delta)
	if current_state == State.DEAD:
		return

	_hover_phase += delta * 3.1
	_contact_timer = maxf(0.0, _contact_timer - delta)
	if _hurt_timer > 0.0:
		_hurt_timer = maxf(0.0, _hurt_timer - delta)
		if _hurt_timer == 0.0:
			_apply_state_visuals(current_state)

	var player: Node2D = _find_player()

	match current_state:
		State.STALK_SKY:
			_state_stalk_sky(delta, player)
		State.ECLIPSE_TELEGRAPH:
			_state_telegraph(delta, player)
		State.CRESCENT_SWOOP:
			_state_swoop(delta)
		State.RECOVER_ASCEND:
			_state_recover_ascend(delta, player)
		State.DEAD:
			pass

	if _sprite != null:
		_sprite.flip_h = _direction < 0.0

	move_and_slide()
	_check_player_contact(player)


func trigger_swoop_now() -> void:
	if current_state == State.DEAD:
		return
	current_state = State.CRESCENT_SWOOP
	_enter_state(State.CRESCENT_SWOOP)


func get_active_cinder_count() -> int:
	var kept: Array[Dictionary] = []
	for item: Dictionary in _ash_cinders:
		var node: Node = item["node"] as Node
		if node != null and is_instance_valid(node) and not node.is_queued_for_deletion():
			kept.append(item)
	_ash_cinders = kept
	return _ash_cinders.size()


func take_damage(amount: float) -> void:
	if current_state == State.DEAD or amount <= 0.0:
		return
	health -= amount
	if health <= 0.0:
		current_state = State.DEAD
		velocity = Vector2.ZERO
		_clear_cinders()
		if _collider != null:
			_collider.set_deferred(&"disabled", true)
		GameState.notify_enemy_killed(sanity_reward, &"eclipse_wraith")
		GameState.emit_combat_impact(global_position + Vector2(0.0, -56.0), 0.026, 0.012, 0.14, 8.0, 0.05)
		AudioController.play_kill_chime()
		var ad_dead: Node = get_node_or_null("/root/AudioDirector")
		if ad_dead != null:
			ad_dead.call(&"play_sfx", &"bayer_dissolve", -6.0, 0.06)
		if _stepper != null:
			_stepper.set_locked_frame(4)
			_stepper.start_dissolve(true)
		else:
			queue_free()
		return

	_hurt_timer = 0.14
	var ad_hit: Node = get_node_or_null("/root/AudioDirector")
	if ad_hit != null:
		ad_hit.call(&"play_sfx", &"flesh_impact", -6.0, 0.06)
	if _stepper != null:
		_stepper.set_locked_frame(4)
		_stepper.trigger_hit_feedback(5.0, Color(1.38, 0.55, 0.55, 1.0))


func is_dissolving() -> bool:
	return _stepper != null and _stepper.is_dissolving()


func _enter_state(state: State) -> void:
	var player: Node2D = _find_player()
	match state:
		State.STALK_SKY:
			_state_timer = stalk_duration
		State.ECLIPSE_TELEGRAPH:
			velocity = Vector2.ZERO
			_state_timer = telegraph_duration
			_face_player(player)
		State.CRESCENT_SWOOP:
			_swoop_elapsed = 0.0
			_cinders_dropped = 0
			_swoop_start = global_position
			_face_player(player)
			var target_x: float = player.global_position.x if player != null else global_position.x + _direction * 220.0
			var target_y: float = (player.global_position.y - 28.0) if player != null else global_position.y + hover_height
			var span: float = maxf(absf(target_x - _swoop_start.x), 140.0)
			_direction = 1.0 if target_x >= _swoop_start.x else -1.0
			_swoop_end = Vector2(_swoop_start.x + _direction * (span * 1.45), _swoop_start.y - 16.0)
			_swoop_peak_y = maxf(target_y, _swoop_start.y + 120.0)
		State.RECOVER_ASCEND:
			_state_timer = recover_duration
		State.DEAD:
			velocity = Vector2.ZERO
	_apply_state_visuals(state)


func _apply_state_visuals(state: State) -> void:
	var tint := Color(1.0, 1.0, 1.0, 1.0)
	match state:
		State.STALK_SKY:
			tint = Color(1.0, 0.96, 0.96, 1.0)
			if _stepper != null:
				_stepper.set_cycle(PackedInt32Array([0, 1]))
		State.ECLIPSE_TELEGRAPH:
			tint = Color(1.38, 0.50, 0.50, 1.0)
			if _stepper != null:
				_stepper.set_locked_frame(2)
		State.CRESCENT_SWOOP:
			tint = Color(1.22, 0.68, 0.68, 1.0)
			if _stepper != null:
				_stepper.set_locked_frame(3)
		State.RECOVER_ASCEND:
			tint = Color(0.90, 0.88, 0.90, 1.0)
			if _stepper != null:
				_stepper.set_cycle(PackedInt32Array([0, 1]))
		State.DEAD:
			if _stepper != null:
				_stepper.set_locked_frame(4)
	if _stepper != null:
		_stepper.base_modulate = tint
	if _sprite != null and _hurt_timer <= 0.0:
		_sprite.modulate = tint


func _state_stalk_sky(delta: float, player: Node2D) -> void:
	var target_x: float = player.global_position.x if player != null else global_position.x
	var target_y: float = (player.global_position.y - hover_height) if player != null else _anchor_y
	target_y += sin(_hover_phase) * 14.0
	var desired_vel := Vector2(
		clampf((target_x - global_position.x) * 2.2, -move_speed, move_speed),
		clampf((target_y - global_position.y) * 3.0, -move_speed, move_speed)
	)
	velocity = velocity.lerp(desired_vel, minf(1.0, delta * 5.0))
	_face_player(player)
	_state_timer -= delta
	if _state_timer <= 0.0 and player != null and absf(player.global_position.x - global_position.x) <= aggro_range_x:
		current_state = State.ECLIPSE_TELEGRAPH
		_enter_state(State.ECLIPSE_TELEGRAPH)


func _state_telegraph(delta: float, player: Node2D) -> void:
	velocity = velocity.lerp(Vector2.ZERO, minf(1.0, delta * 10.0))
	_face_player(player)
	_state_timer -= delta
	if _state_timer <= 0.0:
		current_state = State.CRESCENT_SWOOP
		_enter_state(State.CRESCENT_SWOOP)


func _state_swoop(delta: float) -> void:
	_swoop_elapsed += delta
	var t: float = clampf(_swoop_elapsed / maxf(swoop_duration, 0.05), 0.0, 1.0)
	var base_pos: Vector2 = _swoop_start.lerp(_swoop_end, t)
	var dive_depth: float = (_swoop_peak_y - _swoop_start.y) * (4.0 * t * (1.0 - t))
	var next_pos := Vector2(base_pos.x, base_pos.y + dive_depth)
	velocity = (next_pos - global_position) / maxf(delta, 0.001)

	if _cinders_dropped == 0 and _swoop_elapsed >= 0.05:
		_spawn_ash_cinder()
		_cinders_dropped = 1
	elif _cinders_dropped == 1 and _swoop_elapsed >= 0.25:
		_spawn_ash_cinder()
		_cinders_dropped = 2

	if t >= 1.0:
		current_state = State.RECOVER_ASCEND
		_enter_state(State.RECOVER_ASCEND)


func _state_recover_ascend(delta: float, player: Node2D) -> void:
	var target_y: float = (player.global_position.y - hover_height) if player != null else _anchor_y
	var desired_vy: float = clampf((target_y - global_position.y) * 3.0, -move_speed * 1.1, move_speed * 0.6)
	velocity.x = move_toward(velocity.x, 0.0, 260.0 * delta)
	velocity.y = move_toward(velocity.y, desired_vy, 420.0 * delta)
	_state_timer -= delta
	if _state_timer <= 0.0:
		current_state = State.STALK_SKY
		_enter_state(State.STALK_SKY)


func _spawn_ash_cinder() -> void:
	var room: Node = get_parent()
	if room == null:
		return
	var cinder := Polygon2D.new()
	cinder.name = &"CrimsonAshCinder"
	cinder.z_index = 2
	cinder.position = global_position + Vector2(0.0, -24.0)
	cinder.color = Color(0.651, 0.204, 0.204, 0.94) # #A63434 eclipse crimson
	cinder.polygon = PackedVector2Array([
		Vector2(-8.0, -6.0), Vector2(0.0, -10.0), Vector2(8.0, -4.0), Vector2(6.0, 8.0), Vector2(-6.0, 8.0),
	])
	room.add_child(cinder)
	_ash_cinders.append({
		"node": cinder,
		"vel": Vector2(_direction * 28.0, 45.0),
		"life": 2.2,
	})


func _update_cinders(delta: float) -> void:
	if _ash_cinders.is_empty():
		return
	var player: PlayerFSM = _find_player() as PlayerFSM
	var kept: Array[Dictionary] = []
	for item: Dictionary in _ash_cinders:
		var node: Node2D = item["node"] as Node2D
		var life: float = float(item["life"]) - delta
		if node == null or not is_instance_valid(node) or life <= 0.0:
			if node != null and is_instance_valid(node):
				node.queue_free()
			continue
		var vel: Vector2 = item["vel"] as Vector2
		vel.y += 140.0 * delta
		node.position += vel * delta
		var consumed: bool = false
		if player != null and not player.is_hurt_invulnerable():
			if node.global_position.distance_to(player.global_position + Vector2(0.0, -36.0)) <= 30.0:
				player.take_heavy_hit(cinder_sanity_damage, contact_poison_duration, node.global_position)
				consumed = true
		if consumed:
			node.queue_free()
			continue
		item["vel"] = vel
		item["life"] = life
		kept.append(item)
	_ash_cinders = kept


func _clear_cinders() -> void:
	for item: Dictionary in _ash_cinders:
		var node: Node = item["node"] as Node
		if node != null and is_instance_valid(node):
			node.queue_free()
	_ash_cinders.clear()


func _check_player_contact(player_node: Node2D) -> void:
	if _contact_timer > 0.0:
		return
	var target: PlayerFSM = null
	for i in range(get_slide_collision_count()):
		var col: Object = get_slide_collision(i).get_collider()
		if col is PlayerFSM:
			target = col as PlayerFSM
			break
	if target == null and player_node is PlayerFSM:
		var p: PlayerFSM = player_node as PlayerFSM
		if absf(p.global_position.x - global_position.x) <= 56.0 and absf(p.global_position.y - 36.0 - (global_position.y - 64.0)) <= 56.0:
			target = p
	if target != null and not target.is_hurt_invulnerable():
		target.take_heavy_hit(contact_sanity_damage, contact_poison_duration, global_position)
		_contact_timer = 1.0


func _face_player(player: Node2D) -> void:
	if player == null:
		return
	if absf(player.global_position.x - global_position.x) > 4.0:
		_direction = 1.0 if player.global_position.x >= global_position.x else -1.0


func _find_player() -> Node2D:
	var p: Node = get_parent()
	if p == null:
		return null
	return p.get_node_or_null("Player") as Node2D
