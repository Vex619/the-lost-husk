class_name FieldJournal
extends Control
## Field Journal modal with 3 tabs: MAP (30 rooms), BESTIARY (30 non-human species), and DOSSIER.
## Visual Bible 02 palette, TEXTURE_FILTER_NEAREST, zero coroutines, full keyboard/gamepad focus.

const BESTIARY_PATH: String = "res://data/codex/bestiary.json"
const TAB_LABELS: Array[String] = ["MAP", "BESTIARY", "DOSSIER"]

@export var initial_tab: int = 0

var _active_tab: int = 0
var _reveal_all: bool = false
var _tab_btns: Array[Button] = []
var _pages: Array[Control] = []
var _map_canvas: WorldMapCanvas = null
var _map_info_title: Label = null
var _map_info_zone: Label = null
var _map_info_status: Label = null
var _map_info_note: Label = null
var _bestiary_entries: Array = []
var _bestiary_scroll: ScrollContainer = null
var _bestiary_list: VBoxContainer = null
var _bestiary_btns: Array[Button] = []
var _bestiary_base_names: Array[String] = []
var _bestiary_idx: int = 0
var _pending_bestiary_scroll: bool = false
var _b_preview: TextureRect = null
var _b_name: Label = null
var _b_class_badge: PanelContainer = null
var _b_class_lbl: Label = null
var _b_meta: Label = null
var _b_habitat: Label = null
var _b_counts: Label = null
var _b_grant: Label = null
var _b_tactical: Label = null
var _b_anatomical: Label = null
var _b_status_lbl: Label = null
var _dossier_box: VBoxContainer = null
var _close_btn: Button = null


func _ready() -> void:
	theme = OssuaryTheme.build_theme()
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	_load_bestiary()
	_build_ui()
	switch_tab(initial_tab)
	focus_initial()


func _process(_delta: float) -> void:
	if _pending_bestiary_scroll and _bestiary_scroll != null:
		var vsb: VScrollBar = _bestiary_scroll.get_v_scroll_bar()
		if vsb != null and vsb.max_value > vsb.page:
			if _bestiary_idx < _bestiary_btns.size() and is_instance_valid(_bestiary_btns[_bestiary_idx]):
				_bestiary_scroll.ensure_control_visible(_bestiary_btns[_bestiary_idx])
			_pending_bestiary_scroll = false


func _unhandled_input(event: InputEvent) -> void:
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


func switch_tab(idx: int) -> void:
	_active_tab = clampi(idx, 0, _pages.size() - 1)
	for i: int in range(_pages.size()):
		_pages[i].visible = (i == _active_tab)
		OssuaryTheme.style_tab_button(_tab_btns[i], i == _active_tab)
	if get_viewport() != null:
		var fo: Control = get_viewport().gui_get_focus_owner()
		if fo != null and _tab_btns.has(fo) and fo != _tab_btns[_active_tab]:
			_tab_btns[_active_tab].grab_focus()
	_refresh_tab_titles()
	if _active_tab == 1:
		_rebuild_bestiary_list()
		_select_bestiary(_bestiary_idx)
	elif _active_tab == 2:
		_rebuild_dossier()


func get_active_tab() -> int:
	return _active_tab


func set_reveal_all(enabled: bool) -> void:
	_reveal_all = enabled
	if _map_canvas != null:
		_map_canvas.set_reveal_all(enabled)
	_refresh_tab_titles()
	if _active_tab == 1:
		_rebuild_bestiary_list()
		_select_bestiary(_bestiary_idx)


func get_map_room_count() -> int:
	return _map_canvas.get_room_count() if _map_canvas != null else 0


func get_bestiary_count() -> int:
	return _bestiary_entries.size()


func select_bestiary_index(idx: int) -> void:
	_select_bestiary(idx)


func focus_initial() -> void:
	if _active_tab == 0 and _map_canvas != null:
		_map_canvas.grab_focus()
	elif not _tab_btns.is_empty():
		_tab_btns[_active_tab].grab_focus()


func _load_bestiary() -> void:
	if not FileAccess.file_exists(BESTIARY_PATH):
		return
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(BESTIARY_PATH))
	if parsed is Dictionary and (parsed as Dictionary).get("entries") is Array:
		_bestiary_entries = (parsed as Dictionary)["entries"] as Array


func _refresh_tab_titles() -> void:
	if _tab_btns.size() < 3:
		return
	var m_vis: int = _map_canvas.get_visited_count() if _map_canvas != null else 0
	var m_tot: int = _map_canvas.get_room_count() if _map_canvas != null else 30
	_tab_btns[0].text = "MAP (%d/%d)" % [m_tot if _reveal_all else m_vis, m_tot]
	var b_seen: int = 0
	for e_v: Variant in _bestiary_entries:
		if e_v is Dictionary and _is_species_known(String((e_v as Dictionary).get("id", ""))):
			b_seen += 1
	_tab_btns[1].text = "BESTIARY (%d/%d)" % [b_seen, _bestiary_entries.size()]
	_tab_btns[2].text = "DOSSIER"


func _is_species_known(eid: String) -> bool:
	if _reveal_all:
		return true
	var gs: Node = get_node_or_null("/root/GameState") if is_inside_tree() else null
	if gs == null:
		return false
	var seen_d: Dictionary = gs.get(&"bestiary_seen") as Dictionary
	return int(seen_d.get(StringName(eid), seen_d.get(eid, 0))) > 0


func _build_ui() -> void:
	var dim := ColorRect.new()
	dim.color = Color(0.016, 0.012, 0.020, 0.84)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(dim)

	var frame := PanelContainer.new()
	frame.name = &"JournalFrame"
	frame.anchor_left = 0.05
	frame.anchor_right = 0.95
	frame.anchor_top = 0.06
	frame.anchor_bottom = 0.94
	frame.add_theme_stylebox_override(&"panel", OssuaryTheme.make_frame_style(OssuaryTheme.COL_SHADOW, OssuaryTheme.COL_RIM, 2, 22, 18))
	add_child(frame)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override(&"separation", 10)
	frame.add_child(vbox)

	var top_bar := HBoxContainer.new()
	top_bar.add_theme_constant_override(&"separation", 10)
	vbox.add_child(top_bar)

	var heading := Label.new()
	heading.text = "FIELD JOURNAL"
	heading.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	heading.add_theme_font_size_override(&"font_size", 22)
	top_bar.add_child(heading)

	for i: int in range(TAB_LABELS.size()):
		var tb := Button.new()
		tb.name = StringName("JournalTab_%d" % i)
		tb.text = TAB_LABELS[i]
		tb.custom_minimum_size = Vector2(170.0, 42.0)
		tb.focus_mode = Control.FOCUS_ALL
		var ti: int = i
		tb.pressed.connect(func() -> void: switch_tab(ti))
		OssuaryTheme.wire_button_feedback(tb, false)
		top_bar.add_child(tb)
		_tab_btns.append(tb)

	var tab_hint := Label.new()
	tab_hint.text = "[Q / E]"
	tab_hint.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	tab_hint.add_theme_font_size_override(&"font_size", 13)
	tab_hint.add_theme_color_override(&"font_color", OssuaryTheme.COL_BONE)
	top_bar.add_child(tab_hint)

	vbox.add_child(HSeparator.new())

	var content := Control.new()
	content.size_flags_vertical = Control.SIZE_EXPAND_FILL
	vbox.add_child(content)

	_pages.append(_build_map_page(content))
	_pages.append(_build_bestiary_page(content))
	_pages.append(_build_dossier_page(content))

	var footer := HBoxContainer.new()
	footer.alignment = BoxContainer.ALIGNMENT_END
	vbox.add_child(footer)
	_close_btn = Button.new()
	_close_btn.name = &"CloseJournalButton"
	_close_btn.text = "CLOSE [TAB / ESC]"
	_close_btn.custom_minimum_size = Vector2(210.0, 42.0)
	_close_btn.focus_mode = Control.FOCUS_ALL
	_close_btn.pressed.connect(_on_close)
	OssuaryTheme.wire_button_feedback(_close_btn, false)
	footer.add_child(_close_btn)


func _build_map_page(parent: Control) -> Control:
	var row := HBoxContainer.new()
	row.name = &"MapPage"
	row.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	row.add_theme_constant_override(&"separation", 14)
	parent.add_child(row)

	_map_canvas = WorldMapCanvas.new()
	_map_canvas.name = &"WorldMapCanvas"
	_map_canvas.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_map_canvas.size_flags_stretch_ratio = 2.15
	_map_canvas.room_selected.connect(_on_room_selected)
	row.add_child(_map_canvas)

	var side := PanelContainer.new()
	side.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	side.size_flags_stretch_ratio = 1.0
	side.add_theme_stylebox_override(&"panel", OssuaryTheme.make_frame_style(OssuaryTheme.COL_OXBLOOD, OssuaryTheme.COL_STONE_RIM, 2, 16, 14))
	row.add_child(side)

	var sv := VBoxContainer.new()
	sv.add_theme_constant_override(&"separation", 10)
	side.add_child(sv)

	_map_info_title = Label.new()
	_map_info_title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_map_info_title.add_theme_font_size_override(&"font_size", 18)
	sv.add_child(_map_info_title)

	_map_info_zone = Label.new()
	_map_info_zone.add_theme_font_size_override(&"font_size", 13)
	_map_info_zone.add_theme_color_override(&"font_color", OssuaryTheme.COL_BONE)
	sv.add_child(_map_info_zone)

	sv.add_child(HSeparator.new())

	_map_info_status = Label.new()
	_map_info_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_map_info_status.add_theme_font_size_override(&"font_size", 14)
	_map_info_status.add_theme_color_override(&"font_color", OssuaryTheme.COL_CYAN)
	sv.add_child(_map_info_status)

	_map_info_note = Label.new()
	_map_info_note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_map_info_note.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_map_info_note.add_theme_font_size_override(&"font_size", 14)
	_map_info_note.add_theme_color_override(&"font_color", OssuaryTheme.COL_BODY)
	sv.add_child(_map_info_note)

	sv.add_child(HSeparator.new())

	var legend := MapLegendControl.new()
	legend.name = &"MapLegend"
	legend.custom_minimum_size = Vector2(0.0, 148.0)
	sv.add_child(legend)
	return row


func _on_room_selected(r: Dictionary) -> void:
	if r.is_empty():
		return
	var rid: String = String(r.get("id", ""))
	var vis: bool = _map_canvas.is_room_visited(rid) if _map_canvas != null else true
	if not vis:
		_map_info_title.text = "UNEXPLORED SECTOR"
		_map_info_zone.text = "ADJACENT PASSAGE"
		_map_info_status.text = "STATUS: UNCHARTED"
		_map_info_note.text = "Enter this sector to record its architecture."
		return
	_map_info_title.text = "%s  %s" % [rid, String(r.get("name", ""))]
	_map_info_zone.text = "SECTOR: %s" % String(r.get("zone", "hub")).to_upper()
	var gs: Node = get_node_or_null("/root/GameState") if is_inside_tree() else null
	var tags: Array[String] = []
	if bool(r.get("is_checkpoint", false)):
		tags.append("CHECKPOINT SHRINE")
	if bool(r.get("is_silence_room", false)):
		tags.append("SILENT ZONE")
	var seal_f: String = String(r.get("seal_flag", ""))
	if not seal_f.is_empty():
		var cleared: bool = gs != null and bool(gs.call(&"has_flag", StringName(seal_f)))
		tags.append("BOSS DEFEATED" if cleared else "BOSS ACTIVE")
	var cid: String = String(r.get("cache_id", ""))
	if not cid.is_empty():
		var taken: bool = gs != null and bool(gs.call(&"is_pickup_taken", cid))
		tags.append("CACHE CLAIMED" if taken else "CACHE UNCLAIMED")
	_map_info_status.text = " | ".join(tags) if not tags.is_empty() else "STANDARD PASSAGE"
	_map_info_note.text = String(r.get("note", ""))


func _build_bestiary_page(parent: Control) -> Control:
	var row := HBoxContainer.new()
	row.name = &"BestiaryPage"
	row.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	row.add_theme_constant_override(&"separation", 14)
	parent.add_child(row)

	var scroll := ScrollContainer.new()
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.size_flags_stretch_ratio = 0.72
	row.add_child(scroll)
	_bestiary_scroll = scroll

	_bestiary_list = VBoxContainer.new()
	_bestiary_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_bestiary_list.add_theme_constant_override(&"separation", 5)
	scroll.add_child(_bestiary_list)

	var card := PanelContainer.new()
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	card.size_flags_stretch_ratio = 1.28
	card.add_theme_stylebox_override(&"panel", OssuaryTheme.make_frame_style(OssuaryTheme.COL_OXBLOOD, OssuaryTheme.COL_STONE_RIM, 2, 20, 16))
	row.add_child(card)

	var cv := VBoxContainer.new()
	cv.add_theme_constant_override(&"separation", 10)
	card.add_child(cv)

	var top_split := HBoxContainer.new()
	top_split.add_theme_constant_override(&"separation", 16)
	cv.add_child(top_split)

	# Clinical specimen preview frame so dark non-human sprites read crisply
	var frame_outer := PanelContainer.new()
	frame_outer.custom_minimum_size = Vector2(200.0, 168.0)
	frame_outer.add_theme_stylebox_override(&"panel", OssuaryTheme.make_frame_style(Color("#121B19"), OssuaryTheme.COL_STONE_RIM, 1, 10, 10))
	top_split.add_child(frame_outer)

	var frame_stack := Control.new()
	frame_stack.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	frame_outer.add_child(frame_stack)

	_b_preview = TextureRect.new()
	_b_preview.name = &"BestiaryPreview"
	_b_preview.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_b_preview.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_b_preview.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_b_preview.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	frame_stack.add_child(_b_preview)

	var reticle := SpecimenReticle.new()
	reticle.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	reticle.mouse_filter = Control.MOUSE_FILTER_IGNORE
	frame_stack.add_child(reticle)

	var meta_col := VBoxContainer.new()
	meta_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	meta_col.add_theme_constant_override(&"separation", 7)
	top_split.add_child(meta_col)

	var name_row := HBoxContainer.new()
	name_row.add_theme_constant_override(&"separation", 10)
	meta_col.add_child(name_row)

	_b_name = Label.new()
	_b_name.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_b_name.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_b_name.add_theme_font_size_override(&"font_size", 22)
	name_row.add_child(_b_name)

	_b_class_badge = PanelContainer.new()
	_b_class_badge.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_b_class_badge.add_theme_stylebox_override(&"panel", OssuaryTheme.make_frame_style(OssuaryTheme.COL_SHADOW, OssuaryTheme.COL_STONE_RIM, 1, 10, 4))
	name_row.add_child(_b_class_badge)
	_b_class_lbl = Label.new()
	_b_class_lbl.add_theme_font_size_override(&"font_size", 12)
	_b_class_lbl.add_theme_color_override(&"font_color", OssuaryTheme.COL_BODY)
	_b_class_badge.add_child(_b_class_lbl)

	_b_meta = Label.new()
	_b_meta.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_b_meta.add_theme_font_size_override(&"font_size", 14)
	_b_meta.add_theme_color_override(&"font_color", OssuaryTheme.COL_BONE)
	meta_col.add_child(_b_meta)

	_b_habitat = Label.new()
	_b_habitat.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_b_habitat.add_theme_font_size_override(&"font_size", 14)
	_b_habitat.add_theme_color_override(&"font_color", OssuaryTheme.COL_BODY)
	meta_col.add_child(_b_habitat)

	_b_counts = Label.new()
	_b_counts.add_theme_font_size_override(&"font_size", 14)
	_b_counts.add_theme_color_override(&"font_color", OssuaryTheme.COL_CYAN)
	meta_col.add_child(_b_counts)

	_b_grant = Label.new()
	_b_grant.add_theme_font_size_override(&"font_size", 14)
	_b_grant.add_theme_color_override(&"font_color", OssuaryTheme.COL_BODY)
	meta_col.add_child(_b_grant)

	cv.add_child(HSeparator.new())

	var tact_panel := PanelContainer.new()
	tact_panel.add_theme_stylebox_override(&"panel", OssuaryTheme.make_frame_style(OssuaryTheme.COL_SHADOW, OssuaryTheme.COL_RIM, 1, 14, 10))
	cv.add_child(tact_panel)
	var tact_v := VBoxContainer.new()
	tact_v.add_theme_constant_override(&"separation", 6)
	tact_panel.add_child(tact_v)
	var tact_hdr := Label.new()
	tact_hdr.text = "FIELD COUNTER"
	tact_hdr.add_theme_font_size_override(&"font_size", 12)
	tact_hdr.add_theme_color_override(&"font_color", OssuaryTheme.COL_CYAN)
	tact_v.add_child(tact_hdr)
	_b_tactical = Label.new()
	_b_tactical.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_b_tactical.add_theme_font_size_override(&"font_size", 14)
	tact_v.add_child(_b_tactical)

	var anat_panel := PanelContainer.new()
	anat_panel.add_theme_stylebox_override(&"panel", OssuaryTheme.make_frame_style(OssuaryTheme.COL_SHADOW, OssuaryTheme.COL_RIM, 1, 14, 10))
	cv.add_child(anat_panel)
	var anat_v := VBoxContainer.new()
	anat_v.add_theme_constant_override(&"separation", 6)
	anat_panel.add_child(anat_v)
	var anat_hdr := Label.new()
	anat_hdr.text = "ANATOMICAL RECORD"
	anat_hdr.add_theme_font_size_override(&"font_size", 12)
	anat_hdr.add_theme_color_override(&"font_color", OssuaryTheme.COL_BONE)
	anat_v.add_child(anat_hdr)
	_b_anatomical = Label.new()
	_b_anatomical.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_b_anatomical.add_theme_font_size_override(&"font_size", 14)
	_b_anatomical.add_theme_color_override(&"font_color", OssuaryTheme.COL_BODY)
	anat_v.add_child(_b_anatomical)

	var b_spacer := Control.new()
	b_spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	cv.add_child(b_spacer)

	var status_strip := PanelContainer.new()
	status_strip.add_theme_stylebox_override(&"panel", OssuaryTheme.make_frame_style(OssuaryTheme.COL_SHADOW, OssuaryTheme.COL_STONE_RIM, 1, 14, 8))
	cv.add_child(status_strip)
	_b_status_lbl = Label.new()
	_b_status_lbl.add_theme_font_size_override(&"font_size", 12)
	_b_status_lbl.add_theme_color_override(&"font_color", OssuaryTheme.COL_BONE)
	status_strip.add_child(_b_status_lbl)
	return row


func _rebuild_bestiary_list() -> void:
	if _bestiary_list == null:
		return
	for ch: Node in _bestiary_list.get_children():
		_bestiary_list.remove_child(ch)
		ch.queue_free()
	_bestiary_btns.clear()
	_bestiary_base_names.clear()
	var gs: Node = get_node_or_null("/root/GameState") if is_inside_tree() else null
	var kills_d: Dictionary = gs.get(&"bestiary_kills") as Dictionary if gs != null else {}
	for i: int in range(_bestiary_entries.size()):
		var e: Dictionary = _bestiary_entries[i] as Dictionary
		var eid: String = String(e.get("id", ""))
		var known: bool = _is_species_known(eid)
		var kc: int = int(kills_d.get(StringName(eid), kills_d.get(eid, 0)))
		var btn := Button.new()
		btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
		btn.custom_minimum_size = Vector2(0.0, 38.0)
		btn.focus_mode = Control.FOCUS_ALL
		btn.add_theme_font_size_override(&"font_size", 14)
		var base_txt: String = ("%s  (%d)" % [String(e.get("name", eid)), kc]) if known else ("%s  UNKNOWN" % String(e.get("code", "SPECIMEN")))
		btn.text = base_txt
		var pick: int = i
		btn.pressed.connect(func() -> void: _select_bestiary(pick))
		OssuaryTheme.wire_button_feedback(btn, false)
		_bestiary_list.add_child(btn)
		_bestiary_btns.append(btn)
		_bestiary_base_names.append(base_txt)


func _style_class_badge(classification: String) -> void:
	if _b_class_badge == null or _b_class_lbl == null:
		return
	var cls_u: String = classification.to_upper()
	var bg: Color = OssuaryTheme.COL_FOG_DEEP
	var border: Color = OssuaryTheme.COL_STONE_RIM
	var txt_col: Color = OssuaryTheme.COL_BODY
	if cls_u == "BOSS":
		bg = OssuaryTheme.COL_MAROON
		border = OssuaryTheme.COL_WARN
		txt_col = Color("#FF8E8E")
	elif cls_u == "MINI-BOSS" or cls_u == "PREDATOR" or cls_u == "APEX" or cls_u == "WARDEN":
		bg = Color("#242014")
		border = OssuaryTheme.COL_CHITIN.lightened(0.2)
		txt_col = OssuaryTheme.COL_BODY
	elif cls_u == "X-DIM BOSS":
		bg = Color("#1B1014")
		border = Color("#E0E8E2")
		txt_col = Color("#F2F8F4")
	elif cls_u == "X-DIM":
		bg = Color("#141D1B")
		border = Color("#B0BAB3")
		txt_col = Color("#E0E8E2")
	_b_class_badge.add_theme_stylebox_override(&"panel", OssuaryTheme.make_frame_style(bg, border, 1, 10, 4))
	_b_class_lbl.text = cls_u if not cls_u.is_empty() else "UNKNOWN"
	_b_class_lbl.add_theme_color_override(&"font_color", txt_col)


func _refresh_bestiary_selection_highlight() -> void:
	for i: int in range(_bestiary_btns.size()):
		var btn: Button = _bestiary_btns[i]
		if not is_instance_valid(btn):
			continue
		var base_t: String = _bestiary_base_names[i] if i < _bestiary_base_names.size() else btn.text
		if i == _bestiary_idx:
			var act_box := OssuaryTheme.make_frame_style(OssuaryTheme.COL_FOG_MID, OssuaryTheme.COL_STONE_RIM, 2, 12, 8)
			act_box.border_width_left = 4
			btn.add_theme_stylebox_override(&"normal", act_box)
			btn.add_theme_stylebox_override(&"hover", act_box)
			btn.add_theme_color_override(&"font_color", OssuaryTheme.COL_CYAN)
			btn.text = "> " + base_t
		else:
			btn.remove_theme_stylebox_override(&"normal")
			btn.remove_theme_stylebox_override(&"hover")
			btn.remove_theme_color_override(&"font_color")
			btn.text = base_t


func _select_bestiary(idx: int) -> void:
	if _bestiary_entries.is_empty():
		return
	_bestiary_idx = clampi(idx, 0, _bestiary_entries.size() - 1)
	_refresh_bestiary_selection_highlight()
	if _bestiary_idx < _bestiary_btns.size() and is_instance_valid(_bestiary_btns[_bestiary_idx]):
		if _active_tab == 1 and _bestiary_btns[_bestiary_idx].is_visible_in_tree():
			_bestiary_btns[_bestiary_idx].grab_focus()
		if _bestiary_scroll != null:
			_pending_bestiary_scroll = true
	var e: Dictionary = _bestiary_entries[_bestiary_idx] as Dictionary
	var eid: String = String(e.get("id", ""))
	var known: bool = _is_species_known(eid)
	var gs: Node = get_node_or_null("/root/GameState") if is_inside_tree() else null
	var seen_d: Dictionary = gs.get(&"bestiary_seen") as Dictionary if gs != null else {}
	var kills_d: Dictionary = gs.get(&"bestiary_kills") as Dictionary if gs != null else {}
	var sc: int = int(seen_d.get(StringName(eid), seen_d.get(eid, 0)))
	var kc: int = int(kills_d.get(StringName(eid), kills_d.get(eid, 0)))

	if not known:
		_b_preview.texture = null
		_b_name.text = "%s  UNLOGGED" % String(e.get("code", ""))
		_style_class_badge(String(e.get("classification", "UNKNOWN")))
		_b_meta.text = "CLASSIFICATION: %s" % String(e.get("classification", "UNKNOWN"))
		_b_habitat.text = "HABITAT SECTORS: UNCHARTED"
		_b_counts.text = "ENCOUNTERS: 0   |   ELIMINATIONS: 0"
		_b_grant.text = ""
		_b_tactical.text = "Encounter this specimen inside the facility to log behavioral notes."
		_b_anatomical.text = "No physical record acquired yet."
		if _b_status_lbl != null:
			_b_status_lbl.text = "STATUS: UNLOGGED   |   DISPOSITION: UNKNOWN"
		return

	var sheet_path: String = String(e.get("sheet_path", ""))
	if ResourceLoader.exists(sheet_path):
		var sheet: Texture2D = load(sheet_path) as Texture2D
		if sheet != null:
			var hf: int = maxi(1, int(e.get("hframes", 1)))
			var vf: int = maxi(1, int(e.get("vframes", 1)))
			var pf: int = clampi(int(e.get("preview_frame", 0)), 0, hf * vf - 1)
			var fw: float = float(sheet.get_width()) / float(hf)
			var fh: float = float(sheet.get_height()) / float(vf)
			var atlas := AtlasTexture.new()
			atlas.atlas = sheet
			atlas.region = Rect2(float(pf % hf) * fw, float(int(pf / hf)) * fh, fw, fh)
			_b_preview.texture = atlas
	_b_name.text = String(e.get("name", eid))
	_style_class_badge(String(e.get("classification", "")))
	_b_meta.text = "%s  |  %s  |  %s" % [String(e.get("code", "")), String(e.get("classification", "")), String(e.get("zone", ""))]
	var room_arr: Variant = e.get("rooms", [])
	var rooms_txt: String = "UNSPECIFIED"
	if room_arr is Array and not (room_arr as Array).is_empty():
		var r_parts: Array[String] = []
		for rv: Variant in (room_arr as Array):
			r_parts.append(String(rv))
		rooms_txt = ", ".join(r_parts)
	_b_habitat.text = "HABITAT SECTORS: %s" % rooms_txt
	_b_counts.text = "ENCOUNTERS: %d   |   ELIMINATIONS: %d" % [sc, kc]
	var grants: Array[String] = []
	var sf: String = String(e.get("shapeshift_form", ""))
	var ag: String = String(e.get("ability_grant", ""))
	if not sf.is_empty():
		grants.append("FORM: " + sf.to_upper())
	if not ag.is_empty():
		var ab_prefix: String = "BOSS ABILITY: " if (bool(e.get("is_boss", false)) and sf.is_empty()) else "ABILITY: "
		grants.append(ab_prefix + ag.to_upper())
	_b_grant.text = "  |  ".join(grants)
	_b_grant.visible = not grants.is_empty()
	_b_tactical.text = String(e.get("tactical_note", ""))
	_b_anatomical.text = String(e.get("anatomical_note", ""))
	if _b_status_lbl != null:
		var cls_u: String = String(e.get("classification", "")).to_upper()
		var traits: Array[String] = ["STATUS: LOGGED"]
		if cls_u == "X-DIM BOSS":
			traits.append("X-DIMENSION PORTAL BOSS")
		elif cls_u == "X-DIM":
			traits.append("X-DIMENSION ENTITY")
		else:
			traits.append("HOSTILE BOSS" if bool(e.get("is_boss", false)) else "STANDARD SPECIMEN")
		traits.append("ASSIMILABLE" if not sf.is_empty() else "NON-ASSIMILABLE")
		_b_status_lbl.text = "   |   ".join(traits)


func _build_dossier_page(parent: Control) -> Control:
	var scroll := ScrollContainer.new()
	scroll.name = &"DossierPage"
	scroll.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	parent.add_child(scroll)

	_dossier_box = VBoxContainer.new()
	_dossier_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_dossier_box.add_theme_constant_override(&"separation", 12)
	scroll.add_child(_dossier_box)
	return scroll


func _rebuild_dossier() -> void:
	if _dossier_box == null:
		return
	for ch: Node in _dossier_box.get_children():
		_dossier_box.remove_child(ch)
		ch.queue_free()
	var gs: Node = get_node_or_null("/root/GameState") if is_inside_tree() else null
	var st: Node = get_node_or_null("/root/SettingsManager")
	var assim: float = float(gs.call(&"get_assimilation_ratio")) if gs != null else 0.0
	var tier: int = int(gs.call(&"get_reckoning_tier")) if gs != null else 0
	var tier_lbl: String = ["INTACT", "FRACTURED", "CONSUMED"][clampi(tier, 0, 2)]

	var cols := HBoxContainer.new()
	cols.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	cols.add_theme_constant_override(&"separation", 14)
	_dossier_box.add_child(cols)

	# LEFT COLUMN: Biological Reckoning + Facility Progress
	var left_col := VBoxContainer.new()
	left_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left_col.size_flags_stretch_ratio = 1.15
	left_col.add_theme_constant_override(&"separation", 12)
	cols.add_child(left_col)

	var reck_v: VBoxContainer = _make_dossier_card(left_col, "BIOLOGICAL RECKONING", OssuaryTheme.COL_STONE_RIM)
	var subj_hdr := HBoxContainer.new()
	reck_v.add_child(subj_hdr)
	var subj_lbl := Label.new()
	subj_lbl.text = "SUBJECT 777"
	subj_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	subj_lbl.add_theme_font_size_override(&"font_size", 18)
	subj_hdr.add_child(subj_lbl)
	var tier_val := Label.new()
	tier_val.text = "%s (%d%%)" % [tier_lbl, int(roundf(assim * 100.0))]
	tier_val.add_theme_font_size_override(&"font_size", 16)
	tier_val.add_theme_color_override(&"font_color", Color("#E07474") if tier >= 2 else (OssuaryTheme.COL_CHITIN.lightened(0.4) if tier == 1 else OssuaryTheme.COL_CYAN))
	subj_hdr.add_child(tier_val)

	var meter := ReckoningMeter.new()
	meter.custom_minimum_size = Vector2(0.0, 40.0)
	meter.set_state(assim, tier)
	reck_v.add_child(meter)

	var g_cnt: int = int(gs.get(&"consumed_guard_count")) if gs != null else 0
	var s_cnt: int = int(gs.get(&"consumed_scientist_count")) if gs != null else 0
	var c_cnt: int = int(gs.get(&"consumed_creature_count")) if gs != null else 0
	var sh_cnt: int = int(gs.get(&"shapeshift_count")) if gs != null else 0
	var form_s: String = String(gs.get(&"last_consumed_form")).to_upper() if gs != null and not StringName(gs.get(&"last_consumed_form")).is_empty() else "NONE"
	_add_kv_row(reck_v, "STORED FORM / SHIFTS / CONSUMED", "%s  |  %d  |  %d" % [form_s, sh_cnt, c_cnt], OssuaryTheme.COL_BODY)
	_add_pip_row(reck_v, "GUARD ASSIMILATION (STATIC PULSE)", g_cnt, 3)
	_add_pip_row(reck_v, "SCIENTIST ASSIMILATION (VOLATILE RUPTURE)", s_cnt, 3)

	var prog_v: VBoxContainer = _make_dossier_card(left_col, "WING SEALS", OssuaryTheme.COL_RIM)
	for seal_pair: Array in [
		["SEAL I : MATRIARCH CISTERN", gs != null and bool(gs.get(&"seal_cistern"))],
		["SEAL II : WARDEN CELLBLOCK", gs != null and bool(gs.get(&"seal_prison"))],
		["SEAL III : OSSUARY BURROW", gs != null and bool(gs.get(&"seal_burrow"))],
	]:
		var broken: bool = bool(seal_pair[1])
		_add_kv_row(prog_v, String(seal_pair[0]), "BROKEN" if broken else "SEALED", OssuaryTheme.COL_CYAN if broken else OssuaryTheme.COL_BONE)

	# RIGHT COLUMN: Archive Decisions + Cross-Run Endings + Exploration Ledger
	var right_col := VBoxContainer.new()
	right_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right_col.size_flags_stretch_ratio = 0.92
	right_col.add_theme_constant_override(&"separation", 10)
	cols.add_child(right_col)

	var dec_v: VBoxContainer = _make_dossier_card(right_col, "ARCHIVE DECISIONS", OssuaryTheme.COL_RIM)
	var ch_d: Dictionary = gs.get(&"dialogue_choices") as Dictionary if gs != null else {}
	for pair: Array in [
		[&"sci_stance", "Lab R-SCI Scientist"],
		[&"voss_stance", "P6 Technician Voss"],
		[&"p21_record", "P21 Quarantine Log"],
		[&"archive_note", "R17 Archive Terminal"],
	]:
		var key: StringName = pair[0] as StringName
		var val_s: String = String(ch_d.get(key, ch_d.get(String(key), "UNDECIDED"))).to_upper()
		_add_kv_row(dec_v, String(pair[1]), val_s, OssuaryTheme.COL_CYAN if val_s != "UNDECIDED" else OssuaryTheme.COL_BONE)

	var end_list: Array = st.call(&"get_endings_unlocked") as Array if st != null and st.has_method(&"get_endings_unlocked") else []
	var end_v: VBoxContainer = _make_dossier_card(right_col, "CROSS-RUN ENDINGS (%d/3)" % end_list.size(), OssuaryTheme.COL_STONE_RIM)
	for epair: Array in [
		["the_false_horizon", "ENDING I", "THE FALSE HORIZON"],
		["the_new_specimen", "ENDING II", "THE NEW SPECIMEN"],
		["witness_of_the_cage", "ENDING III", "THE WITNESS OF THE CAGE"],
	]:
		var eid: String = String(epair[0])
		var has_end: bool = end_list.has(eid)
		_add_kv_row(
			end_v,
			String(epair[1]),
			String(epair[2]) if has_end else "[UNRECORDED]",
			OssuaryTheme.COL_CYAN if has_end else OssuaryTheme.COL_BONE
		)

	var m_vis: int = _map_canvas.get_visited_count() if _map_canvas != null else 0
	var m_tot: int = _map_canvas.get_room_count() if _map_canvas != null else 30
	var m_shown: int = m_tot if _reveal_all else m_vis
	var b_seen: int = 0
	for e_v: Variant in _bestiary_entries:
		if e_v is Dictionary and _is_species_known(String((e_v as Dictionary).get("id", ""))):
			b_seen += 1
	var caches: int = int(gs.call(&"get_hidden_cache_count")) if gs != null else 0
	var deaths: int = int(gs.get(&"death_count")) if gs != null else 0
	var ptime: float = float(gs.get(&"playtime_sec")) if gs != null else 0.0
	var exp_v: VBoxContainer = _make_dossier_card(right_col, "EXPLORATION LEDGER", OssuaryTheme.COL_RIM)
	_add_kv_row(exp_v, "SECTORS  |  BESTIARY  |  CACHES", "%d/%d   |   %d/%d   |   %d/13" % [m_shown, m_tot, b_seen, _bestiary_entries.size(), caches], OssuaryTheme.COL_BODY)
	_add_kv_row(exp_v, "DEATHS  |  ELAPSED", "%d   |   %s" % [deaths, OssuaryTheme.format_playtime(ptime)], OssuaryTheme.COL_BONE)
	var x_runs: int = int(gs.get(&"x_dim_transition_count")) if gs != null else 0
	var x_on: bool = gs != null and bool(gs.get(&"x_dim_active"))
	var x_dead: bool = gs != null and bool(gs.get(&"x_dim_boss_dead"))
	var x_port: bool = gs != null and bool(gs.get(&"x_dim_portal_open"))
	var x_runs_txt: String = ("%d  |  ACTIVE" % x_runs) if x_on else str(x_runs)
	_add_kv_row(exp_v, "X-DIMENSION EXCURSIONS", x_runs_txt, Color("#E0E8E2") if x_on else OssuaryTheme.COL_BONE)
	var choir_txt: String = "DEFEATED" if x_dead else ("PORTAL OPEN" if x_port else "DORMANT")
	_add_kv_row(exp_v, "THE UNLIT CHOIR", choir_txt, OssuaryTheme.COL_CYAN if (x_dead or x_port) else OssuaryTheme.COL_BONE)


func _make_dossier_card(parent: Control, title_txt: String, border_col: Color) -> VBoxContainer:
	var card := PanelContainer.new()
	card.add_theme_stylebox_override(&"panel", OssuaryTheme.make_frame_style(OssuaryTheme.COL_OXBLOOD, border_col, 2, 14, 10))
	parent.add_child(card)
	var v := VBoxContainer.new()
	v.add_theme_constant_override(&"separation", 6)
	card.add_child(v)
	var hdr := Label.new()
	hdr.text = title_txt
	hdr.add_theme_font_size_override(&"font_size", 12)
	hdr.add_theme_color_override(&"font_color", OssuaryTheme.COL_BONE)
	v.add_child(hdr)
	v.add_child(HSeparator.new())
	return v


func _add_kv_row(parent: Control, key_txt: String, val_txt: String, val_col: Color) -> void:
	var box := PanelContainer.new()
	box.add_theme_stylebox_override(&"panel", OssuaryTheme.make_frame_style(OssuaryTheme.COL_SHADOW, OssuaryTheme.COL_RIM, 1, 10, 4))
	parent.add_child(box)
	var row := HBoxContainer.new()
	row.add_theme_constant_override(&"separation", 8)
	box.add_child(row)
	var kl := Label.new()
	kl.text = key_txt
	kl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	kl.add_theme_font_size_override(&"font_size", 13)
	kl.add_theme_color_override(&"font_color", OssuaryTheme.COL_BONE)
	row.add_child(kl)
	var vl := Label.new()
	vl.text = val_txt
	vl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	vl.add_theme_font_size_override(&"font_size", 13)
	vl.add_theme_color_override(&"font_color", val_col)
	row.add_child(vl)


func _add_pip_row(parent: Control, label_txt: String, count: int, max_count: int) -> void:
	var box := PanelContainer.new()
	box.add_theme_stylebox_override(&"panel", OssuaryTheme.make_frame_style(OssuaryTheme.COL_SHADOW, OssuaryTheme.COL_RIM, 1, 10, 6))
	parent.add_child(box)
	var row := HBoxContainer.new()
	row.add_theme_constant_override(&"separation", 10)
	box.add_child(row)
	var lbl := Label.new()
	lbl.text = label_txt
	lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	lbl.add_theme_font_size_override(&"font_size", 13)
	lbl.add_theme_color_override(&"font_color", OssuaryTheme.COL_BODY)
	row.add_child(lbl)
	var pips := HBoxContainer.new()
	pips.add_theme_constant_override(&"separation", 4)
	row.add_child(pips)
	for i: int in range(max_count):
		var p := ColorRect.new()
		p.custom_minimum_size = Vector2(18.0, 12.0)
		p.color = OssuaryTheme.COL_CYAN if i < count else OssuaryTheme.COL_PLUM
		pips.add_child(p)
	var num := Label.new()
	num.text = "%d/%d" % [count, max_count]
	num.add_theme_font_size_override(&"font_size", 13)
	num.add_theme_color_override(&"font_color", OssuaryTheme.COL_CYAN if count >= max_count else OssuaryTheme.COL_BONE)
	row.add_child(num)


func _on_close() -> void:
	var ui: Node = get_node_or_null("/root/UIManager")
	if ui != null:
		ui.call(&"pop_screen", false)


class MapLegendControl extends Control:
	func _draw() -> void:
		var fnt: Font = get_theme_default_font()
		if fnt == null:
			return
		draw_string(fnt, Vector2(0.0, 12.0), "LEGEND", HORIZONTAL_ALIGNMENT_LEFT, -1.0, 12, OssuaryTheme.COL_BONE)
		var rows: Array[Array] = [
			["diamond", "CURRENT LOCATION"],
			["cross", "CHECKPOINT SHRINE (P5)"],
			["triangle", "WING SEAL BOSS"],
			["cleared", "CLEARED SEAL BOSS"],
			["lock", "LOCKED PASSAGE"],
			["cache", "UNCLAIMED CACHE"],
		]
		for i: int in range(rows.size()):
			var cy: float = 30.0 + float(i) * 21.0
			var icon_c := Vector2(10.0, cy)
			var kind: String = String(rows[i][0])
			if kind == "diamond":
				var dpts := PackedVector2Array([icon_c + Vector2(0.0, -5.0), icon_c + Vector2(5.0, 0.0), icon_c + Vector2(0.0, 5.0), icon_c + Vector2(-5.0, 0.0)])
				draw_colored_polygon(dpts, OssuaryTheme.COL_CYAN)
			elif kind == "cross":
				draw_line(icon_c + Vector2(-4.0, 0.0), icon_c + Vector2(4.0, 0.0), OssuaryTheme.COL_CYAN, 2.0)
				draw_line(icon_c + Vector2(0.0, -4.0), icon_c + Vector2(0.0, 4.0), OssuaryTheme.COL_CYAN, 2.0)
			elif kind == "triangle":
				var tpts := PackedVector2Array([icon_c + Vector2(0.0, -5.0), icon_c + Vector2(5.0, 4.0), icon_c + Vector2(-5.0, 4.0)])
				draw_colored_polygon(tpts, OssuaryTheme.COL_WARN)
			elif kind == "cleared":
				var cpts := PackedVector2Array([icon_c + Vector2(0.0, -5.0), icon_c + Vector2(5.0, 4.0), icon_c + Vector2(-5.0, 4.0)])
				draw_colored_polygon(cpts, OssuaryTheme.COL_STONE_RIM)
			elif kind == "lock":
				draw_rect(Rect2(icon_c - Vector2(4.0, 4.0), Vector2(8.0, 8.0)), OssuaryTheme.COL_WARN)
			elif kind == "cache":
				draw_rect(Rect2(icon_c - Vector2(2.5, 2.5), Vector2(5.0, 5.0)), OssuaryTheme.COL_CYAN)
			draw_string(fnt, Vector2(26.0, cy + 4.0), String(rows[i][1]), HORIZONTAL_ALIGNMENT_LEFT, -1.0, 13, OssuaryTheme.COL_BODY)


class SpecimenReticle extends Control:
	func _draw() -> void:
		var col := Color(0.22, 0.96, 1.0, 0.28)
		var l: float = 6.0
		var w: float = size.x
		var h: float = size.y
		draw_line(Vector2(0.0, 0.0), Vector2(l, 0.0), col, 1.0)
		draw_line(Vector2(0.0, 0.0), Vector2(0.0, l), col, 1.0)
		draw_line(Vector2(w, 0.0), Vector2(w - l, 0.0), col, 1.0)
		draw_line(Vector2(w, 0.0), Vector2(w, l), col, 1.0)
		draw_line(Vector2(0.0, h), Vector2(l, h), col, 1.0)
		draw_line(Vector2(0.0, h), Vector2(0.0, h - l), col, 1.0)
		draw_line(Vector2(w, h), Vector2(w - l, h), col, 1.0)
		draw_line(Vector2(w, h), Vector2(w, h - l), col, 1.0)


class ReckoningMeter extends Control:
	var _ratio: float = 0.0
	var _tier: int = 0

	func set_state(ratio: float, tier: int) -> void:
		_ratio = clampf(ratio, 0.0, 1.0)
		_tier = tier
		queue_redraw()

	func _draw() -> void:
		var bar_y: float = 4.0
		var bar_h: float = 16.0
		var bar_w: float = maxf(size.x, 10.0)
		var segs: int = 10
		var gap: float = 3.0
		var seg_w: float = (bar_w - gap * float(segs - 1)) / float(segs)
		var fill_col: Color = OssuaryTheme.COL_WARN if _tier >= 2 else (OssuaryTheme.COL_CHITIN.lightened(0.25) if _tier == 1 else OssuaryTheme.COL_CYAN)
		for i: int in range(segs):
			var sx: float = float(i) * (seg_w + gap)
			var seg_rect := Rect2(Vector2(sx, bar_y), Vector2(seg_w, bar_h))
			draw_rect(seg_rect, OssuaryTheme.COL_VOID, true)
			var lo: float = float(i) / float(segs)
			var hi: float = float(i + 1) / float(segs)
			if _ratio > lo:
				var frac: float = clampf((_ratio - lo) / (hi - lo), 0.0, 1.0)
				draw_rect(Rect2(seg_rect.position + Vector2(1.0, 1.0), Vector2(maxf(0.0, (seg_w - 2.0) * frac), bar_h - 2.0)), fill_col, true)
			draw_rect(seg_rect, OssuaryTheme.COL_RIM, false, 1.0)

		var x25: float = floorf(bar_w * 0.25)
		var x65: float = floorf(bar_w * 0.65)
		draw_line(Vector2(x25, 0.0), Vector2(x25, bar_y + bar_h + 4.0), OssuaryTheme.COL_CHITIN.lightened(0.35), 2.0)
		draw_line(Vector2(x65, 0.0), Vector2(x65, bar_y + bar_h + 4.0), OssuaryTheme.COL_WARN, 2.0)
		var fnt: Font = get_theme_default_font()
		if fnt != null:
			draw_string(fnt, Vector2(0.0, 36.0), "0%", HORIZONTAL_ALIGNMENT_LEFT, -1.0, 11, OssuaryTheme.COL_BONE)
			draw_string(fnt, Vector2(maxf(0.0, x25 - 32.0), 36.0), "25% FRACTURED", HORIZONTAL_ALIGNMENT_LEFT, -1.0, 11, Color("#B7AD7C"))
			draw_string(fnt, Vector2(minf(bar_w - 102.0, x65 - 32.0), 36.0), "65% CONSUMED", HORIZONTAL_ALIGNMENT_LEFT, -1.0, 11, Color("#E07474"))
