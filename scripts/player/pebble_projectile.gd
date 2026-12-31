class_name PebbleProjectile
extends Area2D
## Limited recoverable pebble projectile (outgoing throw, landed pickup, boss-returned volley).
## Strict GDScript 2.0 static typing, zero coroutines, sprite-based VFX with swept raycast.

enum PebbleState {
	FLYING_OUTGOING,
	LANDED_PICKUP,
	FLYING_RETURNED,
}

const PEBBLE_TEX_PATH: String = "res://assets/art/ch01/vfx/pebble_sheet.png"
const PEBBLE_HFRAMES: int = 4
const COMBAT_VFX_SCRIPT: Script = preload("res://scripts/systems/combat_vfx.gd")

@export var damage: float = 15.0
@export var speed: float = 760.0
@export var gravity_accel: float = 320.0
@export var pickup_arm_delay: float = 0.16
@export var max_flight_time: float = 4.0

var state: PebbleState = PebbleState.FLYING_OUTGOING
var velocity: Vector2 = Vector2.ZERO
var source_player: Node2D = null
var owner_boss: Node2D = null

var _flight_timer: float = 0.0
var _pickup_timer: float = 0.0
var _trail_timer: float = 0.0
var _prev_light_pos: Vector2 = Vector2.ZERO
var _light_trail_cd: float = 0.0
var _hit_done: bool = false
var _glint_phase: float = 0.0
var _sprite: Sprite2D = null
var _has_tex: bool = false
var _trail: TrailCanvas = null


class TrailCanvas extends Node2D:
	const MAX_SPECKS: int = 18
	const SPECK_LIFE: float = 0.18

	var _specks: Array[Dictionary] = []

	func add_speck(world_pos: Vector2, col: Color) -> void:
		if _specks.size() >= MAX_SPECKS:
			_specks.remove_at(0)
		_specks.append({
			"pos": world_pos,
			"life": SPECK_LIFE,
			"color": col,
		})
		queue_redraw()

	func tick(delta: float) -> void:
		if _specks.is_empty():
			return
		var idx: int = _specks.size() - 1
		while idx >= 0:
			var s: Dictionary = _specks[idx]
			var life: float = float(s["life"]) - delta
			if life <= 0.0:
				_specks.remove_at(idx)
			else:
				s["life"] = life
				_specks[idx] = s
			idx -= 1
		queue_redraw()

	func clear() -> void:
		if _specks.is_empty():
			return
		_specks.clear()
		queue_redraw()

	func _draw() -> void:
		for s: Dictionary in _specks:
			var life: float = float(s["life"])
			var col: Color = s["color"] as Color
			col.a = clampf(life / SPECK_LIFE, 0.0, 1.0) * 0.8
			var p: Vector2 = s["pos"] as Vector2
			draw_rect(Rect2(Vector2(roundf(p.x) - 1.0, roundf(p.y) - 1.0), Vector2(2.0, 2.0)), col)


func _ready() -> void:
	monitoring = true
	monitorable = true
	collision_mask = 1 | 4
	z_index = 4

	var shape_node := CollisionShape2D.new()
	shape_node.name = &"CollisionShape2D"
	var circ := CircleShape2D.new()
	circ.radius = 12.0
	shape_node.shape = circ
	add_child(shape_node)

	_trail = TrailCanvas.new()
	_trail.name = &"TrailCanvas"
	_trail.top_level = true
	_trail.z_index = 3
	add_child(_trail)

	_sprite = Sprite2D.new()
	_sprite.name = &"PebbleSprite"
	_sprite.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	if ResourceLoader.exists(PEBBLE_TEX_PATH):
		var tex: Texture2D = load(PEBBLE_TEX_PATH) as Texture2D
		if tex != null:
			_sprite.texture = tex
			_sprite.hframes = PEBBLE_HFRAMES
			_sprite.frame = 0
			_has_tex = true
	add_child(_sprite)

	_update_visual_frame()
	body_entered.connect(_on_body_entered)


func launch_outgoing(origin: Vector2, dir: Vector2, p_speed: float = -1.0, p_damage: float = -1.0) -> void:
	global_position = origin
	var n_dir: Vector2 = dir.normalized() if dir.length_squared() > 0.0001 else Vector2.RIGHT
	var use_speed: float = p_speed if p_speed > 0.0 else speed
	if p_damage >= 0.0:
		damage = p_damage
	state = PebbleState.FLYING_OUTGOING
	velocity = n_dir * use_speed
	_flight_timer = 0.0
	_pickup_timer = 0.0
	_trail_timer = 0.0
	_prev_light_pos = origin
	_light_trail_cd = 0.0
	_hit_done = false
	if _trail != null:
		_trail.clear()
	_update_visual_frame()
	var ltm: LightTrailManager = LightTrailManager.get_for_node(self)
	if ltm != null:
		ltm.register_trail(origin, origin + n_dir * 20.0, 56.0, 0.38, 0.78, &"pebble")
		ltm.emit_sound_event(origin, 0.45, &"pebble_throw")


func launch_returned(origin: Vector2, dir: Vector2, p_speed: float = -1.0) -> void:
	global_position = origin
	var n_dir: Vector2 = dir.normalized() if dir.length_squared() > 0.0001 else Vector2.DOWN
	var use_speed: float = p_speed if p_speed > 0.0 else speed
	state = PebbleState.FLYING_RETURNED
	velocity = n_dir * use_speed
	_flight_timer = 0.0
	_pickup_timer = 0.0
	_trail_timer = 0.0
	_prev_light_pos = origin
	_light_trail_cd = 0.0
	_hit_done = false
	if _trail != null:
		_trail.clear()
	_update_visual_frame()
	var ltm: LightTrailManager = LightTrailManager.get_for_node(self)
	if ltm != null:
		ltm.register_trail(origin, origin + n_dir * 20.0, 56.0, 0.38, 0.78, &"pebble")
		ltm.emit_sound_event(origin, 0.45, &"pebble_throw")


func settle_as_pickup() -> void:
	state = PebbleState.LANDED_PICKUP
	velocity = Vector2.ZERO
	_pickup_timer = 0.0
	_hit_done = false
	rotation = 0.0
	if _sprite != null:
		_sprite.rotation = 0.0
		_sprite.position = Vector2.ZERO
	if _trail != null:
		_trail.clear()
	_update_visual_frame()


func _physics_process(delta: float) -> void:
	if _trail != null:
		_trail.tick(delta)

	if state == PebbleState.LANDED_PICKUP:
		_pickup_timer += delta
		_glint_phase += delta * 6.0
		if _sprite != null:
			_sprite.position = Vector2(0.0, roundf(sin(_glint_phase) * 2.0))
		if _pickup_timer >= pickup_arm_delay:
			for body in get_overlapping_bodies():
				if body is PlayerFSM:
					_collect_by_player()
					return
			var room: Node = get_parent()
			if room != null:
				var pl: Node2D = room.get_node_or_null("Player") as Node2D
				if pl != null and pl is PlayerFSM:
					var center: Vector2 = pl.global_position + Vector2(0.0, -32.0)
					if global_position.distance_to(center) <= 44.0 or global_position.distance_to(pl.global_position) <= 44.0:
						_collect_by_player()
						return
		return

	_flight_timer += delta
	var prev_pos: Vector2 = global_position
	velocity.y += gravity_accel * delta
	var next_pos: Vector2 = prev_pos + velocity * delta

	var world: World2D = get_world_2d()
	if world != null and world.direct_space_state != null:
		var excl: Array[RID] = [get_rid()]
		if state == PebbleState.FLYING_OUTGOING and source_player is CollisionObject2D:
			excl.append((source_player as CollisionObject2D).get_rid())
		elif state == PebbleState.FLYING_RETURNED and owner_boss is CollisionObject2D:
			excl.append((owner_boss as CollisionObject2D).get_rid())
		var ray_q := PhysicsRayQueryParameters2D.create(prev_pos, next_pos, 1, excl)
		ray_q.collide_with_bodies = true
		ray_q.collide_with_areas = false
		var hit: Dictionary = world.direct_space_state.intersect_ray(ray_q)
		if not hit.is_empty():
			var collider: Object = hit.get("collider") as Object
			if collider is StaticBody2D or collider is TileMapLayer:
				var hit_pos: Vector2 = hit["position"] as Vector2
				var move_dir: Vector2 = velocity.normalized() if velocity.length_squared() > 0.0001 else Vector2.RIGHT
				global_position = hit_pos - move_dir * 4.0
				if get_parent() != null:
					COMBAT_VFX_SCRIPT.spawn_hit_sparks(get_parent(), hit_pos, &"concrete", -move_dir, 0.75)
				var ltm_ray: LightTrailManager = LightTrailManager.get_for_node(self)
				if ltm_ray != null:
					ltm_ray.register_trail(_prev_light_pos, hit_pos, 72.0, 0.52, 0.88, &"pebble_impact")
					ltm_ray.emit_sound_event(hit_pos, 1.0, &"pebble_impact")
				_play_sfx(&"step_stone_01", -16.0, 0.08)
				settle_as_pickup()
				return

	global_position = next_pos
	_light_trail_cd -= delta
	if _light_trail_cd <= 0.0:
		_light_trail_cd = 0.045
		var ltm_fly: LightTrailManager = LightTrailManager.get_for_node(self)
		if ltm_fly != null:
			ltm_fly.register_trail(_prev_light_pos, global_position, 56.0, 0.44, 0.78, &"pebble")
		_prev_light_pos = global_position
	_trail_timer -= delta
	if _trail != null and _trail_timer <= 0.0:
		_trail_timer = 0.025
		var speck_col: Color = Color("#A63434") if state == PebbleState.FLYING_RETURNED else Color("#7D857B")
		_trail.add_speck(prev_pos, speck_col)

	_update_visual_frame()

	if _flight_timer >= max_flight_time:
		settle_as_pickup()
		return

	for body in get_overlapping_bodies():
		if body is Node2D:
			_handle_body_hit(body as Node2D)
			if is_queued_for_deletion() or state == PebbleState.LANDED_PICKUP:
				return


func _draw() -> void:
	if _has_tex:
		return
	var col: Color = Color("#A63434") if state == PebbleState.FLYING_RETURNED else Color("#7D857B")
	draw_rect(Rect2(Vector2(-5.0, -5.0), Vector2(10.0, 10.0)), Color("#040305"))
	draw_rect(Rect2(Vector2(-4.0, -4.0), Vector2(8.0, 8.0)), col)


func _on_body_entered(body: Node2D) -> void:
	_handle_body_hit(body)


func _handle_body_hit(body: Node2D) -> void:
	if body == null:
		return
	if state == PebbleState.LANDED_PICKUP:
		if _pickup_timer >= pickup_arm_delay and body is PlayerFSM:
			_collect_by_player()
		return

	if state == PebbleState.FLYING_OUTGOING:
		if body == source_player or _hit_done:
			return
		if body.has_method(&"take_damage"):
			_hit_done = true
			if body.has_method(&"receive_pebble_hit") and bool(body.call(&"receive_pebble_hit", damage, self)):
				queue_free()
				return
			body.call(&"take_damage", damage)
			var ltm_hit: LightTrailManager = LightTrailManager.get_for_node(self)
			if ltm_hit != null:
				ltm_hit.register_trail(_prev_light_pos, global_position, 70.0, 0.50, 0.86, &"pebble_impact")
				ltm_hit.emit_sound_event(global_position, 1.0, &"pebble_impact")
			_play_sfx(&"flesh_impact", -8.0, 0.08)
			settle_as_pickup()
			return
		if body is StaticBody2D or body is TileMapLayer:
			if get_parent() != null:
				var back_dir: Vector2 = -velocity.normalized() if velocity.length_squared() > 0.0001 else Vector2.UP
				COMBAT_VFX_SCRIPT.spawn_hit_sparks(get_parent(), global_position, &"concrete", back_dir, 0.75)
			var ltm_wall: LightTrailManager = LightTrailManager.get_for_node(self)
			if ltm_wall != null:
				ltm_wall.register_trail(_prev_light_pos, global_position, 70.0, 0.50, 0.86, &"pebble_impact")
				ltm_wall.emit_sound_event(global_position, 1.0, &"pebble_impact")
			_play_sfx(&"step_stone_01", -16.0, 0.08)
			settle_as_pickup()
			return
	elif state == PebbleState.FLYING_RETURNED:
		if body == owner_boss or _hit_done:
			return
		if body is PlayerFSM:
			_hit_done = true
			var pl: PlayerFSM = body as PlayerFSM
			if pl.is_parrying:
				pl.on_parry_success(global_position)
			else:
				pl.take_heart_damage(1, global_position, 0.0, true)
			var ltm_ret: LightTrailManager = LightTrailManager.get_for_node(self)
			if ltm_ret != null:
				ltm_ret.register_trail(_prev_light_pos, global_position, 70.0, 0.50, 0.86, &"pebble_impact")
				ltm_ret.emit_sound_event(global_position, 1.0, &"pebble_impact")
			settle_as_pickup()
			return
		if body is StaticBody2D or body is TileMapLayer:
			if get_parent() != null:
				var back_dir: Vector2 = -velocity.normalized() if velocity.length_squared() > 0.0001 else Vector2.UP
				COMBAT_VFX_SCRIPT.spawn_hit_sparks(get_parent(), global_position, &"concrete", back_dir, 0.75)
			var ltm_rwall: LightTrailManager = LightTrailManager.get_for_node(self)
			if ltm_rwall != null:
				ltm_rwall.register_trail(_prev_light_pos, global_position, 70.0, 0.50, 0.86, &"pebble_impact")
				ltm_rwall.emit_sound_event(global_position, 1.0, &"pebble_impact")
			_play_sfx(&"step_stone_01", -16.0, 0.08)
			settle_as_pickup()
			return


func _collect_by_player() -> void:
	var gs: Node = get_node_or_null("/root/GameState")
	if gs != null and gs.has_method(&"add_pebbles"):
		gs.call(&"add_pebbles", 1)
	_play_sfx(&"pickup_vial_clink", -14.0, 0.06)
	queue_free()


func _update_visual_frame() -> void:
	if _sprite == null:
		queue_redraw()
		return
	if not _has_tex:
		queue_redraw()
		return
	match state:
		PebbleState.FLYING_OUTGOING:
			_sprite.frame = 0 if (int(floorf(_flight_timer * 12.0)) % 2 == 0) else 1
			_sprite.position = Vector2.ZERO
			_sprite.flip_h = velocity.x < 0.0
			_sprite.modulate = Color.WHITE
		PebbleState.LANDED_PICKUP:
			_sprite.frame = 2
			_sprite.flip_h = false
			_sprite.modulate = Color.WHITE
		PebbleState.FLYING_RETURNED:
			_sprite.frame = 3
			_sprite.position = Vector2.ZERO
			_sprite.flip_h = velocity.x < 0.0
			_sprite.modulate = Color.WHITE


func _play_sfx(key: StringName, vol_db: float, jitter: float) -> void:
	var ad: Node = get_node_or_null("/root/AudioDirector")
	if ad != null and ad.has_method(&"play_sfx"):
		ad.call(&"play_sfx", key, vol_db, jitter)
