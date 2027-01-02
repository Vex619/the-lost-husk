class_name CinematicCam3D
extends Camera3D

## Deterministic 3D cinematic camera rail driven strictly by integer frame index / fixed FPS.
## Supports keyframed position, look-at target (static or dynamic node/group), FOV/focal length,
## roll, DOF focus via CameraAttributesPractical, and smoothstep / cubic-bezier easing.

var _keyframes: Array[Dictionary] = []
var _default_easing: Variant = "smoothstep"
var _loop: bool = false
var _loaded: bool = false
var _dof_attributes: CameraAttributesPractical = null


func load_spec_file(path: String, fps: int) -> bool:
	if path.is_empty() or not FileAccess.file_exists(path):
		push_warning("[TrailerCapture][Cam3D] Spec file not found: %s" % path)
		return false
	var raw: String = FileAccess.get_file_as_string(path)
	var parsed: Variant = JSON.parse_string(raw)
	if not (parsed is Dictionary):
		push_warning("[TrailerCapture][Cam3D] Invalid JSON spec: %s" % path)
		return false
	return load_spec(parsed as Dictionary, fps)


func load_spec(spec: Dictionary, fps: int) -> bool:
	_keyframes.clear()
	_default_easing = spec.get("default_easing", "smoothstep")
	_loop = bool(spec.get("loop", false))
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

		var pos: Vector3 = _parse_vec3(d.get("position", [0.0, 2.0, 8.0]), Vector3(0.0, 2.0, 8.0))
		var has_target: bool = d.has("target") or d.has("look_at") or d.has("target_node") or d.has("target_group")
		var target: Vector3 = _parse_vec3(d.get("target", d.get("look_at", [0.0, 1.2, 0.0])), Vector3(0.0, 1.2, 0.0))
		var target_offset: Vector3 = _parse_vec3(d.get("target_offset", [0.0, 1.2, 0.0]), Vector3(0.0, 1.2, 0.0))
		var rot_deg: Vector3 = _parse_vec3(d.get("rotation_deg", [0.0, 0.0, 0.0]), Vector3.ZERO)

		var fov_val: float = float(d.get("fov", 45.0))
		if d.has("focal_length_mm") and not d.has("fov"):
			var focal_mm: float = maxf(8.0, float(d.get("focal_length_mm", 50.0)))
			fov_val = rad_to_deg(2.0 * atan(24.0 / (2.0 * focal_mm)))
		fov_val = clampf(fov_val, 5.0, 140.0)

		var roll_deg: float = float(d.get("roll_deg", 0.0))
		var dof_enabled: bool = d.has("dof_focus_distance") or bool(d.get("dof_enabled", false))
		var dof_dist: float = maxf(0.2, float(d.get("dof_focus_distance", 10.0)))
		var dof_amount: float = clampf(float(d.get("dof_blur_amount", 0.08)), 0.0, 1.0)
		var dof_trans: float = maxf(0.1, float(d.get("dof_transition", 4.0)))

		_keyframes.append({
			"time": t,
			"position": pos,
			"has_target": has_target,
			"target": target,
			"target_node": str(d.get("target_node", "")),
			"target_group": str(d.get("target_group", "")),
			"target_offset": target_offset,
			"rotation_deg": rot_deg,
			"fov": fov_val,
			"roll_deg": roll_deg,
			"dof_enabled": dof_enabled,
			"dof_focus_distance": dof_dist,
			"dof_blur_amount": dof_amount,
			"dof_transition": dof_trans,
			"easing": d.get("easing", _default_easing),
		})

	_keyframes.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return float(a.get("time", 0.0)) < float(b.get("time", 0.0))
	)
	_loaded = not _keyframes.is_empty()
	return _loaded


func configure_default_from_active(active_cam: Camera3D, duration_s: float) -> void:
	var start_pos: Vector3 = Vector3(0.0, 2.4, 10.0)
	var start_target: Vector3 = Vector3(0.0, 1.2, 0.0)
	var start_fov: float = 45.0
	if active_cam != null and is_instance_valid(active_cam):
		start_pos = active_cam.global_position
		var fwd: Vector3 = -active_cam.global_transform.basis.z.normalized()
		start_target = start_pos + fwd * 8.0
		start_fov = active_cam.fov
		near = active_cam.near
		far = active_cam.far

	var right: Vector3 = (start_target - start_pos).cross(Vector3.UP)
	if right.length_squared() < 0.001:
		right = Vector3.RIGHT
	else:
		right = right.normalized()
	var end_pos: Vector3 = start_pos + right * 2.2 + (start_target - start_pos).normalized() * 1.4
	var dur: float = maxf(0.1, duration_s)

	_keyframes = [
		{
			"time": 0.0,
			"position": start_pos,
			"has_target": true,
			"target": start_target,
			"target_node": "",
			"target_group": "",
			"target_offset": Vector3.ZERO,
			"rotation_deg": Vector3.ZERO,
			"fov": start_fov,
			"roll_deg": 0.0,
			"dof_enabled": false,
			"dof_focus_distance": 10.0,
			"dof_blur_amount": 0.0,
			"dof_transition": 4.0,
			"easing": "smoothstep",
		},
		{
			"time": dur,
			"position": end_pos,
			"has_target": true,
			"target": start_target,
			"target_node": "",
			"target_group": "",
			"target_offset": Vector3.ZERO,
			"rotation_deg": Vector3.ZERO,
			"fov": maxf(24.0, start_fov - 4.0),
			"roll_deg": 0.0,
			"dof_enabled": false,
			"dof_focus_distance": 10.0,
			"dof_blur_amount": 0.0,
			"dof_transition": 4.0,
			"easing": "smoothstep",
		},
	]
	_loop = false
	_loaded = true


func activate() -> void:
	current = true
	make_current()


func apply_at_frame(frame_idx: int, fps: int) -> void:
	if not _loaded or _keyframes.is_empty():
		return
	var safe_fps: float = maxf(1.0, float(fps))
	var t: float = float(maxi(0, frame_idx)) / safe_fps
	apply_at_time(t)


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

	var pos: Vector3 = (kf_a["position"] as Vector3).lerp(kf_b["position"] as Vector3, w)
	var fov_val: float = lerpf(float(kf_a["fov"]), float(kf_b["fov"]), w)
	var roll_deg: float = lerpf(float(kf_a["roll_deg"]), float(kf_b["roll_deg"]), w)
	global_position = pos
	fov = fov_val

	var use_target: bool = bool(kf_a["has_target"]) or bool(kf_b["has_target"])
	if use_target:
		var tgt_a: Vector3 = _resolve_target(kf_a)
		var tgt_b: Vector3 = _resolve_target(kf_b)
		var tgt: Vector3 = tgt_a.lerp(tgt_b, w)
		_safe_look_at(pos, tgt, roll_deg)
	else:
		var rot: Vector3 = (kf_a["rotation_deg"] as Vector3).lerp(kf_b["rotation_deg"] as Vector3, w)
		rotation_degrees = Vector3(rot.x, rot.y, rot.z + roll_deg)

	var dof_on: bool = bool(kf_a["dof_enabled"]) or bool(kf_b["dof_enabled"])
	if dof_on:
		var dist: float = lerpf(float(kf_a["dof_focus_distance"]), float(kf_b["dof_focus_distance"]), w)
		var amt: float = lerpf(float(kf_a["dof_blur_amount"]), float(kf_b["dof_blur_amount"]), w)
		var trans: float = lerpf(float(kf_a["dof_transition"]), float(kf_b["dof_transition"]), w)
		_apply_dof(dist, amt, trans)


func _apply_single(kf: Dictionary) -> void:
	var pos: Vector3 = kf["position"] as Vector3
	global_position = pos
	fov = float(kf["fov"])
	var roll_deg: float = float(kf["roll_deg"])
	if bool(kf["has_target"]):
		_safe_look_at(pos, _resolve_target(kf), roll_deg)
	else:
		var rot: Vector3 = kf["rotation_deg"] as Vector3
		rotation_degrees = Vector3(rot.x, rot.y, rot.z + roll_deg)
	if bool(kf["dof_enabled"]):
		_apply_dof(
			float(kf["dof_focus_distance"]),
			float(kf["dof_blur_amount"]),
			float(kf["dof_transition"])
		)


func _resolve_target(kf: Dictionary) -> Vector3:
	var offset: Vector3 = kf["target_offset"] as Vector3
	var node_path: String = str(kf.get("target_node", ""))
	if not node_path.is_empty():
		var n: Node = get_tree().root.get_node_or_null(node_path)
		if n is Node3D:
			return (n as Node3D).global_position + offset
	var grp: String = str(kf.get("target_group", ""))
	if not grp.is_empty():
		var gnode: Node = get_tree().get_first_node_in_group(grp)
		if gnode is Node3D:
			return (gnode as Node3D).global_position + offset
	return kf["target"] as Vector3


func _safe_look_at(pos: Vector3, target: Vector3, roll_deg: float) -> void:
	var delta: Vector3 = target - pos
	if delta.length_squared() < 0.0001:
		return
	var dir: Vector3 = delta.normalized()
	var up_vec: Vector3 = Vector3.UP
	if absf(dir.dot(up_vec)) > 0.995:
		up_vec = Vector3.FORWARD
	look_at(target, up_vec)
	if absf(roll_deg) > 0.001:
		rotate_object_local(Vector3.BACK, deg_to_rad(roll_deg))


func _apply_dof(focus_dist: float, blur_amount: float, transition: float) -> void:
	if _dof_attributes == null:
		_dof_attributes = CameraAttributesPractical.new()
		attributes = _dof_attributes
	_dof_attributes.dof_blur_amount = clampf(blur_amount, 0.0, 1.0)
	_dof_attributes.dof_blur_far_enabled = blur_amount > 0.001
	_dof_attributes.dof_blur_far_distance = maxf(0.5, focus_dist + transition * 0.5)
	_dof_attributes.dof_blur_far_transition = maxf(0.2, transition)
	_dof_attributes.dof_blur_near_enabled = blur_amount > 0.001 and focus_dist > 2.0
	_dof_attributes.dof_blur_near_distance = maxf(0.2, focus_dist - transition * 0.5)
	_dof_attributes.dof_blur_near_transition = maxf(0.2, transition * 0.5)


static func _parse_vec3(val: Variant, fallback: Vector3) -> Vector3:
	if val is Array:
		var arr: Array = val as Array
		if arr.size() >= 3:
			return Vector3(float(arr[0]), float(arr[1]), float(arr[2]))
	elif val is Dictionary:
		var d: Dictionary = val as Dictionary
		return Vector3(
			float(d.get("x", fallback.x)),
			float(d.get("y", fallback.y)),
			float(d.get("z", fallback.z))
		)
	return fallback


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
