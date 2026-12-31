extends SceneTree
## Phase 5 headless verification harness:
## - Proves all 6 Wave 2 X-Dimension creatures' signature behaviors and safe-Light rules
## - Proves full The Unlit Choir multi-phase fight -> interrupt -> final core -> death ->
##   XDimensionPortal spawn -> jump-through -> x_dim_active == false & sanity == 100.0
## - Proves all 10 modified Ch01 rooms load cleanly and R12 Hollow Shoebill is intact
## Strictly dynamic load()/call()/get(), tick-driven _physics_process, zero await.

const ROOM_EXPECTED: Array[Array] = [
	["res://scenes/rooms/ch01/P6.tscn", "GriefLantern0"],
	["res://scenes/rooms/ch01/P14.tscn", "GraveTender0"],
	["res://scenes/rooms/ch01/P16.tscn", "HollowDiver0"],
	["res://scenes/rooms/ch01/P17.tscn", "BellowsMaw0"],
	["res://scenes/rooms/ch01/P18.tscn", "AshWeaver0"],
	["res://scenes/rooms/ch01/P19.tscn", "AshWeaver0"],
	["res://scenes/rooms/ch01/P21.tscn", "BorrowedFace0"],
	["res://scenes/rooms/ch01/P22.tscn", "HollowDiver0"],
	["res://scenes/rooms/ch01/P23.tscn", "HollowDiver0"],
	["res://scenes/rooms/ch01/P25.tscn", "UnlitChoirBoss"],
]

var _stage: int = 0
var _tick: int = 0
var _fails: Array[String] = []
var _room: Node2D = null
var _player: Node2D = null
var _actor: Node2D = null
var _corpse: Node2D = null
var _gs: Node = null
var _p25_portal: Node2D = null
var _p25_saw_silence: bool = false
var _p25_saw_p2: bool = false
var _p25_saw_p3: bool = false
var _p25_saw_core: bool = false
var _p25_portal_entered: bool = false
var _gl_energy_min: float = 999.0
var _gl_energy_max: float = -1.0
var _gl_burst_seen: bool = false
var _maw_inhale_seen: bool = false
var _diver_preview_seen: bool = false
var _diver_rebound_seen: bool = false
var _diver_rebound_dmg_ok: bool = false
var _corpse_start_x: float = 0.0
var _corpse_dragged_seen: bool = false
var _room_idx: int = 0
var _weaver_pebble_ok: bool = false
var _weaver_cut_ok: bool = false
var _weaver_snare_ok: bool = false
var _face_mimic_ok: bool = false
var _face_delay_ok: bool = false


func _init() -> void:
	pass


func _reset_gs() -> void:
	if _gs == null:
		return
	if _gs.has_method(&"reset_for_new_run"):
		_gs.call(&"reset_for_new_run")
	_gs.set(&"cinematics_suppressed", true)
	_gs.set(&"x_dim_boss_dead", false)
	_gs.set(&"x_dim_portal_open", false)
	if _gs.has_method(&"set_x_dim_active"):
		_gs.call(&"set_x_dim_active", false)
	_gs.set(&"sanity", 100.0)


func _assert(cond: bool, msg: String) -> void:
	if not cond:
		_fails.append(msg)
		push_error("FAIL: " + msg)


func _clear_room() -> void:
	if _room != null and is_instance_valid(_room):
		if _room.get_parent() != null:
			_room.get_parent().remove_child(_room)
		_room.queue_free()
	_room = null
	_player = null
	_actor = null
	_corpse = null


func _make_test_arena(room_size: Vector2 = Vector2(1400.0, 800.0)) -> void:
	_clear_room()
	_room = Node2D.new()
	_room.name = &"TestRoom"
	var ltm_sc: Script = load("res://scripts/systems/light_trail_manager.gd") as Script
	var ltm: Node = ltm_sc.new()
	ltm.name = &"LightTrailManager"
	_room.add_child(ltm)

	var floor_b := StaticBody2D.new()
	floor_b.name = &"Floor"
	var floor_cs := CollisionShape2D.new()
	var floor_r := RectangleShape2D.new()
	floor_r.size = Vector2(room_size.x + 400.0, 80.0)
	floor_cs.shape = floor_r
	floor_cs.position = Vector2(room_size.x * 0.5, 680.0)
	floor_b.add_child(floor_cs)
	_room.add_child(floor_b)

	var pl_scene: PackedScene = load("res://scenes/player.tscn") as PackedScene
	_player = pl_scene.instantiate() as Node2D
	_player.name = &"Player"
	_player.position = Vector2(300.0, 639.0)
	_room.add_child(_player)
	root.add_child(_room)


func _physics_process(_delta: float) -> bool:
	_tick += 1
	match _stage:
		0:
			# Wait 2 frames so autoloads finish mounting into root
			if _tick >= 2:
				_gs = root.get_node_or_null("GameState")
				if _gs == null:
					_assert(false, "GameState autoload missing")
					_finish()
					return true
				_reset_gs()
				_make_test_arena()
				var gl_sc: PackedScene = load("res://scenes/enemies/grief_lantern.tscn") as PackedScene
				_actor = gl_sc.instantiate() as Node2D
				_actor.position = Vector2(460.0, 560.0)
				_room.add_child(_actor)
				_stage = 1
				_tick = 0
		1:
			# GriefLantern: divergence tags, excluded from light_checkpoint, irregular pulse, safe Light, burst
			var gl: Node2D = _actor
			if _tick == 10:
				_assert(not gl.is_in_group(&"light_checkpoint"), "GriefLantern must NOT be in light_checkpoint group")
				_assert(not gl.is_in_group(&"x_dim_portal"), "GriefLantern must NOT be in x_dim_portal group")
				_assert(bool(gl.call(&"is_false_beacon")), "GriefLantern.is_false_beacon() must be true")
				_assert(bool(gl.call(&"is_irregular_pulse")), "GriefLantern.is_irregular_pulse() must be true")
				var tags: PackedStringArray = gl.call(&"get_visual_divergence_tags")
				_assert(tags.size() >= 4, "GriefLantern must expose >= 4 visual divergence tags")
				# Safe Light exclusion check
				var center: Vector2 = _player.global_position + Vector2(0.0, -40.0)
				var safe_r: float = float(_gs.get(&"light_radius_px"))
				_assert(gl.global_position.distance_to(center) >= safe_r - 2.0, "GriefLantern must respect safe Light radius when Light > 0")
			var e: float = float(gl.call(&"get_current_pulse_energy"))
			_gl_energy_min = minf(_gl_energy_min, e)
			_gl_energy_max = maxf(_gl_energy_max, e)
			if _tick == 25:
				_gs.call(&"set_x_dim_active", true)
				_player.set(&"sanity", 0.0)
				_player.global_position = Vector2(gl.global_position.x - 40.0, 639.0)
			if _tick >= 26 and int(gl.call(&"get_burst_count")) >= 1:
				_gl_burst_seen = true
			if _tick >= 120:
				_assert(_gl_energy_max - _gl_energy_min >= 0.35, "GriefLantern pulse energy must vary irregularly (range=%f)" % (_gl_energy_max - _gl_energy_min))
				_assert(_gl_burst_seen, "GriefLantern must fire hostile burst at Zero-Light")
				print("PASS GriefLantern (range=%.2f, burst=%s)" % [_gl_energy_max - _gl_energy_min, str(_gl_burst_seen)])
				_setup_ash_weaver()
				_stage = 2
				_tick = 0
		2:
			# AshWeaver: active threads, snare moving player, melee cut via Area2D, pebble shatter anchor
			var aw: Node2D = _actor
			if _tick == 5:
				_assert(int(aw.call(&"get_active_thread_count")) == 2, "AshWeaver must spawn 2 active threads")
				_assert(int(aw.call(&"get_intact_anchor_count")) == 2, "AshWeaver must spawn 2 intact anchors")
				_gs.call(&"set_x_dim_active", true)
				_player.set(&"sanity", 0.0)
				_player.global_position = aw.global_position + Vector2(-60.0, 52.0)
				_player.set(&"velocity", Vector2(180.0, 0.0))
			if _tick == 20:
				_weaver_snare_ok = int(aw.call(&"get_snare_count")) >= 1
				# Melee cut right thread via real MeleeSlash overlapping ThreadCutArea1
				var slash_sc: Script = load("res://scripts/player/melee_slash.gd") as Script
				var slash: Area2D = slash_sc.new() as Area2D
				slash.set(&"source_player", _player)
				slash.set(&"slash_dir", Vector2.RIGHT)
				slash.global_position = aw.global_position + Vector2(67.0, 23.0)
				_room.add_child(slash)
			if _tick == 35:
				_weaver_cut_ok = int(aw.call(&"get_cut_count")) >= 1
				# Fire real PebbleProjectile at left AnchorNode0
				var anchors: PackedVector2Array = aw.call(&"get_anchor_world_positions")
				var target_anchor: Vector2 = anchors[0]
				var peb_sc: Script = load("res://scripts/player/pebble_projectile.gd") as Script
				var peb: Area2D = peb_sc.new() as Area2D
				peb.set(&"source_player", _player)
				_room.add_child(peb)
				peb.call(&"launch_outgoing", target_anchor + Vector2(-60.0, -4.0), Vector2.RIGHT, 760.0, 15.0)
			if _tick >= 65:
				_weaver_pebble_ok = int(aw.call(&"get_intact_anchor_count")) == 1
				_assert(_weaver_snare_ok, "AshWeaver intact thread must snare moving player")
				_assert(_weaver_cut_ok, "MeleeSlash must sever AshWeaver thread via Area2D activate()")
				_assert(_weaver_pebble_ok, "PebbleProjectile must shatter AshWeaver anchor node (remaining=%d)" % int(aw.call(&"get_intact_anchor_count")))
				print("PASS AshWeaver (snare=%s, cut=%s, pebble_anchor=%s)" % [str(_weaver_snare_ok), str(_weaver_cut_ok), str(_weaver_pebble_ok)])
				_setup_bellows_maw()
				_stage = 3
				_tick = 0
		3:
			# BellowsMaw: dormant Light>0, low_inhale cue, debris fire, escape lane clearance
			var bm: Node2D = _actor
			if _tick == 12:
				_assert(int(bm.call(&"get_fire_count")) == 0, "BellowsMaw must stay dormant at Light > 0")
				_assert(float(bm.call(&"get_escape_lane_clearance_px")) >= 140.0, "BellowsMaw must leave open escape lane >= 140px")
				_gs.call(&"set_x_dim_active", true)
				_player.set(&"sanity", 0.0)
			if bool(bm.call(&"is_inhaling")):
				_maw_inhale_seen = true
			if _tick >= 110:
				_assert(_maw_inhale_seen, "BellowsMaw must enter INHALE_CHARGE (low_inhale) before firing")
				_assert(StringName(bm.call(&"get_last_cue_played")) != &"", "BellowsMaw must play canonical X-Dim cue")
				_assert(int(bm.call(&"get_fire_count")) >= 2, "BellowsMaw must fire compressed debris volley (fired=%d)" % int(bm.call(&"get_fire_count")))
				print("PASS BellowsMaw (inhale=%s, fired=%d, clearance=%.0f)" % [str(_maw_inhale_seen), int(bm.call(&"get_fire_count")), float(bm.call(&"get_escape_lane_clearance_px"))])
				_setup_hollow_diver()
				_stage = 4
				_tick = 0
		4:
			# HollowDiver: passive outside Light, dive preview locked to previous player pos, dive, rebound pause punish dmg
			var hd: Node2D = _actor
			if _tick == 10:
				_assert(not bool(hd.call(&"is_preview_active")), "HollowDiver must not preview dives at Light > 0")
				_gs.call(&"set_x_dim_active", true)
				_player.set(&"sanity", 0.0)
				_player.global_position = Vector2(720.0, 580.0)
			if bool(hd.call(&"is_preview_active")):
				_diver_preview_seen = true
				# Move player away after preview lock to confirm non-homing
				_player.global_position = Vector2(1020.0, 580.0)
			if bool(hd.call(&"is_in_rebound_pause")) and not _diver_rebound_seen:
				_diver_rebound_seen = true
				var hp_before: float = float(hd.get(&"health"))
				hd.call(&"take_damage", 10.0)
				var hp_after: float = float(hd.get(&"health"))
				_diver_rebound_dmg_ok = (hp_before - hp_after) >= 13.5
			if _tick >= 180 or _diver_rebound_seen:
				_assert(_diver_preview_seen, "HollowDiver must show DIVE_PREVIEW path-shadow before diving")
				_assert(int(hd.call(&"get_dive_count")) >= 1, "HollowDiver must execute dive")
				_assert(_diver_rebound_seen, "HollowDiver must enter REBOUND_PAUSE after diving")
				_assert(_diver_rebound_dmg_ok, "HollowDiver must take bonus punish damage during REBOUND_PAUSE")
				print("PASS HollowDiver (preview=%s, rebound=%s, punish=%s)" % [str(_diver_preview_seen), str(_diver_rebound_seen), str(_diver_rebound_dmg_ok)])
				_setup_borrowed_face()
				_stage = 5
				_tick = 0
		5:
			# BorrowedFace: passive mimic pose without attack, delayed copy at Zero-Light
			var bf: Node2D = _actor
			if _tick == 5:
				bf.call(&"record_player_action", &"melee", _player.global_position, 1.0)
				_face_mimic_ok = StringName(bf.call(&"get_mimicked_pose")) == &"melee"
				_assert(int(bf.call(&"get_copied_action_count")) == 0, "BorrowedFace must NOT attack while passive (Light > 0)")
				_gs.call(&"set_x_dim_active", true)
				_player.set(&"sanity", 0.0)
			if _tick == 10:
				bf.call(&"record_player_action", &"jump", _player.global_position, 1.0)
				_assert(int(bf.call(&"get_queued_action_count")) >= 1, "BorrowedFace must queue player action at Zero-Light (got %d)" % int(bf.call(&"get_queued_action_count")))
				_assert(int(bf.call(&"get_copied_action_count")) == 0, "BorrowedFace must NOT execute copied action instantaneously")
			if _tick >= 75:
				_face_delay_ok = int(bf.call(&"get_copied_action_count")) >= 1 and StringName(bf.call(&"get_last_copied_action")) == &"jump"
				_assert(_face_mimic_ok, "BorrowedFace must passively mirror player pose")
				_assert(_face_delay_ok, "BorrowedFace must execute delayed copy of jump action (count=%d, last=%s)" % [int(bf.call(&"get_copied_action_count")), String(bf.call(&"get_last_copied_action"))])
				print("PASS BorrowedFace (mimic=%s, delayed_copy=%s)" % [str(_face_mimic_ok), str(_face_delay_ok)])
				_setup_grave_tender()
				_stage = 6
				_tick = 0
		6:
			# GraveTender: drags consumable_corpse toward nest, releases cleanly if player consumes corpse
			var gt: Node2D = _actor
			if _tick == 10:
				_gs.call(&"set_x_dim_active", true)
				_player.set(&"sanity", 0.0)
			if _tick >= 40 and is_instance_valid(_corpse):
				if bool(gt.call(&"is_dragging_corpse")) and _corpse.global_position.x > _corpse_start_x + 12.0:
					_corpse_dragged_seen = true
			if _tick == 90 and is_instance_valid(_corpse):
				# Simulate player consuming corpse while tender is dragging it
				_corpse.remove_from_group(&"consumable_corpse")
			if _tick >= 102:
				_assert(_corpse_dragged_seen, "GraveTender must drag consumable_corpse toward nest")
				_assert(not bool(gt.call(&"is_dragging_corpse")), "GraveTender must release cleanly when player consumes corpse")
				print("PASS GraveTender (dragged=%s, clean_release=true)" % str(_corpse_dragged_seen))
				_setup_p25_boss()
				_stage = 7
				_tick = 0
		7:
			# Full P25 The Unlit Choir -> XDimensionPortal -> exit Zero-Light (100% Light)
			var boss: Node2D = _actor
			if _tick == 6:
				_assert(int(boss.call(&"get_boss_state")) == 0, "UnlitChoirBoss must be dormant preview at Light > 0 (got %d, x_dim=%s, dead=%s)" % [int(boss.call(&"get_boss_state")), str(_gs.get(&"x_dim_active")), str(_gs.get(&"x_dim_boss_dead"))])
				_assert(int(boss.call(&"get_vulnerable_node_count")) == 3, "UnlitChoirBoss must have 3 vulnerable nodes")
				_gs.call(&"set_x_dim_active", true)
				_player.set(&"sanity", 0.0)
			if _tick == 12:
				if StringName(boss.call(&"get_last_cue_played")) == &"short_silence":
					_p25_saw_silence = true
			if _tick == 65:
				# Drive P1 -> P2 threshold
				boss.call(&"take_damage", 130.0)
				_p25_saw_p2 = int(boss.call(&"get_boss_phase")) == 2
			if _tick == 72:
				# Drive P2 -> P3 repeating pattern
				boss.call(&"take_damage", 110.0)
				_p25_saw_p3 = int(boss.call(&"get_boss_phase")) == 3 and bool(boss.call(&"is_repeating_pattern"))
			if _tick == 78:
				# Interrupt repeating pattern via cyan parry -> final core exposed!
				boss.call(&"trigger_cyan_parry_interrupt")
				_p25_saw_core = bool(boss.call(&"is_final_core_exposed"))
			if _tick == 84:
				# Kill boss during final core exposed window
				boss.call(&"take_damage", 200.0)
			if _tick == 92:
				_assert(_p25_saw_silence, "UnlitChoirBoss must fire short_silence intro cue")
				_assert(_p25_saw_p2, "UnlitChoirBoss must transition to Phase 2")
				_assert(_p25_saw_p3, "UnlitChoirBoss must enter Phase 3 repeating pattern")
				_assert(_p25_saw_core, "Interrupting Phase 3 pattern must expose final core")
				_assert(bool(_gs.get(&"x_dim_boss_dead")), "GameState.x_dim_boss_dead must be true on defeat")
				_assert(bool(_gs.get(&"x_dim_portal_open")), "GameState.x_dim_portal_open must be true on defeat")
				_p25_portal = boss.call(&"get_spawned_portal") as Node2D
				_assert(_p25_portal != null and is_instance_valid(_p25_portal), "XDimensionPortal must spawn on Unlit Choir defeat")
				if _p25_portal != null:
					_player.global_position = _p25_portal.global_position
					_p25_portal.connect(&"portal_entered", func() -> void:
						_p25_portal_entered = true
						_assert(not bool(_gs.get(&"x_dim_active")), "GameState.x_dim_active must be false immediately on portal_entered")
						_assert(is_equal_approx(float(_gs.get(&"sanity")), 100.0), "GameState.sanity must be 100.0 immediately on portal_entered (got %.2f)" % float(_gs.get(&"sanity")))
						_assert(is_equal_approx(float(_player.get(&"sanity")), 100.0), "Player sanity must be 100.0 immediately on portal_entered (got %.2f)" % float(_player.get(&"sanity")))
						_player.set(&"sanity_drain_paused", true)
					)
			if _tick >= 120:
				_assert(_p25_portal_entered, "Jumping/entering XDimensionPortal must trigger portal_entered")
				_assert(not bool(_gs.get(&"x_dim_active")), "GameState.x_dim_active must be false after exiting portal")
				_assert(not bool(_gs.get(&"x_dim_portal_open")), "GameState.x_dim_portal_open must clear after exiting portal")
				print("PASS UnlitChoirBoss + XDimensionPortal (silence=%s, p2=%s, p3=%s, core=%s, exit_100=%s)" % [
					str(_p25_saw_silence), str(_p25_saw_p2), str(_p25_saw_p3), str(_p25_saw_core), str(_p25_portal_entered)
				])
				_reset_gs()
				_clear_room()
				_room_idx = 0
				_stage = 8
				_tick = 0
		8:
			# Verify all 10 room placements load cleanly + R12 Hollow Shoebill untouched
			if _room_idx < ROOM_EXPECTED.size():
				var entry: Array = ROOM_EXPECTED[_room_idx]
				var sc: PackedScene = load(str(entry[0])) as PackedScene
				_assert(sc != null, "Failed to load room " + str(entry[0]))
				if sc != null:
					var inst: Node = sc.instantiate()
					var found: Node = inst.get_node_or_null(str(entry[1]))
					_assert(found != null, "Missing %s in %s" % [str(entry[1]), str(entry[0])])
					inst.queue_free()
				_room_idx += 1
			else:
				var r12_sc: PackedScene = load("res://scenes/rooms/ch01/R12.tscn") as PackedScene
				_assert(r12_sc != null, "R12.tscn failed to load")
				if r12_sc != null:
					var r12: Node = r12_sc.instantiate()
					_assert(r12.get_node_or_null("HollowShoebillBoss") != null, "R12 HollowShoebillBoss must remain intact")
					_assert(r12.get_node_or_null("UnlitChoirBoss") == null, "R12 must NOT contain UnlitChoirBoss")
					r12.queue_free()
				print("PASS Room placements (10/10) & R12 HollowShoebill intact")
				_finish()
				return true
	return false


func _setup_ash_weaver() -> void:
	_reset_gs()
	_make_test_arena()
	var sc: PackedScene = load("res://scenes/enemies/ash_weaver.tscn") as PackedScene
	_actor = sc.instantiate() as Node2D
	_actor.position = Vector2(720.0, 560.0)
	_room.add_child(_actor)


func _setup_bellows_maw() -> void:
	_reset_gs()
	_make_test_arena()
	var sc: PackedScene = load("res://scenes/enemies/bellows_maw.tscn") as PackedScene
	_actor = sc.instantiate() as Node2D
	_actor.position = Vector2(900.0, 560.0)
	_actor.set(&"fire_direction", Vector2(-1.0, 0.0))
	_room.add_child(_actor)


func _setup_hollow_diver() -> void:
	_reset_gs()
	_make_test_arena()
	var sc: PackedScene = load("res://scenes/enemies/hollow_diver.tscn") as PackedScene
	_actor = sc.instantiate() as Node2D
	_actor.position = Vector2(720.0, 220.0)
	_actor.set(&"shaft_top_y", 160.0)
	_actor.set(&"shaft_bottom_y", 600.0)
	_room.add_child(_actor)


func _setup_borrowed_face() -> void:
	_reset_gs()
	_make_test_arena()
	var sc: PackedScene = load("res://scenes/enemies/borrowed_face.tscn") as PackedScene
	_actor = sc.instantiate() as Node2D
	_actor.position = Vector2(720.0, 639.0)
	_room.add_child(_actor)


func _setup_grave_tender() -> void:
	_reset_gs()
	_make_test_arena()
	var sc: PackedScene = load("res://scenes/enemies/grave_tender.tscn") as PackedScene
	_actor = sc.instantiate() as Node2D
	_actor.position = Vector2(740.0, 639.0)
	_actor.set(&"nest_offset", Vector2(180.0, 0.0))
	_room.add_child(_actor)
	var prop_sc: Script = load("res://scripts/puzzles/puzzle_weight_prop.gd") as Script
	_corpse = Node2D.new()
	_corpse.name = &"TestCorpse"
	_corpse.position = Vector2(650.0, 639.0)
	_corpse.add_to_group(&"consumable_corpse")
	_room.add_child(_corpse)
	_corpse_start_x = _corpse.global_position.x
	var _unused = prop_sc


func _setup_p25_boss() -> void:
	_reset_gs()
	_clear_room()
	var sc: PackedScene = load("res://scenes/rooms/ch01/P25.tscn") as PackedScene
	_room = sc.instantiate() as Node2D
	root.add_child(_room)
	_player = _room.get_node_or_null("Player") as Node2D
	_actor = _room.get_node_or_null("UnlitChoirBoss") as Node2D


func _finish() -> void:
	_clear_room()
	if _fails.is_empty():
		print("VERIFY_COMPENDIUM_P5_BOSS: OK (0 failures)")
		quit(0)
	else:
		print("VERIFY_COMPENDIUM_P5_BOSS: FAILED (%d)" % _fails.size())
		for f: String in _fails:
			print("  - " + f)
		quit(1)
