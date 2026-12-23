class_name RimeSkater
extends CharacterBody2D
## Icy terrain skater with barbed ice-pick forelimbs (5 frames, 128x96).
## Alternates between high-speed low-friction glide charges with pick dead-stops
## and 3-shard diverging frost spit volleys.

enum State {
	STANCE,
	GLIDE_CHARGE,
	FROST_SPIT,
	RECOVER,
	DEAD,
}

@export var stats: EnemyStats = null
@export var max_health: float = 45.0
@export var glide_speed: float = 320.0
@export var stance_duration: float = 0.65
@export var glide_duration: float = 0.78
@export var spit_duration: float = 0.55
@export var recover_duration: float = 0.80
@export var shard_speed: float = 380.0
@export var sanity_reward: float = 25.0
@export var contact_sanity_damage: float = 12.0
@export var shard_sanity_damage: float = 10.0
@export var contact_poison_duration: float = 1.5

var current_state: State = State.STANCE
var health: float = 45.0

var _direction: float = -1.0
var _state_timer: float = 0.0
var _hurt_timer: float = 0.0
var _contact_timer: float = 0.0
var _attack_cycle: int = 0
var _icicle_shards: Array[Dictionary] = []

@onready var _sprite: Sprite2D = get_node_or_null("Sprite2D") as Sprite2D
@onready var _collider: CollisionShape2D = get_node_or_null("CollisionShape2D") as CollisionShape2D
@onready var _stepper: UncannyStepper = get_node_or_null("UncannyStepper") as UncannyStepper


func _ready() -> void:
	if stats != null:
		max_health = stats.max_hp
		glide_speed = stats.move_speed
		sanity_reward = stats.sanity_reward
		recover_duration = stats.recover_time
	health = max_health
	if _sprite != null:
		_sprite.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	if _stepper != null:
		_stepper.step_fps = stats.step_fps if stats != null else 7.0
	_enter_state(State.STANCE)


func _exit_tree() -> void:
	_clear_shards()


func _physics_process(delta: float) -> void:
	_update_shards(delta)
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
		State.STANCE:
			_state_stance(delta, player)
		State.GLIDE_CHARGE:
			_state_glide_charge(delta)
		State.FROST_SPIT:
			_state_frost_spit(delta)
		State.RECOVER:
			_state_recover(delta)
		State.DEAD:
			pass

	if _sprite != null:
		_sprite.flip_h = _direction < 0.0

	move_and_slide()
	if current_state == State.GLIDE_CHARGE and is_on_wall():
		_do_pick_dead_stop()
		current_state = State.RECOVER
		_enter_state(State.RECOVER)

	_check_player_contact(player)


func trigger_frost_spit_now() -> void:
	if current_state == State.DEAD:
		return
	current_state = State.FROST_SPIT
	_enter_state(State.FROST_SPIT)


func get_active_shard_count() -> int:
	var kept: Array[Dictionary] = []
	for item: Dictionary in _icicle_shards:
		var node: Node = item["node"] as Node
		if node != null and is_instance_valid(node) and not node.is_queued_for_deletion():
			kept.append(item)
	_icicle_shards = kept
	return _icicle_shards.size()


func take_damage(amount: float) -> void:
	if current_state == State.DEAD or amount <= 0.0:
		return
	health -= amount
	if health <= 0.0:
		current_state = State.DEAD
		velocity = Vector2.ZERO
		_clear_shards()
		if _collider != null:
			_collider.set_deferred(&"disabled", true)
		GameState.notify_enemy_killed(sanity_reward, &"rime_skater")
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
		State.STANCE:
			_state_timer = stance_duration
			_face_player(_find_player())
		State.GLIDE_CHARGE:
			_state_timer = glide_duration
			_face_player(_find_player())
			velocity.x = _direction * glide_speed
		State.FROST_SPIT:
			velocity.x = 0.0
			_state_timer = spit_duration
			_face_player(_find_player())
			_spawn_frost_shards()
		State.RECOVER:
			_state_timer = recover_duration
		State.DEAD:
			velocity = Vector2.ZERO
	_apply_state_visuals(state)


func _apply_state_visuals(state: State) -> void:
	var tint := Color(1.0, 1.0, 1.0, 1.0)
	match state:
		State.STANCE:
			tint = Color(0.92, 0.98, 1.0, 1.0)
			if _stepper != null:
				_stepper.set_locked_frame(0)
		State.GLIDE_CHARGE:
			tint = Color(1.05, 1.08, 1.12, 1.0)
			if _stepper != null:
				_stepper.set_cycle(PackedInt32Array([1, 2]))
		State.FROST_SPIT:
			tint = Color(0.88, 1.14, 1.16, 1.0)
			if _stepper != null:
				_stepper.set_locked_frame(3)
		State.RECOVER:
			tint = Color(0.86, 0.92, 0.94, 1.0)
			if _stepper != null:
				_stepper.set_locked_frame(0)
		State.DEAD:
			if _stepper != null:
				_stepper.set_locked_frame(4)
	if _stepper != null:
		_stepper.base_modulate = tint
	if _sprite != null and _hurt_timer <= 0.0:
		_sprite.modulate = tint


func _state_stance(delta: float, player: Node2D) -> void:
	velocity.x = move_toward(velocity.x, 0.0, 260.0 * delta)
	_face_player(player)
	_state_timer -= delta
	if _state_timer <= 0.0:
		var pick: int = _attack_cycle % 2
		_attack_cycle += 1
		var next_state: State = State.GLIDE_CHARGE if pick == 0 else State.FROST_SPIT
		current_state = next_state
		_enter_state(next_state)


func _state_glide_charge(delta: float) -> void:
	# Low-friction slide maintaining peak speed before ice-pick dead-stop
	velocity.x = move_toward(velocity.x, _direction * glide_speed, 180.0 * delta)
	_state_timer -= delta
	if _state_timer <= 0.0:
		_do_pick_dead_stop()
		current_state = State.RECOVER
		_enter_state(State.RECOVER)


func _do_pick_dead_stop() -> void:
	velocity.x = 0.0
	var ad: Node = get_node_or_null("/root/AudioDirector")
	if ad != null:
		ad.call(&"play_sfx", &"ice_crunch_step", -6.0, 0.08)


func _state_frost_spit(delta: float) -> void:
	velocity.x = move_toward(velocity.x, 0.0, 480.0 * delta)
	_state_timer -= delta
	if _state_timer <= 0.0:
		current_state = State.RECOVER
		_enter_state(State.RECOVER)


func _state_recover(delta: float) -> void:
	velocity.x = move_toward(velocity.x, 0.0, 220.0 * delta)
	_state_timer -= delta
	if _state_timer <= 0.0:
		current_state = State.STANCE
		_enter_state(State.STANCE)


func _spawn_frost_shards() -> void:
	var room: Node = get_parent()
	if room == null:
		return
	var origin: Vector2 = global_position + Vector2(_direction * 28.0, -34.0)
	for angle_deg: float in [-14.0, 0.0, 14.0]:
		var rad: float = deg_to_rad(angle_deg)
		var dir := Vector2(_direction * cos(rad), sin(rad))
		var shard := Polygon2D.new()
		shard.name = &"IcicleShard"
		shard.z_index = 2
		shard.position = origin
		shard.rotation = dir.angle()
		shard.color = Color(0.490, 0.522, 0.482, 0.96) # #7D857B rime glint
		shard.polygon = PackedVector2Array([
			Vector2(-12.0, -3.0), Vector2(14.0, 0.0), Vector2(-12.0, 3.0),
		])
		room.add_child(shard)
		_icicle_shards.append({
			"node": shard,
			"vel": dir * shard_speed,
			"life": 1.6,
		})


func _update_shards(delta: float) -> void:
	if _icicle_shards.is_empty():
		return
	var player: PlayerFSM = _find_player() as PlayerFSM
	var kept: Array[Dictionary] = []
	for item: Dictionary in _icicle_shards:
		var node: Node2D = item["node"] as Node2D
		var life: float = float(item["life"]) - delta
		if node == null or not is_instance_valid(node) or life <= 0.0:
			if node != null and is_instance_valid(node):
				node.queue_free()
			continue
		var vel: Vector2 = item["vel"] as Vector2
		node.position += vel * delta
		var consumed: bool = false
		if player != null and not player.is_hurt_invulnerable():
			if node.global_position.distance_to(player.global_position + Vector2(0.0, -36.0)) <= 28.0:
				player.take_heavy_hit(shard_sanity_damage, contact_poison_duration, node.global_position)
				consumed = true
		if consumed:
			node.queue_free()
			continue
		item["life"] = life
		kept.append(item)
	_icicle_shards = kept


func _clear_shards() -> void:
	for item: Dictionary in _icicle_shards:
		var node: Node = item["node"] as Node
		if node != null and is_instance_valid(node):
			node.queue_free()
	_icicle_shards.clear()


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
		if absf(p.global_position.x - global_position.x) <= 50.0 and p.global_position.y >= global_position.y - 54.0 and p.global_position.y - 72.0 <= global_position.y + 4.0:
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
