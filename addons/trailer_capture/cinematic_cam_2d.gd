class_name CinematicCam2D
extends Camera2D

## Deterministic 2D cinematic camera rail driven strictly by integer frame index / fixed FPS.
## Never queries wall-clock time; safe for slow offline Godot Movie Maker rendering.

var _keyframes: Array[Dictionary] = []
var _default_easing: Variant = "smoothstep"
var _loop: bool = false
var _loaded: bool = false
var _clamp_to_room: bool = true
var _drift_amp: Vector2 = Vector2.ZERO
var _drift_freq: Vector2 = Vector2(0.7, 1.1)
var _room_bounds: Rect2 = Rect2()


func _ready() -> void:
	process_callback = Camera2D.CAMERA2D_PROCESS_PHYSICS
	position_smoothing_enabled = false
	rotation_smoothing_enabled = false
	ignore_rotation = false


func load_spec_file(path: String, fps: int) -> bool:
	if path.is_empty() or not FileAccess.file_exists(path):
		push_warning("[TrailerCapture][Cam2D] Spec file not found: %s" % path)
		return false
	var raw: String = FileAccess.get_file_as_string(path)
	var parsed: Variant = JSON.parse_string(raw)
	if not (parsed is Dictionary):
		push_warning("[TrailerCapture][Cam2D] Invalid JSON spec: %s" % path)
		return false
	return load_spec(parsed as Dictionary, fps)


func load_spec(spec: Dictionary, fps: int) -> bool:
	_keyframes.clear()
	_default_easing = spec.get("default_easing", "smoothstep")
	_loop = bool(spec.get("loop", false))
	_clamp_to_room = bool(spec.get("clamp_to_room", true))
	_drift_amp = _parse_vec2(spec.get("drift_amp", [0.0, 0.0]), Vector2.ZERO)
	_drift_freq = _parse_vec2(spec.get("drift_freq", [0.7, 1.1]), Vector2(0.7, 1.1))
	var safe_fps: float = maxf(1.0, float(fps))
	var raw_kfs: Variant = spec.get("keyframes", [])
	if not (raw_kfs is Array) or (raw_kfs as Array).is_empty():
		return false

	for item: Variant in (raw_kfs as Array):
		if not (item is Dictionary):
			continue
		var d: Dictionary = item as Dictionary
		var t: float = 0.0
		if d.has("time"):
			t = float(d.get("time", 0.0))
		elif d.has("frame"):
			t = float(d.get("frame", 0)) / safe_fps

		var has_pos: bool = d.has("position")
		var pos: Vector2 = _parse_vec2(d.get("position", [0.0, 0.0]), Vector2.ZERO)
		var has_target: bool = d.has("target") or d.has("look_at")
		var target_raw: Variant = d.get("target", d.get("look_at", [0.0, 0.0]))
		var target: Vector2 = _parse_vec2(target_raw, pos)
		if not has_pos and has_target:
			pos = target

		var zoom_val: Vector2 = _parse_zoom(d.get("zoom", 1.0))
		var rot_deg: float = float(d.get("rotation_deg", 0.0))
		var cam_offset: Vector2 = _parse_vec2(d.get("offset", [0.0, 0.0]), Vector2.ZERO)
		var target_weight: float = float(d.get("target_weight", 0.0 if has_pos else 1.0))
		var target_node: String = str(d.get("target_node", ""))
		var target_offset: Vector2 = _parse_vec2(d.get("target_offset", [0.0, 0.0]), Vector2.ZERO)
		var easing: Variant = d.get("easing", _default_easing)

		_keyframes.append({
			"time": t,
			"position": pos,
			"target": target,
			"has_target": has_target,
			"target_weight": clampf(target_weight, 0.0, 1.0),
			"target_node": target_node,
			"target_offset": target_offset,
			"zoom": zoom_val,
			"rotation_deg": rot_deg,
			"offset": cam_offset,
			"easing": easing,
		})

	_keyframes.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return float(a.get("time", 0.0)) < float(b.get("time", 0.0))
	)
	_loaded = not _keyframes.is_empty()
	return _loaded


func configure_default_from_active(active_cam: Camera2D, duration_s: float) -> void:
	var start_pos: Vector2 = Vector2.ZERO
	var start_zoom: Vector2 = Vector2.ONE
	var start_rot: float = 0.0
	if active_cam != null and is_instance_valid(active_cam):
		start_pos = active_cam.get_screen_center_position()
		start_zoom = active_cam.zoom
		start_rot = active_cam.rotation_degrees
	else:
		var vp: Viewport = get_viewport()
		if vp != null:
			start_pos = vp.get_visible_rect().size * 0.5

	var dur: float = maxf(0.1, duration_s)
	_keyframes = [
		{
			"time": 0.0,
			"position": start_pos,
			"target": start_pos,
			"has_target": false,
			"target_weight": 0.0,
			"target_node": "",
			"zoom": start_zoom,
			"rotation_deg": start_rot,
			"offset": Vector2.ZERO,
			"easing": "smoothstep",
		},
		{
			"time": dur,
			"position": start_pos + Vector2(36.0, 0.0),
			"target": start_pos + Vector2(36.0, 0.0),
			"has_target": false,
			"target_weight": 0.0,
			"target_node": "",
			"zoom": start_zoom * 1.08,
			"rotation_deg": start_rot,
			"offset": Vector2.ZERO,
			"easing": "smoothstep",
		},
	]
	_loop = false
	_loaded = true


func set_room_bounds(bounds: Rect2) -> void:
	_room_bounds = bounds


func activate() -> void:
	enabled = true
	make_current()
	reset_smoothing()
	reset_physics_interpolation()
	force_update_scroll()


func apply_at_frame(frame_idx: int, fps: int) -> void:
	if not _loaded or _keyframes.is_empty():
		return
	var safe_fps: float = maxf(1.0, float(fps))
	var t: float = float(maxi(0, frame_idx)) / safe_fps
	apply_at_time(t)
	if frame_idx <= 1:
		reset_smoothing()
		reset_physics_interpolation()
		force_update_scroll()


func apply_at_time(shot_time_s: float) -> void:
	if not _loaded or _keyframes.is_empty():
		return
	var count: int = _keyframes.size()
	if count == 1:
		_apply_single(_keyframes[0])
		return

	var first_t: float = float(_keyframes[0]["time"])
	var last_t: float = float(_keyframes[count - 1]["time"])
	var t: float = shot_time_s
	if _loop and last_t > first_t:
		t = first_t + fposmod(t - first_t, last_t - first_t)
	else:
		t = clampf(t, first_t, last_t)

	var idx: int = 0
	for i: int in range(count - 1):
		var t_next: float = float(_keyframes[i + 1]["time"])
		if t <= t_next or i == count - 2:
			idx = i
			break

	var kf_a: Dictionary = _keyframes[idx]
	var kf_b: Dictionary = _keyframes[idx + 1]
	var ta: float = float(kf_a["time"])
	var tb: float = float(kf_b["time"])
	var span: float = maxf(0.00001, tb - ta)
	var u: float = clampf((t - ta) / span, 0.0, 1.0)
	var w: float = _evaluate_easing(kf_b.get("easing", _default_easing), u)

	var pos_a: Vector2 = _resolve_kf_position(kf_a)
	var pos_b: Vector2 = _resolve_kf_position(kf_b)
	var raw_pos: Vector2 = pos_a.lerp(pos_b, w)
	var raw_zoom: Vector2 = (kf_a["zoom"] as Vector2).lerp(kf_b["zoom"] as Vector2, w)
	var drift := Vector2.ZERO
	if _drift_amp.length_squared() > 0.0001:
		drift = Vector2(
			sin(shot_time_s * TAU * _drift_freq.x) * _drift_amp.x,
			cos(shot_time_s * TAU * _drift_freq.y + 0.7) * _drift_amp.y
		)
	zoom = raw_zoom
	global_position = _clamp_pos_to_room(raw_pos + drift, raw_zoom)
	rotation_degrees = lerpf(float(kf_a["rotation_deg"]), float(kf_b["rotation_deg"]), w)
	offset = (kf_a["offset"] as Vector2).lerp(kf_b["offset"] as Vector2, w)
	force_update_scroll()


func _apply_single(kf: Dictionary) -> void:
	var z: Vector2 = kf["zoom"] as Vector2
	zoom = z
	global_position = _clamp_pos_to_room(_resolve_kf_position(kf), z)
	rotation_degrees = float(kf["rotation_deg"])
	offset = kf["offset"] as Vector2
	force_update_scroll()


func _clamp_pos_to_room(pos: Vector2, cam_zoom: Vector2) -> Vector2:
	if not _clamp_to_room or _room_bounds.size.x <= 1.0 or _room_bounds.size.y <= 1.0:
		return pos
	var vp: Viewport = get_viewport()
	if vp == null:
		return pos
	var view_size: Vector2 = vp.get_visible_rect().size
	if view_size.x <= 1.0 or view_size.y <= 1.0:
		return pos
	var safe_zoom := Vector2(maxf(cam_zoom.x, 0.05), maxf(cam_zoom.y, 0.05))
	var half_view: Vector2 = (view_size * 0.5) / safe_zoom
	var min_x: float = _room_bounds.position.x + half_view.x
	var max_x: float = _room_bounds.end.x - half_view.x
	var min_y: float = _room_bounds.position.y + half_view.y
	var max_y: float = _room_bounds.end.y - half_view.y
	var cx: float = (_room_bounds.position.x + _room_bounds.end.x) * 0.5 if min_x >= max_x else clampf(pos.x, min_x, max_x)
	var cy: float = (_room_bounds.position.y + _room_bounds.end.y) * 0.5 if min_y >= max_y else clampf(pos.y, min_y, max_y)
	return Vector2(cx, cy)


func _resolve_kf_position(kf: Dictionary) -> Vector2:
	var base_pos: Vector2 = kf["position"] as Vector2
	var target_node_path: String = str(kf.get("target_node", ""))
	if not target_node_path.is_empty():
		var target_node: Node = get_tree().root.get_node_or_null(target_node_path)
		if target_node == null and get_tree().current_scene != null:
			target_node = get_tree().current_scene.get_node_or_null(target_node_path)
		if target_node is Node2D:
			var t_off: Vector2 = kf.get("target_offset", Vector2.ZERO) as Vector2
			var node_pos: Vector2 = (target_node as Node2D).global_position + t_off
			var tw: float = float(kf.get("target_weight", 1.0))
			return base_pos.lerp(node_pos, tw)
	if bool(kf.get("has_target", false)):
		var tgt: Vector2 = kf["target"] as Vector2
		var tw2: float = float(kf.get("target_weight", 0.0))
		return base_pos.lerp(tgt, tw2)
	return base_pos


static func _parse_vec2(val: Variant, fallback: Vector2) -> Vector2:
	if val is Array:
		var arr: Array = val as Array
		if arr.size() >= 2:
			return Vector2(float(arr[0]), float(arr[1]))
	elif val is Dictionary:
		var d: Dictionary = val as Dictionary
		return Vector2(float(d.get("x", fallback.x)), float(d.get("y", fallback.y)))
	return fallback


static func _parse_zoom(val: Variant) -> Vector2:
	if val is float or val is int:
		var z: float = maxf(0.05, float(val))
		return Vector2(z, z)
	var v: Vector2 = _parse_vec2(val, Vector2.ONE)
	return Vector2(maxf(0.05, v.x), maxf(0.05, v.y))


static func _evaluate_easing(easing: Variant, t: float) -> float:
	var u: float = clampf(t, 0.0, 1.0)
	if easing is Array:
		var arr: Array = easing as Array
		if arr.size() >= 4:
			return _cubic_bezier_y(u, float(arr[0]), float(arr[1]), float(arr[2]), float(arr[3]))
	var mode: String = str(easing).to_lower()
	match mode:
		"linear":
			return u
		"smootherstep":
			return u * u * u * (u * (u * 6.0 - 15.0) + 10.0)
		"ease_in":
			return u * u * u
		"ease_out":
			var inv: float = 1.0 - u
			return 1.0 - inv * inv * inv
		"ease_in_out":
			return _cubic_bezier_y(u, 0.42, 0.0, 0.58, 1.0)
		_:
			return u * u * (3.0 - 2.0 * u)


static func _cubic_bezier_y(x_target: float, x1: float, y1: float, x2: float, y2: float) -> float:
	var lo: float = 0.0
	var hi: float = 1.0
	var s: float = x_target
	for _i: int in range(14):
		var inv: float = 1.0 - s
		var bx: float = 3.0 * inv * inv * s * x1 + 3.0 * inv * s * s * x2 + s * s * s
		if bx < x_target:
			lo = s
		else:
			hi = s
		s = 0.5 * (lo + hi)
	var inv_f: float = 1.0 - s
	return 3.0 * inv_f * inv_f * s * y1 + 3.0 * inv_f * s * s * y2 + s * s * s
