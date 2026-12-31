extends Node
## Deterministic AI playtest harness autoload (res://playtest/playtest_harness.gd).
## Inactive unless launched with --playtest=<input_file>.
## await is permitted in res://playtest/.

signal _post_physics_tick

const DEFAULT_SEED: int = 1337
const DEFAULT_SAVE_DIR: String = "user://playtest_saves/"
const DEFAULT_SHOT_DIR: String = "res://playtest/out/"
const GRID_W: int = 30
const GRID_H: int = 15
const GRID_CELL_PX: float = 32.0
const NEARBY_ENEMY_RADIUS: float = 640.0
const SHOT_W: int = 640
const SHOT_H: int = 360

var _active: bool = false
var _input_file: String = ""
var _start_room: String = "R1"
var _start_spawn: String = "start"
var _start_light: float = -1.0
var _start_xdim: int = -1
var _start_hearts: int = -1
var _start_pebbles: int = -1
var _start_form: StringName = &""
var _start_abilities: Array[StringName] = []
var _start_flags: Array[StringName] = []
var _corpses_guard: int = -1
var _corpses_scientist: int = -1
var _corpses_creature: int = -1
var _seed_val: int = DEFAULT_SEED
var _save_dir: String = DEFAULT_SAVE_DIR
var _shot_dir: String = DEFAULT_SHOT_DIR

var _frame: int = 0
var _held_actions: Dictionary[StringName, bool] = {}
var _last_room_id: StringName = &""
var _last_scene_ref: Node = null
var _watched_player: Node = null
var _last_death_count: int = 0
var _ending_reported: bool = false
var _shot_seq: int = 0


func _ready() -> void:
	_parse_args()
	if not _active:
		set_process(false)
		set_physics_process(false)
		set_process_input(false)
		set_process_unhandled_input(false)
		return

	process_mode = Node.PROCESS_MODE_ALWAYS
	process_physics_priority = 1000
	Input.use_accumulated_input = false
	RenderingServer.render_loop_enabled = false
	seed(_seed_val)
	_isolate_saves_and_settings()
	_run.call_deferred()


func _physics_process(_delta: float) -> void:
	if _active:
		_post_physics_tick.emit()


func _parse_args() -> void:
	var all_args: PackedStringArray = PackedStringArray()
	all_args.append_array(OS.get_cmdline_args())
	all_args.append_array(OS.get_cmdline_user_args())
	for raw: String in all_args:
		if raw.begins_with("--playtest="):
			_input_file = raw.substr("--playtest=".length()).strip_edges()
			if not _input_file.is_empty():
				_active = true
		elif raw.begins_with("--room="):
			_start_room = raw.substr("--room=".length()).strip_edges()
		elif raw.begins_with("--spawn="):
			_start_spawn = raw.substr("--spawn=".length()).strip_edges()
		elif raw.begins_with("--light="):
			var v: String = raw.substr("--light=".length()).strip_edges()
			if v.is_valid_float():
				_start_light = float(v)
		elif raw.begins_with("--xdim="):
			var v: String = raw.substr("--xdim=".length()).strip_edges().to_lower()
			if v == "1" or v == "true":
				_start_xdim = 1
			elif v == "0" or v == "false":
				_start_xdim = 0
		elif raw.begins_with("--hearts="):
			var v: String = raw.substr("--hearts=".length()).strip_edges()
			if v.is_valid_int():
				_start_hearts = int(v)
		elif raw.begins_with("--pebbles="):
			var v: String = raw.substr("--pebbles=".length()).strip_edges()
			if v.is_valid_int():
				_start_pebbles = int(v)
		elif raw.begins_with("--form="):
			_start_form = StringName(raw.substr("--form=".length()).strip_edges().to_lower())
		elif raw.begins_with("--abilities="):
			_start_abilities.clear()
			for item: String in raw.substr("--abilities=".length()).split(",", false):
				var k: String = item.strip_edges().to_lower()
				if not k.is_empty():
					_start_abilities.append(StringName(k))
		elif raw.begins_with("--corpses="):
			_parse_corpses_arg(raw.substr("--corpses=".length()))
		elif raw.begins_with("--flags="):
			_start_flags.clear()
			for item: String in raw.substr("--flags=".length()).split(",", false):
				var f: String = item.strip_edges()
				if not f.is_empty():
					_start_flags.append(StringName(f))
		elif raw.begins_with("--seed="):
			var v: String = raw.substr("--seed=".length()).strip_edges()
			if v.is_valid_int():
				_seed_val = int(v)
		elif raw.begins_with("--save-dir="):
			var d: String = raw.substr("--save-dir=".length()).strip_edges()
			if not d.is_empty():
				_save_dir = d if d.ends_with("/") else (d + "/")
		elif raw.begins_with("--shot-dir="):
			var d: String = raw.substr("--shot-dir=".length()).strip_edges()
			if not d.is_empty():
				_shot_dir = d if d.ends_with("/") else (d + "/")


func _parse_corpses_arg(spec: String) -> void:
	for entry: String in spec.split(",", false):
		var s: String = entry.strip_edges()
		var sep: int = s.find("=")
		if sep < 0:
			sep = s.find(":")
		if sep <= 0:
			continue
		var k: String = s.substr(0, sep).strip_edges().to_lower()
		var val_s: String = s.substr(sep + 1).strip_edges()
		if not val_s.is_valid_int():
			continue
		var n: int = maxi(0, int(val_s))
		match k:
			"guard", "g", "warden":
				_corpses_guard = n
			"scientist", "sci", "s", "vat":
				_corpses_scientist = n
			"creature", "c":
				_corpses_creature = n


func _isolate_saves_and_settings() -> void:
	var abs_save: String = ProjectSettings.globalize_path(_save_dir)
	DirAccess.make_dir_recursive_absolute(abs_save)
	var da: DirAccess = DirAccess.open(abs_save)
	if da != null:
		for fname: String in da.get_files():
			if fname.ends_with(".json") or fname.ends_with(".bak") or fname.ends_with(".tmp") or fname.ends_with(".cfg"):
				da.remove(fname)

	var sm: Node = get_node_or_null("/root/SaveManager")
	if sm != null:
		if sm.has_method(&"set_save_dir_override"):
			sm.call(&"set_save_dir_override", _save_dir)
		sm.set(&"deterministic_clock", true)

	var st: Node = get_node_or_null("/root/SettingsManager")
	if st != null:
		if st.has_method(&"set_settings_path_override"):
			st.call(&"set_settings_path_override", _save_dir + "settings.cfg")
		InputMap.load_from_project_settings()
		st.set(&"_shake_strength", 1.0)
		st.set(&"_reduce_flashing", false)
		st.set(&"_fullscreen", false)
		st.set(&"_vsync", false)
		st.set(&"_hud_scale", 1.0)
		var end_arr: Variant = st.get(&"_endings_unlocked")
		if end_arr is Array:
			(end_arr as Array).clear()
		var bind_dict: Variant = st.get(&"_binding_overrides")
		if bind_dict is Dictionary:
			(bind_dict as Dictionary).clear()
		if st.has_method(&"set_vsync"):
			st.call(&"set_vsync", false)


func _resolve_room_path(room_arg: String) -> String:
	if room_arg.begins_with("res://"):
		return room_arg
	var clean: String = room_arg.trim_suffix(".tscn")
	return "res://scenes/rooms/ch01/%s.tscn" % clean


func _load_script_lines() -> PackedStringArray:
	var candidates: Array[String] = [_input_file]
	if not _input_file.is_absolute_path() and not _input_file.begins_with("res://"):
		candidates.append("res://" + _input_file)
	for path: String in candidates:
		if FileAccess.file_exists(path):
			return FileAccess.get_file_as_string(path).split("\n")
	return PackedStringArray()


func _apply_initial_game_state(room_path: String) -> void:
	var gs: Node = get_node_or_null("/root/GameState")
	if gs == null:
		return
	var ui: Node = get_node_or_null("/root/UIManager")
	if ui != null and ui.has_method(&"clear_stack"):
		ui.call(&"clear_stack", false)

	get_tree().paused = false
	gs.set(&"_fade_phase", 0)
	gs.set(&"_fade_timer", 0.0)
	gs.set(&"_pending_scene", "")
	gs.set(&"_suppress_milestone_autosave", true)

	var want_xdim: bool = (_start_xdim == 1) or (_start_xdim < 0 and _start_light >= 0.0 and _start_light <= 0.001)
	gs.set(&"hearts", clampi(_start_hearts, 1, int(gs.get(&"max_hearts"))) if _start_hearts >= 0 else int(gs.get(&"max_hearts")))
	if want_xdim:
		gs.set(&"sanity", 0.0)
		if gs.has_method(&"set_x_dim_active"):
			gs.call(&"set_x_dim_active", true)
	else:
		gs.set(&"sanity", clampf(_start_light, 0.0, float(gs.get(&"max_sanity"))) if _start_light >= 0.0 else 80.0)
		if gs.has_method(&"set_x_dim_active"):
			gs.call(&"set_x_dim_active", false)
	if _start_pebbles >= 0:
		gs.set(&"pebbles", _start_pebbles)
		if _start_pebbles > 0:
			gs.set(&"pebble_box_collected", true)
	if not _start_form.is_empty():
		gs.set(&"last_consumed_form", _start_form)

	var unlocked: Array[StringName] = []
	var selected: StringName = &""
	if _corpses_guard >= 0:
		gs.set(&"consumed_guard_count", _corpses_guard)
		if _corpses_guard >= 3 and not unlocked.has(&"static_pulse"):
			unlocked.append(&"static_pulse")
	if _corpses_scientist >= 0:
		gs.set(&"consumed_scientist_count", _corpses_scientist)
		if _corpses_scientist >= 3 and not unlocked.has(&"volatile_rupture"):
			unlocked.append(&"volatile_rupture")
	if _corpses_creature >= 0:
		gs.set(&"consumed_creature_count", _corpses_creature)

	for ab: StringName in _start_abilities:
		match ab:
			&"static_pulse", &"volatile_rupture":
				if not unlocked.has(ab):
					unlocked.append(ab)
				if selected.is_empty():
					selected = ab
			&"poison_shard", &"unlocked_poison_shard":
				gs.call(&"set_flag", &"unlocked_poison_shard", true)
			&"greed_siphon", &"unlocked_greed_siphon":
				gs.call(&"set_flag", &"unlocked_greed_siphon", true)
			&"roach", &"bat", &"mole", &"rat":
				gs.set(&"last_consumed_form", ab)
			_:
				_log("WARN unknown_ability=%s" % String(ab))

	if selected.is_empty() and not unlocked.is_empty():
		selected = unlocked[0]
	gs.set(&"unlocked_abilities", unlocked)
	gs.set(&"selected_ability", selected)

	for fl: StringName in _start_flags:
		gs.call(&"set_flag", fl, true)

	gs.set(&"checkpoint_room", room_path)
	gs.set(&"checkpoint_spawn", _start_spawn)
	gs.set(&"next_spawn", StringName(_start_spawn))
	gs.set(&"_suppress_milestone_autosave", false)


func _run() -> void:
	var lines: PackedStringArray = _load_script_lines()
	if lines.is_empty():
		_log("ERR input_file_missing=%s" % _input_file)
		get_tree().quit(2)
		return

	var room_path: String = _resolve_room_path(_start_room)
	if not ResourceLoader.exists(room_path):
		_log("ERR room_not_found=%s" % room_path)
		get_tree().quit(2)
		return

	_apply_initial_game_state(room_path)
	var ad: Node = get_node_or_null("/root/AudioDirector")
	if ad != null:
		var ad_rng: Variant = ad.get(&"_rng")
		if ad_rng is RandomNumberGenerator:
			(ad_rng as RandomNumberGenerator).seed = 441007
	seed(_seed_val)

	var err: Error = get_tree().change_scene_to_file(room_path)
	if err != OK:
		_log("ERR scene_load_failed=%s code=%d" % [room_path, err])
		get_tree().quit(2)
		return

	var wait_guard: int = 0
	while wait_guard < 30:
		await get_tree().process_frame
		wait_guard += 1
		var cs: Node = get_tree().current_scene
		if cs != null and cs.scene_file_path == room_path:
			break

	# Sync Light/Hearts onto player in case room setup modified anything, then lock watchers.
	var gs: Node = get_node_or_null("/root/GameState")
	var player: Node = _get_player()
	var want_xdim_post: bool = (_start_xdim == 1) or (_start_xdim < 0 and _start_light >= 0.0 and _start_light <= 0.001)
	if player != null and gs != null:
		if want_xdim_post:
			if player.has_method(&"set_sanity"):
				player.call(&"set_sanity", 0.0)
			if gs.has_method(&"set_x_dim_active"):
				gs.call(&"set_x_dim_active", true)
		elif _start_light >= 0.0 and player.has_method(&"set_sanity"):
			player.call(&"set_sanity", float(gs.get(&"sanity")))
		if _start_hearts >= 0 and player.has_method(&"set_hearts"):
			player.call(&"set_hearts", int(gs.get(&"hearts")))

	_last_scene_ref = get_tree().current_scene
	_last_room_id = _get_room_id()
	_last_death_count = int(gs.get(&"death_count")) if gs != null else 0
	_bind_player_watcher()
	seed(_seed_val)

	var ppos: Vector2 = _get_player_pos()
	var xdim_suffix: String = " xdim=1" if (gs != null and bool(gs.get(&"x_dim_active"))) else ""
	_log("START R=%s pos=(%d,%d) L=%.1f H=%d/%d crp=g%d,s%d,c%d ab=%s fm=%s seed=%d%s" % [
		String(_last_room_id),
		int(roundf(ppos.x)), int(roundf(ppos.y)),
		_get_light(),
		_get_hearts(), _get_max_hearts(),
		int(gs.get(&"consumed_guard_count")) if gs != null else 0,
		int(gs.get(&"consumed_scientist_count")) if gs != null else 0,
		int(gs.get(&"consumed_creature_count")) if gs != null else 0,
		_format_abilities(),
		_format_form(),
		_seed_val,
		xdim_suffix,
	])

	for raw_line: String in lines:
		var line: String = raw_line.strip_edges()
		if line.is_empty() or line.begins_with("#"):
			continue
		var parts: PackedStringArray = line.split(" ", false)
		var cmd: String = parts[0].to_lower()
		if cmd == "snap":
			_print_snap()
		elif cmd == "shot":
			var label: String = parts[1] if parts.size() >= 2 else ("shot_%d" % _frame)
			_take_shot(label)
		elif cmd.is_valid_int():
			var frames: int = int(cmd)
			var action_spec: String = parts[1] if parts.size() >= 2 else "none"
			await _step_frames(frames, action_spec)
		else:
			_log("WARN unknown_cmd=%s" % line)

	_release_all_actions()
	var end_id: String = String(gs.get(&"ending_reached")) if gs != null else ""
	_log("DONE F=%d R=%s deaths=%d ending=%s" % [
		_frame,
		String(_get_room_id()),
		int(gs.get(&"death_count")) if gs != null else 0,
		end_id if not end_id.is_empty() else "-",
	])
	get_tree().quit(0)


func _step_frames(count: int, action_spec: String) -> void:
	var target: Dictionary[StringName, bool] = {}
	var spec_low: String = action_spec.strip_edges().to_lower()
	if spec_low != "none" and spec_low != "-" and not spec_low.is_empty():
		for tok: String in action_spec.split(",", false):
			var act := StringName(tok.strip_edges())
			if act.is_empty():
				continue
			if not InputMap.has_action(act):
				_log("WARN unknown_action=%s" % String(act))
				continue
			target[act] = true

	if count <= 0:
		_apply_actions(target)
		return

	for i: int in range(count):
		await get_tree().physics_frame
		if i == 0:
			_apply_actions(target)
		await _post_physics_tick
		_frame += 1
		_poll_events()


func _apply_actions(target: Dictionary[StringName, bool]) -> void:
	var to_release: Array[StringName] = []
	for held: StringName in _held_actions.keys():
		if not target.has(held):
			to_release.append(held)
	for act: StringName in to_release:
		_held_actions.erase(act)
		_inject_action(act, false)

	for act: StringName in target.keys():
		if not _held_actions.has(act):
			_held_actions[act] = true
			_inject_action(act, true)


func _release_all_actions() -> void:
	var keys: Array[StringName] = []
	for act: StringName in _held_actions.keys():
		keys.append(act)
	_held_actions.clear()
	for act: StringName in keys:
		_inject_action(act, false)


func _inject_action(action: StringName, pressed: bool) -> void:
	var ev := InputEventAction.new()
	ev.action = action
	ev.pressed = pressed
	ev.strength = 1.0 if pressed else 0.0
	Input.parse_input_event(ev)


func _bind_player_watcher() -> void:
	var p: Node = _get_player()
	if p == _watched_player:
		return
	if _watched_player != null and is_instance_valid(_watched_player):
		if _watched_player.has_signal(&"died") and _watched_player.is_connected(&"died", _on_player_died):
			_watched_player.disconnect(&"died", _on_player_died)
	_watched_player = p
	if _watched_player != null and _watched_player.has_signal(&"died"):
		if not _watched_player.is_connected(&"died", _on_player_died):
			_watched_player.connect(&"died", _on_player_died)


func _on_player_died() -> void:
	var gs: Node = get_node_or_null("/root/GameState")
	var gs_deaths: int = int(gs.get(&"death_count")) if gs != null else 0
	var deaths: int = maxi(gs_deaths, _last_death_count + 1)
	_last_death_count = deaths
	var pos: Vector2 = _get_player_pos()
	_log("EVENT death F=%d R=%s pos=(%d,%d) deaths=%d" % [
		_frame, String(_get_room_id()), int(roundf(pos.x)), int(roundf(pos.y)), deaths
	])


func _poll_events() -> void:
	var cs: Node = get_tree().current_scene
	var rid: StringName = _get_room_id()
	if cs != _last_scene_ref:
		var prev: StringName = _last_room_id
		_last_scene_ref = cs
		_last_room_id = rid
		_bind_player_watcher()
		var pos: Vector2 = _get_player_pos()
		_log("EVENT room F=%d from=%s to=%s pos=(%d,%d)" % [
			_frame, String(prev), String(rid), int(roundf(pos.x)), int(roundf(pos.y))
		])
	elif _watched_player == null or not is_instance_valid(_watched_player):
		_bind_player_watcher()

	var gs: Node = get_node_or_null("/root/GameState")
	if gs != null:
		var cur_deaths: int = int(gs.get(&"death_count"))
		if cur_deaths > _last_death_count:
			_last_death_count = cur_deaths
			var pos: Vector2 = _get_player_pos()
			_log("EVENT death F=%d R=%s pos=(%d,%d) deaths=%d" % [
				_frame, String(rid), int(roundf(pos.x)), int(roundf(pos.y)), cur_deaths
			])

		if not _ending_reported:
			var eid: StringName = StringName(String(gs.get(&"ending_reached")))
			var done_ch: bool = bool(gs.get(&"chapter01_complete"))
			var fctrl: Node = _find_funeral_controller()
			var revealed: bool = fctrl != null and fctrl.has_method(&"is_reveal_triggered") and bool(fctrl.call(&"is_reveal_triggered"))
			if not eid.is_empty() or done_ch or revealed:
				_ending_reported = true
				if eid.is_empty() and fctrl != null and fctrl.has_method(&"get_ending_id"):
					eid = StringName(String(fctrl.call(&"get_ending_id")))
				var etitle: String = String(fctrl.call(&"get_ending_title")) if (fctrl != null and fctrl.has_method(&"get_ending_title")) else ""
				_log("EVENT ending F=%d id=%s R=%s title=\"%s\"" % [
					_frame, String(eid), String(rid), etitle
				])


func _print_snap() -> void:
	var gs: Node = get_node_or_null("/root/GameState")
	var player: CharacterBody2D = _get_player() as CharacterBody2D
	var ppos: Vector2 = player.global_position if player != null else Vector2.ZERO
	var on_flr: int = 1 if (player != null and player.is_on_floor()) else 0
	var enemies_str: String = _collect_nearby_enemies(ppos)
	var txt_str: String = _collect_screen_text()

	var xdim_snap: String = " xdim=1" if (gs != null and bool(gs.get(&"x_dim_active"))) else ""
	_log("F=%d R=%s pos=(%d,%d) flr=%d L=%.1f/%d H=%d/%d crp=g%d,s%d,c%d ab=%s fm=%s en=[%s] txt=\"%s\"%s" % [
		_frame,
		String(_get_room_id()),
		int(roundf(ppos.x)), int(roundf(ppos.y)),
		on_flr,
		_get_light(), int(roundf(_get_max_light())),
		_get_hearts(), _get_max_hearts(),
		int(gs.get(&"consumed_guard_count")) if gs != null else 0,
		int(gs.get(&"consumed_scientist_count")) if gs != null else 0,
		int(gs.get(&"consumed_creature_count")) if gs != null else 0,
		_format_abilities(),
		_format_form(),
		enemies_str,
		txt_str,
		xdim_snap,
	])
	_print_ascii_map(ppos)


func _print_ascii_map(ppos: Vector2) -> void:
	var cs: Node = get_tree().current_scene
	var space: PhysicsDirectSpaceState2D = null
	if cs is Node2D:
		space = (cs as Node2D).get_world_2d().direct_space_state
	elif get_viewport() != null and get_viewport().find_world_2d() != null:
		space = get_viewport().find_world_2d().direct_space_state

	var cx: int = GRID_W / 2
	var cy: int = GRID_H / 2
	var center_world: Vector2 = ppos + Vector2(0.0, -16.0)

	var grid: Array[PackedStringArray] = []
	grid.resize(GRID_H)
	var q := PhysicsPointQueryParameters2D.new()
	q.collide_with_bodies = true
	q.collide_with_areas = true
	q.collision_mask = 0xFFFFFFFF

	for row: int in range(GRID_H):
		var line_cells := PackedStringArray()
		line_cells.resize(GRID_W)
		for col: int in range(GRID_W):
			var ch: String = "."
			if space != null:
				q.position = center_world + Vector2(float(col - cx) * GRID_CELL_PX, float(row - cy) * GRID_CELL_PX)
				var hits: Array[Dictionary] = space.intersect_point(q, 8)
				ch = _classify_hits(hits)
			line_cells[col] = ch
		grid[row] = line_cells

	# Overlay dynamic entities on their nearest cell so thin actors never hide between 32px samples.
	if cs != null:
		for child: Node in cs.get_children():
			if not (child is Node2D):
				continue
			var n2d: Node2D = child as Node2D
			var marker: String = _classify_node(n2d)
			if marker == "." or marker == "#" or marker == "@":
				continue
			var rel: Vector2 = (n2d.global_position - center_world) / GRID_CELL_PX
			var gx: int = cx + int(roundf(rel.x))
			var gy: int = cy + int(roundf(rel.y))
			if gx >= 0 and gx < GRID_W and gy >= 0 and gy < GRID_H:
				if grid[gy][gx] == "." or grid[gy][gx] == "#":
					grid[gy][gx] = marker

	grid[cy][cx] = "@"
	for row: int in range(GRID_H):
		_log("|" + "".join(grid[row]) + "|")


func _classify_hits(hits: Array[Dictionary]) -> String:
	var best: String = "."
	var best_pri: int = 0
	for h: Dictionary in hits:
		var col_obj: Object = h.get("collider") as Object
		if col_obj == null or not (col_obj is Node):
			continue
		var ch: String = _classify_node(col_obj as Node)
		var pri: int = _marker_priority(ch)
		if pri > best_pri:
			best_pri = pri
			best = ch
	return best


func _classify_node(node: Node) -> String:
	if node == null or not is_instance_valid(node):
		return "."
	if node is PlayerFSM:
		return "@"
	if _is_enemy_node(node):
		if _is_node_dead(node):
			return "x" if _is_node_corpse(node) else "."
		return "E"
	if node is DoorTrigger:
		return "D" if bool(node.call(&"_is_unlocked")) else "L"
	var scr: Script = node.get_script() as Script
	var gname: StringName = scr.get_global_name() if scr != null else &""
	match gname:
		&"KillZone", &"PoisonZone", &"BiomeHazard":
			return "!"
		&"NpcDialogue":
			return "N"
		&"RestCheckpoint":
			return "C"
		&"XDimensionPortal":
			return "O"
		&"GearSwitch":
			return "G"
		&"PebbleSupplyBox":
			return "B"
		&"SanityPickup":
			return "+"
		&"HiddenCache":
			return "?"
	if node is StaticBody2D or node is TileMapLayer:
		return "#"
	var parent: Node = node.get_parent()
	if parent != null and parent != get_tree().current_scene:
		if parent is DoorTrigger:
			return "L" if not bool(parent.call(&"_is_unlocked")) else "D"
		if _is_enemy_node(parent):
			if _is_node_dead(parent):
				return "x" if _is_node_corpse(parent) else "."
			return "E"
	return "."


func _marker_priority(ch: String) -> int:
	match ch:
		"E": return 7
		"x": return 6
		"D", "L": return 5
		"N", "C", "G", "B", "+", "?": return 4
		"!": return 3
		"#": return 2
		"@": return 1
		_: return 0


func _collect_nearby_enemies(ppos: Vector2) -> String:
	var cs: Node = get_tree().current_scene
	if cs == null:
		return ""
	var items: Array[Dictionary] = []
	for child: Node in cs.get_children():
		if not (child is Node2D) or not _is_enemy_node(child):
			continue
		var dead: bool = _is_node_dead(child)
		var corpse: bool = _is_node_corpse(child)
		if dead and not corpse:
			continue
		var n2d: Node2D = child as Node2D
		var d: float = ppos.distance_to(n2d.global_position)
		if d > NEARBY_ENEMY_RADIUS:
			continue
		var delta: Vector2 = n2d.global_position - ppos
		var hp_val: Variant = child.get(&"health")
		var status: String = "CORPSE" if corpse else (str(int(roundf(float(hp_val)))) if hp_val != null else "?")
		items.append({
			"dist": d,
			"name": String(child.name),
			"text": "%s(%s,%+d,%+d)" % [String(child.name), status, int(roundf(delta.x)), int(roundf(delta.y))],
		})
	items.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		var da: float = float(a["dist"])
		var db: float = float(b["dist"])
		if not is_equal_approx(da, db):
			return da < db
		return String(a["name"]) < String(b["name"])
	)
	var out: PackedStringArray = PackedStringArray()
	for idx: int in range(mini(items.size(), 6)):
		out.append(String(items[idx]["text"]))
	return ",".join(out)


func _collect_screen_text() -> String:
	var cs: Node = get_tree().current_scene
	if cs == null:
		return ""
	var parts: PackedStringArray = PackedStringArray()
	var seen: Dictionary[String, bool] = {}

	var dbox: Node = cs.get_node_or_null("DialogueBox")
	if dbox != null and dbox.has_method(&"is_open") and bool(dbox.call(&"is_open")):
		var sp: String = String(dbox.call(&"get_speaker_text")).strip_edges()
		var body: String = String(dbox.call(&"get_body_text")).strip_edges()
		var line: String = ("%s: %s" % [sp, body]) if not sp.is_empty() else body
		if not line.is_empty() and not seen.has(line):
			seen[line] = true
			parts.append(line)

	var hud_layer: Node = cs.get_node_or_null("RoomHudLayer")
	if hud_layer != null:
		for lname: String in ["ToastLabel", "BossTitleLabel", "SorrowWhisperLabel"]:
			var lbl: Label = hud_layer.get_node_or_null(lname) as Label
			if lbl != null and lbl.visible and lbl.modulate.a > 0.05:
				var t: String = lbl.text.strip_edges()
				if not t.is_empty() and not seen.has(t):
					seen[t] = true
					parts.append(t)
		var bbar: Control = hud_layer.get_node_or_null("BossHealthBar") as Control
		if bbar != null and bbar.visible:
			var bname: Label = bbar.get_node_or_null("BossBarName") as Label
			if bname != null and not bname.text.strip_edges().is_empty():
				var bt: String = "BOSS:" + bname.text.strip_edges()
				if not seen.has(bt):
					seen[bt] = true
					parts.append(bt)
		var phud: Node = hud_layer.get_node_or_null("PlayerHUD")
		if phud != null:
			var clbl: Label = phud.get_node_or_null("ConsumeLabel") as Label
			if clbl != null and clbl.visible and not clbl.text.strip_edges().is_empty():
				var ct: String = clbl.text.strip_edges()
				if not seen.has(ct):
					seen[ct] = true
					parts.append(ct)

	for child: Node in cs.get_children():
		if child is NpcDialogue:
			var npc_lbl: Label = child.get(&"label") as Label
			if npc_lbl != null and npc_lbl.visible and not npc_lbl.text.strip_edges().is_empty():
				var nt: String = npc_lbl.text.strip_edges()
				if not seen.has(nt):
					seen[nt] = true
					parts.append(nt)
			var hlbl: Label = child.get_node_or_null("InteractHint") as Label
			if hlbl != null and hlbl.visible and not hlbl.text.strip_edges().is_empty():
				var ht: String = hlbl.text.strip_edges()
				if not seen.has(ht):
					seen[ht] = true
					parts.append(ht)
		elif child is DoorTrigger:
			var llbl: Label = child.get_node_or_null("LockedLabel") as Label
			if llbl != null and llbl.visible and not llbl.text.strip_edges().is_empty():
				var lt: String = llbl.text.strip_edges()
				if not seen.has(lt):
					seen[lt] = true
					parts.append(lt)

	var fctrl: Node = _find_funeral_controller()
	if fctrl != null and fctrl.has_method(&"is_end_card_visible") and bool(fctrl.call(&"is_end_card_visible")):
		var et: String = String(fctrl.call(&"get_ending_title")).strip_edges()
		if not et.is_empty() and not seen.has(et):
			seen[et] = true
			parts.append(et)

	var joined: String = " | ".join(parts).replace("\n", " ").replace("\"", "'")
	if joined.length() > 140:
		joined = joined.substr(0, 137) + "..."
	return joined


func _take_shot(raw_name: String) -> void:
	_shot_seq += 1
	var clean: String = raw_name.strip_edges().trim_suffix(".png")
	var safe := ""
	for i: int in range(clean.length()):
		var ch: String = clean.substr(i, 1)
		if (ch >= "a" and ch <= "z") or (ch >= "A" and ch <= "Z") or (ch >= "0" and ch <= "9") or ch == "_" or ch == "-":
			safe += ch
		else:
			safe += "_"
	if safe.is_empty():
		safe = "shot_%d" % _shot_seq

	var abs_dir: String = ProjectSettings.globalize_path(_shot_dir)
	DirAccess.make_dir_recursive_absolute(abs_dir)
	var out_abs: String = abs_dir.path_join(safe + ".png")
	var out_rel: String = _shot_dir.trim_prefix("res://") + safe + ".png"

	if DisplayServer.get_name() == "headless":
		_log("SHOT_SKIP headless %s F=%d" % [out_rel, _frame])
		return

	RenderingServer.render_loop_enabled = true
	RenderingServer.force_draw(true, 0.0)
	RenderingServer.force_draw(true, 0.0)
	var tex: ViewportTexture = get_viewport().get_texture()
	var img: Image = tex.get_image() if tex != null else null
	RenderingServer.render_loop_enabled = false

	if img == null or img.is_empty():
		_log("SHOT_ERR empty_image %s F=%d" % [out_rel, _frame])
		return

	if img.get_width() != SHOT_W or img.get_height() != SHOT_H:
		img.resize(SHOT_W, SHOT_H, Image.INTERPOLATE_BILINEAR)
	var save_err: Error = img.save_png(out_abs)
	if save_err != OK:
		_log("SHOT_ERR save=%d %s F=%d" % [save_err, out_rel, _frame])
		return
	_log("SHOT %s (%dx%d) F=%d" % [out_rel, img.get_width(), img.get_height(), _frame])


func _is_enemy_node(node: Node) -> bool:
	if node == null or node is PlayerFSM:
		return false
	var scr: Script = node.get_script() as Script
	if scr != null and scr.resource_path.begins_with("res://scripts/enemies/"):
		return true
	return node.is_in_group(&"consumable_corpse") or node.is_in_group(&"phantom_hunter") or node.is_in_group(&"rat_prey") or node.is_in_group(&"rat_apex")


func _is_node_dead(node: Node) -> bool:
	if node.has_method(&"is_dead"):
		return bool(node.call(&"is_dead"))
	var hp: Variant = node.get(&"health")
	if hp != null and float(hp) <= 0.0:
		return true
	return false


func _is_node_corpse(node: Node) -> bool:
	if node.has_method(&"is_corpse"):
		return bool(node.call(&"is_corpse"))
	return node.is_in_group(&"consumable_corpse")


func _get_player() -> Node:
	var cs: Node = get_tree().current_scene
	if cs == null:
		return null
	return cs.get_node_or_null("Player")


func _get_player_pos() -> Vector2:
	var p: Node2D = _get_player() as Node2D
	return p.global_position if p != null else Vector2.ZERO


func _get_room_id() -> StringName:
	var cs: Node = get_tree().current_scene
	if cs != null:
		var r: Variant = cs.get(&"room_id")
		if r is StringName and not (r as StringName).is_empty():
			return r as StringName
		if not cs.scene_file_path.is_empty():
			return StringName(cs.scene_file_path.get_file().get_basename())
	var gs: Node = get_node_or_null("/root/GameState")
	if gs != null:
		return StringName(String(gs.get(&"current_room_id")))
	return &"?"


func _get_light() -> float:
	var p: Node = _get_player()
	if p != null:
		var s: Variant = p.get(&"sanity")
		if s != null:
			return float(s)
	var gs: Node = get_node_or_null("/root/GameState")
	return float(gs.get(&"sanity")) if gs != null else 0.0


func _get_max_light() -> float:
	var gs: Node = get_node_or_null("/root/GameState")
	return float(gs.get(&"max_sanity")) if gs != null else 100.0


func _get_hearts() -> int:
	var p: Node = _get_player()
	if p != null:
		var h: Variant = p.get(&"hearts")
		if h != null:
			return int(h)
	var gs: Node = get_node_or_null("/root/GameState")
	return int(gs.get(&"hearts")) if gs != null else 0


func _get_max_hearts() -> int:
	var gs: Node = get_node_or_null("/root/GameState")
	return int(gs.get(&"max_hearts")) if gs != null else 5


func _format_abilities() -> String:
	var gs: Node = get_node_or_null("/root/GameState")
	if gs == null:
		return "-"
	var unlocked: Variant = gs.get(&"unlocked_abilities")
	var sel: StringName = StringName(String(gs.get(&"selected_ability")))
	var out: PackedStringArray = PackedStringArray()
	if unlocked is Array:
		for item: Variant in (unlocked as Array):
			var ab := StringName(String(item))
			out.append(String(ab) + ("*" if ab == sel else ""))
	if bool(gs.get(&"unlocked_poison_shard")):
		out.append("poison_shard")
	if bool(gs.get(&"unlocked_greed_siphon")):
		out.append("greed_siphon")
	return ",".join(out) if not out.is_empty() else "-"


func _format_form() -> String:
	var p: Node = _get_player()
	if p != null and p.has_method(&"is_transformed") and bool(p.call(&"is_transformed")):
		if p.has_method(&"get_active_form"):
			return String(p.call(&"get_active_form")) + "!"
	var gs: Node = get_node_or_null("/root/GameState")
	if gs != null:
		var stored: String = String(gs.get(&"last_consumed_form"))
		if not stored.is_empty():
			return stored
	return "-"


func _find_funeral_controller() -> Node:
	var cs: Node = get_tree().current_scene
	if cs == null:
		return null
	for child: Node in cs.get_children():
		var scr: Script = child.get_script() as Script
		if scr != null and scr.get_global_name() == &"P13FuneralController":
			return child
	return null


func _log(msg: String) -> void:
	print("[PT] " + msg)
