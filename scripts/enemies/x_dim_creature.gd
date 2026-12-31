class_name XDimensionCreature
extends CharacterBody2D
## Base class for Core 5 X-Dimension creatures (Compendium §4-§6, §10).
## Enforces passive safe-Light boundary exclusion when Light > 0, attackability
## from inside the Light, posture/motion/audio shifts when Zero-Light triggers,
## monochrome-safe pale rims (never black-on-black), and zero-corpse dissolution.
## Strictly typed GDScript 2.0, zero coroutines.

enum XMode {
	PASSIVE,
	HOSTILE,
	STAGGERED,
	DEAD,
}

enum PassiveHabit {
	PATROL,
	SLEEP,
	FEED,
	GROOM,
}

signal mode_changed(mode: XMode)
signal cue_played(cue_id: StringName, world_pos: Vector2)

const PASSIVE_RIM_COLOR: Color = Color(0.76, 0.82, 0.80, 1.0)
const HOSTILE_RIM_COLOR: Color = Color(0.86, 0.92, 0.90, 1.0)
const HIT_FLASH_COLOR: Color = Color(1.35, 1.4, 1.38, 1.0)

@export var stats: EnemyStats = null
@export var creature_id: StringName = &"x_dim_creature"
@export var max_health: float = 65.0
@export var move_speed: float = 120.0
@export var light_reward: float = 15.0
@export var knockback_resistance: float = 0.1
@export var contact_damage_hearts: int = 1
@export var contact_cooldown: float = 0.95
@export var boundary_padding_px: float = 30.0
@export var passive_step_fps: float = 4.5
@export var hostile_step_fps: float = 9.0
@export var passive_habit: PassiveHabit = PassiveHabit.PATROL
@export var activation_cue: StringName = &"segment_rattle"

var x_mode: XMode = XMode.PASSIVE
var health: float = 65.0

var _home_pos: Vector2 = Vector2.ZERO
var _contact_timer: float = 0.0
var _stagger_timer: float = 0.0
var _dead: bool = false
var _gs_connected: bool = false
var _player_cache: PlayerFSM = null
var _xdir_cache: XDimensionDirector = null
var _ltm_cache: LightTrailManager = null
var _last_cue_played: StringName = &""
var _cue_play_count: int = 0
var _facing_sign: float = 1.0

@onready var _sprite: Sprite2D = get_node_or_null("Sprite2D") as Sprite2D
@onready var _collider: CollisionShape2D = get_node_or_null("CollisionShape2D") as CollisionShape2D
@onready var _stepper: UncannyStepper = get_node_or_null("UncannyStepper") as UncannyStepper


func _ready() -> void:
	collision_layer = 4 # Layer 3: "enemy" (prevents passive X-Dim creatures from shoving normal-world bodies)
	collision_mask = 1  # Collide with world solids only
	add_to_group(&"x_dim_creature")
	if stats != null:
		max_health = stats.max_hp
		move_speed = stats.move_speed
		light_reward = stats.sanity_reward
	health = max_health
	_home_pos = global_position
	_connect_game_state()
	_on_creature_ready()
	var gs: Node = get_node_or_null("/root/GameState")
	var start_hostile: bool = gs != null and bool(gs.get(&"x_dim_active"))
	x_mode = XMode.HOSTILE if start_hostile else XMode.PASSIVE
	_apply_mode_visuals()
	if start_hostile:
		_on_became_hostile()
	else:
		_on_became_passive()


func _exit_tree() -> void:
	if _gs_connected:
		var gs: Node = get_node_or_null("/root/GameState")
		if gs != null and gs.has_signal(&"x_dim_state_changed"):
			var cb := Callable(self, &"_on_x_dim_state_changed")
			if gs.is_connected(&"x_dim_state_changed", cb):
				gs.disconnect(&"x_dim_state_changed", cb)
		_gs_connected = false


func _on_creature_ready() -> void:
	pass


func _on_became_hostile() -> void:
	pass


func _on_became_passive() -> void:
	pass


func _on_damaged(_amount: float, _from_xdim_blast: bool) -> void:
	pass


func _on_fatal_damage(_from_xdim_blast: bool) -> void:
	_enter_death()


func _apply_mode_visuals() -> void:
	if _stepper == null:
		return
	var reduce_flash: bool = _is_reduce_flashing()
	if x_mode == XMode.HOSTILE:
		_stepper.step_fps = hostile_step_fps
		_stepper.set_stagger_visual(false)
		_stepper.set_telegraph_rim(HOSTILE_RIM_COLOR, 0.18 if reduce_flash else 0.38)
	elif x_mode == XMode.STAGGERED:
		_stepper.step_fps = passive_step_fps
		_stepper.set_stagger_visual(true)
		_stepper.set_telegraph_rim(HOSTILE_RIM_COLOR, 0.22 if reduce_flash else 0.45)
	else:
		_stepper.step_fps = passive_step_fps
		_stepper.set_stagger_visual(false)
		_stepper.set_telegraph_rim(PASSIVE_RIM_COLOR, 0.14)


func _connect_game_state() -> void:
	var gs: Node = get_node_or_null("/root/GameState")
	if gs != null and gs.has_signal(&"x_dim_state_changed"):
		var cb := Callable(self, &"_on_x_dim_state_changed")
		if not gs.is_connected(&"x_dim_state_changed", cb):
			gs.connect(&"x_dim_state_changed", cb)
			_gs_connected = true


func _on_x_dim_state_changed(active: bool) -> void:
	if _dead or x_mode == XMode.DEAD:
		return
	if active:
		if x_mode == XMode.PASSIVE:
			x_mode = XMode.HOSTILE
			_apply_mode_visuals()
			if not activation_cue.is_empty():
				_play_xdim_cue(activation_cue, -11.0, 0.96)
			mode_changed.emit(x_mode)
			_on_became_hostile()
	else:
		if x_mode == XMode.HOSTILE or x_mode == XMode.STAGGERED:
			_stagger_timer = 0.0
			x_mode = XMode.PASSIVE
			_apply_mode_visuals()
			mode_changed.emit(x_mode)
			_on_became_passive()


func _tick_common(delta: float) -> void:
	_contact_timer = maxf(0.0, _contact_timer - delta)
	if x_mode == XMode.STAGGERED and _stagger_timer > 0.0:
		_stagger_timer = maxf(0.0, _stagger_timer - delta)
		if _stagger_timer <= 0.0 and not _dead:
			var gs: Node = get_node_or_null("/root/GameState")
			var active: bool = gs != null and bool(gs.get(&"x_dim_active"))
			x_mode = XMode.HOSTILE if active else XMode.PASSIVE
			_apply_mode_visuals()
			mode_changed.emit(x_mode)


func take_damage(amount: float, from_xdim_blast: bool = false) -> void:
	if _dead or x_mode == XMode.DEAD:
		return
	var dmg: float = maxf(amount, 0.0)
	health = maxf(0.0, health - dmg)
	if _stepper != null:
		_stepper.trigger_hit_feedback(5.0, HIT_FLASH_COLOR)
	if not from_xdim_blast:
		_play_creature_sfx(&"flesh_impact", -8.0)
	_on_damaged(dmg, from_xdim_blast)
	if health <= 0.0 and not _dead:
		_on_fatal_damage(from_xdim_blast)


func apply_knockback(impulse: Vector2) -> void:
	if _dead:
		return
	var scale: float = 1.0 - clampf(knockback_resistance, 0.0, 1.0)
	velocity += impulse * scale


func apply_stun(duration: float) -> void:
	if _dead or x_mode == XMode.DEAD:
		return
	_stagger_timer = maxf(_stagger_timer, maxf(duration, 0.05))
	if x_mode != XMode.STAGGERED:
		x_mode = XMode.STAGGERED
		mode_changed.emit(x_mode)
	_apply_mode_visuals()


func _enter_death() -> void:
	if _dead:
		return
	_dead = true
	x_mode = XMode.DEAD
	velocity = Vector2.ZERO
	if _collider != null:
		_collider.set_deferred(&"disabled", true)
	var gs: Node = get_node_or_null("/root/GameState")
	if gs != null and gs.has_method(&"notify_enemy_killed"):
		gs.call(&"notify_enemy_killed", light_reward, creature_id)
	_play_creature_sfx(&"bayer_dissolve", -7.0)
	mode_changed.emit(x_mode)
	if _stepper != null:
		_stepper.start_dissolve(true)
	else:
		queue_free()


func _get_x_dim_director() -> XDimensionDirector:
	if _xdir_cache != null and is_instance_valid(_xdir_cache):
		return _xdir_cache
	var cur: Node = get_parent()
	while cur != null:
		if cur.has_method(&"get_x_dimension_director"):
			var d_val: Variant = cur.call(&"get_x_dimension_director")
			if d_val is XDimensionDirector:
				_xdir_cache = d_val as XDimensionDirector
				return _xdir_cache
		var ch: Node = cur.get_node_or_null("XDimensionDirector")
		if ch is XDimensionDirector:
			_xdir_cache = ch as XDimensionDirector
			return _xdir_cache
		cur = cur.get_parent()
	return null


func _get_light_trail_manager() -> LightTrailManager:
	if _ltm_cache != null and is_instance_valid(_ltm_cache):
		return _ltm_cache
	_ltm_cache = LightTrailManager.get_for_node(self)
	return _ltm_cache


func _find_player() -> PlayerFSM:
	if _player_cache != null and is_instance_valid(_player_cache):
		return _player_cache
	var p: Node = get_parent()
	if p != null:
		var cand: PlayerFSM = p.get_node_or_null("Player") as PlayerFSM
		if cand != null:
			_player_cache = cand
			return cand
	if is_inside_tree() and get_tree() != null:
		var grp: Node = get_tree().get_first_node_in_group(&"player")
		if grp is PlayerFSM:
			_player_cache = grp as PlayerFSM
			return _player_cache
	return null


func _get_safe_light_circle() -> Vector3:
	var gs: Node = get_node_or_null("/root/GameState")
	if gs == null or bool(gs.get(&"x_dim_active")):
		return Vector3.ZERO
	var xdir: XDimensionDirector = _get_x_dim_director()
	if xdir != null:
		var r: float = xdir.get_safe_light_radius_px()
		if r > 0.0:
			var c: Vector2 = xdir.get_safe_light_center()
			return Vector3(c.x, c.y, r)
	var pl: PlayerFSM = _find_player()
	if pl != null and pl.sanity > 0.0:
		var fallback_r: float = maxf(float(gs.get(&"light_radius_px")), 0.0)
		if fallback_r > 0.0:
			var c_fb: Vector2 = pl.global_position + Vector2(0.0, -40.0)
			return Vector3(c_fb.x, c_fb.y, fallback_r)
	return Vector3.ZERO


func _is_point_inside_safe_light(world_pos: Vector2, extra_pad: float = 0.0) -> bool:
	var safe: Vector3 = _get_safe_light_circle()
	if safe.z <= 1.0:
		return false
	var center := Vector2(safe.x, safe.y)
	var lim: float = safe.z + extra_pad
	return world_pos.distance_squared_to(center) <= lim * lim


func _enforce_safe_light_boundary(respect_vertical: bool = true) -> bool:
	if _dead or x_mode == XMode.DEAD:
		return false
	var safe: Vector3 = _get_safe_light_circle()
	if safe.z <= 1.0:
		return false
	var center := Vector2(safe.x, safe.y)
	var min_dist: float = safe.z + boundary_padding_px
	var delta_v: Vector2 = global_position - center
	var dist: float = delta_v.length()
	if dist >= min_dist:
		return false
	if not respect_vertical:
		var sx: float = 1.0 if delta_v.x >= 0.0 else -1.0
		if absf(delta_v.x) < 1.0:
			sx = 1.0 if _home_pos.x >= center.x else -1.0
		var req_dx: float = sqrt(maxf(min_dist * min_dist - delta_v.y * delta_v.y, 16.0)) + 2.0
		global_position.x = center.x + sx * req_dx
		if velocity.x * sx < 0.0:
			velocity.x = 0.0
		_facing_sign = sx
		return true
	var n: Vector2 = (delta_v / dist) if dist > 0.001 else Vector2.UP
	global_position = center + n * (min_dist + 2.0)
	var vn: float = velocity.dot(n)
	if vn < 0.0:
		velocity -= n * vn
	return true


func _check_player_contact(hit_dist_px: float = 42.0) -> void:
	if _dead or x_mode != XMode.HOSTILE or _contact_timer > 0.0:
		return
	var pl: PlayerFSM = _find_player()
	if pl == null or not is_instance_valid(pl):
		return
	if global_position.distance_squared_to(pl.global_position) <= hit_dist_px * hit_dist_px:
		_contact_timer = contact_cooldown
		if pl.has_method(&"take_heart_damage"):
			pl.call(&"take_heart_damage", contact_damage_hearts, global_position)


func _play_xdim_cue(cue_id: StringName, vol_db: float = -6.0, pitch: float = 1.0) -> void:
	var ad: Node = get_node_or_null("/root/AudioDirector")
	if ad != null:
		if ad.has_method(&"play_xdim_cue"):
			ad.call(&"play_xdim_cue", cue_id, global_position, vol_db, pitch)
		elif ad.has_method(&"play_sfx_at"):
			ad.call(&"play_sfx_at", cue_id, global_position, vol_db, 0.05, &"SFX", pitch)
	_last_cue_played = cue_id
	_cue_play_count += 1
	cue_played.emit(cue_id, global_position)


func _play_creature_sfx(key: StringName, vol_db: float = -7.0, pitch: float = 1.0) -> void:
	var ad: Node = get_node_or_null("/root/AudioDirector")
	if ad != null:
		if ad.has_method(&"play_sfx_at"):
			ad.call(&"play_sfx_at", key, global_position, vol_db, 0.05, &"SFX", pitch)
		elif ad.has_method(&"play_sfx"):
			ad.call(&"play_sfx", key, vol_db, 0.05, &"SFX", pitch)


func _is_reduce_flashing() -> bool:
	var gs: Node = get_node_or_null("/root/GameState")
	if gs == null:
		return false
	return bool(gs.get(&"reduce_flashing"))


func is_dead() -> bool:
	return _dead


func is_corpse() -> bool:
	return false


func is_dissolving() -> bool:
	return _stepper != null and _stepper.is_dissolving()


func is_hostile() -> bool:
	return x_mode == XMode.HOSTILE


func get_x_mode() -> XMode:
	return x_mode


func get_passive_habit() -> PassiveHabit:
	return passive_habit


func get_last_cue_played() -> StringName:
	return _last_cue_played


func get_cue_play_count() -> int:
	return _cue_play_count
