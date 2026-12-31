class_name AbilityController
extends Node
## Dedicated controller for Guard (Static Pulse) and Scientist (Volatile Rupture)
## corpse-unlocked abilities.
## Strict GDScript 2.0 static typing, zero coroutines.

const STATIC_PULSE_ID: StringName = &"static_pulse"
const STATIC_PULSE_COST: float = 20.0
const STATIC_PULSE_COOLDOWN: float = 2.0
const STATIC_PULSE_STUN: float = 1.8
const STATIC_PULSE_RADIUS: float = 220.0

const VOLATILE_RUPTURE_ID: StringName = &"volatile_rupture"
const VOLATILE_RUPTURE_COST: float = 25.0
const VOLATILE_RUPTURE_COOLDOWN: float = 3.0
const VOLATILE_RUPTURE_DAMAGE: float = 50.0
const VOLATILE_RUPTURE_RADIUS: float = 240.0

const RING_DURATION: float = 0.34
const RING_STEP_FPS: float = 12.0
const RING_PIXEL_STEP: float = 3.0
const RING_BOLT_COUNT: int = 6
const MAX_CHAIN_TARGETS: int = 6
const PIXEL_LIGHTNING := preload("res://scripts/environment/pixel_lightning.gd")
const COL_LIGHT: Color = Color("#38F5FF")
const COL_PULSE_CORE: Color = Color("#E8F8F4")
const COL_VERDIGRIS: Color = Color("#32423B")
const COL_BONE: Color = Color("#7D857B")
const COL_RUPTURE_GLOW: Color = Color("#A63434")
const COL_RUPTURE_CORE: Color = Color("#D8E4DE")
const COL_RUPTURE_FOG: Color = Color("#B83A3A")

signal ability_state_changed(selected_id: StringName, cooldown_left: float)

var _player: CharacterBody2D = null
var _ring_visual: _RingVisual = null
var _cooldown_timer: float = 0.0
var _last_cast_hit_count: int = 0


class _BoltGroup extends RefCounted:
	var branches: Array[PackedVector2Array] = []


class _RingVisual extends Node2D:
	var _active: bool = false
	var _timer: float = 0.0
	var _elapsed: float = 0.0
	var _duration: float = RING_DURATION
	var _max_radius: float = STATIC_PULSE_RADIUS
	var _ability_id: StringName = &""
	var _step_frame: int = -1
	var _cast_seq: int = 0
	var _rng: RandomNumberGenerator = RandomNumberGenerator.new()
	var _radial_bolts: Array[_BoltGroup] = []

	func _init() -> void:
		texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST

	func trigger(ability_id: StringName, radius: float) -> void:
		_ability_id = ability_id
		_max_radius = radius
		_timer = RING_DURATION
		_elapsed = 0.0
		_duration = RING_DURATION
		_active = true
		_step_frame = 0
		_cast_seq += 1
		_rng.seed = 41007 + _cast_seq * 1009
		_rebuild_bolts(_current_radius())
		queue_redraw()

	func tick(delta: float) -> void:
		if not _active:
			return
		_timer = maxf(0.0, _timer - delta)
		_elapsed += delta
		if _timer <= 0.0:
			_active = false
			_radial_bolts.clear()
			queue_redraw()
			return
		var next_step: int = int(floorf(_elapsed * RING_STEP_FPS))
		if next_step != _step_frame:
			_step_frame = next_step
			_rebuild_bolts(_current_radius())
			queue_redraw()

	func _current_radius() -> float:
		var progress: float = clampf(1.0 - (_timer / maxf(_duration, 0.001)), 0.0, 1.0)
		return maxf(14.0, _max_radius * (0.15 + 0.85 * progress))

	func _rebuild_bolts(cur_radius: float) -> void:
		_radial_bolts.clear()
		var center := Vector2(0.0, -36.0)
		var is_rupture: bool = (_ability_id == VOLATILE_RUPTURE_ID)
		var jitter: float = 0.30 if is_rupture else 0.24
		var fork_chance: float = 0.40 if is_rupture else 0.34
		var inner_r: float = maxf(8.0, cur_radius * 0.16)
		for i in range(RING_BOLT_COUNT):
			var ang: float = float(i) * (TAU / float(RING_BOLT_COUNT)) + _rng.randf_range(-0.20, 0.20)
			var tip_r: float = cur_radius * _rng.randf_range(0.88, 1.08)
			var p0: Vector2 = center + Vector2.from_angle(ang) * inner_r
			var p1: Vector2 = center + Vector2.from_angle(ang) * tip_r
			var grp := _BoltGroup.new()
			grp.branches = PIXEL_LIGHTNING.build_fractal_bolt(p0, p1, _rng, 3, jitter, fork_chance, RING_PIXEL_STEP)
			_radial_bolts.append(grp)

	func _draw() -> void:
		if not _active or _duration <= 0.0:
			return
		var progress: float = clampf(1.0 - (_timer / _duration), 0.0, 1.0)
		var alpha: float = clampf(1.0 - progress, 0.0, 1.0)
		var cur_radius: float = _current_radius()
		var center := Vector2(0.0, -36.0)
		if _ability_id == VOLATILE_RUPTURE_ID:
			var outer_col := Color(COL_VERDIGRIS.r, COL_VERDIGRIS.g, COL_VERDIGRIS.b, alpha * 0.92)
			var rim_col := Color(COL_RUPTURE_GLOW.r, COL_RUPTURE_GLOW.g, COL_RUPTURE_GLOW.b, alpha * 0.95)
			var bone_col := Color(COL_BONE.r, COL_BONE.g, COL_BONE.b, alpha * 0.65)
			_draw_pixel_octagon(center, cur_radius, RING_PIXEL_STEP, 2, outer_col, false)
			_draw_pixel_octagon(center, maxf(10.0, cur_radius - RING_PIXEL_STEP), RING_PIXEL_STEP, 1, rim_col, false)
			if cur_radius > 26.0:
				_draw_pixel_octagon(center, cur_radius - 15.0, RING_PIXEL_STEP, 1, bone_col, true)
			for grp: _BoltGroup in _radial_bolts:
				PIXEL_LIGHTNING.draw_pixel_bolt(self, grp.branches, COL_RUPTURE_CORE, COL_RUPTURE_GLOW, alpha, RING_PIXEL_STEP)
		else:
			var aura_col := Color(COL_LIGHT.r, COL_LIGHT.g, COL_LIGHT.b, alpha * 0.32)
			var pulse_col := Color(COL_LIGHT.r, COL_LIGHT.g, COL_LIGHT.b, alpha * 0.96)
			var echo_col := Color(COL_LIGHT.r, COL_LIGHT.g, COL_LIGHT.b, alpha * 0.48)
			_draw_pixel_octagon(center, cur_radius + RING_PIXEL_STEP, RING_PIXEL_STEP, 1, aura_col, true)
			_draw_pixel_octagon(center, cur_radius, RING_PIXEL_STEP, 1, pulse_col, false)
			if cur_radius > 28.0:
				_draw_pixel_octagon(center, cur_radius - 18.0, RING_PIXEL_STEP, 1, echo_col, true)
			for grp: _BoltGroup in _radial_bolts:
				PIXEL_LIGHTNING.draw_pixel_bolt(self, grp.branches, COL_PULSE_CORE, COL_LIGHT, alpha, RING_PIXEL_STEP)

	func _draw_pixel_octagon(
		center: Vector2,
		radius: float,
		step: float,
		thickness_cells: int,
		col: Color,
		checker: bool
	) -> void:
		var c_gx: int = roundi(center.x / step)
		var c_gy: int = roundi(center.y / step)
		var r_cells: int = maxi(2, roundi(radius / step))
		var a_cells: int = maxi(1, roundi(float(r_cells) * 0.92388))
		var b_cells: int = maxi(1, roundi(float(r_cells) * 0.38268))
		var verts: Array[Vector2i] = [
			Vector2i(c_gx - b_cells, c_gy - a_cells),
			Vector2i(c_gx + b_cells, c_gy - a_cells),
			Vector2i(c_gx + a_cells, c_gy - b_cells),
			Vector2i(c_gx + a_cells, c_gy + b_cells),
			Vector2i(c_gx + b_cells, c_gy + a_cells),
			Vector2i(c_gx - b_cells, c_gy + a_cells),
			Vector2i(c_gx - a_cells, c_gy + b_cells),
			Vector2i(c_gx - a_cells, c_gy - b_cells),
		]
		for i in range(8):
			var p0: Vector2i = verts[i]
			var p1: Vector2i = verts[(i + 1) % 8]
			_draw_grid_segment(p0.x, p0.y, p1.x, p1.y, step, thickness_cells, col, checker)

	func _draw_grid_segment(
		x0: int,
		y0: int,
		x1: int,
		y1: int,
		step: float,
		thickness_cells: int,
		col: Color,
		checker: bool
	) -> void:
		var thick: float = float(maxi(thickness_cells, 1)) * step
		if not checker and y0 == y1:
			var min_x: int = mini(x0, x1)
			var span_x: int = absi(x1 - x0) + 1
			draw_rect(Rect2(Vector2(float(min_x) * step, float(y0) * step), Vector2(float(span_x) * step, thick)), col)
			return
		if not checker and x0 == x1:
			var min_y: int = mini(y0, y1)
			var span_y: int = absi(y1 - y0) + 1
			draw_rect(Rect2(Vector2(float(x0) * step, float(min_y) * step), Vector2(thick, float(span_y) * step)), col)
			return
		var dx: int = absi(x1 - x0)
		var sx: int = 1 if x0 < x1 else -1
		var dy: int = -absi(y1 - y0)
		var sy: int = 1 if y0 < y1 else -1
		var err: int = dx + dy
		var cx: int = x0
		var cy: int = y0
		while true:
			if not checker or ((cx + cy) & 1) == 0:
				draw_rect(Rect2(Vector2(float(cx) * step, float(cy) * step), Vector2(thick, thick)), col)
			if cx == x1 and cy == y1:
				break
			var e2: int = err * 2
			if e2 >= dy:
				err += dy
				cx += sx
			if e2 <= dx:
				err += dx
				cy += sy


func setup(p_player: CharacterBody2D) -> void:
	_player = p_player
	if _player == null:
		return
	var existing: Node = _player.get_node_or_null("AbilityRingVisual")
	if existing is _RingVisual:
		_ring_visual = existing as _RingVisual
	else:
		_ring_visual = _RingVisual.new()
		_ring_visual.name = &"AbilityRingVisual"
		_player.add_child(_ring_visual)
	_ring_visual.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_ring_visual.z_index = 6


func step(delta: float) -> void:
	if _cooldown_timer > 0.0:
		_cooldown_timer = maxf(0.0, _cooldown_timer - delta)
		ability_state_changed.emit(get_selected_ability(), _cooldown_timer)
	if _ring_visual != null:
		_ring_visual.tick(delta)


func select_slot(slot_idx: int) -> bool:
	var target_id: StringName = &""
	match slot_idx:
		1:
			target_id = STATIC_PULSE_ID
		2:
			target_id = VOLATILE_RUPTURE_ID
		_:
			return false

	var gs: Node = get_node_or_null("/root/GameState")
	if gs == null or not gs.has_method(&"has_ability"):
		return false
	if not bool(gs.call(&"has_ability", target_id)):
		return false
	if gs.has_method(&"select_ability"):
		gs.call(&"select_ability", target_id)
	ability_state_changed.emit(target_id, _cooldown_timer)
	return true


func try_cast_selected() -> bool:
	if _player == null:
		return false
	if _player.has_method(&"is_transformed") and bool(_player.call(&"is_transformed")):
		return false
	if _player.has_method(&"is_in_grace_phase") and bool(_player.call(&"is_in_grace_phase")):
		return false
	if _cooldown_timer > 0.0:
		return false

	var gs: Node = get_node_or_null("/root/GameState")
	if gs == null or not gs.has_method(&"has_ability"):
		return false
	var sel_val: Variant = gs.get(&"selected_ability")
	if sel_val == null:
		return false
	var selected: StringName = StringName(sel_val)
	if selected == &"" or not bool(gs.call(&"has_ability", selected)):
		return false

	var cost: float = 0.0
	var cd: float = 0.0
	var radius: float = 0.0
	match selected:
		STATIC_PULSE_ID:
			cost = STATIC_PULSE_COST
			cd = STATIC_PULSE_COOLDOWN
			radius = STATIC_PULSE_RADIUS
		VOLATILE_RUPTURE_ID:
			cost = VOLATILE_RUPTURE_COST
			cd = VOLATILE_RUPTURE_COOLDOWN
			radius = VOLATILE_RUPTURE_RADIUS
		_:
			return false

	var current_sanity: float = float(_player.get(&"sanity"))
	if current_sanity < cost:
		return false

	if _player.has_method(&"set_sanity"):
		_player.call(&"set_sanity", current_sanity - cost)
	_cooldown_timer = cd

	var origin: Vector2 = _player.global_position + Vector2(0.0, -36.0)
	var hits: int = 0
	var hit_positions: PackedVector2Array = PackedVector2Array()
	var room: Node = _player.get_parent()
	if room != null:
		for child in room.get_children():
			if child == _player or not (child is Node2D):
				continue
			if child.has_method(&"is_dead") and bool(child.call(&"is_dead")):
				continue
			var target: Node2D = child as Node2D
			var target_center: Vector2 = target.global_position + Vector2(0.0, -24.0)
			var d_center: float = origin.distance_to(target_center)
			var d_base: float = origin.distance_to(target.global_position)
			if minf(d_center, d_base) > radius:
				continue
			if selected == STATIC_PULSE_ID:
				if target.has_method(&"apply_stun"):
					target.call(&"apply_stun", STATIC_PULSE_STUN)
					hits += 1
					if hit_positions.size() < MAX_CHAIN_TARGETS:
						hit_positions.append(target_center)
			elif selected == VOLATILE_RUPTURE_ID:
				if target.has_method(&"take_damage"):
					target.call(&"take_damage", VOLATILE_RUPTURE_DAMAGE)
					hits += 1
					if hit_positions.size() < MAX_CHAIN_TARGETS:
						hit_positions.append(target_center)

		if selected == STATIC_PULSE_ID:
			for hit_pos: Vector2 in hit_positions:
				CombatVfx.spawn_lightning_arc(room, origin, hit_pos, COL_LIGHT, COL_PULSE_CORE, 0.28, RING_PIXEL_STEP, 8)
			CombatVfx.pulse_room_fog_light(room, origin, 0.92, 420.0, COL_LIGHT, 7.0)
		elif selected == VOLATILE_RUPTURE_ID:
			for hit_pos: Vector2 in hit_positions:
				CombatVfx.spawn_lightning_arc(room, origin, hit_pos, COL_RUPTURE_GLOW, COL_RUPTURE_CORE, 0.30, RING_PIXEL_STEP, 8)
			CombatVfx.pulse_room_fog_light(room, origin, 0.88, 440.0, COL_RUPTURE_FOG, 6.5)

	_last_cast_hit_count = hits
	if _ring_visual != null:
		_ring_visual.trigger(selected, radius)

	var ad: Node = get_node_or_null("/root/AudioDirector")
	if ad != null and ad.has_method(&"play_sfx"):
		if selected == STATIC_PULSE_ID:
			ad.call(&"play_sfx", &"gear_tendon_snap", -8.0, 0.05, &"SFX", 1.5)
		else:
			ad.call(&"play_sfx", &"flesh_impact", -5.0, 0.08, &"SFX", 0.72)

	ability_state_changed.emit(selected, _cooldown_timer)
	return true


func get_cooldown_remaining() -> float:
	return _cooldown_timer


func get_last_cast_hit_count() -> int:
	return _last_cast_hit_count


func get_selected_ability() -> StringName:
	var gs: Node = get_node_or_null("/root/GameState")
	if gs == null:
		return &""
	var sel_val: Variant = gs.get(&"selected_ability")
	if sel_val == null:
		return &""
	return StringName(sel_val)
