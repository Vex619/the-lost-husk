class_name SettingsPanel
extends Control
## Tabbed Settings modal: AUDIO (5 buses), DISPLAY & ACCESS, and CONTROLS (16 rebindable actions).
## Zero coroutines, full keyboard + gamepad navigation, conflict swap bar, protected pause action.

@export var on_title_screen: bool = false

const TAB_NAMES: Array[String] = ["AUDIO", "DISPLAY & ACCESS", "CONTROLS"]
const BUS_LABELS: Array[Array] = [
	[&"Master", "MASTER"],
	[&"Ambience", "AMBIENCE"],
	[&"SFX", "SFX"],
	[&"Voices", "VOICES"],
	[&"UI", "UI"],
]
const ACTION_LABELS: Dictionary = {
	&"move_left": "Move Left",
	&"move_right": "Move Right",
	&"move_up": "Move Up",
	&"move_down": "Move Down",
	&"jump": "Jump / Wall Kick",
	&"attack": "Polearm Attack",
	&"parry": "Ward / Parry",
	&"pebble_throw": "Throw Pebble",
	&"heal": "Focus Heal",
	&"consume": "Consume / Interact",
	&"shapeshift": "Shapeshift Toggle",
	&"ability_cast": "Cast Ability",
	&"slot_1": "Ability Slot 1",
	&"slot_2": "Ability Slot 2",
	&"toggle_map": "Field Journal / Map",
	&"pause": "Pause Menu",
}

var _active_tab: int = 0
var _tab_btns: Array[Button] = []
var _pages: Array[Control] = []
var _bus_sliders: Dictionary = {}
var _bus_pct_labels: Dictionary = {}
var _window_btn: Button = null
var _vsync_btn: Button = null
var _shake_slider: HSlider = null
var _shake_pct_lbl: Label = null
var _flash_btn: Button = null
var _scale_btn: Button = null
var _controls_list: VBoxContainer = null
var _conflict_bar: PanelContainer = null
var _conflict_lbl: Label = null
var _conflict_swap_btn: Button = null
var _conflict_cancel_btn: Button = null
var _capturing_action: StringName = &""
var _capturing_is_pad: bool = false
var _pending_swap_action: StringName = &""
var _pending_swap_event: InputEvent = null
var _reset_btn: Button = null
var _close_btn: Button = null
var _building_ui: bool = true
var _last_slider_tick_ms: int = 0


func _ready() -> void:
	theme = OssuaryTheme.build_theme()
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	_building_ui = true
	_build_ui()
	_building_ui = false
	switch_tab(0)
	focus_initial()


func _unhandled_input(event: InputEvent) -> void:
	if is_capturing_input():
		return
	var step_dir: int = 0
	if event is InputEventKey:
		var ek: InputEventKey = event as InputEventKey
		if ek.pressed and not ek.is_echo():
			if ek.physical_keycode == KEY_Q:
				step_dir = -1
			elif ek.physical_keycode == KEY_E:
				step_dir = 1
	elif event is InputEventJoypadButton:
		var jb: InputEventJoypadButton = event as InputEventJoypadButton
		if jb.pressed and not jb.is_echo():
			if jb.button_index == JOY_BUTTON_LEFT_SHOULDER:
				step_dir = -1
			elif jb.button_index == JOY_BUTTON_RIGHT_SHOULDER:
				step_dir = 1
	if step_dir != 0 and not _pages.is_empty():
		var next_tab: int = (_active_tab + step_dir + _pages.size()) % _pages.size()
		switch_tab(next_tab)
		OssuaryTheme.play_ui_tick(self, false)
		if next_tab >= 0 and next_tab < _tab_btns.size():
			_tab_btns[next_tab].grab_focus()
		get_viewport().set_input_as_handled()


func _input(event: InputEvent) -> void:
	if _capturing_action.is_empty():
		return
	if event is InputEventKey:
		var ek: InputEventKey = event as InputEventKey
		if ek.pressed and not ek.is_echo() and ek.physical_keycode == KEY_ESCAPE:
			_cancel_capture()
			get_viewport().set_input_as_handled()
			return
	var st: Node = get_node_or_null("/root/SettingsManager")
	if st == null or not bool(st.call(&"is_bindable_event", event)):
		return
	var is_pad_ev: bool = (event is InputEventJoypadButton or event is InputEventJoypadMotion)
	if is_pad_ev != _capturing_is_pad:
		return
	get_viewport().set_input_as_handled()
	var res: Dictionary = st.call(&"rebind_action", _capturing_action, event, false) as Dictionary
	var act_done: StringName = _capturing_action
	_capturing_action = &""
	if bool(res.get("ok", false)):
		_hide_conflict()
		_rebuild_controls_rows()
	else:
		var conflict_act: StringName = StringName(res.get("conflict_action", &""))
		if not conflict_act.is_empty() and conflict_act != &"pause":
			_pending_swap_action = act_done
			_pending_swap_event = event.duplicate() as InputEvent
			_show_conflict("%s is already bound to %s." % [String(res.get("label", "?")), String(ACTION_LABELS.get(conflict_act, String(conflict_act)))])
		else:
			_show_conflict(String(res.get("error", "Cannot bind input.")))
		_rebuild_controls_rows()


func is_capturing_input() -> bool:
	return not _capturing_action.is_empty()


func handle_back_action() -> bool:
	if is_capturing_input():
		_cancel_capture()
		return true
	if _conflict_bar != null and _conflict_bar.visible:
		_hide_conflict()
		return true
	return false


func switch_tab(idx: int) -> void:
	_active_tab = clampi(idx, 0, _pages.size() - 1)
	for i: int in range(_pages.size()):
		_pages[i].visible = (i == _active_tab)
		OssuaryTheme.style_tab_button(_tab_btns[i], i == _active_tab)
	if get_viewport() != null:
		var fo: Control = get_viewport().gui_get_focus_owner()
		if fo != null and _tab_btns.has(fo) and fo != _tab_btns[_active_tab]:
			_tab_btns[_active_tab].grab_focus()
	if _reset_btn != null:
		_reset_btn.visible = (_active_tab == 2)
	if _active_tab == 2:
		_rebuild_controls_rows()


func get_active_tab() -> int:
	return _active_tab


func focus_initial() -> void:
	if not _tab_btns.is_empty() and is_instance_valid(_tab_btns[_active_tab]):
		_tab_btns[_active_tab].grab_focus()


func _build_ui() -> void:
	var dim := ColorRect.new()
	dim.color = Color(0.016, 0.012, 0.020, 0.82)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(dim)

	var frame := PanelContainer.new()
	frame.name = &"SettingsFrame"
	frame.anchor_left = 0.08
	frame.anchor_right = 0.92
	frame.anchor_top = 0.06
	frame.anchor_bottom = 0.94
	frame.add_theme_stylebox_override(&"panel", OssuaryTheme.make_frame_style(OssuaryTheme.COL_SHADOW, OssuaryTheme.COL_RIM, 2, 24, 20))
	add_child(frame)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override(&"separation", 12)
	frame.add_child(vbox)

	var header := Label.new()
	header.text = "SETTINGS"
	header.add_theme_font_size_override(&"font_size", 24)
	vbox.add_child(header)

	var tabs_row := HBoxContainer.new()
	tabs_row.add_theme_constant_override(&"separation", 8)
	vbox.add_child(tabs_row)

	for i: int in range(TAB_NAMES.size()):
		var tb := Button.new()
		tb.name = StringName("SettingsTab_%d" % i)
		tb.text = TAB_NAMES[i]
		tb.custom_minimum_size = Vector2(180.0, 42.0)
		tb.focus_mode = Control.FOCUS_ALL
		var tab_idx: int = i
		tb.pressed.connect(func() -> void: switch_tab(tab_idx))
		OssuaryTheme.wire_button_feedback(tb, false)
		tabs_row.add_child(tb)
		_tab_btns.append(tb)

	var tab_spacer := Control.new()
	tab_spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	tabs_row.add_child(tab_spacer)

	var tab_hint := Label.new()
	tab_hint.text = "[Q / E]  SWITCH TAB"
	tab_hint.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	tab_hint.add_theme_font_size_override(&"font_size", 13)
	tab_hint.add_theme_color_override(&"font_color", OssuaryTheme.COL_BONE)
	tabs_row.add_child(tab_hint)

	vbox.add_child(HSeparator.new())

	var content := Control.new()
	content.size_flags_vertical = Control.SIZE_EXPAND_FILL
	vbox.add_child(content)

	_pages.append(_build_audio_page(content))
	_pages.append(_build_display_page(content))
	_pages.append(_build_controls_page(content))

	_conflict_bar = PanelContainer.new()
	_conflict_bar.name = &"ConflictBar"
	_conflict_bar.visible = false
	_conflict_bar.add_theme_stylebox_override(&"panel", OssuaryTheme.make_frame_style(OssuaryTheme.COL_OXBLOOD, OssuaryTheme.COL_WARN, 2, 14, 10))
	vbox.add_child(_conflict_bar)
	var crow := HBoxContainer.new()
	crow.add_theme_constant_override(&"separation", 10)
	_conflict_bar.add_child(crow)
	_conflict_lbl = Label.new()
	_conflict_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_conflict_lbl.add_theme_font_size_override(&"font_size", 14)
	_conflict_lbl.add_theme_color_override(&"font_color", OssuaryTheme.COL_WARN)
	crow.add_child(_conflict_lbl)
	_conflict_swap_btn = Button.new()
	_conflict_swap_btn.text = "SWAP"
	_conflict_swap_btn.custom_minimum_size = Vector2(100.0, 40.0)
	_conflict_swap_btn.focus_mode = Control.FOCUS_ALL
	_conflict_swap_btn.pressed.connect(_on_confirm_swap)
	OssuaryTheme.wire_button_feedback(_conflict_swap_btn, false)
	crow.add_child(_conflict_swap_btn)
	_conflict_cancel_btn = Button.new()
	_conflict_cancel_btn.text = "CANCEL"
	_conflict_cancel_btn.custom_minimum_size = Vector2(100.0, 40.0)
	_conflict_cancel_btn.focus_mode = Control.FOCUS_ALL
	_conflict_cancel_btn.pressed.connect(_hide_conflict)
	OssuaryTheme.wire_button_feedback(_conflict_cancel_btn, false)
	crow.add_child(_conflict_cancel_btn)

	var footer := HBoxContainer.new()
	footer.add_theme_constant_override(&"separation", 12)
	vbox.add_child(footer)
	_reset_btn = Button.new()
	_reset_btn.name = &"ResetDefaultsButton"
	_reset_btn.text = "RESET DEFAULTS"
	_reset_btn.custom_minimum_size = Vector2(190.0, 44.0)
	_reset_btn.focus_mode = Control.FOCUS_ALL
	_reset_btn.visible = false
	_reset_btn.pressed.connect(_on_reset_defaults)
	OssuaryTheme.wire_button_feedback(_reset_btn, false)
	footer.add_child(_reset_btn)
	var foot_spacer := Control.new()
	foot_spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	footer.add_child(foot_spacer)
	_close_btn = Button.new()
	_close_btn.name = &"SaveCloseButton"
	_close_btn.text = "SAVE & CLOSE [ESC]"
	_close_btn.custom_minimum_size = Vector2(210.0, 44.0)
	_close_btn.focus_mode = Control.FOCUS_ALL
	_close_btn.pressed.connect(_on_save_and_close)
	OssuaryTheme.wire_button_feedback(_close_btn, false)
	footer.add_child(_close_btn)


func _build_audio_page(parent: Control) -> Control:
	var page := VBoxContainer.new()
	page.name = &"AudioPage"
	page.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	page.add_theme_constant_override(&"separation", 12)
	parent.add_child(page)

	var st: Node = get_node_or_null("/root/SettingsManager")
	for pair: Array in BUS_LABELS:
		var bus_name: StringName = pair[0] as StringName
		var bus_label: String = String(pair[1])
		var row_frame := PanelContainer.new()
		row_frame.add_theme_stylebox_override(&"panel", OssuaryTheme.make_frame_style(OssuaryTheme.COL_OXBLOOD, OssuaryTheme.COL_RIM, 1, 14, 8))
		page.add_child(row_frame)

		var row := HBoxContainer.new()
		row.add_theme_constant_override(&"separation", 16)
		row_frame.add_child(row)

		var lbl := Label.new()
		lbl.text = bus_label
		lbl.custom_minimum_size = Vector2(180.0, 40.0)
		lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		row.add_child(lbl)

		var slider := HSlider.new()
		slider.name = StringName("Slider_" + String(bus_name))
		slider.min_value = 0.0
		slider.max_value = 100.0
		slider.step = 5.0
		slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		slider.custom_minimum_size = Vector2(220.0, 40.0)
		slider.focus_mode = Control.FOCUS_ALL
		var cur_v: float = float(st.call(&"get_bus_volume", bus_name)) if st != null else 1.0
		slider.value = roundf(cur_v * 100.0)
		var pct := Label.new()
		pct.text = "%3d%%" % int(slider.value)
		pct.custom_minimum_size = Vector2(64.0, 40.0)
		pct.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		pct.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		var b_key: StringName = bus_name
		slider.value_changed.connect(func(v: float) -> void:
			pct.text = "%3d%%" % int(roundf(v))
			var sm: Node = get_node_or_null("/root/SettingsManager")
			if sm != null:
				sm.call(&"set_bus_volume", b_key, v / 100.0)
			if not _building_ui:
				var now_ms: int = int(Engine.get_physics_frames() * 1000 / 60)
				if now_ms - _last_slider_tick_ms >= 80:
					_last_slider_tick_ms = now_ms
					OssuaryTheme.play_ui_tick(self, false)
		)
		row.add_child(slider)
		row.add_child(pct)
		_bus_sliders[bus_name] = slider
		_bus_pct_labels[bus_name] = pct
	return page


func _build_display_page(parent: Control) -> Control:
	var page := VBoxContainer.new()
	page.name = &"DisplayPage"
	page.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	page.add_theme_constant_override(&"separation", 12)
	parent.add_child(page)

	var st: Node = get_node_or_null("/root/SettingsManager")
	var is_fs: bool = bool(st.call(&"is_fullscreen")) if st != null else false
	var is_vs: bool = bool(st.call(&"is_vsync")) if st != null else true
	var shake_v: float = float(st.call(&"get_shake_strength")) if st != null else 1.0
	var red_fl: bool = bool(st.call(&"get_reduce_flashing")) if st != null else false
	var h_scale: float = float(st.call(&"get_hud_scale")) if st != null else 1.0

	_window_btn = _add_toggle_row(page, "WINDOW MODE", "FULLSCREEN" if is_fs else "WINDOWED", _on_toggle_window_mode)
	_vsync_btn = _add_toggle_row(page, "VSYNC", "ON" if is_vs else "OFF", _on_toggle_vsync)

	var shake_frame := PanelContainer.new()
	shake_frame.add_theme_stylebox_override(&"panel", OssuaryTheme.make_frame_style(OssuaryTheme.COL_OXBLOOD, OssuaryTheme.COL_RIM, 1, 14, 8))
	page.add_child(shake_frame)
	var shake_row := HBoxContainer.new()
	shake_row.add_theme_constant_override(&"separation", 16)
	shake_frame.add_child(shake_row)
	var slbl := Label.new()
	slbl.text = "CAMERA SHAKE"
	slbl.custom_minimum_size = Vector2(220.0, 40.0)
	slbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	shake_row.add_child(slbl)
	_shake_slider = HSlider.new()
	_shake_slider.min_value = 0.0
	_shake_slider.max_value = 100.0
	_shake_slider.step = 10.0
	_shake_slider.value = roundf(shake_v * 100.0)
	_shake_slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_shake_slider.custom_minimum_size = Vector2(220.0, 40.0)
	_shake_slider.focus_mode = Control.FOCUS_ALL
	_shake_pct_lbl = Label.new()
	_shake_pct_lbl.text = "%3d%%" % int(_shake_slider.value)
	_shake_pct_lbl.custom_minimum_size = Vector2(64.0, 40.0)
	_shake_pct_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_shake_pct_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_shake_slider.value_changed.connect(func(v: float) -> void:
		_shake_pct_lbl.text = "%3d%%" % int(roundf(v))
		var sm: Node = get_node_or_null("/root/SettingsManager")
		if sm != null:
			sm.call(&"set_shake_strength", v / 100.0)
	)
	shake_row.add_child(_shake_slider)
	shake_row.add_child(_shake_pct_lbl)

	_flash_btn = _add_toggle_row(page, "REDUCE FLASHING", "ON" if red_fl else "OFF", _on_toggle_flash)
	_scale_btn = _add_toggle_row(page, "HUD SCALE", "%d%%" % int(roundf(h_scale * 100.0)), _on_cycle_hud_scale)
	return page


func _add_toggle_row(parent: VBoxContainer, label_text: String, btn_text: String, handler: Callable) -> Button:
	var row_frame := PanelContainer.new()
	row_frame.add_theme_stylebox_override(&"panel", OssuaryTheme.make_frame_style(OssuaryTheme.COL_OXBLOOD, OssuaryTheme.COL_RIM, 1, 14, 8))
	parent.add_child(row_frame)
	var row := HBoxContainer.new()
	row.add_theme_constant_override(&"separation", 16)
	row_frame.add_child(row)
	var lbl := Label.new()
	lbl.text = label_text
	lbl.custom_minimum_size = Vector2(220.0, 40.0)
	lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	row.add_child(lbl)
	var btn := Button.new()
	btn.text = btn_text
	btn.custom_minimum_size = Vector2(200.0, 40.0)
	btn.focus_mode = Control.FOCUS_ALL
	btn.pressed.connect(handler)
	OssuaryTheme.wire_button_feedback(btn, false)
	row.add_child(btn)
	return btn


func _build_controls_page(parent: Control) -> Control:
	var page := VBoxContainer.new()
	page.name = &"ControlsPage"
	page.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	page.add_theme_constant_override(&"separation", 10)
	parent.add_child(page)

	var head_wrap := MarginContainer.new()
	head_wrap.add_theme_constant_override(&"margin_left", 20)
	head_wrap.add_theme_constant_override(&"margin_right", 24)
	head_wrap.add_theme_constant_override(&"margin_top", 0)
	head_wrap.add_theme_constant_override(&"margin_bottom", 0)
	page.add_child(head_wrap)

	var head := HBoxContainer.new()
	head.add_theme_constant_override(&"separation", 12)
	head_wrap.add_child(head)
	var h1 := Label.new()
	h1.text = "ACTION"
	h1.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	h1.add_theme_font_size_override(&"font_size", 12)
	h1.add_theme_color_override(&"font_color", OssuaryTheme.COL_BONE)
	head.add_child(h1)
	var h2 := Label.new()
	h2.text = "KEYBOARD / MOUSE"
	h2.custom_minimum_size = Vector2(180.0, 20.0)
	h2.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	h2.add_theme_font_size_override(&"font_size", 12)
	h2.add_theme_color_override(&"font_color", OssuaryTheme.COL_BONE)
	head.add_child(h2)
	var h3 := Label.new()
	h3.text = "GAMEPAD"
	h3.custom_minimum_size = Vector2(180.0, 20.0)
	h3.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	h3.add_theme_font_size_override(&"font_size", 12)
	h3.add_theme_color_override(&"font_color", OssuaryTheme.COL_BONE)
	head.add_child(h3)

	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	page.add_child(scroll)

	_controls_list = VBoxContainer.new()
	_controls_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_controls_list.add_theme_constant_override(&"separation", 6)
	scroll.add_child(_controls_list)
	return page


func _rebuild_controls_rows() -> void:
	if _controls_list == null:
		return
	for ch: Node in _controls_list.get_children():
		ch.queue_free()
	var st: Node = get_node_or_null("/root/SettingsManager")
	if st == null:
		return
	var actions: Array = st.call(&"get_rebindable_actions") as Array
	for r_idx: int in range(actions.size()):
		var act: StringName = StringName(actions[r_idx])
		var is_locked: bool = (act == &"pause")
		var row_frame := PanelContainer.new()
		var row_bg: Color = OssuaryTheme.COL_SHADOW if (r_idx % 2 == 0) else OssuaryTheme.COL_OXBLOOD
		row_frame.add_theme_stylebox_override(&"panel", OssuaryTheme.make_frame_style(row_bg, OssuaryTheme.COL_RIM, 1, 12, 6))
		_controls_list.add_child(row_frame)

		var row := HBoxContainer.new()
		row.add_theme_constant_override(&"separation", 12)
		row_frame.add_child(row)

		var lbl := Label.new()
		lbl.text = String(ACTION_LABELS.get(act, String(act)))
		lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		lbl.add_theme_font_size_override(&"font_size", 14)
		row.add_child(lbl)

		var kbm_cap: bool = (_capturing_action == act and not _capturing_is_pad)
		var kbm_b := Button.new()
		kbm_b.custom_minimum_size = Vector2(180.0, 36.0)
		kbm_b.focus_mode = Control.FOCUS_ALL
		kbm_b.disabled = is_locked
		if is_locked:
			kbm_b.text = "[LOCKED] ESC"
		elif kbm_cap:
			kbm_b.text = "PRESS KEY..."
			kbm_b.add_theme_stylebox_override(&"normal", OssuaryTheme.make_frame_style(OssuaryTheme.COL_FOG_MID, OssuaryTheme.COL_CYAN, 2, 12, 6))
			kbm_b.add_theme_color_override(&"font_color", OssuaryTheme.COL_CYAN)
		else:
			kbm_b.text = String(st.call(&"get_action_glyph", act, &"kbm"))
		var cap_act: StringName = act
		kbm_b.pressed.connect(func() -> void: _start_capture(cap_act, false))
		OssuaryTheme.wire_button_feedback(kbm_b, false)
		row.add_child(kbm_b)

		var pad_cap: bool = (_capturing_action == act and _capturing_is_pad)
		var pad_b := Button.new()
		pad_b.custom_minimum_size = Vector2(180.0, 36.0)
		pad_b.focus_mode = Control.FOCUS_ALL
		pad_b.disabled = is_locked
		if is_locked:
			pad_b.text = "[LOCKED] START"
		elif pad_cap:
			pad_b.text = "PRESS BTN..."
			pad_b.add_theme_stylebox_override(&"normal", OssuaryTheme.make_frame_style(OssuaryTheme.COL_FOG_MID, OssuaryTheme.COL_CYAN, 2, 12, 6))
			pad_b.add_theme_color_override(&"font_color", OssuaryTheme.COL_CYAN)
		else:
			pad_b.text = String(st.call(&"get_action_glyph", act, &"gamepad"))
		pad_b.pressed.connect(func() -> void: _start_capture(cap_act, true))
		OssuaryTheme.wire_button_feedback(pad_b, false)
		row.add_child(pad_b)


func _start_capture(action: StringName, is_pad: bool) -> void:
	_capturing_action = action
	_capturing_is_pad = is_pad
	_hide_conflict()
	_rebuild_controls_rows()


func _cancel_capture() -> void:
	_capturing_action = &""
	_rebuild_controls_rows()


func _show_conflict(msg: String) -> void:
	if _conflict_bar == null or _conflict_lbl == null:
		return
	_conflict_lbl.text = msg
	_conflict_bar.visible = true
	if _conflict_cancel_btn != null:
		_conflict_cancel_btn.grab_focus()


func _hide_conflict() -> void:
	_pending_swap_action = &""
	_pending_swap_event = null
	if _conflict_bar != null:
		_conflict_bar.visible = false


func _on_confirm_swap() -> void:
	var st: Node = get_node_or_null("/root/SettingsManager")
	if st != null and not _pending_swap_action.is_empty() and _pending_swap_event != null:
		st.call(&"rebind_action", _pending_swap_action, _pending_swap_event, true)
	_hide_conflict()
	_rebuild_controls_rows()


func _on_reset_defaults() -> void:
	var st: Node = get_node_or_null("/root/SettingsManager")
	if st != null:
		st.call(&"reset_bindings_to_defaults")
	_hide_conflict()
	_rebuild_controls_rows()


func _on_toggle_window_mode() -> void:
	var st: Node = get_node_or_null("/root/SettingsManager")
	if st == null:
		return
	var next_val: bool = not bool(st.call(&"is_fullscreen"))
	st.call(&"set_fullscreen", next_val)
	OssuaryTheme.update_button_base_text(_window_btn, "FULLSCREEN" if next_val else "WINDOWED")


func _on_toggle_vsync() -> void:
	var st: Node = get_node_or_null("/root/SettingsManager")
	if st == null:
		return
	var next_val: bool = not bool(st.call(&"is_vsync"))
	st.call(&"set_vsync", next_val)
	OssuaryTheme.update_button_base_text(_vsync_btn, "ON" if next_val else "OFF")


func _on_toggle_flash() -> void:
	var st: Node = get_node_or_null("/root/SettingsManager")
	if st == null:
		return
	var next_val: bool = not bool(st.call(&"get_reduce_flashing"))
	st.call(&"set_reduce_flashing", next_val)
	OssuaryTheme.update_button_base_text(_flash_btn, "ON" if next_val else "OFF")


func _on_cycle_hud_scale() -> void:
	var st: Node = get_node_or_null("/root/SettingsManager")
	if st == null:
		return
	var cur: float = float(st.call(&"get_hud_scale"))
	var next_s: float = 1.25 if cur < 1.1 else (1.5 if cur < 1.4 else 1.0)
	st.call(&"set_hud_scale", next_s)
	OssuaryTheme.update_button_base_text(_scale_btn, "%d%%" % int(roundf(next_s * 100.0)))


func _on_save_and_close() -> void:
	var st: Node = get_node_or_null("/root/SettingsManager")
	if st != null:
		st.call(&"save_settings")
	var ui: Node = get_node_or_null("/root/UIManager")
	if ui != null:
		ui.call(&"pop_screen", false)
