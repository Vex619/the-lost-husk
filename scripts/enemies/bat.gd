class_name BatEnemy
extends CharacterBody2D
## Small individual cave bat: bounces off walls/platforms on randomized paths,
## dive-bombs independently (no swarm coordination). Hittable by pebbles mid-air.
## Strict GDScript 2.0 static typing, zero coroutines.

enum State {
	CRUISE,
	DIVE_TELEGRAPH,
	DIVE_BOMB,
	RECOVER_ASCEND,
	STUNNED,
	CORPSE,
}

@export var stats: EnemyStats = null
@export var max_health: float = 35.0
@export var flight_speed: float = 190.0
@export var dive_speed: float = 360.0
@export var light_reward: float = 12.0
@export var knockback_resistance: float = 0.0
@export var rng_seed: int = 101
@export var min_y: float = 120.0
@export var max_y: float = 700.0
@export var detect_range: float = 460.0
@export var contact_cooldown: float = 0.9

var corpse_type: StringName = &"bat"
var current_state: State = State.CRUISE
var health: float = 35.0

var _rng := RandomNumberGenerator.new()
var _cruise_dir: Vector2 = Vector2(0.8, -0.6)
var _dive_dir: Vector2 = Vector2.DOWN
var _state_timer: float = 0.0
var _dive_cooldown: float = 2.2
var _stun_timer: float = 0.0
var _contact_timer: float = 0.0
var _bounce_count: int = 0
var _dead: bool = false
var _consumed: bool = false
var _player: PlayerFSM = null

@onready var _sprite: Sprite2D = get_node_or_null("Sprite2D") as Sprite2D
@onready var _collider: CollisionShape2D = get_node_or_null("CollisionShape2D") as CollisionShape2D
@onready var _stepper: UncannyStepper = get_node_or_null("UncannyStepper") as UncannyStepper


func _ready() -> void:
	motion_mode = CharacterBody2D.MOTION_MODE_FLOATING
	if stats != null:
		max_health = stats.max_hp
		flight_speed = stats.move_speed
		light_reward = stats.sanity_reward
	health = max_health
	_rng.seed = rng_seed
	var angle: float = _rng.randf_range(0.35, 0.95) * (-1.0 if _rng.randf() < 0.5 else 1.0)
	var sign_x: float = -1.0 if _rng.randf() < 0.5 else 1.0
	_cruise_dir = Vector2(cos(angle) * sign_x, sin(angle)).normalized()
	_dive_cooldown = _rng.randf_range(1.8, 3.4)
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
			velocity.y = minf(velocity.y + get_gravity().y * 0.65 * delta, 900.0)
			velocity.x = move_toward(velocity.x, 0.0, 900.0 * delta)
			move_and_slide()
		else:
			velocity = Vector2.ZERO
		_clamp_corpse_above_room_floor()
		return

	_contact_timer = maxf(0.0, _contact_timer - delta)
	_state_timer = maxf(0.0, _state_timer - delta)

	match current_state:
		State.CRUISE:
			_state_cruise(delta)
		State.DIVE_TELEGRAPH:
			_state_dive_telegraph(delta)
		State.DIVE_BOMB:
			_state_dive_bomb()
		State.RECOVER_ASCEND:
			_state_recover_ascend()
		State.STUNNED:
			_state_stunned(delta)
		State.CORPSE:
			pass

	move_and_slide()
	_handle_bounces()
	_check_player_contact()
	if _sprite != null and absf(velocity.x) > 5.0:
		_sprite.flip_h = velocity.x < 0.0


func _state_cruise(delta: float) -> void:
	_dive_cooldown -= delta
	velocity = _cruise_dir * flight_speed
	if global_position.y <= min_y and velocity.y < 0.0:
		_cruise_dir.y = absf(_cruise_dir.y)
		_bounce_count += 1
	elif global_position.y >= max_y and velocity.y > 0.0:
		_cruise_dir.y = -absf(_cruise_dir.y)
		_bounce_count += 1

	var p: PlayerFSM = _find_player()
	if _dive_cooldown <= 0.0 and p != null and global_position.distance_to(p.global_position) <= detect_range:
		trigger_dive_now()


func _state_dive_telegraph(delta: float) -> void:
	velocity = velocity.move_toward(Vector2.ZERO, 900.0 * delta)
	if _state_timer <= 0.0:
		current_state = State.DIVE_BOMB
		_state_timer = 0.72
		if _stepper != null:
			_stepper.set_locked_frame(3)


func _state_dive_bomb() -> void:
	velocity = _dive_dir * dive_speed
	if _state_timer <= 0.0 or global_position.y >= max_y:
		current_state = State.RECOVER_ASCEND
		_state_timer = 0.65
		if _stepper != null:
			_stepper.set_cycle(PackedInt32Array([0, 1, 2]))


func _state_recover_ascend() -> void:
	var ascend_x: float = _cruise_dir.x * 0.65
	velocity = Vector2(ascend_x, -0.85).normalized() * flight_speed
	if _state_timer <= 0.0 or global_position.y <= min_y + 40.0:
		current_state = State.CRUISE
		_dive_cooldown = _rng.randf_range(1.8, 3.4)


func _state_stunned(delta: float) -> void:
	_stun_timer -= delta
	velocity.x = move_toward(velocity.x, 0.0, 900.0 * delta)
	velocity.y = move_toward(velocity.y, 0.0, 900.0 * delta)
	if _stun_timer <= 0.0:
		current_state = State.CRUISE


func _handle_bounces() -> void:
	for i in range(get_slide_collision_count()):
		var col: KinematicCollision2D = get_slide_collision(i)
		var body: Object = col.get_collider()
		if body is StaticBody2D or body is TileMapLayer:
			var n: Vector2 = col.get_normal()
			if current_state == State.CRUISE or current_state == State.RECOVER_ASCEND:
				var refl: Vector2 = _cruise_dir.bounce(n).rotated(_rng.randf_range(-0.22, 0.22))
				if absf(refl.x) < 0.25:
					refl.x = 0.35 * (1.0 if refl.x >= 0.0 else -1.0)
				_cruise_dir = refl.normalized()
				_bounce_count += 1
			elif current_state == State.DIVE_BOMB:
				current_state = State.RECOVER_ASCEND
				_state_timer = 0.60
				_bounce_count += 1
				if _stepper != null:
					_stepper.set_cycle(PackedInt32Array([0, 1, 2]))
			break


func trigger_dive_now() -> void:
	if _dead:
		return
	var p: PlayerFSM = _find_player()
	if p != null:
		_dive_dir = (p.global_position + Vector2(0.0, -32.0) - global_position).normalized()
	else:
		_dive_dir = Vector2(_cruise_dir.x, 0.85).normalized()
	current_state = State.DIVE_TELEGRAPH
	_state_timer = 0.35
	if _stepper != null:
		_stepper.set_locked_frame(0)


func get_bounce_count() -> int:
	return _bounce_count


func take_damage(amount: float) -> void:
	if _dead or amount <= 0.0:
		return
	health -= amount
	if health <= 0.0:
		_die()
		return
	if _stepper != null:
		_stepper.trigger_hit_feedback(4.0, Color(1.35, 0.55, 0.55, 1.0))
	var ad: Node = get_node_or_null("/root/AudioDirector")
	if ad != null:
		ad.call(&"play_sfx", &"flesh_impact", -6.0, 0.06)


func apply_knockback(impulse: Vector2) -> void:
	if _dead:
		return
	var scale_kb: float = maxf(0.0, 1.0 - knockback_resistance)
	velocity = impulse * scale_kb
	_cruise_dir = impulse.normalized() if impulse.length_squared() > 1.0 else _cruise_dir


func apply_stun(duration: float) -> void:
	if _dead or duration <= 0.0:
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
	motion_mode = CharacterBody2D.MOTION_MODE_GROUNDED
	velocity = Vector2.ZERO
	collision_layer = 0
	collision_mask = 1
	if _collider != null:
		_collider.set_deferred(&"disabled", false)
	if _sprite != null:
		_sprite.modulate = Color(0.68, 0.66, 0.68, 0.92)
	if _stepper != null:
		_stepper.base_modulate = Color(0.68, 0.66, 0.68, 0.92)
		_stepper.set_locked_frame(4)
	add_to_group(&"consumable_corpse")
	GameState.notify_enemy_killed(light_reward, &"bat")
	GameState.emit_combat_impact(global_position, 0.018, 0.010, 0.10, 6.0, 0.05)
	AudioController.play_kill_chime()
	var ad: Node = get_node_or_null("/root/AudioDirector")
	if ad != null:
		ad.call(&"play_sfx", &"flesh_impact", -6.0, 0.05)


func _check_player_contact() -> void:
	if _contact_timer > 0.0:
		return
	var p: PlayerFSM = _find_player()
	if p == null or p.is_hurt_invulnerable():
		return
	if absf(p.global_position.x - global_position.x) <= 30.0 and absf((p.global_position.y - 36.0) - global_position.y) <= 44.0:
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
