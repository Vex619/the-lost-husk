class_name PauseMenu
extends Control
## Visual Bible 02 pause menu pushed onto UIManager screen stack.
## Zero coroutines, full gamepad + keyboard focus loop, mid-boss manual save guard.

var _buttons: Array[Button] = []


func _ready() -> void:
	theme = OssuaryTheme.build_theme()
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	_build_ui()
	focus_initial()


func focus_initial() -> void:
	if not _buttons.is_empty() and is_instance_valid(_buttons[0]):
		_buttons[0].grab_focus()


func _build_ui() -> void:
	var dim := ColorRect.new()
	dim.name = &"PauseDimBackdrop"
	dim.color = Color(0.016, 0.012, 0.020, 0.78)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(dim)

	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(center)

	var panel := PanelContainer.new()
	panel.name = &"PauseFrame"
	panel.custom_minimum_size = Vector2(460.0, 0.0)
	panel.add_theme_stylebox_override(&"panel", OssuaryTheme.make_frame_style(OssuaryTheme.COL_SHADOW, OssuaryTheme.COL_RIM, 2, 28, 24))
	center.add_child(panel)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override(&"separation", 10)
	panel.add_child(vbox)

	var header := Label.new()
	header.name = &"PauseHeader"
	header.text = "CONTAINMENT PAUSED"
	header.add_theme_font_size_override(&"font_size", 24)
	header.add_theme_color_override(&"font_color", OssuaryTheme.COL_BODY)
	vbox.add_child(header)

	var gs: Node = get_node_or_null("/root/GameState")
	var rid: String = String(gs.get(&"current_room_id")) if gs != null else "R1"
	var hp: int = int(gs.get(&"hearts")) if gs != null else 5
	var mhp: int = int(gs.get(&"max_hearts")) if gs != null else 5
	var seals: int = int(gs.call(&"get_seal_count")) if gs != null and gs.has_method(&"get_seal_count") else 0
	var ptime: float = float(gs.get(&"playtime_sec")) if gs != null else 0.0

	var summary := Label.new()
	summary.name = &"PauseSummary"
	summary.text = "%s   |   HP %d/%d   |   SEALS %d/3   |   %s" % [rid, hp, mhp, seals, OssuaryTheme.format_playtime(ptime)]
	summary.add_theme_font_size_override(&"font_size", 13)
	summary.add_theme_color_override(&"font_color", OssuaryTheme.COL_BONE)
	vbox.add_child(summary)

	vbox.add_child(HSeparator.new())

	_buttons.clear()
	_add_btn(vbox, &"ResumeButton", "RESUME", _on_resume)
	_add_btn(vbox, &"JournalButton", "FIELD JOURNAL", _on_journal)
	_add_btn(vbox, &"SaveLoadButton", "SAVE / LOAD", _on_save_load)
	_add_btn(vbox, &"SettingsButton", "SETTINGS", _on_settings)
	_add_btn(vbox, &"ReturnTitleButton", "RETURN TO TITLE", _on_return_title)
	_add_btn(vbox, &"QuitButton", "QUIT TO DESKTOP", _on_quit)

	for i: int in range(_buttons.size()):
		var prev_b: Button = _buttons[(i - 1 + _buttons.size()) % _buttons.size()]
		var next_b: Button = _buttons[(i + 1) % _buttons.size()]
		_buttons[i].focus_neighbor_top = prev_b.get_path()
		_buttons[i].focus_neighbor_bottom = next_b.get_path()

	vbox.add_child(HSeparator.new())
	var st: Node = get_node_or_null("/root/SettingsManager")
	var is_pad: bool = st != null and StringName(st.get(&"last_input_device")) == &"gamepad"
	var footer_hint := Label.new()
	footer_hint.name = &"PauseFooterHint"
	footer_hint.text = "[START] RESUME   |   [SELECT] FIELD JOURNAL" if is_pad else "[ESC] RESUME   |   [TAB] FIELD JOURNAL"
	footer_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	footer_hint.add_theme_font_size_override(&"font_size", 13)
	footer_hint.add_theme_color_override(&"font_color", OssuaryTheme.COL_BONE)
	vbox.add_child(footer_hint)


func _add_btn(parent: VBoxContainer, btn_name: StringName, text_val: String, handler: Callable) -> void:
	var btn := Button.new()
	btn.name = btn_name
	btn.text = text_val
	btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
	btn.custom_minimum_size = Vector2(0.0, 44.0)
	btn.focus_mode = Control.FOCUS_ALL
	btn.add_theme_font_size_override(&"font_size", 16)
	btn.pressed.connect(handler)
	OssuaryTheme.wire_button_feedback(btn, true)
	parent.add_child(btn)
	_buttons.append(btn)


func _is_boss_active() -> bool:
	var cur: Node = get_tree().current_scene
	if cur != null and cur.has_method(&"is_boss_health_visible"):
		return bool(cur.call(&"is_boss_health_visible"))
	return false


func _on_resume() -> void:
	var ui: Node = get_node_or_null("/root/UIManager")
	if ui != null:
		ui.call(&"pop_screen", false)


func _on_journal() -> void:
	var ui: Node = get_node_or_null("/root/UIManager")
	if ui != null:
		ui.call(&"open_field_journal", 0)


func _on_save_load() -> void:
	var ui: Node = get_node_or_null("/root/UIManager")
	if ui != null:
		ui.call(&"open_save_load_drawer", not _is_boss_active())


func _on_settings() -> void:
	var ui: Node = get_node_or_null("/root/UIManager")
	if ui != null:
		ui.call(&"open_settings", false)


func _on_return_title() -> void:
	var ui: Node = get_node_or_null("/root/UIManager")
	if ui != null:
		ui.call(&"open_confirm", "RETURN TO TITLE", "Unsaved progress since your last checkpoint or manual save will be lost.", Callable(self, &"_confirm_return_title"), "RETURN")


func _confirm_return_title() -> void:
	var gs: Node = get_node_or_null("/root/GameState")
	if gs != null and gs.has_method(&"return_to_title"):
		gs.call(&"return_to_title")


func _on_quit() -> void:
	var ui: Node = get_node_or_null("/root/UIManager")
	if ui != null:
		ui.call(&"open_confirm", "QUIT TO DESKTOP", "Close The Lost Husk? Save in a manual slot first to preserve current progress.", Callable(self, &"_confirm_quit"), "QUIT")


func _confirm_quit() -> void:
	get_tree().quit()
