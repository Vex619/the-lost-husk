class_name AshWeaver
extends XDimensionCreature
## Pale tripwire weaver in X-Dimension (Compendium §3.2, P18/P19).
## Extrudes up to 2 pale tripwire threads anchored to shatterable nodes.
## Melee slashes cut threads via Area2D activate(); pebble hits shatter outer
## CharacterBody2D anchor nodes and stagger the weaver while pebbles settle.
## Moving entities crossing intact threads are snared.
## Strictly typed GDScript 2.0, zero coroutines.

const THREAD_REGROW_SEC: float = 5.5
const STAGGER_ON_ANCHOR_BREAK_SEC: float = 1.25
const SNARE_COOLDOWN_SEC: float = 1.30
const THREAD_OUTLINE_COL: Color = Color(0.05, 0.06, 0.06, 0.90)
const THREAD_PALE_COL: Color = Color(0.92, 0.96, 0.94, 0.92)
const ANCHOR_FILL_COL: Color = Color(0.76, 0.84, 0.80, 0.96)
const ANCHOR_CORE_COL: Color = Color(0.96, 0.99, 0.97, 0.98)

@export var thread_span_half_px: float = 135.0
@export var thread_y_offset: float = 46.0
@export var snare_duration: float = 1.15
@export var snare_speed_scale: float = 0.35

var _threads: Array[Dictionary] = []
var _thread_areas: Array[_ThreadCutArea] = []
var _anchor_bodies: Array[_AshAnchorNode] = []
var _snare_cooldown: float = 0.0
var _snare_count: int = 0
var _cut_count: int = 0
var _bob_phase: float = 0.0


class _ThreadCutArea extends Area2D:
	var owner_weaver: AshWeaver = null
	var thread_index: int = 0

	func activate() -> void:
		if owner_weaver != null and is_instance_valid(owner_weaver):
			owner_weaver._cut_thread_by_index(thread_index)


class _AshAnchorNode extends CharacterBody2D:
	var owner_weaver: AshWeaver = null
	var thread_index: int = 0
	var intact: bool = true

	func _init() -> void:
		motion_mode = CharacterBody2D.MOTION_MODE_FLOATING
		collision_layer = 1
		collision_mask = 0

	func take_damage(_amount: float, _from_xdim_blast: bool = false) -> void:
		if intact and owner_weaver != null and is_instance_valid(owner_weaver):
			owner_weaver._shatter_anchor_by_index(thread_index)

	func receive_pebble_hit(_damage: float, _pebble: Node = null) -> bool:
		if intact and owner_weaver != null and is_instance_valid(owner_weaver):
			owner_weaver._shatter_anchor_by_index(thread_index)
		return false


func _init() -> void:
	motion_mode = CharacterBody2D.MOTION_MODE_FLOATING
	creature_id = &"ash_weaver"
	max_health = 72.0
	move_speed = 115.0
	light_reward = 16.0
	knockback_resistance = 0.25
	activation_cue = &"stone_scrape"
	passive_habit = PassiveHabit.PATROL
	passive_step_fps = 4.0
	hostile_step_fps = 8.5


func _on_creature_ready() -> void:
	motion_mode = CharacterBody2D.MOTION_MODE_FLOATING
	_build_threads()
	if _stepper != null:
		_stepper.set_cycle(PackedInt32Array([0, 1]))
	queue_redraw()


func _build_threads() -> void:
	for a: _ThreadCutArea in _thread_areas:
		if is_instance_valid(a):
			a.queue_free()
	for b: _AshAnchorNode in _anchor_bodies:
		if is_instance_valid(b):
			b.queue_free()
	_threads.clear()
	_thread_areas.clear()
	_anchor_bodies.clear()

	for i: int in range(2):
		var side: float = -1.0 if i == 0 else 1.0
		var anchor_local := Vector2(side * thread_span_half_px, thread_y_offset)
		var entry: Dictionary = {
			"anchor_local": anchor_local,
			"cut": false,
			"anchor_intact": true,
			"regrow_timer": 0.0,
		}
		_threads.append(entry)

		var area := _ThreadCutArea.new()
		area.name = &"ThreadCutArea%d" % i
		area.owner_weaver = self
		area.thread_index = i
		area.monitoring = false
		area.monitorable = true
		var seg_shape := CollisionShape2D.new()
		var rect := RectangleShape2D.new()
		rect.size = Vector2(maxf(thread_span_half_px - 18.0, 24.0), 22.0)
		seg_shape.shape = rect
		area.position = Vector2(side * thread_span_half_px * 0.5, thread_y_offset * 0.5)
		area.rotation = anchor_local.angle()
		area.add_child(seg_shape)
		add_child(area)
		_thread_areas.append(area)

		var anchor := _AshAnchorNode.new()
		anchor.name = &"AnchorNode%d" % i
		anchor.owner_weaver = self
		anchor.thread_index = i
		anchor.position = anchor_local
		var circ_shape := CollisionShape2D.new()
		var circ := CircleShape2D.new()
		circ.radius = 18.0
		circ_shape.shape = circ
		anchor.add_child(circ_shape)
		add_child(anchor)
		_anchor_bodies.append(anchor)


func _on_became_hostile() -> void:
	if _stepper != null:
		_stepper.set_cycle(PackedInt32Array([2, 3]))
	queue_redraw()


func _on_became_passive() -> void:
	if _stepper != null:
		_stepper.set_cycle(PackedInt32Array([0, 1]))
	queue_redraw()


func receive_pebble_hit(_damage: float, _pebble: Node = null) -> bool:
	if _dead or x_mode == XMode.DEAD:
		return false
	apply_stun(0.95)
	_play_xdim_cue(&"stone_scrape", -8.0, 1.15)
	return false


func _on_fatal_damage(from_xdim_blast: bool) -> void:
	for i: int in range(_threads.size()):
		var t: Dictionary = _threads[i]
		t["cut"] = true
		t["anchor_intact"] = false
		_threads[i] = t
	for area: _ThreadCutArea in _thread_areas:
		if is_instance_valid(area):
			area.set_deferred(&"monitorable", false)
	for ab: _AshAnchorNode in _anchor_bodies:
		if is_instance_valid(ab):
			ab.intact = false
			ab.queue_free()
	queue_redraw()
	super._on_fatal_damage(from_xdim_blast)


func _physics_process(delta: float) -> void:
	if _dead or x_mode == XMode.DEAD:
		return
	_tick_common(delta)
	_snare_cooldown = maxf(0.0, _snare_cooldown - delta)
	_tick_thread_regrow(delta)

	if x_mode == XMode.STAGGERED:
		velocity = velocity.move_toward(Vector2.ZERO, 300.0 * delta)
		if _stepper != null:
			_stepper.set_locked_frame(5)
	elif x_mode == XMode.PASSIVE:
		_bob_phase += delta * 1.1
		var target_p: Vector2 = _home_pos + Vector2(0.0, sin(_bob_phase) * 10.0)
		velocity = ((target_p - global_position) * 2.2).limit_length(move_speed * 0.45)
		move_and_slide()
		_enforce_safe_light_boundary(true)
	elif x_mode == XMode.HOSTILE:
		_bob_phase += delta * 2.0
		var target_h: Vector2 = _home_pos + Vector2(sin(_bob_phase * 0.8) * 18.0, cos(_bob_phase) * 14.0)
		velocity = ((target_h - global_position) * 2.6).limit_length(move_speed * 0.72)
		move_and_slide()
		_enforce_safe_light_boundary(true)
		_check_thread_snares()
		_check_player_contact(40.0)

	_sync_thread_shapes()
	queue_redraw()


func _tick_thread_regrow(delta: float) -> void:
	for i: int in range(_threads.size()):
		var t: Dictionary = _threads[i]
		if bool(t["cut"]) and bool(t["anchor_intact"]):
			var r: float = float(t["regrow_timer"]) - delta
			if r <= 0.0:
				t["cut"] = false
				t["regrow_timer"] = 0.0
				if i < _thread_areas.size() and is_instance_valid(_thread_areas[i]):
					_thread_areas[i].set_deferred(&"monitorable", true)
				_play_xdim_cue(&"stone_scrape", -14.0, 1.25)
			else:
				t["regrow_timer"] = r
			_threads[i] = t


func _sync_thread_shapes() -> void:
	for i: int in range(_threads.size()):
		var t: Dictionary = _threads[i]
		var intact: bool = not bool(t["cut"]) and bool(t["anchor_intact"])
		var anchor_pos: Vector2 = _home_pos + (t["anchor_local"] as Vector2)
		var local_anchor: Vector2 = anchor_pos - global_position
		if i < _anchor_bodies.size() and is_instance_valid(_anchor_bodies[i]):
			_anchor_bodies[i].position = local_anchor
			_anchor_bodies[i].visible = bool(t["anchor_intact"])
		if i < _thread_areas.size() and is_instance_valid(_thread_areas[i]):
			var area: _ThreadCutArea = _thread_areas[i]
			area.position = local_anchor * 0.5
			area.rotation = local_anchor.angle()
			area.monitorable = intact


func _check_thread_snares() -> void:
	if _snare_cooldown > 0.0:
		return
	var pl: PlayerFSM = _find_player()
	if pl != null and is_instance_valid(pl):
		var pl_center: Vector2 = pl.global_position + Vector2(0.0, -30.0)
		var moving: bool = pl.velocity.length() > 25.0 or (absf(pl.global_position.x - global_position.x) <= thread_span_half_px)
		if moving and _point_crosses_any_active_thread(pl_center, 22.0):
			if pl.has_method(&"apply_snare"):
				pl.call(&"apply_snare", snare_duration, snare_speed_scale)
			_snare_count += 1
			_snare_cooldown = SNARE_COOLDOWN_SEC
			_play_xdim_cue(&"stone_scrape", -9.0, 1.38)
			if _stepper != null:
				_stepper.set_locked_frame(4)
			return

	var room: Node = get_parent()
	if room == null:
		return
	for ch: Node in room.get_children():
		if ch == self or not (ch is CharacterBody2D):
			continue
		var body := ch as CharacterBody2D
		if body == pl or not body.is_in_group(&"x_dim_creature"):
			continue
		if body.velocity.length() > 30.0 and _point_crosses_any_active_thread(body.global_position, 20.0):
			body.velocity *= 0.35
			_snare_count += 1
			_snare_cooldown = SNARE_COOLDOWN_SEC
			return


func _point_crosses_any_active_thread(world_pt: Vector2, hit_rad: float) -> bool:
	var r2: float = hit_rad * hit_rad
	for t: Dictionary in _threads:
		if bool(t["cut"]) or not bool(t["anchor_intact"]):
			continue
		var a: Vector2 = global_position
		var b: Vector2 = _home_pos + (t["anchor_local"] as Vector2)
		var closest: Vector2 = Geometry2D.get_closest_point_to_segment(world_pt, a, b)
		if world_pt.distance_squared_to(closest) <= r2:
			return true
	return false


func _cut_thread_by_index(idx: int) -> bool:
	if idx < 0 or idx >= _threads.size():
		return false
	var t: Dictionary = _threads[idx]
	if bool(t["cut"]):
		return false
	t["cut"] = true
	t["regrow_timer"] = THREAD_REGROW_SEC
	_threads[idx] = t
	_cut_count += 1
	if idx < _thread_areas.size() and is_instance_valid(_thread_areas[idx]):
		_thread_areas[idx].set_deferred(&"monitorable", false)
	_play_creature_sfx(&"flesh_impact", -10.0, 1.35)
	queue_redraw()
	return true


func _shatter_anchor_by_index(idx: int) -> bool:
	if idx < 0 or idx >= _threads.size():
		return false
	var t: Dictionary = _threads[idx]
	if not bool(t["anchor_intact"]):
		return false
	t["anchor_intact"] = false
	t["cut"] = true
	_threads[idx] = t
	_cut_count += 1
	if idx < _thread_areas.size() and is_instance_valid(_thread_areas[idx]):
		_thread_areas[idx].set_deferred(&"monitorable", false)
	if idx < _anchor_bodies.size() and is_instance_valid(_anchor_bodies[idx]):
		_anchor_bodies[idx].intact = false
		_anchor_bodies[idx].set_deferred(&"collision_layer", 0)
		_anchor_bodies[idx].visible = false
	apply_stun(STAGGER_ON_ANCHOR_BREAK_SEC)
	_play_xdim_cue(&"stone_scrape", -6.0, 0.85)
	queue_redraw()
	return true


func cut_thread_near(world_pos: Vector2, radius: float = 72.0) -> bool:
	var r2: float = radius * radius
	for i: int in range(_threads.size()):
		var t: Dictionary = _threads[i]
		if bool(t["cut"]) or not bool(t["anchor_intact"]):
			continue
		var a: Vector2 = global_position
		var b: Vector2 = _home_pos + (t["anchor_local"] as Vector2)
		if world_pos.distance_squared_to(Geometry2D.get_closest_point_to_segment(world_pos, a, b)) <= r2:
			return _cut_thread_by_index(i)
	return false


func shatter_anchor_near(world_pos: Vector2, radius: float = 64.0) -> bool:
	var r2: float = radius * radius
	for i: int in range(_threads.size()):
		var t: Dictionary = _threads[i]
		if not bool(t["anchor_intact"]):
			continue
		var b: Vector2 = _home_pos + (t["anchor_local"] as Vector2)
		if world_pos.distance_squared_to(b) <= r2:
			return _shatter_anchor_by_index(i)
	return false


func _draw() -> void:
	if _dead or x_mode == XMode.DEAD:
		return
	for t: Dictionary in _threads:
		var b_local: Vector2 = (_home_pos + (t["anchor_local"] as Vector2)) - global_position
		if bool(t["anchor_intact"]):
			if not bool(t["cut"]):
				draw_line(Vector2.ZERO, b_local, THREAD_OUTLINE_COL, 4.5)
				draw_line(Vector2.ZERO, b_local, THREAD_PALE_COL, 2.0)
			# Draw crisp diamond anchor node (convex quad)
			var quad := PackedVector2Array([
				b_local + Vector2(0.0, -10.0),
				b_local + Vector2(10.0, 0.0),
				b_local + Vector2(0.0, 10.0),
				b_local + Vector2(-10.0, 0.0),
			])
			draw_colored_polygon(quad, ANCHOR_FILL_COL)
			draw_circle(b_local, 4.0, ANCHOR_CORE_COL)
			draw_polyline(PackedVector2Array([quad[0], quad[1], quad[2], quad[3], quad[0]]), THREAD_OUTLINE_COL, 1.8)


func get_active_thread_count() -> int:
	var c: int = 0
	for t: Dictionary in _threads:
		if not bool(t["cut"]) and bool(t["anchor_intact"]):
			c += 1
	return c


func get_intact_anchor_count() -> int:
	var c: int = 0
	for t: Dictionary in _threads:
		if bool(t["anchor_intact"]):
			c += 1
	return c


func get_snare_count() -> int:
	return _snare_count


func get_cut_count() -> int:
	return _cut_count


func get_anchor_world_positions() -> PackedVector2Array:
	var out := PackedVector2Array()
	for t: Dictionary in _threads:
		if bool(t["anchor_intact"]):
			out.append(_home_pos + (t["anchor_local"] as Vector2))
	return out
