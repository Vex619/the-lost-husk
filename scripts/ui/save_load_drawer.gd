class_name SaveLoadDrawer
extends Control
## 4-slot save archive drawer (Slot 0 Autosave + Manual Slots 1..3).
## Zero coroutines, atomic SaveManager backend, mid-boss manual save guard.

@export var allow_save: bool = true

var _slots_box: VBoxContainer = null
var _close_btn: Button = null
var _first_focus: Control = null


func _ready() -> void:
	theme = OssuaryTheme.build_theme()
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	_build_ui()
	_rebuild_slots()
	focus_initial()


func focus_initial() -> void:
	if _first_focus != null and is_instance_valid(_first_focus):
		_first_focus.grab_focus()
	elif _close_btn != null and is_instance_valid(_close_btn):
		_close_btn.grab_focus()


func _build_ui() -> void:
	var dim := ColorRect.new()
	dim.color = Color(0.016, 0.012, 0.020, 0.80)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(dim)

	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(center)

	var frame := PanelContainer.new()
	frame.name = &"SaveArchiveFrame"
	frame.custom_minimum_size = Vector2(780.0, 0.0)
	frame.add_theme_stylebox_override(&"panel", OssuaryTheme.make_frame_style(OssuaryTheme.COL_SHADOW, OssuaryTheme.COL_RIM, 2, 24, 20))
	center.add_child(frame)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override(&"separation", 12)
	frame.add_child(vbox)

	var title := Label.new()
	title.text = "ARCHIVE SLOTS"
	title.add_theme_font_size_override(&"font_size", 24)
	title.add_theme_color_override(&"font_color", OssuaryTheme.COL_BODY)
	vbox.add_child(title)

	if not allow_save:
		var gs: Node = get_node_or_null("/root/GameState")
		var in_room: bool = gs != null and not StringName(gs.get(&"current_room_id")).is_empty()
		if in_room:
			var warn := Label.new()
			warn.text = "MANUAL SAVE DISABLED DURING ACTIVE BOSS ENCOUNTER"
			warn.add_theme_font_size_override(&"font_size", 13)
			warn.add_theme_color_override(&"font_color", Color("#E07474"))
			vbox.add_child(warn)

	vbox.add_child(HSeparator.new())

	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(0.0, 384.0)
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	vbox.add_child(scroll)

	_slots_box = VBoxContainer.new()
	_slots_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_slots_box.add_theme_constant_override(&"separation", 10)
	scroll.add_child(_slots_box)

	var footer := HBoxContainer.new()
	footer.alignment = BoxContainer.ALIGNMENT_END
	vbox.add_child(footer)

	_close_btn = Button.new()
	_close_btn.name = &"CloseArchiveButton"
	_close_btn.text = "CLOSE [ESC]"
	_close_btn.custom_minimum_size = Vector2(180.0, 44.0)
	_close_btn.focus_mode = Control.FOCUS_ALL
	_close_btn.pressed.connect(_on_close)
	OssuaryTheme.wire_button_feedback(_close_btn, false)
	footer.add_child(_close_btn)


func _rebuild_slots() -> void:
	for ch: Node in _slots_box.get_children():
		ch.queue_free()
	_first_focus = null
	var sm: Node = get_node_or_null("/root/SaveManager")
	var gs: Node = get_node_or_null("/root/GameState")
	var active_slot: int = int(gs.get(&"active_save_slot")) if gs != null else -1
	var slot_count: int = int(sm.get(&"MANUAL_SLOT_COUNT")) if sm != null else 3

	for idx: int in range(slot_count + 1):
		var sum: Dictionary = sm.call(&"get_slot_summary", idx) as Dictionary if sm != null else {}
		var is_valid: bool = bool(sum.get("valid", false))
		var is_active: bool = is_valid and (idx == active_slot)
		var row_panel := PanelContainer.new()
		row_panel.name = StringName("SlotRow_%d" % idx)
		var is_corrupt: bool = bool(sum.get("exists", false)) and not is_valid
		var row_bg: Color = OssuaryTheme.COL_FOG_MID if is_active else OssuaryTheme.COL_OXBLOOD
		var border_col: Color = OssuaryTheme.COL_WARN if is_corrupt else OssuaryTheme.COL_STONE_RIM
		var row_box := OssuaryTheme.make_frame_style(row_bg, border_col, 2, 16, 12)
		if is_active:
			row_box.border_width_left = 4
		row_panel.add_theme_stylebox_override(&"panel", row_box)
		_slots_box.add_child(row_panel)

		var hbox := HBoxContainer.new()
		hbox.add_theme_constant_override(&"separation", 12)
		row_panel.add_child(hbox)

		var info := VBoxContainer.new()
		info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		info.add_theme_constant_override(&"separation", 4)
		hbox.add_child(info)

		var title_row := HBoxContainer.new()
		title_row.add_theme_constant_override(&"separation", 10)
		info.add_child(title_row)

		var slot_title := Label.new()
		slot_title.text = "AUTOSAVE (SLOT 0)" if idx == 0 else ("MANUAL ARCHIVE %d" % idx)
		slot_title.add_theme_font_size_override(&"font_size", 16)
		slot_title.add_theme_color_override(&"font_color", OssuaryTheme.COL_BODY)
		title_row.add_child(slot_title)

		if is_active:
			var act_lbl := Label.new()
			act_lbl.text = "[ACTIVE]"
			act_lbl.add_theme_font_size_override(&"font_size", 13)
			act_lbl.add_theme_color_override(&"font_color", OssuaryTheme.COL_CYAN)
			title_row.add_child(act_lbl)

		var meta := Label.new()
		meta.add_theme_font_size_override(&"font_size", 13)
		if not bool(sum.get("exists", false)):
			meta.text = "EMPTY"
			meta.add_theme_color_override(&"font_color", OssuaryTheme.COL_BONE)
		elif not is_valid:
			meta.text = "ERROR: %s" % String(sum.get("message", "Corrupt file."))
			meta.add_theme_color_override(&"font_color", OssuaryTheme.COL_WARN)
		else:
			var tier_names: Array[String] = ["INTACT", "FRACTURED", "CONSUMED"]
			var tier_s: String = tier_names[clampi(int(sum.get("tier", 0)), 0, 2)]
			var bak_tag: String = "  |  BACKUP RESTORED" if bool(sum.get("used_backup", false)) else ""
			meta.text = "ROOM %s  |  SEALS %d/3  |  DEATHS %d  |  %s  |  %s%s" % [
				String(sum.get("room_id", "R1")),
				int(sum.get("seals", 0)),
				int(sum.get("deaths", 0)),
				tier_s,
				OssuaryTheme.format_playtime(float(sum.get("playtime_sec", 0.0))),
				bak_tag,
			]
			meta.add_theme_color_override(&"font_color", OssuaryTheme.COL_CYAN if bool(sum.get("used_backup", false)) else OssuaryTheme.COL_BONE)
		info.add_child(meta)

		var btns := HBoxContainer.new()
		btns.add_theme_constant_override(&"separation", 8)
		hbox.add_child(btns)

		if idx > 0 and allow_save:
			var save_b := Button.new()
			save_b.name = StringName("SaveSlot_%d" % idx)
			save_b.text = "SAVE"
			save_b.custom_minimum_size = Vector2(92.0, 42.0)
			save_b.focus_mode = Control.FOCUS_ALL
			var s_idx: int = idx
			save_b.pressed.connect(func() -> void: _on_save_slot(s_idx))
			OssuaryTheme.wire_button_feedback(save_b, false)
			btns.add_child(save_b)
			if _first_focus == null:
				_first_focus = save_b

		if is_valid:
			var load_b := Button.new()
			load_b.name = StringName("LoadSlot_%d" % idx)
			load_b.text = "LOAD"
			load_b.custom_minimum_size = Vector2(92.0, 42.0)
			load_b.focus_mode = Control.FOCUS_ALL
			var l_idx: int = idx
			load_b.pressed.connect(func() -> void: _on_load_slot(l_idx))
			OssuaryTheme.wire_button_feedback(load_b, false)
			btns.add_child(load_b)
			if _first_focus == null:
				_first_focus = load_b

		if bool(sum.get("exists", false)):
			var del_b := Button.new()
			del_b.name = StringName("DeleteSlot_%d" % idx)
			del_b.text = "DELETE"
			del_b.custom_minimum_size = Vector2(98.0, 42.0)
			del_b.focus_mode = Control.FOCUS_ALL
			del_b.add_theme_stylebox_override(&"normal", OssuaryTheme.make_frame_style(OssuaryTheme.COL_OXBLOOD, OssuaryTheme.COL_WARN, 2, 12, 8))
			del_b.add_theme_stylebox_override(&"hover", OssuaryTheme.make_frame_style(OssuaryTheme.COL_MAROON, OssuaryTheme.COL_WARN.lightened(0.22), 2, 12, 8))
			var del_focus := OssuaryTheme.make_frame_style(OssuaryTheme.COL_MAROON, Color("#E06C6C"), 2, 12, 8)
			del_focus.border_width_left = 4
			del_b.add_theme_stylebox_override(&"focus", del_focus)
			del_b.add_theme_color_override(&"font_color", Color("#E28A8A"))
			del_b.add_theme_color_override(&"font_hover_color", Color("#FFA8A8"))
			del_b.add_theme_color_override(&"font_focus_color", Color("#FFB8B8"))
			var d_idx: int = idx
			del_b.pressed.connect(func() -> void: _on_delete_slot(d_idx))
			OssuaryTheme.wire_button_feedback(del_b, false)
			btns.add_child(del_b)


func _on_save_slot(slot_idx: int) -> void:
	var sm: Node = get_node_or_null("/root/SaveManager")
	if sm != null:
		sm.call(&"save_slot", slot_idx)
		_rebuild_slots()
		focus_initial()


func _on_load_slot(slot_idx: int) -> void:
	var sm: Node = get_node_or_null("/root/SaveManager")
	if sm != null:
		sm.call(&"load_slot", slot_idx)


func _on_delete_slot(slot_idx: int) -> void:
	var ui: Node = get_node_or_null("/root/UIManager")
	if ui != null:
		ui.call(&"open_confirm", "DELETE ARCHIVE", "Permanently remove save slot %d and its backup?" % slot_idx, Callable(self, &"_confirm_delete").bind(slot_idx), "DELETE")


func _confirm_delete(slot_idx: int) -> void:
	var sm: Node = get_node_or_null("/root/SaveManager")
	if sm != null:
		sm.call(&"delete_slot", slot_idx)
		_rebuild_slots()
		focus_initial()


func _on_close() -> void:
	var ui: Node = get_node_or_null("/root/UIManager")
	if ui != null:
		ui.call(&"pop_screen", false)
