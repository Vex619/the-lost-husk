extends CanvasLayer
## Global retail screen stack, safe-area inset container, focus trap, and SaveManager toast overlay.
## Layer 20, PROCESS_MODE_ALWAYS, strict GDScript 2.0 static typing, zero coroutines.

const PAUSE_MENU_SCRIPT: Script = preload("res://scripts/ui/pause_menu.gd")
const SETTINGS_PANEL_SCRIPT: Script = preload("res://scripts/ui/settings_panel.gd")
const SAVE_DRAWER_SCRIPT: Script = preload("res://scripts/ui/save_load_drawer.gd")
const FIELD_JOURNAL_SCRIPT: Script = preload("res://scripts/ui/field_journal.gd")

var _safe_margin: MarginContainer = null
var _stack: Array[Dictionary] = []
var _base_screen: Control = null
var _toast_panel: PanelContainer = null
var _toast_lbl: Label = null
var _toast_timer: float = 0.0
var _toast_duration: float = 3.2


func _ready() -> void:
	layer = 20
	process_mode = Node.PROCESS_MODE_ALWAYS
	_safe_margin = MarginContainer.new()
	_safe_margin.name = &"SafeAreaRoot"
	_safe_margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_safe_margin.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_safe_margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(_safe_margin)
	_apply_safe_area()
	if get_viewport() != null and not get_viewport().size_changed.is_connected(_apply_safe_area):
		get_viewport().size_changed.connect(_apply_safe_area)

	_build_toast_overlay()
	var sm: Node = get_node_or_null("/root/SaveManager")
	if sm != null and sm.has_signal(&"save_notice"):
		var cb := Callable(self, &"_on_save_notice")
		if not sm.is_connected(&"save_notice", cb):
			sm.connect(&"save_notice", cb)


func _exit_tree() -> void:
	var sm: Node = get_node_or_null("/root/SaveManager")
	if sm != null and sm.has_signal(&"save_notice"):
		var cb := Callable(self, &"_on_save_notice")
		if sm.is_connected(&"save_notice", cb):
			sm.disconnect(&"save_notice", cb)
	clear_stack(true)
	_base_screen = null


func _process(delta: float) -> void:
	if _toast_timer > 0.0:
		_toast_timer = maxf(0.0, _toast_timer - delta)
		if _toast_panel != null:
			if _toast_timer <= 0.0:
				_toast_panel.visible = false
				_toast_panel.modulate.a = 0.0
			else:
				var fade_a: float = 1.0 if _toast_timer > 0.5 else (_toast_timer / 0.5)
				_toast_panel.modulate.a = fade_a


func _unhandled_input(event: InputEvent) -> void:
	var gs: Node = get_node_or_null("/root/GameState")
	if gs != null and (bool(gs.get(&"dialogue_active")) or bool(gs.get(&"cinematic_active")) or bool(gs.get(&"death_overlay_active"))):
		return

	if _stack.is_empty():
		var rid: StringName = StringName(gs.get(&"current_room_id")) if gs != null else &""
		var ch_done: bool = bool(gs.get(&"chapter01_complete")) if gs != null else false
		if rid.is_empty() or ch_done:
			return
		if event.is_action_pressed(&"pause"):
			open_pause_menu()
			get_viewport().set_input_as_handled()
		elif event.is_action_pressed(&"toggle_map"):
			open_field_journal(0)
			get_viewport().set_input_as_handled()
		return

	var top: Control = get_top_screen()
	if top != null:
		if top.has_method(&"is_capturing_input") and bool(top.call(&"is_capturing_input")):
			return
		if (event.is_action_pressed(&"pause") or event.is_action_pressed(&"ui_cancel")):
			if top.has_method(&"handle_back_action") and bool(top.call(&"handle_back_action")):
				get_viewport().set_input_as_handled()
				return
			pop_screen(false)
			get_viewport().set_input_as_handled()
			return
		if event.is_action_pressed(&"toggle_map") and top.get_script() == FIELD_JOURNAL_SCRIPT:
			pop_screen(false)
			get_viewport().set_input_as_handled()
			return


func register_base_screen(ctrl: Control) -> void:
	_base_screen = ctrl
	if not _stack.is_empty() and is_instance_valid(_base_screen):
		_set_recursive_active(_base_screen, false)


func unregister_base_screen(ctrl: Control) -> void:
	if _base_screen == ctrl:
		_base_screen = null


func push_screen(screen: Control, pauses_game: bool = true) -> void:
	if screen == null or _safe_margin == null:
		return
	var prev_focus: Control = get_viewport().gui_get_focus_owner() if get_viewport() != null else null
	if _stack.is_empty():
		if _base_screen != null and is_instance_valid(_base_screen):
			_set_recursive_active(_base_screen, false)
	else:
		var prev_top: Control = (_stack[_stack.size() - 1]["screen"] as Control)
		if is_instance_valid(prev_top):
			_set_recursive_active(prev_top, false)

	screen.process_mode = Node.PROCESS_MODE_ALWAYS
	_safe_margin.add_child(screen)
	_stack.append({
		"screen": screen,
		"prev_focus": prev_focus,
		"pauses_game": pauses_game,
	})
	_sync_tree_pause()
	OssuaryTheme.play_ui_tick(self, false)
	if screen.has_method(&"focus_initial"):
		screen.call(&"focus_initial")


func pop_screen(immediate: bool = false) -> void:
	if _stack.is_empty():
		return
	var entry: Dictionary = _stack.pop_back() as Dictionary
	var top: Control = entry.get("screen") as Control
	var prev_focus: Control = entry.get("prev_focus") as Control
	if top != null and is_instance_valid(top):
		if top.get_parent() != null:
			top.get_parent().remove_child(top)
		if immediate:
			top.free()
		else:
			top.queue_free()

	if _stack.is_empty():
		if _base_screen != null and is_instance_valid(_base_screen):
			_set_recursive_active(_base_screen, true)
			if prev_focus != null and is_instance_valid(prev_focus) and prev_focus.is_inside_tree() and prev_focus.is_visible_in_tree():
				prev_focus.grab_focus()
			elif _base_screen.has_method(&"focus_initial"):
				_base_screen.call(&"focus_initial")
	else:
		var next_top: Control = (_stack[_stack.size() - 1]["screen"] as Control)
		if is_instance_valid(next_top):
			_set_recursive_active(next_top, true)
			if prev_focus != null and is_instance_valid(prev_focus) and prev_focus.is_inside_tree() and prev_focus.is_visible_in_tree():
				prev_focus.grab_focus()
			elif next_top.has_method(&"focus_initial"):
				next_top.call(&"focus_initial")
	_sync_tree_pause()
	if not immediate:
		OssuaryTheme.play_ui_tick(self, false)


func clear_stack(immediate: bool = true) -> void:
	while not _stack.is_empty():
		pop_screen(immediate)


func is_menu_open() -> bool:
	return not _stack.is_empty()


func is_gameplay_paused() -> bool:
	for entry: Dictionary in _stack:
		if bool(entry.get("pauses_game", false)):
			return true
	return false


func get_stack_depth() -> int:
	return _stack.size()


func get_top_screen() -> Control:
	if _stack.is_empty():
		return null
	return _stack[_stack.size() - 1].get("screen") as Control


func open_pause_menu() -> Control:
	var scr: Control = PAUSE_MENU_SCRIPT.new() as Control
	scr.name = &"PauseMenu"
	push_screen(scr, true)
	return scr


func open_settings(on_title: bool = false) -> Control:
	var scr: Control = SETTINGS_PANEL_SCRIPT.new() as Control
	scr.name = &"SettingsPanel"
	scr.set(&"on_title_screen", on_title)
	push_screen(scr, not on_title)
	return scr


func open_field_journal(initial_tab: int = 0) -> Control:
	var scr: Control = FIELD_JOURNAL_SCRIPT.new() as Control
	scr.name = &"FieldJournal"
	scr.set(&"initial_tab", initial_tab)
	push_screen(scr, true)
	return scr


func open_save_load_drawer(allow_save: bool = true) -> Control:
	var scr: Control = SAVE_DRAWER_SCRIPT.new() as Control
	scr.name = &"SaveLoadDrawer"
	scr.set(&"allow_save", allow_save)
	push_screen(scr, allow_save)
	return scr


func open_confirm(title: String, body: String, on_confirm: Callable, confirm_label: String = "CONFIRM") -> Control:
	var modal := ConfirmModal.new()
	modal.name = &"ConfirmModal"
	modal.configure(title, body, on_confirm, confirm_label)
	push_screen(modal, not _is_on_title_only())
	return modal


func show_toast(message: String, is_error: bool = false, duration: float = 3.2) -> void:
	if _toast_panel == null or _toast_lbl == null:
		return
	_toast_lbl.text = message
	_toast_lbl.add_theme_color_override(&"font_color", OssuaryTheme.COL_WARN if is_error else OssuaryTheme.COL_BODY)
	_toast_panel.add_theme_stylebox_override(&"panel", OssuaryTheme.make_frame_style(OssuaryTheme.COL_SHADOW, OssuaryTheme.COL_WARN if is_error else OssuaryTheme.COL_CYAN, 2, 16, 10))
	_toast_panel.visible = true
	_toast_panel.modulate.a = 1.0
	_toast_duration = maxf(0.8, duration)
	_toast_timer = _toast_duration


func _is_on_title_only() -> bool:
	var gs: Node = get_node_or_null("/root/GameState")
	return gs == null or StringName(gs.get(&"current_room_id")).is_empty()


func _set_recursive_active(ctrl: Control, active: bool) -> void:
	ctrl.focus_behavior_recursive = Control.FOCUS_BEHAVIOR_INHERITED if active else Control.FOCUS_BEHAVIOR_DISABLED
	ctrl.mouse_behavior_recursive = Control.MOUSE_BEHAVIOR_INHERITED if active else Control.MOUSE_BEHAVIOR_DISABLED


func _sync_tree_pause() -> void:
	if get_tree() == null:
		return
	if is_gameplay_paused():
		get_tree().paused = true
		return
	var cur: Node = get_tree().current_scene
	if cur != null and cur.has_method(&"is_hitstop_active") and bool(cur.call(&"is_hitstop_active")):
		return
	get_tree().paused = false


func _apply_safe_area() -> void:
	if _safe_margin == null or get_viewport() == null:
		return
	var vp_size: Vector2 = get_viewport().get_visible_rect().size
	if vp_size.x <= 1.0 or vp_size.y <= 1.0:
		return
	var win_size: Vector2i = DisplayServer.window_get_size()
	if DisplayServer.get_name() == "headless" or win_size.x <= 0 or win_size.y <= 0:
		_safe_margin.add_theme_constant_override(&"margin_left", 0)
		_safe_margin.add_theme_constant_override(&"margin_top", 0)
		_safe_margin.add_theme_constant_override(&"margin_right", 0)
		_safe_margin.add_theme_constant_override(&"margin_bottom", 0)
		return
	var safe := Rect2(DisplayServer.get_display_safe_area())
	var win := Rect2(Rect2i(DisplayServer.window_get_position(), win_size))
	var inner: Rect2 = safe.intersection(win)
	if inner.size.x <= 0.0 or inner.size.y <= 0.0:
		return
	var to_ui: Vector2 = vp_size / Vector2(win_size)
	_safe_margin.add_theme_constant_override(&"margin_left", maxi(0, int((inner.position.x - win.position.x) * to_ui.x)))
	_safe_margin.add_theme_constant_override(&"margin_top", maxi(0, int((inner.position.y - win.position.y) * to_ui.y)))
	_safe_margin.add_theme_constant_override(&"margin_right", maxi(0, int((win.end.x - inner.end.x) * to_ui.x)))
	_safe_margin.add_theme_constant_override(&"margin_bottom", maxi(0, int((win.end.y - inner.end.y) * to_ui.y)))


func _build_toast_overlay() -> void:
	_toast_panel = PanelContainer.new()
	_toast_panel.name = &"SaveToast"
	_toast_panel.anchor_left = 1.0
	_toast_panel.anchor_right = 1.0
	_toast_panel.anchor_top = 1.0
	_toast_panel.anchor_bottom = 1.0
	_toast_panel.offset_left = -380.0
	_toast_panel.offset_right = -24.0
	_toast_panel.offset_top = -68.0
	_toast_panel.offset_bottom = -20.0
	_toast_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_toast_panel.visible = false
	_toast_lbl = Label.new()
	_toast_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_toast_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_toast_lbl.add_theme_font_size_override(&"font_size", 14)
	_toast_panel.add_child(_toast_lbl)
	add_child(_toast_panel)


func _on_save_notice(message: String, is_error: bool) -> void:
	show_toast(message, is_error, 3.6)


class ConfirmModal extends Control:
	var _title_text: String = "CONFIRM"
	var _body_text: String = ""
	var _confirm_label: String = "CONFIRM"
	var _on_confirm: Callable = Callable()
	var _cancel_btn: Button = null
	var _confirm_btn: Button = null

	func configure(title: String, body: String, on_confirm: Callable, confirm_label: String) -> void:
		_title_text = title
		_body_text = body
		_on_confirm = on_confirm
		_confirm_label = confirm_label

	func _ready() -> void:
		theme = OssuaryTheme.build_theme()
		texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		mouse_filter = Control.MOUSE_FILTER_STOP

		var dim := ColorRect.new()
		dim.color = Color(0.016, 0.012, 0.020, 0.78)
		dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		add_child(dim)

		var center := CenterContainer.new()
		center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		add_child(center)

		var panel := PanelContainer.new()
		panel.custom_minimum_size = Vector2(460.0, 0.0)
		panel.add_theme_stylebox_override(&"panel", OssuaryTheme.make_frame_style(OssuaryTheme.COL_SHADOW, OssuaryTheme.COL_RIM, 2, 28, 22))
		center.add_child(panel)

		var vbox := VBoxContainer.new()
		vbox.add_theme_constant_override(&"separation", 14)
		panel.add_child(vbox)

		var title_lbl := Label.new()
		title_lbl.text = _title_text
		title_lbl.add_theme_font_size_override(&"font_size", 20)
		title_lbl.add_theme_color_override(&"font_color", OssuaryTheme.COL_BODY)
		vbox.add_child(title_lbl)

		var sep := HSeparator.new()
		vbox.add_child(sep)

		var body_lbl := Label.new()
		body_lbl.text = _body_text
		body_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		body_lbl.add_theme_font_size_override(&"font_size", 15)
		body_lbl.add_theme_color_override(&"font_color", OssuaryTheme.COL_BONE)
		vbox.add_child(body_lbl)

		var btn_row := HBoxContainer.new()
		btn_row.alignment = BoxContainer.ALIGNMENT_END
		btn_row.add_theme_constant_override(&"separation", 12)
		vbox.add_child(btn_row)

		_cancel_btn = Button.new()
		_cancel_btn.name = &"CancelButton"
		_cancel_btn.text = "CANCEL"
		_cancel_btn.custom_minimum_size = Vector2(140.0, 44.0)
		_cancel_btn.focus_mode = Control.FOCUS_ALL
		_cancel_btn.pressed.connect(_on_cancel_pressed)
		OssuaryTheme.wire_button_feedback(_cancel_btn, false)
		btn_row.add_child(_cancel_btn)

		_confirm_btn = Button.new()
		_confirm_btn.name = &"ConfirmButton"
		_confirm_btn.text = _confirm_label
		_confirm_btn.custom_minimum_size = Vector2(160.0, 44.0)
		_confirm_btn.focus_mode = Control.FOCUS_ALL
		if _confirm_label == "DELETE" or _confirm_label == "QUIT":
			_confirm_btn.add_theme_stylebox_override(&"normal", OssuaryTheme.make_frame_style(OssuaryTheme.COL_OXBLOOD, OssuaryTheme.COL_WARN, 2, 12, 8))
			_confirm_btn.add_theme_stylebox_override(&"hover", OssuaryTheme.make_frame_style(OssuaryTheme.COL_MAROON, OssuaryTheme.COL_WARN.lightened(0.22), 2, 12, 8))
			var c_foc := OssuaryTheme.make_frame_style(OssuaryTheme.COL_MAROON, Color("#E06C6C"), 2, 12, 8)
			c_foc.border_width_left = 4
			_confirm_btn.add_theme_stylebox_override(&"focus", c_foc)
			_confirm_btn.add_theme_color_override(&"font_color", Color("#E28A8A"))
			_confirm_btn.add_theme_color_override(&"font_hover_color", Color("#FFA8A8"))
			_confirm_btn.add_theme_color_override(&"font_focus_color", Color("#FFB8B8"))
		_confirm_btn.pressed.connect(_on_confirm_pressed)
		OssuaryTheme.wire_button_feedback(_confirm_btn, false)
		btn_row.add_child(_confirm_btn)

		_cancel_btn.focus_neighbor_right = _confirm_btn.get_path()
		_cancel_btn.focus_neighbor_left = _confirm_btn.get_path()
		_confirm_btn.focus_neighbor_left = _cancel_btn.get_path()
		_confirm_btn.focus_neighbor_right = _cancel_btn.get_path()
		focus_initial()

	func focus_initial() -> void:
		if _cancel_btn != null and is_instance_valid(_cancel_btn):
			_cancel_btn.grab_focus()

	func _on_cancel_pressed() -> void:
		var ui: Node = get_node_or_null("/root/UIManager")
		if ui != null and ui.has_method(&"pop_screen"):
			ui.call(&"pop_screen", false)

	func _on_confirm_pressed() -> void:
		var cb: Callable = _on_confirm
		var ui: Node = get_node_or_null("/root/UIManager")
		if ui != null and ui.has_method(&"pop_screen"):
			ui.call(&"pop_screen", false)
		if cb.is_valid():
			cb.call()
