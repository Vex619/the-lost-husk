class_name DialogueBox
extends CanvasLayer
## Visual Bible 02 bottom-third branching dialogue panel (layer 15, zero coroutines).
## Uses DialogueRunner to walk JSON graphs, pauses PlayerFSM input via GameState.dialogue_active,
## and supports keyboard (W/S/Up/Down, E/Enter, Esc) plus mouse selection.

const COL_BG: Color = Color(0.016, 0.012, 0.020, 0.94)        # #040305
const COL_BORDER_OUTER: Color = Color(0.216, 0.098, 0.129, 1) # #371921
const COL_BORDER_INNER: Color = Color(0.090, 0.039, 0.059, 1) # #170A0F
const COL_SPEAKER: Color = Color(0.490, 0.522, 0.482, 1.0)    # #7D857B
const COL_BODY: Color = Color(0.839, 0.871, 0.847, 1.0)       # #D6DED8
const COL_HINT: Color = Color(0.490, 0.522, 0.482, 0.82)      # #7D857B
const COL_BTN_BG: Color = Color(0.086, 0.129, 0.118, 0.96)    # #16211E
const COL_BTN_SEL: Color = Color(0.133, 0.188, 0.169, 1.0)    # #22302B
const COL_BTN_BORDER: Color = Color(0.196, 0.259, 0.231, 1.0) # #32423B
const COL_ACCENT: Color = Color(0.220, 0.961, 1.0, 1.0)       # #38F5FF

const TERMINAL_SPEAKERS: Array[String] = ["LOG TERMINAL 09", "ARCHIVE TERMINAL R17"]

var _runner: DialogueRunner = DialogueRunner.new()
var _panel_outer: ColorRect = null
var _panel_inner: ColorRect = null
var _speaker_lbl: Label = null
var _body_lbl: Label = null
var _choices_box: VBoxContainer = null
var _footer_lbl: Label = null
var _choice_buttons: Array[Button] = []
var _selected_idx: int = 0
var _is_open: bool = false


func _ready() -> void:
	layer = 15
	process_mode = Node.PROCESS_MODE_ALWAYS
	_build_ui()
	_set_visible(false)


func _unhandled_input(event: InputEvent) -> void:
	if not _is_open:
		return
	if event.is_action_pressed(&"ui_cancel"):
		close_dialogue()
		get_viewport().set_input_as_handled()
		return
	var choices: Array[Dictionary] = _runner.get_visible_choices()
	if not choices.is_empty():
		if event.is_action_pressed(&"move_up") or event.is_action_pressed(&"ui_up"):
			_selected_idx = (_selected_idx - 1 + choices.size()) % choices.size()
			_refresh_choice_styles()
			get_viewport().set_input_as_handled()
			return
		if event.is_action_pressed(&"move_down") or event.is_action_pressed(&"ui_down"):
			_selected_idx = (_selected_idx + 1) % choices.size()
			_refresh_choice_styles()
			get_viewport().set_input_as_handled()
			return
	if event.is_action_pressed(&"ui_accept") or event.is_action_pressed(&"consume"):
		advance_or_close()
		get_viewport().set_input_as_handled()


func open_graph(graph_id: String) -> bool:
	var gs: Node = get_node_or_null("/root/GameState")
	if not _runner.start(graph_id, gs):
		return false
	if not _runner.is_active():
		return false
	_is_open = true
	_selected_idx = 0
	if gs != null and gs.has_method(&"set_dialogue_active"):
		gs.call(&"set_dialogue_active", true)
	_set_visible(true)
	_render_current_node()
	_play_node_cue()
	return true


func is_open() -> bool:
	return _is_open


func get_active_graph_id() -> String:
	return _runner.get_graph_id() if _is_open else ""


func get_speaker_text() -> String:
	return _speaker_lbl.text if _speaker_lbl != null else ""


func get_body_text() -> String:
	return _body_lbl.text if _body_lbl != null else ""


func get_choice_texts() -> PackedStringArray:
	var out: PackedStringArray = PackedStringArray()
	for btn in _choice_buttons:
		out.append(btn.text)
	return out


func select_choice(idx: int) -> void:
	if not _is_open:
		return
	var choices: Array[Dictionary] = _runner.get_visible_choices()
	if idx < 0 or idx >= choices.size():
		return
	_selected_idx = idx
	_runner.choose(idx)
	if not _runner.is_active():
		close_dialogue()
		return
	_selected_idx = 0
	_render_current_node()
	_play_node_cue()


func advance_or_close() -> void:
	if not _is_open:
		return
	var choices: Array[Dictionary] = _runner.get_visible_choices()
	if not choices.is_empty():
		select_choice(_selected_idx)
		return
	if _runner.has_next():
		_runner.advance()
		if not _runner.is_active():
			close_dialogue()
			return
		_selected_idx = 0
		_render_current_node()
		_play_node_cue()
	else:
		close_dialogue()


func close_dialogue() -> void:
	_runner.close()
	_is_open = false
	_clear_choice_buttons()
	_set_visible(false)
	var gs: Node = get_node_or_null("/root/GameState")
	if gs != null and gs.has_method(&"set_dialogue_active"):
		gs.call(&"set_dialogue_active", false)


func _render_current_node() -> void:
	if _speaker_lbl != null:
		_speaker_lbl.text = _runner.get_current_speaker()
	if _body_lbl != null:
		_body_lbl.text = _runner.get_current_line()
	_clear_choice_buttons()

	var choices: Array[Dictionary] = _runner.get_visible_choices()
	if not choices.is_empty():
		for i in range(choices.size()):
			var c_dict: Dictionary = choices[i]
			var raw_label: String = _runner.localize(String(c_dict.get("text", "")))
			var btn := Button.new()
			btn.name = StringName("Choice_%d" % i)
			btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
			btn.focus_mode = Control.FOCUS_NONE
			btn.mouse_filter = Control.MOUSE_FILTER_STOP
			btn.custom_minimum_size = Vector2(0.0, 26.0)
			btn.add_theme_font_size_override(&"font_size", 14)
			btn.set_meta(&"raw_label", raw_label)
			var pick_idx: int = i
			btn.pressed.connect(func() -> void: select_choice(pick_idx))
			btn.mouse_entered.connect(func() -> void:
				_selected_idx = pick_idx
				_refresh_choice_styles()
			)
			_choices_box.add_child(btn)
			_choice_buttons.append(btn)
		_selected_idx = clampi(_selected_idx, 0, _choice_buttons.size() - 1)
		_refresh_choice_styles()
	if _footer_lbl != null:
		var st: Node = get_node_or_null("/root/SettingsManager")
		var is_pad: bool = st != null and StringName(st.get(&"last_input_device")) == &"gamepad"
		if not choices.is_empty():
			_footer_lbl.text = "[D-PAD] SELECT   [A] CONFIRM   [B] CLOSE" if is_pad else "[W/S] SELECT   [E / ENTER] CONFIRM   [ESC] CLOSE"
		elif _runner.has_next():
			_footer_lbl.text = "[A] CONTINUE   [B] CLOSE" if is_pad else "[E / ENTER] CONTINUE   [ESC] CLOSE"
		else:
			_footer_lbl.text = "[A / B] CLOSE" if is_pad else "[E / ENTER / ESC] CLOSE"


func _refresh_choice_styles() -> void:
	for i in range(_choice_buttons.size()):
		var btn: Button = _choice_buttons[i]
		var raw_label: String = String(btn.get_meta(&"raw_label", btn.text))
		var is_sel: bool = (i == _selected_idx)
		btn.text = ("> " if is_sel else "  ") + raw_label
		var sb := StyleBoxFlat.new()
		sb.bg_color = COL_BTN_SEL if is_sel else COL_BTN_BG
		sb.border_color = COL_ACCENT if is_sel else COL_BTN_BORDER
		sb.set_border_width_all(1)
		sb.content_margin_left = 10.0
		sb.content_margin_right = 10.0
		sb.content_margin_top = 4.0
		sb.content_margin_bottom = 4.0
		btn.add_theme_stylebox_override(&"normal", sb)
		btn.add_theme_stylebox_override(&"hover", sb)
		btn.add_theme_stylebox_override(&"pressed", sb)
		btn.add_theme_color_override(&"font_color", COL_ACCENT if is_sel else COL_BODY)


func _clear_choice_buttons() -> void:
	for btn in _choice_buttons:
		if is_instance_valid(btn):
			btn.queue_free()
	_choice_buttons.clear()


func _play_node_cue() -> void:
	var ad: Node = get_node_or_null("/root/AudioDirector")
	if ad == null:
		return
	var spk: String = _runner.get_current_speaker()
	if spk in TERMINAL_SPEAKERS:
		ad.call(&"play_sfx", &"pickup_vial_clink", -14.0, 0.03, &"UI", 1.0)
	else:
		ad.call(&"play_voice_alt", "evp_human", true)


func _set_visible(show: bool) -> void:
	if _panel_outer != null:
		_panel_outer.visible = show


func _build_ui() -> void:
	_panel_outer = ColorRect.new()
	_panel_outer.name = &"DialoguePanelOuter"
	_panel_outer.color = COL_BORDER_OUTER
	_panel_outer.anchor_left = 0.08
	_panel_outer.anchor_right = 0.92
	_panel_outer.anchor_top = 0.64
	_panel_outer.anchor_bottom = 0.95
	_panel_outer.mouse_filter = Control.MOUSE_FILTER_STOP
	_panel_outer.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	add_child(_panel_outer)

	_panel_inner = ColorRect.new()
	_panel_inner.name = &"DialoguePanelInner"
	_panel_inner.color = COL_BORDER_INNER
	_panel_inner.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_panel_inner.offset_left = 2.0
	_panel_inner.offset_right = -2.0
	_panel_inner.offset_top = 2.0
	_panel_inner.offset_bottom = -2.0
	_panel_outer.add_child(_panel_inner)

	var body_bg := ColorRect.new()
	body_bg.name = &"DialoguePanelBody"
	body_bg.color = COL_BG
	body_bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	body_bg.offset_left = 2.0
	body_bg.offset_right = -2.0
	body_bg.offset_top = 2.0
	body_bg.offset_bottom = -2.0
	_panel_inner.add_child(body_bg)

	var margin := MarginContainer.new()
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	margin.add_theme_constant_override(&"margin_left", 22)
	margin.add_theme_constant_override(&"margin_right", 22)
	margin.add_theme_constant_override(&"margin_top", 14)
	margin.add_theme_constant_override(&"margin_bottom", 12)
	body_bg.add_child(margin)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override(&"separation", 8)
	margin.add_child(vbox)

	_speaker_lbl = Label.new()
	_speaker_lbl.name = &"SpeakerLabel"
	_speaker_lbl.add_theme_font_size_override(&"font_size", 13)
	_speaker_lbl.add_theme_color_override(&"font_color", COL_SPEAKER)
	vbox.add_child(_speaker_lbl)

	var rule := ColorRect.new()
	rule.name = &"SpeakerRule"
	rule.color = COL_BORDER_OUTER
	rule.custom_minimum_size = Vector2(0.0, 2.0)
	vbox.add_child(rule)

	_body_lbl = Label.new()
	_body_lbl.name = &"BodyLabel"
	_body_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_body_lbl.custom_minimum_size = Vector2(0.0, 54.0)
	_body_lbl.add_theme_font_size_override(&"font_size", 16)
	_body_lbl.add_theme_color_override(&"font_color", COL_BODY)
	vbox.add_child(_body_lbl)

	_choices_box = VBoxContainer.new()
	_choices_box.name = &"ChoicesContainer"
	_choices_box.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_choices_box.add_theme_constant_override(&"separation", 5)
	vbox.add_child(_choices_box)

	_footer_lbl = Label.new()
	_footer_lbl.name = &"FooterHintLabel"
	_footer_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_footer_lbl.add_theme_font_size_override(&"font_size", 12)
	_footer_lbl.add_theme_color_override(&"font_color", COL_HINT)
	vbox.add_child(_footer_lbl)
