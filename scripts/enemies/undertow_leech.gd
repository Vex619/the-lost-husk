class_name UndertowLeech
extends CharacterBody2D
## Water terrain anatomical ambush predator (5 frames, 128x96).
## Glides untargetable while submerged, telegraphs with a ripple, breaches upward with a jaw snap,
## and exposes a vulnerable recovery window before diving back under.

enum State {
	SUBMERGED,
	BREACH_TELEGRAPH,
	BREACH_LUNGE,
	RECOVER,
	DEAD,
}

@export var stats: EnemyStats = null
@export var max_health: float = 40.0
@export var move_speed: float = 115.0
@export var breach_speed_x: float = 240.0
@export var breach_jump_velocity: float = -420.0
@export var aggro_range_x: float = 240.0
@export var telegraph_duration: float = 0.42
@export var recover_duration: float = 0.95
@export var breach_cooldown: float = 1.6
@export var sanity_reward: float = 25.0
@export var contact_sanity_damage: float = 14.0
@export var contact_poison_duration: float = 2.5

var current_state: State = State.SUBMERGED
var health: float = 40.0

var _direction: float = -1.0
var _state_timer: float = 0.0
var _breach_cooldown_timer: float = 0.0
var _hurt_timer: float = 0.0
var _contact_timer: float = 0.0
var _was_airborne: bool = false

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
	if _sprite != null:
		_sprite.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	if _stepper != null:
		_stepper.step_fps = stats.step_fps if stats != null else 7.0
	_enter_state(State.SUBMERGED)


func _physics_process(delta: float) -> void:
	if current_state == State.DEAD:
		return

	_contact_timer = maxf(0.0, _contact_timer - delta)
	_breach_cooldown_timer = maxf(0.0, _breach_cooldown_timer - delta)
	if _hurt_timer > 0.0:
		_hurt_timer = maxf(0.0, _hurt_timer - delta)
		if _hurt_timer == 0.0:
			_apply_state_visuals(current_state)

	velocity += get_gravity() * delta
	var player: Node2D = _find_player()

	match current_state:
		State.SUBMERGED:
			_state_submerged(player)
		State.BREACH_TELEGRAPH:
			_state_telegraph(delta, player)
		State.BREACH_LUNGE:
			_state_lunge(delta)
		State.RECOVER:
			_state_recover(delta)
		State.DEAD:
			pass

	if _sprite != null:
		_sprite.flip_h = _direction < 0.0

	move_and_slide()
	if is_on_wall() and current_state == State.SUBMERGED:
		_direction *= -1.0

	if current_state != State.SUBMERGED:
		_check_player_contact(player)


func trigger_breach_now() -> void:
	if current_state == State.DEAD:
		return
	_face_player(_find_player())
	_breach_cooldown_timer = 0.0
	current_state = State.BREACH_TELEGRAPH
	_enter_state(State.BREACH_TELEGRAPH)


func is_submerged() -> bool:
	return current_state == State.SUBMERGED


func take_damage(amount: float) -> void:
	if current_state == State.DEAD or current_state == State.SUBMERGED or amount <= 0.0:
		return
	health -= amount
	if health <= 0.0:
		current_state = State.DEAD
		velocity = Vector2.ZERO
		if _collider != null:
			_collider.set_deferred(&"disabled", true)
		GameState.notify_enemy_killed(sanity_reward, &"undertow_leech")
		GameState.emit_combat_impact(global_position + Vector2(0.0, -24.0), 0.024, 0.011, 0.12, 7.0, 0.05)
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
		_stepper.trigger_hit_feedback(4.5, Color(1.38, 0.55, 0.55, 1.0))


func is_dissolving() -> bool:
	return _stepper != null and _stepper.is_dissolving()


func _enter_state(state: State) -> void:
	match state:
		State.SUBMERGED:
			_state_timer = 0.0
			_was_airborne = false
		State.BREACH_TELEGRAPH:
			velocity.x = 0.0
			_state_timer = telegraph_duration
			_face_player(_find_player())
		State.BREACH_LUNGE:
			_state_timer = 0.85
			_was_airborne = false
			velocity.x = _direction * breach_speed_x
			velocity.y = breach_jump_velocity
			var ad: Node = get_node_or_null("/root/AudioDirector")
			if ad != null:
				ad.call(&"play_sfx", &"flesh_impact", -9.0, 0.12)
		State.RECOVER:
			velocity.x = 0.0
			_state_timer = recover_duration
		State.DEAD:
			velocity = Vector2.ZERO
	_apply_state_visuals(state)


func _apply_state_visuals(state: State) -> void:
	var tint := Color(1.0, 1.0, 1.0, 1.0)
	match state:
		State.SUBMERGED:
			tint = Color(0.75, 0.86, 0.82, 0.86)
			if _stepper != null:
				_stepper.set_locked_frame(0)
		State.BREACH_TELEGRAPH:
			tint = Color(0.95, 1.12, 1.05, 1.0)
			if _stepper != null:
				_stepper.set_locked_frame(1)
		State.BREACH_LUNGE:
			tint = Color(1.12, 0.94, 0.94, 1.0)
			if _stepper != null:
				_stepper.set_cycle(PackedInt32Array([2, 3]))
		State.RECOVER:
			tint = Color(0.86, 0.90, 0.88, 1.0)
			if _stepper != null:
				_stepper.set_locked_frame(1)
		State.DEAD:
			if _stepper != null:
				_stepper.set_locked_frame(4)
	if _stepper != null:
		_stepper.base_modulate = tint
	if _sprite != null and _hurt_timer <= 0.0:
		_sprite.modulate = tint


func _state_submerged(player: Node2D) -> void:
	if player != null:
		var dx: float = player.global_position.x - global_position.x
		if absf(dx) > 12.0:
			_direction = 1.0 if dx > 0.0 else -1.0
		if absf(dx) <= aggro_range_x and _breach_cooldown_timer <= 0.0:
			current_state = State.BREACH_TELEGRAPH
			_enter_state(State.BREACH_TELEGRAPH)
			return
	velocity.x = _direction * move_speed


func _state_telegraph(delta: float, player: Node2D) -> void:
	velocity.x = 0.0
	_face_player(player)
	_state_timer -= delta
	if _state_timer <= 0.0:
		current_state = State.BREACH_LUNGE
		_enter_state(State.BREACH_LUNGE)


func _state_lunge(delta: float) -> void:
	_state_timer -= delta
	if not is_on_floor():
		_was_airborne = true
	if (_was_airborne and is_on_floor() and velocity.y >= 0.0) or _state_timer <= 0.0:
		current_state = State.RECOVER
		_enter_state(State.RECOVER)


func _state_recover(delta: float) -> void:
	velocity.x = move_toward(velocity.x, 0.0, 680.0 * delta)
	_state_timer -= delta
	if _state_timer <= 0.0:
		_breach_cooldown_timer = breach_cooldown
		current_state = State.SUBMERGED
		_enter_state(State.SUBMERGED)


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
		if absf(p.global_position.x - global_position.x) <= 52.0 and p.global_position.y >= global_position.y - 68.0 and p.global_position.y - 72.0 <= global_position.y + 4.0:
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
