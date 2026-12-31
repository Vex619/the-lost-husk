class_name GuardEnemy
extends CharacterBody2D
## Unified Guard (mutated empty riot carapace — zero human silhouette).
## 110 HP, 25% KB resist, 20 Light, baton strike = 1 Heart + KB + 1.2s stun,
## parryable, ledge-safe chase, delta stun decel. Supports P10 mini-boss mode.
## Strict GDScript 2.0 static typing, zero coroutines.

enum State {
	IDLE,
	CHASE,
	TELEGRAPH,
	BATON_STRIKE,
	RECOVER,
	STUNNED,
	CORPSE,
}

signal state_changed(previous_state: State, new_state: State)
signal defeated
signal weak_side_exposed(duration: float)

const TITLE_CARD: String = "WARDEN CARAPACE — LAB GUARD"
const BOSS_KEY_TOAST: String = "CONTAINMENT OVERRIDE KEY ACQUIRED -- STILL WARM."
const COMBAT_VFX_PATH: String = "res://scripts/systems/combat_vfx.gd"
const TELEGRAPH_RIM_COLOR: Color = Color("#38F5FF")

@export var stats: EnemyStats = null
@export var max_health: float = 110.0
@export var move_speed: float = 165.0
@export var knockback_resistance: float = 0.25
@export var light_reward: float = 20.0
@export var baton_stun_duration: float = 1.2
@export var aggro_range: float = 760.0
@export var attack_range: float = 104.0
@export var telegraph_duration: float = 0.50
@export var strike_duration: float = 0.30
@export var recover_duration: float = 0.72
@export var is_miniboss: bool = false
@export var exit_door: DoorTrigger = null
@export var secondary_exit_door: DoorTrigger = null

var corpse_type: StringName = &"guard"
var current_state: State = State.IDLE
var health: float = 110.0

var _facing: float = -1.0
var _state_timer: float = 0.0
var _stun_timer: float = 0.0
var _weak_side_timer: float = 0.0
var _strike_resolved: bool = false
var _aggroed: bool = false
var _dead: bool = false
var _consumed: bool = false
var _player: PlayerFSM = null
var _vfx_script: Script = null
var _vfx_checked: bool = false
var _vfx_methods: Dictionary = {}

@onready var _sprite: Sprite2D = get_node_or_null("Sprite2D") as Sprite2D
@onready var _collider: CollisionShape2D = get_node_or_null("CollisionShape2D") as CollisionShape2D
@onready var _stepper: UncannyStepper = get_node_or_null("UncannyStepper") as UncannyStepper


func _ready() -> void:
	if stats != null and not is_miniboss:
		max_health = stats.max_hp
		move_speed = stats.move_speed
		light_reward = stats.sanity_reward
	if is_miniboss and GameState.p10_miniboss_dead:
		_set_doors_locked(false)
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
	_weak_side_timer = maxf(0.0, _weak_side_timer - delta)
	velocity += get_gravity() * delta

	match current_state:
		State.IDLE:
			_state_idle(delta)
		State.CHASE:
			_state_chase()
		State.TELEGRAPH:
			_state_telegraph(delta)
		State.BATON_STRIKE:
			_state_baton_strike(delta)
		State.RECOVER:
			_state_recover(delta)
		State.STUNNED:
			_state_stunned(delta)
		State.CORPSE:
			pass

	move_and_slide()
	var parent_room: Node = get_parent()
	if parent_room != null:
		var rsz: Variant = parent_room.get(&"room_size")
		if rsz is Vector2 and (rsz as Vector2).x > 160.0:
			var max_x: float = (rsz as Vector2).x - 64.0
			if global_position.x < 64.0:
				global_position.x = 64.0
				velocity.x = maxf(velocity.x, 0.0)
			elif global_position.x > max_x:
				global_position.x = max_x
				velocity.x = minf(velocity.x, 0.0)


func transition_to(next_state: State) -> void:
	if next_state == current_state or _dead:
		return
	var prev: State = current_state
	current_state = next_state
	_enter_state(next_state)
	state_changed.emit(prev, next_state)


func _enter_state(st: State) -> void:
	if st != State.TELEGRAPH:
		if _stepper != null:
			_stepper.set_telegraph_rim(TELEGRAPH_RIM_COLOR, 0.0)
		if st != State.BATON_STRIKE:
			_clear_telegraph_glint()
	if st != State.STUNNED:
		_clear_stagger_fx()

	match st:
		State.IDLE:
			velocity.x = 0.0
			if _stepper != null:
				_stepper.base_modulate = Color(1.0, 1.0, 1.0, 1.0)
				_stepper.set_cycle(PackedInt32Array([0, 1]))
		State.CHASE:
			if _stepper != null:
				_stepper.base_modulate = Color(1.0, 1.0, 1.0, 1.0)
				_stepper.set_cycle(PackedInt32Array([0, 1]))
		State.TELEGRAPH:
			velocity.x = 0.0
			_face_player()
			_state_timer = telegraph_duration
			if _stepper != null:
				_stepper.base_modulate = Color(1.22, 0.85, 0.85, 1.0)
				_stepper.set_locked_frame(2)
				_stepper.set_telegraph_rim(TELEGRAPH_RIM_COLOR, 0.85)
			_vfx_call(&"spawn_telegraph_glint", [self, Vector2(_facing * 26.0, -76.0), true, telegraph_duration, 1.05])
			_play_ad_method(&"play_parry_glint")
		State.BATON_STRIKE:
			_strike_resolved = false
			_state_timer = strike_duration
			velocity.x = _facing * 120.0
			if _stepper != null:
				_stepper.base_modulate = Color(1.12, 0.96, 0.94, 1.0)
				_stepper.set_locked_frame(3)
			_resolve_baton_strike()
		State.RECOVER:
			velocity.x = 0.0
			_state_timer = recover_duration
			if _stepper != null:
				_stepper.base_modulate = Color(0.84, 0.86, 0.86, 1.0)
				_stepper.set_locked_frame(4)
		State.STUNNED:
			if _stepper != null:
				_stepper.base_modulate = Color(0.80, 0.90, 0.95, 1.0)
				_stepper.set_locked_frame(4)
				_stepper.set_stagger_visual(true)
			_vfx_call(&"set_stagger_halo", [self, true, Vector2(0.0, -108.0), 0.85])
		State.CORPSE:
			pass


func _state_idle(delta: float) -> void:
	velocity.x = move_toward(velocity.x, 0.0, 900.0 * delta)
	var p: PlayerFSM = _find_player()
	if p != null and global_position.distance_to(p.global_position) <= aggro_range:
		_begin_aggro()
		transition_to(State.CHASE)


func _state_chase() -> void:
	var p: PlayerFSM = _find_player()
	if p == null:
		transition_to(State.IDLE)
		return
	_face_player()
	var dist_x: float = absf(p.global_position.x - global_position.x)
	var dist_y: float = absf(p.global_position.y - global_position.y)
	if dist_x <= attack_range and dist_y <= 88.0:
		transition_to(State.TELEGRAPH)
		return
	if _has_floor_ahead():
		velocity.x = _facing * move_speed
	else:
		velocity.x = 0.0


func _state_telegraph(delta: float) -> void:
	velocity.x = move_toward(velocity.x, 0.0, 900.0 * delta)
	if _state_timer <= 0.0:
		transition_to(State.BATON_STRIKE)


func _state_baton_strike(delta: float) -> void:
	velocity.x = move_toward(velocity.x, 0.0, 600.0 * delta)
	if not _strike_resolved:
		_resolve_baton_strike()
	if _state_timer <= 0.0:
		transition_to(State.RECOVER)


func _state_recover(delta: float) -> void:
	velocity.x = move_toward(velocity.x, 0.0, 900.0 * delta)
	if _state_timer <= 0.0:
		transition_to(State.CHASE)


func _state_stunned(delta: float) -> void:
	_stun_timer -= delta
	velocity.x = move_toward(velocity.x, 0.0, 900.0 * delta)
	if _stun_timer <= 0.0:
		transition_to(State.CHASE)


func _resolve_baton_strike() -> void:
	var p: PlayerFSM = _find_player()
	if p == null or _strike_resolved:
		return
	var dx: float = (p.global_position.x - global_position.x) * _facing
	var dy: float = absf(p.global_position.y - global_position.y)
	if dx >= -20.0 and dx <= 112.0 and dy <= 80.0:
		_strike_resolved = true
		if p.is_parrying:
			p.on_parry_success(global_position)
			apply_stun(1.2)
		elif not p.is_hurt_invulnerable():
			p.take_heart_damage(1, global_position, baton_stun_duration, true)


func take_damage(amount: float) -> void:
	if _dead or amount <= 0.0:
		return
	if not _aggroed:
		_begin_aggro()
		if current_state == State.IDLE:
			transition_to(State.CHASE)
	var eff_damage: float = amount * (1.75 if _weak_side_timer > 0.0 else 1.0)
	health -= eff_damage
	if health <= 0.0:
		_die()
		return
	if is_miniboss:
		var room_hp: Node = get_parent()
		if room_hp != null and room_hp.has_method(&"show_boss_health"):
			room_hp.call(&"show_boss_health", TITLE_CARD, health, max_health)
	if _stepper != null:
		_stepper.trigger_hit_feedback(6.0, Color(1.40, 0.56, 0.56, 1.0))
	var ad: Node = get_node_or_null("/root/AudioDirector")
	if ad != null:
		ad.call(&"play_sfx", &"flesh_impact", -5.0, 0.05)


func expose_weak_side(duration: float = 3.2) -> void:
	if _dead:
		return
	_weak_side_timer = maxf(_weak_side_timer, maxf(duration, 0.2))
	apply_stun(minf(duration, 2.2))
	var ad_ws: Node = get_node_or_null("/root/AudioDirector")
	if ad_ws != null:
		if ad_ws.has_method(&"play_parry_clang"):
			ad_ws.call(&"play_parry_clang")
		elif ad_ws.has_method(&"play_sfx"):
			ad_ws.call(&"play_sfx", &"shrine_vigil_chime", -10.0, 0.04)
	weak_side_exposed.emit(_weak_side_timer)


func is_weak_side_exposed() -> bool:
	return _weak_side_timer > 0.0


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
	transition_to(State.STUNNED)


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


func _begin_aggro() -> void:
	if _aggroed:
		return
	_aggroed = true
	if is_miniboss:
		_set_doors_locked(true)
		var ad: Node = get_node_or_null("/root/AudioDirector")
		if ad != null:
			ad.call(&"play_psycho", &"bowed_metal_sting", -6.0)
			ad.call(&"play_sfx", &"bulkhead_slam", -5.0, 0.03)
		var room_aggro: Node = get_parent()
		if room_aggro != null and room_aggro.has_method(&"show_boss_health"):
			room_aggro.call(&"show_boss_health", TITLE_CARD, health, max_health)


func _die() -> void:
	var prev: State = current_state
	_dead = true
	current_state = State.CORPSE
	velocity = Vector2.ZERO
	collision_layer = 0
	collision_mask = 1
	if _collider != null:
		_collider.set_deferred(&"disabled", false)
	_clear_telegraph_glint()
	_clear_stagger_fx()
	if _sprite != null:
		_sprite.modulate = Color(0.68, 0.66, 0.68, 0.92)
	if _stepper != null:
		_stepper.clear_combat_shader()
		_stepper.base_modulate = Color(0.68, 0.66, 0.68, 0.92)
		_stepper.set_locked_frame(5)
	add_to_group(&"consumable_corpse")
	GameState.notify_enemy_killed(light_reward, &"guard_enemy")
	if is_miniboss:
		_set_doors_locked(false)
		GameState.p10_miniboss_dead = true
		GameState.has_boss_key = true
		GameState.seal_prison = true
		GameState.refill_sanity()
		var room_dead: Node = get_parent()
		if room_dead != null:
			if room_dead.has_method(&"show_toast"):
				room_dead.call(&"show_toast", BOSS_KEY_TOAST, 3.8)
			if room_dead.has_method(&"hide_boss_health"):
				room_dead.call(&"hide_boss_health")
		AudioController.play_brute_slam()
		var ad_dead: Node = get_node_or_null("/root/AudioDirector")
		if ad_dead != null:
			ad_dead.call(&"play_sfx", &"bulkhead_slam", -5.0, 0.03)
	GameState.emit_combat_impact(global_position + Vector2(0.0, -56.0), 0.040, 0.024, 0.22, 13.0, 0.08)
	AudioController.play_kill_chime()
	state_changed.emit(prev, State.CORPSE)
	defeated.emit()


func _has_floor_ahead() -> bool:
	if not is_on_floor():
		return true
	if get_world_2d() == null:
		return true
	var space: PhysicsDirectSpaceState2D = get_world_2d().direct_space_state
	var origin: Vector2 = global_position + Vector2(_facing * 36.0, -12.0)
	var excl: Array[RID] = [get_rid()]
	var q := PhysicsRayQueryParameters2D.create(origin, origin + Vector2(0.0, 48.0), 1, excl)
	return not space.intersect_ray(q).is_empty()


func _set_doors_locked(locked: bool) -> void:
	if exit_door != null:
		exit_door.set_temporarily_locked(locked)
	if secondary_exit_door != null:
		secondary_exit_door.set_temporarily_locked(locked)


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


func _clear_telegraph_glint() -> void:
	var glint: Node = get_node_or_null("TelegraphGlint")
	if glint != null:
		glint.queue_free()


func _clear_stagger_fx() -> void:
	if get_node_or_null("StaggerHalo") != null:
		_vfx_call(&"set_stagger_halo", [self, false, Vector2(0.0, -108.0), 0.85])
	if _stepper != null:
		_stepper.set_stagger_visual(false)


func _play_ad_method(method_name: StringName) -> void:
	var ad: Node = get_node_or_null("/root/AudioDirector")
	if ad != null and ad.has_method(method_name):
		ad.call(method_name)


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
