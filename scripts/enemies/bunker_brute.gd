class_name BunkerBrute
extends CharacterBody2D
## P10 Gear 3 Mini-Boss: Armored Containment Warden (False Knight x Limbo style).
## Strict delta-driven FSM with zero coroutines.

enum State {
	IDLE,
	TELEGRAPH,
	CHARGE,
	SLAM,
	RECOVER,
	DEAD,
}

signal state_changed(previous_state: State, new_state: State)
signal aggro_started
signal defeated

@export var max_health: float = 120.0
@export var aggro_range: float = 900.0
@export var telegraph_duration: float = 0.55
@export var charge_speed: float = 420.0
@export var charge_duration: float = 0.7
@export var slam_duration: float = 0.25
@export var recover_duration: float = 0.8
@export var slam_radius: float = 110.0
@export var contact_sanity_damage: float = 15.0
@export var contact_poison_duration: float = 3.0
@export var exit_door: DoorTrigger = null

var current_state: State = State.IDLE
var health: float = 120.0

var _state_timer: float = 0.0
var _facing: float = -1.0
var _hit_cooldown: float = 0.0
var _hurt_flash_timer: float = 0.0
var _aggroed: bool = false
var _player: PlayerFSM = null

@onready var _sprite: Sprite2D = get_node_or_null("Sprite2D") as Sprite2D


func _ready() -> void:
	if GameState.p10_miniboss_dead:
		queue_free()
		return
	health = max_health
	var parent_node: Node = get_parent()
	if parent_node != null:
		_player = parent_node.get_node_or_null("Player") as PlayerFSM
	if _sprite != null:
		_sprite.flip_h = _facing < 0.0


func _physics_process(delta: float) -> void:
	if current_state == State.DEAD:
		return

	_hit_cooldown = maxf(0.0, _hit_cooldown - delta)
	if _hurt_flash_timer > 0.0:
		_hurt_flash_timer = maxf(0.0, _hurt_flash_timer - delta)
		if _hurt_flash_timer == 0.0 and current_state != State.TELEGRAPH:
			_set_tint(Color(1.0, 1.0, 1.0, 1.0))

	velocity += get_gravity() * delta

	match current_state:
		State.IDLE:
			_state_idle(delta)
		State.TELEGRAPH:
			_state_telegraph(delta)
		State.CHARGE:
			_state_charge(delta)
		State.SLAM:
			_state_slam(delta)
		State.RECOVER:
			_state_recover(delta)
		State.DEAD:
			pass

	move_and_slide()
	_check_player_collision()


func transition_to(next_state: State) -> void:
	if next_state == current_state or current_state == State.DEAD:
		return
	var previous_state: State = current_state
	current_state = next_state
	_enter_state(next_state)
	state_changed.emit(previous_state, next_state)


func take_damage(amount: float) -> void:
	if current_state == State.DEAD or amount <= 0.0:
		return

	if not _aggroed:
		_begin_aggro()

	health -= amount
	if health <= 0.0:
		transition_to(State.DEAD)
		return

	_hurt_flash_timer = 0.10
	if current_state != State.TELEGRAPH:
		_set_tint(Color(0.45, 0.98, 1.0, 1.0))


func _enter_state(state: State) -> void:
	match state:
		State.IDLE:
			velocity.x = 0.0
			_set_frame(0)
			_set_tint(Color(1.0, 1.0, 1.0, 1.0))
		State.TELEGRAPH:
			velocity.x = 0.0
			_face_player()
			_state_timer = telegraph_duration
			_set_frame(1)
			_set_tint(Color(1.25, 0.58, 0.58, 1.0))
			AudioController.play_brute_telegraph()
		State.CHARGE:
			_state_timer = charge_duration
			_set_frame(2)
			_set_tint(Color(1.0, 1.0, 1.0, 1.0))
		State.SLAM:
			velocity.x = 0.0
			_state_timer = slam_duration
			_set_frame(3)
			_set_tint(Color(1.25, 0.58, 0.58, 1.0))
			_apply_slam_aoe()
			GameState.emit_combat_impact(global_position + Vector2(0.0, -24.0), 0.038, 0.024, 0.20, 14.0, 0.09)
			AudioController.play_brute_slam()
		State.RECOVER:
			velocity.x = 0.0
			_state_timer = recover_duration
			_set_frame(0)
			_set_tint(Color(0.85, 0.88, 0.95, 1.0))
		State.DEAD:
			velocity = Vector2.ZERO
			_set_doors_locked(false)
			GameState.p10_miniboss_dead = true
			GameState.has_boss_key = true
			GameState.refill_sanity()
			GameState.emit_combat_impact(global_position + Vector2(0.0, -48.0), 0.050, 0.032, 0.30, 16.0, 0.09)
			AudioController.play_brute_slam()
			AudioController.play_kill_chime()
			defeated.emit()
			queue_free()


func _state_idle(delta: float) -> void:
	velocity.x = move_toward(velocity.x, 0.0, 800.0 * delta)
	if _player == null:
		return
	if global_position.distance_to(_player.global_position) <= aggro_range:
		_begin_aggro()
		transition_to(State.TELEGRAPH)


func _state_telegraph(delta: float) -> void:
	velocity.x = 0.0
	_state_timer -= delta
	if _state_timer <= 0.0:
		transition_to(State.CHARGE)


func _state_charge(delta: float) -> void:
	velocity.x = _facing * charge_speed
	_state_timer -= delta
	if is_on_wall() or _state_timer <= 0.0:
		transition_to(State.SLAM)


func _state_slam(delta: float) -> void:
	velocity.x = 0.0
	_state_timer -= delta
	if _state_timer <= 0.0:
		transition_to(State.RECOVER)


func _state_recover(delta: float) -> void:
	velocity.x = 0.0
	_state_timer -= delta
	if _state_timer <= 0.0:
		transition_to(State.TELEGRAPH)


func _begin_aggro() -> void:
	if _aggroed:
		return
	_aggroed = true
	_set_doors_locked(true)
	aggro_started.emit()


func _set_doors_locked(locked: bool) -> void:
	if exit_door != null:
		exit_door.set_temporarily_locked(locked)


func _face_player() -> void:
	if _player == null:
		return
	_facing = 1.0 if _player.global_position.x >= global_position.x else -1.0
	if _sprite != null:
		_sprite.flip_h = _facing < 0.0


func _set_frame(frame_idx: int) -> void:
	if _sprite != null:
		_sprite.frame = clampi(frame_idx, 0, 3)


func _set_tint(col: Color) -> void:
	if _sprite != null:
		_sprite.modulate = col


func _apply_slam_aoe() -> void:
	if _player == null or _hit_cooldown > 0.0:
		return
	if global_position.distance_to(_player.global_position) <= slam_radius:
		_damage_player()


func _check_player_collision() -> void:
	if _hit_cooldown > 0.0:
		return
	var target: PlayerFSM = null
	for i in range(get_slide_collision_count()):
		var collider: Object = get_slide_collision(i).get_collider()
		if collider is PlayerFSM:
			target = collider as PlayerFSM
			break
	if target == null:
		if _player == null and get_parent() != null:
			_player = get_parent().get_node_or_null("Player") as PlayerFSM
		if _player != null and absf(_player.global_position.x - global_position.x) <= 60.0 and _player.global_position.y >= global_position.y - 132.0 and _player.global_position.y - 72.0 <= global_position.y + 4.0:
			target = _player
	if target != null:
		_player = target
		_damage_player()


func _damage_player() -> void:
	if _player == null or _player.is_hurt_invulnerable():
		return
	_hit_cooldown = 0.9
	_player.take_heavy_hit(contact_sanity_damage, contact_poison_duration, global_position)
