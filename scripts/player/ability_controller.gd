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
const COL_LIGHT: Color = Color("#38F5FF")
const COL_VERDIGRIS: Color = Color("#32423B")
const COL_BONE: Color = Color("#7D857B")

signal ability_state_changed(selected_id: StringName, cooldown_left: float)

var _player: CharacterBody2D = null
var _ring_visual: _RingVisual = null
var _cooldown_timer: float = 0.0
var _last_cast_hit_count: int = 0


class _RingVisual extends Node2D:
	var _active: bool = false
	var _timer: float = 0.0
	var _duration: float = RING_DURATION
	var _max_radius: float = STATIC_PULSE_RADIUS
	var _ability_id: StringName = &""

	func trigger(ability_id: StringName, radius: float) -> void:
		_ability_id = ability_id
		_max_radius = radius
		_timer = RING_DURATION
		_duration = RING_DURATION
		_active = true
		queue_redraw()

	func tick(delta: float) -> void:
		if not _active:
			return
		_timer = maxf(0.0, _timer - delta)
		if _timer <= 0.0:
			_active = false
		queue_redraw()

	func _draw() -> void:
		if not _active or _duration <= 0.0:
			return
		var progress: float = 1.0 - (_timer / _duration)
		var alpha: float = clampf(1.0 - progress, 0.0, 1.0)
		var cur_radius: float = maxf(12.0, _max_radius * (0.15 + 0.85 * progress))
		var center := Vector2(0.0, -36.0)
		if _ability_id == VOLATILE_RUPTURE_ID:
			var outer_col := Color(COL_VERDIGRIS.r, COL_VERDIGRIS.g, COL_VERDIGRIS.b, alpha * 0.95)
			var rim_col := Color(COL_BONE.r, COL_BONE.g, COL_BONE.b, alpha * 0.9)
			draw_arc(center, cur_radius, 0.0, TAU, 28, outer_col, 6.0)
			draw_arc(center, cur_radius - 3.0, 0.0, TAU, 24, rim_col, 2.0)
		else:
			var pulse_col := Color(COL_LIGHT.r, COL_LIGHT.g, COL_LIGHT.b, alpha * 0.95)
			var echo_col := Color(COL_LIGHT.r, COL_LIGHT.g, COL_LIGHT.b, alpha * 0.45)
			draw_arc(center, cur_radius, 0.0, TAU, 28, pulse_col, 3.0)
			if cur_radius > 28.0:
				draw_arc(center, cur_radius - 18.0, 0.0, TAU, 24, echo_col, 2.0)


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
	var room: Node = _player.get_parent()
	if room != null:
		for child in room.get_children():
			if child == _player or not (child is Node2D):
				continue
			if child.has_method(&"is_dead") and bool(child.call(&"is_dead")):
				continue
			var target: Node2D = child as Node2D
			var d_center: float = origin.distance_to(target.global_position + Vector2(0.0, -24.0))
			var d_base: float = origin.distance_to(target.global_position)
			if minf(d_center, d_base) > radius:
				continue
			if selected == STATIC_PULSE_ID:
				if target.has_method(&"apply_stun"):
					target.call(&"apply_stun", STATIC_PULSE_STUN)
					hits += 1
			elif selected == VOLATILE_RUPTURE_ID:
				if target.has_method(&"take_damage"):
					target.call(&"take_damage", VOLATILE_RUPTURE_DAMAGE)
					hits += 1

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
