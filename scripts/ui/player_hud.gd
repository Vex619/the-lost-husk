class_name PlayerHUD
extends Control
## Diegetic Visual Bible 02 pixel-crisp survival HUD:
## 5 Hearts, Light bar (+ 5s darkness grace warning), Pebbles counter,
## Focus Heal progress bar, and Parry rim flash.
## Strict GDScript 2.0 static typing, zero coroutines.

const COL_VOID := Color("#040305")
const COL_TRACK := Color("#170A0F")
const COL_RIM := Color("#382936")
const COL_BONE := Color("#7D857B")
const COL_CRIMSON := Color("#A63434")
const COL_LIGHT := Color("#38F5FF")
const COL_XDIM_BONE := Color("#B0BAB3")
const COL_XDIM_CHALK := Color("#E0E8E2")

const XDIM_SIGIL_PIXELS: Array[String] = [
	"..XXX..",
	".X...X.",
	"X..X..X",
	"X.XXX.X",
	"X..X..X",
	".X...X.",
	"..XXX..",
]

const HEART_PIXELS: Array[String] = [
	".XX.XX.",
	"XXXXXXX",
	"XXXXXXX",
	".XXXXX.",
	"..XXX..",
	"...X...",
]

var _hearts: int = 5
var _max_hearts: int = 5
var _light: float = 80.0
var _max_light: float = 100.0
var _pebbles: int = 0
var _pebble_box_seen: bool = false
var _grace_active: bool = false
var _grace_remaining: float = 0.0
var _heal_progress: float = 0.0
var _heal_active: bool = false
var _parry_active: bool = false
var _stored_form: StringName = &""
var _active_form: StringName = &""
var _form_time_left: float = 0.0
var _form_max_time: float = 1.0
var _form_cooldown_left: float = 0.0
var _selected_ability: StringName = &""
var _ability_cooldown_left: float = 0.0
var _guard_count: int = 0
var _sci_count: int = 0
var _consume_corpse_type: StringName = &""
var _x_dim_active: bool = false
var _x_dim_portal_open: bool = false
var _light_ghost_spring: SecondOrderDynamics = null
var _light_ghost_val: float = 80.0
var _hud_anim_time: float = 0.0

var _light_lbl: Label = null
var _pebble_lbl: Label = null
var _form_lbl: Label = null
var _ability_lbl: Label = null
var _consume_lbl: Label = null


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	position = Vector2(20.0, 18.0)
	custom_minimum_size = Vector2(260.0, 140.0)
	size = Vector2(260.0, 140.0)
	z_index = 10

	_light_lbl = Label.new()
	_light_lbl.name = &"LightLabel"
	_light_lbl.position = Vector2(188.0, 22.0)
	_light_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_light_lbl.add_theme_font_size_override(&"font_size", 12)
	_light_lbl.add_theme_color_override(&"font_color", COL_BONE)
	_light_lbl.add_theme_color_override(&"font_outline_color", COL_VOID)
	_light_lbl.add_theme_constant_override(&"outline_size", 3)
	add_child(_light_lbl)

	_pebble_lbl = Label.new()
	_pebble_lbl.name = &"PebbleLabel"
	_pebble_lbl.position = Vector2(20.0, 48.0)
	_pebble_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_pebble_lbl.add_theme_font_size_override(&"font_size", 12)
	_pebble_lbl.add_theme_color_override(&"font_color", COL_BONE)
	_pebble_lbl.add_theme_color_override(&"font_outline_color", COL_VOID)
	_pebble_lbl.add_theme_constant_override(&"outline_size", 3)
	add_child(_pebble_lbl)

	_form_lbl = _make_hud_label(&"FormLabel", Vector2(0.0, 71.0))
	add_child(_form_lbl)

	_ability_lbl = _make_hud_label(&"AbilityLabel", Vector2(0.0, 94.0))
	add_child(_ability_lbl)

	_consume_lbl = _make_hud_label(&"ConsumeLabel", Vector2(0.0, 114.0))
	add_child(_consume_lbl)

	_light_ghost_spring = SecondOrderDynamics.new(1.8, 0.90, 0.0, Vector3(_light, 0.0, 0.0))
	_light_ghost_val = _light
	_sync_labels()
	_apply_hud_scale()
	var gs: Node = get_node_or_null("/root/GameState")
	if gs != null:
		_x_dim_active = bool(gs.get(&"x_dim_active"))
		_x_dim_portal_open = bool(gs.get(&"x_dim_portal_open"))
		if gs.has_signal(&"x_dim_state_changed") and not gs.is_connected(&"x_dim_state_changed", _on_x_dim_state_changed):
			gs.connect(&"x_dim_state_changed", _on_x_dim_state_changed)
	var sm: Node = get_node_or_null("/root/SettingsManager")
	if sm != null:
		if sm.has_signal(&"input_device_changed") and not sm.is_connected(&"input_device_changed", _on_input_changed):
			sm.connect(&"input_device_changed", _on_input_changed)
		if sm.has_signal(&"bindings_changed") and not sm.is_connected(&"bindings_changed", _on_bindings_or_settings_changed):
			sm.connect(&"bindings_changed", _on_bindings_or_settings_changed)
		if sm.has_signal(&"settings_changed") and not sm.is_connected(&"settings_changed", _on_bindings_or_settings_changed):
			sm.connect(&"settings_changed", _on_bindings_or_settings_changed)
	_sync_labels()
	queue_redraw()


func _exit_tree() -> void:
	var gs: Node = get_node_or_null("/root/GameState")
	if gs != null and gs.has_signal(&"x_dim_state_changed") and gs.is_connected(&"x_dim_state_changed", _on_x_dim_state_changed):
		gs.disconnect(&"x_dim_state_changed", _on_x_dim_state_changed)
	var sm: Node = get_node_or_null("/root/SettingsManager")
	if sm != null:
		if sm.has_signal(&"input_device_changed") and sm.is_connected(&"input_device_changed", _on_input_changed):
			sm.disconnect(&"input_device_changed", _on_input_changed)
		if sm.has_signal(&"bindings_changed") and sm.is_connected(&"bindings_changed", _on_bindings_or_settings_changed):
			sm.disconnect(&"bindings_changed", _on_bindings_or_settings_changed)
		if sm.has_signal(&"settings_changed") and sm.is_connected(&"settings_changed", _on_bindings_or_settings_changed):
			sm.disconnect(&"settings_changed", _on_bindings_or_settings_changed)


func _on_input_changed(_dev: StringName) -> void:
	_sync_labels()


func _on_bindings_or_settings_changed() -> void:
	_apply_hud_scale()
	_sync_labels()


func _apply_hud_scale() -> void:
	var sm: Node = get_node_or_null("/root/SettingsManager")
	var sc: float = float(sm.call(&"get_hud_scale")) if sm != null and sm.has_method(&"get_hud_scale") else 1.0
	scale = Vector2(sc, sc)


func _glyph(action: StringName, fallback: String) -> String:
	var sm: Node = get_node_or_null("/root/SettingsManager")
	if sm != null and sm.has_method(&"get_action_glyph"):
		return String(sm.call(&"get_action_glyph", action))
	return fallback


func set_hearts(current: int, max_val: int) -> void:
	_hearts = maxi(0, current)
	_max_hearts = maxi(1, max_val)
	queue_redraw()


func set_light(current: float, max_val: float) -> void:
	_light = maxf(0.0, current)
	_max_light = maxf(1.0, max_val)
	_sync_labels()
	queue_redraw()


func set_pebbles(count: int, show_box: bool = false) -> void:
	_pebbles = maxi(0, count)
	_pebble_box_seen = _pebble_box_seen or show_box or _pebbles > 0
	_sync_labels()
	queue_redraw()


func set_grace_state(active: bool, remaining_sec: float) -> void:
	_grace_active = active
	_grace_remaining = maxf(0.0, remaining_sec)
	_sync_labels()
	queue_redraw()


func set_x_dim_state(active: bool, portal_open: bool = false) -> void:
	_x_dim_active = active
	_x_dim_portal_open = portal_open
	_sync_labels()
	queue_redraw()


func _on_x_dim_state_changed(active: bool) -> void:
	var gs: Node = get_node_or_null("/root/GameState")
	var p_open: bool = gs != null and bool(gs.get(&"x_dim_portal_open"))
	set_x_dim_state(active, p_open)


func is_x_dim_indicator_visible() -> bool:
	return _x_dim_active


func get_x_dim_label_text() -> String:
	return _light_lbl.text if _light_lbl != null else ""


func set_heal_progress(progress: float, active: bool) -> void:
	_heal_progress = clampf(progress, 0.0, 1.0)
	_heal_active = active and _heal_progress > 0.001
	queue_redraw()


func set_parry_active(active: bool) -> void:
	_parry_active = active
	queue_redraw()


func set_form_status(stored_form: StringName, active_form: StringName, time_left: float, cooldown_left: float) -> void:
	var prev_active: StringName = _active_form
	_stored_form = stored_form
	_active_form = active_form
	_form_time_left = maxf(0.0, time_left)
	_form_cooldown_left = maxf(0.0, cooldown_left)
	if _active_form.is_empty():
		_form_max_time = 1.0
	elif _active_form != prev_active or _form_time_left > _form_max_time:
		_form_max_time = maxf(_form_time_left, 0.001)
	_sync_labels()
	queue_redraw()


func set_ability_status(selected_ability: StringName, cooldown_left: float, guard_count: int, sci_count: int) -> void:
	_selected_ability = selected_ability
	_ability_cooldown_left = maxf(0.0, cooldown_left)
	_guard_count = maxi(0, guard_count)
	_sci_count = maxi(0, sci_count)
	_sync_labels()
	queue_redraw()


func set_consume_prompt(corpse_type: StringName) -> void:
	_consume_corpse_type = corpse_type
	_sync_labels()
	queue_redraw()


func get_displayed_hearts() -> int:
	return _hearts


func get_displayed_light() -> float:
	return _light


func get_displayed_pebbles() -> int:
	return _pebbles


func is_grace_warning_visible() -> bool:
	return _grace_active


func is_heal_bar_visible() -> bool:
	return _heal_active


func get_displayed_form_text() -> String:
	return _form_lbl.text if (_form_lbl != null and _form_lbl.visible) else ""


func get_displayed_ability_text() -> String:
	return _ability_lbl.text if (_ability_lbl != null and _ability_lbl.visible) else ""


func is_consume_prompt_visible() -> bool:
	return not _consume_corpse_type.is_empty()


func _make_hud_label(lbl_name: StringName, pos: Vector2) -> Label:
	var lbl := Label.new()
	lbl.name = lbl_name
	lbl.position = pos
	lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	lbl.add_theme_font_size_override(&"font_size", 12)
	lbl.add_theme_color_override(&"font_color", COL_BONE)
	lbl.add_theme_color_override(&"font_outline_color", COL_VOID)
	lbl.add_theme_constant_override(&"outline_size", 3)
	return lbl


func _sync_labels() -> void:
	if _light_lbl != null:
		if _x_dim_active:
			if _x_dim_portal_open:
				_light_lbl.text = "PORTAL OPEN"
				_light_lbl.add_theme_color_override(&"font_color", COL_LIGHT)
			else:
				_light_lbl.text = "X-DIM  0"
				_light_lbl.add_theme_color_override(&"font_color", COL_XDIM_CHALK)
		elif _grace_active:
			_light_lbl.text = "DARKNESS %.1fs" % _grace_remaining
			_light_lbl.add_theme_color_override(&"font_color", COL_CRIMSON)
		else:
			_light_lbl.text = "LIGHT %d" % int(roundf(_light))
			_light_lbl.add_theme_color_override(&"font_color", COL_BONE)
	if _pebble_lbl != null:
		var show_p: bool = _pebbles > 0 or _pebble_box_seen
		_pebble_lbl.visible = show_p
		_pebble_lbl.text = "PEBBLES: %d" % _pebbles
	if _form_lbl != null:
		if not _active_form.is_empty() and _form_time_left > 0.0:
			_form_lbl.visible = true
			_form_lbl.text = "%s %.1fs" % [String(_active_form).to_upper(), _form_time_left]
			_form_lbl.add_theme_color_override(&"font_color", COL_LIGHT)
		elif _form_cooldown_left > 0.0:
			_form_lbl.visible = true
			_form_lbl.text = "SHIFT CD %.1fs" % _form_cooldown_left
			_form_lbl.add_theme_color_override(&"font_color", COL_BONE)
		elif not _stored_form.is_empty():
			_form_lbl.visible = true
			_form_lbl.text = "FORM: %s [%s]" % [String(_stored_form).to_upper(), _glyph(&"shapeshift", "R")]
			_form_lbl.add_theme_color_override(&"font_color", COL_BONE)
		else:
			_form_lbl.visible = false
			_form_lbl.text = ""
	if _ability_lbl != null:
		if not _selected_ability.is_empty():
			var ability_name: String
			match _selected_ability:
				&"static_pulse":
					ability_name = "STATIC PULSE"
				&"volatile_rupture":
					ability_name = "VOLATILE RUPTURE"
				_:
					ability_name = String(_selected_ability).replace("_", " ").to_upper()
			var text: String = "[%s] %s" % [_glyph(&"ability_cast", "V"), ability_name]
			if _ability_cooldown_left > 0.0:
				text += " (%.1fs)" % _ability_cooldown_left
				_ability_lbl.add_theme_color_override(&"font_color", COL_BONE)
			else:
				_ability_lbl.add_theme_color_override(&"font_color", COL_LIGHT)
			_ability_lbl.visible = true
			_ability_lbl.text = text
		else:
			var parts: Array[String] = []
			if _guard_count > 0:
				parts.append("GUARD %d/3" % _guard_count)
			if _sci_count > 0:
				parts.append("SCI %d/3" % _sci_count)
			if parts.is_empty():
				_ability_lbl.visible = false
				_ability_lbl.text = ""
			else:
				_ability_lbl.visible = true
				_ability_lbl.text = " | ".join(parts)
				_ability_lbl.add_theme_color_override(&"font_color", COL_BONE)
	if _consume_lbl != null:
		if not _consume_corpse_type.is_empty():
			_consume_lbl.visible = true
			_consume_lbl.text = "[%s] CONSUME %s" % [_glyph(&"consume", "E"), String(_consume_corpse_type).to_upper()]
			_consume_lbl.add_theme_color_override(&"font_color", COL_LIGHT)
		else:
			_consume_lbl.visible = false
			_consume_lbl.text = ""


func _process(delta: float) -> void:
	var dt: float = clampf(delta, 0.0, 0.05)
	_hud_anim_time = fmod(_hud_anim_time + dt, 3600.0)
	var needs_redraw: bool = false
	if _light_ghost_spring != null:
		var prev_g: float = _light_ghost_val
		if _light > _light_ghost_val:
			_light_ghost_val = _light
			_light_ghost_spring.reset_scalar(_light)
		else:
			_light_ghost_val = _light_ghost_spring.step_scalar(dt, _light)
			if absf(_light_ghost_val - _light) < 0.15:
				_light_ghost_val = _light
				_light_ghost_spring.reset_scalar(_light)
		if absf(_light_ghost_val - prev_g) > 0.05:
			needs_redraw = true
	if (not _x_dim_active and _light > 0.5) or _hearts <= 2:
		needs_redraw = true
	if needs_redraw:
		queue_redraw()


func _draw() -> void:
	# 0. Subtle dark scrim (alpha <= 0.40) anchoring top-left telemetry over any biome
	var scrim_h: float = 42.0
	if _pebbles > 0 or _pebble_box_seen:
		scrim_h = 72.0
	if _form_lbl != null and _form_lbl.visible:
		scrim_h = 94.0
	if _ability_lbl != null and _ability_lbl.visible:
		scrim_h = 114.0
	if _consume_lbl != null and _consume_lbl.visible:
		scrim_h = 136.0
	draw_rect(Rect2(Vector2(-8.0, -6.0), Vector2(268.0, scrim_h + 6.0)), Color(0.016, 0.012, 0.020, 0.38))
	draw_rect(Rect2(Vector2(-8.0, -6.0), Vector2(268.0, 1.0)), Color(0.220, 0.160, 0.210, 0.45))
	draw_rect(Rect2(Vector2(-8.0, scrim_h - 1.0), Vector2(268.0, 1.0)), Color(0.220, 0.160, 0.210, 0.32))

	# 1. Five pixel hearts (2x pixel blocks, crisp edges, subtle low-HP pulse)
	var low_hp_pulse: float = (0.5 + 0.5 * sin(_hud_anim_time * 6.5)) if _hearts <= 2 else 0.0
	for i in range(_max_hearts):
		var hx: float = float(i * 22)
		var filled: bool = i < _hearts
		var hy: float = 2.0 - (1.0 if (filled and low_hp_pulse > 0.72) else 0.0)
		_draw_heart(Vector2(hx, hy), filled)

	# 2. Light bar (180x10 px) — spring-smoothed trailing drain ribbon + subtle liquid glint
	var bar_pos := Vector2(0.0, 26.0)
	var bar_size := Vector2(180.0, 10.0)
	draw_rect(Rect2(bar_pos - Vector2(2.0, 2.0), bar_size + Vector2(4.0, 4.0)), COL_VOID)
	var rim_col: Color = COL_LIGHT if _parry_active else (COL_XDIM_BONE if _x_dim_active else COL_RIM)
	draw_rect(Rect2(bar_pos - Vector2(1.0, 1.0), bar_size + Vector2(2.0, 2.0)), rim_col)
	draw_rect(Rect2(bar_pos, bar_size), COL_VOID if _x_dim_active else COL_TRACK)
	if _x_dim_active:
		# Four crisp collapsed-gauge notches + diegetic 7x7 hollow eclipse sigil
		for notch: int in range(1, 4):
			var nx: float = bar_pos.x + roundf(bar_size.x * float(notch) * 0.25)
			draw_rect(Rect2(Vector2(nx, bar_pos.y + 2.0), Vector2(2.0, bar_size.y - 4.0)), COL_XDIM_BONE)
		_draw_xdim_sigil(Vector2(186.0, 1.0))
	else:
		var ratio: float = clampf(_light / _max_light, 0.0, 1.0)
		var ghost_ratio: float = clampf(_light_ghost_val / _max_light, ratio, 1.0)
		if ghost_ratio > ratio + 0.005:
			var gx: float = roundf(bar_size.x * ratio)
			var gw: float = maxf(1.0, roundf(bar_size.x * ghost_ratio) - gx)
			draw_rect(Rect2(Vector2(bar_pos.x + gx, bar_pos.y), Vector2(gw, bar_size.y)), Color(0.42, 0.14, 0.18, 0.90))
		var fill_col: Color = COL_CRIMSON if (_grace_active or ratio <= 0.25) else (COL_BONE if ratio <= 0.55 else COL_LIGHT)
		if ratio > 0.0:
			var fill_w: float = roundf(bar_size.x * ratio)
			draw_rect(Rect2(bar_pos, Vector2(fill_w, bar_size.y)), fill_col)
			# Subtle 2px top highlight edge + slow drifting liquid sheen along the bar
			draw_rect(Rect2(bar_pos, Vector2(fill_w, 2.0)), fill_col.lightened(0.28))
			if fill_w >= 14.0:
				var glint_x: float = fmod(_hud_anim_time * 38.0, fill_w - 8.0)
				draw_rect(Rect2(Vector2(bar_pos.x + roundf(glint_x), bar_pos.y + 2.0), Vector2(6.0, 2.0)), Color(1.0, 1.0, 1.0, 0.26))

	# 3. Focus heal slim bar right below Light bar
	if _heal_active:
		var h_pos := Vector2(0.0, 40.0)
		draw_rect(Rect2(h_pos - Vector2(1.0, 1.0), Vector2(182.0, 6.0)), COL_VOID)
		draw_rect(Rect2(h_pos, Vector2(roundf(180.0 * _heal_progress), 4.0)), COL_LIGHT)

	# 4. Pebbles stone icon + pill backing
	if _pebbles > 0 or _pebble_box_seen:
		var px: float = 0.0
		var py: float = 47.0
		draw_rect(Rect2(Vector2(px, py), Vector2(118.0, 20.0)), COL_VOID)
		draw_rect(Rect2(Vector2(px + 1.0, py + 1.0), Vector2(116.0, 18.0)), COL_RIM)
		draw_rect(Rect2(Vector2(px + 2.0, py + 2.0), Vector2(114.0, 16.0)), COL_TRACK)
		draw_rect(Rect2(Vector2(px + 6.0, py + 7.0), Vector2(8.0, 6.0)), COL_BONE)
		draw_rect(Rect2(Vector2(px + 8.0, py + 5.0), Vector2(4.0, 2.0)), COL_BONE)

	# 5. Active shapeshift slim timer bar (y=88)
	if not _active_form.is_empty() and _form_time_left > 0.0:
		var f_pos := Vector2(0.0, 88.0)
		var f_size := Vector2(180.0, 3.0)
		var f_ratio: float = clampf(_form_time_left / _form_max_time, 0.0, 1.0)
		draw_rect(Rect2(f_pos - Vector2(1.0, 1.0), f_size + Vector2(2.0, 2.0)), COL_VOID)
		draw_rect(Rect2(f_pos, f_size), COL_TRACK)
		draw_rect(Rect2(f_pos, Vector2(roundf(f_size.x * f_ratio), f_size.y)), COL_LIGHT)


func _draw_heart(origin: Vector2, filled: bool) -> void:
	var px: float = 2.0
	var fill_col: Color = COL_CRIMSON if filled else COL_TRACK
	var edge_col: Color = COL_VOID if filled else COL_RIM
	for row in range(HEART_PIXELS.size()):
		var line: String = HEART_PIXELS[row]
		for col in range(line.length()):
			if line[col] == "X":
				var pos := origin + Vector2(float(col) * px, float(row) * px)
				draw_rect(Rect2(pos - Vector2(1.0, 1.0), Vector2(px + 2.0, px + 2.0)), edge_col)
	for row in range(HEART_PIXELS.size()):
		var line: String = HEART_PIXELS[row]
		for col in range(line.length()):
			if line[col] == "X":
				var pos := origin + Vector2(float(col) * px, float(row) * px)
				draw_rect(Rect2(pos, Vector2(px, px)), fill_col)
	if filled:
		draw_rect(Rect2(origin + Vector2(2.0, 2.0), Vector2(2.0, 2.0)), COL_BONE)


func _draw_xdim_sigil(origin: Vector2) -> void:
	var px: float = 2.0
	var fg: Color = COL_LIGHT if _x_dim_portal_open else COL_XDIM_CHALK
	for row: int in range(XDIM_SIGIL_PIXELS.size()):
		var line: String = XDIM_SIGIL_PIXELS[row]
		for col: int in range(line.length()):
			if line[col] == "X":
				var pos := origin + Vector2(float(col) * px, float(row) * px)
				draw_rect(Rect2(pos - Vector2(1.0, 1.0), Vector2(px + 2.0, px + 2.0)), COL_VOID)
	for row: int in range(XDIM_SIGIL_PIXELS.size()):
		var line: String = XDIM_SIGIL_PIXELS[row]
		for col: int in range(line.length()):
			if line[col] == "X":
				var pos := origin + Vector2(float(col) * px, float(row) * px)
				draw_rect(Rect2(pos, Vector2(px, px)), fg)
