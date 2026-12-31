class_name CounterweightPlate
extends Area2D
## Body/corpse/calcified-parasite counterweight plate (DeathLeap/Inside rule) with
## optional Mole vibration relay mode. Consuming a resting corpse removes weight
## immediately and displays readable failure feedback (Guardrail #17).
## Strictly typed GDScript 2.0, zero coroutines.

signal plate_state_changed(depressed: bool)
signal weight_rejected(reason: StringName)
signal vibration_triggered

const COL_OUTLINE: Color = Color(0.03, 0.03, 0.04, 1.0)
const COL_PLINTH: Color = Color(0.22, 0.24, 0.26, 1.0)
const COL_PLATEN_UP: Color = Color(0.58, 0.63, 0.60, 1.0)
const COL_PLATEN_DOWN: Color = Color(0.23, 0.90, 0.64, 1.0)
const COL_FAIL: Color = Color(0.86, 0.34, 0.34, 1.0)
const COL_WAVE: Color = Color(0.76, 0.88, 0.84, 0.85)

@export var plate_width: float = 96.0
@export var required_weight: float = 1.0
@export var allow_player_weight: bool = false
@export var accept_mole_tremor: bool = false
@export var tremor_radius_px: float = 180.0
@export var latch_on_activate: bool = false
@export var linked_flag: StringName = &""
@export var linked_gate_path: NodePath = NodePath("")
@export var gate_open_offset: Vector2 = Vector2(0.0, -110.0)
@export var pulse_period_sec: float = 0.0
@export var pulse_active_sec: float = 1.1
@export var pulse_phase_offset: float = 0.0

var _depressed: bool = false
var _latched: bool = false
var _current_weight: float = 0.0
var _had_corpse_weight: bool = false
var _last_failure_reason: StringName = &""
var _feedback_timer: float = 0.0
var _feedback_label: Label = null
var _ripple_timer: float = 0.0
var _pulse_time: float = 0.0
var _registered_weights: Array[Node2D] = []
var _gate_base_pos: Vector2 = Vector2.ZERO
var _gate_cached: bool = false
var _player_bound: Node = null


func _ready() -> void:
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	monitoring = true
	collision_layer = 0
	collision_mask = 1
	add_to_group(&"counterweight_plate")
	_ensure_collider()
	_ensure_feedback_label()
	_cache_gate_base()

	if latch_on_activate and not linked_flag.is_empty():
		var gs: Node = get_node_or_null("/root/GameState")
		if gs != null and gs.has_method(&"has_flag") and bool(gs.call(&"has_flag", linked_flag)):
			_latched = true
			_depressed = true
			_apply_gate_state(true)
	else:
		force_evaluate()
	queue_redraw()


func _exit_tree() -> void:
	if _player_bound != null and is_instance_valid(_player_bound):
		var cb := Callable(self, &"_on_player_corpse_consumed")
		if _player_bound.has_signal(&"corpse_consumed") and _player_bound.is_connected(&"corpse_consumed", cb):
			_player_bound.disconnect(&"corpse_consumed", cb)
	_player_bound = null


func _physics_process(delta: float) -> void:
	_bind_player_signal()
	if _feedback_timer > 0.0:
		_feedback_timer = maxf(0.0, _feedback_timer - delta)
		if _feedback_label != null:
			_feedback_label.visible = _feedback_timer > 0.0
		queue_redraw()
	if _ripple_timer > 0.0:
		_ripple_timer = maxf(0.0, _ripple_timer - delta)
		queue_redraw()
	if pulse_period_sec > 0.0:
		_pulse_time += delta
		queue_redraw()

	if accept_mole_tremor and not _latched:
		_check_mole_tremor()

	if _gate_cached:
		var gate: Node2D = get_node_or_null(linked_gate_path) as Node2D
		if gate != null:
			var target: Vector2 = _gate_base_pos + (gate_open_offset if _depressed else Vector2.ZERO)
			gate.position = gate.position.move_toward(target, 260.0 * delta)

	force_evaluate()


func is_depressed() -> bool:
	return _depressed


func is_pressure_pulse_active() -> bool:
	if pulse_period_sec <= 0.0:
		return false
	return fposmod(_pulse_time + pulse_phase_offset, pulse_period_sec) < pulse_active_sec


func get_current_weight() -> float:
	return _current_weight


func get_last_failure_reason() -> StringName:
	return _last_failure_reason


func register_weight_node(node: Node2D) -> void:
	if node != null and not _registered_weights.has(node):
		_registered_weights.append(node)
	force_evaluate()


func trigger_vibration_pulse(source_pos: Vector2) -> bool:
	if not accept_mole_tremor:
		return false
	if source_pos.is_finite() and global_position.distance_to(source_pos) > tremor_radius_px:
		return false
	_ripple_timer = 0.75
	if not _depressed:
		_set_depressed(true)
	if latch_on_activate:
		_latched = true
	var ad: Node = get_node_or_null("/root/AudioDirector")
	if ad != null and ad.has_method(&"play_sfx_at"):
		ad.call(&"play_sfx_at", &"mv_burrow_breach", global_position, -7.0, 0.05)
	vibration_triggered.emit()
	queue_redraw()
	return true


func force_evaluate() -> bool:
	if _latched:
		return _depressed

	var total: float = 0.0
	var seen: Dictionary = {}
	var has_corpse_now: bool = false
	var player_only_on: bool = false

	var half_x: float = plate_width * 0.62
	var vert_tol: float = 46.0

	var candidates: Array[Node] = []
	for b: Node2D in get_overlapping_bodies():
		candidates.append(b)
	for reg: Node2D in _registered_weights:
		if reg != null and is_instance_valid(reg):
			candidates.append(reg)
	if is_inside_tree() and get_tree() != null:
		for grp: StringName in [&"puzzle_weight", &"consumable_corpse"]:
			for n: Node in get_tree().get_nodes_in_group(grp):
				if n is Node2D and n.get_parent() == get_parent():
					var n2 := n as Node2D
					if absf(n2.global_position.x - global_position.x) <= half_x and absf(n2.global_position.y - global_position.y) <= vert_tol:
						candidates.append(n2)

	for cand: Node in candidates:
		if cand == null or not is_instance_valid(cand):
			continue
		var id: int = cand.get_instance_id()
		if seen.has(id):
			continue
		seen[id] = true
		if cand is Node2D:
			var n2 := cand as Node2D
			if absf(n2.global_position.x - global_position.x) > half_x + 24.0 or absf(n2.global_position.y - global_position.y) > vert_tol + 18.0:
				continue
		if cand.has_method(&"get_weight_units"):
			var w: float = float(cand.call(&"get_weight_units"))
			total += w
			if w > 0.0 and cand.has_method(&"is_corpse") and bool(cand.call(&"is_corpse")):
				has_corpse_now = true
		elif cand.has_method(&"is_corpse") and bool(cand.call(&"is_corpse")):
			total += 1.0
			has_corpse_now = true
		elif cand.has_method(&"take_heart_damage"):
			if allow_player_weight:
				total += 1.0
			else:
				player_only_on = true

	_current_weight = total
	var should_depress: bool = _current_weight >= required_weight

	if _had_corpse_weight and not has_corpse_now and not should_depress and _depressed:
		_record_failure(&"corpse_consumed_weight_lost", "WEIGHT LOST — PLACE LOOSE WEIGHT")
		_play_slam_sfx()
	elif player_only_on and not should_depress and _feedback_timer <= 0.0:
		_record_failure(&"insufficient_weight", "NEEDS HEAVY WEIGHT")

	_had_corpse_weight = has_corpse_now
	if should_depress != _depressed:
		_set_depressed(should_depress)
	return _depressed


func _set_depressed(next_state: bool) -> void:
	_depressed = next_state
	if latch_on_activate and next_state:
		_latched = true
	if not linked_flag.is_empty():
		var gs: Node = get_node_or_null("/root/GameState")
		if gs != null and gs.has_method(&"set_flag"):
			gs.call(&"set_flag", linked_flag, next_state)
	_apply_gate_state(next_state)
	var ad: Node = get_node_or_null("/root/AudioDirector")
	if ad != null and ad.has_method(&"play_sfx_at"):
		ad.call(&"play_sfx_at", &"gear_tendon_snap" if next_state else &"bulkhead_slam", global_position, -8.0, 0.04)
	plate_state_changed.emit(next_state)
	queue_redraw()


func _apply_gate_state(open: bool) -> void:
	if linked_gate_path.is_empty():
		return
	var gate: Node2D = get_node_or_null(linked_gate_path) as Node2D
	if gate == null:
		return
	if not _gate_cached:
		_gate_base_pos = gate.position
		_gate_cached = true
	for ch: Node in gate.get_children():
		if ch is CollisionShape2D:
			var cs := ch as CollisionShape2D
			cs.set_deferred(&"disabled", open)
			cs.disabled = open


func _cache_gate_base() -> void:
	if linked_gate_path.is_empty():
		return
	var gate: Node2D = get_node_or_null(linked_gate_path) as Node2D
	if gate != null:
		_gate_base_pos = gate.position
		_gate_cached = true


func _record_failure(reason: StringName, text_msg: String) -> void:
	_last_failure_reason = reason
	_feedback_timer = 2.2
	if _feedback_label != null:
		_feedback_label.text = text_msg
		_feedback_label.visible = true
	weight_rejected.emit(reason)
	queue_redraw()


func _on_player_corpse_consumed(_ctype: StringName) -> void:
	var prev_had_corpse: bool = _had_corpse_weight
	var was_depressed: bool = _depressed
	force_evaluate()
	if prev_had_corpse and was_depressed and not _depressed and _last_failure_reason != &"corpse_consumed_weight_lost":
		_record_failure(&"corpse_consumed_weight_lost", "WEIGHT LOST — PLACE LOOSE WEIGHT")


func _check_mole_tremor() -> void:
	var p: Node = get_parent()
	if p == null:
		return
	for ch: Node in p.get_children():
		if not (ch is Node2D):
			continue
		var n2 := ch as Node2D
		if global_position.distance_to(n2.global_position) > tremor_radius_px:
			continue
		var scr: Script = ch.get_script() as Script
		if scr != null and scr.resource_path.ends_with("/mole.gd"):
			trigger_vibration_pulse(n2.global_position)
			return
		if ch.has_method(&"is_mole_burrowing") and bool(ch.call(&"is_mole_burrowing")):
			trigger_vibration_pulse(n2.global_position)
			return


func _bind_player_signal() -> void:
	if _player_bound != null and is_instance_valid(_player_bound):
		return
	var p: Node = get_parent()
	if p == null:
		return
	var pl: Node = p.get_node_or_null("Player")
	if pl != null and pl.has_signal(&"corpse_consumed"):
		var cb := Callable(self, &"_on_player_corpse_consumed")
		if not pl.is_connected(&"corpse_consumed", cb):
			pl.connect(&"corpse_consumed", cb)
		_player_bound = pl


func _play_slam_sfx() -> void:
	var ad: Node = get_node_or_null("/root/AudioDirector")
	if ad != null and ad.has_method(&"play_sfx_at"):
		ad.call(&"play_sfx_at", &"bulkhead_slam", global_position, -7.0, 0.04)


func _ensure_collider() -> void:
	for ch: Node in get_children():
		if ch is CollisionShape2D:
			return
	var cs := CollisionShape2D.new()
	cs.name = &"CollisionShape2D"
	var rect := RectangleShape2D.new()
	rect.size = Vector2(plate_width, 30.0)
	cs.shape = rect
	cs.position = Vector2(0.0, -14.0)
	add_child(cs)


func _ensure_feedback_label() -> void:
	_feedback_label = Label.new()
	_feedback_label.name = &"FeedbackLabel"
	_feedback_label.position = Vector2(-130.0, -56.0)
	_feedback_label.custom_minimum_size = Vector2(260.0, 20.0)
	_feedback_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_feedback_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_feedback_label.add_theme_font_size_override(&"font_size", 11)
	_feedback_label.add_theme_color_override(&"font_color", Color(0.92, 0.88, 0.82, 0.96))
	_feedback_label.add_theme_color_override(&"font_outline_color", COL_OUTLINE)
	_feedback_label.add_theme_constant_override(&"outline_size", 3)
	_feedback_label.visible = false
	add_child(_feedback_label)


func _draw() -> void:
	var hw: float = plate_width * 0.5
	# Heavy plinth base
	draw_rect(Rect2(Vector2(-hw - 4.0, -10.0), Vector2(plate_width + 8.0, 12.0)), COL_OUTLINE)
	draw_rect(Rect2(Vector2(-hw - 2.0, -8.0), Vector2(plate_width + 4.0, 8.0)), COL_PLINTH)

	# Movable platen physically sinks 8px when depressed
	var sink_y: float = 0.0 if _depressed else -8.0
	var platen_col: Color = COL_PLATEN_DOWN if _depressed else (COL_FAIL if _feedback_timer > 0.0 else COL_PLATEN_UP)
	draw_rect(Rect2(Vector2(-hw, sink_y - 10.0), Vector2(plate_width, 10.0)).grow(1.0), COL_OUTLINE)
	draw_rect(Rect2(Vector2(-hw, sink_y - 10.0), Vector2(plate_width, 10.0)), platen_col)

	# Non-color notch bar gauge on top edge
	var ratio: float = 1.0 if _depressed else clampf(_current_weight / maxf(required_weight, 0.01), 0.0, 1.0)
	if ratio > 0.01:
		draw_rect(Rect2(Vector2(-hw + 4.0, sink_y - 7.0), Vector2((plate_width - 8.0) * ratio, 4.0)), COL_OUTLINE)

	if accept_mole_tremor:
		# Burrow tremor icon ticks beside plate
		draw_arc(Vector2(0.0, -4.0), 16.0, PI, TAU, 12, COL_WAVE, 1.5)
	if _ripple_timer > 0.0:
		var t: float = 1.0 - (_ripple_timer / 0.75)
		draw_arc(Vector2.ZERO, 24.0 + t * tremor_radius_px * 0.55, PI, TAU, 20, Color(COL_WAVE.r, COL_WAVE.g, COL_WAVE.b, 1.0 - t), 2.5)
	if _feedback_timer > 0.0:
		# Jagged X warning mark above plate (non-color failure tell)
		draw_line(Vector2(-7.0, -34.0), Vector2(7.0, -20.0), COL_FAIL, 2.0)
		draw_line(Vector2(-7.0, -20.0), Vector2(7.0, -34.0), COL_FAIL, 2.0)
	if pulse_period_sec > 0.0:
		if is_pressure_pulse_active():
			var pt: float = fposmod(_pulse_time + pulse_phase_offset, pulse_period_sec) / maxf(pulse_active_sec, 0.05)
			var pa: float = clampf(1.0 - pt * 0.7, 0.15, 0.9)
			draw_arc(Vector2(0.0, -6.0), 18.0 + pt * 58.0, PI, TAU, 20, Color(COL_WAVE.r, COL_WAVE.g, COL_WAVE.b, pa), 2.5)
		else:
			draw_line(Vector2(-24.0, -18.0), Vector2(24.0, -18.0), Color(COL_PLATEN_UP.r, COL_PLATEN_UP.g, COL_PLATEN_UP.b, 0.45), 2.0)
