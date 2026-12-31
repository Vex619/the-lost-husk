class_name CannibalApexRat
extends CharacterBody2D
## Cannibal Apex Rat (Character Bible §3.2 exact values).
## Hunts & feeds on RegularRat prey: 0..4 stacks, -4 max HP/stack (min 40),
## +15 speed/stack (base 115), +1% size/stack, 2 Hearts at 3+ stacks,
## 10 + 3*stacks Light reward. Knockback during FEEDING releases prey!
## Strict GDScript 2.0 static typing, zero coroutines.

enum State {
	PATROL,
	HUNT_PREY,
	FEEDING,
	CHASE_PLAYER,
	LUNGE,
	STUNNED,
	CORPSE,
}

const BASE_MAX_HP: float = 85.0
const MIN_MAX_HP: float = 40.0
const HP_LOSS_PER_STACK: float = 4.0
const BASE_SPEED: float = 115.0
const SPEED_PER_STACK: float = 15.0
const MAX_STACKS: int = 4
const SIZE_PER_STACK: float = 0.01
const BASE_LIGHT_REWARD: float = 10.0
const LIGHT_PER_STACK: float = 3.0

@export var stats: EnemyStats = null
@export var max_health: float = BASE_MAX_HP
@export var knockback_resistance: float = 0.0
@export var prey_scan_range: float = 560.0
@export var aggro_range: float = 420.0
@export var feeding_duration: float = 0.65
@export var contact_cooldown: float = 0.9

var corpse_type: StringName = &"rat"
var current_state: State = State.PATROL
var health: float = BASE_MAX_HP
var feeding_stacks: int = 0

var _facing: float = 1.0
var _spawn_x: float = 0.0
var _state_timer: float = 0.0
var _stun_timer: float = 0.0
var _contact_timer: float = 0.0
var _dead: bool = false
var _consumed: bool = false
var _grabbed_prey: Node2D = null
var _player: PlayerFSM = null

@onready var _sprite: Sprite2D = get_node_or_null("Sprite2D") as Sprite2D
@onready var _collider: CollisionShape2D = get_node_or_null("CollisionShape2D") as CollisionShape2D
@onready var _stepper: UncannyStepper = get_node_or_null("UncannyStepper") as UncannyStepper


func _ready() -> void:
	max_health = BASE_MAX_HP
	health = max_health
	_spawn_x = global_position.x
	add_to_group(&"rat_apex")
	var p: Node = get_parent()
	if p != null:
		_player = p.get_node_or_null("Player") as PlayerFSM
	if _stepper != null:
		_stepper.step_fps = stats.step_fps if stats != null else 7.0
		_stepper.set_cycle(PackedInt32Array([0, 1]))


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

	_contact_timer = maxf(0.0, _contact_timer - delta)
	_state_timer = maxf(0.0, _state_timer - delta)
	velocity += get_gravity() * delta

	match current_state:
		State.PATROL:
			_state_patrol()
		State.HUNT_PREY:
			_state_hunt_prey()
		State.FEEDING:
			_state_feeding(delta)
		State.CHASE_PLAYER:
			_state_chase_player()
		State.LUNGE:
			_state_lunge(delta)
		State.STUNNED:
			_state_stunned(delta)
		State.CORPSE:
			pass

	if _sprite != null:
		_sprite.flip_h = _facing < 0.0
	move_and_slide()
	if is_on_wall() and current_state == State.PATROL:
		_facing *= -1.0


func _state_patrol() -> void:
	if feeding_stacks < MAX_STACKS:
		var prey: Node2D = _find_nearest_prey()
		if prey != null:
			_grabbed_prey = prey
			current_state = State.HUNT_PREY
			return
	var p: PlayerFSM = _find_player()
	if p != null and absf(p.global_position.x - global_position.x) <= aggro_range and absf(p.global_position.y - global_position.y) <= 140.0:
		current_state = State.CHASE_PLAYER
		return
	if absf(global_position.x - _spawn_x) >= 240.0:
		_facing = -1.0 if global_position.x > _spawn_x else 1.0
	if not _has_floor_ahead():
		_facing *= -1.0
	velocity.x = _facing * get_effective_speed() * 0.72


func _state_hunt_prey() -> void:
	if feeding_stacks >= MAX_STACKS or _grabbed_prey == null or not is_instance_valid(_grabbed_prey) or ( _grabbed_prey.has_method(&"is_dead") and bool(_grabbed_prey.call(&"is_dead")) ):
		_grabbed_prey = null
		current_state = State.PATROL
		return
	_facing = 1.0 if _grabbed_prey.global_position.x >= global_position.x else -1.0
	var dx: float = absf(_grabbed_prey.global_position.x - global_position.x)
	var dy: float = absf(_grabbed_prey.global_position.y - global_position.y)
	if dx <= 52.0 and dy <= 52.0:
		force_start_feeding(_grabbed_prey)
		return
	velocity.x = _facing * get_effective_speed() if _has_floor_ahead() else 0.0


func _state_feeding(delta: float) -> void:
	velocity.x = move_toward(velocity.x, 0.0, 900.0 * delta)
	if _grabbed_prey == null or not is_instance_valid(_grabbed_prey):
		current_state = State.PATROL
		if _stepper != null:
			_stepper.set_cycle(PackedInt32Array([0, 1]))
		return
	if _state_timer <= 0.0:
		_complete_feeding()


func _state_chase_player() -> void:
	if feeding_stacks < MAX_STACKS:
		var prey: Node2D = _find_nearest_prey()
		if prey != null and global_position.distance_to(prey.global_position) <= 220.0:
			_grabbed_prey = prey
			current_state = State.HUNT_PREY
			return
	var p: PlayerFSM = _find_player()
	if p == null or absf(p.global_position.x - global_position.x) > aggro_range * 1.4:
		current_state = State.PATROL
		return
	_facing = 1.0 if p.global_position.x >= global_position.x else -1.0
	var dx: float = absf(p.global_position.x - global_position.x)
	var dy: float = absf(p.global_position.y - global_position.y)
	if dx <= 120.0 and dy <= 76.0:
		current_state = State.LUNGE
		_state_timer = 0.42
		velocity.x = _facing * (get_effective_speed() * 1.75)
		if _stepper != null:
			_stepper.set_locked_frame(3)
		return
	velocity.x = _facing * get_effective_speed() if _has_floor_ahead() else 0.0
	_check_player_contact(54.0)


func _state_lunge(delta: float) -> void:
	velocity.x = move_toward(velocity.x, 0.0, 320.0 * delta)
	_check_player_contact(62.0)
	if _state_timer <= 0.0:
		current_state = State.CHASE_PLAYER
		if _stepper != null:
			_stepper.set_cycle(PackedInt32Array([0, 1]))


func _state_stunned(delta: float) -> void:
	_stun_timer -= delta
	velocity.x = move_toward(velocity.x, 0.0, 900.0 * delta)
	if _stun_timer <= 0.0:
		current_state = State.PATROL
		if _stepper != null:
			_stepper.set_cycle(PackedInt32Array([0, 1]))


func force_start_feeding(prey: Node2D) -> void:
	if _dead or prey == null or not is_instance_valid(prey):
		return
	_grabbed_prey = prey
	current_state = State.FEEDING
	_state_timer = feeding_duration
	velocity.x = 0.0
	if prey.has_method(&"on_grabbed_by_apex"):
		prey.call(&"on_grabbed_by_apex", self)
	if _stepper != null:
		_stepper.set_locked_frame(2)


func _complete_feeding() -> void:
	if _grabbed_prey != null and is_instance_valid(_grabbed_prey):
		if _grabbed_prey.has_method(&"on_consumed_by_apex"):
			_grabbed_prey.call(&"on_consumed_by_apex")
		else:
			_grabbed_prey.queue_free()
	_grabbed_prey = null
	if feeding_stacks < MAX_STACKS:
		feeding_stacks += 1
		max_health = maxf(MIN_MAX_HP, BASE_MAX_HP - HP_LOSS_PER_STACK * float(feeding_stacks))
		health = minf(health, max_health)
		scale = Vector2.ONE * (1.0 + SIZE_PER_STACK * float(feeding_stacks))
	current_state = State.PATROL
	if _stepper != null:
		_stepper.set_cycle(PackedInt32Array([0, 1]))


func _release_prey_if_feeding() -> void:
	if current_state == State.FEEDING and _grabbed_prey != null and is_instance_valid(_grabbed_prey):
		if _grabbed_prey.has_method(&"on_released_by_apex"):
			_grabbed_prey.call(&"on_released_by_apex", -_facing)
		_grabbed_prey = null


func get_feeding_stacks() -> int:
	return feeding_stacks


func get_effective_speed() -> float:
	return BASE_SPEED + SPEED_PER_STACK * float(feeding_stacks)


func get_bite_heart_damage() -> int:
	return 2 if feeding_stacks >= 3 else 1


func get_light_reward() -> float:
	return BASE_LIGHT_REWARD + LIGHT_PER_STACK * float(feeding_stacks)


func is_feeding() -> bool:
	return current_state == State.FEEDING


func take_damage(amount: float) -> void:
	if _dead or amount <= 0.0:
		return
	health -= amount
	if health <= 0.0:
		_die()
		return
	if _stepper != null:
		_stepper.trigger_hit_feedback(5.0, Color(1.38, 0.55, 0.55, 1.0))
	var ad: Node = get_node_or_null("/root/AudioDirector")
	if ad != null:
		ad.call(&"play_sfx", &"flesh_impact", -5.0, 0.05)


func apply_knockback(impulse: Vector2) -> void:
	if _dead:
		return
	var was_feeding: bool = current_state == State.FEEDING
	if was_feeding:
		_release_prey_if_feeding()
	var scale_kb: float = maxf(0.0, 1.0 - knockback_resistance)
	velocity.x = impulse.x * scale_kb
	velocity.y = minf(velocity.y, impulse.y * scale_kb)
	if was_feeding:
		_stun_timer = maxf(_stun_timer, 0.35)
		current_state = State.STUNNED
		if _stepper != null:
			_stepper.set_locked_frame(4)


func apply_stun(duration: float) -> void:
	if _dead or duration <= 0.0:
		return
	if current_state == State.FEEDING:
		_release_prey_if_feeding()
	_stun_timer = maxf(_stun_timer, duration)
	current_state = State.STUNNED
	if _stepper != null:
		_stepper.set_locked_frame(4)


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
	_release_prey_if_feeding()
	_dead = true
	current_state = State.CORPSE
	velocity = Vector2.ZERO
	collision_layer = 0
	collision_mask = 1
	if _collider != null:
		_collider.set_deferred(&"disabled", false)
	if is_in_group(&"rat_apex"):
		remove_from_group(&"rat_apex")
	add_to_group(&"consumable_corpse")
	if _sprite != null:
		_sprite.modulate = Color(0.68, 0.66, 0.68, 0.92)
	if _stepper != null:
		_stepper.base_modulate = Color(0.68, 0.66, 0.68, 0.92)
		_stepper.set_locked_frame(5)
	GameState.notify_enemy_killed(get_light_reward(), &"cannibal_apex_rat")
	GameState.emit_combat_impact(global_position + Vector2(0.0, -24.0), 0.030, 0.016, 0.16, 10.0, 0.06)
	AudioController.play_kill_chime()
	var ad: Node = get_node_or_null("/root/AudioDirector")
	if ad != null:
		ad.call(&"play_sfx", &"flesh_impact", -5.0, 0.05)


func _find_nearest_prey() -> Node2D:
	var tree: SceneTree = get_tree()
	if tree == null:
		return null
	var best: Node2D = null
	var best_d: float = prey_scan_range
	for n in tree.get_nodes_in_group(&"rat_prey"):
		var prey := n as Node2D
		if prey == null or not is_instance_valid(prey):
			continue
		if prey.get_parent() != get_parent():
			continue
		if prey.has_method(&"is_dead") and bool(prey.call(&"is_dead")):
			continue
		var d: float = global_position.distance_to(prey.global_position)
		if d < best_d:
			best_d = d
			best = prey
	return best


func _has_floor_ahead() -> bool:
	if not is_on_floor():
		return true
	if get_world_2d() == null:
		return true
	var space: PhysicsDirectSpaceState2D = get_world_2d().direct_space_state
	var origin: Vector2 = global_position + Vector2(_facing * 42.0, -12.0)
	var excl: Array[RID] = [get_rid()]
	var q := PhysicsRayQueryParameters2D.create(origin, origin + Vector2(0.0, 48.0), 1, excl)
	return not space.intersect_ray(q).is_empty()


func _check_player_contact(reach: float) -> void:
	if _contact_timer > 0.0:
		return
	var p: PlayerFSM = _find_player()
	if p == null or p.is_hurt_invulnerable():
		return
	if absf(p.global_position.x - global_position.x) <= reach and absf(p.global_position.y - global_position.y) <= 58.0:
		p.take_heart_damage(get_bite_heart_damage(), global_position, 0.0, true)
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
