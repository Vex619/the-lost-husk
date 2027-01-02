extends SceneTree
## Headless verification suite for Savage Run (5-sector gauntlet).
## Verifies scene loading, Chapter 01 enemy/boss/morph coverage,
## 2-hit death rule (0.6s i-frames + danger vignette + <0.5s sector respawn),
## stealth cover, X-Dim phase gate, rank thresholds, and clean campaign isolation.
##
## Tick-driven _physics_process FSM, strictly typed GDScript 2.0, zero await.

const SECTOR_PATHS: Array[String] = [
	"res://scenes/savage_run/s01_bunker_awakening.tscn",
	"res://scenes/savage_run/s02_collapsed_cistern.tscn",
	"res://scenes/savage_run/s03_rat_king_pit.tscn",
	"res://scenes/savage_run/s04_laser_foundry.tscn",
	"res://scenes/savage_run/s05_shattered_spire.tscn",
]

const MGR_SCRIPT_PATH: String = "res://scenes/savage_run/savage_run_manager.gd"

var _stage: int = 0
var _ticks: int = 0
var _fails: Array[String] = []
var _clock_before_death: float = 0.0
var _found_types: Dictionary[StringName, bool] = {}
var _mgr_script: Script = null


func _init() -> void:
	_mgr_script = load(MGR_SCRIPT_PATH) as Script


func _check(cond: bool, msg: String) -> void:
	if not cond:
		_fails.append(msg)
		printerr("FAIL: " + msg)


func _get_mgr() -> Node:
	return root.get_node_or_null("SavageRunManager")


func _physics_process(_delta: float) -> bool:
	_ticks += 1
	match _stage:
		0:
			_stage_static_audits()
			_stage = 1
			_ticks = 0
		1:
			if _ticks == 1:
				_check(_mgr_script != null, "Could not load savage_run_manager.gd")
				if _mgr_script == null:
					_finish()
					return false
				_mgr_script.call(&"start_new_run", self)
			elif _ticks >= 10:
				_verify_s01_initial()
				_stage = 2
				_ticks = 0
		2:
			# Wait > 0.65s (at 60Hz, 45 ticks) for Hit 1 i-frames to expire
			if _ticks == 45:
				_verify_s01_hit2_and_death_flash()
				_stage = 3
				_ticks = 0
		3:
			# Wait > 0.50s for 0.45s death flash to auto-respawn Sector 1
			if _ticks == 40:
				_verify_s01_respawned()
				_stage = 4
				_ticks = 0
		4:
			if _ticks == 1:
				change_scene_to_file(SECTOR_PATHS[1])
			elif _ticks >= 12:
				_verify_s02_morph_pods()
				_stage = 5
				_ticks = 0
		5:
			if _ticks == 1:
				change_scene_to_file(SECTOR_PATHS[2])
			elif _ticks >= 10:
				_verify_s03_rat_king()
				_stage = 6
				_ticks = 0
		6:
			if _ticks == 1:
				change_scene_to_file(SECTOR_PATHS[3])
			elif _ticks >= 10:
				_verify_s04_foundry()
				_stage = 7
				_ticks = 0
		7:
			if _ticks == 1:
				change_scene_to_file(SECTOR_PATHS[4])
			elif _ticks >= 10:
				_verify_s05_spire_and_completion()
				_stage = 8
				_ticks = 0
		8:
			if _ticks >= 4:
				_verify_cleanup_and_ranks()
				_finish()
	return false


func _stage_static_audits() -> void:
	# 1. Title screen SAVAGE RUN button without breaking existing buttons
	var ts_ps: PackedScene = load("res://scenes/ui/title_screen.tscn") as PackedScene
	_check(ts_ps != null, "TitleScreen scene missing")
	if ts_ps != null:
		var ts: Control = ts_ps.instantiate() as Control
		root.add_child(ts)
		var savage_btn: Button = ts.find_child("SavageRunButton", true, false) as Button
		var new_btn: Button = ts.find_child("NewDescentButton", true, false) as Button
		_check(savage_btn != null and savage_btn.text.ends_with("SAVAGE RUN"), "TitleScreen SavageRunButton missing or wrong text")
		_check(new_btn != null, "TitleScreen NewDescentButton missing")
		ts.queue_free()

	# 2. Load all 5 sector scenes and verify all required archetypes across s01-s05
	for i: int in range(SECTOR_PATHS.size()):
		var p: String = SECTOR_PATHS[i]
		var ps: PackedScene = load(p) as PackedScene
		_check(ps != null, "Failed to load sector: " + p)
		if ps == null:
			continue
		var inst: Node = ps.instantiate()
		_check(inst != null, "Failed to instantiate sector: " + p)
		_scan_node_archetypes(inst)
		inst.free()

	var required_archetypes: Array[StringName] = [
		&"WatchingEye",
		&"BriarStalker",
		&"GuardEnemy",
		&"HuskCrawler",
		&"SeamEater",
		&"WeepingWatcher",
		&"UndertowLeech",
		&"ScientistEnemy",
		&"RegularRat",
		&"CannibalApexRat",
		&"BorrowedFace",
		&"NullHound",
		&"WickLeech",
		&"RatKingBoss",
		&"RimeSkater",
		&"SpikeBuster",
		&"BunkerBrute",
		&"EclipseWraith",
		&"SegmentChoir",
		&"HollowShoebillBoss",
		&"SavageLaserBeam",
		&"SavageStealthCover",
		&"SavageXDimGate",
		&"SavageMorphPod",
		&"SavageMovingPlatform",
		&"SavageExtractionGate",
		&"RoachCrawlVent",
		&"BatSonarCeiling",
		&"VerticalUpdraft",
		&"MoleBurrowSeam",
	]
	for req: StringName in required_archetypes:
		_check(_found_types.has(req), "Missing archetype across s01-s05: " + String(req))

	# Verify all 3 morph pod forms present in Sector 2
	var s2_ps: PackedScene = load(SECTOR_PATHS[1]) as PackedScene
	var s2: Node = s2_ps.instantiate()
	var forms_found: Dictionary[StringName, bool] = {}
	for ch: Node in s2.get_children():
		var c_scr: Script = ch.get_script() as Script
		if c_scr != null and c_scr.get_global_name() == &"SavageMorphPod":
			forms_found[StringName(ch.get(&"form_type"))] = true
	s2.free()
	for req_form: StringName in [&"roach", &"bat", &"mole"]:
		_check(forms_found.has(req_form), "Sector 2 missing morph pod form: " + String(req_form))


func _scan_node_archetypes(node: Node) -> void:
	if node == null:
		return
	var scr: Script = node.get_script() as Script
	if scr != null:
		var gname: StringName = scr.get_global_name()
		if not gname.is_empty():
			_found_types[gname] = true
	for child: Node in node.get_children():
		_scan_node_archetypes(child)


func _verify_s01_initial() -> void:
	var room: Node = current_scene
	_check(room != null and int(room.get(&"sector_index")) == 1, "Current scene is not Sector 1")
	var mgr: Node = _get_mgr()
	_check(mgr != null and bool(mgr.get(&"run_active")), "SavageRunManager not active in S01")
	var player: Node = room.get_node_or_null("Player")
	_check(player != null, "Player missing in S01")
	if player == null or mgr == null:
		return
	_check(int(player.get(&"max_hearts")) == 2, "Expected player.max_hearts == 2, got %d" % int(player.get(&"max_hearts")))
	_check(int(player.get(&"hearts")) == 2, "Expected player.hearts == 2, got %d" % int(player.get(&"hearts")))
	_check(absf(float(player.get(&"hurt_invuln_duration")) - 0.6) < 0.01, "Expected 0.6s i-frames, got %.2f" % float(player.get(&"hurt_invuln_duration")))
	_check(float(player.get(&"heal_cost")) > 1000.0, "Mid-sector focus heal should be disabled in Savage Run")

	var hud: Node = mgr.get_node_or_null("SavageRunHUD")
	_check(hud != null and bool(hud.get(&"visible")), "SavageRunHUD missing or hidden")
	if hud != null:
		_check(not bool(hud.call(&"is_danger_vignette_active")), "Danger vignette should be OFF at 2/2 hits")

	# Test stealth cover + X-Dim phase gate
	var cover: Area2D = room.get_node_or_null("StealthCoverA") as Area2D
	_check(cover != null, "StealthCoverA missing")
	if cover != null:
		cover.call(&"_on_body_entered", player)
		_check(bool(player.get_meta(&"savage_stealth_hidden", false)), "StealthCoverA failed to mark player hidden")
		cover.call(&"_on_body_exited", player)

	var gate: Node = room.get_node_or_null("XDimPhaseGate")
	_check(gate != null and not bool(gate.call(&"is_phased_open")), "XDimPhaseGate should start closed")
	if gate != null:
		gate.call(&"trigger_phase_shift", player)
		_check(bool(gate.call(&"is_phased_open")), "XDimPhaseGate failed to phase open on Zero-Light")

	# Hit 1 -> drops HP to 1 without death, activates i-frames and danger vignette
	var p_pos: Vector2 = (player as Node2D).global_position
	player.call(&"take_heart_damage", 1, p_pos + Vector2(50, 0), 0.0, false)
	_check(int(player.get(&"hearts")) == 1, "Hit 1 should leave 1 heart, got %d" % int(player.get(&"hearts")))
	_check(int(player.get(&"current_state")) != 6, "Player should NOT die on Hit 1")
	_check(bool(player.call(&"is_hurt_invulnerable")), "Hit 1 must grant 0.6s i-frames")
	if hud != null:
		_check(bool(hud.call(&"is_danger_vignette_active")), "Danger vignette MUST activate on 1 hit remaining")

	# Immediate follow-up during i-frames must be ignored
	player.call(&"take_heart_damage", 1, p_pos + Vector2(50, 0), 0.0, false)
	_check(int(player.get(&"hearts")) == 1, "I-frames failed to block rapid repeat hit")


func _verify_s01_hit2_and_death_flash() -> void:
	var room: Node = current_scene
	var mgr: Node = _get_mgr()
	var player: Node = room.get_node_or_null("Player") if room != null else null
	if player == null or mgr == null:
		_check(false, "Missing player/mgr before Hit 2")
		return
	_check(not bool(player.call(&"is_hurt_invulnerable")), "0.6s i-frames should have expired after 45 ticks")
	_clock_before_death = float(mgr.get(&"run_elapsed_sec"))
	var p_pos: Vector2 = (player as Node2D).global_position
	player.call(&"take_heart_damage", 1, p_pos + Vector2(50, 0), 0.0, false)
	_check(int(player.get(&"hearts")) == 0, "Hit 2 should drop HP to 0, got %d" % int(player.get(&"hearts")))
	_check(int(player.get(&"current_state")) == 6, "Hit 2 must transition player to DEATH")
	_check(int(mgr.get(&"death_count")) == 1, "Death count should be 1 after Hit 2, got %d" % int(mgr.get(&"death_count")))
	_check(bool(mgr.call(&"is_death_flash_active")), "Death flash should be active immediately after Hit 2")


func _verify_s01_respawned() -> void:
	var mgr: Node = _get_mgr()
	var room: Node = current_scene
	_check(mgr != null and not bool(mgr.call(&"is_death_flash_active")), "Death flash should auto-complete within ~0.45s")
	_check(room != null and int(room.get(&"sector_index")) == 1, "Should respawn cleanly into Sector 1")
	if room != null and mgr != null:
		var player: Node = room.get_node_or_null("Player")
		_check(player != null and int(player.get(&"hearts")) == 2, "Player HP must restore to 2 on sector respawn")
		_check(float(mgr.get(&"run_elapsed_sec")) > _clock_before_death, "Speedrun clock must remain unbroken across death respawn")
		_check(int(mgr.get(&"death_count")) == 1, "Death count must persist across respawn")


func _verify_s02_morph_pods() -> void:
	var room: Node = current_scene
	_check(room != null and int(room.get(&"sector_index")) == 2, "Failed to enter Sector 2")
	if room == null:
		return
	var roaches: int = 0
	var bats: int = 0
	var moles: int = 0
	for ch: Node in room.get_children():
		var scr: Script = ch.get_script() as Script
		if scr == null:
			continue
		match scr.get_global_name():
			&"RoachEnemy":
				roaches += 1
			&"BatEnemy":
				bats += 1
			&"MoleEnemy":
				moles += 1
	_check(roaches >= 1 and bats >= 1 and moles >= 1, "Sector 2 morph pods did not spawn live Roach/Bat/Mole (%d/%d/%d)" % [roaches, bats, moles])


func _verify_s03_rat_king() -> void:
	var room: Node = current_scene
	_check(room != null and int(room.get(&"sector_index")) == 3, "Failed to enter Sector 3")
	if room == null:
		return
	var rk: Node = room.get_node_or_null("RatKingBoss")
	_check(rk != null and absf(float(rk.get(&"max_health")) - 125.0) < 0.1, "RatKingBoss missing or Savage HP tuning not applied")


func _verify_s04_foundry() -> void:
	var room: Node = current_scene
	_check(room != null and int(room.get(&"sector_index")) == 4, "Failed to enter Sector 4")
	if room == null:
		return
	var bb: Node = room.get_node_or_null("BunkerBrute")
	_check(bb != null and absf(float(bb.get(&"max_health")) - 85.0) < 0.1, "BunkerBrute missing or Savage tuning not applied")


func _verify_s05_spire_and_completion() -> void:
	var room: Node = current_scene
	_check(room != null and int(room.get(&"sector_index")) == 5, "Failed to enter Sector 5")
	if room == null:
		return
	var sb: Node = room.get_node_or_null("HollowShoebillBoss")
	_check(sb != null and absf(float(sb.get(&"max_health_p1")) - 140.0) < 0.1 and absf(float(sb.get(&"max_health_p2")) - 150.0) < 0.1, "HollowShoebillBoss missing or Savage HP tuning not applied")
	var mgr: Node = _get_mgr()
	_check(mgr != null, "SavageRunManager missing in Sector 5")
	if mgr != null:
		mgr.call(&"complete_run")
		var hud: Node = mgr.get_node_or_null("SavageRunHUD")
		_check(bool(mgr.get(&"run_completed")), "Run did not mark completed")
		_check(hud != null and bool(hud.call(&"is_end_card_visible")), "HUSK SURVIVED end card not visible on completion")


func _verify_cleanup_and_ranks() -> void:
	_check(String(_mgr_script.call(&"get_rank_for_time", 299.9)) == "SAVAGE", "Rank <= 05:00 should be SAVAGE")
	_check(String(_mgr_script.call(&"get_rank_for_time", 300.0)) == "SAVAGE", "Rank == 05:00 should be SAVAGE")
	_check(String(_mgr_script.call(&"get_rank_for_time", 450.0)) == "SURVIVOR", "Rank <= 10:00 should be SURVIVOR")
	_check(String(_mgr_script.call(&"get_rank_for_time", 601.0)) == "HUSK", "Rank > 10:00 should be HUSK")
	_check(String(_mgr_script.call(&"format_time_ms", 65.125)) == "01:05.125", "Time formatter mismatch")

	var mgr: Node = _get_mgr()
	if mgr != null:
		mgr.free()
	var gs: Node = root.get_node_or_null("GameState")
	if gs != null:
		_check(int(gs.get(&"max_hearts")) == 5, "Campaign GameState.max_hearts should restore to 5 on SavageRunManager exit, got %d" % int(gs.get(&"max_hearts")))


func _finish() -> void:
	var mgr: Node = _get_mgr()
	if mgr != null and is_instance_valid(mgr):
		mgr.free()
	if _fails.is_empty():
		print("PASS: test_savage_run (all 5 sectors, 2-hit death/i-frames/respawn, stealth/X-Dim/3-morph pods, Rat King & Shoebill tuning, HUSK SURVIVED rank card)")
		quit(0)
	else:
		printerr("FAIL: test_savage_run (%d failures)" % _fails.size())
		quit(1)
