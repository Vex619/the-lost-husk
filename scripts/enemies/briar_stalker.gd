class_name BriarStalker
extends CharacterBody2D
## Forest/earth root-mimic ambush predator (5 frames, 160x128).
## Waits camouflaged until approached or struck, erupts earth-root snare spikes under the player,
## then executes a fast scythe-limb rush before exposing a recovery window.

enum State {
	CAMOUFLAGE,
	ROOT_SNARE,
	SCYTHE_RUSH,
	RECOVER,
	DEAD,
}

@export var stats: EnemyStats = null
@export var max_health: float = 55.0
@export var move_speed: float = 190.0
@export var rush_speed: float = 315.0
@export var aggro_range: float = 360.0
@export var snare_state_duration: float = 0.70
@export var rush_duration: float = 0.60
@export var recover_duration: float = 0.95
@export var sanity_reward: float = 30.0
@export var contact_sanity_damage: float = 12.0
@export var snare_sanity_damage: float = 10.0
@export var snare_duration: float = 1.1
@export var snare_speed_scale: float = 0.42
@export var contact_poison_duration: float = 2.0

var current_state: State = State.CAMOUFLAGE
var health: float = 55.0

var _direction: float = -1.0
var _state_timer: float = 0.0
var _hurt_timer: float = 0.0
var _contact_timer: float = 0.0
var _attack_toggle: int = 0
var _root_snares: Array[Dictionary] = []

@onready var _sprite: Sprite2D = get_node_or_null("Sprite2D") as Sprite2D
@onready var _collider: CollisionShape2D = get_node_or_null("CollisionShape2D") as CollisionShape2D
@onready var _stepper: UncannyStepper = get_node_or_null("UncannyStepper") as UncannyStepper


func _ready() -> void:
	if stats != null:
		max_health = stats.max_hp
		move_speed = stats.move_speed
		sanity_reward = stats.sanity_reward
		recover_duration = stats.recover_time
	health = max_health
	if _sprite != null:
		_sprite.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	if _stepper != null:
		_stepper.step_fps = stats.step_fps if stats != null else 7.0
	_enter_state(State.CAMOUFLAGE)


func _exit_tree() -> void:
	_clear_root_snares()


func _physics_process(delta: float) -> void:
	_update_root_snares(delta)
	if current_state == State.DEAD:
		return

	_contact_timer = maxf(0.0, _contact_timer - delta)
	if _hurt_timer > 0.0:
		_hurt_timer = maxf(0.0, _hurt_timer - delta)
		if _hurt_timer == 0.0:
			_apply_state_visuals(current_state)

	velocity += get_gravity() * delta
	var player: Node2D = _find_player()

	match current_state:
		State.CAMOUFLAGE:
			_state_camouflage(player)
		State.ROOT_SNARE:
			_state_root_snare(delta)
		State.SCYTHE_RUSH:
			_state_scythe_rush(delta)
		State.RECOVER:
			_state_recover(delta, player)
		State.DEAD:
			pass

	if _sprite != null:
		_sprite.flip_h = _direction < 0.0

	move_and_slide()
	if current_state == State.SCYTHE_RUSH and is_on_wall():
		current_state = State.RECOVER
		_enter_state(State.RECOVER)

	if current_state != State.CAMOUFLAGE:
		_check_player_contact(player)


func trigger_snare_now() -> void:
	if current_state == State.DEAD:
		return
	current_state = State.ROOT_SNARE
	_enter_state(State.ROOT_SNARE)


func get_active_snare_count() -> int:
	var kept: Array[Dictionary] = []
	for item: Dictionary in _root_snares:
		var node: Node = item["node"] as Node
		if node != null and is_instance_valid(node) and not node.is_queued_for_deletion():
			kept.append(item)
	_root_snares = kept
	return _root_snares.size()


func take_damage(amount: float) -> void:
	if current_state == State.DEAD or amount <= 0.0:
		return
	health -= amount
	if health <= 0.0:
		current_state = State.DEAD
		velocity = Vector2.ZERO
		_clear_root_snares()
		if _collider != null:
			_collider.set_deferred(&"disabled", true)
		GameState.notify_enemy_killed(sanity_reward, &"briar_stalker")
		GameState.emit_combat_impact(global_position + Vector2(0.0, -32.0), 0.026, 0.012, 0.14, 8.0, 0.05)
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

	if current_state == State.CAMOUFLAGE:
		current_state = State.ROOT_SNARE
		_enter_state(State.ROOT_SNARE)

	_hurt_timer = 0.14
	var ad_hit: Node = get_node_or_null("/root/AudioDirector")
	if ad_hit != null:
		ad_hit.call(&"play_sfx", &"flesh_impact", -6.0, 0.06)
	if _stepper != null:
		_stepper.set_locked_frame(4)
		_stepper.trigger_hit_feedback(5.0, Color(1.38, 0.55, 0.55, 1.0))


func is_dissolving() -> bool:
	return _stepper != null and _stepper.is_dissolving()


func _enter_state(state: State) -> void:
	match state:
		State.CAMOUFLAGE:
			velocity.x = 0.0
			_state_timer = 0.0
		State.ROOT_SNARE:
			velocity.x = 0.0
			_state_timer = snare_state_duration
			_face_player(_find_player())
			_spawn_root_snares()
		State.SCYTHE_RUSH:
			_state_timer = rush_duration
			_face_player(_find_player())
			velocity.x = _direction * rush_speed
		State.RECOVER:
			velocity.x = 0.0
			_state_timer = recover_duration
		State.DEAD:
			velocity = Vector2.ZERO
	_apply_state_visuals(state)


func _apply_state_visuals(state: State) -> void:
	var tint := Color(1.0, 1.0, 1.0, 1.0)
	match state:
		State.CAMOUFLAGE:
			tint = Color(0.84, 0.88, 0.82, 1.0)
			if _stepper != null:
				_stepper.set_locked_frame(0)
		State.ROOT_SNARE:
			tint = Color(1.06, 1.04, 0.90, 1.0)
			if _stepper != null:
				_stepper.set_locked_frame(2)
		State.SCYTHE_RUSH:
			tint = Color(1.14, 0.92, 0.90, 1.0)
			if _stepper != null:
				_stepper.set_locked_frame(3)
		State.RECOVER:
			tint = Color(0.88, 0.90, 0.86, 1.0)
			if _stepper != null:
				_stepper.set_locked_frame(1)
		State.DEAD:
			if _stepper != null:
				_stepper.set_locked_frame(4)
	if _stepper != null:
		_stepper.base_modulate = tint
	if _sprite != null and _hurt_timer <= 0.0:
		_sprite.modulate = tint


func _state_camouflage(player: Node2D) -> void:
	velocity.x = 0.0
	if player != null and global_position.distance_to(player.global_position) <= aggro_range:
		current_state = State.ROOT_SNARE
		_enter_state(State.ROOT_SNARE)


func _state_root_snare(delta: float) -> void:
	velocity.x = move_toward(velocity.x, 0.0, 750.0 * delta)
	_state_timer -= delta
	if _state_timer <= 0.0:
		current_state = State.SCYTHE_RUSH
		_enter_state(State.SCYTHE_RUSH)


func _state_scythe_rush(delta: float) -> void:
	velocity.x = _direction * rush_speed
	_state_timer -= delta
	if _state_timer <= 0.0:
		current_state = State.RECOVER
		_enter_state(State.RECOVER)


func _state_recover(delta: float, player: Node2D) -> void:
	velocity.x = move_toward(velocity.x, 0.0, 720.0 * delta)
	_state_timer -= delta
	if _state_timer <= 0.0:
		if player != null and global_position.distance_to(player.global_position) <= aggro_range * 1.35:
			var next_state: State = State.ROOT_SNARE if (_attack_toggle % 2) == 0 else State.SCYTHE_RUSH
			_attack_toggle += 1
			current_state = next_state
			_enter_state(next_state)
		else:
			current_state = State.CAMOUFLAGE
			_enter_state(State.CAMOUFLAGE)


func _spawn_root_snares() -> void:
	var room: Node = get_parent()
	if room == null:
		return
	var player: Node2D = _find_player()
	var base_x: float = player.global_position.x if player != null else global_position.x + _direction * 140.0
	for off: float in [-38.0, 0.0, 38.0]:
		var root_node := Node2D.new()
		root_node.name = &"EarthRootSnare"
		root_node.z_index = 2
		root_node.position = Vector2(base_x + off, global_position.y)

		var mound := Polygon2D.new()
		mound.name = &"Mound"
		mound.color = Color(0.290, 0.125, 0.161, 0.88) # #4A2029 oxblood root warn
		mound.polygon = PackedVector2Array([
			Vector2(-16.0, -5.0), Vector2(16.0, -5.0), Vector2(18.0, 0.0), Vector2(-18.0, 0.0),
		])
		root_node.add_child(mound)

		var spike := Polygon2D.new()
		spike.name = &"Spike"
		spike.visible = false
		spike.color = Color(0.302, 0.278, 0.188, 0.96) # #4D4730 gnarled root chitin
		spike.polygon = PackedVector2Array([
			Vector2(-11.0, 0.0), Vector2(-4.0, -56.0), Vector2(2.0, -76.0), Vector2(11.0, 0.0),
		])
		root_node.add_child(spike)

		room.add_child(root_node)
		_root_snares.append({
			"node": root_node,
			"age": 0.0,
			"erupted": false,
			"hit": false,
		})


func _update_root_snares(delta: float) -> void:
	if _root_snares.is_empty():
		return
	var player: PlayerFSM = _find_player() as PlayerFSM
	var kept: Array[Dictionary] = []
	for item: Dictionary in _root_snares:
		var node: Node2D = item["node"] as Node2D
		var age: float = float(item["age"]) + delta
		if node == null or not is_instance_valid(node) or age >= 1.25:
			if node != null and is_instance_valid(node):
				node.queue_free()
			continue
		if age >= 0.24 and not bool(item["erupted"]):
			item["erupted"] = true
			var spike: Node2D = node.get_node_or_null("Spike") as Node2D
			if spike != null:
				spike.visible = true
		if bool(item["erupted"]) and not bool(item["hit"]) and player != null:
			var dx: float = absf(player.global_position.x - node.global_position.x)
			var dy: float = absf(player.global_position.y - node.global_position.y)
			if dx <= 28.0 and dy <= 76.0:
				item["hit"] = true
				player.apply_snare(snare_duration, snare_speed_scale)
				if not player.is_hurt_invulnerable():
					player.take_heavy_hit(snare_sanity_damage, 1.5, node.global_position)
		item["age"] = age
		kept.append(item)
	_root_snares = kept


func _clear_root_snares() -> void:
	for item: Dictionary in _root_snares:
		var node: Node = item["node"] as Node
		if node != null and is_instance_valid(node):
			node.queue_free()
	_root_snares.clear()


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
		if absf(p.global_position.x - global_position.x) <= 58.0 and p.global_position.y >= global_position.y - 76.0 and p.global_position.y - 72.0 <= global_position.y + 4.0:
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
