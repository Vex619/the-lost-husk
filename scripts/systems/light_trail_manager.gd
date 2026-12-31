class_name LightTrailManager
extends Node
## Fixed-size ring buffer of decaying world-space combat light trails (zero per-frame
## allocations, single-pass analytical shader upload) plus a room-scoped sound-event
## ring bus for bounded X-Dimension ecology (Phase 2).
##
## Strictly typed GDScript 2.0 with zero coroutines.

signal trail_registered(start_world: Vector2, end_world: Vector2, radius_px: float, source_kind: StringName)
signal sound_event_emitted(world_pos: Vector2, intensity: float, kind: StringName)

const MAX_TRAILS: int = 16
const MAX_SOUND_EVENTS: int = 16
const SOUND_EVENT_TTL: float = 2.0

var _trail_start: PackedVector2Array = PackedVector2Array()
var _trail_end: PackedVector2Array = PackedVector2Array()
var _trail_radius: PackedFloat32Array = PackedFloat32Array()
var _trail_intensity: PackedFloat32Array = PackedFloat32Array()
var _trail_age: PackedFloat32Array = PackedFloat32Array()
var _trail_duration: PackedFloat32Array = PackedFloat32Array()
var _trail_active: PackedByteArray = PackedByteArray()
var _trail_source: Array[StringName] = []
var _trail_cursor: int = 0
var _active_trail_count: int = 0
var _total_trails_registered: int = 0

var _gpu_seg_ab: PackedVector4Array = PackedVector4Array()
var _gpu_seg_meta: PackedVector4Array = PackedVector4Array()

var _sound_pos: PackedVector2Array = PackedVector2Array()
var _sound_intensity: PackedFloat32Array = PackedFloat32Array()
var _sound_age: PackedFloat32Array = PackedFloat32Array()
var _sound_active: PackedByteArray = PackedByteArray()
var _sound_kind: Array[StringName] = []
var _sound_cursor: int = 0
var _active_sound_count: int = 0
var _total_sound_events: int = 0


func _init() -> void:
	_trail_start.resize(MAX_TRAILS)
	_trail_end.resize(MAX_TRAILS)
	_trail_radius.resize(MAX_TRAILS)
	_trail_intensity.resize(MAX_TRAILS)
	_trail_age.resize(MAX_TRAILS)
	_trail_duration.resize(MAX_TRAILS)
	_trail_active.resize(MAX_TRAILS)
	_trail_source.resize(MAX_TRAILS)
	_gpu_seg_ab.resize(MAX_TRAILS)
	_gpu_seg_meta.resize(MAX_TRAILS)
	for i: int in range(MAX_TRAILS):
		_trail_start[i] = Vector2.ZERO
		_trail_end[i] = Vector2.ZERO
		_trail_radius[i] = 0.0
		_trail_intensity[i] = 0.0
		_trail_age[i] = 0.0
		_trail_duration[i] = 0.0
		_trail_active[i] = 0
		_trail_source[i] = &""
		_gpu_seg_ab[i] = Vector4.ZERO
		_gpu_seg_meta[i] = Vector4.ZERO

	_sound_pos.resize(MAX_SOUND_EVENTS)
	_sound_intensity.resize(MAX_SOUND_EVENTS)
	_sound_age.resize(MAX_SOUND_EVENTS)
	_sound_active.resize(MAX_SOUND_EVENTS)
	_sound_kind.resize(MAX_SOUND_EVENTS)
	for i: int in range(MAX_SOUND_EVENTS):
		_sound_pos[i] = Vector2.ZERO
		_sound_intensity[i] = 0.0
		_sound_age[i] = 0.0
		_sound_active[i] = 0
		_sound_kind[i] = &""


func _ready() -> void:
	add_to_group(&"light_trail_manager")


func _process(delta: float) -> void:
	step(delta)


static func get_for_node(node: Node) -> LightTrailManager:
	var cur: Node = node
	while cur != null:
		if cur.has_method(&"get_light_trail_manager"):
			var mgr_val: Variant = cur.call(&"get_light_trail_manager")
			if mgr_val is LightTrailManager:
				return mgr_val as LightTrailManager
		var ch: Node = cur.get_node_or_null("LightTrailManager")
		if ch is LightTrailManager:
			return ch as LightTrailManager
		cur = cur.get_parent()
	if node != null and node.is_inside_tree() and node.get_tree() != null:
		return node.get_tree().get_first_node_in_group(&"light_trail_manager") as LightTrailManager
	return null


func register_trail(
	start_world: Vector2,
	end_world: Vector2,
	radius_px: float = 64.0,
	duration_sec: float = 0.45,
	intensity: float = 0.85,
	source_kind: StringName = &"melee"
) -> int:
	var idx: int = _trail_cursor
	_trail_cursor = (_trail_cursor + 1) % MAX_TRAILS
	var was_active: bool = _trail_active[idx] != 0
	var clamped_rad: float = maxf(radius_px, 4.0)
	var clamped_dur: float = maxf(duration_sec, 0.05)
	var clamped_int: float = clampf(intensity, 0.0, 1.5)
	_trail_start[idx] = start_world
	_trail_end[idx] = end_world
	_trail_radius[idx] = clamped_rad
	_trail_duration[idx] = clamped_dur
	_trail_intensity[idx] = clamped_int
	_trail_age[idx] = 0.0
	_trail_active[idx] = 1
	_trail_source[idx] = source_kind
	if not was_active:
		_active_trail_count += 1
	_total_trails_registered += 1
	trail_registered.emit(start_world, end_world, clamped_rad, source_kind)
	return idx


func register_point_trail(
	world_pos: Vector2,
	radius_px: float = 52.0,
	duration_sec: float = 0.40,
	intensity: float = 0.80,
	source_kind: StringName = &"pebble"
) -> int:
	return register_trail(world_pos, world_pos, radius_px, duration_sec, intensity, source_kind)


func emit_sound_event(world_pos: Vector2, intensity: float, kind: StringName) -> void:
	var idx: int = _sound_cursor
	_sound_cursor = (_sound_cursor + 1) % MAX_SOUND_EVENTS
	var was_active: bool = _sound_active[idx] != 0
	var clamped_int: float = clampf(intensity, 0.0, 2.0)
	_sound_pos[idx] = world_pos
	_sound_intensity[idx] = clamped_int
	_sound_age[idx] = 0.0
	_sound_active[idx] = 1
	_sound_kind[idx] = kind
	if not was_active:
		_active_sound_count += 1
	_total_sound_events += 1
	sound_event_emitted.emit(world_pos, clamped_int, kind)


func step(delta: float) -> void:
	if delta <= 0.0:
		return

	if _active_trail_count > 0:
		var t_count: int = 0
		for i: int in range(MAX_TRAILS):
			if _trail_active[i] == 0:
				continue
			var next_age: float = _trail_age[i] + delta
			if next_age >= _trail_duration[i]:
				_trail_active[i] = 0
				_trail_age[i] = _trail_duration[i]
			else:
				_trail_age[i] = next_age
				t_count += 1
		_active_trail_count = t_count

	if _active_sound_count > 0:
		var s_count: int = 0
		for i: int in range(MAX_SOUND_EVENTS):
			if _sound_active[i] == 0:
				continue
			var next_s_age: float = _sound_age[i] + delta
			if next_s_age >= SOUND_EVENT_TTL:
				_sound_active[i] = 0
				_sound_age[i] = SOUND_EVENT_TTL
			else:
				_sound_age[i] = next_s_age
				s_count += 1
		_active_sound_count = s_count


func fill_shader_uniforms(canvas_xform: Transform2D, viewport_size: Vector2, mat: ShaderMaterial) -> int:
	if mat == null:
		return 0
	if _active_trail_count <= 0 or viewport_size.x <= 0.0 or viewport_size.y <= 0.0:
		mat.set_shader_parameter(&"trail_count", 0)
		return 0

	var cam_scale_y: float = maxf(canvas_xform.y.length(), 0.05)
	var inv_vw: float = 1.0 / viewport_size.x
	var inv_vh: float = 1.0 / viewport_size.y
	var out_idx: int = 0

	for i: int in range(MAX_TRAILS):
		if _trail_active[i] == 0:
			continue
		var dur: float = maxf(_trail_duration[i], 0.001)
		var life_t: float = 1.0 - clampf(_trail_age[i] / dur, 0.0, 1.0)
		var eff_intensity: float = _trail_intensity[i] * life_t * life_t
		if eff_intensity <= 0.001:
			continue
		var sa: Vector2 = canvas_xform * _trail_start[i]
		var sb: Vector2 = canvas_xform * _trail_end[i]
		var uv_a := Vector2(sa.x * inv_vw, sa.y * inv_vh)
		var uv_b := Vector2(sb.x * inv_vw, sb.y * inv_vh)
		var rad_uv_y: float = (_trail_radius[i] * cam_scale_y) * inv_vh
		_gpu_seg_ab[out_idx] = Vector4(uv_a.x, uv_a.y, uv_b.x, uv_b.y)
		_gpu_seg_meta[out_idx] = Vector4(rad_uv_y, eff_intensity, 0.0, 0.0)
		out_idx += 1

	for i: int in range(out_idx, MAX_TRAILS):
		_gpu_seg_ab[i] = Vector4.ZERO
		_gpu_seg_meta[i] = Vector4.ZERO

	mat.set_shader_parameter(&"trail_count", out_idx)
	mat.set_shader_parameter(&"trail_ab", _gpu_seg_ab)
	mat.set_shader_parameter(&"trail_meta", _gpu_seg_meta)
	return out_idx


func get_active_trail_count() -> int:
	return _active_trail_count


func get_total_trails_registered() -> int:
	return _total_trails_registered


func get_active_sound_count() -> int:
	return _active_sound_count


func get_total_sound_events() -> int:
	return _total_sound_events


func get_newest_active_trail() -> Dictionary:
	var best_idx: int = -1
	var best_age: float = INF
	for i: int in range(MAX_TRAILS):
		if _trail_active[i] == 0:
			continue
		if _trail_age[i] < best_age:
			best_age = _trail_age[i]
			best_idx = i
	if best_idx < 0:
		return {}
	return {
		"start": _trail_start[best_idx],
		"end": _trail_end[best_idx],
		"radius": _trail_radius[best_idx],
		"intensity": _trail_intensity[best_idx],
		"remaining": maxf(0.0, _trail_duration[best_idx] - _trail_age[best_idx]),
		"source": _trail_source[best_idx],
	}


func get_latest_sound_event(
	max_age_sec: float = SOUND_EVENT_TTL,
	origin: Vector2 = Vector2.INF,
	max_dist: float = INF
) -> Dictionary:
	var best_idx: int = -1
	var best_age: float = INF
	var check_dist: bool = origin.is_finite() and is_finite(max_dist)
	var max_dist_sq: float = max_dist * max_dist if check_dist else INF
	for i: int in range(MAX_SOUND_EVENTS):
		if _sound_active[i] == 0:
			continue
		var age: float = _sound_age[i]
		if age > max_age_sec or age >= best_age:
			continue
		if check_dist and _sound_pos[i].distance_squared_to(origin) > max_dist_sq:
			continue
		best_age = age
		best_idx = i
	if best_idx < 0:
		return {}
	return {
		"pos": _sound_pos[best_idx],
		"intensity": _sound_intensity[best_idx],
		"age": _sound_age[best_idx],
		"kind": _sound_kind[best_idx],
	}


func get_trail_illumination_at(world_pos: Vector2) -> float:
	if _active_trail_count <= 0:
		return 0.0
	var max_lit: float = 0.0
	for i: int in range(MAX_TRAILS):
		if _trail_active[i] == 0:
			continue
		var dur: float = maxf(_trail_duration[i], 0.001)
		var life_t: float = 1.0 - clampf(_trail_age[i] / dur, 0.0, 1.0)
		var eff_int: float = _trail_intensity[i] * life_t * life_t
		if eff_int <= 0.001:
			continue
		var a: Vector2 = _trail_start[i]
		var ba: Vector2 = _trail_end[i] - a
		var ba_len2: float = ba.length_squared()
		var h: float = clampf((world_pos - a).dot(ba) / ba_len2, 0.0, 1.0) if ba_len2 > 0.0001 else 0.0
		var dist: float = world_pos.distance_to(a + ba * h)
		var rad: float = maxf(_trail_radius[i], 1.0)
		if dist >= rad:
			continue
		var u: float = clampf(1.0 - (dist / rad), 0.0, 1.0)
		var falloff: float = u * u * (3.0 - 2.0 * u)
		max_lit = maxf(max_lit, falloff * eff_int)
	return clampf(max_lit, 0.0, 1.0)


func clear_all() -> void:
	for i: int in range(MAX_TRAILS):
		_trail_active[i] = 0
		_trail_age[i] = 0.0
		_trail_source[i] = &""
		_gpu_seg_ab[i] = Vector4.ZERO
		_gpu_seg_meta[i] = Vector4.ZERO
	_trail_cursor = 0
	_active_trail_count = 0
	for i: int in range(MAX_SOUND_EVENTS):
		_sound_active[i] = 0
		_sound_age[i] = 0.0
		_sound_kind[i] = &""
	_sound_cursor = 0
	_active_sound_count = 0
