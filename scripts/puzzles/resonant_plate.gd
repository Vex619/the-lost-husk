class_name ResonantPlate
extends Area2D
## Acoustic/parry resonance plate & pitch-bell sequence primitive (OVIVO + Nine Sols rule).
## Activates from Bat sonar pulse OR cyan-parried strike deflection; explicitly rejects
## crimson strikes with distinct non-color fracture graphic, shake, and audio feedback.
## Strictly typed GDScript 2.0, zero coroutines.

signal plate_activated(plate: Node)
signal strike_rejected(reason: StringName)
signal sequence_completed(sequence_id: StringName)
signal sequence_failed(got_index: int, expected_index: int)

const COL_OUTLINE: Color = Color(0.03, 0.03, 0.04, 1.0)
const COL_METAL: Color = Color(0.32, 0.35, 0.38, 1.0)
const COL_RIM: Color = Color(0.76, 0.80, 0.78, 1.0)
const COL_CYAN: Color = Color(0.22, 0.96, 1.0, 1.0)
const COL_CRIMSON: Color = Color(0.84, 0.24, 0.24, 1.0)

@export var plate_size: Vector2 = Vector2(64.0, 64.0)
@export var accept_sonar: bool = true
@export var sonar_radius_px: float = 280.0
@export var accept_cyan_parry: bool = true
@export var reject_crimson: bool = true
@export var parry_trigger_radius: float = 240.0
@export var sequence_id: StringName = &""
@export var bell_index: int = 0
@export var expected_order: PackedInt32Array = PackedInt32Array()
@export var pitch_scale: float = 1.0
@export var is_teach_bell: bool = false
@export var unlock_flag: StringName = &""
@export var target_warden_path: NodePath = NodePath("")
@export var weak_side_duration: float = 3.2

var _activated: bool = false
var _seq_step: int = 0
var _sonar_cooldown: float = 0.0
var _ring_timer: float = 0.0
var _reject_timer: float = 0.0
var _last_failure_reason: StringName = &""
var _feedback_label: Label = null


func _ready() -> void:
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	monitoring = true
	collision_layer = 0
	collision_mask = 1
	add_to_group(&"resonant_plate")
	add_to_group(&"sound_object")
	_ensure_collider()
	_ensure_feedback_label()
	if not unlock_flag.is_empty():
		var gs: Node = get_node_or_null("/root/GameState")
		if gs != null and gs.has_method(&"has_flag") and bool(gs.call(&"has_flag", unlock_flag)):
			_activated = true
	queue_redraw()


func _physics_process(delta: float) -> void:
	_sonar_cooldown = maxf(0.0, _sonar_cooldown - delta)
	if _ring_timer > 0.0:
		_ring_timer = maxf(0.0, _ring_timer - delta)
		queue_redraw()
	if _reject_timer > 0.0:
		_reject_timer = maxf(0.0, _reject_timer - delta)
		if _feedback_label != null:
			_feedback_label.visible = _reject_timer > 0.0
		queue_redraw()

	if accept_sonar and _sonar_cooldown <= 0.0:
		var pl: Node2D = _find_player()
		if pl != null and pl.has_method(&"get_active_form"):
			if StringName(pl.call(&"get_active_form")) == &"bat":
				if pl.global_position.distance_to(global_position) <= sonar_radius_px:
					_sonar_cooldown = 1.2
					trigger_sonar_pulse()


func is_activated() -> bool:
	return _activated


func get_last_failure_reason() -> StringName:
	return _last_failure_reason


func get_sequence_progress() -> int:
	return _seq_step


func reset_sequence() -> void:
	_seq_step = 0
	_activated = false
	queue_redraw()


func trigger_sonar_pulse() -> bool:
	if not accept_sonar:
		return false
	return _activate_internal(&"sonar")


func receive_parry_deflection(origin: Vector2, _dir: Vector2, is_cyan: bool) -> bool:
	if origin.is_finite() and global_position.distance_to(origin) > parry_trigger_radius:
		return false
	if not is_cyan:
		if reject_crimson:
			_reject_crimson()
		return false
	if not accept_cyan_parry:
		return false
	return _activate_internal(&"cyan_parry")


func receive_strike(strike_kind: StringName) -> bool:
	if strike_kind == &"crimson":
		_reject_crimson()
		return false
	if strike_kind == &"cyan_parry":
		return _activate_internal(&"cyan_parry") if accept_cyan_parry else false
	_last_failure_reason = &"requires_resonance"
	_show_reject("NEEDS SONAR OR CYAN PARRY")
	strike_rejected.emit(&"requires_resonance")
	return false


func _activate_internal(source: StringName) -> bool:
	_ring_timer = 0.85
	if not sequence_id.is_empty():
		var order: PackedInt32Array = _resolve_expected_order()
		if order.is_empty():
			return false
		var cur_step: int = clampi(_seq_step, 0, order.size() - 1)
		if _seq_step >= order.size():
			return true
		var expected_bell: int = order[cur_step]
		if bell_index != expected_bell:
			_last_failure_reason = &"wrong_bell_order"
			_play_sfx(&"unparryable_warn_cue", -6.0, 0.62)
			_show_reject("WRONG BELL ORDER — RESET")
			for sib: ResonantPlate in _get_sequence_siblings():
				sib.reset_sequence()
			sequence_failed.emit(bell_index, expected_bell)
			return false
		_activated = true
		var next_step: int = _seq_step + 1
		for sib: ResonantPlate in _get_sequence_siblings():
			sib._seq_step = next_step
		_play_sfx(&"shrine_vigil_chime", -9.0, pitch_scale)
		plate_activated.emit(self)
		if next_step >= order.size():
			if not unlock_flag.is_empty():
				var gs: Node = get_node_or_null("/root/GameState")
				if gs != null and gs.has_method(&"set_flag"):
					gs.call(&"set_flag", unlock_flag, true)
			_play_sfx(&"mv_cache_unlock", -5.0, 1.0)
			sequence_completed.emit(sequence_id)
		queue_redraw()
		return true

	_activated = true
	if not unlock_flag.is_empty():
		var gs_s: Node = get_node_or_null("/root/GameState")
		if gs_s != null and gs_s.has_method(&"set_flag"):
			gs_s.call(&"set_flag", unlock_flag, true)
	if not target_warden_path.is_empty():
		var warden: Node = get_node_or_null(target_warden_path)
		if warden != null and is_instance_valid(warden) and warden.has_method(&"expose_weak_side"):
			warden.call(&"expose_weak_side", weak_side_duration)
	_play_sfx(&"parry_clang_impact" if source == &"cyan_parry" else &"shrine_vigil_chime", -6.0, pitch_scale)
	plate_activated.emit(self)
	queue_redraw()
	return true


func _reject_crimson() -> void:
	_last_failure_reason = &"crimson_unparryable"
	_play_sfx(&"unparryable_warn_cue", -5.0, 0.86)
	_show_reject("CRIMSON REJECTED — DEFLECT CYAN")
	strike_rejected.emit(&"crimson_unparryable")


func _show_reject(msg: String) -> void:
	_reject_timer = 1.6
	if _feedback_label != null:
		_feedback_label.text = msg
		_feedback_label.visible = true
	queue_redraw()


func _resolve_expected_order() -> PackedInt32Array:
	if not expected_order.is_empty():
		return expected_order
	for sib: ResonantPlate in _get_sequence_siblings():
		if not sib.expected_order.is_empty():
			return sib.expected_order
	return PackedInt32Array()


func _get_sequence_siblings() -> Array[ResonantPlate]:
	var out: Array[ResonantPlate] = []
	if not is_inside_tree() or get_tree() == null:
		out.append(self)
		return out
	for n: Node in get_tree().get_nodes_in_group(&"resonant_plate"):
		if n is ResonantPlate and n.get_parent() == get_parent():
			var rp := n as ResonantPlate
			if rp.sequence_id == sequence_id:
				out.append(rp)
	return out


func _find_player() -> Node2D:
	var p: Node = get_parent()
	if p != null:
		var cand: Node2D = p.get_node_or_null("Player") as Node2D
		if cand != null:
			return cand
	if is_inside_tree() and get_tree() != null:
		return get_tree().get_first_node_in_group(&"player") as Node2D
	return null


func _play_sfx(key: StringName, vol_db: float, pitch: float) -> void:
	var ad: Node = get_node_or_null("/root/AudioDirector")
	if ad != null and ad.has_method(&"play_sfx_at"):
		ad.call(&"play_sfx_at", key, global_position, vol_db, 0.03, &"SFX", pitch)


func _ensure_collider() -> void:
	for ch: Node in get_children():
		if ch is CollisionShape2D:
			return
	var cs := CollisionShape2D.new()
	cs.name = &"CollisionShape2D"
	var rect := RectangleShape2D.new()
	rect.size = plate_size
	cs.shape = rect
	add_child(cs)


func _ensure_feedback_label() -> void:
	_feedback_label = Label.new()
	_feedback_label.name = &"FeedbackLabel"
	_feedback_label.position = Vector2(-130.0, -56.0)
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
	var shake_x: float = (sin(_reject_timer * 50.0) * 4.0) if _reject_timer > 0.0 else 0.0
	var c := Vector2(shake_x, 0.0)
	var r: float = minf(plate_size.x, plate_size.y) * 0.44

	draw_circle(c, r + 3.0, COL_OUTLINE)
	draw_circle(c, r, COL_CYAN if _activated else COL_METAL)
	draw_arc(c, r - 4.0, 0.0, TAU, 24, COL_OUTLINE if _activated else COL_RIM, 2.0)

	# Non-color Roman notch bars (I, II, III) for bell order readability
	if bell_index > 0:
		var count: int = clampi(bell_index, 1, 5)
		var spacing: float = 7.0
		var start_x: float = -0.5 * float(count - 1) * spacing
		for i: int in range(count):
			var nx: float = c.x + start_x + float(i) * spacing
			draw_line(Vector2(nx, c.y - 9.0), Vector2(nx, c.y + 9.0), COL_OUTLINE if _activated else COL_RIM, 2.5)
	else:
		# Diamond resonance emblem for parry/warden plates
		var d := PackedVector2Array([
			c + Vector2(0.0, -10.0),
			c + Vector2(10.0, 0.0),
			c + Vector2(0.0, 10.0),
			c + Vector2(-10.0, 0.0),
		])
		draw_polyline(PackedVector2Array([d[0], d[1], d[2], d[3], d[0]]), COL_OUTLINE if _activated else COL_CYAN, 2.0)

	if is_teach_bell and not _activated:
		draw_arc(c, r + 9.0, 0.0, TAU, 20, Color(COL_RIM.r, COL_RIM.g, COL_RIM.b, 0.55), 1.5)

	if _ring_timer > 0.0:
		var t: float = 1.0 - (_ring_timer / 0.85)
		draw_arc(c, r + t * 56.0, 0.0, TAU, 28, Color(COL_CYAN.r, COL_CYAN.g, COL_CYAN.b, 1.0 - t), 2.5)

	if _reject_timer > 0.0:
		# Distinct jagged X fracture mark (non-color crimson/order reject cue)
		draw_line(c + Vector2(-r, -r), c + Vector2(r, r), COL_CRIMSON, 3.0)
		draw_line(c + Vector2(-r, r), c + Vector2(r, -r), COL_CRIMSON, 3.0)
