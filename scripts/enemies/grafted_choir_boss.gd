class_name GraftedChoirBoss
extends CharacterBody2D
## R12 Main Boss: The Grafted Choir -- Containment Specimen 04.
## Tragic, fair 7-FPS two-phase boss with weeping human fragments, hyperglitch rupture,
## dread_override ramp, temporary bile PoisonZone, and capped SporeTick sanity adds.

enum State {
	IDLE,
	STALK,
	LEAP_TELEGRAPH,
	LEAP_POUNCE,
	BILE_SPRAY,
	RECOVER,
	DEAD,
}

signal state_changed(previous_state: State, new_state: State)
signal phase_two_entered
signal defeated

const TICK_SCENE: PackedScene = preload("res://scenes/enemies/spore_tick.tscn")
const POISON_SCENE: PackedScene = preload("res://scenes/world/poison_zone.tscn")

const TITLE_CARD: String = "THE GRAFTED CHOIR -- CONTAINMENT SPECIMEN 04"
const KILL_TOAST: String = "CONSUME UNLOCKED: POISON SHARD -- CONTAINMENT UNSEALED."
const WHISPER_75: String = "wait -- you're wearing the sector four coat..."
const WHISPER_50: String = "please don't look at our hands. they sewed them wrong."
const WHISPER_25: String = "it hurts to stay awake. finish it."
const WHISPER_DEATH: String = "thank you. i couldn't close my eyes."

const MAX_ACTIVE_TICKS: int = 2
const TICK_SPAWN_INTERVAL: float = 22.0
const BILE_POOL_DURATION: float = 6.0

@export var stats: EnemyStats = null
@export var max_health: float = 240.0
@export var stalk_speed: float = 115.0
@export var aggro_range: float = 1050.0
@export var leap_telegraph_time: float = 0.55
@export var bile_duration: float = 0.72
@export var recover_time: float = 0.80
@export var contact_sanity_damage: float = 16.0
@export var exit_doors: Array[DoorTrigger] = []

var current_state: State = State.IDLE
var health: float = 240.0
var phase_two: bool = false

var _state_timer: float = 0.0
var _facing: float = -1.0
var _hit_cooldown: float = 0.0
var _aggroed: bool = false
var _attack_index: int = 0
var _tick_timer: float = 14.0
var _player: PlayerFSM = null

var _said_75: bool = false
var _said_50: bool = false
var _said_25: bool = false
var _emitted_whispers: Array[String] = []
var _active_ticks: Array[Node] = []
var _bile_pools: Array[Dictionary] = []
var _pending_relic: Node2D = null

@onready var _sprite: Sprite2D = get_node_or_null("Sprite2D") as Sprite2D
@onready var _collider: CollisionShape2D = get_node_or_null("CollisionShape2D") as CollisionShape2D
@onready var _stepper: UncannyStepper = get_node_or_null("UncannyStepper") as UncannyStepper
@onready var _core_light: PointLight2D = get_node_or_null("CoreLight") as PointLight2D


func _ready() -> void:
	if stats != null:
		max_health = stats.max_hp
		stalk_speed = stats.move_speed
		leap_telegraph_time = stats.telegraph_time
		recover_time = stats.recover_time

	if GameState.r12_boss_dead:
		_set_doors_locked(false)
		_spawn_crumpled_coat_relic(true)
		queue_free()
		return

	health = max_health
	var p: Node = get_parent()
	if p != null:
		_player = p.get_node_or_null("Player") as PlayerFSM
	if _sprite != null:
		_sprite.flip_h = _facing < 0.0
	if _stepper != null:
		_stepper.step_fps = stats.step_fps if stats != null else 7.0
		_stepper.set_cycle(PackedInt32Array([0, 1]))
	if _core_light != null:
		_core_light.enabled = false


func _exit_tree() -> void:
	if _pending_relic != null and is_instance_valid(_pending_relic) and _pending_relic.get_parent() == null and not _pending_relic.is_inside_tree():
		_pending_relic.free()
	_pending_relic = null


func _physics_process(delta: float) -> void:
	_prune_ticks()
	_update_bile_pools(delta)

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
		State.STALK:
			_state_stalk(delta)
		State.LEAP_TELEGRAPH:
			_state_leap_telegraph(delta)
		State.LEAP_POUNCE:
			_state_leap_pounce(delta)
		State.BILE_SPRAY:
			_state_bile_spray(delta)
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
			transition_to(State.STALK)

	health -= amount
	_check_hp_thresholds()

	if health <= 0.0:
		transition_to(State.DEAD)
		return

	var room_hp: Node = get_parent()
	if room_hp != null and room_hp.has_method(&"show_boss_health"):
		room_hp.call(&"show_boss_health", TITLE_CARD, health, max_health)

	if _stepper != null:
		_stepper.trigger_hit_feedback(7.0, Color(1.38, 0.56, 0.56, 1.0))
	var ad: Node = get_node_or_null("/root/AudioDirector")
	if ad != null:
		ad.call(&"play_sfx", &"flesh_impact", -5.0, 0.05)


func is_phase_two() -> bool:
	return phase_two


func is_dissolving() -> bool:
	return _stepper != null and _stepper.is_dissolving()


func get_active_tick_count() -> int:
	_prune_ticks()
	return _active_ticks.size()


func get_emitted_whispers() -> Array[String]:
	return _emitted_whispers.duplicate()


func spawn_ticks_now() -> void:
	_prune_ticks()
	var room: Node = get_parent()
	if room == null or _active_ticks.size() >= MAX_ACTIVE_TICKS:
		return
	var tick: Node2D = TICK_SCENE.instantiate() as Node2D
	if tick == null:
		return
	var offset_x: float = -120.0 if (_active_ticks.size() % 2) == 0 else 120.0
	tick.position = Vector2(clampf(global_position.x + offset_x, 180.0, 1780.0), global_position.y)
	room.add_child(tick)
	_active_ticks.append(tick)


func _check_hp_thresholds() -> void:
	var ratio: float = health / maxf(max_health, 1.0)
	if not _said_75 and ratio <= 0.75:
		_said_75 = true
		_emit_whisper(WHISPER_75)
	if not _said_50 and ratio <= 0.50:
		_said_50 = true
		_enter_phase_two()
	if not _said_25 and ratio <= 0.25 and health > 0.0:
		_said_25 = true
		_emit_whisper(WHISPER_25)


func _enter_phase_two() -> void:
	if phase_two:
		return
	phase_two = true
	if _core_light != null:
		_core_light.enabled = true
	_emit_whisper(WHISPER_50)
	GameState.emit_hyperglitch(1.0)
	var room: Node = get_parent()
	if room != null:
		if room.has_method(&"add_camera_trauma"):
			room.call(&"add_camera_trauma", 0.9)
		if room.has_method(&"set_dread_override"):
			room.call(&"set_dread_override", 0.65, 0.85)
	AudioController.play_brute_slam()
	var ad_p2: Node = get_node_or_null("/root/AudioDirector")
	if ad_p2 != null:
		ad_p2.call(&"play_psycho", &"bowed_metal_sting", -4.0)
		ad_p2.call(&"play_sfx", &"flatline_sag", -6.0, 0.0)
	if _stepper != null and current_state == State.STALK:
		_stepper.set_cycle(PackedInt32Array([5, 6]))
	phase_two_entered.emit()


func _tempo() -> float:
	return 1.20 if phase_two else 1.0


func _enter_state(state: State) -> void:
	match state:
		State.IDLE:
			velocity.x = 0.0
			_set_tint(Color(1.0, 1.0, 1.0, 1.0))
			if _stepper != null:
				_stepper.set_cycle(PackedInt32Array([0, 1]))
		State.STALK:
			_state_timer = 0.85 / _tempo()
			_face_player()
			_set_tint(Color(1.0, 1.0, 1.0, 1.0))
			if _stepper != null:
				_stepper.set_cycle(PackedInt32Array([5, 6]) if phase_two else PackedInt32Array([0, 1]))
		State.LEAP_TELEGRAPH:
			velocity.x = 0.0
			_face_player()
			_state_timer = leap_telegraph_time / _tempo()
			_set_tint(Color(1.24, 0.78, 0.78, 1.0))
			if _stepper != null:
				_stepper.set_locked_frame(2)
			AudioController.play_brute_telegraph()
		State.LEAP_POUNCE:
			_state_timer = 1.0
			velocity.x = _facing * (410.0 * _tempo())
			velocity.y = -520.0
			_set_tint(Color(1.08, 0.90, 0.90, 1.0))
			if _stepper != null:
				_stepper.set_locked_frame(3)
		State.BILE_SPRAY:
			velocity.x = 0.0
			_face_player()
			_state_timer = bile_duration / _tempo()
			_set_tint(Color(0.92, 1.08, 0.96, 1.0))
			if _stepper != null:
				_stepper.set_locked_frame(4)
			_spawn_bile_pool()
		State.RECOVER:
			velocity.x = 0.0
			_state_timer = recover_time / _tempo()
			_set_tint(Color(0.84, 0.88, 0.86, 1.0))
			if _stepper != null:
				_stepper.set_locked_frame(6 if phase_two else 0)
		State.DEAD:
			velocity = Vector2.ZERO
			if _collider != null:
				_collider.set_deferred(&"disabled", true)
			if _core_light != null:
				_core_light.enabled = false
			_clear_bile_pools()
			_set_doors_locked(false)
			GameState.r12_boss_dead = true
			GameState.unlocked_poison_shard = true
			GameState.refill_sanity()
			# Zero celebratory flash: ease dread_override to cold funeral 0.35 + quiet whisper
			var room: Node = get_parent()
			if room != null:
				if room.has_method(&"set_dread_override"):
					room.call(&"set_dread_override", 0.35, 0.55)
				if room.has_method(&"show_toast"):
					room.call(&"show_toast", KILL_TOAST, 4.2)
				if room.has_method(&"hide_boss_health"):
					room.call(&"hide_boss_health")
			_emit_whisper(WHISPER_DEATH)
			var ad_dead: Node = get_node_or_null("/root/AudioDirector")
			if ad_dead != null:
				ad_dead.call(&"play_sfx", &"bayer_dissolve", -4.0, 0.03)
				ad_dead.call(&"play_sfx", &"bulkhead_slam", -5.0, 0.03)
			_spawn_crumpled_coat_relic()
			defeated.emit()
			if _stepper != null:
				_stepper.dissolve_duration = 1.15
				_stepper.set_locked_frame(6)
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
	velocity.x = _facing * stalk_speed * _tempo()
	_state_timer -= delta
	if _state_timer <= 0.0:
		_attack_index += 1
		if (_attack_index % 2) == 1:
			transition_to(State.LEAP_TELEGRAPH)
		else:
			transition_to(State.BILE_SPRAY)


func _state_leap_telegraph(delta: float) -> void:
	velocity.x = 0.0
	_state_timer -= delta
	if _state_timer <= 0.0:
		transition_to(State.LEAP_POUNCE)


func _state_leap_pounce(delta: float) -> void:
	_state_timer -= delta
	if (is_on_floor() and velocity.y >= 0.0 and _state_timer < 0.85) or _state_timer <= 0.0:
		GameState.emit_combat_impact(global_position + Vector2(0.0, -20.0), 0.032, 0.018, 0.10, 11.0, 0.06)
		AudioController.play_brute_slam()
		transition_to(State.RECOVER)


func _state_bile_spray(delta: float) -> void:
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
		ad.call(&"play_psycho", &"bowed_metal_sting", -5.0)
		ad.call(&"play_sfx", &"bulkhead_slam", -5.0, 0.03)
	var room: Node = get_parent()
	if room != null:
		if room.has_method(&"show_boss_title"):
			room.call(&"show_boss_title", TITLE_CARD, 3.2)
		if room.has_method(&"show_boss_health"):
			room.call(&"show_boss_health", TITLE_CARD, health, max_health)


func _set_doors_locked(locked: bool) -> void:
	for door in exit_doors:
		if door != null:
			door.set_temporarily_locked(locked)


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


func _emit_whisper(text: String) -> void:
	_emitted_whispers.append(text)
	var ad: Node = get_node_or_null("/root/AudioDirector")
	if ad != null:
		ad.call(&"play_voice_alt", "evp_choir_weep", true)
	var room: Node = get_parent()
	if room != null and room.has_method(&"show_sorrow_whisper"):
		room.call(&"show_sorrow_whisper", text, 3.6)


func _spawn_bile_pool() -> void:
	var room: Node = get_parent()
	if room == null:
		return
	var pz: Node2D = POISON_SCENE.instantiate() as Node2D
	if pz == null:
		return
	pz.position = Vector2(clampf(global_position.x + _facing * 140.0, 220.0, 1740.0), global_position.y - 10.0)
	room.add_child(pz)
	_bile_pools.append({"node": pz, "life": BILE_POOL_DURATION})


func _update_bile_pools(delta: float) -> void:
	if _bile_pools.is_empty():
		return
	var kept: Array[Dictionary] = []
	for entry in _bile_pools:
		var n: Node = entry["node"] as Node
		var life: float = float(entry["life"]) - delta
		if n == null or not is_instance_valid(n) or life <= 0.0:
			if n != null and is_instance_valid(n):
				n.queue_free()
			continue
		entry["life"] = life
		kept.append(entry)
	_bile_pools = kept


func _clear_bile_pools() -> void:
	for entry in _bile_pools:
		var n: Node = entry["node"] as Node
		if n != null and is_instance_valid(n):
			n.queue_free()
	_bile_pools.clear()


func _spawn_crumpled_coat_relic(defer_add: bool = false) -> void:
	var room: Node = get_parent()
	if room == null or room.get_node_or_null("CrumpledCoatRelic") != null:
		return
	var relic := Node2D.new()
	relic.name = &"CrumpledCoatRelic"
	relic.z_index = -1
	relic.position = position

	var coat := Polygon2D.new()
	coat.color = Color(0.08, 0.10, 0.10, 0.96)
	coat.polygon = PackedVector2Array([
		Vector2(-38.0, 0.0),
		Vector2(-24.0, -16.0),
		Vector2(4.0, -18.0),
		Vector2(30.0, -10.0),
		Vector2(42.0, 0.0),
	])
	relic.add_child(coat)

	var tag := Polygon2D.new()
	tag.color = Color(0.72, 0.78, 0.75, 0.92)
	tag.polygon = PackedVector2Array([
		Vector2(8.0, -5.0),
		Vector2(20.0, -5.0),
		Vector2(20.0, 0.0),
		Vector2(8.0, 0.0),
	])
	relic.add_child(tag)
	_pending_relic = relic
	if defer_add:
		room.add_child.call_deferred(relic)
	else:
		room.add_child(relic)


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
		if _player != null and absf(_player.global_position.x - global_position.x) <= 75.0 and _player.global_position.y >= global_position.y - 204.0 and _player.global_position.y - 72.0 <= global_position.y + 4.0:
			target = _player
	if target != null and not target.is_hurt_invulnerable():
		_player = target
		_hit_cooldown = 0.95
		_player.take_heavy_hit(contact_sanity_damage, 3.0, global_position)
