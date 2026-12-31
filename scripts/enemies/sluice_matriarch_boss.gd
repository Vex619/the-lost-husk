class_name SluiceMatriarchBoss
extends CharacterBody2D
## R16 Wing 1 Boss: Sluice Barnacle Matriarch (non-human Seal I guardian).
## Strict coroutine-free FSM: IDLE -> PULSE_STALK -> TELEGRAPH -> CAUSTIC_VOLLEY -> TIDE_SLAM -> RECOVER -> DEAD.
## Uses sluice_matriarch_sheet.png (6 hframes, 1.0x NEAREST).

enum State {
	IDLE,
	PULSE_STALK,
	TELEGRAPH,
	CAUSTIC_VOLLEY,
	TIDE_SLAM,
	RECOVER,
	DEAD,
}

signal state_changed(previous_state: State, new_state: State)
signal defeated

const TICK_SCENE: PackedScene = preload("res://scenes/enemies/spore_tick.tscn")
const TITLE_CARD: String = "SLUICE BARNACLE MATRIARCH"
const KILL_TOAST: String = "SEAL I BROKEN -- SUNKEN CISTERN UNSEALED."
const MAX_ACTIVE_TICKS: int = 2
const TICK_SPAWN_INTERVAL: float = 20.0

@export var stats: EnemyStats = null
@export var max_health: float = 160.0
@export var stalk_speed: float = 115.0
@export var aggro_range: float = 960.0
@export var telegraph_duration: float = 0.55
@export var volley_duration: float = 0.48
@export var slam_duration: float = 0.36
@export var recover_duration: float = 0.85
@export var contact_sanity_damage: float = 14.0
@export var exit_door: DoorTrigger = null
@export var secondary_exit_door: DoorTrigger = null

var current_state: State = State.IDLE
var health: float = 160.0

var _state_timer: float = 0.0
var _facing: float = -1.0
var _hit_cooldown: float = 0.0
var _aggroed: bool = false
var _attack_cycle: int = 0
var _intro_played: bool = false
var _tick_timer: float = 14.0
var _player: PlayerFSM = null
var _active_ticks: Array[Node] = []
var _caustic_blobs: Array[Dictionary] = []

@onready var _sprite: Sprite2D = get_node_or_null("Sprite2D") as Sprite2D
@onready var _collider: CollisionShape2D = get_node_or_null("CollisionShape2D") as CollisionShape2D
@onready var _stepper: UncannyStepper = get_node_or_null("UncannyStepper") as UncannyStepper


func _ready() -> void:
	if stats != null:
		max_health = stats.max_hp
		stalk_speed = stats.move_speed
		telegraph_duration = stats.telegraph_time
		recover_duration = stats.recover_time

	if GameState.seal_cistern:
		_set_doors_locked(false)
		queue_free()
		return

	health = max_health
	var p: Node = get_parent()
	if p != null:
		_player = p.get_node_or_null("Player") as PlayerFSM
	if _sprite != null:
		_sprite.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		_sprite.flip_h = _facing < 0.0
	if _stepper != null:
		_stepper.step_fps = stats.step_fps if stats != null else 6.0
		_stepper.set_cycle(PackedInt32Array([0, 1]))


func _physics_process(delta: float) -> void:
	_prune_ticks()
	_update_caustic_blobs(delta)

	if current_state == State.DEAD:
		return

	_hit_cooldown = maxf(0.0, _hit_cooldown - delta)
	velocity += get_gravity() * delta

	if _aggroed:
		_tick_timer -= delta
		if _tick_timer <= 0.0:
			spawn_ticks_now()
			_tick_timer = TICK_SPAWN_INTERVAL

	match current_state:
		State.IDLE:
			_state_idle(delta)
		State.PULSE_STALK:
			_state_stalk(delta)
		State.TELEGRAPH:
			_state_telegraph(delta)
		State.CAUSTIC_VOLLEY:
			_state_volley(delta)
		State.TIDE_SLAM:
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
	var prev: State = current_state
	current_state = next_state
	_enter_state(next_state)
	state_changed.emit(prev, next_state)


func take_damage(amount: float) -> void:
	if current_state == State.DEAD or amount <= 0.0:
		return

	if not _aggroed:
		_begin_aggro()
		if current_state == State.IDLE:
			transition_to(State.PULSE_STALK)

	health -= amount
	if health <= 0.0:
		transition_to(State.DEAD)
		return

	var room_hp: Node = get_parent()
	if room_hp != null and room_hp.has_method(&"show_boss_health"):
		room_hp.call(&"show_boss_health", TITLE_CARD, health, max_health)

	if _stepper != null:
		_stepper.trigger_hit_feedback(6.5, Color(1.38, 0.56, 0.56, 1.0))
	var ad: Node = get_node_or_null("/root/AudioDirector")
	if ad != null:
		ad.call(&"play_sfx", &"flesh_impact", -5.0, 0.05)


func is_dissolving() -> bool:
	return _stepper != null and _stepper.is_dissolving()


func get_active_tick_count() -> int:
	_prune_ticks()
	return _active_ticks.size()


func get_active_blob_count() -> int:
	return _caustic_blobs.size()


func spawn_ticks_now() -> void:
	_prune_ticks()
	var room: Node = get_parent()
	if room == null or _active_ticks.size() >= MAX_ACTIVE_TICKS:
		return
	var tick: Node2D = TICK_SCENE.instantiate() as Node2D
	if tick == null:
		return
	var dx: float = -110.0 if (_active_ticks.size() % 2) == 0 else 110.0
	tick.position = Vector2(clampf(global_position.x + dx, 180.0, 1620.0), global_position.y)
	room.add_child(tick)
	_active_ticks.append(tick)


func _enter_state(state: State) -> void:
	match state:
		State.IDLE:
			velocity.x = 0.0
			_set_tint(Color(1.0, 1.0, 1.0, 1.0))
			if _stepper != null:
				_stepper.set_cycle(PackedInt32Array([0, 1]))
		State.PULSE_STALK:
			_state_timer = 1.15 if _intro_played else 0.85
			_intro_played = false
			_face_player()
			_set_tint(Color(1.0, 1.0, 1.0, 1.0))
			if _stepper != null:
				_stepper.set_cycle(PackedInt32Array([0, 1]))
		State.TELEGRAPH:
			velocity.x = 0.0
			_face_player()
			_state_timer = telegraph_duration
			_set_tint(Color(1.24, 0.68, 0.68, 1.0))
			if _stepper != null:
				_stepper.set_locked_frame(2)
			AudioController.play_brute_telegraph()
		State.CAUSTIC_VOLLEY:
			velocity.x = 0.0
			_state_timer = volley_duration
			_set_tint(Color(1.0, 1.12, 0.96, 1.0))
			if _stepper != null:
				_stepper.set_locked_frame(3)
			_spawn_caustic_volley()
		State.TIDE_SLAM:
			velocity.x = 0.0
			_state_timer = slam_duration
			_set_tint(Color(1.08, 1.02, 1.0, 1.0))
			if _stepper != null:
				_stepper.set_locked_frame(4)
			_spawn_tide_wave()
			GameState.emit_combat_impact(global_position + Vector2(0.0, -32.0), 0.036, 0.020, 0.16, 12.0, 0.07)
			AudioController.play_brute_slam()
		State.RECOVER:
			velocity.x = 0.0
			_state_timer = recover_duration
			_set_tint(Color(0.82, 0.88, 0.85, 1.0))
			if _stepper != null:
				_stepper.set_locked_frame(5)
		State.DEAD:
			velocity = Vector2.ZERO
			_clear_caustic_blobs()
			if _collider != null:
				_collider.set_deferred(&"disabled", true)
			_set_doors_locked(false)
			GameState.seal_cistern = true
			GameState.refill_sanity()
			GameState.emit_combat_impact(global_position + Vector2(0.0, -64.0), 0.046, 0.026, 0.22, 14.0, 0.08)
			AudioController.play_kill_chime()
			var ad_dead: Node = get_node_or_null("/root/AudioDirector")
			if ad_dead != null:
				ad_dead.call(&"play_sfx", &"bayer_dissolve", -4.0, 0.04)
				ad_dead.call(&"play_sfx", &"bulkhead_slam", -5.0, 0.03)
			var room: Node = get_parent()
			if room != null:
				if room.has_method(&"show_toast"):
					room.call(&"show_toast", KILL_TOAST, 4.0)
				if room.has_method(&"hide_boss_health"):
					room.call(&"hide_boss_health")
			defeated.emit()
			if _stepper != null:
				_stepper.set_locked_frame(5)
				_stepper.start_dissolve(true)
			else:
				queue_free()


func _state_idle(delta: float) -> void:
	velocity.x = move_toward(velocity.x, 0.0, 800.0 * delta)
	if _player != null and global_position.distance_to(_player.global_position) <= aggro_range:
		_begin_aggro()
		transition_to(State.PULSE_STALK)


func _state_stalk(delta: float) -> void:
	_face_player()
	var pulse_scale: float = 1.35 if (_sprite != null and _sprite.frame == 1) else 0.7
	velocity.x = _facing * stalk_speed * pulse_scale
	_state_timer -= delta
	if _state_timer <= 0.0:
		transition_to(State.TELEGRAPH)


func _state_telegraph(delta: float) -> void:
	velocity.x = 0.0
	_state_timer -= delta
	if _state_timer <= 0.0:
		var pick: int = _attack_cycle % 2
		_attack_cycle += 1
		transition_to(State.CAUSTIC_VOLLEY if pick == 0 else State.TIDE_SLAM)


func _state_volley(delta: float) -> void:
	velocity.x = 0.0
	_state_timer -= delta
	if _state_timer <= 0.0:
		transition_to(State.RECOVER)


func _state_slam(delta: float) -> void:
	velocity.x = 0.0
	_state_timer -= delta
	if _state_timer <= 0.0:
		transition_to(State.RECOVER)


func _state_recover(delta: float) -> void:
	velocity.x = 0.0
	_state_timer -= delta
	if _state_timer <= 0.0:
		transition_to(State.PULSE_STALK)


func _spawn_caustic_volley() -> void:
	var room: Node = get_parent()
	if room == null:
		return
	for vx_mul in [0.75, 1.0, 1.25]:
		var blob := Polygon2D.new()
		blob.name = &"CausticBlob"
		blob.z_index = 2
		blob.position = global_position + Vector2(_facing * 42.0, -96.0)
		blob.color = Color(0.302, 0.278, 0.188, 0.92) # #4D4730 muted bile
		blob.polygon = PackedVector2Array([
			Vector2(-10, -8), Vector2(10, -6), Vector2(12, 8), Vector2(-12, 10),
		])
		room.add_child(blob)
		_caustic_blobs.append({
			"node": blob,
			"vel": Vector2(_facing * 260.0 * vx_mul, -240.0 - 45.0 * vx_mul),
			"gravity": 620.0,
			"life": 1.35,
		})


func _spawn_tide_wave() -> void:
	var room: Node = get_parent()
	if room == null:
		return
	for dir_x in [-1.0, 1.0]:
		var wave := Polygon2D.new()
		wave.name = &"CisternWave"
		wave.z_index = 2
		wave.position = global_position + Vector2(dir_x * 48.0, -16.0)
		wave.color = Color(0.196, 0.259, 0.231, 0.90) # #32423B corpse-verdigris crest
		wave.polygon = PackedVector2Array([
			Vector2(-24, 16), Vector2(-8, -14), Vector2(6, -18), Vector2(24, 16),
		])
		room.add_child(wave)
		_caustic_blobs.append({
			"node": wave,
			"vel": Vector2(dir_x * 360.0, 0.0),
			"gravity": 0.0,
			"life": 0.95,
		})


func _update_caustic_blobs(delta: float) -> void:
	if _caustic_blobs.is_empty():
		return
	var kept: Array[Dictionary] = []
	for item in _caustic_blobs:
		var node: Node2D = item["node"] as Node2D
		var life: float = float(item["life"]) - delta
		if node == null or not is_instance_valid(node) or life <= 0.0:
			if node != null and is_instance_valid(node):
				node.queue_free()
			continue
		var vel: Vector2 = item["vel"] as Vector2
		vel.y += float(item["gravity"]) * delta
		node.position += vel * delta
		if _player != null and _hit_cooldown <= 0.0 and not _player.is_hurt_invulnerable():
			if node.global_position.distance_to(_player.global_position + Vector2(0.0, -36.0)) <= 36.0:
				_hit_cooldown = 0.9
				_player.take_heavy_hit(contact_sanity_damage, 2.5, node.global_position)
		item["vel"] = vel
		item["life"] = life
		kept.append(item)
	_caustic_blobs = kept


func _clear_caustic_blobs() -> void:
	for item in _caustic_blobs:
		var node: Node = item["node"] as Node
		if node != null and is_instance_valid(node):
			node.queue_free()
	_caustic_blobs.clear()


func _begin_aggro() -> void:
	if _aggroed:
		return
	_aggroed = true
	_set_doors_locked(true)
	var room: Node = get_parent()
	if room != null and room.has_method(&"play_cinematic_moment"):
		_intro_played = bool(room.call(&"play_cinematic_moment", GrandMoments.boss_matriarch(self)))
	if not _intro_played:
		var ad: Node = get_node_or_null("/root/AudioDirector")
		if ad != null:
			ad.call(&"play_psycho", &"bowed_metal_sting", -5.0)
			ad.call(&"play_sfx", &"bulkhead_slam", -5.0, 0.03)
		if room != null and room.has_method(&"show_boss_title"):
			room.call(&"show_boss_title", TITLE_CARD, 3.2)
	if room != null and room.has_method(&"show_boss_health"):
		room.call(&"show_boss_health", TITLE_CARD, health, max_health)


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


func _set_tint(col: Color) -> void:
	if _stepper != null:
		_stepper.base_modulate = col
	if _sprite != null:
		_sprite.modulate = col


func _prune_ticks() -> void:
	var kept: Array[Node] = []
	for t in _active_ticks:
		if t != null and is_instance_valid(t) and not t.is_queued_for_deletion():
			if int(t.get(&"current_state")) != 3:
				kept.append(t)
	_active_ticks = kept


func _check_player_collision() -> void:
	if _hit_cooldown > 0.0:
		return
	var target: PlayerFSM = null
	for i in range(get_slide_collision_count()):
		var col: Object = get_slide_collision(i).get_collider()
		if col is PlayerFSM:
			target = col as PlayerFSM
			break
	if target == null:
		if _player == null and get_parent() != null:
			_player = get_parent().get_node_or_null("Player") as PlayerFSM
		if _player != null and absf(_player.global_position.x - global_position.x) <= 78.0 and _player.global_position.y >= global_position.y - 160.0 and _player.global_position.y - 72.0 <= global_position.y + 4.0:
			target = _player
	if target != null and not target.is_hurt_invulnerable():
		_player = target
		_hit_cooldown = 0.9
		_player.take_heavy_hit(contact_sanity_damage, 2.5, global_position)
