class_name RegularRat
extends CharacterBody2D
## Burrow of Greed prey creature (35 HP, 8 Light, 1 Heart + KB).
## Joins group &"rat_prey" so CannibalApexRat hunts & feeds on it.
## Strict GDScript 2.0 static typing, zero coroutines.

enum State {
	PATROL,
	FLEE,
	GRABBED,
	STUNNED,
	CORPSE,
}

@export var stats: EnemyStats = null
@export var max_health: float = 35.0
@export var move_speed: float = 155.0
@export var flee_speed: float = 215.0
@export var light_reward: float = 8.0
@export var knockback_resistance: float = 0.0
@export var contact_cooldown: float = 0.9

var corpse_type: StringName = &"rat"
var current_state: State = State.PATROL
var health: float = 35.0
var is_grabbed: bool = false

var _dir: float = 1.0
var _spawn_x: float = 0.0
var _stun_timer: float = 0.0
var _contact_timer: float = 0.0
var _dead: bool = false
var _consumed: bool = false
var _apex_holder: Node2D = null
var _player: PlayerFSM = null

@onready var _sprite: Sprite2D = get_node_or_null("Sprite2D") as Sprite2D
@onready var _collider: CollisionShape2D = get_node_or_null("CollisionShape2D") as CollisionShape2D
@onready var _stepper: UncannyStepper = get_node_or_null("UncannyStepper") as UncannyStepper


func _ready() -> void:
	if stats != null:
		max_health = stats.max_hp
		move_speed = stats.move_speed
		light_reward = stats.sanity_reward
	health = max_health
	_spawn_x = global_position.x
	add_to_group(&"rat_prey")
	var p: Node = get_parent()
	if p != null:
		_player = p.get_node_or_null("Player") as PlayerFSM
	if _stepper != null:
		_stepper.step_fps = stats.step_fps if stats != null else 7.0
		_stepper.set_cycle(PackedInt32Array([0, 1, 2]))


func _physics_process(delta: float) -> void:
	if _dead:
		if _consumed:
			velocity = Vector2.ZERO
			return
		if not is_on_floor():
			velocity.y = minf(velocity.y + get_gravity().y * delta, 900.0)
			velocity.x = move_toward(velocity.x, 0.0, 900.0 * delta)
			move_and_slide()
		else:
			velocity = Vector2.ZERO
		_clamp_corpse_above_room_floor()
		return

	if current_state == State.GRABBED:
		if _apex_holder != null and is_instance_valid(_apex_holder):
			global_position = _apex_holder.global_position + Vector2(0.0, -8.0)
		return

	_contact_timer = maxf(0.0, _contact_timer - delta)
	velocity += get_gravity() * delta

	if current_state == State.STUNNED:
		_stun_timer -= delta
		velocity.x = move_toward(velocity.x, 0.0, 900.0 * delta)
		move_and_slide()
		if _stun_timer <= 0.0:
			current_state = State.PATROL
		return

	var predator: Node2D = _find_nearby_apex(240.0)
	if predator != null:
		current_state = State.FLEE
		_dir = 1.0 if global_position.x >= predator.global_position.x else -1.0
		velocity.x = _dir * flee_speed if _has_floor_ahead() else 0.0
	else:
		current_state = State.PATROL
		if absf(global_position.x - _spawn_x) >= 220.0:
			_dir = -1.0 if global_position.x > _spawn_x else 1.0
		if not _has_floor_ahead():
			_dir *= -1.0
		velocity.x = _dir * move_speed

	if _sprite != null:
		_sprite.flip_h = _dir < 0.0
	move_and_slide()
	if is_on_wall():
		_dir *= -1.0
	_check_player_contact()


func on_grabbed_by_apex(apex: Node2D) -> void:
	if _dead:
		return
	is_grabbed = true
	_apex_holder = apex
	current_state = State.GRABBED
	velocity = Vector2.ZERO
	if _collider != null:
		_collider.set_deferred(&"disabled", true)


func on_released_by_apex(push_dir: float) -> void:
	if _dead:
		return
	is_grabbed = false
	_apex_holder = null
	current_state = State.FLEE
	_dir = 1.0 if push_dir >= 0.0 else -1.0
	velocity = Vector2(_dir * flee_speed, -140.0)
	if _collider != null:
		_collider.set_deferred(&"disabled", false)


func on_consumed_by_apex() -> void:
	if is_in_group(&"rat_prey"):
		remove_from_group(&"rat_prey")
	_dead = true
	_consumed = true
	is_grabbed = false
	_apex_holder = null
	queue_free()


func take_damage(amount: float) -> void:
	if _dead or amount <= 0.0:
		return
	health -= amount
	if health <= 0.0:
		_die()
		return
	if _stepper != null:
		_stepper.set_locked_frame(3)
		_stepper.trigger_hit_feedback(4.0, Color(1.35, 0.55, 0.55, 1.0))
	var ad: Node = get_node_or_null("/root/AudioDirector")
	if ad != null:
		ad.call(&"play_sfx", &"flesh_impact", -6.0, 0.06)


func apply_knockback(impulse: Vector2) -> void:
	if _dead or is_grabbed:
		return
	var scale_kb: float = maxf(0.0, 1.0 - knockback_resistance)
	velocity.x = impulse.x * scale_kb
	velocity.y = minf(velocity.y, impulse.y * scale_kb)


func apply_stun(duration: float) -> void:
	if _dead or is_grabbed or duration <= 0.0:
		return
	_stun_timer = maxf(_stun_timer, duration)
	current_state = State.STUNNED


func is_dead() -> bool:
	return _dead


func is_corpse() -> bool:
	return _dead and not _consumed


func is_dissolving() -> bool:
	return _stepper != null and _stepper.is_dissolving()


func consume_corpse() -> StringName:
	if not is_corpse():
		return &""
	_consumed = true
	velocity = Vector2.ZERO
	if _collider != null:
		_collider.set_deferred(&"disabled", true)
	if is_in_group(&"consumable_corpse"):
		remove_from_group(&"consumable_corpse")
	if _stepper != null:
		_stepper.start_dissolve(true)
	else:
		queue_free()
	return corpse_type


func _die() -> void:
	_dead = true
	current_state = State.CORPSE
	is_grabbed = false
	_apex_holder = null
	velocity = Vector2.ZERO
	collision_layer = 0
	collision_mask = 1
	if _collider != null:
		_collider.set_deferred(&"disabled", false)
	if is_in_group(&"rat_prey"):
		remove_from_group(&"rat_prey")
	add_to_group(&"consumable_corpse")
	if _sprite != null:
		_sprite.modulate = Color(0.68, 0.66, 0.68, 0.92)
	if _stepper != null:
		_stepper.base_modulate = Color(0.68, 0.66, 0.68, 0.92)
		_stepper.set_locked_frame(4)
	GameState.notify_enemy_killed(light_reward, &"regular_rat")
	GameState.emit_combat_impact(global_position + Vector2(0.0, -14.0), 0.018, 0.010, 0.10, 6.0, 0.05)
	AudioController.play_kill_chime()
	var ad: Node = get_node_or_null("/root/AudioDirector")
	if ad != null:
		ad.call(&"play_sfx", &"flesh_impact", -6.0, 0.05)


func _find_nearby_apex(max_dist: float) -> Node2D:
	var tree: SceneTree = get_tree()
	if tree == null:
		return null
	var best: Node2D = null
	var best_d: float = max_dist
	for n in tree.get_nodes_in_group(&"rat_apex"):
		var apex := n as Node2D
		if apex == null or not is_instance_valid(apex):
			continue
		if apex.has_method(&"is_dead") and bool(apex.call(&"is_dead")):
			continue
		if apex.get_parent() != get_parent():
			continue
		var d: float = global_position.distance_to(apex.global_position)
		if d < best_d:
			best_d = d
			best = apex
	return best


func _has_floor_ahead() -> bool:
	if not is_on_floor():
		return true
	if get_world_2d() == null:
		return true
	var space: PhysicsDirectSpaceState2D = get_world_2d().direct_space_state
	var origin: Vector2 = global_position + Vector2(_dir * 26.0, -12.0)
	var excl: Array[RID] = [get_rid()]
	var q := PhysicsRayQueryParameters2D.create(origin, origin + Vector2(0.0, 48.0), 1, excl)
	return not space.intersect_ray(q).is_empty()


func _check_player_contact() -> void:
	if _contact_timer > 0.0 or is_grabbed:
		return
	var p: PlayerFSM = _find_player()
	if p == null or p.is_hurt_invulnerable():
		return
	if absf(p.global_position.x - global_position.x) <= 36.0 and absf(p.global_position.y - global_position.y) <= 44.0:
		p.take_heart_damage(1, global_position, 0.0, true)
		_contact_timer = contact_cooldown


func _clamp_corpse_above_room_floor() -> void:
	var p: Node = get_parent()
	if p != null:
		var val: Variant = p.get(&"room_size")
		if val is Vector2 and (val as Vector2).y > 0.0 and global_position.y > (val as Vector2).y - 76.0:
			global_position.y = (val as Vector2).y - 80.0
			velocity = Vector2.ZERO


func _find_player() -> PlayerFSM:
	if _player != null and is_instance_valid(_player):
		return _player
	var parent_node: Node = get_parent()
	if parent_node != null:
		_player = parent_node.get_node_or_null("Player") as PlayerFSM
	return _player
