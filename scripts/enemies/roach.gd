class_name RoachEnemy
extends CharacterBody2D
## Surface-crawling sewer roach pest (floors, walls, ceilings).
## Strict GDScript 2.0 static typing, zero coroutines.

enum State {
	CRAWL,
	AIRBORNE,
	STUNNED,
	CORPSE,
}

const COLLIDER_OFFSET: Vector2 = Vector2(0.0, -15.0)
const AHEAD_PROBE: float = 20.0
const SURFACE_PROBE: float = 24.0
const CONVEX_MID_OFFSET: float = 10.0
const CONVEX_BACK_OFFSET: float = 17.0
const SURFACE_HUG_SPEED: float = 48.0

@export var stats: EnemyStats = null
@export var max_health: float = 35.0
@export var crawl_speed: float = 115.0
@export var light_reward: float = 10.0
@export var knockback_resistance: float = 0.0
@export var contact_cooldown: float = 0.9
@export var initial_normal: Vector2 = Vector2.UP
@export var initial_crawl_sign: float = 1.0

var corpse_type: StringName = &"roach"
var current_state: State = State.CRAWL
var health: float = 35.0

var _surface_normal: Vector2 = Vector2.UP
var _crawl_sign: float = 1.0
var _contact_timer: float = 0.0
var _stun_timer: float = 0.0
var _corner_cooldown: float = 0.0
var _dead: bool = false
var _consumed: bool = false
var _player: PlayerFSM = null

@onready var _sprite: Sprite2D = get_node_or_null("Sprite2D") as Sprite2D
@onready var _collider: CollisionShape2D = get_node_or_null("CollisionShape2D") as CollisionShape2D
@onready var _stepper: UncannyStepper = get_node_or_null("UncannyStepper") as UncannyStepper


func _ready() -> void:
	motion_mode = CharacterBody2D.MOTION_MODE_FLOATING
	if stats != null:
		max_health = stats.max_hp
		crawl_speed = stats.move_speed
		light_reward = stats.sanity_reward
	health = max_health
	_surface_normal = _snap_cardinal(initial_normal)
	_crawl_sign = -1.0 if initial_crawl_sign < 0.0 else 1.0
	var p: Node = get_parent()
	if p != null:
		_player = p.get_node_or_null("Player") as PlayerFSM
	if _stepper != null:
		_stepper.step_fps = stats.step_fps if stats != null else 7.0
		_stepper.set_cycle(PackedInt32Array([0, 1, 2]))
	_apply_surface_orientation()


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
	_corner_cooldown = maxf(0.0, _corner_cooldown - delta)

	if current_state == State.STUNNED:
		_stun_timer -= delta
		velocity.x = move_toward(velocity.x, 0.0, 900.0 * delta)
		velocity.y += get_gravity().y * delta
		move_and_slide()
		if _stun_timer <= 0.0:
			current_state = State.CRAWL if _try_reattach() else State.AIRBORNE
		return

	if current_state == State.AIRBORNE:
		velocity.y += get_gravity().y * delta
		velocity.x = move_toward(velocity.x, 0.0, 260.0 * delta)
		move_and_slide()
		if get_slide_collision_count() > 0:
			for i in range(get_slide_collision_count()):
				var col: KinematicCollision2D = get_slide_collision(i)
				if col.get_collider() is StaticBody2D or col.get_collider() is TileMapLayer:
					_surface_normal = _snap_cardinal(col.get_normal())
					current_state = State.CRAWL
					_apply_surface_orientation()
					break
		_check_player_contact()
		return

	_process_crawl(delta)
	_check_player_contact()


func _process_crawl(delta: float) -> void:
	var tangent: Vector2 = _get_tangent()
	var excl: Array[RID] = _build_ray_exclusions()
	var space: PhysicsDirectSpaceState2D = get_world_2d().direct_space_state if get_world_2d() != null else null
	var center: Vector2 = global_position + COLLIDER_OFFSET

	# Probe ahead for concave corner (wall/ceiling climb) and behind for convex wrap
	if space != null and _corner_cooldown <= 0.0:
		var ahead_q := PhysicsRayQueryParameters2D.create(center, center + tangent * AHEAD_PROBE, 1, excl)
		var ahead_hit: Dictionary = space.intersect_ray(ahead_q)
		if not ahead_hit.is_empty():
			var hit_n: Vector2 = _snap_cardinal(ahead_hit["normal"] as Vector2)
			if hit_n != _surface_normal:
				_surface_normal = hit_n
				_corner_cooldown = 0.14
				_apply_surface_orientation()
				tangent = _get_tangent()

		var down_center_q := PhysicsRayQueryParameters2D.create(center, center - _surface_normal * SURFACE_PROBE, 1, excl)
		var down_center_hit: Dictionary = space.intersect_ray(down_center_q)
		if down_center_hit.is_empty():
			var mid_origin: Vector2 = center - tangent * CONVEX_MID_OFFSET
			var down_mid_q := PhysicsRayQueryParameters2D.create(mid_origin, mid_origin - _surface_normal * SURFACE_PROBE, 1, excl)
			var down_mid_hit: Dictionary = space.intersect_ray(down_mid_q)
			if down_mid_hit.is_empty():
				var back_origin: Vector2 = center - tangent * CONVEX_BACK_OFFSET
				var down_back_q := PhysicsRayQueryParameters2D.create(back_origin, back_origin - _surface_normal * (SURFACE_PROBE + 4.0), 1, excl)
				var down_back_hit: Dictionary = space.intersect_ray(down_back_q)
				if not down_back_hit.is_empty():
					var candidate_normal: Vector2 = _snap_cardinal(tangent)
					var rs_wrap: Vector2 = _get_room_size()
					var floor_brink_y: float = rs_wrap.y - 96.0
					if rs_wrap.y > 0.0 and ((_surface_normal == Vector2.UP and global_position.y >= floor_brink_y) or (candidate_normal == Vector2.DOWN and global_position.y >= floor_brink_y)):
						_crawl_sign *= -1.0
						global_position -= tangent * 4.0
						_corner_cooldown = 0.18
						_apply_surface_orientation()
						tangent = _get_tangent()
					else:
						# Collider has cleared the convex edge; wrap cleanly onto the adjacent face
						_surface_normal = candidate_normal
						_corner_cooldown = 0.22
						_apply_surface_orientation()
						tangent = _get_tangent()
				else:
					var rs_drop: Vector2 = _get_room_size()
					if rs_drop.y > 0.0 and _surface_normal == Vector2.UP and global_position.y >= rs_drop.y - 96.0:
						_crawl_sign *= -1.0
						global_position -= tangent * 4.0
						_corner_cooldown = 0.18
						_apply_surface_orientation()
						tangent = _get_tangent()
					else:
						current_state = State.AIRBORNE
						return

	velocity = tangent * crawl_speed - _surface_normal * SURFACE_HUG_SPEED
	move_and_slide()

	# Post-slide floor safety guard so living roaches never slip beneath the room floor slab
	var rs_guard: Vector2 = _get_room_size()
	if rs_guard.y > 0.0 and global_position.y > rs_guard.y - 72.0:
		global_position.y = rs_guard.y - 81.0
		_surface_normal = Vector2.UP
		_crawl_sign *= -1.0
		_corner_cooldown = 0.20
		current_state = State.CRAWL
		_apply_surface_orientation()
		return

	# Fallback snap if slide hit a solid surface normal (not player)
	if _corner_cooldown <= 0.0:
		for i in range(get_slide_collision_count()):
			var col: KinematicCollision2D = get_slide_collision(i)
			var body: Object = col.get_collider()
			if body is StaticBody2D or body is TileMapLayer:
				var n: Vector2 = _snap_cardinal(col.get_normal())
				if n != _surface_normal:
					if rs_guard.y > 0.0 and n == Vector2.DOWN and global_position.y >= rs_guard.y - 96.0:
						_crawl_sign *= -1.0
						_corner_cooldown = 0.18
					else:
						_surface_normal = n
						_corner_cooldown = 0.14
					_apply_surface_orientation()
					break

	_apply_surface_orientation()
	var _unused_dt: float = delta


func get_surface_normal() -> Vector2:
	return _surface_normal


func take_damage(amount: float) -> void:
	if _dead or amount <= 0.0:
		return
	health -= amount
	if health <= 0.0:
		_die()
		return
	if _stepper != null:
		_stepper.set_locked_frame(3)
		_stepper.trigger_hit_feedback(4.0, Color(1.35, 0.55, 0.55, 1.0))
	var ad: Node = get_node_or_null("/root/AudioDirector")
	if ad != null:
		ad.call(&"play_sfx", &"flesh_impact", -6.0, 0.06)


func apply_knockback(impulse: Vector2) -> void:
	if _dead:
		return
	var scale_kb: float = maxf(0.0, 1.0 - knockback_resistance)
	velocity = impulse * scale_kb
	current_state = State.AIRBORNE
	_surface_normal = Vector2.UP
	_apply_surface_orientation()


func apply_stun(duration: float) -> void:
	if _dead or duration <= 0.0:
		return
	_stun_timer = maxf(_stun_timer, duration)
	current_state = State.STUNNED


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
	motion_mode = CharacterBody2D.MOTION_MODE_GROUNDED
	velocity = Vector2(0.0, 0.0)
	collision_layer = 0
	collision_mask = 1
	if _collider != null:
		_collider.set_deferred(&"disabled", false)
	add_to_group(&"consumable_corpse")
	_surface_normal = Vector2.UP
	_apply_surface_orientation()
	if _sprite != null:
		_sprite.modulate = Color(0.68, 0.66, 0.68, 0.92)
	if _stepper != null:
		_stepper.base_modulate = Color(0.68, 0.66, 0.68, 0.92)
		_stepper.set_locked_frame(4)
	GameState.notify_enemy_killed(light_reward, &"roach")
	GameState.emit_combat_impact(global_position + Vector2(0.0, -14.0), 0.020, 0.010, 0.12, 7.0, 0.05)
	AudioController.play_kill_chime()
	var ad: Node = get_node_or_null("/root/AudioDirector")
	if ad != null:
		ad.call(&"play_sfx", &"flesh_impact", -6.0, 0.05)


func _try_reattach() -> bool:
	if get_world_2d() == null:
		return false
	var space: PhysicsDirectSpaceState2D = get_world_2d().direct_space_state
	var excl: Array[RID] = _build_ray_exclusions()
	var center: Vector2 = global_position + COLLIDER_OFFSET
	for n in [Vector2.UP, Vector2.LEFT, Vector2.RIGHT, Vector2.DOWN]:
		var q := PhysicsRayQueryParameters2D.create(center, center - n * SURFACE_PROBE, 1, excl)
		if not space.intersect_ray(q).is_empty():
			_surface_normal = n
			_apply_surface_orientation()
			return true
	return false


func _check_player_contact() -> void:
	if _contact_timer > 0.0:
		return
	var p: PlayerFSM = _find_player()
	if p == null or p.is_hurt_invulnerable():
		return
	var dist: float = global_position.distance_to(p.global_position)
	if dist <= 46.0 or (absf(p.global_position.x - global_position.x) <= 34.0 and absf(p.global_position.y - global_position.y) <= 44.0):
		p.take_heart_damage(1, global_position, 0.0, true)
		_contact_timer = contact_cooldown


func _get_tangent() -> Vector2:
	# Rotate surface normal 90 deg CCW -> RIGHT when normal is UP
	return Vector2(-_surface_normal.y, _surface_normal.x) * _crawl_sign


func _snap_cardinal(n: Vector2) -> Vector2:
	if absf(n.x) > absf(n.y):
		return Vector2.RIGHT if n.x >= 0.0 else Vector2.LEFT
	return Vector2.DOWN if n.y >= 0.0 else Vector2.UP


func _apply_surface_orientation() -> void:
	if _sprite == null:
		return
	if _surface_normal == Vector2.UP:
		_sprite.rotation = 0.0
	elif _surface_normal == Vector2.DOWN:
		_sprite.rotation = PI
	elif _surface_normal == Vector2.RIGHT:
		_sprite.rotation = PI * 0.5
	else:
		_sprite.rotation = -PI * 0.5
	_sprite.flip_h = _crawl_sign < 0.0


func _build_ray_exclusions() -> Array[RID]:
	var excl: Array[RID] = [get_rid()]
	var p: PlayerFSM = _find_player()
	if p != null:
		excl.append(p.get_rid())
	return excl


func _get_room_size() -> Vector2:
	var p: Node = get_parent()
	if p != null:
		var val: Variant = p.get(&"room_size")
		if val is Vector2:
			var rs: Vector2 = val as Vector2
			if rs.x > 0.0 and rs.y > 0.0:
				return rs
	return Vector2.ZERO


func _clamp_corpse_above_room_floor() -> void:
	var rs: Vector2 = _get_room_size()
	if rs.y > 0.0 and global_position.y > rs.y - 76.0:
		global_position.y = rs.y - 80.0
		velocity = Vector2.ZERO


func _find_player() -> PlayerFSM:
	if _player != null and is_instance_valid(_player):
		return _player
	var parent_node: Node = get_parent()
	if parent_node != null:
		_player = parent_node.get_node_or_null("Player") as PlayerFSM
	return _player
