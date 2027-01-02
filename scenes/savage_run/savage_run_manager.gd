class_name SavageRunManager
extends Node
## Isolated Savage Run controller managing sector progression, 2-hit HP override,
## MM:SS.mmm speedrun clock, death counter, < 0.5s instant sector respawn,
## R quick-restart, and HUSK SURVIVED completion summary.
##
## Strictly typed GDScript 2.0, zero coroutines.

signal run_updated
signal sector_changed(sector_index: int, sector_tag: String)
signal player_hits_changed(hits: int, max_hits: int)
signal death_flash_started(quote: String)
signal death_flash_finished
signal run_completed_signal(clear_time_sec: float, deaths: int, rank: String)

const HUD_SCENE: PackedScene = preload("res://scenes/savage_run/savage_run_hud.tscn")

const SAVAGE_MAX_HITS: int = 2
const SAVAGE_IFRAME_SEC: float = 0.6
const DEATH_FLASH_DURATION: float = 0.45
const DEATH_SKIP_MIN_SEC: float = 0.05
const RESTART_HOLD_DURATION: float = 0.55

const RANK_SAVAGE_SEC: float = 300.0
const RANK_SURVIVOR_SEC: float = 600.0

const SECTORS: Array[Dictionary] = [
	{
		"index": 1,
		"id": &"SR_01",
		"tag": "SECTOR 01 // SUNKEN BUNKER",
		"scene": "res://scenes/savage_run/s01_bunker_awakening.tscn",
	},
	{
		"index": 2,
		"id": &"SR_02",
		"tag": "SECTOR 02 // COLLAPSED CISTERN",
		"scene": "res://scenes/savage_run/s02_collapsed_cistern.tscn",
	},
	{
		"index": 3,
		"id": &"SR_03",
		"tag": "SECTOR 03 // RAT KING PIT",
		"scene": "res://scenes/savage_run/s03_rat_king_pit.tscn",
	},
	{
		"index": 4,
		"id": &"SR_04",
		"tag": "SECTOR 04 // LASER FOUNDRY",
		"scene": "res://scenes/savage_run/s04_laser_foundry.tscn",
	},
	{
		"index": 5,
		"id": &"SR_05",
		"tag": "SECTOR 05 // SHATTERED SPIRE",
		"scene": "res://scenes/savage_run/s05_shattered_spire.tscn",
	},
]

var run_active: bool = false
var run_completed: bool = false
var current_sector_index: int = 1
var current_sector_tag: String = "SECTOR 01 // SUNKEN BUNKER"
var run_elapsed_sec: float = 0.0
var sector_elapsed_sec: float = 0.0
var sector_splits: Array[float] = [0.0, 0.0, 0.0, 0.0, 0.0]
var death_count: int = 0
var current_hits: int = SAVAGE_MAX_HITS

var _death_flash_active: bool = false
var _death_flash_timer: float = 0.0
var _restart_hold_timer: float = 0.0
var _saved_gs_max_hearts: int = 5
var _saved_cinematics_suppressed: bool = false
var _has_saved_defaults: bool = false
var _hud: SavageRunHUD = null
var _active_player: PlayerFSM = null
var _active_room: Node = null
var _respawn_pending: bool = false


static func get_existing(tree: SceneTree) -> SavageRunManager:
	if tree == null or tree.root == null:
		return null
	return tree.root.get_node_or_null("SavageRunManager") as SavageRunManager


static func get_or_create(tree: SceneTree) -> SavageRunManager:
	if tree == null or tree.root == null:
		return null
	var existing: SavageRunManager = get_existing(tree)
	if existing != null:
		return existing
	var mgr := SavageRunManager.new()
	mgr.name = &"SavageRunManager"
	tree.root.add_child(mgr)
	return mgr


static func start_new_run(tree: SceneTree) -> SavageRunManager:
	var mgr: SavageRunManager = get_or_create(tree)
	if mgr == null:
		return null
	mgr.begin_fresh_run()
	tree.change_scene_to_file(String(SECTORS[0]["scene"]))
	return mgr


static func ensure_for_sector(tree: SceneTree, sector_idx: int, player: PlayerFSM, room: Node) -> SavageRunManager:
	var mgr: SavageRunManager = get_or_create(tree)
	if mgr == null:
		return null
	mgr.on_sector_entered(sector_idx, player, room)
	return mgr


static func format_time_ms(seconds: float) -> String:
	var clamped: float = maxf(0.0, seconds)
	var total_ms: int = int(floorf(clamped * 1000.0 + 0.5))
	var mins: int = total_ms / 60000
	var secs: int = (total_ms % 60000) / 1000
	var ms: int = total_ms % 1000
	return "%02d:%02d.%03d" % [mins, secs, ms]


static func get_rank_for_time(seconds: float) -> String:
	if seconds <= RANK_SAVAGE_SEC:
		return "SAVAGE"
	if seconds <= RANK_SURVIVOR_SEC:
		return "SURVIVOR"
	return "HUSK"


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_ensure_hud()


func _exit_tree() -> void:
	_restore_campaign_defaults()
	if _hud != null and is_instance_valid(_hud):
		_hud.queue_free()
	_hud = null


func _process(delta: float) -> void:
	if not run_active:
		return

	var raw_delta: float = delta / maxf(Engine.time_scale, 0.0001)
	var tree: SceneTree = get_tree()
	var is_paused: bool = tree != null and tree.paused

	if run_completed:
		_sync_hud(0.0)
		return

	# Master speedrun clock runs continuously across gameplay and death-flash respawns
	# unless explicitly paused via Esc menu.
	if not is_paused:
		run_elapsed_sec += raw_delta
		sector_elapsed_sec += raw_delta

	if _death_flash_active:
		_death_flash_timer += raw_delta
		if _death_flash_timer >= DEATH_FLASH_DURATION:
			_finish_death_flash_and_respawn()
		_sync_hud(0.0)
		return

	if not is_paused and not _respawn_pending:
		var r_held: bool = Input.is_key_pressed(KEY_R)
		if r_held and (Input.is_key_pressed(KEY_SHIFT) or Input.is_key_pressed(KEY_CTRL)):
			_restart_hold_timer = 0.0
			request_quick_restart()
			return
		elif r_held:
			_restart_hold_timer += raw_delta
			if _restart_hold_timer >= RESTART_HOLD_DURATION:
				_restart_hold_timer = 0.0
				request_quick_restart()
				return
		else:
			_restart_hold_timer = 0.0

	var hold_ratio: float = clampf(_restart_hold_timer / RESTART_HOLD_DURATION, 0.0, 1.0)
	_sync_hud(hold_ratio)


func _unhandled_input(event: InputEvent) -> void:
	if not run_active:
		return

	if run_completed:
		if event is InputEventKey:
			var kev: InputEventKey = event as InputEventKey
			if kev.pressed and not kev.echo:
				if kev.keycode == KEY_R:
					request_quick_restart()
					if get_viewport() != null:
						get_viewport().set_input_as_handled()
					return
				elif kev.keycode == KEY_ESCAPE:
					return_to_menu()
					if get_viewport() != null:
						get_viewport().set_input_as_handled()
					return
		return

	if _death_flash_active and _death_flash_timer >= DEATH_SKIP_MIN_SEC:
		var skip: bool = (
			event.is_action_pressed(&"jump")
			or event.is_action_pressed(&"ui_accept")
			or event.is_action_pressed(&"attack")
		)
		if not skip and event is InputEventKey:
			var kev_s: InputEventKey = event as InputEventKey
			if kev_s.pressed and not kev_s.echo and (kev_s.keycode == KEY_SPACE or kev_s.keycode == KEY_ENTER):
				skip = true
		if skip:
			_finish_death_flash_and_respawn()
			if get_viewport() != null:
				get_viewport().set_input_as_handled()
			return

	if event is InputEventKey:
		var k: InputEventKey = event as InputEventKey
		if k.pressed and not k.echo and k.keycode == KEY_F5:
			request_quick_restart()
			if get_viewport() != null:
				get_viewport().set_input_as_handled()


func begin_fresh_run() -> void:
	_capture_campaign_defaults()
	run_active = true
	run_completed = false
	_death_flash_active = false
	_death_flash_timer = 0.0
	_restart_hold_timer = 0.0
	_respawn_pending = false
	current_sector_index = 1
	current_sector_tag = String(SECTORS[0]["tag"])
	run_elapsed_sec = 0.0
	sector_elapsed_sec = 0.0
	sector_splits = [0.0, 0.0, 0.0, 0.0, 0.0]
	death_count = 0
	current_hits = SAVAGE_MAX_HITS
	_reset_shared_gamestate_for_savage(true)
	_ensure_hud()
	if _hud != null:
		_hud.visible = true
		_hud.hide_end_card()
		_hud.hide_death_flash()
		_hud.set_sector(current_sector_index, SECTORS.size(), current_sector_tag)
		_hud.set_hits(SAVAGE_MAX_HITS, SAVAGE_MAX_HITS)
		_hud.set_deaths(death_count)
		_hud.set_clock(0.0)


func on_sector_entered(sector_idx: int, player: PlayerFSM, room: Node) -> void:
	if not run_active:
		begin_fresh_run()

	var clamped_idx: int = clampi(sector_idx, 1, SECTORS.size())
	if clamped_idx > current_sector_index and not _respawn_pending:
		var prev_slot: int = clampi(current_sector_index - 1, 0, sector_splits.size() - 1)
		sector_splits[prev_slot] = sector_elapsed_sec
		sector_elapsed_sec = 0.0

	_respawn_pending = false
	_death_flash_active = false
	_death_flash_timer = 0.0
	current_sector_index = clamped_idx
	current_sector_tag = String(SECTORS[clamped_idx - 1]["tag"])
	_active_player = player
	_active_room = room

	_reset_sector_gamestate(clamped_idx)
	apply_player_rules(player)

	_ensure_hud()
	if _hud != null:
		_hud.visible = true
		_hud.hide_end_card()
		_hud.hide_death_flash()
		_hud.set_sector(current_sector_index, SECTORS.size(), current_sector_tag)
		_hud.set_hits(SAVAGE_MAX_HITS, SAVAGE_MAX_HITS)
		_hud.set_deaths(death_count)
		_hud.set_clock(run_elapsed_sec)
		_hud.set_light_state(100.0, 100.0, false)
	sector_changed.emit(current_sector_index, current_sector_tag)
	run_updated.emit()


func apply_player_rules(player: PlayerFSM) -> void:
	if player == null:
		return
	player.max_hearts = SAVAGE_MAX_HITS
	player.hurt_invuln_duration = SAVAGE_IFRAME_SEC
	player.heal_cost = 9999.0
	player.set_hearts(SAVAGE_MAX_HITS)
	player.set_sanity(100.0)
	current_hits = SAVAGE_MAX_HITS

	var gs: Node = get_node_or_null("/root/GameState")
	if gs != null:
		gs.set(&"max_hearts", SAVAGE_MAX_HITS)
		gs.set(&"hearts", SAVAGE_MAX_HITS)
		gs.set(&"sanity", 100.0)
		gs.set(&"pebbles", maxi(int(gs.get(&"pebbles")), 6))
		gs.set(&"pebble_box_collected", true)

	if not player.hearts_changed.is_connected(_on_player_hearts_changed):
		player.hearts_changed.connect(_on_player_hearts_changed)
	if not player.sanity_changed.is_connected(_on_player_sanity_changed):
		player.sanity_changed.connect(_on_player_sanity_changed)


func notify_player_died() -> void:
	if _death_flash_active or _respawn_pending or run_completed:
		return
	death_count += 1
	current_hits = 0
	_death_flash_active = true
	_death_flash_timer = 0.0

	var quote: String = DeathQuotes.next_quote()
	var ad: Node = get_node_or_null("/root/AudioDirector")
	if ad != null:
		if ad.has_method(&"play_death_toll"):
			ad.call(&"play_death_toll", -2.0)
		if ad.has_method(&"play_psycho"):
			ad.call(&"play_psycho", &"bowed_metal_sting", -5.0)

	var gs: Node = get_node_or_null("/root/GameState")
	if gs != null:
		gs.set(&"death_overlay_active", true)
		if gs.has_method(&"emit_hyperglitch"):
			gs.call(&"emit_hyperglitch", 0.85)

	if _hud != null:
		_hud.set_hits(0, SAVAGE_MAX_HITS)
		_hud.set_deaths(death_count)
		_hud.show_death_flash(quote)

	death_flash_started.emit(quote)


func skip_death_flash() -> void:
	if _death_flash_active:
		_finish_death_flash_and_respawn()


func is_death_flash_active() -> bool:
	return _death_flash_active


func complete_run() -> void:
	if run_completed:
		return
	run_completed = true
	_death_flash_active = false
	var last_idx: int = clampi(current_sector_index - 1, 0, sector_splits.size() - 1)
	sector_splits[last_idx] = sector_elapsed_sec

	var rank: String = get_rank_for_time(run_elapsed_sec)
	if _active_player != null and is_instance_valid(_active_player):
		_active_player.sanity_drain_paused = true
		_active_player.velocity = Vector2.ZERO
		_active_player.set_physics_process(false)

	var ad: Node = get_node_or_null("/root/AudioDirector")
	if ad != null and ad.has_method(&"play_sfx"):
		ad.call(&"play_sfx", &"shrine_vigil_chime", -3.0, 0.02)

	if _hud != null:
		_hud.show_end_card(run_elapsed_sec, death_count, rank, sector_splits, SECTORS)

	run_completed_signal.emit(run_elapsed_sec, death_count, rank)


func request_quick_restart() -> void:
	var tree: SceneTree = get_tree()
	if tree == null:
		return
	tree.paused = false
	begin_fresh_run()
	tree.change_scene_to_file(String(SECTORS[0]["scene"]))


func return_to_menu() -> void:
	var tree: SceneTree = get_tree()
	if tree != null:
		tree.paused = false
	run_active = false
	run_completed = false
	_death_flash_active = false
	_respawn_pending = false
	_restore_campaign_defaults()
	if _hud != null:
		_hud.visible = false
		_hud.hide_end_card()
		_hud.hide_death_flash()
	var gs: Node = get_node_or_null("/root/GameState")
	if gs != null and gs.has_method(&"return_to_title"):
		gs.call(&"return_to_title")
	elif tree != null:
		tree.change_scene_to_file("res://scenes/ui/title_screen.tscn")


func _finish_death_flash_and_respawn() -> void:
	if not _death_flash_active:
		return
	_death_flash_active = false
	_death_flash_timer = 0.0
	_respawn_pending = true
	if _hud != null:
		_hud.hide_death_flash()
	var gs: Node = get_node_or_null("/root/GameState")
	if gs != null:
		gs.set(&"death_overlay_active", false)
	_reset_sector_gamestate(current_sector_index)
	death_flash_finished.emit()
	var tree: SceneTree = get_tree()
	if tree != null:
		var sector_scene: String = String(SECTORS[clampi(current_sector_index - 1, 0, SECTORS.size() - 1)]["scene"])
		tree.paused = false
		tree.change_scene_to_file(sector_scene)


func _on_player_hearts_changed(new_hearts: int, max_hearts_val: int) -> void:
	var prev_hits: int = current_hits
	current_hits = maxi(0, new_hearts)
	if _hud != null:
		_hud.set_hits(current_hits, maxi(1, max_hearts_val))
		if current_hits == 1 and prev_hits > 1:
			_hud.trigger_hit_shatter()
			if _active_room != null and is_instance_valid(_active_room):
				if _active_room.has_method(&"add_camera_trauma"):
					_active_room.call(&"add_camera_trauma", 0.52)
				if _active_room.has_method(&"trigger_hyperglitch"):
					_active_room.call(&"trigger_hyperglitch", 0.65, true)
	player_hits_changed.emit(current_hits, max_hearts_val)


func _on_player_sanity_changed(cur_sanity: float, max_san: float) -> void:
	if _hud != null:
		var gs: Node = get_node_or_null("/root/GameState")
		var xdim: bool = gs != null and bool(gs.get(&"x_dim_active"))
		_hud.set_light_state(cur_sanity, max_san, xdim)


func _sync_hud(restart_hold_ratio: float) -> void:
	if _hud == null:
		return
	_hud.set_clock(run_elapsed_sec)
	_hud.set_deaths(death_count)
	_hud.set_restart_hold(restart_hold_ratio)
	if _active_player != null and is_instance_valid(_active_player):
		var gs: Node = get_node_or_null("/root/GameState")
		var xdim: bool = gs != null and bool(gs.get(&"x_dim_active"))
		_hud.set_light_state(_active_player.sanity, _active_player.max_sanity, xdim)
		var sc: Node = _active_player.get_shapeshift_controller()
		var stored_form: StringName = StringName(gs.get(&"last_consumed_form")) if gs != null else &""
		var active_form: StringName = &""
		var t_left: float = 0.0
		var cd_left: float = 0.0
		if sc != null:
			active_form = StringName(sc.get(&"active_form"))
			t_left = float(sc.get(&"form_time_remaining"))
			cd_left = float(sc.get(&"transform_cooldown_remaining"))
		var pebbles_val: int = int(gs.get(&"pebbles")) if gs != null else 0
		_hud.set_combat_telemetry(stored_form, active_form, t_left, cd_left, pebbles_val, _active_player._last_nearby_corpse_type)


func _ensure_hud() -> void:
	if _hud != null and is_instance_valid(_hud):
		return
	if HUD_SCENE != null:
		_hud = HUD_SCENE.instantiate() as SavageRunHUD
	else:
		_hud = SavageRunHUD.new()
	_hud.name = &"SavageRunHUD"
	_hud.restart_requested.connect(request_quick_restart)
	_hud.menu_requested.connect(return_to_menu)
	add_child(_hud)


func _capture_campaign_defaults() -> void:
	if _has_saved_defaults:
		return
	var gs: Node = get_node_or_null("/root/GameState")
	if gs != null:
		_saved_gs_max_hearts = int(gs.get(&"max_hearts"))
		_saved_cinematics_suppressed = bool(gs.get(&"cinematics_suppressed"))
		_has_saved_defaults = true


func _restore_campaign_defaults() -> void:
	if not _has_saved_defaults:
		return
	var gs: Node = get_node_or_null("/root/GameState")
	if gs != null:
		gs.set(&"max_hearts", _saved_gs_max_hearts)
		gs.set(&"hearts", _saved_gs_max_hearts)
		gs.set(&"cinematics_suppressed", _saved_cinematics_suppressed)
		gs.set(&"death_overlay_active", false)
		if gs.has_method(&"set_x_dim_active"):
			gs.call(&"set_x_dim_active", false)
	_has_saved_defaults = false


func _reset_shared_gamestate_for_savage(full_reset: bool) -> void:
	var gs: Node = get_node_or_null("/root/GameState")
	if gs == null:
		return
	gs.set(&"cinematics_suppressed", true)
	gs.set(&"death_overlay_active", false)
	gs.set(&"max_hearts", SAVAGE_MAX_HITS)
	gs.set(&"hearts", SAVAGE_MAX_HITS)
	gs.set(&"sanity", 100.0)
	gs.set(&"max_sanity", 100.0)
	gs.set(&"x_dim_portal_open", false)
	if gs.has_method(&"set_x_dim_active"):
		gs.call(&"set_x_dim_active", false)
	if full_reset:
		gs.set(&"last_consumed_form", &"")
		gs.set(&"pebbles", 6)
		gs.set(&"pebble_box_collected", true)
		gs.set(&"rat_king_dead", false)
		gs.set(&"seal_burrow", false)
		gs.set(&"r12_boss_dead", false)
		gs.set(&"p10_miniboss_dead", false)
		gs.set(&"x_dim_boss_dead", false)
		gs.set(&"chapter01_complete", false)
		var fdict: Dictionary = gs.get(&"flags") as Dictionary
		if fdict != null:
			for key_v: Variant in fdict.keys():
				var ks: String = String(key_v)
				if ks.begins_with("sr_"):
					gs.call(&"set_flag", StringName(ks), false)


func _reset_sector_gamestate(sector_idx: int) -> void:
	var gs: Node = get_node_or_null("/root/GameState")
	if gs == null:
		return
	gs.set(&"cinematics_suppressed", true)
	gs.set(&"death_overlay_active", false)
	gs.set(&"max_hearts", SAVAGE_MAX_HITS)
	gs.set(&"hearts", SAVAGE_MAX_HITS)
	gs.set(&"sanity", 100.0)
	gs.set(&"x_dim_portal_open", false)
	if gs.has_method(&"set_x_dim_active"):
		gs.call(&"set_x_dim_active", false)
	gs.set(&"last_consumed_form", &"")
	gs.set(&"pebbles", maxi(int(gs.get(&"pebbles")), 6))
	gs.set(&"pebble_box_collected", true)
	# Clear sector-specific boss/gate flags so sector resets cleanly on death.
	if sector_idx == 2:
		for f: StringName in [&"sr_s2_bat_open", &"sr_s2_mole_open"]:
			gs.call(&"set_flag", f, false)
		var pickups: Dictionary = gs.get(&"pickup_ids_taken") as Dictionary
		if pickups != null:
			pickups.erase("sr_s2_light_1")
			pickups.erase("sr_s2_light_2")
	elif sector_idx == 3:
		gs.set(&"rat_king_dead", false)
		gs.set(&"seal_burrow", false)
	elif sector_idx == 4:
		gs.set(&"p10_miniboss_dead", false)
		gs.call(&"set_flag", &"sr_s4_bulkhead", false)
		gs.call(&"set_flag", &"sr_s4_exit_open", false)
	elif sector_idx == 5:
		gs.set(&"r12_boss_dead", false)
		gs.set(&"x_dim_boss_dead", false)
