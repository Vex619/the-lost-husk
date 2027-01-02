extends SceneTree
## Deterministic 4K60 live-playthrough clip recorder for The Lost Husk Trailer v2.
## Reads tools/trailer_v2/director_blueprint.json directly, executes mastery-level
## input choreography, enforces hud_mode per shot, and emits exact frame-indexed
## telemetry JSON for Phase 3 audio lock.
## Strict GDScript 2.0 static typing, zero coroutines (zero await).

const BLUEPRINT_PATH: String = "res://tools/trailer_v2/director_blueprint.json"
const SAVE_DIR_OVERRIDE: String = "user://trailer_v2_tmp/"
const VIEW_SIZE: Vector2 = Vector2(1280.0, 720.0)
const COL_ABYSS: Color = Color("#040305")
const DEFAULT_TELEMETRY_DIR: String = "/var/tmp/tlh_trailer_v2/telemetry"

var _clip_name: String = ""
var _telemetry_path: String = ""
var _blueprint: Dictionary = {}
var _shot: Dictionary = {}
var _warmup_frames: int = 12
var _keep_frames: int = 120
var _hud_mode: String = "hidden"
var _shot_index: int = 1

var _frame: int = 0
var _initialized: bool = false
var _scene_configured: bool = false
var _held: Dictionary[StringName, bool] = {}

var _overlay_root: CanvasLayer = null
var _overlay_fade: ColorRect = null

var _player_ref: Node2D = null
var _portal_ref: Node2D = null
var _choir_ref: Node2D = null
var _shoebill_ref: Node2D = null

# Telemetry fields
var _parry_frames: Array[int] = []
var _parry_events: Array[Dictionary] = []
var _hitstop_frames: Array[int] = []
var _xdim_flip_frame: Variant = null
var _xdim_exit_frame: Variant = null
var _portal_spawn_frame: Variant = null
var _portal_frame: Variant = null
var _wing_sever_frame: Variant = null
var _player_deaths: int = 0
var _min_hearts: int = 5
var _start_light: float = 0.0
var _end_light: float = 0.0
var _start_pos: Vector2 = Vector2.ZERO
var _end_pos: Vector2 = Vector2.ZERO
var _idle_streak: int = 0
var _max_idle_streak: int = 0
var _clipped_offscreen_frames: int = 0
var _hero_frames: Array[int] = []
var _custom_flags_triggered: Dictionary[String, bool] = {}


func _init() -> void:
	_parse_args()
	if _clip_name.is_empty():
		push_error("Missing required --clip=<shot_id> argument")
		quit(2)
		return
	if not _load_blueprint_shot():
		quit(2)
		return
	if _telemetry_path.is_empty():
		_telemetry_path = "%s/%s.json" % [DEFAULT_TELEMETRY_DIR, _clip_name]
	seed(77702 + _shot_index * 31)


func _parse_args() -> void:
	var args := PackedStringArray()
	args.append_array(OS.get_cmdline_args())
	args.append_array(OS.get_cmdline_user_args())
	for raw: String in args:
		if raw.begins_with("--clip="):
			_clip_name = raw.substr("--clip=".length()).strip_edges()
		elif raw.begins_with("--telemetry="):
			_telemetry_path = raw.substr("--telemetry=".length()).strip_edges()


func _load_blueprint_shot() -> bool:
	if not FileAccess.file_exists(BLUEPRINT_PATH):
		push_error("Blueprint not found: %s" % BLUEPRINT_PATH)
		return false
	var raw: String = FileAccess.get_file_as_string(BLUEPRINT_PATH)
	var parsed: Variant = JSON.parse_string(raw)
	if not (parsed is Dictionary):
		push_error("Failed to parse JSON blueprint: %s" % BLUEPRINT_PATH)
		return false
	_blueprint = parsed as Dictionary
	_warmup_frames = int(_blueprint.get("warmup_frames", 12))
	var shots_var: Variant = _blueprint.get("shots", [])
	if not (shots_var is Array):
		push_error("Blueprint missing shots array")
		return false
	for item: Variant in shots_var as Array:
		if not (item is Dictionary):
			continue
		var d: Dictionary = item as Dictionary
		if String(d.get("id", "")) == _clip_name:
			if String(d.get("kind", "")) != "room":
				push_error("Clip %s is kind=%s, expected room" % [_clip_name, String(d.get("kind", ""))])
				return false
			_shot = d
			_keep_frames = int(d.get("keep_frames", 120))
			_hud_mode = String(d.get("hud_mode", "hidden"))
			_shot_index = int(d.get("index", 1))
			return true
	push_error("Clip not found in blueprint: %s" % _clip_name)
	return false


func _isolate_environment() -> void:
	auto_accept_quit = false
	quit_on_go_back = false
	root.content_scale_mode = Window.CONTENT_SCALE_MODE_CANVAS_ITEMS
	root.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_KEEP
	root.content_scale_size = Vector2i(1280, 720)
	Input.use_accumulated_input = false

	var sm: Node = root.get_node_or_null("SaveManager")
	if sm != null:
		if sm.has_method(&"set_save_dir_override"):
			sm.call(&"set_save_dir_override", SAVE_DIR_OVERRIDE)
		sm.set(&"deterministic_clock", true)
		sm.set(&"allow_headless_autosave", false)

	var st: Node = root.get_node_or_null("SettingsManager")
	if st != null:
		if st.has_method(&"set_settings_path_override"):
			st.call(&"set_settings_path_override", SAVE_DIR_OVERRIDE + "settings.cfg")
		InputMap.load_from_project_settings()
		st.set(&"_shake_strength", 1.0)
		st.set(&"_reduce_flashing", false)
		st.set(&"_vsync", false)
		st.set(&"_hud_scale", 1.0)
	# Strip all physical key/mouse/joypad bindings so accidental desktop input
	# during Vulkan --write-movie capture can never contaminate deterministic choreography.
	# Synthetic InputEventAction events still match actions by name.
	for act_name: StringName in InputMap.get_actions():
		InputMap.action_erase_events(act_name)


func _setup_overlay() -> void:
	_overlay_root = CanvasLayer.new()
	_overlay_root.layer = 12
	root.add_child(_overlay_root)

	_overlay_fade = ColorRect.new()
	_overlay_fade.position = Vector2.ZERO
	_overlay_fade.size = VIEW_SIZE
	_overlay_fade.color = Color(COL_ABYSS.r, COL_ABYSS.g, COL_ABYSS.b, 0.0)
	_overlay_fade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_overlay_root.add_child(_overlay_fade)


func _setup_game_state() -> void:
	var gs: Node = root.get_node_or_null("GameState")
	if gs == null:
		push_error("GameState autoload missing")
		quit(2)
		return
	var ui: Node = root.get_node_or_null("UIManager")
	if ui != null and ui.has_method(&"clear_stack"):
		ui.call(&"clear_stack", false)
	paused = false
	gs.set(&"_fade_phase", 0)
	gs.set(&"_fade_timer", 0.0)
	gs.set(&"_pending_scene", "")
	gs.set(&"_suppress_milestone_autosave", true)
	gs.set(&"cinematics_suppressed", true)
	gs.set(&"force_replay_cinematics", false)
	gs.set(&"x_dim_boss_dead", false)
	gs.set(&"x_dim_portal_open", false)
	gs.set(&"death_count", 0)
	gs.set(&"consumed_guard_count", 0)
	gs.set(&"consumed_scientist_count", 0)
	gs.set(&"consumed_creature_count", 0)
	gs.set(&"visited_rooms", {"R1": true, "P1": true, "P2": true})

	var gstate: Dictionary = _shot.get("game_state", {}) as Dictionary
	var hearts: int = int(gstate.get("hearts", 5))
	var light: float = float(gstate.get("light", 80.0))
	var xdim_cfg: int = int(gstate.get("xdim", 0))
	var pebbles: int = int(gstate.get("pebbles", 0))
	var form_str: String = String(gstate.get("form", ""))

	gs.set(&"hearts", hearts)
	gs.set(&"max_hearts", 5)
	gs.set(&"max_sanity", 100.0)
	gs.set(&"pebbles", pebbles)
	gs.set(&"pebble_box_collected", pebbles > 0)
	_min_hearts = hearts

	# CRITICAL X-Dim initialization: shot_17 starts light=1.5, xdim=false so the live
	# XDimensionDirector reaching-hands collapse plays authentically at kept_f == 18.
	if xdim_cfg == 1 and light <= 0.001:
		gs.set(&"sanity", 0.0)
		if gs.has_method(&"set_x_dim_active"):
			gs.call(&"set_x_dim_active", true)
	else:
		gs.set(&"sanity", light)
		if gs.has_method(&"set_x_dim_active"):
			gs.call(&"set_x_dim_active", false)

	var unlocked: Array[StringName] = []
	var selected: StringName = &""
	var abilities_var: Variant = gstate.get("abilities", [])
	if abilities_var is Array:
		for ab_var: Variant in abilities_var as Array:
			var ab_name := StringName(String(ab_var))
			if ab_name.is_empty():
				continue
			if not unlocked.has(ab_name):
				unlocked.append(ab_name)
			if ab_name == &"static_pulse":
				gs.set(&"consumed_guard_count", 3)
			elif ab_name == &"volatile_rupture":
				gs.set(&"consumed_scientist_count", 3)
	if _clip_name == "shot_23_boss_ratking_rupture" and unlocked.has(&"volatile_rupture"):
		selected = &"volatile_rupture"
	elif not unlocked.is_empty():
		selected = unlocked[0]
	gs.set(&"unlocked_abilities", unlocked)
	gs.set(&"selected_ability", selected)

	if not form_str.is_empty():
		gs.set(&"last_consumed_form", StringName(form_str))
	else:
		gs.set(&"last_consumed_form", &"")

	var flags_var: Variant = gstate.get("flags", [])
	if flags_var is Array:
		for fl_var: Variant in flags_var as Array:
			var fl_str: String = String(fl_var).strip_edges()
			if not fl_str.is_empty():
				gs.call(&"set_flag", StringName(fl_str), true)

	var room_scene_rel: String = String(_shot.get("room_scene", "scenes/rooms/ch01/R1.tscn"))
	var room_path: String = room_scene_rel if room_scene_rel.begins_with("res://") else ("res://" + room_scene_rel)
	var spawn_name: String = String(_shot.get("spawn", "start"))
	gs.set(&"checkpoint_room", room_path)
	gs.set(&"checkpoint_spawn", spawn_name)
	gs.set(&"next_spawn", StringName(spawn_name))

	var ad: Node = root.get_node_or_null("AudioDirector")
	if ad != null:
		var ad_rng: Variant = ad.get(&"_rng")
		if ad_rng is RandomNumberGenerator:
			(ad_rng as RandomNumberGenerator).seed = 441007

	change_scene_to_file(room_path)


func _configure_loaded_room() -> void:
	var cs: Node = current_scene
	if cs == null:
		return
	cs.set(&"_room_moment_checked", true)
	var gstate: Dictionary = _shot.get("game_state", {}) as Dictionary
	var init_light: float = float(gstate.get("light", 80.0))
	var init_xdim: int = int(gstate.get("xdim", 0))
	var init_hearts: int = int(gstate.get("hearts", 5))

	var player: Node2D = cs.get_node_or_null("Player") as Node2D
	_player_ref = player
	if player != null:
		var pos_var: Variant = _shot.get("pos", null)
		if pos_var is Array and (pos_var as Array).size() >= 2:
			var arr: Array = pos_var as Array
			player.global_position = Vector2(float(arr[0]), float(arr[1]))
			player.reset_physics_interpolation()
		if init_xdim == 1 and init_light <= 0.001:
			if player.has_method(&"set_sanity"):
				player.call(&"set_sanity", 0.0)
			var gs: Node = root.get_node_or_null("GameState")
			if gs != null and gs.has_method(&"set_x_dim_active"):
				gs.call(&"set_x_dim_active", true)
		else:
			if player.has_method(&"set_sanity"):
				player.call(&"set_sanity", init_light)
		if player.has_method(&"set_hearts"):
			player.call(&"set_hearts", init_hearts)
		if player.has_method(&"set_last_safe_position"):
			player.call(&"set_last_safe_position", player.global_position)
		_start_pos = player.global_position
		_start_light = float(player.get(&"sanity")) if player.get(&"sanity") != null else init_light

		var cam: Camera2D = player.get_node_or_null("Camera2D") as Camera2D
		if cam != null:
			match _clip_name:
				"shot_01_cold_wake":
					cam.zoom = Vector2(0.86, 0.86)
				"shot_02_lantern_boundary":
					cam.zoom = Vector2(0.95, 0.95)
				"shot_03_passive_choir_preview":
					cam.zoom = Vector2(0.92, 0.92)
				"shot_17_zero_light_collapse":
					cam.zoom = Vector2(0.96, 0.96)
				"shot_19_null_hound_pebble_decoy":
					cam.zoom = Vector2(1.06, 1.06)
				"shot_28_dread_coda_grief_lantern":
					cam.zoom = Vector2(0.96, 0.96)
			cam.reset_smoothing()

	# Per-shot deterministic scene framing adjustments (zero mutation to scene files on disk).
	match _clip_name:
		"shot_01_cold_wake":
			if player != null:
				player.global_position = Vector2(420.0, 719.0)
				player.reset_physics_interpolation()
				player.set(&"move_speed", 245.0)
				_start_pos = player.global_position
			_suppress_room_distortion(cs)
		"shot_02_lantern_boundary":
			_suppress_room_distortion(cs)
			var r1_out: Node2D = cs.get_node_or_null("Roach1") as Node2D
			if r1_out != null:
				r1_out.global_position = Vector2(1200.0, 719.0)
			var m0_out: Node2D = cs.get_node_or_null("Mole0") as Node2D
			if m0_out != null:
				m0_out.global_position = Vector2(1100.0, 719.0)
			var se: Node2D = cs.get_node_or_null("SeamEater0") as Node2D
			if se != null:
				se.global_position = Vector2(2230.0, 719.0)
		"shot_03_passive_choir_preview":
			_suppress_room_distortion(cs)
			var ch_prev_cfg: Node2D = cs.get_node_or_null("SegmentChoirPreview") as Node2D
			if ch_prev_cfg != null:
				ch_prev_cfg.global_position = Vector2(1050.0, 460.0)
				ch_prev_cfg.set(&"_home_pos", Vector2(1050.0, 460.0))
		"shot_05_corpse_consume_hook":
			var r0: Node = cs.get_node_or_null("Roach0")
			if r0 != null:
				r0.set(&"health", 35.0)
				r0.set(&"knockback_resistance", 1.0)
				if r0 is Node2D:
					(r0 as Node2D).global_position = Vector2(900.0, 719.0)
		"shot_06_roach_360_crawl":
			if player != null and player.has_method(&"set_facing_direction"):
				player.call(&"set_facing_direction", 1.0)
		"shot_09_mole_seam_burst":
			var m1_p11: Node2D = cs.get_node_or_null("Mole1") as Node2D
			if m1_p11 != null:
				m1_p11.global_position = Vector2(1420.0, 719.0)
		"shot_10_rat_predator_sprint":
			_suppress_room_distortion(cs)
			var sb_p14: Node2D = cs.get_node_or_null("SpikeBuster0") as Node2D
			if sb_p14 != null:
				sb_p14.global_position = Vector2(220.0, 559.0)
			var r0_p14: Node2D = cs.get_node_or_null("Rat0") as Node2D
			if r0_p14 != null:
				r0_p14.global_position = Vector2(260.0, 559.0)
			var apx_p14: Node2D = cs.get_node_or_null("ApexRat0") as Node2D
			if apx_p14 != null:
				apx_p14.global_position = Vector2(1100.0, 559.0)
			var r1_p14: Node2D = cs.get_node_or_null("Rat1") as Node2D
			if r1_p14 != null:
				r1_p14.global_position = Vector2(960.0, 559.0)
		"shot_16_biome_blood_moon":
			_suppress_room_distortion(cs)
			if player != null and player.has_method(&"set_sanity"):
				player.call(&"set_sanity", 24.0)
				_start_light = 24.0
			for h_name: String in ["Stalker0", "Wraith0", "Wraith1"]:
				var hn: Node2D = cs.get_node_or_null(h_name) as Node2D
				if hn != null:
					if h_name == "Wraith0":
						hn.global_position = Vector2(980.0, 290.0)
					elif h_name == "Stalker0":
						hn.global_position = Vector2(1580.0, 719.0)
		"shot_19_null_hound_pebble_decoy":
			var nh: Node2D = cs.get_node_or_null("NullHound0") as Node2D
			if nh != null:
				nh.global_position = Vector2(1490.0, 719.0)
		"shot_20_wick_leech_spike_chain":
			var wl: Node2D = cs.get_node_or_null("WickLeech0") as Node2D
			if wl != null:
				wl.global_position = Vector2(1130.0, 460.0)
				wl.set(&"_home_pos", Vector2(1130.0, 460.0))
			var sb: Node2D = cs.get_node_or_null("SpikeBuster0") as Node2D
			if sb != null:
				sb.global_position = Vector2(820.0, 559.0)
				sb.set(&"health", 35.0)
				sb.set(&"death_fuse_sec", 0.85)
		"shot_21_unlit_choir_portal_escape":
			for add_name: String in ["Stalker0", "Wraith0", "Wraith1", "SegmentChoir0"]:
				var add_n: Node2D = cs.get_node_or_null(add_name) as Node2D
				if add_n != null:
					add_n.visible = false
					add_n.process_mode = Node.PROCESS_MODE_DISABLED
					add_n.global_position = Vector2(2800.0, 200.0)
			_choir_ref = cs.get_node_or_null("UnlitChoirBoss") as Node2D
			if _choir_ref != null:
				_choir_ref.global_position = Vector2(1120.0, 580.0)
				_choir_ref.set(&"_home_pos", Vector2(1120.0, 580.0))
				_choir_ref.set(&"health", 42.0)
				_choir_ref.set(&"portal_spawn_pos", Vector2(1300.0, 720.0))
				if _choir_ref.has_method(&"_expose_final_core"):
					_choir_ref.call(&"_expose_final_core")
		"shot_22_boss_matriarch_tide":
			_suppress_room_distortion(cs)
		"shot_23_boss_ratking_rupture":
			_suppress_room_distortion(cs)
		"shot_24_boss_choir_cyan_parry":
			for add_name2: String in ["Stalker0", "Wraith0", "Wraith1", "SegmentChoir0"]:
				var add_n2: Node2D = cs.get_node_or_null(add_name2) as Node2D
				if add_n2 != null:
					add_n2.visible = false
					add_n2.process_mode = Node.PROCESS_MODE_DISABLED
					add_n2.global_position = Vector2(2800.0, 200.0)
			_choir_ref = cs.get_node_or_null("UnlitChoirBoss") as Node2D
			if _choir_ref != null:
				_choir_ref.global_position = Vector2(1140.0, 620.0)
				_choir_ref.set(&"_home_pos", Vector2(1140.0, 620.0))
				_choir_ref.set(&"health", 240.0)
		"shot_25_shoebill_p1_parry":
			_shoebill_ref = cs.get_node_or_null("HollowShoebillBoss") as Node2D
		"shot_26_shoebill_sever_p2":
			_shoebill_ref = cs.get_node_or_null("HollowShoebillBoss") as Node2D
			# Seamless spatial continuity from shot_25_shoebill_p1_parry (f=239):
			# Subject 777 descends from aerial parry leap directly onto staggered Shoebill on the arena floor!
			if player != null:
				player.global_position = Vector2(936.0, 620.0)
				player.reset_physics_interpolation()
				_start_pos = player.global_position
			if _shoebill_ref != null:
				_shoebill_ref.global_position = Vector2(1110.0, 800.0)
				_shoebill_ref.reset_physics_interpolation()
				_shoebill_ref.set(&"_aggroed", true)
				_shoebill_ref.set(&"_facing", -1.0)
				if _shoebill_ref.has_method(&"_enter_stagger"):
					_shoebill_ref.call(&"_enter_stagger", 2.0)
		"shot_28_dread_coda_grief_lantern":
			var gl: Node2D = cs.get_node_or_null("GriefLantern0") as Node2D
			if gl != null:
				gl.global_position = Vector2(1380.0, 620.0)
				gl.set(&"_home_pos", Vector2(1380.0, 620.0))

	if _clip_name == "shot_12_biome_black_lake" and cs.has_method(&"_set_vignette_max_radius"):
		cs.call(&"_set_vignette_max_radius", 0.90)
	if (_clip_name == "shot_25_shoebill_p1_parry" or _clip_name == "shot_26_shoebill_sever_p2") and cs.has_method(&"_set_vignette_max_radius"):
		cs.call(&"_set_vignette_max_radius", 0.92)

	_hide_door_prompts(cs)
	_apply_hud_mode(cs)
	_connect_telemetry_signals(cs)
	_scene_configured = true


func _connect_telemetry_signals(cs: Node) -> void:
	var gs: Node = root.get_node_or_null("GameState")
	if gs != null:
		if gs.has_signal(&"combat_impact") and not gs.is_connected(&"combat_impact", _on_combat_impact):
			gs.connect(&"combat_impact", _on_combat_impact)
		if gs.has_signal(&"x_dim_state_changed") and not gs.is_connected(&"x_dim_state_changed", _on_x_dim_state_changed):
			gs.connect(&"x_dim_state_changed", _on_x_dim_state_changed)
	if _player_ref != null and _player_ref.has_signal(&"parry_deflected"):
		if not _player_ref.is_connected(&"parry_deflected", _on_parry_deflected):
			_player_ref.connect(&"parry_deflected", _on_parry_deflected)
	var choir: Node = cs.get_node_or_null("UnlitChoirBoss")
	if choir != null and choir.has_signal(&"portal_spawned"):
		if not choir.is_connected(&"portal_spawned", _on_portal_spawned):
			choir.connect(&"portal_spawned", _on_portal_spawned)
	var shoebill: Node = cs.get_node_or_null("HollowShoebillBoss")
	if shoebill != null and shoebill.has_signal(&"phase_two_entered"):
		if not shoebill.is_connected(&"phase_two_entered", _on_shoebill_phase_two):
			shoebill.connect(&"phase_two_entered", _on_shoebill_phase_two)


func _kept_f_now() -> int:
	return maxi(0, _frame - _warmup_frames)


func _on_parry_deflected(_origin: Vector2, _dir: Vector2, is_cyan: bool) -> void:
	var f: int = _kept_f_now()
	if not _parry_frames.has(f):
		_parry_frames.append(f)
	_parry_events.append({"f": f, "is_cyan": is_cyan})
	_add_hero_frame(f)


func _on_combat_impact(_world_pos: Vector2, _ring: float, _ab: float, _flash: float, _shake: float, hitstop_sec: float) -> void:
	var f: int = _kept_f_now()
	if hitstop_sec > 0.0:
		if not _hitstop_frames.has(f):
			_hitstop_frames.append(f)
		_add_hero_frame(f)


func _on_x_dim_state_changed(active: bool) -> void:
	var f: int = _frame - _warmup_frames
	if f < 0:
		return
	if active and _xdim_flip_frame == null:
		_xdim_flip_frame = f
		_add_hero_frame(f)
	elif not active and _xdim_exit_frame == null:
		_xdim_exit_frame = f
		_add_hero_frame(f)


func _on_portal_spawned(portal: Node2D) -> void:
	_portal_ref = portal
	var f: int = _kept_f_now()
	if _portal_spawn_frame == null:
		_portal_spawn_frame = f
		_add_hero_frame(f)
	if portal != null and portal.has_signal(&"portal_entered") and not portal.is_connected(&"portal_entered", _on_portal_entered):
		portal.connect(&"portal_entered", _on_portal_entered)


func _on_portal_entered() -> void:
	var f: int = _kept_f_now()
	if _portal_frame == null:
		_portal_frame = f
		_add_hero_frame(f)


func _on_shoebill_phase_two() -> void:
	var f: int = _kept_f_now()
	if _wing_sever_frame == null:
		_wing_sever_frame = f
		_add_hero_frame(f)


func _add_hero_frame(f: int) -> void:
	var clamped: int = clampi(f, 0, maxi(0, _keep_frames - 1))
	if not _hero_frames.has(clamped):
		_hero_frames.append(clamped)


func _apply_hud_mode(cs: Node) -> void:
	if cs == null:
		return
	var hud_layer: CanvasLayer = cs.get_node_or_null("RoomHudLayer") as CanvasLayer
	if hud_layer == null:
		return
	if _hud_mode == "diegetic_visible":
		hud_layer.visible = true
		var phud: CanvasItem = hud_layer.get_node_or_null("PlayerHUD") as CanvasItem
		if phud != null:
			phud.visible = true
			for hide_phud: String in ["ConsumeLabel", "AbilityLabel"]:
				var clbl: CanvasItem = phud.get_node_or_null(hide_phud) as CanvasItem
				if clbl != null:
					clbl.visible = false
		for hide_name: String in ["ToastLabel", "SorrowWhisperLabel", "BossTitleLabel", "BossHealthBar"]:
			var item: CanvasItem = hud_layer.get_node_or_null(hide_name) as CanvasItem
			if item != null:
				item.visible = false
	else:
		hud_layer.visible = false


func _suppress_room_distortion(cs: Node) -> void:
	if cs == null:
		return
	cs.set(&"_aberration_kick", 0.0)
	cs.set(&"_glitch_impulse", 0.0)
	cs.set(&"_glitch_cooldown", 99.0)
	cs.set(&"_dread_override", 0.0)
	cs.set(&"_dread_target", 0.0)
	var empty_rings: Array[Vector4] = []
	cs.set(&"_rings", empty_rings)
	var dv: ColorRect = cs.get_node_or_null("SanityOverlay/DarknessVignette") as ColorRect
	if dv != null and dv.material is ShaderMaterial:
		var mat: ShaderMaterial = dv.material as ShaderMaterial
		mat.set_shader_parameter(&"aberration", 0.001)
		mat.set_shader_parameter(&"glitch_impulse", 0.0)
		mat.set_shader_parameter(&"dread_override", 0.0)
		mat.set_shader_parameter(&"flash", 0.0)
		mat.set_shader_parameter(&"ring0", Vector4(0.5, 0.5, 0.0, 0.0))
		mat.set_shader_parameter(&"ring1", Vector4(0.5, 0.5, 0.0, 0.0))
		mat.set_shader_parameter(&"ring2", Vector4(0.5, 0.5, 0.0, 0.0))
		mat.set_shader_parameter(&"ring3", Vector4(0.5, 0.5, 0.0, 0.0))


func _hide_door_prompts(node: Node) -> void:
	if node == null:
		return
	if node.get(&"locked_message") != null:
		node.set(&"locked_message", "")
	if node is Label:
		var lbl: Label = node as Label
		if node.name == &"LockedLabel":
			lbl.visible = false
			lbl.text = ""
		elif node.name == &"InteractHint":
			lbl.visible = false
			lbl.text = ""
		elif _hud_mode == "hidden":
			var upper: String = lbl.text.to_upper()
			if "WRONG BELL" in upper or "WEEPING SHRINE" in upper or "HEARTS & LIGHT" in upper or "NEEDS SONAR" in upper or "TOO THICK" in upper:
				lbl.visible = false
				lbl.text = ""
	for ch: Node in node.get_children():
		_hide_door_prompts(ch)


func _hide_world_feedback_labels(cs: Node) -> void:
	if cs == null or _hud_mode != "hidden":
		return
	var hud_layer: Node = cs.get_node_or_null("RoomHudLayer")
	if hud_layer != null:
		var toast: CanvasItem = hud_layer.get_node_or_null("ToastLabel") as CanvasItem
		if toast != null:
			toast.visible = false
	_hide_door_prompts(cs)


func _start_trailer_moment(spec: Dictionary, duration_override: float = -1.0, return_override: float = -1.0) -> void:
	var cs: Node = current_scene
	if cs == null or spec.is_empty() or not cs.has_method(&"play_cinematic_moment"):
		return
	var patched: Dictionary = spec.duplicate(true)
	patched["force"] = true
	patched["letterbox_ratio"] = 0.0
	patched["skippable"] = false
	patched["kicker"] = ""
	patched["title"] = ""
	patched["audio_cue"] = &""
	if duration_override >= 0.0:
		patched["duration"] = duration_override
	if return_override >= 0.0:
		patched["return_duration"] = return_override
	cs.call(&"play_cinematic_moment", patched)


func _set_actions(actions: Array[StringName]) -> void:
	var wanted: Dictionary[StringName, bool] = {}
	for act: StringName in actions:
		wanted[act] = true
		if not bool(_held.get(act, false)):
			var ev := InputEventAction.new()
			ev.action = act
			ev.pressed = true
			ev.strength = 1.0
			Input.parse_input_event(ev)
			_held[act] = true
	var to_release: Array[StringName] = []
	for act: StringName in _held.keys():
		if bool(_held[act]) and not wanted.has(act):
			to_release.append(act)
	for act: StringName in to_release:
		var ev_r := InputEventAction.new()
		ev_r.action = act
		ev_r.pressed = false
		ev_r.strength = 0.0
		Input.parse_input_event(ev_r)
		_held.erase(act)


func _release_all_actions() -> void:
	_set_actions([])


func _trigger_room_lightning() -> void:
	var cs: Node = current_scene
	if cs == null:
		return
	var atmo: Node = cs.get_node_or_null("BunkerAtmosphere")
	if atmo != null and atmo.has_method(&"trigger_ambient_lightning_now"):
		atmo.call(&"trigger_ambient_lightning_now")


func _drive_room(kept_f: int) -> void:
	var cs: Node = current_scene
	var player: Node2D = _player_ref
	if kept_f < 0:
		# Keep shot_17 light pinned at 1.5 during warmup so collapse triggers cleanly on camera at f18.
		if _clip_name == "shot_17_zero_light_collapse" and player != null and player.has_method(&"set_sanity"):
			player.call(&"set_sanity", 1.5)
		_set_actions([])
		return

	var px: float = player.global_position.x if player != null else 0.0
	match _clip_name:
		"shot_01_cold_wake":
			if kept_f < 22:
				_set_actions([])
			elif kept_f >= 132 and kept_f < 150:
				_set_actions([&"move_right", &"jump"])
			elif kept_f >= 238 and kept_f < 260:
				_set_actions([&"move_right", &"jump"])
			else:
				_set_actions([&"move_right"])

		"shot_02_lantern_boundary":
			var se: Node2D = cs.get_node_or_null("SeamEater0") as Node2D if cs != null else null
			if player != null and player.has_method(&"set_sanity"):
				player.call(&"set_sanity", 54.0)
			if se != null:
				if kept_f >= 10 and kept_f < 140 and se.global_position.x > px + 128.0:
					se.global_position.x -= 1.20
				elif kept_f >= 140 and kept_f < 190:
					se.global_position.x += 0.65
				elif kept_f >= 190 and kept_f < 238 and se.global_position.x > px + 132.0:
					se.global_position.x -= 0.70
			if kept_f < 42:
				_set_actions([&"move_right"])
			elif kept_f < 60:
				_set_actions([])
			elif kept_f < 96:
				_set_actions([&"move_right"])
			elif kept_f < 114:
				_set_actions([])
			elif kept_f < 146:
				_set_actions([&"move_left"])
			elif kept_f < 164:
				_set_actions([])
			elif kept_f < 204:
				_set_actions([&"move_right"])
			elif kept_f < 222:
				_set_actions([])
			elif kept_f < 248:
				_set_actions([&"move_right", &"attack"])
			else:
				_set_actions([&"move_right"])

		"shot_03_passive_choir_preview":
			var ch_prev: Node2D = cs.get_node_or_null("SegmentChoirPreview") as Node2D if cs != null else null
			if ch_prev != null and float(ch_prev.get(&"health")) < 40.0:
				ch_prev.set(&"health", 60.0)
			if player != null and player.has_method(&"set_sanity"):
				player.call(&"set_sanity", 68.0)
			if kept_f == 48 and player != null and player.has_method(&"throw_pebble_dir"):
				var target_p := Vector2(1050.0, 460.0)
				if ch_prev != null:
					target_p = ch_prev.global_position
				var aim: Vector2 = (target_p - (player.global_position + Vector2(0.0, -34.0))).normalized()
				player.call(&"throw_pebble_dir", aim)
			if kept_f == 136 and player != null and player.has_method(&"throw_pebble_dir"):
				var target_p2 := Vector2(1050.0, 460.0)
				if ch_prev != null:
					target_p2 = ch_prev.global_position
				var aim2: Vector2 = (target_p2 - (player.global_position + Vector2(0.0, -34.0))).normalized()
				player.call(&"throw_pebble_dir", aim2)
			if kept_f < 26 and px < 795.0:
				_set_actions([&"move_right"])
			elif kept_f < 48:
				_set_actions([])
			elif kept_f < 72 and px > 750.0:
				_set_actions([&"move_left"])
			elif kept_f < 94:
				_set_actions([])
			elif kept_f < 118 and px < 800.0:
				_set_actions([&"move_right"])
			elif kept_f < 138:
				_set_actions([])
			elif kept_f < 162 and px > 758.0:
				_set_actions([&"move_left"])
			elif kept_f < 184:
				_set_actions([])
			elif kept_f < 208 and px < 805.0:
				_set_actions([&"move_right"])
			elif kept_f >= 214 and kept_f < 234:
				_set_actions([&"attack"])
			elif kept_f >= 250 and px < 825.0:
				_set_actions([&"move_right"])
			else:
				_set_actions([])

		"shot_05_corpse_consume_hook":
			if kept_f < 6:
				_set_actions([&"move_right"])
			elif kept_f < 20:
				_set_actions([&"move_right", &"attack"])
			elif kept_f < 40 and px < 890.0:
				_set_actions([&"move_right"])
			elif kept_f < 44:
				if player != null:
					player.set(&"velocity", Vector2.ZERO)
				_set_actions([])
			elif kept_f < 58:
				_set_actions([&"consume"])
			elif kept_f < 118:
				_set_actions([])
			elif kept_f < 136:
				_set_actions([&"shapeshift", &"move_right"])
			else:
				_set_actions([&"move_right"])

		"shot_06_roach_360_crawl":
			if kept_f < 6:
				_set_actions([&"shapeshift", &"move_right"])
			elif kept_f < 36:
				_set_actions([&"move_right"])
			elif kept_f < 88:
				_set_actions([&"move_up", &"move_right"])
			elif kept_f < 126:
				_set_actions([&"move_left", &"move_up"])
			else:
				_set_actions([&"move_up"])

		"shot_07_bat_sonar_cavern":
			if kept_f < 6:
				_set_actions([&"shapeshift", &"move_up"])
			elif kept_f < 36:
				_set_actions([&"move_up", &"move_left"])
			elif kept_f < 46:
				_set_actions([&"move_up", &"attack"])
			elif kept_f < 92:
				_set_actions([&"move_up", &"move_right"])
			elif kept_f < 102:
				_set_actions([&"move_up", &"attack"])
			elif kept_f < 126:
				_set_actions([&"move_up", &"move_left"])
			else:
				_set_actions([&"move_up", &"move_right"])

		"shot_09_mole_seam_burst":
			if kept_f < 6:
				_set_actions([&"shapeshift", &"move_right"])
			elif kept_f < 112:
				_set_actions([&"move_down", &"move_right"])
			else:
				_set_actions([&"move_up", &"move_right"])

		"shot_10_rat_predator_sprint":
			_suppress_room_distortion(cs)
			if kept_f < 6:
				_set_actions([&"shapeshift", &"move_right"])
			elif kept_f >= 12 and kept_f < 30:
				_set_actions([&"move_right", &"jump"])
			elif kept_f >= 52 and kept_f < 82:
				_set_actions([&"move_right", &"jump"])
			elif kept_f >= 104 and kept_f < 122:
				_set_actions([&"move_right", &"jump"])
			elif kept_f >= 122 and kept_f < 128:
				_set_actions([&"shapeshift", &"move_right"])
			else:
				_set_actions([&"move_right"])

		"shot_11_p10_cyan_parry_plate":
			var guard: Node = cs.get_node_or_null("GuardMiniBoss") if cs != null else null
			var want_parry: bool = false
			if guard != null:
				var st: int = int(guard.get(&"current_state"))
				var t_left: float = float(guard.get(&"_state_timer"))
				# State.TELEGRAPH == 2, State.BATON_STRIKE == 3
				if (st == 2 and t_left <= 0.14) or st == 3:
					if not _custom_flags_triggered.has("p10_parried"):
						want_parry = true
				if kept_f == 38 and st <= 1 and guard.has_method(&"transition_to"):
					guard.call(&"transition_to", 2)
			if not _parry_frames.is_empty():
				_custom_flags_triggered["p10_parried"] = true
			if want_parry:
				_set_actions([&"parry"])
			elif kept_f < 36:
				_set_actions([&"move_right"])
			elif kept_f >= 126 and kept_f < 144:
				_set_actions([&"move_right", &"attack"])
			elif kept_f >= 144:
				_set_actions([&"move_right"])
			else:
				_set_actions([])

		"shot_12_biome_black_lake":
			if kept_f == 30:
				_trigger_room_lightning()
			if kept_f < 14:
				_set_actions([&"move_right", &"attack"])
			elif kept_f >= 60 and kept_f < 82:
				_set_actions([&"move_right", &"jump"])
			elif kept_f >= 82 and kept_f < 96:
				_set_actions([&"move_right", &"attack"])
			else:
				_set_actions([&"move_right"])

		"shot_13_biome_rot_forest":
			if kept_f >= 22 and kept_f < 36:
				_set_actions([&"move_right", &"attack"])
			elif kept_f >= 60 and kept_f < 74:
				_set_actions([&"move_right", &"attack"])
			else:
				_set_actions([&"move_right"])

		"shot_14_biome_black_ice":
			if kept_f == 26:
				_trigger_room_lightning()
			if kept_f == 42 and cs != null:
				var ib: Node = cs.get_node_or_null("IceBridge0")
				if ib != null and ib.has_method(&"force_collapse"):
					ib.call(&"force_collapse")
			if kept_f >= 26 and kept_f < 40:
				_set_actions([&"move_right", &"attack"])
			elif kept_f < 52:
				_set_actions([&"move_right"])
			else:
				_set_actions([&"move_down", &"move_right"])

		"shot_15_p23_sonar_shaft":
			if kept_f < 12:
				_set_actions([&"move_down", &"move_right"])
			elif kept_f < 20:
				_set_actions([&"shapeshift", &"move_right"])
			elif kept_f >= 28 and kept_f < 40:
				_set_actions([&"attack", &"move_right"])
			elif kept_f < 72:
				_set_actions([&"move_right", &"move_down"])
			else:
				_set_actions([&"move_up", &"move_right"])

		"shot_16_biome_blood_moon":
			_suppress_room_distortion(cs)
			if kept_f == 44:
				_trigger_room_lightning()
			# Smooth dramatic lantern contraction 24 -> 6 under scarlet Blood-Moon (never hitting 0 early!)
			if player != null and player.has_method(&"set_sanity"):
				if kept_f < 84:
					player.call(&"set_sanity", 24.0)
				else:
					var u: float = clampf(float(kept_f - 84) / 65.0, 0.0, 1.0)
					player.call(&"set_sanity", lerpf(24.0, 6.0, u))
				if int(player.get(&"hearts")) < 5:
					player.call(&"set_hearts", 5)
			if kept_f < 22:
				_set_actions([&"move_right", &"jump"])
			elif kept_f >= 44 and kept_f < 60:
				_set_actions([&"move_right", &"attack"])
			elif kept_f < 96:
				_set_actions([&"move_right"])
			elif kept_f < 122:
				# High clean jump clearing floor spikes before turning back under eclipse beam
				_set_actions([&"move_left", &"jump"])
			else:
				_set_actions([&"move_left"])

		"shot_17_zero_light_collapse":
			if kept_f < 18 and player != null and player.has_method(&"set_sanity"):
				var u: float = clampf(float(kept_f) / 18.0, 0.0, 1.0)
				player.call(&"set_sanity", maxf(0.1, lerpf(1.5, 0.1, u)))
			elif kept_f == 18 and player != null and player.has_method(&"set_sanity"):
				player.call(&"set_sanity", 0.0)
			if kept_f < 18:
				_set_actions([&"move_right"])
			elif kept_f >= 186 and kept_f < 196:
				_set_actions([&"move_left"])
			else:
				_set_actions([])

		"shot_19_null_hound_pebble_decoy":
			if kept_f == 6 and player != null and player.has_method(&"throw_pebble_dir"):
				player.call(&"throw_pebble_dir", Vector2(-0.92, -0.28).normalized())
			if kept_f == 52 and player != null and player.has_method(&"throw_pebble_dir"):
				player.call(&"throw_pebble_dir", Vector2(0.88, -0.35).normalized())
			if kept_f < 26:
				_set_actions([&"move_right"])
			elif kept_f >= 56 and kept_f < 70:
				_set_actions([&"move_right", &"attack"])
			elif kept_f >= 84 and kept_f < 110:
				_set_actions([&"move_right", &"jump"])
			elif kept_f >= 122 and kept_f < 138:
				_set_actions([&"move_right", &"attack"])
			else:
				_set_actions([&"move_right"])

		"shot_20_wick_leech_spike_chain":
			if kept_f < 18:
				_set_actions([&"move_right", &"attack"])
			elif kept_f < 52:
				_set_actions([&"move_left"])
			elif kept_f >= 52 and kept_f < 68:
				_set_actions([&"move_left", &"attack"])
			elif kept_f >= 78 and kept_f < 104:
				_set_actions([&"move_right", &"jump"])
			elif kept_f >= 110 and kept_f < 126:
				_set_actions([&"move_right", &"attack"])
			elif kept_f >= 126 and kept_f < 182:
				if px > 1060.0:
					_set_actions([&"move_left"])
				else:
					_set_actions([])
			elif kept_f >= 182 and kept_f < 214:
				_set_actions([&"move_right", &"jump"])
			else:
				_set_actions([&"move_right"])

		"shot_21_unlit_choir_portal_escape":
			if kept_f == 6 and player != null and player.has_method(&"throw_pebble_dir"):
				player.call(&"throw_pebble_dir", Vector2(0.45, -0.89).normalized())
			if kept_f == 92 and _choir_ref != null and is_instance_valid(_choir_ref):
				var dead_v: Variant = _choir_ref.call(&"is_dead") if _choir_ref.has_method(&"is_dead") else true
				if not bool(dead_v) and _choir_ref.has_method(&"take_damage"):
					_choir_ref.call(&"take_damage", 999.0)
			if _portal_ref == null and cs != null:
				var pnode: Node2D = cs.get_node_or_null("XDimensionPortal") as Node2D
				if pnode != null:
					_on_portal_spawned(pnode)
			if kept_f >= 286 and _portal_ref != null and is_instance_valid(_portal_ref):
				var consumed: bool = bool(_portal_ref.call(&"is_consumed")) if _portal_ref.has_method(&"is_consumed") else false
				if not consumed:
					_portal_ref.call(&"enter_portal", player)
			if kept_f < 68:
				_set_actions([&"move_right"])
			elif kept_f < 96:
				_set_actions([&"move_right", &"jump", &"attack"])
			elif kept_f < 236:
				if px > 1080.0:
					_set_actions([&"move_left"])
				else:
					_set_actions([])
			elif kept_f < 280:
				_set_actions([&"move_right"])
			else:
				_set_actions([&"move_right", &"jump"])

		"shot_22_boss_matriarch_tide":
			var mb: Node = cs.get_node_or_null("SluiceMatriarchBoss") if cs != null else null
			if kept_f == 48 and mb != null and mb.has_method(&"_enter_state"):
				mb.call(&"_enter_state", 4) # TIDE_SLAM
			elif kept_f == 18 and mb != null and mb.has_method(&"_enter_state"):
				mb.call(&"_enter_state", 3) # CAUSTIC_VOLLEY
			if kept_f < 82:
				_set_actions([&"move_left"])
			elif kept_f < 108:
				_set_actions([&"move_left", &"jump"])
			elif kept_f >= 136 and kept_f < 152:
				_set_actions([&"move_left", &"attack"])
			elif kept_f >= 170 and kept_f < 194:
				_set_actions([&"move_right", &"jump"])
			elif kept_f >= 204 and kept_f < 220:
				_set_actions([&"move_left", &"attack"])
			else:
				_set_actions([&"move_left"])

		"shot_23_boss_ratking_rupture":
			var rk: Node = cs.get_node_or_null("RatKingBoss") if cs != null else null
			if kept_f == 20 and rk != null and rk.has_method(&"_enter_state"):
				rk.call(&"_enter_state", 3) # ROLL_CHARGE
			elif kept_f == 138 and rk != null and rk.has_method(&"_enter_state"):
				rk.call(&"_enter_state", 5) # BONE_ERUPTION
			if kept_f < 60:
				_set_actions([&"move_right"])
			elif kept_f < 76:
				_set_actions([&"ability_cast"])
			elif kept_f >= 124 and kept_f < 140:
				_set_actions([&"move_right", &"attack"])
			elif kept_f >= 180 and kept_f < 208:
				_set_actions([&"move_right", &"jump"])
			else:
				_set_actions([&"move_right"])

		"shot_24_boss_choir_cyan_parry":
			if kept_f == 6 and player != null and player.has_method(&"throw_pebble_dir"):
				player.call(&"throw_pebble_dir", Vector2(0.55, -0.83).normalized())
			if _choir_ref != null and is_instance_valid(_choir_ref) and kept_f >= 48 and kept_f <= 116 and _parry_frames.is_empty():
				_choir_ref.global_position = _choir_ref.global_position.move_toward(Vector2(px + 96.0, 628.0), 18.0)
			if kept_f == 64 and _choir_ref != null and is_instance_valid(_choir_ref) and _choir_ref.has_method(&"_start_cyan_crest_lash"):
				_choir_ref.call(&"_start_cyan_crest_lash")
			var want_parry_c: bool = false
			if _choir_ref != null and is_instance_valid(_choir_ref):
				var bst: int = int(_choir_ref.get(&"boss_state"))
				var bt: float = float(_choir_ref.get(&"_state_timer"))
				# CYAN_LASH_WINDUP == 3, CYAN_LASH_ACTIVE == 4
				if (bst == 3 and bt <= 0.14) or bst == 4:
					if _parry_frames.is_empty():
						want_parry_c = true
			if want_parry_c:
				_set_actions([&"parry"])
			elif kept_f < 48:
				_set_actions([&"move_right"])
			elif kept_f >= 146 and kept_f < 164:
				_set_actions([&"move_right", &"attack"])
			elif kept_f >= 164:
				_set_actions([&"move_right"])
			else:
				_set_actions([])

		"shot_25_shoebill_p1_parry":
			if kept_f == 12 and _shoebill_ref != null and _shoebill_ref.has_method(&"trigger_sonic_scream_now"):
				_shoebill_ref.call(&"trigger_sonic_scream_now")
			elif kept_f == 100 and _shoebill_ref != null and _shoebill_ref.has_method(&"trigger_wing_swing_now"):
				_shoebill_ref.call(&"trigger_wing_swing_now")
			var want_parry_s: bool = false
			if _shoebill_ref != null and is_instance_valid(_shoebill_ref):
				var sst: int = int(_shoebill_ref.get(&"current_state"))
				var st_t: float = float(_shoebill_ref.get(&"_state_timer"))
				# WING_WINDUP == 4, WING_SWING == 5
				if (sst == 4 and st_t <= 0.14) or sst == 5:
					if _parry_frames.is_empty():
						want_parry_s = true
			if want_parry_s:
				_set_actions([&"parry"])
			elif kept_f >= 32 and kept_f < 92:
				_set_actions([&"move_right"])
			elif kept_f >= 208:
				_set_actions([&"move_right", &"jump"])
			else:
				_set_actions([])

		"shot_26_shoebill_sever_p2":
			# Keep staggered Shoebill locked right on the arena floor until exact f=60 sever blow!
			if kept_f < 60 and _shoebill_ref != null and is_instance_valid(_shoebill_ref):
				_shoebill_ref.set(&"_state_timer", 1.5)
			if kept_f == 60 and _shoebill_ref != null and _shoebill_ref.has_method(&"take_damage"):
				var hp: float = float(_shoebill_ref.get(&"health"))
				_shoebill_ref.call(&"take_damage", maxf(hp + 5.0, 260.0))
				_start_trailer_moment(GrandMoments.shoebill_wing_sever(_shoebill_ref), 2.35, 0.40)
				if _wing_sever_frame == null:
					_wing_sever_frame = kept_f
					_add_hero_frame(kept_f)
			elif kept_f == 240 and _shoebill_ref != null and _shoebill_ref.has_method(&"trigger_rubble_throw_now"):
				_shoebill_ref.call(&"trigger_rubble_throw_now")
			# Active seamless choreography: land from shot_25 leap -> surge & sever right on Shoebill -> active P2 duel
			if kept_f < 18:
				_set_actions([&"move_right"])
			elif kept_f < 42:
				if px < 1015.0:
					_set_actions([&"move_right"])
				else:
					_set_actions([&"move_left"])
			elif kept_f < 60:
				_set_actions([&"move_right", &"jump", &"attack"])
			elif kept_f < 214:
				# Brief dramatic aftermath hold during GrandMoments wing-sever slow-mo camera zoom
				if kept_f >= 150 and kept_f < 176 and px > 910.0:
					_set_actions([&"move_left"])
				else:
					_set_actions([])
			elif kept_f < 248:
				_set_actions([&"move_right"])
			elif kept_f < 270:
				_set_actions([&"move_left", &"jump"])
			elif kept_f < 306:
				_set_actions([&"move_right"])
			elif kept_f < 322:
				_set_actions([&"move_right", &"attack"])
			elif kept_f < 338:
				_set_actions([&"move_left"])
			elif kept_f < 354:
				_set_actions([&"parry"])
			elif kept_f < 394:
				_set_actions([&"move_right"])
			elif kept_f < 406:
				_set_actions([&"move_right", &"attack"])
			elif kept_f < 454:
				_set_actions([&"move_left"])
			elif kept_f < 468:
				_set_actions([&"parry"])
			elif kept_f < 504:
				_set_actions([&"move_right"])
			elif kept_f < 518:
				_set_actions([&"move_right", &"attack"])
			else:
				_set_actions([&"move_right"])

		"shot_28_dread_coda_grief_lantern":
			if kept_f < 58:
				_set_actions([])
			elif kept_f < 78:
				_set_actions([&"move_right"])
			elif kept_f < 108:
				_set_actions([])
			elif kept_f < 128:
				_set_actions([&"move_right"])
			elif kept_f < 176:
				if px < 1300.0:
					_set_actions([&"move_right"])
				else:
					_set_actions([])
			else:
				_set_actions([])


func _update_overlay(kept_f: int) -> void:
	if _overlay_fade == null:
		return
	var fade_a: float = 0.0
	if _clip_name == "shot_01_cold_wake":
		if kept_f < 18:
			fade_a = pow(1.0 - clampf(float(maxi(kept_f, 0)) / 18.0, 0.0, 1.0), 2.0)
	elif _clip_name == "shot_28_dread_coda_grief_lantern":
		if kept_f >= 240:
			fade_a = 1.0
	_overlay_fade.color = Color(COL_ABYSS.r, COL_ABYSS.g, COL_ABYSS.b, fade_a)


func _sample_telemetry(kept_f: int) -> void:
	if kept_f < 0:
		return
	var gs: Node = root.get_node_or_null("GameState")
	if gs != null:
		_player_deaths = maxi(_player_deaths, int(gs.get(&"death_count")))
	if _player_ref != null and is_instance_valid(_player_ref):
		var h: int = int(_player_ref.get(&"hearts"))
		_min_hearts = mini(_min_hearts, h)
		_end_light = float(_player_ref.get(&"sanity"))
		_end_pos = _player_ref.global_position

		var vel_v: Variant = _player_ref.get(&"velocity")
		var speed: float = (vel_v as Vector2).length() if vel_v is Vector2 else 0.0
		if speed < 8.0 and _held.is_empty():
			_idle_streak += 1
			_max_idle_streak = maxi(_max_idle_streak, _idle_streak)
		else:
			_idle_streak = 0

		var xform: Transform2D = _player_ref.get_viewport().get_canvas_transform()
		var screen_pos: Vector2 = xform * _player_ref.global_position
		if screen_pos.x < 48.0 or screen_pos.x > 1232.0 or screen_pos.y < 48.0 or screen_pos.y > 700.0:
			_clipped_offscreen_frames += 1


func _write_telemetry() -> void:
	var dir_path: String = _telemetry_path.get_base_dir()
	DirAccess.make_dir_recursive_absolute(dir_path)
	var data: Dictionary = {
		"clip": _clip_name,
		"room": String(_shot.get("room", "")),
		"keep_frames": _keep_frames,
		"warmup_frames": _warmup_frames,
		"fps": 60,
		"hud_mode": _hud_mode,
		"parry_frames": _parry_frames,
		"parry_events": _parry_events,
		"hitstop_frames": _hitstop_frames,
		"xdim_flip_frame": _xdim_flip_frame,
		"xdim_exit_frame": _xdim_exit_frame,
		"portal_spawn_frame": _portal_spawn_frame,
		"portal_frame": _portal_frame,
		"wing_sever_frame": _wing_sever_frame,
		"player_deaths": _player_deaths,
		"min_hearts": _min_hearts,
		"start_light": _start_light,
		"end_light": _end_light,
		"start_pos": [_start_pos.x, _start_pos.y],
		"end_pos": [_end_pos.x, _end_pos.y],
		"max_idle_streak_frames": _max_idle_streak,
		"clipped_offscreen_frames": _clipped_offscreen_frames,
		"hero_frames": _hero_frames,
	}
	var f: FileAccess = FileAccess.open(_telemetry_path, FileAccess.WRITE)
	if f == null:
		push_error("Failed to write telemetry: %s" % _telemetry_path)
		return
	f.store_string(JSON.stringify(data, "  "))
	f.close()


func _notification(what: int) -> void:
	if what == Node.NOTIFICATION_WM_CLOSE_REQUEST:
		push_warning("TRAILER_V2_IGNORED_WM_CLOSE clip=%s frame=%d" % [_clip_name, _frame])


func _process(_delta: float) -> bool:
	_frame += 1
	if not _initialized:
		_initialized = true
		_isolate_environment()
		_setup_overlay()
		_setup_game_state()
		return false

	if not _scene_configured and current_scene != null:
		var rel: String = String(_shot.get("room_scene", ""))
		var expected_path: String = rel if rel.begins_with("res://") else ("res://" + rel)
		if current_scene.scene_file_path == expected_path:
			_configure_loaded_room()

	var kept_f: int = _frame - _warmup_frames
	_drive_room(kept_f)
	_apply_hud_mode(current_scene)
	_hide_world_feedback_labels(current_scene)
	_update_overlay(kept_f)
	_sample_telemetry(kept_f)

	if _frame >= _warmup_frames + _keep_frames:
		_release_all_actions()
		_write_telemetry()
		print("TRAILER_V2_CLIP_OK clip=%s frames=%d keep=%d deaths=%d parries=%d" % [
			_clip_name, _frame, _keep_frames, _player_deaths, _parry_frames.size()
		])
		quit(0)
		return true
	return false
