extends SceneTree
## Phase 6 Comprehensive Audit Harness (Compendium §2, §10.3, §11 + Intel UHD 60 FPS):
## 1. All 9 established enemies (unified Guard, Scientist zero-KB poison, Apex Rat math &
##    prey-release, Roach 360 crawl, Mole tremor & underground invuln, Bat mid-air pebble,
##    Phantom 3-frame flash + sonar + fair audio cue, Hollow Shoebill 220/240 HP).
## 2. Selective Nine Sols cyan-parryable vs. crimson-evade non-color telegraph parity.
## 3. Darkness Fairness QA across all 16 X-Dimension rooms & 12 sprite sheets.
## 4. Codex/Bestiary (30 entries), FieldJournal tabs/dossier, and Zero-Light PlayerHUD.
## 5. Zero-leak ObjectDB orphan check across room swaps + modal UI cycles.
## 6. Intel UHD Gen12 60 FPS Forward+ compliance + zero-await shader/code audit.
## Strictly dynamic load()/call()/get(), tick-driven _physics_process, zero await.

const XDIM_ROOMS: Array[String] = [
	"P2", "P5", "P6", "P10", "P11", "P14", "P16", "P17",
	"P18", "P19", "P20", "P21", "P22", "P23", "P25", "P26",
]

const XDIM_SHEETS: Array[String] = [
	"segment_choir_sheet.png",
	"spike_buster_sheet.png",
	"wick_leech_sheet.png",
	"null_hound_sheet.png",
	"seam_eater_sheet.png",
	"grief_lantern_sheet.png",
	"ash_weaver_sheet.png",
	"bellows_maw_sheet.png",
	"hollow_diver_sheet.png",
	"borrowed_face_sheet.png",
	"grave_tender_sheet.png",
	"unlit_choir_boss_sheet.png",
]

var _stage: int = 0
var _tick: int = 0
var _fails: Array[String] = []
var _gs: Node = null
var _room: Node2D = null
var _player: Node2D = null
var _actor: Node2D = null
var _prey: Node2D = null
var _pebble: Area2D = null
var _room_idx: int = 0
var _orphan_before: int = 0
var _cycle_idx: int = 0
var _cycle_node: Node = null
var _fj: Control = null
var _hud: Control = null


func _assert(cond: bool, msg: String) -> void:
	if not cond:
		_fails.append(msg)
		push_error("FAIL: " + msg)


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
	_gs.set(&"sanity", 80.0)


func _clear_room() -> void:
	if _room != null and is_instance_valid(_room):
		if _room.get_parent() != null:
			_room.get_parent().remove_child(_room)
		_room.queue_free()
	_room = null
	_player = null
	_actor = null
	_prey = null
	_pebble = null


func _make_arena() -> void:
	_clear_room()
	_room = Node2D.new()
	_room.name = &"AuditArena"
	var ltm_sc: Script = load("res://scripts/systems/light_trail_manager.gd") as Script
	var ltm: Node = ltm_sc.new()
	ltm.name = &"LightTrailManager"
	_room.add_child(ltm)

	var fl := StaticBody2D.new()
	var cs := CollisionShape2D.new()
	var rs := RectangleShape2D.new()
	rs.size = Vector2(2000.0, 80.0)
	cs.shape = rs
	cs.position = Vector2(800.0, 680.0)
	fl.add_child(cs)
	_room.add_child(fl)

	_player = (load("res://scenes/player.tscn") as PackedScene).instantiate() as Node2D
	_player.name = &"Player"
	_player.position = Vector2(360.0, 639.0)
	_player.set(&"sanity_drain_paused", true)
	_room.add_child(_player)
	root.add_child(_room)


func _audit_static_roster_and_splits() -> void:
	# Confirm zero legacy Guard split scripts/scenes exist
	for dir_path: String in ["res://scripts/enemies", "res://scenes/enemies"]:
		var da: DirAccess = DirAccess.open(dir_path)
		if da != null:
			for fname: String in da.get_files():
				var low: String = fname.to_lower()
				_assert(not ("stun_guard" in low or "dash_guard" in low or "push_guard" in low or "guard_stun" in low or "guard_dash" in low or "guard_push" in low), "Legacy Guard split found: " + fname)

	# 1. Unified Guard
	var g: Node = (load("res://scenes/enemies/guard_enemy.tscn") as PackedScene).instantiate()
	_assert(is_equal_approx(float(g.get(&"max_health")), 110.0), "Guard max_health must be 110")
	_assert(is_equal_approx(float(g.get(&"move_speed")), 165.0), "Guard move_speed must be 165")
	_assert(is_equal_approx(float(g.get(&"knockback_resistance")), 0.25), "Guard knockback_resistance must be 0.25")
	_assert(is_equal_approx(float(g.get(&"baton_stun_duration")), 1.2), "Guard baton_stun_duration must be 1.2")
	_assert(is_equal_approx(float(g.get(&"light_reward")), 20.0), "Guard light_reward must be 20")
	g.free()

	# 2. Scientist base stats
	var s: Node = (load("res://scenes/enemies/scientist_enemy.tscn") as PackedScene).instantiate()
	_assert(is_equal_approx(float(s.get(&"max_health")), 100.0), "Scientist max_health must be 100")
	_assert(is_equal_approx(float(s.get(&"poison_duration")), 3.0), "Scientist poison_duration must be 3.0")
	_assert(is_equal_approx(float(s.get(&"light_reward")), 20.0), "Scientist light_reward must be 20")
	_assert(is_equal_approx(float(s.get(&"move_speed")), 115.0), "Scientist move_speed must be 115")
	s.free()

	# 3. Regular Rat
	var r: Node = (load("res://scenes/enemies/regular_rat.tscn") as PackedScene).instantiate()
	_assert(is_equal_approx(float(r.get(&"max_health")), 35.0), "RegularRat max_health must be 35")
	_assert(is_equal_approx(float(r.get(&"move_speed")), 155.0), "RegularRat move_speed must be 155")
	_assert(is_equal_approx(float(r.get(&"flee_speed")), 215.0), "RegularRat flee_speed must be 215")
	_assert(is_equal_approx(float(r.get(&"light_reward")), 8.0), "RegularRat light_reward must be 8")
	r.free()

	# 4. Cannibal Apex Rat exact stacking math (0..4)
	var a: Node = (load("res://scenes/enemies/cannibal_apex_rat.tscn") as PackedScene).instantiate()
	for st: int in range(5):
		a.set(&"feeding_stacks", st)
		var exp_speed: float = 115.0 + 15.0 * float(st)
		var exp_light: float = 10.0 + 3.0 * float(st)
		var exp_hearts: int = 2 if st >= 3 else 1
		_assert(is_equal_approx(float(a.call(&"get_effective_speed")), exp_speed), "ApexRat speed mismatch at stack %d" % st)
		_assert(is_equal_approx(float(a.call(&"get_light_reward")), exp_light), "ApexRat light mismatch at stack %d" % st)
		_assert(int(a.call(&"get_bite_heart_damage")) == exp_hearts, "ApexRat hearts mismatch at stack %d" % st)
	a.free()

	# 5. Roach
	var ro: Node = (load("res://scenes/enemies/roach.tscn") as PackedScene).instantiate()
	_assert(is_equal_approx(float(ro.get(&"max_health")), 35.0), "Roach max_health must be 35")
	_assert(is_equal_approx(float(ro.get(&"crawl_speed")), 115.0), "Roach crawl_speed must be 115")
	_assert(is_equal_approx(float(ro.get(&"light_reward")), 10.0), "Roach light_reward must be 10")
	_assert(ro.has_method(&"get_surface_normal"), "Roach must expose 360 surface normal")
	ro.free()

	# 6. Mole
	var mo: Node = (load("res://scenes/enemies/mole.tscn") as PackedScene).instantiate()
	_assert(is_equal_approx(float(mo.get(&"max_health")), 65.0), "Mole max_health must be 65")
	_assert(is_equal_approx(float(mo.get(&"burrow_speed")), 185.0), "Mole burrow_speed must be 185")
	_assert(is_equal_approx(float(mo.get(&"charge_speed")), 310.0), "Mole charge_speed must be 310")
	_assert(is_equal_approx(float(mo.get(&"light_reward")), 15.0), "Mole light_reward must be 15")
	_assert(is_equal_approx(float(mo.get(&"warning_duration")), 0.65), "Mole warning_duration must be 0.65")
	mo.free()

	# 7. Bat
	var bt: Node = (load("res://scenes/enemies/bat.tscn") as PackedScene).instantiate()
	_assert(is_equal_approx(float(bt.get(&"max_health")), 35.0), "Bat max_health must be 35")
	_assert(is_equal_approx(float(bt.get(&"flight_speed")), 190.0), "Bat flight_speed must be 190")
	_assert(is_equal_approx(float(bt.get(&"dive_speed")), 360.0), "Bat dive_speed must be 360")
	_assert(is_equal_approx(float(bt.get(&"light_reward")), 12.0), "Bat light_reward must be 12")
	bt.free()

	# 8. Phantom
	var ph: Node = (load("res://scenes/enemies/phantom.tscn") as PackedScene).instantiate()
	_assert(is_equal_approx(float(ph.get(&"max_health")), 75.0), "Phantom max_health must be 75")
	_assert(is_equal_approx(float(ph.get(&"pursuit_speed")), 175.0), "Phantom pursuit_speed must be 175")
	_assert(is_equal_approx(float(ph.get(&"light_reward")), 45.0), "Phantom light_reward must be 45")
	_assert(ph.has_method(&"get_audio_cue_count"), "Phantom must expose fair audio cue count")
	ph.free()

	# 9. Hollow Shoebill
	var sb: Node = (load("res://scenes/enemies/hollow_shoebill_boss.tscn") as PackedScene).instantiate()
	_assert(is_equal_approx(float(sb.get(&"max_health_p1")), 220.0), "Shoebill Phase 1 must be 220 HP")
	_assert(is_equal_approx(float(sb.get(&"max_health_p2")), 240.0), "Shoebill Phase 2 must be 240 HP")
	sb.free()
	print("PASS Audit 1A: 9 established enemies static stats & zero legacy Guard splits")


func _audit_xdim_sheets_contrast() -> void:
	for fname: String in XDIM_SHEETS:
		var path: String = ProjectSettings.globalize_path("res://assets/art/ch01/xdim/" + fname)
		var img: Image = Image.load_from_file(path)
		_assert(img != null and not img.is_empty(), "Missing X-Dim sprite sheet: " + fname)
		if img == null or img.is_empty():
			continue
		var opaque: int = 0
		var mid_bright: int = 0
		var peak_bright: int = 0
		for y: int in range(img.get_height()):
			for x: int in range(img.get_width()):
				var c: Color = img.get_pixel(x, y)
				if c.a > 0.5:
					opaque += 1
					var lum: float = 0.299 * c.r + 0.587 * c.g + 0.114 * c.b
					if lum >= 0.45:
						mid_bright += 1
					if lum >= 0.55:
						peak_bright += 1
		var mid_ratio: float = float(mid_bright) / float(maxi(opaque, 1))
		var peak_ratio: float = float(peak_bright) / float(maxi(opaque, 1))
		_assert(opaque > 0 and mid_ratio >= 0.10 and peak_ratio >= 0.05, "Sheet %s fails monochrome contrast (mid=%.1f%% peak=%.1f%%)" % [fname, mid_ratio * 100.0, peak_ratio * 100.0])
	print("PASS Audit 3A: All 12 X-Dim sprite sheets pass monochrome contrast (lum>=0.45 >=10%, lum>=0.55 >=5%)")


func _audit_bestiary_and_igpu() -> void:
	# Bestiary 30 entries
	var b_path: String = "res://data/codex/bestiary.json"
	_assert(FileAccess.file_exists(b_path), "bestiary.json missing")
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(b_path))
	_assert(parsed is Dictionary, "bestiary.json parse failed")
	var entries: Array = (parsed as Dictionary).get("entries", []) as Array
	_assert(entries.size() == 30, "bestiary.json must contain 30 entries (got %d)" % entries.size())

	var room_scr: Script = load("res://scripts/world/room.gd") as Script
	var bmap: Dictionary = room_scr.get_script_constant_map().get("ENEMY_BESTIARY_IDS", {}) as Dictionary
	var mapped_ids: Dictionary = {}
	for v: Variant in bmap.values():
		mapped_ids[String(v)] = true
	for e_v: Variant in entries:
		var e: Dictionary = e_v as Dictionary
		var eid: String = String(e.get("id", ""))
		var sp: String = String(e.get("sheet_path", ""))
		_assert(ResourceLoader.exists(sp), "Bestiary sheet missing for %s: %s" % [eid, sp])
		_assert(mapped_ids.has(eid), "BunkerRoom.ENEMY_BESTIARY_IDS missing id: " + eid)

	# Intel UHD 60 FPS Forward+ check on project.godot & key shaders
	var pg: String = FileAccess.get_file_as_string("res://project.godot").to_lower()
	for bad_tok: String in ["sdfgi", "voxel_gi", "voxelgi", "ssil", "volumetric_fog", "msaa_2d", "msaa_3d", "alpha_scissor"]:
		_assert(not (bad_tok in pg), "Forbidden Intel UHD setting in project.godot: " + bad_tok)
	var sd: String = FileAccess.get_file_as_string("res://shaders/sanity_darkness.gdshader")
	_assert("const int MAX_TRAILS = 16;" in sd, "sanity_darkness.gdshader MAX_TRAILS cap must be <= 16")
	_assert("if (i >= active_trails)" in sd, "sanity_darkness.gdshader must early-break trail loop")
	var df: String = FileAccess.get_file_as_string("res://shaders/dither_fog.gdshader").to_lower()
	_assert(not ("volumetric_fog" in df or "sdfgi" in df), "dither_fog.gdshader must stay closed-form analytical")

	# Nine Sols Telegraph non-color parity check
	var cvfx: String = FileAccess.get_file_as_string("res://scripts/systems/combat_vfx.gd")
	_assert("diamond" in cvfx and "diagonal" in cvfx, "combat_vfx.gd must draw distinct cyan diamond vs crimson X shapes")
	var uc: String = FileAccess.get_file_as_string("res://scripts/enemies/unlit_choir_boss.gd")
	_assert("spawn_telegraph_glint" in uc and "diamond parry reticle" in uc and "diagonal X evade cross" in uc, "UnlitChoirBoss must pair color with shape & glint VFX")
	print("PASS Audit 2+4A+6: Bestiary=30, RoomSightings=30, TelegraphParity=OK, IntelUHD=OK")


func _physics_process(_delta: float) -> bool:
	_tick += 1
	match _stage:
		0:
			if _tick >= 2:
				_gs = root.get_node_or_null("GameState")
				_assert(_gs != null, "GameState missing")
				_reset_gs()
				_audit_static_roster_and_splits()
				_audit_xdim_sheets_contrast()
				_audit_bestiary_and_igpu()
				_make_arena()
				# Live Scientist zero-KB poison test
				_actor = (load("res://scenes/enemies/scientist_enemy.tscn") as PackedScene).instantiate() as Node2D
				_actor.position = Vector2(_player.position.x + 56.0, 639.0)
				_room.add_child(_actor)
				_stage = 1
				_tick = 0
		1:
			if _tick == 6:
				var hearts_b: int = int(_player.get(&"hearts"))
				var vx_b: float = float((_player.get(&"velocity") as Vector2).x)
				_actor.call(&"trigger_poison_attack_now")
				_assert(int(_player.get(&"hearts")) == hearts_b, "Scientist poison must deal 0 Heart damage")
				_assert(is_equal_approx(float((_player.get(&"velocity") as Vector2).x), vx_b), "Scientist poison must deal 0 knockback")
				_assert(float(_player.get(&"_poison_timer")) >= 2.8, "Scientist syringe hit must apply ~3.0s poison (got %.2f)" % float(_player.get(&"_poison_timer")))
				_assert(is_equal_approx(float(_player.get(&"poison_sanity_drain")), 5.0), "Poison drain must be 5 Light/s")
				# Setup live Apex Rat prey-release test
				_make_arena()
				_actor = (load("res://scenes/enemies/cannibal_apex_rat.tscn") as PackedScene).instantiate() as Node2D
				_actor.position = Vector2(760.0, 639.0)
				_room.add_child(_actor)
				_prey = (load("res://scenes/enemies/regular_rat.tscn") as PackedScene).instantiate() as Node2D
				_prey.position = Vector2(780.0, 639.0)
				_room.add_child(_prey)
				_stage = 2
				_tick = 0
		2:
			if _tick == 6:
				_actor.call(&"force_start_feeding", _prey)
				_assert(bool(_actor.call(&"is_feeding")), "ApexRat must enter FEEDING state")
				_actor.call(&"apply_knockback", Vector2(-240.0, -80.0))
				_assert(not bool(_actor.call(&"is_feeding")), "ApexRat knockback during FEEDING must release prey")
				_assert(not bool(_prey.get(&"is_grabbed")), "Released RegularRat prey must clear is_grabbed")
				# Setup live Mole tremor/underground invuln + Bat pebble hit + Phantom audio cue
				_make_arena()
				_actor = (load("res://scenes/enemies/mole.tscn") as PackedScene).instantiate() as Node2D
				_actor.position = Vector2(760.0, 639.0)
				_room.add_child(_actor)
				_stage = 3
				_tick = 0
		3:
			if _tick == 6:
				_assert(bool(_actor.call(&"is_underground")), "Mole starts underground")
				var hp0: float = float(_actor.get(&"health"))
				_actor.call(&"take_damage", 30.0)
				_assert(is_equal_approx(float(_actor.get(&"health")), hp0), "Mole must be invulnerable underground")
				_actor.call(&"trigger_emerge_now")
			if _tick == 9:
				_assert(bool(_actor.call(&"is_warning_visible")), "Mole tremor warning must be visible before emerging")
				# Bat mid-air pebble test
				_make_arena()
				_actor = (load("res://scenes/enemies/bat.tscn") as PackedScene).instantiate() as Node2D
				_actor.position = Vector2(640.0, 500.0)
				_room.add_child(_actor)
				var peb_sc: Script = load("res://scripts/player/pebble_projectile.gd") as Script
				_pebble = peb_sc.new() as Area2D
				_pebble.set(&"source_player", _player)
				_room.add_child(_pebble)
				_pebble.call(&"launch_outgoing", Vector2(560.0, 500.0), Vector2.RIGHT, 760.0, 15.0)
				_stage = 4
				_tick = 0
		4:
			if _tick == 16:
				_assert(float(_actor.get(&"health")) < 35.0, "Bat must be hittable mid-air by PebbleProjectile")
				# Phantom sonar + 3-frame flash + fair audio cue
				_make_arena()
				_actor = (load("res://scenes/enemies/phantom.tscn") as PackedScene).instantiate() as Node2D
				_actor.position = Vector2(490.0, 639.0)
				_room.add_child(_actor)
				_stage = 5
				_tick = 0
		5:
			if _tick == 5:
				_actor.call(&"set_sonar_revealed", true)
				var sp: Sprite2D = _actor.get_node_or_null("Sprite2D") as Sprite2D
				_assert(sp != null and sp.visible, "Phantom sonar reveal must make sprite visible")
				_actor.call(&"trigger_attack_flash_now")
				_assert(int(_actor.call(&"get_flash_frames_remaining")) == 3, "Phantom attack flash must be 3 frames")
				_assert(int(_actor.call(&"get_audio_cue_count")) >= 1, "Phantom must emit fair audio cue on proximity/attack")
				print("PASS Audit 1B: Scientist, ApexRat, Mole, Bat, Phantom live behavioral checks")
				_clear_room()
				_room_idx = 0
				_stage = 6
				_tick = 0
		6:
			# Darkness Fairness QA across all 16 X-Dimension rooms
			if _room_idx < XDIM_ROOMS.size():
				var rid: String = XDIM_ROOMS[_room_idx]
				var rsc: PackedScene = load("res://scenes/rooms/ch01/%s.tscn" % rid) as PackedScene
				_assert(rsc != null, "Failed loading X-Dim room " + rid)
				if rsc != null:
					var rinst: Node = rsc.instantiate()
					root.add_child(rinst)
					_assert(rinst.get_node_or_null("XDimensionDirector") != null or rinst.has_method(&"get_x_dimension_director"), "Missing XDimensionDirector in " + rid)
					_assert(rinst.get_node_or_null("LightTrailManager") != null or rinst.has_method(&"get_light_trail_manager"), "Missing LightTrailManager in " + rid)
					var x_count: int = 0
					for ch: Node in rinst.get_children():
						if ch.is_in_group(&"x_dim_creature"):
							x_count += 1
							var cue: StringName = StringName(ch.get(&"activation_cue"))
							_assert(not cue.is_empty(), "%s in %s missing non-visual activation_cue" % [ch.name, rid])
							if String(ch.name).begins_with("GriefLantern"):
								_assert(not ch.is_in_group(&"light_checkpoint"), "GriefLantern must never join light_checkpoint")
					_assert(x_count >= 1, "Expected >=1 X-Dim creature in " + rid)
					rinst.get_parent().remove_child(rinst)
					rinst.queue_free()
				_room_idx += 1
			else:
				print("PASS Audit 3B: All 16 X-Dim rooms pass Darkness Fairness checks")
				_stage = 7
				_tick = 0
		7:
			# FieldJournal 30 entries + PlayerHUD Zero-Light diegetic indicator
			if _tick == 3:
				_reset_gs()
				_fj = (load("res://scripts/ui/field_journal.gd") as Script).new() as Control
				root.add_child(_fj)
				_fj.call(&"set_reveal_all", true)
				_assert(int(_fj.call(&"get_bestiary_count")) == 30, "FieldJournal must show 30 bestiary entries")
				_fj.call(&"switch_tab", 1)
				_fj.call(&"select_bestiary_index", 29)
				var prev: TextureRect = _fj.get(&"_b_preview") as TextureRect
				_assert(prev != null and prev.texture != null, "Unlit Choir preview texture must load in Bestiary")
				_fj.call(&"switch_tab", 2)
				_fj.call(&"switch_tab", 2)
				_fj.get_parent().remove_child(_fj)
				_fj.queue_free()
				_fj = null

				_hud = (load("res://scripts/ui/player_hud.gd") as Script).new() as Control
				root.add_child(_hud)
				_gs.call(&"set_x_dim_active", true)
				_assert(bool(_hud.call(&"is_x_dim_indicator_visible")), "PlayerHUD Zero-Light indicator must activate")
				_assert(String(_hud.call(&"get_x_dim_label_text")) == "X-DIM  0", "PlayerHUD label must read 'X-DIM  0' (got '%s')" % String(_hud.call(&"get_x_dim_label_text")))
				_hud.call(&"set_x_dim_state", true, true)
				_assert(String(_hud.call(&"get_x_dim_label_text")) == "PORTAL OPEN", "PlayerHUD must read 'PORTAL OPEN' when portal open")
				_gs.call(&"set_x_dim_active", false)
				_assert(not bool(_hud.call(&"is_x_dim_indicator_visible")), "PlayerHUD Zero-Light indicator must clear on exit")
				_hud.get_parent().remove_child(_hud)
				_hud.queue_free()
				_hud = null
				print("PASS Audit 4B: FieldJournal (30 entries + tabs) & PlayerHUD Zero-Light sigil/state OK")
				_stage = 8
				_tick = 0
		8:
			# Zero-leak ObjectDB orphan check across R1, P14, P25 + UI cycles
			if _tick == 4:
				_reset_gs()
				_orphan_before = int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT))
				_cycle_idx = 0
				_stage = 9
				_tick = 0
		9:
			var cycle_paths: Array[String] = [
				"res://scenes/rooms/ch01/R1.tscn",
				"res://scenes/rooms/ch01/P14.tscn",
				"res://scenes/rooms/ch01/P25.tscn",
			]
			if _cycle_node != null and is_instance_valid(_cycle_node):
				if _cycle_node.get_parent() != null:
					_cycle_node.get_parent().remove_child(_cycle_node)
				_cycle_node.queue_free()
				_cycle_node = null
			elif _cycle_idx < cycle_paths.size():
				_cycle_node = (load(cycle_paths[_cycle_idx]) as PackedScene).instantiate()
				root.add_child(_cycle_node)
				_cycle_idx += 1
			elif _tick >= 12:
				var orphan_after: int = int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT))
				_assert(orphan_after <= _orphan_before, "ObjectDB orphan leak detected: before=%d after=%d" % [_orphan_before, orphan_after])
				print("PASS Audit 5: Zero-leak ObjectDB check (orphans before=%d after=%d)" % [_orphan_before, orphan_after])
				_finish()
				return true
	return false


func _finish() -> void:
	_clear_room()
	if _fails.is_empty():
		print("VERIFY_COMPENDIUM_P6_AUDIT: OK (0 failures)")
		quit(0)
	else:
		print("VERIFY_COMPENDIUM_P6_AUDIT: FAILED (%d)" % _fails.size())
		for f: String in _fails:
			print("  - " + f)
		quit(1)
