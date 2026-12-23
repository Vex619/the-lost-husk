class_name SporeTick
extends CharacterBody2D
## Fast 7-FPS parasitic spore add for R12/R15 arenas and P14 drainage throat.
## Awards +20.0 sanity (+30.0 with Greed Siphon) and Bayer-dissolves on death.

enum State {
	SKITTER,
	LUNGE,
	HURT,
	DEAD,
}

@export var stats: EnemyStats = null
@export var max_health: float = 20.0
@export var move_speed: float = 165.0
@export var sanity_reward: float = 20.0
@export var contact_sanity_damage: float = 10.0
@export var contact_poison_duration: float = 2.0

var current_state: State = State.SKITTER
var health: float = 20.0

var _direction: float = -1.0
var _lunge_cooldown: float = 1.6
var _hurt_timer: float = 0.0
var _contact_timer: float = 0.0

@onready var _sprite: Sprite2D = get_node_or_null("Sprite2D") as Sprite2D
@onready var _collider: CollisionShape2D = get_node_or_null("CollisionShape2D") as CollisionShape2D
@onready var _stepper: UncannyStepper = get_node_or_null("UncannyStepper") as UncannyStepper


func _ready() -> void:
	if stats != null:
		max_health = stats.max_hp
		move_speed = stats.move_speed
		sanity_reward = stats.sanity_reward
	health = max_health
	if _stepper != null:
		_stepper.step_fps = stats.step_fps if stats != null else 7.0
		_stepper.set_cycle(PackedInt32Array([0, 1]))


func _physics_process(delta: float) -> void:
	if current_state == State.DEAD:
		return

	_contact_timer = maxf(0.0, _contact_timer - delta)
	_lunge_cooldown = maxf(0.0, _lunge_cooldown - delta)
	velocity += get_gravity() * delta

	var player: Node2D = _find_player()
	if current_state == State.HURT:
		_hurt_timer -= delta
		velocity.x = move_toward(velocity.x, 0.0, 700.0 * delta)
		if _hurt_timer <= 0.0:
			current_state = State.SKITTER
			if _stepper != null:
				_stepper.set_cycle(PackedInt32Array([0, 1]))
	elif current_state == State.LUNGE:
		if is_on_floor() and velocity.y >= 0.0:
			current_state = State.SKITTER
			if _stepper != null:
				_stepper.set_cycle(PackedInt32Array([0, 1]))
	else:
		if player != null:
			var dx: float = player.global_position.x - global_position.x
			if absf(dx) > 12.0:
				_direction = 1.0 if dx > 0.0 else -1.0
			if is_on_floor() and _lunge_cooldown <= 0.0 and absf(dx) < 220.0:
				current_state = State.LUNGE
				_lunge_cooldown = 2.1
				velocity.x = _direction * move_speed * 1.65
				velocity.y = -280.0
				if _stepper != null:
					_stepper.set_locked_frame(2)
		if current_state == State.SKITTER:
			velocity.x = _direction * move_speed
		if _sprite != null:
			_sprite.flip_h = _direction < 0.0

	move_and_slide()
	if is_on_wall():
		_direction *= -1.0

	_check_player_contact(player)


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
		if absf(p.global_position.x - global_position.x) <= 40.0 and p.global_position.y >= global_position.y - 36.0 and p.global_position.y - 72.0 <= global_position.y + 4.0:
			target = p
	if target != null and not target.is_hurt_invulnerable():
		target.take_heavy_hit(contact_sanity_damage, contact_poison_duration, global_position)
		_contact_timer = 1.0


func take_damage(amount: float) -> void:
	if current_state == State.DEAD or amount <= 0.0:
		return
	health -= amount
	if health <= 0.0:
		current_state = State.DEAD
		velocity = Vector2.ZERO
		if _collider != null:
			_collider.set_deferred(&"disabled", true)
		GameState.notify_enemy_killed(sanity_reward, &"spore_tick")
		GameState.emit_combat_impact(global_position + Vector2(0.0, -14.0), 0.018, 0.008, 0.10, 5.0, 0.04)
		AudioController.play_kill_chime()
		var ad_dead: Node = get_node_or_null("/root/AudioDirector")
		if ad_dead != null:
			ad_dead.call(&"play_sfx", &"bayer_dissolve", -7.0, 0.06)
		if _stepper != null:
			_stepper.set_locked_frame(3)
			_stepper.start_dissolve(true)
		else:
			queue_free()
		return

	current_state = State.HURT
	_hurt_timer = 0.12
	var ad_hit: Node = get_node_or_null("/root/AudioDirector")
	if ad_hit != null:
		ad_hit.call(&"play_sfx", &"flesh_impact", -7.0, 0.06)
	if _stepper != null:
		_stepper.set_locked_frame(3)
		_stepper.trigger_hit_feedback(4.0, Color(1.35, 0.55, 0.55, 1.0))


func is_dissolving() -> bool:
	return _stepper != null and _stepper.is_dissolving()


func _find_player() -> Node2D:
	var p: Node = get_parent()
	if p == null:
		return null
	return p.get_node_or_null("Player") as Node2D
