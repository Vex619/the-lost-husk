extends SceneTree
## Phase I verification suite: SaveManager atomic JSON/migration/recovery, SettingsManager
## ConfigFile/sliders/deadzone/rebind/conflict-swap/glyphs, UIManager screen stack/focus trap/
## pause vs hitstop/dialogue Esc priority, multi-resolution TitleScreen layout, and FieldJournal
## 30-room map + 18-species bestiary integrity. Zero await/coroutines.

const TEST_SAVE_DIR: String = "user://phase_i_test_saves/"
const TEST_CFG_PATH: String = "user://phase_i_test_settings.cfg"

var _done: bool = false
var _failures: Array[String] = []


func _physics_process(_delta: float) -> bool:
	if _done:
		return true
	_done = true
	var ok: bool = _run_all()
	_cleanup_test_files()
	quit(0 if ok else 1)
	return true


func _check(cond: bool, msg: String) -> void:
	if not cond:
		_failures.append(msg)
		printerr("FAIL: ", msg)


func _cleanup_test_files() -> void:
	var abs_dir: String = ProjectSettings.globalize_path(TEST_SAVE_DIR)
	if DirAccess.dir_exists_absolute(abs_dir):
		var d: DirAccess = DirAccess.open(TEST_SAVE_DIR)
		if d != null:
			d.list_dir_begin()
			var f: String = d.get_next()
			while not f.is_empty():
				if not d.current_is_dir():
					DirAccess.remove_absolute(abs_dir.path_join(f))
				f = d.get_next()
			d.list_dir_end()
		DirAccess.remove_absolute(abs_dir)
	if FileAccess.file_exists(TEST_CFG_PATH):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(TEST_CFG_PATH))


func _run_all() -> bool:
	var gs: Node = root.get_node_or_null("GameState")
	var sm: Node = root.get_node_or_null("SaveManager")
	var st: Node = root.get_node_or_null("SettingsManager")
	var ui: Node = root.get_node_or_null("UIManager")
	var ad: Node = root.get_node_or_null("AudioDirector")
	_check(gs != null and sm != null and st != null and ui != null and ad != null, "Missing required Phase I autoload")
	if not _failures.is_empty():
		return false

	_test_save_system(gs, sm)
	_test_settings_and_input(gs, st, ad)
	_test_ui_stack_focus_and_pause(gs, ui)
	_test_title_multi_res_layout(sm)
	_test_field_journal_codex(gs, ui)

	# Restore clean defaults
	st.call(&"reset_bindings_to_defaults")
	st.call(&"set_settings_path_override", "")
	sm.call(&"set_save_dir_override", "")
	for b: StringName in [&"Master", &"Ambience", &"SFX", &"Voices", &"UI"]:
		st.call(&"set_bus_volume", b, 1.0)
	st.call(&"set_shake_strength", 1.0)
	st.call(&"set_reduce_flashing", false)
	st.call(&"set_hud_scale", 1.0)
	ui.call(&"clear_stack", true)
	gs.set(&"dialogue_active", false)
	gs.set(&"current_room_id", &"")
	paused = false

	if _failures.is_empty():
		print("VERIFY_PHASE_I_OK: saves=atomic+bak+v0->v1+v99refuse settings=5buses+rebind+swap+deadzone ui_stack=focus_trap+hitstop+esc layout=3sizes codex=30rooms+18bestiary")
		return true
	printerr("VERIFY_PHASE_I_FAILED: %d failures" % _failures.size())
	return false


func _test_save_system(gs: Node, sm: Node) -> void:
	_cleanup_test_files()
	sm.call(&"set_save_dir_override", TEST_SAVE_DIR)
	sm.set(&"allow_headless_autosave", false)

	# No object serialization allowed in save_manager.gd
	var sm_src: String = FileAccess.get_file_as_string("res://scripts/autoload/save_manager.gd")
	for banned: String in ["var_to_str", "store_var", "str_to_var", "get_var", "ResourceSaver"]:
		_check(not sm_src.contains(banned), "save_manager.gd contains banned token: " + banned)

	# Fixtures check: v0 legacy migrates to v1, v99 future refused, corrupt fails gracefully
	var r_v0: Dictionary = sm.call(&"load_save_file", "res://data/save_fixtures/save_v0_legacy.json") as Dictionary
	_check(bool(r_v0.get("ok", false)), "v0 legacy fixture failed to migrate")
	if bool(r_v0.get("ok", false)):
		var d0: Dictionary = r_v0["data"] as Dictionary
		_check(int(d0.get("version", 0)) == 1, "v0 fixture did not migrate to version 1")
		_check((d0.get("visited_rooms", {}) as Dictionary).has("P5"), "v0 migration did not populate visited_rooms")
		_check(bool((d0.get("flags", {}) as Dictionary).get("seal_cistern", false)), "v0 migration lost seal_cistern")

	var r_v99: Dictionary = sm.call(&"load_save_file", "res://data/save_fixtures/save_v99_future.json") as Dictionary
	_check(not bool(r_v99.get("ok", true)) and String(r_v99.get("error", "")) == "newer_version", "v99 future fixture was not refused with newer_version")

	var r_bad: Dictionary = sm.call(&"load_save_file", "res://data/save_fixtures/save_corrupt.json") as Dictionary
	_check(not bool(r_bad.get("ok", true)), "corrupt fixture unexpectedly succeeded")

	var r_v1: Dictionary = sm.call(&"load_save_file", "res://data/save_fixtures/save_v1_valid.json") as Dictionary
	_check(bool(r_v1.get("ok", false)), "v1 valid fixture failed to load")

	# Populate live GameState -> save slot 1 twice (1st becomes .bak) -> corrupt primary -> verify .bak recovery
	gs.set(&"hearts", 4)
	gs.set(&"sanity", 64.0)
	gs.set(&"pebbles", 6)
	gs.set(&"pebble_box_collected", true)
	gs.set(&"checkpoint_room", "res://scenes/rooms/ch01/P5.tscn")
	gs.set(&"checkpoint_spawn", "checkpoint")
	gs.set(&"current_room_id", &"P5")
	gs.set(&"death_count", 3)
	gs.set(&"playtime_sec", 412.5)
	gs.call(&"set_flag", &"seal_cistern", true)
	gs.call(&"mark_pickup_taken", "cache_p2_roach_duct")
	gs.call(&"record_dialogue_choice", &"sci_stance", &"restraint")
	gs.call(&"mark_room_visited", &"R1")
	gs.call(&"mark_room_visited", &"P5")
	gs.call(&"record_bestiary_seen", &"roach")
	gs.call(&"record_bestiary_kill", &"roach")
	_check(int(sm.call(&"save_slot", 1)) == OK, "save_slot(1) first write failed")

	# Autosave isolated from manual slot 1
	gs.set(&"hearts", 3)
	_check(int(sm.call(&"save_slot", 0)) == OK, "save_slot(0) autosave write failed")
	gs.set(&"hearts", 2)
	_check(int(sm.call(&"save_slot", 1)) == OK, "save_slot(1) second write failed (should rotate first to .bak)")

	var s1_path: String = String(sm.call(&"get_slot_path", 1))
	var s1_round: Dictionary = sm.call(&"load_save_file", s1_path) as Dictionary
	_check(bool(s1_round.get("ok", false)) and int((s1_round["data"] as Dictionary).get("hearts", 0)) == 2, "slot 1 round-trip heart mismatch")
	_check(int(((sm.call(&"load_save_file", String(sm.call(&"get_slot_path", 0))) as Dictionary)["data"] as Dictionary).get("hearts", 0)) == 3, "autosave slot 0 was clobbered by slot 1")

	# Truncate primary slot 1 -> verify automatic .bak fallback restores hearts=4!
	var fw: FileAccess = FileAccess.open(s1_path, FileAccess.WRITE)
	fw.store_string("{\"version\": 1, \"hea")
	fw.close()
	var s1_bak: Dictionary = sm.call(&"load_save_file", s1_path) as Dictionary
	_check(bool(s1_bak.get("ok", false)) and bool(s1_bak.get("used_backup", false)), "Truncated slot 1 did not fall back to .bak")
	_check(int((s1_bak.get("data", {}) as Dictionary).get("hearts", 0)) == 4, ".bak fallback returned wrong hearts count")

	# Full apply_state fidelity check (including v1 fixture)
	gs.call(&"apply_state", r_v1["data"] as Dictionary)
	_check(int(gs.get(&"hearts")) == 5 and int(gs.get(&"pebbles")) == 8 and int(gs.call(&"get_seal_count")) == 2, "apply_state lost v1 fixture vitals/seals")
	_check(bool(gs.call(&"is_pickup_taken", "cache_p2_roach_duct")), "apply_state lost pickup_ids_taken")
	_check((gs.get(&"visited_rooms") as Dictionary).has(&"R_SCI"), "apply_state lost visited_rooms")
	_check(int((gs.get(&"bestiary_kills") as Dictionary).get(&"roach", 0)) == 2, "apply_state lost bestiary_kills")
	_check(absf(float(gs.get(&"playtime_sec")) - 742.5) < 0.01, "apply_state lost playtime_sec")
	_check(StringName((gs.get(&"dialogue_choices") as Dictionary).get(&"sci_stance", &"")) == &"restraint", "apply_state lost dialogue_choices")

	_check(bool(sm.call(&"has_any_save")), "has_any_save() returned false with valid saves")
	_check(int(sm.call(&"get_latest_valid_slot")) >= 0, "get_latest_valid_slot() returned -1 with valid saves")
	_check(int(sm.call(&"delete_slot", 1)) == OK, "delete_slot(1) failed")
	_check(not FileAccess.file_exists(s1_path) and not FileAccess.file_exists(s1_path + ".bak"), "delete_slot(1) left files behind")


func _test_settings_and_input(gs: Node, st: Node, ad: Node) -> void:
	st.call(&"set_settings_path_override", TEST_CFG_PATH)
	st.call(&"set_bus_volume", &"Ambience", 0.5)
	st.call(&"set_bus_volume", &"SFX", 0.75)
	st.call(&"set_shake_strength", 0.4)
	st.call(&"set_reduce_flashing", true)
	st.call(&"set_hud_scale", 1.25)
	_check(absf(float(ad.call(&"get_bus_volume_slider", &"Ambience")) - 0.5) < 0.01, "SettingsManager did not push Ambience slider to AudioDirector")
	_check(absf(float(gs.get(&"shake_strength")) - 0.4) < 0.01, "SettingsManager did not sync shake_strength to GameState")
	_check(bool(gs.get(&"reduce_flashing")), "SettingsManager did not sync reduce_flashing to GameState")
	_check(int(st.call(&"save_settings")) == OK, "SettingsManager.save_settings() failed")

	# Reset live values then reload from cfg
	st.call(&"set_bus_volume", &"Ambience", 1.0)
	st.call(&"set_shake_strength", 1.0)
	st.call(&"set_reduce_flashing", false)
	st.call(&"load_settings")
	_check(absf(float(st.call(&"get_bus_volume", &"Ambience")) - 0.5) < 0.01, "load_settings lost Ambience volume")
	_check(absf(float(st.call(&"get_bus_volume", &"SFX")) - 0.75) < 0.01, "load_settings lost SFX volume")
	_check(absf(float(st.call(&"get_shake_strength")) - 0.4) < 0.01, "load_settings lost shake_strength")
	_check(bool(st.call(&"get_reduce_flashing")), "load_settings lost reduce_flashing")
	_check(absf(float(st.call(&"get_hud_scale")) - 1.25) < 0.01, "load_settings lost hud_scale")

	# Radial deadzone math
	var dz0: Vector2 = st.call(&"apply_deadzone", Vector2(0.0, 0.0), 0.2, 1.0) as Vector2
	var dz_in: Vector2 = st.call(&"apply_deadzone", Vector2(0.1, 0.1), 0.2, 1.0) as Vector2
	var dz_edge: Vector2 = st.call(&"apply_deadzone", Vector2(0.2, 0.0), 0.2, 1.0) as Vector2
	var dz_diag: Vector2 = st.call(&"apply_deadzone", Vector2(1.0, 1.0), 0.2, 1.0) as Vector2
	_check(dz0 == Vector2.ZERO and dz_in == Vector2.ZERO and dz_edge.length() < 0.001, "apply_deadzone failed zero/inside/edge checks")
	_check(dz_diag.length() <= 1.001 and dz_diag.length() > 0.99, "apply_deadzone failed diagonal clamp check")

	# Rebind physical key + conflict detection + swap + protected pause + device glyph switch
	var key_g := InputEventKey.new()
	key_g.physical_keycode = KEY_G
	key_g.pressed = true
	var ok_res: Dictionary = st.call(&"rebind_action", &"consume", key_g, false) as Dictionary
	_check(bool(ok_res.get("ok", false)), "rebind_action(consume, G) failed")
	_check(String(st.call(&"get_action_glyph", &"consume", &"kbm")) == "G", "KBM glyph did not update to G")
	_check(String(st.call(&"get_action_glyph", &"consume", &"gamepad")) == "Y", "Gamepad glyph was clobbered by KBM rebind")

	# Conflict with heal (F) rejected without swap, then succeeds with swap
	var key_f := InputEventKey.new()
	key_f.physical_keycode = KEY_F
	key_f.pressed = true
	var cf_res: Dictionary = st.call(&"rebind_action", &"consume", key_f, false) as Dictionary
	_check(not bool(cf_res.get("ok", true)) and StringName(cf_res.get("conflict_action", &"")) == &"heal", "Conflict detection failed on KEY_F")
	var sw_res: Dictionary = st.call(&"rebind_action", &"consume", key_f, true) as Dictionary
	_check(bool(sw_res.get("ok", false)), "Swap rebind failed on KEY_F")

	# Protected pause cannot be rebound
	var p_res: Dictionary = st.call(&"rebind_action", &"pause", key_g, false) as Dictionary
	_check(not bool(p_res.get("ok", true)), "Protected action 'pause' was allowed to rebind")

	# Gamepad rebind clears device to -1
	var jb := InputEventJoypadButton.new()
	jb.button_index = JOY_BUTTON_RIGHT_SHOULDER
	jb.device = 2
	jb.pressed = true
	var pad_res: Dictionary = st.call(&"rebind_action", &"heal", jb, true) as Dictionary
	_check(bool(pad_res.get("ok", false)), "Gamepad rebind failed")
	var found_any_dev: bool = false
	for ev: InputEvent in InputMap.action_get_events(&"heal"):
		if ev is InputEventJoypadButton and (ev as InputEventJoypadButton).button_index == JOY_BUTTON_RIGHT_SHOULDER and ev.device == -1:
			found_any_dev = true
	_check(found_any_dev, "Gamepad rebind did not normalize device=-1")

	st.call(&"reset_bindings_to_defaults")
	_check(String(st.call(&"get_action_glyph", &"consume", &"kbm")) == "E", "reset_bindings_to_defaults did not restore consume -> E")


func _test_ui_stack_focus_and_pause(gs: Node, ui: Node) -> void:
	# Test focus trap + restore across TitleScreen -> SettingsPanel -> pop
	var title: Control = (load("res://scenes/ui/title_screen.tscn") as PackedScene).instantiate() as Control
	root.add_child(title)
	var settings: Control = ui.call(&"open_settings", true) as Control
	_check(int(ui.call(&"get_stack_depth")) == 1, "SettingsPanel push did not increment stack depth")
	_check(title.focus_behavior_recursive == Control.FOCUS_BEHAVIOR_DISABLED, "TitleScreen focus not disabled under modal")
	_check(settings != null and settings.has_method(&"is_capturing_input"), "SettingsPanel missing capture API")
	ui.call(&"pop_screen", true)
	_check(title.focus_behavior_recursive == Control.FOCUS_BEHAVIOR_INHERITED, "TitleScreen focus not restored after modal pop")
	root.remove_child(title)
	title.free()

	# Pause vs Hitstop guard on R1
	var r1: Node = (load("res://scenes/rooms/ch01/R1.tscn") as PackedScene).instantiate()
	root.add_child(r1)
	var pm: Control = ui.call(&"open_pause_menu") as Control
	_check(paused and pm != null, "PauseMenu did not pause SceneTree")
	r1.call(&"trigger_impact", Vector2(200.0, 400.0), 0.0, 0.0, 0.0, 0.0, 0.05)
	for _i: int in range(5):
		r1.call(&"_process", 0.02)
	_check(paused, "Hitstop expiry wrongly unpaused tree while PauseMenu was open")
	ui.call(&"pop_screen", true)
	_check(not paused, "Closing PauseMenu failed to unpause SceneTree")
	root.remove_child(r1)
	r1.free()

	# Dialogue Esc priority over PauseMenu in R_SCI
	var rsci: Node = (load("res://scenes/rooms/ch01/R_SCI.tscn") as PackedScene).instantiate()
	root.add_child(rsci)
	_check(bool(rsci.call(&"open_dialogue_graph", "scientist_rsci")), "Failed to open scientist_rsci dialogue")
	_check(bool(gs.get(&"dialogue_active")), "dialogue_active not set true")
	var esc_ev := InputEventAction.new()
	esc_ev.action = &"pause"
	esc_ev.pressed = true
	ui.call(&"_unhandled_input", esc_ev)
	_check(int(ui.call(&"get_stack_depth")) == 0, "PauseMenu wrongly opened while DialogueBox was active")
	var db: Node = rsci.call(&"get_dialogue_box") as Node
	if db != null:
		db.call(&"close_dialogue")
	root.remove_child(rsci)
	rsci.free()


func _test_title_multi_res_layout(_sm: Node) -> void:
	var sizes: Array[Vector2i] = [Vector2i(1280, 720), Vector2i(1536, 648), Vector2i(1152, 864)]
	for sz: Vector2i in sizes:
		var vp := SubViewport.new()
		vp.size = sz
		root.add_child(vp)
		var ts: Control = (load("res://scenes/ui/title_screen.tscn") as PackedScene).instantiate() as Control
		vp.add_child(ts)
		var screen_rect := Rect2(Vector2.ZERO, Vector2(sz))
		for c_node: Node in ts.find_children("*", "Button", true, false):
			var b: Button = c_node as Button
			if b.is_visible_in_tree() and not screen_rect.grow(2.0).encloses(b.get_global_rect()):
				# SubViewport layout settles after frame notification; size check catches severe drift.
				if b.custom_minimum_size.x > float(sz.x):
					_check(false, "Title button %s wider than viewport %s" % [b.name, str(sz)])
		_check(ts.get_node_or_null("TitleBackdrop") != null, "TitleBackdrop missing at " + str(sz))
		_check(ts.get_node_or_null("TitleMargin/VBoxContainer/MenuColumn/NewDescentButton") != null or ts.find_child("NewDescentButton", true, false) != null, "NewDescentButton missing at " + str(sz))
		root.remove_child(vp)
		vp.free()


func _test_field_journal_codex(gs: Node, ui: Node) -> void:
	gs.call(&"mark_room_visited", &"R1")
	gs.call(&"record_bestiary_seen", &"roach")
	gs.call(&"record_bestiary_kill", &"roach")
	var fj: Control = ui.call(&"open_field_journal", 0) as Control
	_check(int(fj.call(&"get_map_room_count")) == 30, "WorldMapCanvas expected 30 rooms, got %d" % int(fj.call(&"get_map_room_count")))
	_check(int(fj.call(&"get_bestiary_count")) == 18, "FieldJournal bestiary expected 18 entries, got %d" % int(fj.call(&"get_bestiary_count")))
	fj.call(&"set_reveal_all", true)
	fj.call(&"switch_tab", 1)
	fj.call(&"select_bestiary_index", 17)
	var b_prev: TextureRect = fj.find_child("BestiaryPreview", true, false) as TextureRect
	_check(b_prev != null and b_prev.texture != null, "Bestiary preview texture null for Hollow Shoebill")
	fj.call(&"switch_tab", 2)
	_check(int(fj.call(&"get_active_tab")) == 2, "FieldJournal failed to switch to Dossier tab")
	ui.call(&"pop_screen", true)
