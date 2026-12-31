class_name PressureValve
extends Area2D
## Causal pressure/routing valve (The Pedestrian + Shift Quantum rule).
## Toggles linked conduits, drifting platforms, water currents, or updrafts with
## rotating wheel, pipe flow chevrons, mechanical gauge needle, and blocked-pressure tell.
## Strictly typed GDScript 2.0, zero coroutines.

signal valve_toggled(open: bool)
signal valve_blocked(reason: StringName)

const COL_OUTLINE: Color = Color(0.03, 0.03, 0.04, 1.0)
const COL_PIPE: Color = Color(0.26, 0.28, 0.30, 1.0)
const COL_PIPE_OPEN: Color = Color(0.23, 0.90, 0.64, 1.0)
const COL_RIM: Color = Color(0.76, 0.80, 0.78, 1.0)
const COL_FAIL: Color = Color(0.86, 0.34, 0.34, 1.0)

@export var valve_flag: StringName = &""
@export var watch_flag: StringName = &""
@export var required_flag: StringName = &""
@export var conduit_target_offset: Vector2 = Vector2(180.0, 0.0)
@export var linked_hazard_paths: Array[NodePath] = []
@export var pause_hazards_when_open: bool = false
@export var redirect_hazard_push: bool = false
@export var linked_updraft_paths: Array[NodePath] = []
@export var updraft_flag_name: StringName = &""
@export var linked_platform_path: NodePath = NodePath("")
@export var platform_open_offset: Vector2 = Vector2.ZERO
@export var platform_speed: float = 160.0
@export var trigger_by_attack: bool = true
@export var watch_seal_key: StringName = &""
@export var confirm_pitch: float = 1.0

var _is_open: bool = false
var _wheel_angle: float = 0.0
var _target_angle: float = 0.0
var _pressure_ratio: float = 0.0
var _flow_phase: float = 0.0
var _reject_timer: float = 0.0
var _last_failure_reason: StringName = &""
var _player_inside: bool = false
var _platform_base_pos: Vector2 = Vector2.ZERO
var _platform_cached: bool = false
var _feedback_label: Label = null
var _gs_connected: bool = false


func _ready() -> void:
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	monitoring = true
	collision_layer = 0
	collision_mask = 1
	add_to_group(&"pressure_valve")
	_ensure_collider()
	_ensure_feedback_label()
	_cache_platform_base()
	area_entered.connect(_on_area_entered)
	body_entered.connect(_on_body_entered)
	body_exited.connect(_on_body_exited)

	var gs: Node = get_node_or_null("/root/GameState")
	if gs != null:
		if not watch_seal_key.is_empty():
			_is_open = bool(gs.get(watch_seal_key))
		elif not watch_flag.is_empty():
			_is_open = bool(gs.call(&"has_flag", watch_flag))
		elif not valve_flag.is_empty():
			_is_open = bool(gs.call(&"has_flag", valve_flag))
		if gs.has_signal(&"flag_changed"):
			var cb := Callable(self, &"_on_flag_changed")
			if not gs.is_connected(&"flag_changed", cb):
				gs.connect(&"flag_changed", cb)
				_gs_connected = true
	_target_angle = PI * 0.5 if _is_open else 0.0
	_wheel_angle = _target_angle
	_pressure_ratio = 1.0 if _is_open else 0.0
	_apply_linked_targets(_is_open)
	queue_redraw()


func _exit_tree() -> void:
	if _gs_connected:
		var gs: Node = get_node_or_null("/root/GameState")
		if gs != null and gs.has_signal(&"flag_changed"):
			var cb := Callable(self, &"_on_flag_changed")
			if gs.is_connected(&"flag_changed", cb):
				gs.disconnect(&"flag_changed", cb)
		_gs_connected = false


func _physics_process(delta: float) -> void:
	if not watch_seal_key.is_empty() and not _is_open:
		var gs_s: Node = get_node_or_null("/root/GameState")
		if gs_s != null and bool(gs_s.get(watch_seal_key)):
			confirm_socket()
	if _player_inside and InputMap.has_action(&"consume") and Input.is_action_just_pressed(&"consume"):
		toggle()

	_wheel_angle = move_toward(_wheel_angle, _target_angle, delta * 7.5)
	_pressure_ratio = move_toward(_pressure_ratio, 1.0 if _is_open else 0.0, delta * 2.5)
	if _is_open:
		_flow_phase += delta * 2.2
		queue_redraw()
	if _reject_timer > 0.0:
		_reject_timer = maxf(0.0, _reject_timer - delta)
		if _feedback_label != null:
			_feedback_label.visible = _reject_timer > 0.0
		queue_redraw()

	if _platform_cached and not linked_platform_path.is_empty():
		var plat: Node2D = get_node_or_null(linked_platform_path) as Node2D
		if plat != null:
			var target: Vector2 = _platform_base_pos + (platform_open_offset if _is_open else Vector2.ZERO)
			plat.position = plat.position.move_toward(target, platform_speed * delta)


func is_open() -> bool:
	return _is_open


func is_socket_confirmed() -> bool:
	return _is_open


func confirm_socket() -> bool:
	if _is_open:
		return false
	_is_open = true
	_target_angle = PI * 0.5
	_apply_linked_targets(true)
	_play_sfx(&"shrine_vigil_chime", -7.0, confirm_pitch)
	valve_toggled.emit(true)
	queue_redraw()
	return true


func get_last_failure_reason() -> StringName:
	return _last_failure_reason


func get_pressure_ratio() -> float:
	return _pressure_ratio


func toggle() -> bool:
	return set_valve_open(not _is_open)


func set_valve_open(open: bool) -> bool:
	if not required_flag.is_empty() and open:
		var gs_req: Node = get_node_or_null("/root/GameState")
		if gs_req == null or not bool(gs_req.call(&"has_flag", required_flag)):
			_last_failure_reason = &"no_pressure_upstream"
			_reject_timer = 1.8
			if _feedback_label != null:
				_feedback_label.text = "NO PRESSURE — OPEN UPSTREAM"
				_feedback_label.visible = true
			_play_sfx(&"unparryable_warn_cue", -6.0, 0.85)
			valve_blocked.emit(&"no_pressure_upstream")
			queue_redraw()
			return false

	_is_open = open
	_target_angle = PI * 0.5 if open else 0.0
	var gs: Node = get_node_or_null("/root/GameState")
	if gs != null and gs.has_method(&"set_flag"):
		if not valve_flag.is_empty():
			gs.call(&"set_flag", valve_flag, open)
		if not updraft_flag_name.is_empty():
			gs.call(&"set_flag", updraft_flag_name, open)
	_apply_linked_targets(open)
	_play_sfx(&"gear_tendon_snap", -6.0, 1.05 if open else 0.85)
	if open:
		_play_sfx(&"mv_updraft_gust", -11.0, 1.0)
	valve_toggled.emit(open)
	queue_redraw()
	return true


func _apply_linked_targets(open: bool) -> void:
	for path: NodePath in linked_hazard_paths:
		if path.is_empty():
			continue
		var h: Node = get_node_or_null(path)
		if h == null:
			continue
		if pause_hazards_when_open and h.has_method(&"set_valve_paused"):
			h.call(&"set_valve_paused", open)
		if redirect_hazard_push and h.has_method(&"set_push_reversed"):
			h.call(&"set_push_reversed", open)


func _on_flag_changed(flag: StringName, value: bool) -> void:
	if not watch_flag.is_empty() and flag == watch_flag:
		_is_open = value
		_target_angle = PI * 0.5 if value else 0.0
		_apply_linked_targets(value)
		queue_redraw()


func _on_area_entered(area: Area2D) -> void:
	if not trigger_by_attack:
		return
	var scr: Script = area.get_script() as Script
	if scr != null:
		var sp: String = scr.resource_path
		if sp.ends_with("/melee_slash.gd") or sp.ends_with("/shard_projectile.gd"):
			toggle()


func _on_body_entered(body: Node2D) -> void:
	if body.has_method(&"take_heart_damage"):
		_player_inside = true


func _on_body_exited(body: Node2D) -> void:
	if body.has_method(&"take_heart_damage"):
		_player_inside = false


func _cache_platform_base() -> void:
	if linked_platform_path.is_empty():
		return
	var plat: Node2D = get_node_or_null(linked_platform_path) as Node2D
	if plat != null:
		_platform_base_pos = plat.position
		_platform_cached = true


func _play_sfx(key: StringName, vol_db: float, pitch: float) -> void:
	var ad: Node = get_node_or_null("/root/AudioDirector")
	if ad != null and ad.has_method(&"play_sfx_at"):
		ad.call(&"play_sfx_at", key, global_position, vol_db, 0.04, &"SFX", pitch)


func _ensure_collider() -> void:
	for ch: Node in get_children():
		if ch is CollisionShape2D:
			return
	var cs := CollisionShape2D.new()
	cs.name = &"CollisionShape2D"
	var rect := RectangleShape2D.new()
	rect.size = Vector2(56.0, 56.0)
	cs.shape = rect
	add_child(cs)


func _ensure_feedback_label() -> void:
	_feedback_label = Label.new()
	_feedback_label.name = &"FeedbackLabel"
	_feedback_label.position = Vector2(-130.0, -68.0)
	_feedback_label.custom_minimum_size = Vector2(260.0, 20.0)
	_feedback_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_feedback_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_feedback_label.add_theme_font_size_override(&"font_size", 11)
	_feedback_label.add_theme_color_override(&"font_color", Color(0.95, 0.86, 0.82, 0.96))
	_feedback_label.add_theme_color_override(&"font_outline_color", COL_OUTLINE)
	_feedback_label.add_theme_constant_override(&"outline_size", 3)
	_feedback_label.visible = false
	add_child(_feedback_label)


func _draw() -> void:
	var shake_x: float = (sin(_reject_timer * 50.0) * 3.0) if _reject_timer > 0.0 else 0.0
	var c := Vector2(shake_x, 0.0)
	var pipe_col: Color = COL_PIPE_OPEN if _is_open else COL_PIPE

	# Linked pipe conduit with animated flow chevrons (open) or crossed valve bar (closed)
	if conduit_target_offset.length_squared() > 4.0:
		draw_line(c, conduit_target_offset, COL_OUTLINE, 9.0)
		draw_line(c, conduit_target_offset, pipe_col, 5.0)
		var dir: Vector2 = conduit_target_offset.normalized()
		var perp := Vector2(-dir.y, dir.x)
		if _is_open:
			var dist: float = conduit_target_offset.length()
			var spacing: float = 36.0
			var travel: float = fposmod(_flow_phase * 28.0, spacing)
			var pos_d: float = travel
			while pos_d < dist - 8.0:
				var p: Vector2 = c + dir * pos_d
				draw_line(p - dir * 5.0 + perp * 5.0, p + dir * 4.0, COL_OUTLINE, 2.0)
				draw_line(p - dir * 5.0 - perp * 5.0, p + dir * 4.0, COL_OUTLINE, 2.0)
				pos_d += spacing
		else:
			var mid: Vector2 = conduit_target_offset * 0.5
			draw_line(mid + perp * 8.0 - dir * 6.0, mid - perp * 8.0 + dir * 6.0, COL_FAIL, 2.5)
			draw_line(mid + perp * 8.0 + dir * 6.0, mid - perp * 8.0 - dir * 6.0, COL_FAIL, 2.5)

	# Rotating 4-spoke handwheel
	draw_circle(c, 22.0, COL_OUTLINE)
	draw_circle(c, 19.0, COL_PIPE)
	draw_arc(c, 17.0, 0.0, TAU, 20, pipe_col if _is_open else COL_RIM, 3.0)
	for i: int in range(4):
		var ang: float = _wheel_angle + float(i) * PI * 0.5
		var spoke := Vector2(cos(ang), sin(ang)) * 18.0
		draw_line(c, c + spoke, COL_RIM, 3.0)
	draw_circle(c, 5.0, pipe_col if _is_open else COL_RIM)

	# Mechanical dial gauge with sweeping needle (non-color pressure readout)
	var gc: Vector2 = c + Vector2(0.0, -34.0)
	draw_circle(gc, 11.0, COL_OUTLINE)
	draw_circle(gc, 9.0, Color(0.14, 0.16, 0.17, 1.0))
	var needle_ang: float = lerpf(PI * 0.85, -PI * 0.15, _pressure_ratio)
	draw_line(gc, gc + Vector2(cos(needle_ang), sin(needle_ang)) * 7.5, COL_PIPE_OPEN if _is_open else COL_FAIL, 2.0)
