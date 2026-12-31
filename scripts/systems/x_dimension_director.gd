class_name XDimensionDirector
extends Node
## Drives the canonical Zero-Light X-Dimension transition beat (short_silence drop,
## deepening monochrome collapse, brief diegetic reaching-hand overlay, distant
## activation cue, tense audio return), safe Light boundary queries, and readable
## checkpoint beacons/edge anchors in darkness.
##
## Strictly typed GDScript 2.0 with zero coroutines.

enum TransitionBeat {
	INACTIVE,
	SILENCE_DROP,
	HAND_REACH,
	DISTANT_CUE,
	ACTIVE_HOSTILE,
}

signal transition_beat_changed(beat: TransitionBeat)
signal distant_activation_triggered

const SILENCE_DROP_SEC: float = 0.85
const HAND_ANIM_DURATION_SEC: float = 1.10
const DISTANT_CUE_AT_SEC: float = 0.65
const COLLAPSE_RAMP_SEC: float = 0.55
const EXIT_RAMP_SEC: float = 0.45
const PLAYER_LIGHT_OFFSET: Vector2 = Vector2(0.0, -40.0)
const CHECKPOINT_BEACON_RADIUS_PX: float = 155.0

var _room: Node2D = null
var _player: PlayerFSM = null
var _trail_mgr: LightTrailManager = null
var _checkpoints: Array[Node2D] = []
var _checkpoints_scanned: bool = false

var _beat: TransitionBeat = TransitionBeat.INACTIVE
var _beat_elapsed: float = 0.0
var _xdim_collapse: float = 0.0
var _hand_active: bool = false
var _hand_timer: float = 0.0
var _distant_cue_fired: bool = false
var _pulse_phase: float = 0.0

var _overlay_layer: CanvasLayer = null
var _overlay: _XDimOverlay = null
var _gs_connected: bool = false


class _XDimOverlay extends Control:
	const COL_SILHOUETTE := Color(0.035, 0.039, 0.043, 0.94)
	const COL_BONE_RIM := Color(0.56, 0.60, 0.62, 0.72)
	const COL_ANCHOR := Color(0.227, 0.88, 0.66, 0.78)
	const COL_ANCHOR_DARK := Color(0.04, 0.09, 0.08, 0.88)

	var hand_progress: float = 0.0
	var reduce_motion: bool = false
	var show_anchor: bool = false
	var anchor_dir: Vector2 = Vector2.RIGHT
	var anchor_pulse: float = 0.0

	func set_state(p_hand: float, p_reduce: bool, p_show_anchor: bool, p_anchor_dir: Vector2, p_pulse: float) -> void:
		hand_progress = clampf(p_hand, 0.0, 1.0)
		reduce_motion = p_reduce
		show_anchor = p_show_anchor
		anchor_dir = p_anchor_dir
		anchor_pulse = p_pulse
		var should_draw: bool = hand_progress > 0.002 or show_anchor
		visible = should_draw
		if should_draw:
			queue_redraw()

	func _draw() -> void:
		var vp: Vector2 = size
		if vp.x <= 1.0 or vp.y <= 1.0:
			return

		if hand_progress > 0.002:
			var reach_scale: float = 0.55 if reduce_motion else 1.0
			var alpha_scale: float = 0.65 if reduce_motion else 1.0
			var e: float = sin(hand_progress * PI)
			var reach_px: float = e * (vp.x * 0.21) * reach_scale
			_draw_reaching_hand(Vector2(0.0, vp.y * 0.52), 1.0, reach_px, e * alpha_scale)
			_draw_reaching_hand(Vector2(vp.x, vp.y * 0.48), -1.0, reach_px, e * alpha_scale)

		if show_anchor:
			var dir: Vector2 = anchor_dir.normalized() if anchor_dir.length_squared() > 0.0001 else Vector2.RIGHT
			var center: Vector2 = vp * 0.5
			var margin: float = 38.0
			var half_w: float = maxf(vp.x * 0.5 - margin, 16.0)
			var half_h: float = maxf(vp.y * 0.5 - margin, 16.0)
			var tx: float = half_w / maxf(absf(dir.x), 0.001)
			var ty: float = half_h / maxf(absf(dir.y), 0.001)
			var p: Vector2 = center + dir * minf(tx, ty)
			p = Vector2(roundf(p.x), roundf(p.y))
			var pulse_a: float = 0.55 + 0.30 * (0.5 + 0.5 * sin(anchor_pulse * 2.4))
			var diamond := PackedVector2Array([
				p + Vector2(0.0, -9.0),
				p + Vector2(9.0, 0.0),
				p + Vector2(0.0, 9.0),
				p + Vector2(-9.0, 0.0),
			])
			draw_colored_polygon(diamond, Color(COL_ANCHOR_DARK.r, COL_ANCHOR_DARK.g, COL_ANCHOR_DARK.b, pulse_a))
			var inner := PackedVector2Array([
				p + Vector2(0.0, -5.0),
				p + Vector2(5.0, 0.0),
				p + Vector2(0.0, 5.0),
				p + Vector2(-5.0, 0.0),
			])
			draw_colored_polygon(inner, Color(COL_ANCHOR.r, COL_ANCHOR.g, COL_ANCHOR.b, pulse_a))
			var perp := Vector2(-dir.y, dir.x)
			var tip: Vector2 = p + dir * 15.0
			draw_line(p + dir * 9.0 + perp * 4.0, tip, Color(COL_ANCHOR.r, COL_ANCHOR.g, COL_ANCHOR.b, pulse_a), 2.0)
			draw_line(p + dir * 9.0 - perp * 4.0, tip, Color(COL_ANCHOR.r, COL_ANCHOR.g, COL_ANCHOR.b, pulse_a), 2.0)

	func _draw_reaching_hand(edge_origin: Vector2, dir_x: float, reach_px: float, alpha: float) -> void:
		if reach_px <= 2.0 or alpha <= 0.002:
			return
		var fill := Color(COL_SILHOUETTE.r, COL_SILHOUETTE.g, COL_SILHOUETTE.b, COL_SILHOUETTE.a * alpha)
		var rim := Color(COL_BONE_RIM.r, COL_BONE_RIM.g, COL_BONE_RIM.b, COL_BONE_RIM.a * alpha)
		var wrist_x: float = edge_origin.x + dir_x * (reach_px * 0.40)
		var palm_x: float = edge_origin.x + dir_x * (reach_px * 0.68)
		var y0: float = edge_origin.y

		# Forearm -> narrow bony wrist -> flared skeletal palm silhouette
		var arm := PackedVector2Array([
			Vector2(edge_origin.x - dir_x * 20.0, y0 - 50.0),
			Vector2(wrist_x, y0 - 24.0),
			Vector2(palm_x, y0 - 44.0),
			Vector2(palm_x + dir_x * 20.0, y0 - 22.0),
			Vector2(palm_x + dir_x * 22.0, y0 + 24.0),
			Vector2(palm_x, y0 + 48.0),
			Vector2(wrist_x, y0 + 28.0),
			Vector2(edge_origin.x - dir_x * 20.0, y0 + 54.0),
		])
		draw_colored_polygon(arm, fill)
		draw_polyline(PackedVector2Array([arm[0], arm[1], arm[2], arm[3]]), rim, 2.0)
		draw_polyline(PackedVector2Array([arm[4], arm[5], arm[6], arm[7]]), rim, 2.0)

		# Solid tapered skeletal fingers (dark filled polygons with outer-edge bone rims only)
		var finger_specs: Array[Array] = [
			[-38.0, 0.30, -64.0, 0.56, -74.0, 12.0],  # Upper thumb/claw
			[-22.0, 0.40, -34.0, 0.72, -30.0, 13.0],  # Index
			[-4.0,  0.44, -6.0,  0.78,  2.0,  14.0],  # Middle
			[14.0,  0.40,  18.0, 0.70,  28.0, 13.0],  # Ring
			[30.0,  0.28,  44.0, 0.50,  58.0, 11.0],  # Pinky
		]
		for spec: Array in finger_specs:
			var base_y: float = y0 + float(spec[0])
			var mid_x: float = palm_x + dir_x * (reach_px * float(spec[1]) * 0.72)
			var mid_y: float = y0 + float(spec[2])
			var tip_x: float = palm_x + dir_x * (reach_px * float(spec[3]) * 0.72)
			var tip_y: float = y0 + float(spec[4])
			var hw_base: float = float(spec[5]) * 0.5
			var hw_mid: float = hw_base * 0.68
			var p_base := Vector2(palm_x + dir_x * 6.0, base_y)
			var p_mid := Vector2(mid_x, mid_y)
			var p_tip := Vector2(tip_x, tip_y)
			var seg1: Vector2 = p_mid - p_base
			var seg2: Vector2 = p_tip - p_mid
			if seg1.length_squared() < 4.0 or seg2.length_squared() < 4.0:
				continue
			var d1: Vector2 = seg1.normalized()
			var n1 := Vector2(-d1.y, d1.x)
			var d2: Vector2 = seg2.normalized()
			var n2 := Vector2(-d2.y, d2.x)
			var quad1 := PackedVector2Array([
				p_base + n1 * hw_base,
				p_mid + n1 * hw_mid,
				p_mid - n1 * hw_mid,
				p_base - n1 * hw_base,
			])
			var tri2 := PackedVector2Array([
				p_mid + n2 * hw_mid,
				p_tip,
				p_mid - n2 * hw_mid,
			])
			draw_colored_polygon(quad1, fill)
			draw_colored_polygon(tri2, fill)
			draw_line(quad1[0], quad1[1], rim, 1.5)
			draw_line(quad1[3], quad1[2], rim, 1.5)
			draw_polyline(PackedVector2Array([tri2[0], tri2[1], tri2[2]]), rim, 1.5)


func setup(p_room: Node2D, p_player: PlayerFSM, p_trail_mgr: LightTrailManager) -> void:
	_room = p_room
	_player = p_player
	_trail_mgr = p_trail_mgr
	_build_overlay()
	_refresh_checkpoints()

	var gs: Node = get_node_or_null("/root/GameState")
	if gs != null and gs.has_signal(&"x_dim_state_changed"):
		var cb := Callable(self, &"_on_x_dim_state_changed")
		if not gs.is_connected(&"x_dim_state_changed", cb):
			gs.connect(&"x_dim_state_changed", cb)
			_gs_connected = true

	var already_active: bool = gs != null and bool(gs.get(&"x_dim_active"))
	if already_active:
		_beat = TransitionBeat.ACTIVE_HOSTILE
		_beat_elapsed = maxf(SILENCE_DROP_SEC, HAND_ANIM_DURATION_SEC)
		_xdim_collapse = 1.0
		_hand_active = false
		_hand_timer = 0.0
		_distant_cue_fired = true
	else:
		_beat = TransitionBeat.INACTIVE
		_beat_elapsed = 0.0
		_xdim_collapse = 0.0
		_hand_active = false
		_hand_timer = 0.0
		_distant_cue_fired = false
	_sync_overlay()


func _exit_tree() -> void:
	if _gs_connected:
		var gs: Node = get_node_or_null("/root/GameState")
		if gs != null and gs.has_signal(&"x_dim_state_changed"):
			var cb := Callable(self, &"_on_x_dim_state_changed")
			if gs.is_connected(&"x_dim_state_changed", cb):
				gs.disconnect(&"x_dim_state_changed", cb)
		_gs_connected = false


func _process(delta: float) -> void:
	step(delta)


func step(delta: float) -> void:
	if delta <= 0.0:
		return
	_pulse_phase += delta
	var gs: Node = get_node_or_null("/root/GameState")
	var active: bool = gs != null and bool(gs.get(&"x_dim_active"))

	if active:
		_xdim_collapse = move_toward(_xdim_collapse, 1.0, delta / COLLAPSE_RAMP_SEC)
		if _beat == TransitionBeat.INACTIVE:
			_begin_zero_light_transition()
		_beat_elapsed += delta
		if _beat == TransitionBeat.SILENCE_DROP and _beat_elapsed >= 0.14:
			_set_beat(TransitionBeat.HAND_REACH)
		if not _distant_cue_fired and _beat_elapsed >= DISTANT_CUE_AT_SEC:
			_distant_cue_fired = true
			_set_beat(TransitionBeat.DISTANT_CUE)
			_play_distant_activation_cue()
			distant_activation_triggered.emit()
		if _hand_active:
			_hand_timer += delta
			if _hand_timer >= HAND_ANIM_DURATION_SEC:
				_hand_active = false
				_hand_timer = HAND_ANIM_DURATION_SEC
		if _beat_elapsed >= maxf(SILENCE_DROP_SEC, HAND_ANIM_DURATION_SEC) and _beat != TransitionBeat.ACTIVE_HOSTILE:
			_set_beat(TransitionBeat.ACTIVE_HOSTILE)
			var ad_ret: Node = get_node_or_null("/root/AudioDirector")
			if ad_ret != null and ad_ret.has_method(&"set_combat_intensity"):
				ad_ret.call(&"set_combat_intensity", 0.75)
	else:
		_xdim_collapse = move_toward(_xdim_collapse, 0.0, delta / EXIT_RAMP_SEC)
		_hand_active = false
		_hand_timer = 0.0
		_distant_cue_fired = false
		_beat_elapsed = 0.0
		if _beat != TransitionBeat.INACTIVE:
			_set_beat(TransitionBeat.INACTIVE)

	_sync_overlay()


func get_safe_light_center() -> Vector2:
	if _player == null or not is_instance_valid(_player):
		return Vector2.ZERO
	return _player.global_position + PLAYER_LIGHT_OFFSET


func get_safe_light_radius_px() -> float:
	var gs: Node = get_node_or_null("/root/GameState")
	if gs == null or bool(gs.get(&"x_dim_active")):
		return 0.0
	if _player == null or not is_instance_valid(_player) or _player.sanity <= 0.0:
		return 0.0
	return maxf(float(gs.get(&"light_radius_px")), 0.0)


func is_inside_safe_light(world_pos: Vector2) -> bool:
	var r: float = get_safe_light_radius_px()
	if r <= 0.001:
		return false
	return world_pos.distance_squared_to(get_safe_light_center()) <= r * r


func upload_checkpoint_beacon(canvas_xform: Transform2D, viewport_size: Vector2, mat: ShaderMaterial) -> void:
	if mat == null:
		return
	if _xdim_collapse <= 0.001 or viewport_size.x <= 0.0 or viewport_size.y <= 0.0:
		mat.set_shader_parameter(&"checkpoint_beacon", Vector4(0.5, 0.5, 0.0, 0.0))
		_clear_overlay_anchor()
		return

	var cp: Node2D = _get_nearest_checkpoint()
	if cp == null:
		mat.set_shader_parameter(&"checkpoint_beacon", Vector4(0.5, 0.5, 0.0, 0.0))
		_clear_overlay_anchor()
		return

	var world_p: Vector2 = cp.global_position + Vector2(0.0, -54.0)
	if cp.has_method(&"get_beacon_world_pos"):
		world_p = cp.call(&"get_beacon_world_pos") as Vector2
	var screen_p: Vector2 = canvas_xform * world_p
	var uv := Vector2(screen_p.x / viewport_size.x, screen_p.y / viewport_size.y)
	var cam_scale_y: float = maxf(canvas_xform.y.length(), 0.05)
	var rad_uv_y: float = (CHECKPOINT_BEACON_RADIUS_PX * cam_scale_y) / viewport_size.y
	var pulse: float = 0.78 + 0.14 * sin(_pulse_phase * 2.4)
	var intensity: float = pulse * _xdim_collapse
	mat.set_shader_parameter(&"checkpoint_beacon", Vector4(uv.x, uv.y, rad_uv_y, intensity))

	var offscreen: bool = uv.x < 0.02 or uv.x > 0.98 or uv.y < 0.02 or uv.y > 0.98
	if _overlay != null:
		if offscreen:
			var anchor_dir: Vector2 = uv - Vector2(0.5, 0.5)
			_overlay.set_state(get_hand_anim_progress(), _is_reduce_flashing(), true, anchor_dir, _pulse_phase)
		else:
			_overlay.set_state(get_hand_anim_progress(), _is_reduce_flashing(), false, Vector2.RIGHT, _pulse_phase)


func get_transition_beat() -> TransitionBeat:
	return _beat


func get_xdim_collapse() -> float:
	return _xdim_collapse


func is_hand_anim_active() -> bool:
	return _hand_active


func get_hand_anim_progress() -> float:
	if not _hand_active or HAND_ANIM_DURATION_SEC <= 0.0:
		return 0.0
	return clampf(_hand_timer / HAND_ANIM_DURATION_SEC, 0.0, 1.0)


func has_distant_cue_fired() -> bool:
	return _distant_cue_fired


func get_checkpoint_count() -> int:
	if not _checkpoints_scanned:
		_refresh_checkpoints()
	var count: int = 0
	for cp: Node2D in _checkpoints:
		if is_instance_valid(cp):
			count += 1
	return count


func get_light_trail_manager() -> LightTrailManager:
	return _trail_mgr


func _on_x_dim_state_changed(active: bool) -> void:
	if active:
		if _beat == TransitionBeat.INACTIVE:
			_begin_zero_light_transition()
	else:
		_hand_active = false
		_hand_timer = 0.0
		_distant_cue_fired = false
		_beat_elapsed = 0.0
		_set_beat(TransitionBeat.INACTIVE)
		_clear_overlay_anchor()
	_sync_overlay()


func _begin_zero_light_transition() -> void:
	_beat_elapsed = 0.0
	_distant_cue_fired = false
	_hand_active = true
	_hand_timer = 0.0
	_set_beat(TransitionBeat.SILENCE_DROP)
	var ad: Node = get_node_or_null("/root/AudioDirector")
	if ad != null:
		if ad.has_method(&"trigger_silence"):
			ad.call(&"trigger_silence", SILENCE_DROP_SEC)
		if ad.has_method(&"play_xdim_cue"):
			ad.call(&"play_xdim_cue", &"short_silence", Vector2.INF, -4.0, 1.0)
		elif ad.has_method(&"get_stream") and ad.call(&"get_stream", &"short_silence") != null and ad.has_method(&"play_psycho"):
			ad.call(&"play_psycho", &"short_silence", -4.0, 1.0)


func _play_distant_activation_cue() -> void:
	var ad: Node = get_node_or_null("/root/AudioDirector")
	if ad == null:
		return
	if ad.has_method(&"play_xdim_cue"):
		ad.call(&"play_xdim_cue", &"segment_rattle", Vector2.INF, -11.0, 0.92)
	elif ad.has_method(&"get_stream") and ad.call(&"get_stream", &"segment_rattle") != null and ad.has_method(&"play_sfx"):
		ad.call(&"play_sfx", &"segment_rattle", -12.0, 0.05)
	elif ad.has_method(&"play_psycho"):
		ad.call(&"play_psycho", &"bowed_metal_sting", -14.0, 0.78)


func _set_beat(next_beat: TransitionBeat) -> void:
	if _beat == next_beat:
		return
	_beat = next_beat
	transition_beat_changed.emit(_beat)


func _refresh_checkpoints() -> void:
	_checkpoints.clear()
	_checkpoints_scanned = true
	if _room == null or not is_instance_valid(_room):
		return
	if is_inside_tree() and get_tree() != null:
		for n: Node in get_tree().get_nodes_in_group(&"light_checkpoint"):
			if n is Node2D and (n == _room or _room.is_ancestor_of(n)):
				_checkpoints.append(n as Node2D)
	for child: Node in _room.get_children():
		if child is RestCheckpoint:
			var cp := child as Node2D
			if not _checkpoints.has(cp):
				_checkpoints.append(cp)


func _get_nearest_checkpoint() -> Node2D:
	if _room != null and is_instance_valid(_room) and is_inside_tree() and get_tree() != null:
		for n: Node in get_tree().get_nodes_in_group(&"x_dim_portal"):
			if n is Node2D and (n == _room or _room.is_ancestor_of(n)):
				var consumed: bool = n.has_method(&"is_consumed") and bool(n.call(&"is_consumed"))
				if not consumed:
					return n as Node2D
	if not _checkpoints_scanned or _checkpoints.is_empty():
		_refresh_checkpoints()
	var best: Node2D = null
	var best_dsq: float = INF
	var ref_pos: Vector2 = _player.global_position if (_player != null and is_instance_valid(_player)) else Vector2.ZERO
	var valid_count: int = 0
	for cp: Node2D in _checkpoints:
		if not is_instance_valid(cp):
			continue
		valid_count += 1
		var dsq: float = cp.global_position.distance_squared_to(ref_pos)
		if dsq < best_dsq:
			best_dsq = dsq
			best = cp
	if valid_count == 0 and _room != null:
		_refresh_checkpoints()
		for cp: Node2D in _checkpoints:
			if not is_instance_valid(cp):
				continue
			var dsq: float = cp.global_position.distance_squared_to(ref_pos)
			if dsq < best_dsq:
				best_dsq = dsq
				best = cp
	return best


func _build_overlay() -> void:
	if _overlay_layer != null:
		return
	_overlay_layer = CanvasLayer.new()
	_overlay_layer.name = &"XDimOverlayLayer"
	_overlay_layer.layer = 11
	add_child(_overlay_layer)

	_overlay = _XDimOverlay.new()
	_overlay.name = &"XDimOverlay"
	_overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_overlay.visible = false
	_overlay_layer.add_child(_overlay)


func _sync_overlay() -> void:
	if _overlay == null:
		return
	var keep_anchor: bool = _overlay.show_anchor and _xdim_collapse > 0.001
	_overlay.set_state(get_hand_anim_progress(), _is_reduce_flashing(), keep_anchor, _overlay.anchor_dir, _pulse_phase)


func _clear_overlay_anchor() -> void:
	if _overlay != null and _overlay.show_anchor:
		_overlay.set_state(get_hand_anim_progress(), _is_reduce_flashing(), false, Vector2.RIGHT, _pulse_phase)


func _is_reduce_flashing() -> bool:
	var gs: Node = get_node_or_null("/root/GameState")
	if gs == null:
		return false
	return bool(gs.get(&"reduce_flashing"))
