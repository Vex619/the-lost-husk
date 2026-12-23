class_name MoleEnemy
extends CharacterBody2D
## Subterranean ambusher mole: invulnerable underground within bounded territory,
## shows a subtle burrow-hole warning ahead of player path, emerges to swipe/charge.
## Strict GDScript 2.0 static typing, zero coroutines.

enum State {
	UNDERGROUND_PATROL,
	UNDERGROUND_TRACK,
	EMERGE_WARNING,
	EMERGED_SWIPE,
	EMERGED_CHARGE,
	RECOVER,
	REBURROW,
	STUNNED,
	CORPSE,
}

@export var stats: EnemyStats = null
@export var max_health: float = 65.0
@export var burrow_speed: float = 185.0
@export var charge_speed: float = 310.0
@export var light_reward: float = 15.0
@export var knockback_resistance: float = 0.0
@export var warning_duration: float = 0.65
@export var territory_half_width: float = 260.0
@export var territory_min_x: float = 0.0
@export var territory_max_x: float = 0.0
@export var track_range: float = 520.0
@export var contact_cooldown: float = 0.9

var corpse_type: StringName = &"mole"
var current_state: State = State.UNDERGROUND_PATROL
var health: float = 65.0

var _ground_y: float = 0.0
var _min_x: float = 0.0
var _max_x: float = 0.0
var _facing: float = 1.0
var _patrol_dir: float = 1.0
var _state_timer: float = 0.0
var _stun_timer: float = 0.0
var _contact_timer: float = 0.0
var _dead: bool = false
var _consumed: bool = false
var _player: PlayerFSM = null
var _warning_spot: Node2D = null

@onready var _sprite: Sprite2D = get_node_or_null("Sprite2D") as Sprite2D
@onready var _collider: CollisionShape2D = get_node_or_null("CollisionShape2D") as CollisionShape2D
@onready var _stepper: UncannyStepper = get_node_or_null("UncannyStepper") as UncannyStepper


func _ready() -> void:
	if stats != null:
		max_health = stats.max_hp
		burrow_speed = stats.move_speed
		light_reward = stats.sanity_reward
	health = max_health
	_ground_y = global_position.y
	if territory_min_x == 0.0 and territory_max_x == 0.0:
		_min_x = global_position.x - territory_half_width
		_max_x = global_position.x + territory_half_width
	else:
		_min_x = territory_min_x
		_max_x = territory_max_x

	_build_warning_spot()
	var p: Node = get_parent()
	if p != null:
		_player = p.get_node_or_null("Player") as PlayerFSM
	if _stepper != null:
		_stepper.step_fps = stats.step_fps if stats != null else 7.0
		_stepper.set_cycle(PackedInt32Array([1, 2]))
	_enter_underground_visuals()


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

	match current_state:
		State.UNDERGROUND_PATROL:
			_state_underground_patrol(delta)
		State.UNDERGROUND_TRACK:
			_state_underground_track(delta)
		State.EMERGE_WARNING:
			_state_emerge_warning()
		State.EMERGED_SWIPE:
			_state_emerged_swipe(delta)
		State.EMERGED_CHARGE:
			_state_emerged_charge(delta)
		State.RECOVER:
			_state_recover(delta)
		State.REBURROW:
			_state_reburrow()
		State.STUNNED:
			_state_stunned(delta)
		State.CORPSE:
			pass


func _state_underground_patrol(delta: float) -> void:
	global_position.y = _ground_y
	global_position.x += _patrol_dir * burrow_speed * 0.55 * delta
	if global_position.x <= _min_x:
		global_position.x = _min_x
		_patrol_dir = 1.0
	elif global_position.x >= _max_x:
		global_position.x = _max_x
		_patrol_dir = -1.0

	var p: PlayerFSM = _find_player()
	if p != null and absf(p.global_position.x - global_position.x) <= track_range and absf(p.global_position.y - _ground_y) <= 220.0:
		current_state = State.UNDERGROUND_TRACK


func _state_underground_track(delta: float) -> void:
	var p: PlayerFSM = _find_player()
	if p == null or absf(p.global_position.x - global_position.x) > track_range * 1.25:
		current_state = State.UNDERGROUND_PATROL
		return
	var lead_dir: float = signf(p.velocity.x) if absf(p.velocity.x) > 25.0 else (1.0 if p.global_position.x >= global_position.x else -1.0)
	var lead_dist: float = 96.0 if absf(p.velocity.x) > 25.0 else 64.0
	var target_x: float = clampf(p.global_position.x + lead_dir * lead_dist, _min_x, _max_x)
	global_position.x = move_toward(global_position.x, target_x, burrow_speed * delta)
	global_position.y = _ground_y
	_facing = 1.0 if p.global_position.x >= global_position.x else -1.0
	if absf(global_position.x - target_x) <= 16.0:
		_start_warning()


func _state_emerge_warning() -> void:
	global_position.y = _ground_y
	if _warning_spot != null:
		_warning_spot.visible = true
		var pulse: float = 0.85 + 0.15 * sin(_state_timer * 24.0)
		_warning_spot.scale = Vector2(pulse, 1.0)
	if _state_timer <= 0.0:
		_emerge_above_ground()


func _state_emerged_swipe(delta: float) -> void:
	velocity += get_gravity() * delta
	velocity.x = move_toward(velocity.x, _facing * 90.0, 500.0 * delta)
	move_and_slide()
	global_position.x = clampf(global_position.x, _min_x, _max_x)
	_check_player_contact(66.0)
	if _state_timer <= 0.0:
		current_state = State.RECOVER
		_state_timer = 0.70
		if _stepper != null:
			_stepper.set_locked_frame(4)


func _state_emerged_charge(delta: float) -> void:
	velocity += get_gravity() * delta
	velocity.x = _facing * charge_speed
	move_and_slide()
	if global_position.x <= _min_x or global_position.x >= _max_x or is_on_wall():
		global_position.x = clampf(global_position.x, _min_x, _max_x)
		_state_timer = 0.0
	_check_player_contact(58.0)
	if _state_timer <= 0.0:
		current_state = State.RECOVER
		_state_timer = 0.70
		if _stepper != null:
			_stepper.set_locked_frame(4)


func _state_recover(delta: float) -> void:
	velocity += get_gravity() * delta
	velocity.x = move_toward(velocity.x, 0.0, 750.0 * delta)
	move_and_slide()
	if _state_timer <= 0.0:
		current_state = State.REBURROW
		_state_timer = 0.30
		if _stepper != null:
			_stepper.set_locked_frame(1)


func _state_reburrow() -> void:
	if _state_timer <= 0.0:
		current_state = State.UNDERGROUND_PATROL
		_enter_underground_visuals()


func _state_stunned(delta: float) -> void:
	_stun_timer -= delta
	velocity += get_gravity() * delta
	velocity.x = move_toward(velocity.x, 0.0, 900.0 * delta)
	move_and_slide()
	global_position.x = clampf(global_position.x, _min_x, _max_x)
	if _stun_timer <= 0.0:
		current_state = State.RECOVER
		_state_timer = 0.35


func is_underground() -> bool:
	return current_state == State.UNDERGROUND_PATROL or current_state == State.UNDERGROUND_TRACK or current_state == State.EMERGE_WARNING


func is_warning_visible() -> bool:
	return _warning_spot != null and _warning_spot.visible


func trigger_emerge_now() -> void:
	if _dead:
		return
	if current_state == State.EMERGE_WARNING:
		_emerge_above_ground()
	elif is_underground():
		_start_warning()


func take_damage(amount: float) -> void:
	if _dead or is_underground() or amount <= 0.0:
		return
	health -= amount
	if health <= 0.0:
		_die()
		return
	if _stepper != null:
		_stepper.set_locked_frame(4)
		_stepper.trigger_hit_feedback(5.0, Color(1.35, 0.55, 0.55, 1.0))
	var ad: Node = get_node_or_null("/root/AudioDirector")
	if ad != null:
		ad.call(&"play_sfx", &"flesh_impact", -5.0, 0.05)


func apply_knockback(impulse: Vector2) -> void:
	if _dead or is_underground():
		return
	var scale_kb: float = maxf(0.0, 1.0 - knockback_resistance)
	velocity.x = impulse.x * scale_kb
	velocity.y = minf(velocity.y, impulse.y * scale_kb)


func apply_stun(duration: float) -> void:
	if _dead or is_underground() or duration <= 0.0:
		return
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


func _start_warning() -> void:
	current_state = State.EMERGE_WARNING
	_state_timer = warning_duration
	if _warning_spot != null:
		_warning_spot.visible = true
	if _sprite != null:
		_sprite.visible = false
	collision_layer = 0
	if _collider != null:
		_collider.set_deferred(&"disabled", true)


func _emerge_above_ground() -> void:
	var p: PlayerFSM = _find_player()
	if p != null:
		_facing = 1.0 if p.global_position.x >= global_position.x else -1.0
	if _warning_spot != null:
		_warning_spot.visible = false
	if _sprite != null:
		_sprite.visible = true
		_sprite.flip_h = _facing < 0.0
	collision_layer = 1
	if _collider != null:
		_collider.set_deferred(&"disabled", false)
	var dx: float = absf(p.global_position.x - global_position.x) if p != null else 0.0
	if dx <= 135.0:
		current_state = State.EMERGED_SWIPE
		_state_timer = 0.45
		if _stepper != null:
			_stepper.set_locked_frame(2)
	else:
		current_state = State.EMERGED_CHARGE
		_state_timer = 0.65
		if _stepper != null:
			_stepper.set_locked_frame(3)


func _enter_underground_visuals() -> void:
	if _sprite != null:
		_sprite.visible = false
	if _warning_spot != null:
		_warning_spot.visible = false
	collision_layer = 0
	if _collider != null:
		_collider.set_deferred(&"disabled", true)


func _die() -> void:
	_dead = true
	current_state = State.CORPSE
	velocity = Vector2.ZERO
	collision_layer = 0
	collision_mask = 1
	if _collider != null:
		_collider.set_deferred(&"disabled", false)
	if _warning_spot != null:
		_warning_spot.visible = false
	if _sprite != null:
		_sprite.visible = true
		_sprite.modulate = Color(0.68, 0.66, 0.68, 0.92)
	if _stepper != null:
		_stepper.base_modulate = Color(0.68, 0.66, 0.68, 0.92)
		_stepper.set_locked_frame(5)
	add_to_group(&"consumable_corpse")
	GameState.notify_enemy_killed(light_reward, &"mole")
	GameState.emit_combat_impact(global_position + Vector2(0.0, -24.0), 0.028, 0.014, 0.14, 9.0, 0.05)
	AudioController.play_kill_chime()
	var ad: Node = get_node_or_null("/root/AudioDirector")
	if ad != null:
		ad.call(&"play_sfx", &"flesh_impact", -5.0, 0.05)


func _check_player_contact(reach: float) -> void:
	if _contact_timer > 0.0:
		return
	var p: PlayerFSM = _find_player()
	if p == null or p.is_hurt_invulnerable():
		return
	if absf(p.global_position.x - global_position.x) <= reach and absf(p.global_position.y - global_position.y) <= 68.0:
		p.take_heart_damage(1, global_position, 0.0, true)
		_contact_timer = contact_cooldown


func _build_warning_spot() -> void:
	_warning_spot = Node2D.new()
	_warning_spot.name = &"WarningSpot"
	_warning_spot.z_index = -1
	_warning_spot.visible = false

	var rim := Polygon2D.new()
	rim.color = Color("#170A0F")
	rim.polygon = PackedVector2Array([
		Vector2(-28.0, 2.0), Vector2(-22.0, -6.0), Vector2(0.0, -8.0),
		Vector2(22.0, -6.0), Vector2(28.0, 2.0),
	])
	_warning_spot.add_child(rim)

	var hole := Polygon2D.new()
	hole.color = Color("#040305")
	hole.polygon = PackedVector2Array([
		Vector2(-18.0, 1.0), Vector2(-12.0, -4.0), Vector2(12.0, -4.0), Vector2(18.0, 1.0),
	])
	_warning_spot.add_child(hole)

	for fx in [-20.0, -6.0, 8.0, 19.0]:
		var fleck := Polygon2D.new()
		fleck.color = Color("#371921")
		fleck.polygon = PackedVector2Array([
			Vector2(fx - 2.0, -5.0), Vector2(fx, -9.0), Vector2(fx + 2.0, -5.0),
		])
		_warning_spot.add_child(fleck)

	add_child(_warning_spot)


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
