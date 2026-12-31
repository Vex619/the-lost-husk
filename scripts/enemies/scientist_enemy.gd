class_name ScientistEnemy
extends CharacterBody2D
## Mutated cracked specimen-vat Scientist (zero human silhouette).
## 100 HP, 20 Light. SOLE enemy exception: poison attack deals 3s @ 5 Light/s
## via apply_poison_hit() with ZERO Heart damage and ZERO knockback.
## Strict GDScript 2.0 static typing, zero coroutines.

enum State {
	IDLE,
	POSITION,
	TELEGRAPH,
	ATTACK,
	RECOVER,
	STUNNED,
	CORPSE,
}

const COMBAT_VFX_PATH: String = "res://scripts/systems/combat_vfx.gd"
const POISON_DART_TEX_PATH: String = "res://assets/art/ch01/vfx/poison_dart_sheet.png"
const DART_BOIL_FPS: float = 8.0

@export var stats: EnemyStats = null
@export var max_health: float = 100.0
@export var move_speed: float = 115.0
@export var light_reward: float = 20.0
@export var knockback_resistance: float = 0.0
@export var poison_duration: float = 3.0
@export var aggro_range: float = 560.0
@export var attack_range: float = 360.0
@export var melee_inject_range: float = 88.0
@export var dart_speed: float = 380.0
@export var dart_lifetime: float = 1.6
@export var telegraph_duration: float = 0.45
@export var recover_duration: float = 1.05

var corpse_type: StringName = &"scientist"
var current_state: State = State.IDLE
var health: float = 100.0

var _facing: float = -1.0
var _state_timer: float = 0.0
var _stun_timer: float = 0.0
var _dead: bool = false
var _consumed: bool = false
var _player: PlayerFSM = null
var _darts: Array[Dictionary] = []
var _dart_tex: Texture2D = null
var _dart_tex_checked: bool = false
var _vfx_script: Script = null
var _vfx_checked: bool = false
var _vfx_methods: Dictionary = {}

@onready var _sprite: Sprite2D = get_node_or_null("Sprite2D") as Sprite2D
@onready var _collider: CollisionShape2D = get_node_or_null("CollisionShape2D") as CollisionShape2D
@onready var _stepper: UncannyStepper = get_node_or_null("UncannyStepper") as UncannyStepper


func _ready() -> void:
	if stats != null:
		max_health = stats.max_hp
		move_speed = stats.move_speed
		light_reward = stats.sanity_reward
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
	_update_darts(delta)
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

	_state_timer = maxf(0.0, _state_timer - delta)
	velocity += get_gravity() * delta

	match current_state:
		State.IDLE:
			_state_idle(delta)
		State.POSITION:
			_state_position()
		State.TELEGRAPH:
			_state_telegraph(delta)
		State.ATTACK:
			_state_attack(delta)
		State.RECOVER:
			_state_recover(delta)
		State.STUNNED:
			_state_stunned(delta)
		State.CORPSE:
			pass

	move_and_slide()


func _state_idle(delta: float) -> void:
	velocity.x = move_toward(velocity.x, 0.0, 900.0 * delta)
	var p: PlayerFSM = _find_player()
	if p != null and global_position.distance_to(p.global_position) <= aggro_range:
		current_state = State.POSITION


func _state_position() -> void:
	var p: PlayerFSM = _find_player()
	if p == null:
		current_state = State.IDLE
		return
	_face_player()
	var dist_x: float = absf(p.global_position.x - global_position.x)
	var dist_y: float = absf(p.global_position.y - global_position.y)
	if dist_x <= attack_range and dist_y <= 140.0:
		current_state = State.TELEGRAPH
		_state_timer = telegraph_duration
		if _stepper != null:
			_stepper.base_modulate = Color(0.86, 1.18, 0.98, 1.0)
			_stepper.set_locked_frame(2)
		return
	if _has_floor_ahead():
		velocity.x = _facing * move_speed
	else:
		velocity.x = 0.0


func _state_telegraph(delta: float) -> void:
	velocity.x = move_toward(velocity.x, 0.0, 900.0 * delta)
	if _state_timer <= 0.0:
		trigger_poison_attack_now()


func _state_attack(delta: float) -> void:
	velocity.x = move_toward(velocity.x, 0.0, 900.0 * delta)
	if _state_timer <= 0.0:
		current_state = State.RECOVER
		_state_timer = recover_duration
		if _stepper != null:
			_stepper.base_modulate = Color(0.88, 0.90, 0.88, 1.0)
			_stepper.set_locked_frame(4)


func _state_recover(delta: float) -> void:
	velocity.x = move_toward(velocity.x, 0.0, 900.0 * delta)
	if _state_timer <= 0.0:
		current_state = State.POSITION
		if _stepper != null:
			_stepper.base_modulate = Color(1.0, 1.0, 1.0, 1.0)
			_stepper.set_cycle(PackedInt32Array([0, 1]))


func _state_stunned(delta: float) -> void:
	_stun_timer -= delta
	velocity.x = move_toward(velocity.x, 0.0, 900.0 * delta)
	if _stun_timer <= 0.0:
		current_state = State.POSITION


func trigger_poison_attack_now() -> void:
	if _dead:
		return
	_face_player()
	current_state = State.ATTACK
	_state_timer = 0.28
	if _stepper != null:
		_stepper.base_modulate = Color(0.95, 1.12, 1.02, 1.0)
		_stepper.set_locked_frame(3)

	var p: PlayerFSM = _find_player()
	if p != null and absf(p.global_position.x - global_position.x) <= melee_inject_range and absf(p.global_position.y - global_position.y) <= 84.0:
		# Direct syringe injection: ZERO Heart damage, ZERO knockback!
		p.apply_poison_hit(poison_duration)
		return

	_spawn_needle_dart()


func get_active_dart_count() -> int:
	return _darts.size()


func _spawn_needle_dart() -> void:
	var room: Node = get_parent()
	if room == null:
		return
	var p: PlayerFSM = _find_player()
	var origin: Vector2 = global_position + Vector2(_facing * 38.0, -52.0)
	var dir: Vector2 = Vector2(_facing, 0.0)
	if p != null:
		var target_pos: Vector2 = p.global_position + Vector2(0.0, -38.0)
		var delta_vec: Vector2 = target_pos - origin
		if delta_vec.length_squared() > 4.0:
			dir = delta_vec.normalized()

	var dart := Node2D.new()
	dart.name = &"PoisonNeedleDart"
	dart.z_index = 2
	dart.position = origin
	dart.rotation = dir.angle()

	var dart_sprite := Sprite2D.new()
	dart_sprite.name = &"DartSprite"
	dart_sprite.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	dart_sprite.texture = _get_dart_tex()
	dart_sprite.hframes = 2
	dart_sprite.frame = 0
	dart.add_child(dart_sprite)

	room.add_child(dart)
	_darts.append({
		"node": dart,
		"sprite": dart_sprite,
		"vel": dir * dart_speed,
		"life": dart_lifetime,
		"anim_time": 0.0,
	})


func _update_darts(delta: float) -> void:
	if _darts.is_empty():
		return
	var p: PlayerFSM = _find_player()
	var space: PhysicsDirectSpaceState2D = get_world_2d().direct_space_state if get_world_2d() != null else null
	var kept: Array[Dictionary] = []
	for d in _darts:
		var node: Node2D = d["node"] as Node2D
		var life: float = float(d["life"]) - delta
		if node == null or not is_instance_valid(node) or life <= 0.0:
			if node != null and is_instance_valid(node):
				node.queue_free()
			continue
		var vel: Vector2 = d["vel"] as Vector2
		var prev_pos: Vector2 = node.global_position
		var next_pos: Vector2 = prev_pos + vel * delta
		if space != null:
			var excl: Array[RID] = [get_rid()]
			if p != null:
				excl.append(p.get_rid())
			var q := PhysicsRayQueryParameters2D.create(prev_pos, next_pos, 1, excl)
			var hit: Dictionary = space.intersect_ray(q)
			if not hit.is_empty():
				var hit_pos: Vector2 = hit.get("position", next_pos) as Vector2
				var dir_n: Vector2 = vel.normalized() if vel.length_squared() > 0.001 else Vector2.RIGHT
				_vfx_call(&"spawn_hit_sparks", [get_parent(), hit_pos, &"concrete", -dir_n, 0.7])
				node.queue_free()
				continue
		node.global_position = next_pos
		var anim_time: float = float(d.get("anim_time", 0.0)) + delta
		var dart_sprite: Sprite2D = d.get("sprite", null) as Sprite2D
		if dart_sprite != null and is_instance_valid(dart_sprite) and dart_sprite.hframes >= 2:
			dart_sprite.frame = int(floorf(anim_time * DART_BOIL_FPS)) % 2
		if p != null:
			var dx: float = absf(p.global_position.x - node.global_position.x)
			var dy: float = absf((p.global_position.y - 36.0) - node.global_position.y)
			if dx <= 26.0 and dy <= 44.0:
				# SOLE ENEMY EXCEPTION: poison Light drain only, NO Heart damage, NO knockback!
				p.apply_poison_hit(poison_duration)
				node.queue_free()
				continue
		d["life"] = life
		d["anim_time"] = anim_time
		kept.append(d)
	_darts = kept


func _clear_darts() -> void:
	for d in _darts:
		var node: Node = d["node"] as Node
		if node != null and is_instance_valid(node):
			node.queue_free()
	_darts.clear()


func take_damage(amount: float) -> void:
	if _dead or amount <= 0.0:
		return
	health -= amount
	if health <= 0.0:
		_die()
		return
	if current_state == State.IDLE:
		current_state = State.POSITION
	if _stepper != null:
		_stepper.trigger_hit_feedback(5.0, Color(1.35, 0.56, 0.56, 1.0))
	var ad: Node = get_node_or_null("/root/AudioDirector")
	if ad != null:
		ad.call(&"play_sfx", &"flesh_impact", -5.0, 0.05)


func apply_knockback(impulse: Vector2) -> void:
	if _dead:
		return
	var scale_kb: float = maxf(0.0, 1.0 - knockback_resistance)
	velocity.x = impulse.x * scale_kb
	velocity.y = minf(velocity.y, impulse.y * scale_kb)


func apply_stun(duration: float) -> void:
	if _dead or duration <= 0.0:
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


func _die() -> void:
	_dead = true
	current_state = State.CORPSE
	velocity = Vector2.ZERO
	_clear_darts()
	collision_layer = 0
	collision_mask = 1
	if _collider != null:
		_collider.set_deferred(&"disabled", false)
	if _sprite != null:
		_sprite.modulate = Color(0.68, 0.66, 0.68, 0.92)
	if _stepper != null:
		_stepper.base_modulate = Color(0.68, 0.66, 0.68, 0.92)
		_stepper.set_locked_frame(5)
	add_to_group(&"consumable_corpse")
	GameState.notify_enemy_killed(light_reward, &"scientist_enemy")
	GameState.emit_combat_impact(global_position + Vector2(0.0, -48.0), 0.030, 0.015, 0.16, 10.0, 0.06)
	AudioController.play_kill_chime()
	var ad: Node = get_node_or_null("/root/AudioDirector")
	if ad != null:
		ad.call(&"play_sfx", &"flesh_impact", -5.0, 0.05)


func _has_floor_ahead() -> bool:
	if not is_on_floor():
		return true
	if get_world_2d() == null:
		return true
	var space: PhysicsDirectSpaceState2D = get_world_2d().direct_space_state
	var origin: Vector2 = global_position + Vector2(_facing * 32.0, -12.0)
	var excl: Array[RID] = [get_rid()]
	var q := PhysicsRayQueryParameters2D.create(origin, origin + Vector2(0.0, 48.0), 1, excl)
	return not space.intersect_ray(q).is_empty()


func _face_player() -> void:
	var p: PlayerFSM = _find_player()
	if p == null:
		return
	_facing = 1.0 if p.global_position.x >= global_position.x else -1.0
	if _sprite != null:
		_sprite.flip_h = _facing < 0.0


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


func _get_dart_tex() -> Texture2D:
	if not _dart_tex_checked:
		_dart_tex_checked = true
		if ResourceLoader.exists(POISON_DART_TEX_PATH):
			_dart_tex = load(POISON_DART_TEX_PATH) as Texture2D
	return _dart_tex


func _get_vfx_script() -> Script:
	if not _vfx_checked:
		_vfx_checked = true
		if ResourceLoader.exists(COMBAT_VFX_PATH):
			_vfx_script = load(COMBAT_VFX_PATH) as Script
			if _vfx_script != null:
				for m in _vfx_script.get_script_method_list():
					var m_name: String = String(m.get("name", ""))
					if not m_name.is_empty():
						_vfx_methods[StringName(m_name)] = true
	return _vfx_script


func _vfx_call(method_name: StringName, args: Array) -> Variant:
	var vfx: Script = _get_vfx_script()
	if vfx == null or not _vfx_methods.has(method_name):
		return null
	return vfx.callv(method_name, args)
