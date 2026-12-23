class_name FlayedArchivist
extends CharacterBody2D
## P10 Gear 3 Mini-Boss: The Flayed Archivist (7-FPS stepped rotoscope horror boss).
## Strict coroutine-free FSM: IDLE -> STALK -> TELEGRAPH -> LUNGE_CLEAVE -> SPORE_SLAM -> RECOVER -> DEAD.
## Responds to both ShardProjectile and MeleeSlash; sets p10_miniboss_dead + has_boss_key on death.

enum State {
	IDLE,
	STALK,
	TELEGRAPH,
	LUNGE_CLEAVE,
	SPORE_SLAM,
	RECOVER,
	DEAD,
}

signal state_changed(previous_state: State, new_state: State)
signal aggro_started
signal defeated

const TITLE_CARD: String = "THE FLAYED ARCHIVIST"
const BOSS_KEY_TOAST: String = "CONTAINMENT OVERRIDE KEY ACQUIRED -- STILL WARM."

@export var stats: EnemyStats = null
@export var max_health: float = 140.0
@export var stalk_speed: float = 135.0
@export var stalk_duration: float = 0.75
@export var aggro_range: float = 920.0
@export var telegraph_duration: float = 0.60
@export var lunge_speed: float = 460.0
@export var lunge_duration: float = 0.55
@export var slam_duration: float = 0.32
@export var recover_duration: float = 0.85
@export var slam_radius: float = 128.0
@export var shockwave_speed: float = 380.0
@export var shockwave_lifetime: float = 0.95
@export var contact_sanity_damage: float = 15.0
@export var contact_poison_duration: float = 3.0
@export var exit_door: DoorTrigger = null
@export var secondary_exit_door: DoorTrigger = null

var current_state: State = State.IDLE
var health: float = 140.0

var _state_timer: float = 0.0
var _facing: float = -1.0
var _hit_cooldown: float = 0.0
var _aggroed: bool = false
var _player: PlayerFSM = null
var _shockwaves: Array[Dictionary] = []

@onready var _sprite: Sprite2D = get_node_or_null("Sprite2D") as Sprite2D
@onready var _collider: CollisionShape2D = get_node_or_null("CollisionShape2D") as CollisionShape2D
@onready var _stepper: UncannyStepper = get_node_or_null("UncannyStepper") as UncannyStepper
@onready var _telegraph_light: PointLight2D = get_node_or_null("TelegraphLight") as PointLight2D


func _ready() -> void:
	if stats != null:
		max_health = stats.max_hp
		stalk_speed = stats.move_speed
		telegraph_duration = stats.telegraph_time
		recover_duration = stats.recover_time

	if GameState.p10_miniboss_dead:
		_set_doors_locked(false)
		queue_free()
		return

	health = max_health
	var parent_node: Node = get_parent()
	if parent_node != null:
		_player = parent_node.get_node_or_null("Player") as PlayerFSM
	if _sprite != null:
		_sprite.flip_h = _facing < 0.0
	if _stepper != null:
		_stepper.step_fps = stats.step_fps if stats != null else 7.0
		_stepper.set_cycle(PackedInt32Array([0, 1]))
	if _telegraph_light != null:
		_telegraph_light.enabled = false


func _physics_process(delta: float) -> void:
	_update_shockwaves(delta)

	if current_state == State.DEAD:
		return

	_hit_cooldown = maxf(0.0, _hit_cooldown - delta)
	velocity += get_gravity() * delta

	match current_state:
		State.IDLE:
			_state_idle(delta)
		State.STALK:
			_state_stalk(delta)
		State.TELEGRAPH:
			_state_telegraph(delta)
		State.LUNGE_CLEAVE:
			_state_lunge_cleave(delta)
		State.SPORE_SLAM:
			_state_spore_slam(delta)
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
		if current_state == State.IDLE:
			transition_to(State.STALK)

	health -= amount
	if health <= 0.0:
		transition_to(State.DEAD)
		return

	var room_hp: Node = get_parent()
	if room_hp != null and room_hp.has_method(&"show_boss_health"):
		room_hp.call(&"show_boss_health", TITLE_CARD, health, max_health)

	if _stepper != null:
		_stepper.trigger_hit_feedback(7.0, Color(1.45, 0.56, 0.56, 1.0))
	var ad: Node = get_node_or_null("/root/AudioDirector")
	if ad != null:
		ad.call(&"play_sfx", &"flesh_impact", -5.0, 0.05)


func is_dissolving() -> bool:
	return _stepper != null and _stepper.is_dissolving()


func get_active_shockwave_count() -> int:
	return _shockwaves.size()


func _enter_state(state: State) -> void:
	if _telegraph_light != null:
		_telegraph_light.enabled = (state == State.TELEGRAPH)

	match state:
		State.IDLE:
			velocity.x = 0.0
			_set_stepper_base_tint(Color(1.0, 1.0, 1.0, 1.0))
			if _stepper != null:
				_stepper.set_cycle(PackedInt32Array([0, 1]))
		State.STALK:
			_state_timer = stalk_duration
			_face_player()
			_set_stepper_base_tint(Color(1.0, 1.0, 1.0, 1.0))
			if _stepper != null:
				_stepper.set_cycle(PackedInt32Array([0, 1]))
		State.TELEGRAPH:
			velocity.x = 0.0
			_face_player()
			_state_timer = telegraph_duration
			_set_stepper_base_tint(Color(1.22, 0.82, 0.82, 1.0))
			if _stepper != null:
				_stepper.set_locked_frame(2)
			AudioController.play_brute_telegraph()
		State.LUNGE_CLEAVE:
			_state_timer = lunge_duration
			_set_stepper_base_tint(Color(1.10, 0.92, 0.92, 1.0))
			if _stepper != null:
				_stepper.set_locked_frame(3)
		State.SPORE_SLAM:
			velocity.x = 0.0
			_state_timer = slam_duration
			_set_stepper_base_tint(Color(1.05, 1.05, 1.05, 1.0))
			if _stepper != null:
				_stepper.set_locked_frame(4)
			_apply_slam_aoe()
			_spawn_ground_shockwaves()
			GameState.emit_combat_impact(global_position + Vector2(0.0, -24.0), 0.040, 0.024, 0.20, 14.0, 0.09)
			AudioController.play_brute_slam()
		State.RECOVER:
			velocity.x = 0.0
			_state_timer = recover_duration
			_set_stepper_base_tint(Color(0.82, 0.86, 0.84, 1.0))
			if _stepper != null:
				_stepper.set_locked_frame(5)
		State.DEAD:
			velocity = Vector2.ZERO
			_clear_shockwaves()
			if _collider != null:
				_collider.set_deferred(&"disabled", true)
			_set_doors_locked(false)
			GameState.p10_miniboss_dead = true
			GameState.has_boss_key = true
			GameState.seal_prison = true
			GameState.refill_sanity()
			GameState.emit_combat_impact(global_position + Vector2(0.0, -64.0), 0.052, 0.032, 0.30, 16.0, 0.09)
			AudioController.play_brute_slam()
			AudioController.play_kill_chime()
			var ad_dead: Node = get_node_or_null("/root/AudioDirector")
			if ad_dead != null:
				ad_dead.call(&"play_sfx", &"bayer_dissolve", -4.0, 0.04)
				ad_dead.call(&"play_sfx", &"bulkhead_slam", -5.0, 0.03)
			_show_room_toast(BOSS_KEY_TOAST)
			var room_dead: Node = get_parent()
			if room_dead != null and room_dead.has_method(&"hide_boss_health"):
				room_dead.call(&"hide_boss_health")
			defeated.emit()
			if _stepper != null:
				_stepper.set_locked_frame(5)
				_stepper.start_dissolve(true)
			else:
				queue_free()


func _state_idle(delta: float) -> void:
	velocity.x = move_toward(velocity.x, 0.0, 800.0 * delta)
	if _player == null:
		return
	if global_position.distance_to(_player.global_position) <= aggro_range:
		_begin_aggro()
		transition_to(State.STALK)


func _state_stalk(delta: float) -> void:
	_face_player()
	# Uneven 7-FPS limp feel: modulate horizontal speed slightly by current sprite frame
	var limp_scale: float = 1.25 if (_sprite != null and _sprite.frame == 0) else 0.72
	velocity.x = _facing * stalk_speed * limp_scale
	_state_timer -= delta
	var close_enough: bool = _player != null and absf(_player.global_position.x - global_position.x) <= 340.0
	if _state_timer <= 0.0 or (close_enough and _state_timer <= stalk_duration * 0.6):
		transition_to(State.TELEGRAPH)


func _state_telegraph(delta: float) -> void:
	velocity.x = 0.0
	_state_timer -= delta
	if _telegraph_light != null:
		_telegraph_light.energy = 1.15 + 0.35 * sin(_state_timer * 28.0)
	if _state_timer <= 0.0:
		transition_to(State.LUNGE_CLEAVE)


func _state_lunge_cleave(delta: float) -> void:
	velocity.x = _facing * lunge_speed
	_state_timer -= delta
	if is_on_wall() or _state_timer <= 0.0:
		transition_to(State.SPORE_SLAM)


func _state_spore_slam(delta: float) -> void:
	velocity.x = 0.0
	_state_timer -= delta
	if _state_timer <= 0.0:
		transition_to(State.RECOVER)


func _state_recover(delta: float) -> void:
	velocity.x = 0.0
	_state_timer -= delta
	if _state_timer <= 0.0:
		transition_to(State.STALK)


func _begin_aggro() -> void:
	if _aggroed:
		return
	_aggroed = true
	_set_doors_locked(true)
	var ad: Node = get_node_or_null("/root/AudioDirector")
	if ad != null:
		ad.call(&"play_psycho", &"bowed_metal_sting", -6.0)
		ad.call(&"play_sfx", &"bulkhead_slam", -5.0, 0.03)
	var room_aggro: Node = get_parent()
	if room_aggro != null and room_aggro.has_method(&"show_boss_health"):
		room_aggro.call(&"show_boss_health", TITLE_CARD, health, max_health)
	aggro_started.emit()


func _set_doors_locked(locked: bool) -> void:
	if exit_door != null:
		exit_door.set_temporarily_locked(locked)
	if secondary_exit_door != null:
		secondary_exit_door.set_temporarily_locked(locked)


func _face_player() -> void:
	if _player == null:
		return
	_facing = 1.0 if _player.global_position.x >= global_position.x else -1.0
	if _sprite != null:
		_sprite.flip_h = _facing < 0.0


func _set_stepper_base_tint(col: Color) -> void:
	if _stepper != null:
		_stepper.base_modulate = col
	if _sprite != null:
		_sprite.modulate = col


func _apply_slam_aoe() -> void:
	if _player == null or _hit_cooldown > 0.0:
		return
	if global_position.distance_to(_player.global_position) <= slam_radius:
		_damage_player()


func _spawn_ground_shockwaves() -> void:
	var room: Node = get_parent()
	if room == null:
		return
	for dir_x in [-1.0, 1.0]:
		var wave := Node2D.new()
		wave.name = &"SporeShockwave"
		wave.z_index = 2
		wave.position = global_position + Vector2(dir_x * 48.0, -14.0)

		var crest := Polygon2D.new()
		crest.color = Color(0.227, 1.0, 0.612, 0.85)
		crest.polygon = PackedVector2Array([
			Vector2(-24.0, 14.0),
			Vector2(-10.0, -12.0),
			Vector2(0.0, -18.0),
			Vector2(14.0, -8.0),
			Vector2(24.0, 14.0),
		])
		wave.add_child(crest)

		var inner := Polygon2D.new()
		inner.color = Color(0.106, 0.478, 0.294, 0.92)
		inner.polygon = PackedVector2Array([
			Vector2(-16.0, 14.0),
			Vector2(0.0, -6.0),
			Vector2(16.0, 14.0),
		])
		wave.add_child(inner)

		room.add_child(wave)
		_shockwaves.append({
			"node": wave,
			"dir": dir_x,
			"life": shockwave_lifetime,
		})


func _update_shockwaves(delta: float) -> void:
	if _shockwaves.is_empty():
		return
	var kept: Array[Dictionary] = []
	for sw in _shockwaves:
		var node: Node2D = sw["node"] as Node2D
		var life: float = float(sw["life"]) - delta
		if node == null or not is_instance_valid(node) or life <= 0.0:
			if node != null and is_instance_valid(node):
				node.queue_free()
			continue
		var dir_x: float = float(sw["dir"])
		node.position.x += dir_x * shockwave_speed * delta
		node.modulate.a = clampf(life / maxf(shockwave_lifetime, 0.01) * 1.4, 0.0, 1.0)
		if _player != null and _hit_cooldown <= 0.0:
			var dx: float = absf(_player.global_position.x - node.global_position.x)
			var dy: float = absf(_player.global_position.y - (node.global_position.y + 14.0))
			if dx <= 30.0 and dy <= 34.0:
				_damage_player()
		sw["life"] = life
		kept.append(sw)
	_shockwaves = kept


func _clear_shockwaves() -> void:
	for sw in _shockwaves:
		var node: Node2D = sw["node"] as Node2D
		if node != null and is_instance_valid(node):
			node.queue_free()
	_shockwaves.clear()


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
		if _player != null and absf(_player.global_position.x - global_position.x) <= 59.0 and _player.global_position.y >= global_position.y - 182.0 and _player.global_position.y - 72.0 <= global_position.y + 4.0:
			target = _player
	if target != null:
		_player = target
		_damage_player()


func _damage_player() -> void:
	if _player == null or _player.is_hurt_invulnerable():
		return
	_hit_cooldown = 0.9
	_player.take_heavy_hit(contact_sanity_damage, contact_poison_duration, global_position)


func _show_room_toast(text: String) -> void:
	var room: Node = get_parent()
	if room != null and room.has_method(&"show_toast"):
		room.call(&"show_toast", text, 3.8)
