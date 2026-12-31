extends SceneTree
## Deterministic 4K60 trailer clip recorder for The Lost Husk (20 clips, 6240 frames = 104.00s).
## Zero coroutines. Strict GDScript 2.0 static typing.
## Invoked per clip via:
##   godot --path . --rendering-driver vulkan --fixed-fps 60 --disable-vsync \
##     --audio-driver Dummy --resolution 3840x2160 --write-movie /tmp/tlh_4k_trailer/<clip>.avi \
##     --script res://tools/trailer/record_trailer_clip.gd -- --clip=<clip>

const SDF_CARD_SHADER_PATH: String = "res://tools/trailer/trailer_sdf_card.gdshader"
const WORLD_MAP_SCRIPT_PATH: String = "res://scripts/ui/world_map_canvas.gd"
const DISPLAY_FONT_PATH: String = "/usr/share/fonts/google-noto/NotoSerif-SemiCondensedBold.ttf"
const MONO_FONT_PATH: String = "/home/dharmishthantal/.local/share/fonts/JetBrainsMonoNerd/JetBrainsMonoNerdFontMono-Regular.ttf"
const MONO_BOLD_FONT_PATH: String = "/home/dharmishthantal/.local/share/fonts/JetBrainsMonoNerd/JetBrainsMonoNerdFontMono-Bold.ttf"
const WARMUP_FRAMES: int = 12
const SAVE_DIR_OVERRIDE: String = "user://trailer_tmp/"
const VIEW_SIZE: Vector2 = Vector2(1280.0, 720.0)
const CARD_RENDER_SIZE: Vector2i = Vector2i(3840, 2160)

const COL_ABYSS: Color = Color("#040305")
const COL_PALE: Color = Color("#D8E4DE")
const COL_FOG: Color = Color("#8D9E91")
const COL_BONE: Color = Color("#7D857B")
const COL_CYAN: Color = Color("#38F5FF")
const COL_RUST: Color = Color("#A63434")
const COL_VERDIGRIS: Color = Color("#32423B")

const CLIP_SPECS: Dictionary = {
	"shot_01_cold_open": {"kind": "card", "keep": 240, "mode": 0},
	"shot_02_r1_wake": {"kind": "room", "keep": 360, "room": "R1", "spawn": "start", "light": 80.0, "hearts": 5},
	"shot_03_rsci_encounter": {"kind": "room", "keep": 360, "room": "R_SCI", "spawn": "from_p2", "light": 66.0, "hearts": 5, "pos": Vector2(860.0, 719.0)},
	"shot_04_p2_dark_stalk": {"kind": "room", "keep": 300, "room": "P2", "spawn": "from_p1", "light": 38.0, "hearts": 5},
	"shot_05_world_map": {"kind": "room", "keep": 300, "room": "P5", "spawn": "checkpoint", "light": 82.0, "hearts": 5},
	"shot_06_p10_pulse_rat": {"kind": "room", "keep": 360, "room": "P10", "spawn": "from_p5", "light": 78.0, "hearts": 5, "form": "rat", "pebbles": 8, "pos": Vector2(840.0, 719.0), "ability": "static_pulse"},
	"shot_07_p5_bat_ascent": {"kind": "room", "keep": 240, "room": "P5", "spawn": "checkpoint", "light": 82.0, "hearts": 5, "form": "bat", "pos": Vector2(750.0, 959.0)},
	"shot_08_p11_prison": {"kind": "room", "keep": 240, "room": "P11", "spawn": "from_p5", "light": 74.0, "hearts": 5, "pos": Vector2(480.0, 719.0)},
	"shot_09_p16_lake": {"kind": "room", "keep": 120, "room": "P16", "spawn": "from_p17", "light": 95.0, "hearts": 5, "pos": Vector2(1120.0, 719.0)},
	"shot_10_p19_forest": {"kind": "room", "keep": 120, "room": "P19", "spawn": "from_p18", "light": 74.0, "hearts": 5, "pos": Vector2(460.0, 521.0)},
	"shot_11_p22_ice": {"kind": "room", "keep": 120, "room": "P22", "spawn": "from_p14", "light": 76.0, "hearts": 5, "pos": Vector2(820.0, 559.0)},
	"shot_12_p25_bloodmoon": {"kind": "room", "keep": 240, "room": "P25", "spawn": "from_p9", "light": 80.0, "hearts": 5, "pos": Vector2(640.0, 719.0)},
	"shot_13_r16_matriarch": {"kind": "room", "keep": 360, "room": "R16", "spawn": "from_p17", "light": 86.0, "hearts": 5, "pos": Vector2(1120.0, 719.0)},
	"shot_14_r15_ratking": {"kind": "room", "keep": 360, "room": "R15", "spawn": "from_p14", "light": 86.0, "hearts": 5, "pos": Vector2(820.0, 679.0), "ability": "volatile_rupture"},
	"shot_15_r12_watch_scream": {"kind": "room", "keep": 420, "room": "R12", "spawn": "from_p9", "light": 100.0, "hearts": 5, "pebbles": 6, "pos": Vector2(860.0, 799.0)},
	"shot_16_r12_sever_p2": {"kind": "room", "keep": 540, "room": "R12", "spawn": "from_p9", "light": 95.0, "hearts": 5, "pos": Vector2(880.0, 799.0)},
	"shot_17_p13_funeral": {"kind": "room", "keep": 300, "room": "P13", "spawn": "from_r12", "light": 62.0, "hearts": 5, "pos": Vector2(1660.0, 719.0), "boss_dead": true},
	"shot_18_r17_truth": {"kind": "room", "keep": 180, "room": "R17", "spawn": "from_p13", "light": 54.0, "hearts": 5, "pos": Vector2(940.0, 719.0), "boss_dead": true},
	"shot_19_title_slam": {"kind": "card", "keep": 480, "mode": 4},
	"shot_20_mist_coda": {"kind": "card", "keep": 600, "mode": 5},
}

var _clip_name: String = "shot_01_cold_open"
var _spec: Dictionary = {}
var _keep_frames: int = 240
var _frame: int = 0
var _initialized: bool = false
var _scene_configured: bool = false
var _held: Dictionary[StringName, bool] = {}

var _display_font: FontFile = null
var _mono_font: FontFile = null
var _mono_bold_font: FontFile = null
var _tracked_mono_font: FontVariation = null
var _tracked_mono_wide: FontVariation = null
var _tracked_mono_bold: FontVariation = null

var _card_root: CanvasLayer = null
var _card_frame: Control = null
var _card_mat: ShaderMaterial = null
var _card_fade: ColorRect = null
var _card_items: Array[CanvasItem] = []
var _typewriter_items: Array[Dictionary] = []
var _title_hero_label: Label = null
var _title_rule_l: ColorRect = null
var _title_rule_r: ColorRect = null
var _coda_rule: ColorRect = null

var _overlay_root: CanvasLayer = null
var _overlay_frame: Control = null
var _overlay_fade: ColorRect = null
var _floating_groups: Array[Dictionary] = []
var _map_vignette: ColorRect = null
var _map_holder: Control = null
var _world_map: Control = null


class _CrispWorldMapLabels extends Control:
	var map_node: WorldMapCanvas = null
	var label_font: Font = null

	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
		clip_contents = true

	func _draw() -> void:
		if map_node == null or label_font == null:
			return
		map_node._update_transform()
		var vscale: float = float(map_node.get(&"_view_scale"))
		var rooms: Dictionary = map_node.get(&"_rooms") as Dictionary
		var base_fs: int = clampi(int(roundf(11.5 * vscale)), 10, 14)
		for rid: String in rooms.keys():
			var r: Dictionary = rooms[rid] as Dictionary
			var rect: Rect2 = map_node._room_rect_px(r)
			var fs: int = base_fs if rid.length() <= 3 else maxi(9, base_fs - 2)
			var asc: float = label_font.get_ascent(fs)
			var desc: float = label_font.get_descent(fs)
			var baseline_y: float = rect.position.y + (rect.size.y + asc - desc) * 0.5
			draw_string(
				label_font,
				Vector2(rect.position.x + 1.0, baseline_y),
				rid,
				HORIZONTAL_ALIGNMENT_CENTER,
				rect.size.x - 2.0,
				fs,
				Color("#DCE8E2")
			)
		var wing_headers: Array[Array] = [
			["WING I : BLACK LAKE", Vector2(122.0, 148.0), Color("#7BD5DA")],
			["WING II : ROT-FOREST & PRISON", Vector2(552.0, 134.0), Color("#B5C494")],
			["CORE HUB", Vector2(110.0, 392.0), Color("#AEB8AC")],
			["WING III : BLACK-ICE RIFT", Vector2(468.0, 540.0), Color("#9CD2CE")],
			["WING IV : BLOOD-MOON & R12", Vector2(720.0, 208.0), Color("#E88A8A")],
		]
		var header_fs: int = clampi(int(roundf(12.5 * vscale)), 11, 15)
		for wh: Array in wing_headers:
			var pt: Vector2 = map_node._map_pt((wh[1] as Vector2).x, (wh[1] as Vector2).y)
			draw_string(label_font, pt, String(wh[0]), HORIZONTAL_ALIGNMENT_LEFT, -1.0, header_fs, wh[2] as Color)


class _CrispWorldMap extends WorldMapCanvas:
	var label_overlay: _CrispWorldMapLabels = null

	func _draw() -> void:
		_update_transform()
		draw_rect(Rect2(Vector2.ZERO, size), OssuaryTheme.COL_VOID)
		var grid_col := Color("#0C0A0E")
		var gx: float = 32.0
		while gx < size.x:
			draw_line(Vector2(gx, 0.0), Vector2(gx, size.y), grid_col, 1.0)
			gx += 32.0
		var gy: float = 32.0
		while gy < size.y:
			draw_line(Vector2(0.0, gy), Vector2(size.x, gy), grid_col, 1.0)
			gy += 32.0
		draw_rect(Rect2(Vector2.ZERO, size), OssuaryTheme.COL_RIM, false, 2.0)

		var gs: Node = get_node_or_null("/root/GameState")
		var cur_id: String = String(gs.get(&"current_room_id")) if gs != null else ""

		for e_var: Variant in _edges:
			if not (e_var is Dictionary):
				continue
			var e: Dictionary = e_var as Dictionary
			var a_id: String = String(e.get("from", ""))
			var b_id: String = String(e.get("to", ""))
			if not _rooms.has(a_id) or not _rooms.has(b_id):
				continue
			var pts: PackedVector2Array = _get_edge_points(a_id, b_id)
			var lock_f: String = String(e.get("locked_flag", ""))
			var is_locked: bool = (not lock_f.is_empty()) and (gs == null or not bool(gs.call(&"has_flag", StringName(lock_f))))
			draw_polyline(pts, OssuaryTheme.COL_WARN if is_locked else OssuaryTheme.COL_STONE_RIM, 2.0)
			if is_locked:
				var mid: Vector2 = _longest_segment_mid(pts)
				draw_rect(Rect2(mid - Vector2(4.0, 4.0), Vector2(8.0, 8.0)), OssuaryTheme.COL_WARN)

		for rid: String in _rooms.keys():
			var r: Dictionary = _rooms[rid] as Dictionary
			var rect: Rect2 = _room_rect_px(r)
			var is_sel: bool = (rid == _selected_id)
			var zone_s: String = String(r.get("zone", "hub"))
			draw_rect(rect, _zone_fill(zone_s), true)
			draw_rect(rect, OssuaryTheme.COL_CYAN if is_sel else _zone_rim(zone_s), false, 3.0 if is_sel else 1.5)
			if bool(r.get("is_checkpoint", false)):
				var cp := Vector2(rect.position.x + 7.0, rect.position.y + 7.0)
				draw_line(cp + Vector2(-3.0, 0.0), cp + Vector2(3.0, 0.0), OssuaryTheme.COL_CYAN, 2.0)
				draw_line(cp + Vector2(0.0, -3.0), cp + Vector2(0.0, 3.0), OssuaryTheme.COL_CYAN, 2.0)
			var boss_id: String = String(r.get("boss_id", ""))
			if not boss_id.is_empty():
				var seal_f: String = String(r.get("seal_flag", ""))
				var cleared: bool = gs != null and not seal_f.is_empty() and bool(gs.call(&"has_flag", StringName(seal_f)))
				var tri_c := Vector2(rect.end.x - 8.0, rect.position.y + 8.0)
				var pts_tri := PackedVector2Array([tri_c + Vector2(0.0, -4.0), tri_c + Vector2(4.0, 4.0), tri_c + Vector2(-4.0, 4.0)])
				draw_colored_polygon(pts_tri, OssuaryTheme.COL_STONE_RIM if cleared else OssuaryTheme.COL_WARN)
			var cache_id: String = String(r.get("cache_id", ""))
			if not cache_id.is_empty():
				var taken: bool = gs != null and bool(gs.call(&"is_pickup_taken", cache_id))
				if not taken:
					draw_rect(Rect2(Vector2(rect.end.x - 7.0, rect.end.y - 7.0), Vector2(4.0, 4.0)), OssuaryTheme.COL_CYAN)
			if rid == cur_id:
				var d: Vector2 = rect.get_center() + Vector2(0.0, -rect.size.y * 0.5 - 5.0)
				var pulse: float = 5.0 if (int((Engine.get_physics_frames() * 1000 / 60) / 350) % 2 == 0) else 4.0
				var diamond := PackedVector2Array([d + Vector2(0.0, -pulse), d + Vector2(pulse, 0.0), d + Vector2(0.0, pulse), d + Vector2(-pulse, 0.0)])
				draw_colored_polygon(diamond, OssuaryTheme.COL_CYAN)
		if label_overlay != null:
			label_overlay.queue_redraw()


func _init() -> void:
	seed(77701)
	_parse_clip_arg()
	if not CLIP_SPECS.has(_clip_name):
		push_error("Unknown trailer clip: %s" % _clip_name)
		quit(2)
		return
	_spec = CLIP_SPECS[_clip_name] as Dictionary
	_keep_frames = int(_spec.get("keep", 240))


func _parse_clip_arg() -> void:
	var args := PackedStringArray()
	args.append_array(OS.get_cmdline_args())
	args.append_array(OS.get_cmdline_user_args())
	for raw: String in args:
		if raw.begins_with("--clip="):
			_clip_name = raw.substr("--clip=".length()).strip_edges()


func _load_font_safe(path: String) -> FontFile:
	if not FileAccess.file_exists(path):
		return null
	var f := FontFile.new()
	var err: Error = f.load_dynamic_font(path)
	if err == OK:
		return f
	var bytes: PackedByteArray = FileAccess.get_file_as_bytes(path)
	if bytes.is_empty():
		return null
	var fb := FontFile.new()
	fb.data = bytes
	return fb


func _ensure_fonts() -> void:
	if _display_font == null:
		_display_font = _load_font_safe(DISPLAY_FONT_PATH)
	if _mono_font == null:
		_mono_font = _load_font_safe(MONO_FONT_PATH)
	if _mono_bold_font == null:
		_mono_bold_font = _load_font_safe(MONO_BOLD_FONT_PATH)
		if _mono_bold_font != null:
			_mono_bold_font.hinting = TextServer.HINTING_NORMAL
			_mono_bold_font.subpixel_positioning = TextServer.SUBPIXEL_POSITIONING_AUTO
			_mono_bold_font.antialiasing = TextServer.FONT_ANTIALIASING_GRAY
	if _mono_font != null and _tracked_mono_font == null:
		_tracked_mono_font = FontVariation.new()
		_tracked_mono_font.base_font = _mono_font
		_tracked_mono_font.spacing_glyph = 4
	if _mono_font != null and _tracked_mono_wide == null:
		_tracked_mono_wide = FontVariation.new()
		_tracked_mono_wide.base_font = _mono_font
		_tracked_mono_wide.spacing_glyph = 7
	if _mono_bold_font != null and _tracked_mono_bold == null:
		_tracked_mono_bold = FontVariation.new()
		_tracked_mono_bold.base_font = _mono_bold_font
		_tracked_mono_bold.spacing_glyph = 5


func _ease_out_cubic(x: float) -> float:
	var u: float = clampf(x, 0.0, 1.0)
	return 1.0 - pow(1.0 - u, 3.0)


func _fade_envelope(kept_f: int, in_start: int, in_end: int, out_start: int, out_end: int) -> float:
	var a: float = 1.0
	if in_end > in_start:
		if kept_f < in_start:
			return 0.0
		if kept_f < in_end:
			a = _ease_out_cubic(float(kept_f - in_start) / float(in_end - in_start))
	if out_end > out_start:
		if kept_f >= out_end:
			return 0.0
		if kept_f > out_start:
			a *= 1.0 - clampf(float(kept_f - out_start) / float(out_end - out_start), 0.0, 1.0)
	return clampf(a, 0.0, 1.0)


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


func _setup_game_state_for_room() -> void:
	var gs: Node = root.get_node_or_null("GameState")
	if gs == null:
		return
	var ui: Node = root.get_node_or_null("UIManager")
	if ui != null and ui.has_method(&"clear_stack"):
		ui.call(&"clear_stack", false)
	paused = false
	gs.set(&"_fade_phase", 0)
	gs.set(&"_fade_timer", 0.0)
	gs.set(&"_pending_scene", "")
	gs.set(&"_suppress_milestone_autosave", true)

	var hearts: int = int(_spec.get("hearts", 5))
	var light: float = float(_spec.get("light", 80.0))
	gs.set(&"hearts", hearts)
	gs.set(&"max_hearts", 5)
	gs.set(&"sanity", light)
	gs.set(&"max_sanity", 100.0)
	gs.set(&"pebbles", int(_spec.get("pebbles", 0)))
	gs.set(&"pebble_box_collected", int(_spec.get("pebbles", 0)) > 0)
	gs.set(&"r12_boss_dead", bool(_spec.get("boss_dead", false)))
	gs.set(&"visited_rooms", {"R1": true, "P1": true, "P2": true})
	gs.set(&"cinematics_suppressed", true)
	gs.set(&"force_replay_cinematics", false)
	gs.set(&"consumed_guard_count", 0)
	gs.set(&"consumed_scientist_count", 0)

	var unlocked: Array[StringName] = []
	var selected: StringName = &""
	var ab_str: String = String(_spec.get("ability", ""))
	if not ab_str.is_empty():
		unlocked.append(StringName(ab_str))
		selected = StringName(ab_str)
		if ab_str == "static_pulse":
			gs.set(&"consumed_guard_count", 3)
		elif ab_str == "volatile_rupture":
			gs.set(&"consumed_scientist_count", 3)
	gs.set(&"unlocked_abilities", unlocked)
	gs.set(&"selected_ability", selected)

	var form_str: String = String(_spec.get("form", ""))
	if not form_str.is_empty():
		gs.set(&"last_consumed_form", StringName(form_str))

	var room_code: String = String(_spec.get("room", "R1"))
	var room_path: String = "res://scenes/rooms/ch01/%s.tscn" % room_code
	var spawn_name: String = String(_spec.get("spawn", "start"))
	gs.set(&"checkpoint_room", room_path)
	gs.set(&"checkpoint_spawn", spawn_name)
	gs.set(&"next_spawn", StringName(spawn_name))

	var ad: Node = root.get_node_or_null("AudioDirector")
	if ad != null:
		var ad_rng: Variant = ad.get(&"_rng")
		if ad_rng is RandomNumberGenerator:
			(ad_rng as RandomNumberGenerator).seed = 441007
	seed(77701)
	change_scene_to_file(room_path)


func _configure_loaded_room() -> void:
	var cs: Node = current_scene
	if cs == null:
		return
	cs.set(&"_room_moment_checked", true)
	var player: Node2D = cs.get_node_or_null("Player") as Node2D
	if player != null:
		if _spec.has("pos"):
			player.global_position = _spec["pos"] as Vector2
			player.reset_physics_interpolation()
		if player.has_method(&"set_sanity"):
			player.call(&"set_sanity", float(_spec.get("light", 80.0)))
		if player.has_method(&"set_hearts"):
			player.call(&"set_hearts", int(_spec.get("hearts", 5)))
		if player.has_method(&"set_last_safe_position"):
			player.call(&"set_last_safe_position", player.global_position)
		if _clip_name == "shot_02_r1_wake":
			# Restrain run speed slightly so run right stays framed inside weeping fresco chamber.
			player.set(&"move_speed", 195.0)
		elif _clip_name == "shot_03_rsci_encounter" or _clip_name == "shot_17_p13_funeral" or _clip_name == "shot_18_r17_truth":
			if player.has_method(&"apply_snare"):
				player.call(&"apply_snare", 7.0, 0.30)
		var cam: Camera2D = player.get_node_or_null("Camera2D") as Camera2D
		if cam != null:
			if _clip_name == "shot_02_r1_wake":
				cam.zoom = Vector2(0.84, 0.84)
			elif _clip_name == "shot_05_world_map":
				cam.zoom = Vector2(0.86, 0.86)
			cam.reset_smoothing()
	if _clip_name == "shot_05_world_map" and _world_map != null:
		_world_map.set(&"_selected_id", "P5")
		_world_map.queue_redraw()
	elif _clip_name == "shot_02_r1_wake" or _clip_name == "shot_14_r15_ratking":
		_suppress_room_distortion(cs)
		if _clip_name == "shot_14_r15_ratking":
			_hide_door_prompts(cs)
	elif _clip_name == "shot_17_p13_funeral":
		var fissure: CanvasItem = cs.get_node_or_null("HandDrawnArt/PaleFissure") as CanvasItem
		if fissure != null:
			fissure.modulate = Color(0.14, 0.16, 0.15, 0.22)
		var fissure_light: PointLight2D = cs.get_node_or_null("HandDrawnArt/FissureLight") as PointLight2D
		if fissure_light != null:
			fissure_light.energy = 0.08
	if (_clip_name == "shot_09_p16_lake" or _clip_name == "shot_15_r12_watch_scream") and cs.has_method(&"_set_vignette_max_radius"):
		cs.call(&"_set_vignette_max_radius", 0.90)
	_hide_room_hud(cs)
	_scene_configured = true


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
	if StringName(patched.get("id", &"")) == &"p13_funeral_hold":
		patched["keyframes"] = [
			{"t": 0.0, "pos": Vector2(1780.0, 560.0), "zoom": 0.88},
			{"t": 2.8, "pos": Vector2(1910.0, 540.0), "zoom": 0.82, "ease": &"ease_in_out"},
		]
	elif StringName(patched.get("id", &"")) == &"p16_lake_vista":
		patched["keyframes"] = [
			{"t": 0.0, "pos": Vector2(1260.0, 480.0), "zoom": 0.90},
			{"t": 1.9, "pos": Vector2(1020.0, 480.0), "zoom": 0.86, "ease": &"ease_in_out"},
		]
		patched["beats"] = [
			{
				"t": 0.25,
				"kind": &"lightning",
				"flash_pos": Vector2(1120.0, 560.0),
				"intensity": 0.72,
				"radius": 680.0,
				"color": Color("#4DE0D6"),
				"decay": 1.6,
			},
		]
	elif StringName(patched.get("id", &"")) == &"r12_shoebill_intro":
		patched["keyframes"] = [
			{"t": 0.0, "pos": Vector2(860.0, 520.0), "zoom": 0.84},
			{"t": 1.35, "pos": Vector2(1120.0, 450.0), "zoom": 0.88, "ease": &"smoothstep"},
			{"t": 2.15, "pos": Vector2(1020.0, 490.0), "zoom": 0.84, "ease": &"ease_in_out"},
		]
		patched["beats"] = [
			{
				"t": 0.75,
				"kind": &"lightning",
				"flash_pos": Vector2(1300.0, 420.0),
				"intensity": 0.88,
				"radius": 680.0,
				"color": Color("#A63434"),
				"decay": 1.8,
			},
		]
	cs.call(&"play_cinematic_moment", patched)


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


func _hide_room_hud(cs: Node) -> void:
	if cs == null:
		return
	var hud_layer: CanvasLayer = cs.get_node_or_null("RoomHudLayer") as CanvasLayer
	if hud_layer != null:
		hud_layer.visible = false


func _hide_door_prompts(node: Node) -> void:
	if node == null:
		return
	if node.get(&"locked_message") != null:
		node.set(&"locked_message", "")
	if node.name == &"LockedLabel" and node is Label:
		var lbl: Label = node as Label
		lbl.visible = false
		lbl.text = ""
	for ch: Node in node.get_children():
		_hide_door_prompts(ch)


func _build_horiz_scrim(x_pos: float, width: float, max_alpha: float) -> TextureRect:
	var grad := Gradient.new()
	grad.offsets = PackedFloat32Array([0.0, 0.65, 1.0])
	grad.colors = PackedColorArray([
		Color(COL_ABYSS.r, COL_ABYSS.g, COL_ABYSS.b, 0.0),
		Color(COL_ABYSS.r, COL_ABYSS.g, COL_ABYSS.b, max_alpha * 0.72),
		Color(COL_ABYSS.r, COL_ABYSS.g, COL_ABYSS.b, max_alpha),
	])
	var tex := GradientTexture2D.new()
	tex.gradient = grad
	tex.width = 128
	tex.height = 16
	tex.fill = GradientTexture2D.FILL_LINEAR
	tex.fill_from = Vector2(0.0, 0.5)
	tex.fill_to = Vector2(1.0, 0.5)
	var tr := TextureRect.new()
	tr.position = Vector2(x_pos, 0.0)
	tr.size = Vector2(width, VIEW_SIZE.y)
	tr.texture = tex
	tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	tr.stretch_mode = TextureRect.STRETCH_SCALE
	tr.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return tr


func _build_label(
	text: String,
	font: Font,
	size_px: int,
	col: Color,
	pos: Vector2,
	box_size: Vector2,
	align: HorizontalAlignment,
	outline_px: int = 5,
	shadow_outline_px: int = 10,
	shadow_off: Vector2 = Vector2(0.0, 3.0)
) -> Label:
	var lbl := Label.new()
	lbl.text = text
	lbl.position = pos
	lbl.size = box_size
	lbl.horizontal_alignment = align
	lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	if font != null:
		lbl.add_theme_font_override(&"font", font)
	lbl.add_theme_font_size_override(&"font_size", size_px)
	lbl.add_theme_color_override(&"font_color", col)
	lbl.add_theme_color_override(&"font_outline_color", Color(COL_ABYSS.r, COL_ABYSS.g, COL_ABYSS.b, 0.94))
	lbl.add_theme_constant_override(&"outline_size", outline_px)
	lbl.add_theme_color_override(&"font_shadow_color", Color(COL_ABYSS.r, COL_ABYSS.g, COL_ABYSS.b, 0.86))
	lbl.add_theme_constant_override(&"shadow_outline_size", shadow_outline_px)
	lbl.add_theme_constant_override(&"shadow_offset_x", int(shadow_off.x))
	lbl.add_theme_constant_override(&"shadow_offset_y", int(shadow_off.y))
	lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return lbl


func _build_typewriter_label(
	text: String,
	font: Font,
	size_px: int,
	col: Color,
	pos: Vector2,
	box_size: Vector2,
	outline_px: int = 4
) -> RichTextLabel:
	var rtl := RichTextLabel.new()
	rtl.bbcode_enabled = false
	rtl.fit_content = false
	rtl.scroll_active = false
	rtl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	rtl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	rtl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	rtl.visible_characters_behavior = TextServer.VC_CHARS_AFTER_SHAPING
	rtl.position = pos
	rtl.size = box_size
	rtl.text = text
	rtl.visible_characters = 0
	if font != null:
		rtl.add_theme_font_override(&"normal_font", font)
	rtl.add_theme_font_size_override(&"normal_font_size", size_px)
	rtl.add_theme_color_override(&"default_color", col)
	rtl.add_theme_color_override(&"font_outline_color", Color(COL_ABYSS.r, COL_ABYSS.g, COL_ABYSS.b, 0.92))
	rtl.add_theme_constant_override(&"outline_size", outline_px)
	rtl.add_theme_color_override(&"font_shadow_color", Color(COL_ABYSS.r, COL_ABYSS.g, COL_ABYSS.b, 0.82))
	rtl.add_theme_constant_override(&"shadow_outline_size", 8)
	rtl.add_theme_constant_override(&"shadow_offset_x", 0)
	rtl.add_theme_constant_override(&"shadow_offset_y", 2)
	rtl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return rtl


func _build_soft_scrim(y_pos: float, height: float, max_alpha: float) -> TextureRect:
	var grad := Gradient.new()
	grad.offsets = PackedFloat32Array([0.0, 0.38, 0.62, 1.0])
	grad.colors = PackedColorArray([
		Color(COL_ABYSS.r, COL_ABYSS.g, COL_ABYSS.b, 0.0),
		Color(COL_ABYSS.r, COL_ABYSS.g, COL_ABYSS.b, max_alpha),
		Color(COL_ABYSS.r, COL_ABYSS.g, COL_ABYSS.b, max_alpha),
		Color(COL_ABYSS.r, COL_ABYSS.g, COL_ABYSS.b, 0.0),
	])
	var tex := GradientTexture2D.new()
	tex.gradient = grad
	tex.width = 16
	tex.height = 128
	tex.fill = GradientTexture2D.FILL_LINEAR
	tex.fill_from = Vector2(0.5, 0.0)
	tex.fill_to = Vector2(0.5, 1.0)
	var tr := TextureRect.new()
	tr.position = Vector2(0.0, y_pos)
	tr.size = Vector2(VIEW_SIZE.x, height)
	tr.texture = tex
	tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	tr.stretch_mode = TextureRect.STRETCH_SCALE
	tr.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return tr


func _setup_card() -> void:
	_ensure_fonts()
	var shader: Shader = load(SDF_CARD_SHADER_PATH) as Shader

	_card_root = CanvasLayer.new()
	_card_root.layer = 10
	root.add_child(_card_root)

	_card_frame = Control.new()
	_card_frame.size = VIEW_SIZE
	_card_frame.position = (root.get_visible_rect().size - VIEW_SIZE) * 0.5
	_card_frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_card_root.add_child(_card_frame)

	# Native 4K SubViewport mapped 1:1 to 3840x2160 Movie Maker output.
	var svp := SubViewport.new()
	svp.size = CARD_RENDER_SIZE
	svp.disable_3d = true
	svp.transparent_bg = false
	svp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	_card_frame.add_child(svp)

	var bg := ColorRect.new()
	bg.position = Vector2.ZERO
	bg.size = Vector2(CARD_RENDER_SIZE)
	bg.color = COL_ABYSS
	_card_mat = ShaderMaterial.new()
	_card_mat.shader = shader
	var mode: int = int(_spec.get("mode", 0))
	_card_mat.set_shader_parameter(&"card_mode", mode)
	_card_mat.set_shader_parameter(&"progress", 0.0)
	_card_mat.set_shader_parameter(&"quality_steps", 44)
	_card_mat.set_shader_parameter(&"pixel_size", 4.0)
	_card_mat.set_shader_parameter(&"fog_density", 0.048 if (mode == 0 or mode == 4) else 0.052)
	_card_mat.set_shader_parameter(&"fog_falloff", 0.22)
	_card_mat.set_shader_parameter(&"scatter_g", 0.74)
	_card_mat.set_shader_parameter(&"seed_val", 777.0 + float(mode) * 19.0)
	var accent: Color = COL_CYAN
	if mode == 5:
		accent = COL_VERDIGRIS
	_card_mat.set_shader_parameter(&"accent_color", accent)
	_card_mat.set_shader_parameter(&"flash_amount", 0.0)
	bg.material = _card_mat
	svp.add_child(bg)

	var svp_rect := TextureRect.new()
	svp_rect.position = Vector2.ZERO
	svp_rect.size = VIEW_SIZE
	svp_rect.texture = svp.get_texture()
	svp_rect.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	svp_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	svp_rect.stretch_mode = TextureRect.STRETCH_SCALE
	svp_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_card_frame.add_child(svp_rect)

	_card_items.clear()
	_typewriter_items.clear()
	_title_hero_label = null
	_title_rule_l = null
	_title_rule_r = null
	_coda_rule = null

	match mode:
		0:
			var sub := _build_typewriter_label(
				"SECTOR FOUR  ·  FACILITY 01",
				_tracked_mono_wide if _tracked_mono_wide != null else _mono_font,
				22,
				Color("#C8DAD4"),
				Vector2(128.0, 340.0),
				Vector2(1024.0, 44.0),
				4
			)
			_card_frame.add_child(sub)
			_card_items.append(sub)
			_typewriter_items.append({
				"node": sub,
				"start_f": 42,
				"cps": 36.0,
				"len": sub.text.length(),
				"in_start": 42,
				"in_end": 62,
				"out_start": 210,
				"out_end": 240,
			})
		4:
			var title := _build_label(
				"THE LOST HUSK",
				_display_font,
				96,
				COL_PALE,
				Vector2(128.0, 278.0),
				Vector2(1024.0, 128.0),
				HORIZONTAL_ALIGNMENT_CENTER,
				7,
				14,
				Vector2(0.0, 4.0)
			)
			title.pivot_offset = Vector2(512.0, 64.0)
			title.scale = Vector2(1.04, 1.04)

			_title_rule_l = ColorRect.new()
			_title_rule_l.position = Vector2(640.0, 416.0)
			_title_rule_l.size = Vector2(0.0, 2.0)
			_title_rule_l.color = COL_RUST
			_title_rule_l.mouse_filter = Control.MOUSE_FILTER_IGNORE

			_title_rule_r = ColorRect.new()
			_title_rule_r.position = Vector2(640.0, 416.0)
			_title_rule_r.size = Vector2(0.0, 2.0)
			_title_rule_r.color = COL_VERDIGRIS
			_title_rule_r.mouse_filter = Control.MOUSE_FILTER_IGNORE

			_card_frame.add_child(title)
			_card_frame.add_child(_title_rule_l)
			_card_frame.add_child(_title_rule_r)
			_card_items.append(title)
			_card_items.append(_title_rule_l)
			_card_items.append(_title_rule_r)
			_title_hero_label = title
		5:
			var ch := _build_typewriter_label(
				"CHAPTER 01 : THE SUNKEN HUSK",
				_tracked_mono_font if _tracked_mono_font != null else _mono_font,
				26,
				Color("#CFDCD5"),
				Vector2(128.0, 308.0),
				Vector2(1024.0, 44.0),
				4
			)
			_coda_rule = ColorRect.new()
			_coda_rule.position = Vector2(460.0, 362.0)
			_coda_rule.size = Vector2(360.0, 1.0)
			_coda_rule.color = Color(COL_VERDIGRIS.r, COL_VERDIGRIS.g, COL_VERDIGRIS.b, 0.90)
			_coda_rule.mouse_filter = Control.MOUSE_FILTER_IGNORE

			var tag := _build_typewriter_label(
				"THREE ENDINGS  ·  LINUX & WINDOWS",
				_tracked_mono_font if _tracked_mono_font != null else _mono_font,
				19,
				COL_FOG,
				Vector2(128.0, 376.0),
				Vector2(1024.0, 36.0),
				3
			)
			_card_frame.add_child(ch)
			_card_frame.add_child(_coda_rule)
			_card_frame.add_child(tag)
			_card_items.append(ch)
			_card_items.append(_coda_rule)
			_card_items.append(tag)
			_typewriter_items.append({
				"node": ch,
				"start_f": 72,
				"cps": 40.0,
				"len": ch.text.length(),
				"in_start": 72,
				"in_end": 96,
				"out_start": 480,
				"out_end": 540,
			})
			_typewriter_items.append({
				"node": tag,
				"start_f": 180,
				"cps": 46.0,
				"len": tag.text.length(),
				"in_start": 180,
				"in_end": 204,
				"out_start": 480,
				"out_end": 540,
			})

	_card_fade = ColorRect.new()
	_card_fade.position = Vector2.ZERO
	_card_fade.size = VIEW_SIZE
	_card_fade.color = Color(COL_ABYSS.r, COL_ABYSS.g, COL_ABYSS.b, 0.0)
	_card_fade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_card_frame.add_child(_card_fade)


func _update_card(kept_f: int) -> void:
	if _card_mat == null:
		return
	if _card_frame != null:
		_card_frame.position = (root.get_visible_rect().size - VIEW_SIZE) * 0.5
	var f_clamped: int = maxi(kept_f, 0)
	var t: float = clampf(float(f_clamped) / maxf(float(_keep_frames - 1), 1.0), 0.0, 1.0)
	var mode: int = int(_spec.get("mode", 0))
	_card_mat.set_shader_parameter(&"progress", t)

	var flash: float = 0.0
	if mode == 0:
		flash = exp(-pow((t - 0.22) / 0.09, 2.0)) * 0.36
	elif mode == 4:
		flash = exp(-pow((t - 0.14) / 0.055, 2.0)) * 0.96
	_card_mat.set_shader_parameter(&"flash_amount", clampf(flash, 0.0, 1.0))

	if mode == 0:
		for tw: Dictionary in _typewriter_items:
			_update_typewriter_entry(tw, kept_f)
	elif mode == 4:
		var title_a: float = _fade_envelope(kept_f, 44, 88, 450, 480)
		if _title_hero_label != null:
			_title_hero_label.modulate.a = title_a
			var scale_t: float = _ease_out_cubic(clampf(float(f_clamped - 44) / 140.0, 0.0, 1.0))
			var s_val: float = lerpf(1.04, 1.00, scale_t)
			_title_hero_label.scale = Vector2(s_val, s_val)
		var rule_t: float = _ease_out_cubic(clampf(float(f_clamped - 56) / 64.0, 0.0, 1.0))
		var half_w: float = 268.0 * rule_t
		if _title_rule_l != null:
			_title_rule_l.position = Vector2(640.0 - half_w, 416.0)
			_title_rule_l.size = Vector2(half_w, 2.0)
			_title_rule_l.modulate.a = title_a
		if _title_rule_r != null:
			_title_rule_r.position = Vector2(640.0, 416.0)
			_title_rule_r.size = Vector2(half_w, 2.0)
			_title_rule_r.modulate.a = title_a
	elif mode == 5:
		for tw: Dictionary in _typewriter_items:
			_update_typewriter_entry(tw, kept_f)
		if _coda_rule != null:
			var r_a: float = _fade_envelope(kept_f, 110, 150, 480, 540)
			var r_t: float = _ease_out_cubic(clampf(float(f_clamped - 110) / 52.0, 0.0, 1.0))
			var rw: float = 380.0 * r_t
			_coda_rule.position = Vector2(640.0 - rw * 0.5, 362.0)
			_coda_rule.size = Vector2(rw, 1.0)
			_coda_rule.modulate.a = r_a

	_hide_room_hud(current_scene)
	var fade_a: float = 0.0
	if mode == 0:
		fade_a = clampf(1.0 - float(f_clamped) / 14.0, 0.0, 1.0) * 0.72
	elif mode == 4:
		var rem: float = float(maxi(_keep_frames - f_clamped, 0))
		fade_a = clampf(1.0 - rem / 30.0, 0.0, 1.0)
	elif mode == 5:
		if f_clamped >= 540:
			fade_a = 1.0
		elif f_clamped >= 480:
			fade_a = clampf(float(f_clamped - 480) / 60.0, 0.0, 1.0)
	_card_fade.color = Color(COL_ABYSS.r, COL_ABYSS.g, COL_ABYSS.b, fade_a)


func _update_typewriter_entry(tw: Dictionary, kept_f: int) -> void:
	var rtl: RichTextLabel = tw["node"] as RichTextLabel
	var start_f: int = int(tw["start_f"])
	var cps: float = float(tw["cps"])
	var total_len: int = int(tw["len"])
	if kept_f < start_f:
		rtl.visible_characters = 0
	else:
		var shown: int = int(floorf((float(kept_f - start_f) / 60.0) * cps))
		rtl.visible_characters = -1 if shown >= total_len else shown
	rtl.modulate.a = _fade_envelope(
		kept_f,
		int(tw.get("in_start", start_f)),
		int(tw.get("in_end", start_f + 18)),
		int(tw.get("out_start", 99999)),
		int(tw.get("out_end", 99999))
	)


func _add_floating_title(
	kicker: String,
	hero: String,
	y_top: float,
	in_start: int,
	in_end: int,
	out_start: int,
	out_end: int,
	hero_size: int = 50,
	use_scrim: bool = true
) -> void:
	var group := Control.new()
	group.position = Vector2.ZERO
	group.size = VIEW_SIZE
	group.modulate.a = 0.0
	group.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_overlay_frame.add_child(group)

	var total_h: float = 118.0 if not kicker.is_empty() else 84.0
	if use_scrim:
		group.add_child(_build_soft_scrim(y_top - 26.0, total_h + 50.0, 0.42))

	if not kicker.is_empty():
		var k_font: Font = _tracked_mono_bold if _tracked_mono_bold != null else (_tracked_mono_wide if _tracked_mono_wide != null else _mono_font)
		var k_lbl := _build_label(
			kicker,
			k_font,
			20,
			Color("#E4EFEA"),
			Vector2(128.0, y_top),
			Vector2(1024.0, 32.0),
			HORIZONTAL_ALIGNMENT_CENTER,
			3,
			9,
			Vector2(0.0, 2.0)
		)
		k_lbl.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
		group.add_child(k_lbl)
		var rule := ColorRect.new()
		rule.position = Vector2(560.0, y_top + 35.0)
		rule.size = Vector2(160.0, 1.0)
		rule.color = Color(COL_VERDIGRIS.r, COL_VERDIGRIS.g, COL_VERDIGRIS.b, 0.88)
		rule.mouse_filter = Control.MOUSE_FILTER_IGNORE
		group.add_child(rule)
		var h_lbl := _build_label(
			hero,
			_display_font,
			hero_size,
			COL_PALE,
			Vector2(96.0, y_top + 40.0),
			Vector2(1088.0, 74.0),
			HORIZONTAL_ALIGNMENT_CENTER,
			6,
			12,
			Vector2(0.0, 3.0)
		)
		h_lbl.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
		group.add_child(h_lbl)
	else:
		var h_only := _build_label(
			hero,
			_display_font,
			hero_size,
			COL_PALE,
			Vector2(96.0, y_top),
			Vector2(1088.0, 82.0),
			HORIZONTAL_ALIGNMENT_CENTER,
			7,
			14,
			Vector2(0.0, 4.0)
		)
		h_only.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
		group.add_child(h_only)

	_floating_groups.append({
		"node": group,
		"in_start": in_start,
		"in_end": in_end,
		"out_start": out_start,
		"out_end": out_end,
	})


func _setup_room_overlay() -> void:
	_ensure_fonts()
	_overlay_root = CanvasLayer.new()
	_overlay_root.layer = 12
	root.add_child(_overlay_root)

	_overlay_frame = Control.new()
	_overlay_frame.size = VIEW_SIZE
	_overlay_frame.position = (root.get_visible_rect().size - VIEW_SIZE) * 0.5
	_overlay_frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_overlay_root.add_child(_overlay_frame)

	_floating_groups.clear()
	_map_vignette = null
	_map_holder = null
	_world_map = null

	match _clip_name:
		"shot_03_rsci_encounter":
			_add_floating_title("SURVIVE", "THE SUNKEN HUSK", 142.0, 120, 144, 304, 330, 56, true)
		"shot_05_world_map":
			_map_vignette = ColorRect.new()
			_map_vignette.position = Vector2.ZERO
			_map_vignette.size = VIEW_SIZE
			_map_vignette.color = Color(COL_ABYSS.r, COL_ABYSS.g, COL_ABYSS.b, 0.78)
			_map_vignette.modulate.a = 0.0
			_map_vignette.mouse_filter = Control.MOUSE_FILTER_IGNORE
			_overlay_frame.add_child(_map_vignette)

			_map_holder = Control.new()
			_map_holder.position = Vector2(150.0, 134.0)
			_map_holder.size = Vector2(980.0, 454.0)
			_map_holder.modulate.a = 0.0
			_map_holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
			_overlay_frame.add_child(_map_holder)

			var crisp_map := _CrispWorldMap.new()
			crisp_map.position = Vector2.ZERO
			crisp_map.size = Vector2(980.0, 454.0)
			crisp_map.mouse_filter = Control.MOUSE_FILTER_IGNORE
			_map_holder.add_child(crisp_map)
			crisp_map.set_reveal_all(true)

			var label_layer := _CrispWorldMapLabels.new()
			label_layer.position = Vector2.ZERO
			label_layer.size = Vector2(980.0, 454.0)
			label_layer.map_node = crisp_map
			label_layer.label_font = _mono_bold_font if _mono_bold_font != null else _mono_font
			_map_holder.add_child(label_layer)
			crisp_map.label_overlay = label_layer
			_world_map = crisp_map

			var outer_border := ReferenceRect.new()
			outer_border.position = Vector2(-4.0, -4.0)
			outer_border.size = Vector2(988.0, 462.0)
			outer_border.border_color = COL_VERDIGRIS
			outer_border.border_width = 2.0
			outer_border.editor_only = false
			outer_border.mouse_filter = Control.MOUSE_FILTER_IGNORE
			_map_holder.add_child(outer_border)

			var inner_border := ReferenceRect.new()
			inner_border.position = Vector2(0.0, 0.0)
			inner_border.size = Vector2(980.0, 454.0)
			inner_border.border_color = Color(COL_BONE.r, COL_BONE.g, COL_BONE.b, 0.72)
			inner_border.border_width = 1.0
			inner_border.editor_only = false
			inner_border.mouse_filter = Control.MOUSE_FILTER_IGNORE
			_map_holder.add_child(inner_border)

			_add_floating_title("THIRTY CHAMBERS", "FOUR BURIED WINGS", 18.0, 90, 114, 252, 276, 46, true)
		"shot_06_p10_pulse_rat":
			_add_floating_title("DEVOUR THE FALLEN", "WEAR THEIR SHAPE", 136.0, 24, 44, 180, 204, 52, true)
		"shot_10_p19_forest":
			_add_floating_title("FOUR SUNKEN WINGS", "THREE IRON SEALS", 142.0, 0, 14, 99999, 99999, 50, true)
		"shot_11_p22_ice":
			_add_floating_title("FOUR SUNKEN WINGS", "THREE IRON SEALS", 142.0, -1, 0, 66, 90, 50, true)
		"shot_13_r16_matriarch":
			_add_floating_title("CONTAINMENT", "THREE GUARDIANS. NO MERCY.", 122.0, 24, 44, 190, 216, 46, true)
		"shot_16_r12_sever_p2":
			_add_floating_title("", "SEVER ITS WING", 146.0, 12, 24, 76, 96, 68, true)
		"shot_17_p13_funeral":
			_overlay_frame.add_child(_build_horiz_scrim(880.0, 400.0, 0.90))

	_overlay_fade = ColorRect.new()
	_overlay_fade.position = Vector2.ZERO
	_overlay_fade.size = VIEW_SIZE
	_overlay_fade.color = Color(COL_ABYSS.r, COL_ABYSS.g, COL_ABYSS.b, 0.0)
	_overlay_fade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_overlay_frame.add_child(_overlay_fade)


func _update_room_overlay(kept_f: int) -> void:
	if _overlay_frame == null:
		return
	_overlay_frame.position = (root.get_visible_rect().size - VIEW_SIZE) * 0.5

	for entry: Dictionary in _floating_groups:
		var ctrl: Control = entry["node"] as Control
		ctrl.modulate.a = _fade_envelope(
			kept_f,
			int(entry["in_start"]),
			int(entry["in_end"]),
			int(entry["out_start"]),
			int(entry["out_end"])
		)

	if _clip_name == "shot_05_world_map" and _map_holder != null and _map_vignette != null:
		var map_a: float = 0.0
		if kept_f >= 120:
			map_a = _ease_out_cubic(clampf(float(kept_f - 120) / 22.0, 0.0, 1.0))
		_map_vignette.modulate.a = map_a
		_map_holder.modulate.a = map_a

	if _clip_name == "shot_02_r1_wake" or _clip_name == "shot_14_r15_ratking":
		_suppress_room_distortion(current_scene)
		if _clip_name == "shot_14_r15_ratking":
			_hide_door_prompts(current_scene)

	_hide_room_hud(current_scene)
	var fade_a: float = 0.0
	if _clip_name == "shot_18_r17_truth" and kept_f >= 168:
		fade_a = clampf(float(kept_f - 168) / 12.0, 0.0, 1.0)
	_overlay_fade.color = Color(COL_ABYSS.r, COL_ABYSS.g, COL_ABYSS.b, fade_a)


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


func _get_player() -> Node2D:
	var cs: Node = current_scene
	if cs == null:
		return null
	return cs.get_node_or_null("Player") as Node2D


func _drive_room(kept_f: int) -> void:
	if kept_f < 0:
		_set_actions([])
		return
	var cs: Node = current_scene
	var player: Node2D = _get_player()
	var px: float = player.global_position.x if player != null else 0.0

	match _clip_name:
		"shot_02_r1_wake":
			if kept_f == 0:
				_start_trailer_moment(GrandMoments.build_room_entry_moment(cs), 3.6, 0.60)
			if kept_f < 220:
				_set_actions([])
			elif kept_f < 292:
				_set_actions([&"move_right"])
			elif kept_f < 312:
				_set_actions([&"move_right", &"jump"])
			else:
				_set_actions([&"move_right"])

		"shot_03_rsci_encounter":
			if kept_f < 105 and px < 988.0:
				_set_actions([&"move_right"])
			else:
				_set_actions([])

		"shot_04_p2_dark_stalk":
			if kept_f < 54:
				if kept_f == 0 and player != null and player.has_method(&"apply_snare"):
					player.call(&"apply_snare", 0.90, 0.48)
				_set_actions([&"move_right"])
			elif kept_f >= 92 and kept_f < 104:
				_set_actions([&"move_right", &"attack"])
			elif kept_f >= 126 and kept_f < 138:
				_set_actions([&"move_right", &"attack"])
			elif kept_f >= 174 and kept_f < 190:
				_set_actions([&"move_right", &"jump"])
			elif kept_f >= 218 and kept_f < 230:
				_set_actions([&"move_right", &"attack"])
			else:
				_set_actions([&"move_right"])

		"shot_05_world_map":
			if kept_f == 0:
				_start_trailer_moment(GrandMoments.build_room_entry_moment(cs), 2.1, 0.0)
			_set_actions([])

		"shot_06_p10_pulse_rat":
			if kept_f < 66:
				_set_actions([&"move_right"])
			elif kept_f < 76:
				_set_actions([&"ability_cast"])
			elif kept_f < 132:
				_set_actions([&"move_right"])
			elif kept_f < 142:
				_set_actions([&"move_right", &"attack"])
			elif kept_f < 196:
				_set_actions([&"move_right"])
			elif kept_f < 206:
				_set_actions([&"shapeshift"])
			else:
				# Prevent exiting ToP20 (x=1770) during extended rat dash.
				if px >= 1580.0 or kept_f >= 304:
					_set_actions([&"move_left"])
				else:
					_set_actions([&"move_right"])

		"shot_07_p5_bat_ascent":
			if kept_f >= 2 and kept_f < 10:
				_set_actions([&"shapeshift"])
			elif kept_f < 2:
				_set_actions([])
			elif kept_f < 92:
				_set_actions([&"move_up", &"move_right"])
			elif kept_f < 168:
				_set_actions([&"move_up", &"move_left"])
			else:
				_set_actions([&"move_up", &"move_right"])

		"shot_08_p11_prison":
			if kept_f >= 34 and kept_f < 46:
				_set_actions([&"move_right", &"attack"])
			elif kept_f >= 86 and kept_f < 98:
				_set_actions([&"move_right", &"attack"])
			elif kept_f >= 146 and kept_f < 160:
				_set_actions([&"move_right", &"jump"])
			elif kept_f >= 168 and kept_f < 180:
				_set_actions([&"move_right", &"attack"])
			else:
				_set_actions([&"move_right"])

		"shot_09_p16_lake":
			if kept_f == 0:
				_start_trailer_moment(GrandMoments.build_room_entry_moment(cs), 2.0, 0.0)
			_set_actions([])

		"shot_10_p19_forest":
			if kept_f >= 28 and kept_f < 40:
				_set_actions([&"move_right", &"attack"])
			elif kept_f >= 74 and kept_f < 86:
				_set_actions([&"move_right", &"attack"])
			else:
				_set_actions([&"move_right"])

		"shot_11_p22_ice":
			if kept_f == 24:
				_trigger_room_lightning()
			if kept_f >= 40 and kept_f < 52:
				_set_actions([&"move_right", &"attack"])
			elif kept_f >= 78 and kept_f < 90:
				_set_actions([&"move_right", &"attack"])
			else:
				_set_actions([&"move_right"])

		"shot_12_p25_bloodmoon":
			if kept_f == 0:
				_start_trailer_moment(GrandMoments.build_room_entry_moment(cs), 2.35, 0.45)
			if kept_f < 145:
				_set_actions([])
			elif kept_f < 165:
				_set_actions([&"move_right", &"jump"])
			elif kept_f < 192:
				_set_actions([&"move_right"])
			elif kept_f < 208:
				_set_actions([&"move_right", &"attack"])
			else:
				_set_actions([&"move_right"])

		"shot_13_r16_matriarch":
			if kept_f == 0:
				_start_trailer_moment(GrandMoments.boss_matriarch(cs.get_node_or_null("SluiceMatriarchBoss") as Node2D), 2.15, 0.45)
			if kept_f < 132:
				_set_actions([])
			elif kept_f < 170:
				_set_actions([&"move_left"])
			elif kept_f < 184:
				_set_actions([&"move_left", &"attack"])
			elif kept_f < 224:
				_set_actions([&"move_right"])
			elif kept_f < 240:
				_set_actions([&"move_right", &"jump"])
			elif kept_f < 280:
				_set_actions([&"move_left"])
			elif kept_f < 292:
				_set_actions([&"move_left", &"attack"])
			else:
				_set_actions([&"move_left"])

		"shot_14_r15_ratking":
			if kept_f == 0:
				_start_trailer_moment(GrandMoments.boss_ratking(cs.get_node_or_null("RatKingBoss") as Node2D), 2.10, 0.45)
			if kept_f < 128:
				_set_actions([])
			elif kept_f < 140:
				_set_actions([&"ability_cast"])
			elif kept_f < 176:
				_set_actions([&"move_right"])
			elif kept_f < 188:
				_set_actions([&"move_right", &"attack"])
			elif kept_f < 228:
				_set_actions([&"move_left", &"jump"])
			elif kept_f < 276:
				_set_actions([&"move_right"])
			elif kept_f < 288:
				_set_actions([&"move_right", &"attack"])
			else:
				_set_actions([&"move_left"])

		"shot_15_r12_watch_scream":
			var boss15: Node2D = cs.get_node_or_null("HollowShoebillBoss") as Node2D if cs != null else null
			if kept_f == 0:
				_start_trailer_moment(GrandMoments.build_room_entry_moment(cs), 2.20, 0.45)
			elif kept_f == 140 and player != null and player.has_method(&"throw_pebble_dir"):
				var aim: Vector2 = Vector2(0.82, -0.57).normalized()
				if boss15 != null:
					var diff: Vector2 = (boss15.global_position + Vector2(0.0, -96.0)) - (player.global_position + Vector2(0.0, -36.0))
					if diff.length_squared() > 16.0:
						aim = diff.normalized()
				player.call(&"throw_pebble_dir", aim)
			elif kept_f == 210 and boss15 != null and boss15.has_method(&"trigger_sonic_scream_now"):
				boss15.call(&"trigger_sonic_scream_now")
			elif kept_f == 310 and boss15 != null and boss15.has_method(&"trigger_eagle_dive_now"):
				boss15.call(&"trigger_eagle_dive_now")
			if kept_f < 310:
				_set_actions([])
			elif kept_f < 360:
				_set_actions([&"move_left"])
			else:
				_set_actions([&"move_right"])

		"shot_16_r12_sever_p2":
			var boss16: Node = cs.get_node_or_null("HollowShoebillBoss") if cs != null else null
			if kept_f == 60 and boss16 != null and boss16.has_method(&"take_damage"):
				var hp: float = float(boss16.get(&"health"))
				boss16.call(&"take_damage", maxf(hp + 5.0, 260.0))
				_start_trailer_moment(GrandMoments.shoebill_wing_sever(boss16 as Node2D), 2.45, 0.45)
			elif kept_f == 240 and boss16 != null and boss16.has_method(&"trigger_rubble_throw_now"):
				boss16.call(&"trigger_rubble_throw_now")
			if kept_f < 48:
				_set_actions([&"move_right"])
			elif kept_f < 60:
				_set_actions([&"move_right", &"jump", &"attack"])
			elif kept_f < 338:
				_set_actions([])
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
			elif kept_f < 516:
				_set_actions([&"move_right", &"attack"])
			else:
				_set_actions([&"move_right"])

		"shot_17_p13_funeral":
			if kept_f == 86:
				_start_trailer_moment(GrandMoments.p13_funeral_hold(cs), 3.6, 0.0)
			if kept_f < 86 and px < 1760.0:
				_set_actions([&"move_right"])
			else:
				_set_actions([])

		"shot_18_r17_truth":
			if kept_f == 0:
				_start_trailer_moment(GrandMoments.build_room_entry_moment(cs), 3.0, 0.0)
			_set_actions([])


func _notification(what: int) -> void:
	if what == Node.NOTIFICATION_WM_CLOSE_REQUEST:
		push_warning("TRAILER_IGNORED_WM_CLOSE clip=%s frame=%d" % [_clip_name, _frame])


func _process(_delta: float) -> bool:
	_frame += 1
	if not _initialized:
		_initialized = true
		_isolate_environment()
		if String(_spec.get("kind", "card")) == "card":
			_setup_card()
		else:
			_setup_room_overlay()
			_setup_game_state_for_room()
		return false

	var is_card: bool = String(_spec.get("kind", "card")) == "card"
	if not is_card and not _scene_configured and current_scene != null:
		var expected_path: String = "res://scenes/rooms/ch01/%s.tscn" % String(_spec.get("room", "R1"))
		if current_scene.scene_file_path == expected_path:
			_configure_loaded_room()

	var kept_f: int = _frame - WARMUP_FRAMES
	if is_card:
		_update_card(kept_f)
	else:
		_drive_room(kept_f)
		_update_room_overlay(kept_f)

	if _frame >= WARMUP_FRAMES + _keep_frames:
		_release_all_actions()
		print("TRAILER_CLIP_OK clip=%s frames=%d keep=%d" % [_clip_name, _frame, _keep_frames])
		quit(0)
		return true
	return false
