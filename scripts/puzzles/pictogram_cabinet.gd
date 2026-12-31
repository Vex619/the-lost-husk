class_name PictogramCabinet
extends Area2D
## Three-drawer clinical specimen triage cabinet (R_SCI optional puzzle).
## Non-color pictograms: Pressure (dial + inward arrows), Light (sunburst), Heat (wavy lines).
## Includes a riveted wall triage placard showing order so zero pixel-hunting is needed.
## Strictly typed GDScript 2.0, zero coroutines.

signal drawer_opened(drawer_idx: int)
signal triage_solved
signal triage_failed(got_idx: int, expected_idx: int)

const PICTOGRAMS: Array[StringName] = [&"pressure", &"light", &"heat"]
const COL_OUTLINE: Color = Color(0.03, 0.03, 0.04, 1.0)
const COL_BODY: Color = Color(0.24, 0.27, 0.28, 1.0)
const COL_DRAWER: Color = Color(0.36, 0.40, 0.40, 1.0)
const COL_ICON: Color = Color(0.86, 0.90, 0.87, 1.0)
const COL_SOLVED: Color = Color(0.23, 0.90, 0.64, 1.0)
const COL_FAIL: Color = Color(0.86, 0.34, 0.34, 1.0)

@export var expected_order: PackedInt32Array = PackedInt32Array([0, 1, 2])
@export var unlock_flag: StringName = &"rsci_cabinet_solved"
@export var research_token_flag: StringName = &"rsci_research_token"

var _drawer_open: Array[bool] = [false, false, false]
var _progress: int = 0
var _solved: bool = false
var _selected_drawer: int = 0
var _player_inside: bool = false
var _reject_timer: float = 0.0
var _last_failure_reason: StringName = &""
var _feedback_label: Label = null
var _hint_label: Label = null


func _ready() -> void:
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	monitoring = true
	collision_layer = 0
	collision_mask = 1
	add_to_group(&"pictogram_cabinet")
	_ensure_collider()
	_ensure_labels()
	body_entered.connect(_on_body_entered)
	body_exited.connect(_on_body_exited)

	var gs: Node = get_node_or_null("/root/GameState")
	if gs != null and not unlock_flag.is_empty() and bool(gs.call(&"has_flag", unlock_flag)):
		_solved = true
		_progress = expected_order.size()
		_drawer_open = [true, true, true]
	queue_redraw()


func _physics_process(delta: float) -> void:
	if _reject_timer > 0.0:
		_reject_timer = maxf(0.0, _reject_timer - delta)
		if _feedback_label != null:
			_feedback_label.visible = _reject_timer > 0.0
		queue_redraw()

	if _hint_label != null:
		_hint_label.visible = _player_inside and not _solved

	if not _player_inside or _solved:
		return
	var pl: Node2D = _find_player()
	if pl != null:
		var rel_x: float = pl.global_position.x - global_position.x
		var next_sel: int = 0 if rel_x < -22.0 else (2 if rel_x > 22.0 else 1)
		if next_sel != _selected_drawer:
			_selected_drawer = next_sel
			queue_redraw()
	if InputMap.has_action(&"consume") and Input.is_action_just_pressed(&"consume"):
		select_drawer(_selected_drawer)


func select_drawer(drawer_idx: int) -> bool:
	if _solved or drawer_idx < 0 or drawer_idx >= 3:
		return false
	if expected_order.is_empty():
		return false
	var expected_idx: int = expected_order[clampi(_progress, 0, expected_order.size() - 1)]
	if drawer_idx != expected_idx:
		_last_failure_reason = &"wrong_triage_order"
		_progress = 0
		_drawer_open = [false, false, false]
		_reject_timer = 1.8
		if _feedback_label != null:
			_feedback_label.text = "WRONG DRAWER — CHECK TRIAGE ORDER"
			_feedback_label.visible = true
		_play_sfx(&"unparryable_warn_cue", -6.0, 0.82)
		triage_failed.emit(drawer_idx, expected_idx)
		queue_redraw()
		return false

	_drawer_open[drawer_idx] = true
	_progress += 1
	_play_sfx(&"gear_tendon_snap", -6.0, 0.90 + 0.15 * float(_progress))
	drawer_opened.emit(drawer_idx)
	if _progress >= expected_order.size():
		_solved = true
		var gs: Node = get_node_or_null("/root/GameState")
		if gs != null and gs.has_method(&"set_flag"):
			if not unlock_flag.is_empty():
				gs.call(&"set_flag", unlock_flag, true)
			if not research_token_flag.is_empty():
				gs.call(&"set_flag", research_token_flag, true)
		_play_sfx(&"mv_cache_unlock", -5.0, 1.0)
		_play_sfx(&"shrine_vigil_chime", -9.0, 1.15)
		triage_solved.emit()
	queue_redraw()
	return true


func is_solved() -> bool:
	return _solved


func get_progress() -> int:
	return _progress


func get_last_failure_reason() -> StringName:
	return _last_failure_reason


func get_drawer_pictograms() -> Array[StringName]:
	return PICTOGRAMS.duplicate()


func _on_body_entered(body: Node2D) -> void:
	if body.has_method(&"take_heart_damage"):
		_player_inside = true
		queue_redraw()


func _on_body_exited(body: Node2D) -> void:
	if body.has_method(&"take_heart_damage"):
		_player_inside = false
		queue_redraw()


func _find_player() -> Node2D:
	var p: Node = get_parent()
	if p != null:
		var cand: Node2D = p.get_node_or_null("Player") as Node2D
		if cand != null:
			return cand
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
	rect.size = Vector2(156.0, 76.0)
	cs.shape = rect
	cs.position = Vector2(0.0, -38.0)
	add_child(cs)


func _ensure_labels() -> void:
	_feedback_label = Label.new()
	_feedback_label.name = &"FeedbackLabel"
	_feedback_label.position = Vector2(-140.0, -108.0)
	_feedback_label.custom_minimum_size = Vector2(280.0, 20.0)
	_feedback_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_feedback_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_feedback_label.add_theme_font_size_override(&"font_size", 11)
	_feedback_label.add_theme_color_override(&"font_color", Color(0.95, 0.86, 0.82, 0.96))
	_feedback_label.add_theme_color_override(&"font_outline_color", COL_OUTLINE)
	_feedback_label.add_theme_constant_override(&"outline_size", 3)
	_feedback_label.visible = false
	add_child(_feedback_label)

	_hint_label = Label.new()
	_hint_label.name = &"HintLabel"
	_hint_label.position = Vector2(-110.0, -86.0)
	_hint_label.custom_minimum_size = Vector2(220.0, 18.0)
	_hint_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_hint_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hint_label.add_theme_font_size_override(&"font_size", 11)
	_hint_label.add_theme_color_override(&"font_color", COL_ICON)
	_hint_label.add_theme_color_override(&"font_outline_color", COL_OUTLINE)
	_hint_label.add_theme_constant_override(&"outline_size", 3)
	_hint_label.text = "[E] PULL DRAWER (I:P  II:L  III:H)"
	_hint_label.visible = false
	add_child(_hint_label)


func _draw() -> void:
	var shake_x: float = (sin(_reject_timer * 50.0) * 3.0) if _reject_timer > 0.0 else 0.0
	# Cabinet frame
	var cab := Rect2(Vector2(-74.0 + shake_x, -64.0), Vector2(148.0, 64.0))
	draw_rect(cab.grow(2.0), COL_OUTLINE)
	draw_rect(cab, COL_BODY)

	# 3 drawers with non-color geometric pictograms
	for i: int in range(3):
		var dx: float = -66.0 + float(i) * 46.0 + shake_x
		var drop: float = 8.0 if _drawer_open[i] else 0.0
		var dr := Rect2(Vector2(dx, -54.0 + drop), Vector2(40.0, 44.0))
		draw_rect(dr.grow(1.0), COL_OUTLINE)
		draw_rect(dr, COL_SOLVED if _drawer_open[i] else COL_DRAWER)
		var ic := Vector2(dx + 20.0, -32.0 + drop)
		_draw_pictogram(ic, i, COL_OUTLINE if _drawer_open[i] else COL_ICON)
		# Highlight bracket under targeted drawer
		if _player_inside and not _solved and _selected_drawer == i:
			draw_line(Vector2(dx + 4.0, -2.0), Vector2(dx + 36.0, -2.0), COL_ICON, 2.5)

	# Riveted wall triage placard showing I -> II -> III order
	var plac := Rect2(Vector2(-48.0, -82.0), Vector2(96.0, 14.0))
	draw_rect(plac, COL_OUTLINE)
	draw_rect(plac.grow(-1.0), Color(0.16, 0.18, 0.19, 1.0))
	for step_i: int in range(mini(expected_order.size(), 3)):
		var pc := Vector2(-30.0 + float(step_i) * 30.0, -75.0)
		_draw_small_pictogram(pc, expected_order[step_i], COL_SOLVED if step_i < _progress else COL_ICON)
	if _reject_timer > 0.0:
		draw_line(Vector2(-10.0, -40.0), Vector2(10.0, -20.0), COL_FAIL, 3.0)
		draw_line(Vector2(-10.0, -20.0), Vector2(10.0, -40.0), COL_FAIL, 3.0)


func _draw_pictogram(center: Vector2, idx: int, col: Color) -> void:
	match idx:
		0: # Pressure: dial + inward arrows
			draw_arc(center, 9.0, 0.0, TAU, 16, col, 2.0)
			draw_line(center + Vector2(-14.0, 0.0), center + Vector2(-5.0, 0.0), col, 2.0)
			draw_line(center + Vector2(14.0, 0.0), center + Vector2(5.0, 0.0), col, 2.0)
		1: # Light: 8-ray sunburst
			draw_circle(center, 4.0, col)
			for r_i: int in range(8):
				var a: float = float(r_i) * TAU / 8.0
				var dir := Vector2(cos(a), sin(a))
				draw_line(center + dir * 6.0, center + dir * 11.0, col, 1.8)
		2: # Heat: 3 rising wavy thermal lines
			for h_i: int in range(-1, 2):
				var bx: float = center.x + float(h_i) * 7.0
				var pts := PackedVector2Array([
					Vector2(bx - 2.0, center.y + 9.0),
					Vector2(bx + 2.0, center.y + 2.0),
					Vector2(bx - 2.0, center.y - 4.0),
					Vector2(bx + 2.0, center.y - 10.0),
				])
				draw_polyline(pts, col, 1.8)


func _draw_small_pictogram(center: Vector2, idx: int, col: Color) -> void:
	match idx:
		0:
			draw_arc(center, 4.0, 0.0, TAU, 10, col, 1.5)
		1:
			draw_circle(center, 2.5, col)
			draw_line(center + Vector2(-5.0, 0.0), center + Vector2(5.0, 0.0), col, 1.2)
			draw_line(center + Vector2(0.0, -5.0), center + Vector2(0.0, 5.0), col, 1.2)
		2:
			draw_line(center + Vector2(-3.0, 4.0), center + Vector2(-1.0, -4.0), col, 1.4)
			draw_line(center + Vector2(2.0, 4.0), center + Vector2(4.0, -4.0), col, 1.4)
