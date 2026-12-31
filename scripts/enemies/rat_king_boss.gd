class_name RatKingBoss
extends CharacterBody2D
## R15 Optional Boss: The Rat King -- Burrow of Greed.
## 7-FPS stepped horror boss with ROLL_CHARGE, TAIL_WHIP, telegraphed BONE_ERUPTION,
## capped SporeTick adds (<= 2), starving whispers, and Greed Siphon (+30 sanity/kill) reward.

enum State {
	IDLE,
	STALK,
	ROLL_TELEGRAPH,
	ROLL_CHARGE,
	TAIL_WHIP,
	BONE_ERUPTION,
	RECOVER,
	DEAD,
}

signal state_changed(previous_state: State, new_state: State)
signal defeated

const TICK_SCENE: PackedScene = preload("res://scenes/enemies/spore_tick.tscn")
const TITLE_CARD: String = "THE RAT KING -- BURROW OF GREED"
const KILL_TOAST: String = "CONSUME UNLOCKED: GREED SIPHON (+30 SANITY PER KILL)."
const WHISPER_50: String = "still mine. don't touch the rings."
const WHISPER_DEATH: String = "so cold down here..."

const MAX_ACTIVE_TICKS: int = 2
const TICK_SPAWN_INTERVAL: float = 22.0

@export var stats: EnemyStats = null
@export var max_health: float = 180.0
@export var stalk_speed: float = 145.0
@export var aggro_range: float = 980.0
@export var roll_telegraph_time: float = 0.50
@export var roll_speed: float = 490.0
@export var roll_duration: float = 0.65
@export var whip_duration: float = 0.45
@export var eruption_duration: float = 0.85
@export var recover_time: float = 0.80
@export var contact_sanity_damage: float = 15.0
@export var exit_door: DoorTrigger = null
@export var secondary_exit_door: DoorTrigger = null

var current_state: State = State.IDLE
var health: float = 180.0

var _state_timer: float = 0.0
var _facing: float = -1.0
var _hit_cooldown: float = 0.0
var _aggroed: bool = false
var _attack_cycle: int = 0
var _intro_played: bool = false
var _tick_timer: float = 15.0
var _said_50: bool = false
var _player: PlayerFSM = null

var _active_ticks: Array[Node] = []
var _bone_spikes: Array[Dictionary] = []

@onready var _sprite: Sprite2D = get_node_or_null("Sprite2D") as Sprite2D
@onready var _collider: CollisionShape2D = get_node_or_null("CollisionShape2D") as CollisionShape2D
@onready var _stepper: UncannyStepper = get_node_or_null("UncannyStepper") as UncannyStepper


func _ready() -> void:
	if stats != null:
		max_health = stats.max_hp
		stalk_speed = stats.move_speed
		roll_telegraph_time = stats.telegraph_time
		recover_time = stats.recover_time

	if GameState.rat_king_dead:
		_set_door_locked(false)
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


func _physics_process(delta: float) -> void:
	_prune_ticks()
	_update_bone_spikes(delta)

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
		State.ROLL_TELEGRAPH:
			_state_roll_telegraph(delta)
		State.ROLL_CHARGE:
			_state_roll_charge(delta)
		State.TAIL_WHIP:
			_state_tail_whip(delta)
		State.BONE_ERUPTION:
			_state_bone_eruption(delta)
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
	if not _said_50 and health <= max_health * 0.50 and health > 0.0:
		_said_50 = true
		_emit_whisper(WHISPER_50)

	if health <= 0.0:
		transition_to(State.DEAD)
		return

	var room_hp: Node = get_parent()
	if room_hp != null and room_hp.has_method(&"show_boss_health"):
		room_hp.call(&"show_boss_health", TITLE_CARD, health, max_health)

	if _stepper != null:
		_stepper.trigger_hit_feedback(6.5, Color(1.4, 0.55, 0.55, 1.0))
	var ad: Node = get_node_or_null("/root/AudioDirector")
	if ad != null:
		ad.call(&"play_sfx", &"flesh_impact", -5.0, 0.05)


func is_dissolving() -> bool:
	return _stepper != null and _stepper.is_dissolving()


func get_active_tick_count() -> int:
	_prune_ticks()
	return _active_ticks.size()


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
		State.STALK:
			_state_timer = 1.15 if _intro_played else 0.72
			_intro_played = false
			_face_player()
			_set_tint(Color(1.0, 1.0, 1.0, 1.0))
			if _stepper != null:
				_stepper.set_cycle(PackedInt32Array([0, 1]))
		State.ROLL_TELEGRAPH:
			velocity.x = 0.0
			_face_player()
			_state_timer = roll_telegraph_time
			_set_tint(Color(1.26, 0.76, 0.76, 1.0))
			if _stepper != null:
				_stepper.set_locked_frame(2)
			AudioController.play_brute_telegraph()
		State.ROLL_CHARGE:
			_state_timer = roll_duration
			_set_tint(Color(1.08, 0.92, 0.92, 1.0))
			if _stepper != null:
				_stepper.set_locked_frame(3)
		State.TAIL_WHIP:
			velocity.x = 0.0
			_face_player()
			_state_timer = whip_duration
			_set_tint(Color(1.05, 0.98, 0.96, 1.0))
			if _stepper != null:
				_stepper.set_locked_frame(4)
			_apply_whip_hit()
		State.BONE_ERUPTION:
			velocity.x = 0.0
			_state_timer = eruption_duration
			_set_tint(Color(1.08, 1.04, 1.0, 1.0))
			if _stepper != null:
				_stepper.set_locked_frame(5)
			_spawn_bone_eruption()
			AudioController.play_brute_slam()
		State.RECOVER:
			velocity.x = 0.0
			_state_timer = recover_time
			_set_tint(Color(0.84, 0.88, 0.85, 1.0))
			if _stepper != null:
				_stepper.set_locked_frame(0)
		State.DEAD:
			velocity = Vector2.ZERO
			_clear_bone_spikes()
			if _collider != null:
				_collider.set_deferred(&"disabled", true)
			_set_door_locked(false)
			GameState.rat_king_dead = true
			GameState.unlocked_greed_siphon = true
			GameState.seal_burrow = true
			GameState.refill_sanity()
			GameState.emit_combat_impact(global_position + Vector2(0.0, -48.0), 0.040, 0.022, 0.16, 12.0, 0.07)
			AudioController.play_kill_chime()
			var ad_dead: Node = get_node_or_null("/root/AudioDirector")
			if ad_dead != null:
				ad_dead.call(&"play_sfx", &"bayer_dissolve", -4.0, 0.04)
				ad_dead.call(&"play_sfx", &"bulkhead_slam", -5.0, 0.03)
			_emit_whisper(WHISPER_DEATH)
			var room: Node = get_parent()
			if room != null and room.has_method(&"show_toast"):
				room.call(&"show_toast", KILL_TOAST, 4.2)
			if room != null and room.has_method(&"hide_boss_health"):
				room.call(&"hide_boss_health")
			defeated.emit()
			if _stepper != null:
				_stepper.start_dissolve(true)
			else:
				queue_free()


func _state_idle(delta: float) -> void:
	velocity.x = move_toward(velocity.x, 0.0, 800.0 * delta)
	if _player != null and global_position.distance_to(_player.global_position) <= aggro_range:
		_begin_aggro()
		transition_to(State.STALK)


func _state_stalk(delta: float) -> void:
	_face_player()
	velocity.x = _facing * stalk_speed
	_state_timer -= delta
	if _state_timer <= 0.0:
		var pick: int = _attack_cycle % 3
		_attack_cycle += 1
		if pick == 0:
			transition_to(State.ROLL_TELEGRAPH)
		elif pick == 1:
			transition_to(State.TAIL_WHIP)
		else:
			transition_to(State.BONE_ERUPTION)


func _state_roll_telegraph(delta: float) -> void:
	velocity.x = 0.0
	_state_timer -= delta
	if _state_timer <= 0.0:
		transition_to(State.ROLL_CHARGE)


func _state_roll_charge(delta: float) -> void:
	velocity.x = _facing * roll_speed
	_state_timer -= delta
	if is_on_wall() or _state_timer <= 0.0:
		transition_to(State.RECOVER)


func _state_tail_whip(delta: float) -> void:
	velocity.x = 0.0
	_state_timer -= delta
	if _state_timer <= 0.0:
		transition_to(State.RECOVER)


func _state_bone_eruption(delta: float) -> void:
	velocity.x = 0.0
	_state_timer -= delta
	if _state_timer <= 0.0:
		transition_to(State.RECOVER)


func _state_recover(delta: float) -> void:
	velocity.x = 0.0
	_state_timer -= delta
	if _state_timer <= 0.0:
		transition_to(State.STALK)


func _apply_whip_hit() -> void:
	if _player == null or _hit_cooldown > 0.0:
		return
	var dx: float = (_player.global_position.x - global_position.x) * _facing
	var dy: float = absf(_player.global_position.y - global_position.y)
	if dx >= -24.0 and dx <= 155.0 and dy <= 80.0:
		_hit_cooldown = 0.9
		_player.take_heavy_hit(contact_sanity_damage, 2.5)


func _spawn_bone_eruption() -> void:
	var room: Node = get_parent()
	if room == null:
		return
	var base_x: float = _player.global_position.x if _player != null else global_position.x + _facing * 180.0
	for off in [-140.0, 0.0, 140.0]:
		var sx: float = clampf(base_x + off, 200.0, 1600.0)
		var spike := Node2D.new()
		spike.name = &"BoneSpike"
		spike.z_index = 2
		spike.position = Vector2(sx, global_position.y)

		var warn := Polygon2D.new()
		warn.name = &"Warn"
		warn.color = Color(0.788, 0.212, 0.212, 0.72)
		warn.polygon = PackedVector2Array([Vector2(-22, -4), Vector2(22, -4), Vector2(22, 0), Vector2(-22, 0)])
		spike.add_child(warn)

		var blade := Polygon2D.new()
		blade.name = &"Blade"
		blade.color = Color(0.76, 0.80, 0.77, 0.96)
		blade.visible = false
		blade.polygon = PackedVector2Array([Vector2(-16, 0), Vector2(0, -82), Vector2(16, 0)])
		spike.add_child(blade)

		room.add_child(spike)
		_bone_spikes.append({"node": spike, "age": 0.0, "erupted": false})


func _update_bone_spikes(delta: float) -> void:
	if _bone_spikes.is_empty():
		return
	var kept: Array[Dictionary] = []
	for sp in _bone_spikes:
		var n: Node2D = sp["node"] as Node2D
		var age: float = float(sp["age"]) + delta
		if n == null or not is_instance_valid(n) or age >= 0.85:
			if n != null and is_instance_valid(n):
				n.queue_free()
			continue
		if age >= 0.38 and not bool(sp["erupted"]):
			sp["erupted"] = true
			var blade: Node2D = n.get_node_or_null("Blade") as Node2D
			if blade != null:
				blade.visible = true
			if _player != null and _hit_cooldown <= 0.0:
				var dx: float = absf(_player.global_position.x - n.global_position.x)
				var dy: float = absf(_player.global_position.y - n.global_position.y)
				if dx <= 28.0 and dy <= 76.0:
					_hit_cooldown = 0.9
					_player.take_heavy_hit(contact_sanity_damage, 3.0)
		sp["age"] = age
		kept.append(sp)
	_bone_spikes = kept


func _clear_bone_spikes() -> void:
	for sp in _bone_spikes:
		var n: Node = sp["node"] as Node
		if n != null and is_instance_valid(n):
			n.queue_free()
	_bone_spikes.clear()


func _begin_aggro() -> void:
	if _aggroed:
		return
	_aggroed = true
	_set_door_locked(true)
	var room: Node = get_parent()
	if room != null and room.has_method(&"play_cinematic_moment"):
		_intro_played = bool(room.call(&"play_cinematic_moment", GrandMoments.boss_ratking(self)))
	if not _intro_played:
		var ad: Node = get_node_or_null("/root/AudioDirector")
		if ad != null:
			ad.call(&"play_psycho", &"bowed_metal_sting", -5.0)
			ad.call(&"play_sfx", &"bulkhead_slam", -5.0, 0.03)
		if room != null and room.has_method(&"show_boss_title"):
			room.call(&"show_boss_title", TITLE_CARD, 3.2)
	if room != null and room.has_method(&"show_boss_health"):
		room.call(&"show_boss_health", TITLE_CARD, health, max_health)


func _set_door_locked(locked: bool) -> void:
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


func _emit_whisper(text: String) -> void:
	var ad: Node = get_node_or_null("/root/AudioDirector")
	if ad != null:
		ad.call(&"play_voice", &"evp_rat_chitter", true)
	var room: Node = get_parent()
	if room != null and room.has_method(&"show_sorrow_whisper"):
		room.call(&"show_sorrow_whisper", text, 3.4)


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
		if _player != null and absf(_player.global_position.x - global_position.x) <= 78.0 and _player.global_position.y >= global_position.y - 122.0 and _player.global_position.y - 72.0 <= global_position.y + 4.0:
			target = _player
	if target != null and not target.is_hurt_invulnerable():
		_player = target
		_hit_cooldown = 0.9
		_player.take_heavy_hit(contact_sanity_damage, 3.0, global_position)
