class_name TitleScreen
extends Control
## Retail Title Screen built on Visual Bible 02 ("Sadistic Oxblood & Corpse-Fog").
## Responsive at 1280x720, 1536x648 (21:9 expand), 1152x864 (4:3), and 2560x1080. Zero coroutines.

const TITLE_PLATE_TEX: Texture2D = preload("res://assets/art/ch01/murals/title_ossuary_plate.png")

var _backdrop_root: Control = null
var _plate_rect: TextureRect = null
var _ash_layer: AshVeilLayer = null
var _continue_btn: Button = null
var _continue_meta_wrap: MarginContainer = null
var _continue_meta_lbl: Label = null
var _new_btn: Button = null
var _savage_btn: Button = null
var _load_btn: Button = null
var _settings_btn: Button = null
var _quit_btn: Button = null
var _accent_rule: ColorRect = null
var _prompt_lbl: Label = null
var _endings_lbl: Label = null
var _shimmer_accum: float = 0.0
var _shimmer_step: int = 0


func _ready() -> void:
	theme = OssuaryTheme.build_theme()
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_build_ui()
	_update_backdrop_framing()
	if not is_connected(&"resized", _update_backdrop_framing):
		connect(&"resized", _update_backdrop_framing)
	_refresh_save_state()
	_refresh_footer()

	var ui: Node = get_node_or_null("/root/UIManager")
	if ui != null and ui.has_method(&"register_base_screen"):
		ui.call(&"register_base_screen", self)
	var st: Node = get_node_or_null("/root/SettingsManager")
	if st != null:
		if st.has_signal(&"input_device_changed") and not st.is_connected(&"input_device_changed", _on_device_or_settings_changed):
			st.connect(&"input_device_changed", _on_device_or_settings_changed)
		if st.has_signal(&"settings_changed") and not st.is_connected(&"settings_changed", _on_settings_changed):
			st.connect(&"settings_changed", _on_settings_changed)
	var ad: Node = get_node_or_null("/root/AudioDirector")
	if ad != null and ad.has_method(&"enter_room"):
		ad.call(&"enter_room", "R1")
	focus_initial()


func _exit_tree() -> void:
	var ui: Node = get_node_or_null("/root/UIManager")
	if ui != null and ui.has_method(&"unregister_base_screen"):
		ui.call(&"unregister_base_screen", self)
	var st: Node = get_node_or_null("/root/SettingsManager")
	if st != null:
		if st.has_signal(&"input_device_changed") and st.is_connected(&"input_device_changed", _on_device_or_settings_changed):
			st.disconnect(&"input_device_changed", _on_device_or_settings_changed)
		if st.has_signal(&"settings_changed") and st.is_connected(&"settings_changed", _on_settings_changed):
			st.disconnect(&"settings_changed", _on_settings_changed)


func _process(delta: float) -> void:
	var gs: Node = get_node_or_null("/root/GameState")
	var reduced: bool = gs != null and bool(gs.get(&"reduce_flashing"))
	if _ash_layer != null:
		_ash_layer.set_motes_visible(not reduced)
	if reduced:
		if _accent_rule != null:
			_accent_rule.color = OssuaryTheme.COL_RIM
		return
	_shimmer_accum += delta
	if _shimmer_accum >= (1.0 / 6.0):
		_shimmer_accum = fmod(_shimmer_accum, 1.0 / 6.0)
		_shimmer_step = (_shimmer_step + 1) % 8
		if _accent_rule != null:
			_accent_rule.color = OssuaryTheme.COL_SEEP if (_shimmer_step == 0) else OssuaryTheme.COL_RIM
		if _ash_layer != null:
			_ash_layer.step_motes()


func _update_backdrop_framing() -> void:
	if _plate_rect == null:
		return
	var tex_sz := Vector2(1280.0, 720.0)
	if _plate_rect.texture != null:
		var tsz: Vector2 = _plate_rect.texture.get_size()
		if tsz.x > 1.0 and tsz.y > 1.0:
			tex_sz = tsz
	var vp_sz: Vector2 = size if (size.x > 1.0 and size.y > 1.0) else Vector2(1280.0, 720.0)
	var cover_scale: float = maxf(vp_sz.x / tex_sz.x, vp_sz.y / tex_sz.y)
	var draw_sz: Vector2 = tex_sz * cover_scale
	var excess_x: float = maxf(0.0, draw_sz.x - vp_sz.x)
	var excess_y: float = maxf(0.0, draw_sz.y - vp_sz.y)
	_plate_rect.position = Vector2(-excess_x * 0.72, -excess_y * 0.78)
	_plate_rect.size = draw_sz


func focus_initial() -> void:
	if _continue_btn != null and _continue_btn.visible:
		_continue_btn.grab_focus()
	elif _new_btn != null:
		_new_btn.grab_focus()


func _build_ui() -> void:
	_backdrop_root = Control.new()
	_backdrop_root.name = &"TitleBackdrop"
	_backdrop_root.clip_contents = true
	_backdrop_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_backdrop_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_backdrop_root)

	_plate_rect = TextureRect.new()
	_plate_rect.name = &"TitlePlateRect"
	_plate_rect.texture = TITLE_PLATE_TEX
	_plate_rect.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_plate_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_plate_rect.stretch_mode = TextureRect.STRETCH_SCALE
	_plate_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_backdrop_root.add_child(_plate_rect)

	# Restrained left scrim for clean text legibility across 4:3, 16:9, and 21:9 aspect ratios
	var scrim_grad := Gradient.new()
	scrim_grad.offsets = PackedFloat32Array([0.0, 0.42, 0.72, 1.0])
	scrim_grad.colors = PackedColorArray([
		Color(0.016, 0.012, 0.020, 0.90),
		Color(0.016, 0.012, 0.020, 0.68),
		Color(0.016, 0.012, 0.020, 0.16),
		Color(0.016, 0.012, 0.020, 0.0),
	])
	var scrim_tex := GradientTexture2D.new()
	scrim_tex.gradient = scrim_grad
	scrim_tex.width = 256
	scrim_tex.height = 8
	scrim_tex.fill_from = Vector2(0.0, 0.5)
	scrim_tex.fill_to = Vector2(1.0, 0.5)

	var scrim := TextureRect.new()
	scrim.name = &"LeftScrim"
	scrim.texture = scrim_tex
	scrim.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	scrim.stretch_mode = TextureRect.STRETCH_SCALE
	scrim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	scrim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(scrim)

	_ash_layer = AshVeilLayer.new()
	_ash_layer.name = &"AshVeilLayer"
	_ash_layer.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_ash_layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_ash_layer.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	add_child(_ash_layer)

	var outer_margin := MarginContainer.new()
	outer_margin.name = &"TitleMargin"
	outer_margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	outer_margin.add_theme_constant_override(&"margin_left", 64)
	outer_margin.add_theme_constant_override(&"margin_right", 48)
	outer_margin.add_theme_constant_override(&"margin_top", 48)
	outer_margin.add_theme_constant_override(&"margin_bottom", 36)
	add_child(outer_margin)

	var shell := VBoxContainer.new()
	shell.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	outer_margin.add_child(shell)

	var top_spacer := Control.new()
	top_spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	top_spacer.size_flags_stretch_ratio = 0.60
	shell.add_child(top_spacer)

	var menu_col := VBoxContainer.new()
	menu_col.name = &"MenuColumn"
	menu_col.custom_minimum_size = Vector2(368.0, 0.0)
	menu_col.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	menu_col.add_theme_constant_override(&"separation", 10)
	shell.add_child(menu_col)

	var stencil_lbl := Label.new()
	stencil_lbl.name = &"FacilityStencil"
	stencil_lbl.text = "FACILITY 01 // SUB-LEVEL 04"
	stencil_lbl.add_theme_font_size_override(&"font_size", 12)
	stencil_lbl.add_theme_color_override(&"font_color", Color("#8C9992"))
	menu_col.add_child(stencil_lbl)

	var title_lbl := Label.new()
	title_lbl.name = &"GameTitle"
	title_lbl.text = "THE LOST HUSK"
	title_lbl.add_theme_font_size_override(&"font_size", 42)
	title_lbl.add_theme_color_override(&"font_color", OssuaryTheme.COL_BODY)
	menu_col.add_child(title_lbl)

	_accent_rule = ColorRect.new()
	_accent_rule.name = &"TitleRule"
	_accent_rule.color = OssuaryTheme.COL_RIM
	_accent_rule.custom_minimum_size = Vector2(340.0, 2.0)
	menu_col.add_child(_accent_rule)

	var sub_lbl := Label.new()
	sub_lbl.name = &"ChapterSubtitle"
	sub_lbl.text = "CHAPTER 01 : THE SUNKEN HUSK"
	sub_lbl.add_theme_font_size_override(&"font_size", 13)
	sub_lbl.add_theme_color_override(&"font_color", OssuaryTheme.COL_BONE)
	menu_col.add_child(sub_lbl)

	var gap := Control.new()
	gap.custom_minimum_size = Vector2(0.0, 16.0)
	menu_col.add_child(gap)

	_continue_btn = _make_menu_button(&"ContinueButton", "CONTINUE")
	_continue_btn.pressed.connect(_on_continue_pressed)
	menu_col.add_child(_continue_btn)

	_continue_meta_wrap = MarginContainer.new()
	_continue_meta_wrap.name = &"ContinueMetaWrap"
	_continue_meta_wrap.add_theme_constant_override(&"margin_left", 10)
	_continue_meta_wrap.add_theme_constant_override(&"margin_bottom", 4)
	menu_col.add_child(_continue_meta_wrap)

	_continue_meta_lbl = Label.new()
	_continue_meta_lbl.name = &"ContinueMetaLabel"
	_continue_meta_lbl.add_theme_font_size_override(&"font_size", 13)
	_continue_meta_lbl.add_theme_color_override(&"font_color", OssuaryTheme.COL_CYAN)
	_continue_meta_wrap.add_child(_continue_meta_lbl)

	_new_btn = _make_menu_button(&"NewDescentButton", "NEW DESCENT")
	_new_btn.pressed.connect(_on_new_descent_pressed)
	menu_col.add_child(_new_btn)

	_savage_btn = _make_menu_button(&"SavageRunButton", "SAVAGE RUN")
	_savage_btn.add_theme_color_override(&"font_color", Color("#39FF14"))
	_savage_btn.add_theme_color_override(&"font_hover_color", Color("#E6ECE8"))
	_savage_btn.add_theme_color_override(&"font_focus_color", Color("#39FF14"))
	_savage_btn.pressed.connect(_on_savage_run_pressed)
	menu_col.add_child(_savage_btn)

	_load_btn = _make_menu_button(&"LoadArchiveButton", "LOAD ARCHIVE")
	_load_btn.pressed.connect(_on_load_pressed)
	menu_col.add_child(_load_btn)

	_settings_btn = _make_menu_button(&"SettingsButton", "SETTINGS")
	_settings_btn.pressed.connect(_on_settings_pressed)
	menu_col.add_child(_settings_btn)

	_quit_btn = _make_menu_button(&"QuitButton", "QUIT")
	_quit_btn.pressed.connect(_on_quit_pressed)
	menu_col.add_child(_quit_btn)

	var bot_spacer := Control.new()
	bot_spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	shell.add_child(bot_spacer)

	var footer := HBoxContainer.new()
	footer.name = &"FooterBar"
	shell.add_child(footer)

	_prompt_lbl = Label.new()
	_prompt_lbl.name = &"InputPromptLabel"
	_prompt_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_prompt_lbl.add_theme_font_size_override(&"font_size", 14)
	_prompt_lbl.add_theme_color_override(&"font_color", OssuaryTheme.COL_BONE)
	footer.add_child(_prompt_lbl)

	_endings_lbl = Label.new()
	_endings_lbl.name = &"EndingsBadgeLabel"
	_endings_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_endings_lbl.add_theme_font_size_override(&"font_size", 14)
	_endings_lbl.add_theme_color_override(&"font_color", OssuaryTheme.COL_BONE)
	footer.add_child(_endings_lbl)


func _make_menu_button(btn_name: StringName, text_val: String) -> Button:
	var btn := Button.new()
	btn.name = btn_name
	btn.text = text_val
	btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
	btn.custom_minimum_size = Vector2(316.0, 44.0)
	btn.focus_mode = Control.FOCUS_ALL
	btn.add_theme_font_size_override(&"font_size", 16)
	OssuaryTheme.wire_button_feedback(btn, true)
	return btn


func _refresh_save_state() -> void:
	var sm: Node = get_node_or_null("/root/SaveManager")
	var latest_slot: int = int(sm.call(&"get_latest_valid_slot")) if sm != null and sm.has_method(&"get_latest_valid_slot") else -1
	var has_save: bool = (latest_slot >= 0)
	if _continue_btn != null:
		_continue_btn.visible = has_save
	if _continue_meta_wrap != null:
		_continue_meta_wrap.visible = has_save
	if _continue_meta_lbl != null:
		_continue_meta_lbl.visible = has_save
		if has_save and sm != null:
			var sum: Dictionary = sm.call(&"get_slot_summary", latest_slot) as Dictionary
			var slot_tag: String = "AUTO" if latest_slot == 0 else ("SLOT %d" % latest_slot)
			_continue_meta_lbl.text = "%s  |  %s  |  SEALS %d/3  |  %s" % [
				slot_tag,
				String(sum.get("room_id", "R1")),
				int(sum.get("seals", 0)),
				OssuaryTheme.format_playtime(float(sum.get("playtime_sec", 0.0))),
			]
	_wire_focus_loop()


func _wire_focus_loop() -> void:
	var visible_btns: Array[Button] = []
	for b: Button in [_continue_btn, _new_btn, _savage_btn, _load_btn, _settings_btn, _quit_btn]:
		if b != null and b.visible:
			visible_btns.append(b)
	for i: int in range(visible_btns.size()):
		var prev_b: Button = visible_btns[(i - 1 + visible_btns.size()) % visible_btns.size()]
		var next_b: Button = visible_btns[(i + 1) % visible_btns.size()]
		visible_btns[i].focus_neighbor_top = prev_b.get_path()
		visible_btns[i].focus_neighbor_bottom = next_b.get_path()


func _refresh_footer() -> void:
	var st: Node = get_node_or_null("/root/SettingsManager")
	var is_pad: bool = st != null and StringName(st.get(&"last_input_device")) == &"gamepad"
	if _prompt_lbl != null:
		_prompt_lbl.text = "[D-PAD] NAVIGATE   [A] CONFIRM" if is_pad else "[W/S] NAVIGATE   [ENTER] CONFIRM"
	if _endings_lbl != null:
		var unlocked: Array = st.call(&"get_endings_unlocked") as Array if st != null and st.has_method(&"get_endings_unlocked") else []
		_endings_lbl.visible = not unlocked.is_empty()
		_endings_lbl.text = "ENDINGS RECORDED: %d/3" % unlocked.size()


func _on_continue_pressed() -> void:
	var sm: Node = get_node_or_null("/root/SaveManager")
	if sm == null:
		return
	var slot: int = int(sm.call(&"get_latest_valid_slot"))
	if slot >= 0:
		sm.call(&"load_slot", slot)


func _on_new_descent_pressed() -> void:
	var sm: Node = get_node_or_null("/root/SaveManager")
	var has_save: bool = sm != null and bool(sm.call(&"has_any_save"))
	var ui: Node = get_node_or_null("/root/UIManager")
	if has_save and ui != null and ui.has_method(&"open_confirm"):
		ui.call(&"open_confirm", "BEGIN NEW DESCENT", "Start a new descent from Containment Cell 01? Existing archive slots remain until overwritten.", Callable(self, &"_start_new_run"), "DESCEND")
	else:
		_start_new_run()


func _start_new_run() -> void:
	var gs: Node = get_node_or_null("/root/GameState")
	if gs != null and gs.has_method(&"reset_run"):
		gs.call(&"reset_run")


func _on_savage_run_pressed() -> void:
	var mgr_script: Script = load("res://scenes/savage_run/savage_run_manager.gd") as Script
	if mgr_script != null:
		mgr_script.call(&"start_new_run", get_tree())


func _on_load_pressed() -> void:
	var ui: Node = get_node_or_null("/root/UIManager")
	if ui != null and ui.has_method(&"open_save_load_drawer"):
		ui.call(&"open_save_load_drawer", false)


func _on_settings_pressed() -> void:
	var ui: Node = get_node_or_null("/root/UIManager")
	if ui != null and ui.has_method(&"open_settings"):
		ui.call(&"open_settings", true)


func _on_quit_pressed() -> void:
	get_tree().quit()


func _on_device_or_settings_changed(_dev: StringName) -> void:
	_refresh_footer()


func _on_settings_changed() -> void:
	_refresh_footer()


class AshVeilLayer extends Control:
	var _motes: Array[Vector4] = []
	var _cyan_motes: Array[Vector4] = []
	var _show_motes: bool = true

	func _init() -> void:
		var rng := RandomNumberGenerator.new()
		rng.seed = 777041
		for _i: int in range(24):
			_motes.append(Vector4(
				rng.randf(),
				rng.randf(),
				rng.randf_range(0.008, 0.022),
				float(rng.randi_range(2, 4))
			))
		for _j: int in range(4):
			_cyan_motes.append(Vector4(
				rng.randf_range(0.68, 0.94),
				rng.randf_range(0.18, 0.85),
				rng.randf_range(0.006, 0.015),
				float(rng.randi_range(2, 3))
			))

	func set_motes_visible(enabled: bool) -> void:
		if _show_motes == enabled:
			return
		_show_motes = enabled
		queue_redraw()

	func step_motes() -> void:
		for i: int in range(_motes.size()):
			var m: Vector4 = _motes[i]
			m.y += m.z
			m.x += sin(float(i) * 1.7 + m.y * 8.0) * 0.0012
			if m.y > 1.03:
				m.y = -0.02
				m.x = fposmod(m.x + 0.13, 1.0)
			if m.x < 0.0:
				m.x += 1.0
			elif m.x > 1.0:
				m.x -= 1.0
			_motes[i] = m
		for j: int in range(_cyan_motes.size()):
			var cm: Vector4 = _cyan_motes[j]
			cm.y -= cm.z
			if cm.y < 0.12:
				cm.y = 0.88
				cm.x = 0.68 + fposmod(cm.x - 0.68 + 0.07, 0.26)
			_cyan_motes[j] = cm
		queue_redraw()

	func _draw() -> void:
		if not _show_motes:
			return
		var ash_col := Color(0.49, 0.52, 0.48, 0.28)
		var dim_ash := Color(0.20, 0.26, 0.23, 0.24)
		for i: int in range(_motes.size()):
			var m: Vector4 = _motes[i]
			var px: float = floorf(m.x * size.x)
			var py: float = floorf(m.y * size.y)
			draw_rect(Rect2(Vector2(px, py), Vector2(m.w, m.w)), ash_col if (i % 3 == 0) else dim_ash)
		var lantern_col := Color(0.22, 0.96, 1.0, 0.34)
		for cm: Vector4 in _cyan_motes:
			var cx: float = floorf(cm.x * size.x)
			var cy: float = floorf(cm.y * size.y)
			draw_rect(Rect2(Vector2(cx, cy), Vector2(cm.w, cm.w)), lantern_col)
