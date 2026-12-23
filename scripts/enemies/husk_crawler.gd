class_name HuskCrawler
extends CharacterBody2D
## Hand-drawn 7-FPS rotoscoped bunker scuttler.
## Inflicts poison on contact, auto-fills player sanity on kill, and dissolves via Bayer shader.
## Also supports non-damaging translucent phantom mode for HallucinationDirector mirages.

enum State {
	PATROL,
	HURT,
	DEAD,
}

@export var stats: EnemyStats = null
@export var max_health: float = 20.0
@export var patrol_speed: float = 95.0
@export var patrol_distance: float = 220.0
@export var sanity_reward: float = 20.0
@export var contact_sanity_damage: float = 12.0
@export var contact_poison_duration: float = 3.0
@export var hurt_duration: float = 0.15
@export var contact_cooldown: float = 1.0
@export var is_phantom: bool = false

var current_state: State = State.PATROL
var health: float = 20.0

var _spawn_x: float = 0.0
var _direction: float = 1.0
var _hurt_timer: float = 0.0
var _contact_timer: float = 0.0
var _phantom_lifetime: float = 8.0

@onready var _sprite: Sprite2D = get_node_or_null("Sprite2D") as Sprite2D
@onready var _collider: CollisionShape2D = get_node_or_null("CollisionShape2D") as CollisionShape2D
@onready var _stepper: UncannyStepper = get_node_or_null("UncannyStepper") as UncannyStepper


func _ready() -> void:
	if stats != null:
		max_health = stats.max_hp
		patrol_speed = stats.move_speed
		sanity_reward = stats.sanity_reward
	health = max_health
	_spawn_x = position.x

	if _stepper != null:
		_stepper.step_fps = stats.step_fps if stats != null else 7.0
		_stepper.set_cycle(PackedInt32Array([0, 1, 2, 3]))

	if is_phantom:
		sanity_reward = 0.0
		# Collide with world solids only (layer 1); do not push player
		collision_layer = 0
		collision_mask = 1
		if _sprite != null:
			_sprite.modulate = Color(0.84, 0.94, 0.88, 0.42)
		if _stepper != null:
			_stepper.base_modulate = Color(0.84, 0.94, 0.88, 0.42)


func _physics_process(delta: float) -> void:
	if current_state == State.DEAD:
		return

	_contact_timer = maxf(0.0, _contact_timer - delta)
	velocity += get_gravity() * delta

	if is_phantom:
		_process_phantom(delta)
		return

	if current_state == State.HURT:
		_hurt_timer -= delta
		velocity.x = move_toward(velocity.x, 0.0, 600.0 * delta)
		if _hurt_timer <= 0.0:
			current_state = State.PATROL
			if _stepper != null:
				_stepper.set_cycle(PackedInt32Array([0, 1, 2, 3]))
	else:
		velocity.x = _direction * patrol_speed
		if absf(position.x - _spawn_x) >= patrol_distance:
			_direction = -1.0 if position.x > _spawn_x else 1.0
		if _sprite != null:
			_sprite.flip_h = _direction < 0.0

	move_and_slide()

	if is_on_wall():
		_direction *= -1.0

	_check_player_contact()


func _check_player_contact() -> void:
	if is_phantom or _contact_timer > 0.0:
		return
	var target: PlayerFSM = null
	for i in range(get_slide_collision_count()):
		var collider: Object = get_slide_collision(i).get_collider()
		if collider is PlayerFSM:
			target = collider as PlayerFSM
			break
	if target == null:
		var p: PlayerFSM = _find_player() as PlayerFSM
		if p != null and absf(p.global_position.x - global_position.x) <= 50.0 and p.global_position.y >= global_position.y - 44.0 and p.global_position.y - 72.0 <= global_position.y + 4.0:
			target = p
	if target != null and not target.is_hurt_invulnerable():
		target.take_heavy_hit(contact_sanity_damage, contact_poison_duration, global_position)
		_contact_timer = contact_cooldown


func take_damage(amount: float) -> void:
	if current_state == State.DEAD or amount <= 0.0:
		return

	if is_phantom:
		_dissolve_phantom()
		return

	health -= amount
	if health <= 0.0:
		current_state = State.DEAD
		velocity = Vector2.ZERO
		if _collider != null:
			_collider.set_deferred(&"disabled", true)
		GameState.notify_enemy_killed(sanity_reward, &"husk_crawler")
		GameState.emit_combat_impact(global_position + Vector2(0.0, -15.0), 0.024, 0.011, 0.14, 8.0, 0.06)
		AudioController.play_kill_chime()
		var ad_dead: Node = get_node_or_null("/root/AudioDirector")
		if ad_dead != null:
			ad_dead.call(&"play_sfx", &"bayer_dissolve", -6.0, 0.05)
		if _stepper != null:
			_stepper.set_locked_frame(4)
			_stepper.start_dissolve(true)
		else:
			queue_free()
		return

	current_state = State.HURT
	_hurt_timer = hurt_duration
	var ad_hit: Node = get_node_or_null("/root/AudioDirector")
	if ad_hit != null:
		ad_hit.call(&"play_sfx", &"flesh_impact", -6.0, 0.06)
	if _stepper != null:
		_stepper.set_locked_frame(4)
		_stepper.trigger_hit_feedback(5.0, Color(1.35, 0.55, 0.55, 1.0))


func is_dissolving() -> bool:
	return _stepper != null and _stepper.is_dissolving()


func _process_phantom(delta: float) -> void:
	_phantom_lifetime -= delta
	if _phantom_lifetime <= 0.0:
		_dissolve_phantom()
		return
	var player: Node2D = _find_player()
	if player != null:
		var dx: float = player.global_position.x - global_position.x
		_direction = 1.0 if dx >= 0.0 else -1.0
		velocity.x = _direction * (patrol_speed * 0.85)
		if _sprite != null:
			_sprite.flip_h = _direction < 0.0
		if global_position.distance_to(player.global_position) <= 58.0:
			_dissolve_phantom()
			return
	move_and_slide()


func _dissolve_phantom() -> void:
	if current_state == State.DEAD:
		return
	current_state = State.DEAD
	velocity = Vector2.ZERO
	if _collider != null:
		_collider.set_deferred(&"disabled", true)
	var ad: Node = get_node_or_null("/root/AudioDirector")
	if ad != null:
		ad.call(&"play_sfx", &"bayer_dissolve", -10.0, 0.06)
	if _stepper != null:
		_stepper.start_dissolve(true)
	else:
		queue_free()


func _find_player() -> Node2D:
	var parent_node: Node = get_parent()
	if parent_node == null:
		return null
	return parent_node.get_node_or_null("Player") as Node2D
