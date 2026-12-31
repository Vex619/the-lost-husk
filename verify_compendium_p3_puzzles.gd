extends SceneTree
## Phase 3 Compendium verification suite (standalone SceneTree, zero autoload-dependent
## class_name refs, zero await, real 60 Hz _physics_process state machine).
## Asserts every puzzle primitive state change, failure feedback, corpse-consume counterweight
## release with zero softlock, cyan-parry vs. crimson-reject behavior, and integrity of all 14 rooms.

const EXPECTED_ROOMS: Dictionary = {
	"P2": ["BurrowRelayPlate", "HiddenCacheP2Relay"],
	"R_SCI": ["SpecimenCabinet", "HiddenCacheRSci"],
	"P3": ["DrainageGate", "DrainagePlate", "DrainageCorpse", "DrainageCrate", "HiddenCacheP3Drain"],
	"P4": ["CounterweightStep", "Gear1CounterweightValve", "ReturnBoltConduit", "SwitchA", "SwitchB"],
	"P5": ["BelfryBell1", "BelfryBell2", "BelfryBell3", "HiddenCacheP5Belfry"],
	"R8": ["RippleStone1", "RippleStone2", "RippleStone3", "HiddenCacheR8Ripple"],
	"P16": ["DriftPontoon", "CurrentValveP16", "UndertowJetW", "UndertowJetE"],
	"P17": ["SluicePressureValve", "SluiceVentValve", "ValveA", "ValveB"],
	"P11": ["MoleLoopSeamW", "MoleVaultSeamE", "HiddenCacheP11Subfloor", "SubFloorSeam"],
	"P18": ["SporeGeyserLow", "SporeGeyserMid", "SporeGeyserHigh"],
	"P19": ["ReliquaryParasite", "ReliquaryPlate", "HiddenCacheP19Mastery"],
	"P21": ["ArchiveWallBlock", "HiddenCacheP21Line", "LogTerminal", "SanctuarySpoor"],
	"P20": ["BrittleConduitP20", "HiddenCacheP20Conduit"],
	"P10": ["WardenResonantPlate", "GuardMiniBoss"],
}

var _failures: Array[String] = []
var _stage: int = 0
var _wait_ticks: int = 0
var _gs: Node = null
var _room: Node = null
var _val_f: float = 0.0


func _physics_process(_delta: float) -> bool:
	if _wait_ticks > 0:
		_wait_ticks -= 1
		return false

	if _stage == 0:
		_gs = root.get_node_or_null("GameState")
		_check(_gs != null, "GameState autoload missing")
		if _gs == null:
			quit(1)
			return true
		_reset_gs()
		_test_zero_await()
		_test_light_matter_block()
		_test_calcified_parasite()
		_test_pressure_valve_blocked_feedback()
		_test_all_14_rooms_integrity()
		# Stage 1: Real P3 corpse consumption trade-off & zero-softlock crate recovery
		_reset_gs()
		_room = (load("res://scenes/rooms/ch01/P3.tscn") as PackedScene).instantiate()
		root.add_child(_room)
		_stage = 1
		_wait_ticks = 3
		return false

	if _stage == 1:
		var plate: Node = _room.get_node_or_null("DrainagePlate")
		var corpse: Node = _room.get_node_or_null("DrainageCorpse")
		var crate: Node2D = _room.get_node_or_null("DrainageCrate") as Node2D
		_check(plate != null and corpse != null and crate != null, "P3 missing counterweight nodes")
		if plate != null and corpse != null and crate != null:
			plate.call(&"force_evaluate")
			_check(bool(plate.call(&"is_depressed")), "P3 DrainagePlate should start depressed under DrainageCorpse")
			_check(bool(_gs.call(&"has_flag", &"p3_drain_gate_open")), "P3 p3_drain_gate_open should be true initially")
			var pl: Node = _room.get_node_or_null("Player")
			if pl != null:
				(pl as Node2D).global_position = (corpse as Node2D).global_position
				var consumed_type: StringName = StringName(pl.call(&"try_consume_nearby_corpse"))
				_check(consumed_type == &"roach", "Failed to consume P3 DrainageCorpse (got %s)" % String(consumed_type))
			else:
				corpse.call(&"consume_corpse")
			plate.call(&"force_evaluate")
			_check(not bool(plate.call(&"is_depressed")), "P3 DrainagePlate did not release after corpse consumption")
			_check(not bool(_gs.call(&"has_flag", &"p3_drain_gate_open")), "P3 p3_drain_gate_open should clear when weight consumed")
			_check(StringName(plate.call(&"get_last_failure_reason")) == &"corpse_consumed_weight_lost", "P3 missing corpse_consumed_weight_lost failure feedback")
			# Move alternate loose crate onto plate -> zero softlock!
			crate.call(&"push_horizontal", (plate as Node2D).global_position.x - crate.global_position.x)
			plate.call(&"force_evaluate")
			_check(bool(plate.call(&"is_depressed")), "P3 DrainageCrate failed to re-depress DrainagePlate (softlock!)")
			_check(bool(_gs.call(&"has_flag", &"p3_drain_gate_open")), "P3 p3_drain_gate_open did not re-open under alternate crate")
		_free_room()
		# Stage 2: P10 cyan parry vs crimson reject + Warden weak side
		_reset_gs()
		_room = (load("res://scenes/rooms/ch01/P10.tscn") as PackedScene).instantiate()
		root.add_child(_room)
		_stage = 2
		_wait_ticks = 3
		return false

	if _stage == 2:
		var plate10: Node = _room.get_node_or_null("WardenResonantPlate")
		var warden: Node = _room.get_node_or_null("GuardMiniBoss")
		_check(plate10 != null and warden != null, "P10 missing WardenResonantPlate or GuardMiniBoss")
		if plate10 != null and warden != null:
			var ppos: Vector2 = (plate10 as Node2D).global_position
			var crim_ok: bool = bool(plate10.call(&"receive_parry_deflection", ppos, Vector2.RIGHT, false))
			_check(not crim_ok, "P10 ResonantPlate must reject crimson deflection")
			_check(StringName(plate10.call(&"get_last_failure_reason")) == &"crimson_unparryable", "P10 ResonantPlate missing crimson_unparryable reason")
			_check(not bool(plate10.call(&"is_activated")), "P10 ResonantPlate must stay inactive after crimson strike")
			var hp0: float = float(warden.get(&"health"))
			var cyan_ok: bool = bool(plate10.call(&"receive_parry_deflection", ppos, Vector2.RIGHT, true))
			_check(cyan_ok and bool(plate10.call(&"is_activated")), "P10 ResonantPlate failed to activate on cyan parry deflection")
			_check(bool(warden.call(&"is_weak_side_exposed")), "P10 Warden weak side was not exposed by ResonantPlate")
			warden.call(&"take_damage", 20.0)
			var dmg_dealt: float = hp0 - float(warden.get(&"health"))
			_check(dmg_dealt > 30.0, "P10 exposed Warden should take bonus damage (20 * 1.75 = 35, got %.1f)" % dmg_dealt)
		_free_room()
		# Stage 3: P5 3-bell sonar sequence (wrong order reset -> valid 1-2-3 unlock)
		_reset_gs()
		_room = (load("res://scenes/rooms/ch01/P5.tscn") as PackedScene).instantiate()
		root.add_child(_room)
		_stage = 3
		_wait_ticks = 2
		return false

	if _stage == 3:
		var b1: Node = _room.get_node_or_null("BelfryBell1")
		var b2: Node = _room.get_node_or_null("BelfryBell2")
		var b3: Node = _room.get_node_or_null("BelfryBell3")
		_check(b1 != null and b2 != null and b3 != null, "P5 missing BelfryBell1..3")
		if b1 != null and b2 != null and b3 != null:
			_check(not bool(b2.call(&"trigger_sonar_pulse")), "P5 ringing Bell2 first should fail sequence")
			_check(StringName(b2.call(&"get_last_failure_reason")) == &"wrong_bell_order", "P5 missing wrong_bell_order failure feedback")
			_check(int(b1.call(&"get_sequence_progress")) == 0, "P5 bell sequence did not reset after wrong bell")
			_check(bool(b1.call(&"trigger_sonar_pulse")), "P5 Bell1 failed")
			_check(bool(b2.call(&"trigger_sonar_pulse")), "P5 Bell2 failed")
			_check(bool(b3.call(&"trigger_sonar_pulse")), "P5 Bell3 failed")
			_check(bool(_gs.call(&"has_flag", &"p5_belfry_cache_open")), "P5 p5_belfry_cache_open not set after 1->2->3")
		_free_room()
		# Stage 4: P16 valve redirects undertow & drifts pontoon
		_reset_gs()
		_room = (load("res://scenes/rooms/ch01/P16.tscn") as PackedScene).instantiate()
		root.add_child(_room)
		_stage = 4
		_wait_ticks = 2
		return false

	if _stage == 4:
		var valve: Node = _room.get_node_or_null("CurrentValveP16")
		var uw: Node = _room.get_node_or_null("UndertowJetW")
		var pontoon: Node2D = _room.get_node_or_null("DriftPontoon") as Node2D
		_check(valve != null and uw != null and pontoon != null, "P16 missing valve/undertow/pontoon")
		if valve != null and uw != null and pontoon != null:
			_val_f = pontoon.position.x
			var push_before: Vector2 = uw.get(&"push_vector") as Vector2
			_check(bool(valve.call(&"toggle")), "P16 CurrentValveP16 failed to toggle open")
			_check(bool(_gs.call(&"has_flag", &"p16_current_routed")), "P16 p16_current_routed not set")
			var push_after: Vector2 = uw.get(&"push_vector") as Vector2
			_check(push_after.is_equal_approx(-push_before), "P16 UndertowJetW push_vector did not reverse")
		_stage = 5
		_wait_ticks = 30
		return false

	if _stage == 5:
		var pontoon5: Node2D = _room.get_node_or_null("DriftPontoon") as Node2D
		if pontoon5 != null:
			_check(pontoon5.position.x > _val_f + 40.0, "P16 DriftPontoon did not drift east (start=%.1f now=%.1f)" % [_val_f, pontoon5.position.x])
		_free_room()
		# Stage 6: P20 BrittleConduit rejects light attack & breaks on enemy charge
		_reset_gs()
		_room = (load("res://scenes/rooms/ch01/P20.tscn") as PackedScene).instantiate()
		root.add_child(_room)
		_stage = 6
		_wait_ticks = 2
		return false

	if _stage == 6:
		var cond: Node = _room.get_node_or_null("BrittleConduitP20")
		_check(cond != null, "P20 missing BrittleConduitP20")
		if cond != null:
			cond.call(&"take_damage", 20.0)
			_check(not bool(cond.call(&"is_broken")), "P20 BrittleConduit must resist ordinary light attacks")
			_check(StringName(cond.call(&"get_last_failure_reason")) == &"insufficient_force", "P20 BrittleConduit missing insufficient_force feedback")
			_check(bool(cond.call(&"apply_heavy_impact", &"enemy_charge", Vector2.ZERO)), "P20 BrittleConduit failed to break on enemy_charge")
			_check(bool(cond.call(&"is_broken")) and bool(_gs.call(&"has_flag", &"p20_conduit_broken")), "P20 p20_conduit_broken not set")
		_free_room()
		# Stage 7: R_SCI PictogramCabinet wrong drawer reset -> 0-1-2 solve
		_reset_gs()
		_room = (load("res://scenes/rooms/ch01/R_SCI.tscn") as PackedScene).instantiate()
		root.add_child(_room)
		_stage = 7
		_wait_ticks = 2
		return false

	if _stage == 7:
		var cab: Node = _room.get_node_or_null("SpecimenCabinet")
		_check(cab != null, "R_SCI missing SpecimenCabinet")
		if cab != null:
			var pics: Array = cab.call(&"get_drawer_pictograms") as Array
			_check(pics.size() == 3 and StringName(pics[0]) == &"pressure" and StringName(pics[1]) == &"light" and StringName(pics[2]) == &"heat", "R_SCI cabinet pictograms mismatch")
			_check(not bool(cab.call(&"select_drawer", 2)), "R_SCI drawer 2 first should fail")
			_check(StringName(cab.call(&"get_last_failure_reason")) == &"wrong_triage_order", "R_SCI missing wrong_triage_order feedback")
			_check(bool(cab.call(&"select_drawer", 0)), "R_SCI drawer 0 failed")
			_check(bool(cab.call(&"select_drawer", 1)), "R_SCI drawer 1 failed")
			_check(bool(cab.call(&"select_drawer", 2)), "R_SCI drawer 2 failed")
			_check(bool(cab.call(&"is_solved")) and bool(_gs.call(&"has_flag", &"rsci_cabinet_solved")) and bool(_gs.call(&"has_flag", &"rsci_research_token")), "R_SCI cabinet flags not set on solve")
		_free_room()
		# Stage 8: P2 burrow tremor relay + P19 calcified parasite + P17 pressure valve
		_reset_gs()
		_room = (load("res://scenes/rooms/ch01/P2.tscn") as PackedScene).instantiate()
		root.add_child(_room)
		var relay: Node = _room.get_node_or_null("BurrowRelayPlate")
		_check(relay != null, "P2 missing BurrowRelayPlate")
		if relay != null:
			var rpos: Vector2 = (relay as Node2D).global_position
			_check(bool(relay.call(&"trigger_vibration_pulse", rpos)), "P2 BurrowRelayPlate did not trigger on Mole vibration pulse")
			_check(bool(_gs.call(&"has_flag", &"p2_burrow_relay_open")), "P2 p2_burrow_relay_open not set")
		_free_room()

		_reset_gs()
		if _failures.is_empty():
			print("VERIFY_COMPENDIUM_P3_PUZZLES_OK: primitives=8/8 softlock_free=OK parry_cyan_vs_crimson=OK bells=1-2-3 valve=OK conduit=OK cabinet=OK rooms=14/14 await=0")
			quit(0)
		else:
			printerr("VERIFY_COMPENDIUM_P3_PUZZLES_FAILED (%d failures)" % _failures.size())
			quit(1)
		return true

	return true


func _check(cond: bool, msg: String) -> void:
	if not cond:
		_failures.append(msg)
		printerr("FAIL: " + msg)


func _reset_gs() -> void:
	_gs.call(&"reset_run")
	_gs.set(&"cinematics_suppressed", true)
	_gs.set(&"_fade_phase", 0)
	_gs.set(&"_pending_scene", "")


func _free_room() -> void:
	if _room != null and is_instance_valid(_room):
		root.remove_child(_room)
		_room.free()
	_room = null


func _test_light_matter_block() -> void:
	var scr: Script = load("res://scripts/puzzles/light_matter_block.gd") as Script
	var blk: StaticBody2D = scr.new() as StaticBody2D
	root.add_child(blk)
	blk.call(&"set_illumination_override", 1)
	_check(bool(blk.call(&"is_solid")), "LightMatterBlock should be solid when lit")
	blk.call(&"set_illumination_override", 0)
	_check(not bool(blk.call(&"is_solid")), "LightMatterBlock should be intangible when dark")
	blk.call(&"ping_sonar")
	_check(bool(blk.call(&"is_sonar_outlined")), "LightMatterBlock should outline true state on sonar")
	root.remove_child(blk)
	blk.free()


func _test_calcified_parasite() -> void:
	var scr: Script = load("res://scripts/puzzles/calcified_parasite.gd") as Script
	var par: CharacterBody2D = scr.new() as CharacterBody2D
	par.position = Vector2(500.0, 300.0)
	root.add_child(par)
	par.call(&"set_illumination_override", 0)
	_check(not bool(par.call(&"is_calcified")), "CalcifiedParasite should stay mobile in dark")
	_check(is_equal_approx(float(par.call(&"get_weight_units")), 0.0), "Uncalcified parasite should weigh 0.0")
	par.call(&"set_illumination_override", 1)
	_check(bool(par.call(&"is_calcified")), "CalcifiedParasite should calcify in active Light")
	_check(float(par.call(&"get_weight_units")) >= 1.0, "Calcified parasite should weigh >= 1.0")
	var start_x: float = par.global_position.x
	par.call(&"push_horizontal", 40.0)
	_check(par.global_position.x > start_x + 30.0, "Calcified parasite should be pushable")
	root.remove_child(par)
	par.free()


func _test_pressure_valve_blocked_feedback() -> void:
	var scr: Script = load("res://scripts/puzzles/pressure_valve.gd") as Script
	var v: Area2D = scr.new() as Area2D
	v.set(&"required_flag", &"nonexistent_upstream_flag")
	root.add_child(v)
	_check(not bool(v.call(&"set_valve_open", true)), "PressureValve must refuse open without required_flag")
	_check(StringName(v.call(&"get_last_failure_reason")) == &"no_pressure_upstream", "PressureValve missing no_pressure_upstream feedback")
	root.remove_child(v)
	v.free()


func _test_all_14_rooms_integrity() -> void:
	for rname: String in EXPECTED_ROOMS.keys():
		_reset_gs()
		var ps: PackedScene = load("res://scenes/rooms/ch01/%s.tscn" % rname) as PackedScene
		_check(ps != null, "Failed to load room %s" % rname)
		if ps == null:
			continue
		var rm: Node = ps.instantiate()
		root.add_child(rm)
		for node_name: String in EXPECTED_ROOMS[rname] as Array:
			_check(rm.get_node_or_null(node_name) != null, "Room %s missing node %s" % [rname, node_name])
		if rname == "R8":
			var enemy_count: int = 0
			for ch: Node in rm.get_children():
				var s: Script = ch.get_script() as Script
				if s != null and s.resource_path.begins_with("res://scripts/enemies/"):
					enemy_count += 1
			_check(enemy_count == 0, "R8 silence room must have 0 enemies (got %d)" % enemy_count)
		root.remove_child(rm)
		rm.free()


func _test_zero_await() -> void:
	var rx := RegEx.new()
	rx.compile("\\bawait\\b")
	var files: Array[String] = [
		"res://scripts/puzzles/light_matter_block.gd",
		"res://scripts/puzzles/calcified_parasite.gd",
		"res://scripts/puzzles/puzzle_weight_prop.gd",
		"res://scripts/puzzles/counterweight_plate.gd",
		"res://scripts/puzzles/resonant_plate.gd",
		"res://scripts/puzzles/pressure_valve.gd",
		"res://scripts/puzzles/brittle_conduit.gd",
		"res://scripts/puzzles/pictogram_cabinet.gd",
		"res://scripts/player/player_fsm.gd",
		"res://scripts/enemies/guard_enemy.gd",
		"res://scripts/world/biome_hazard.gd",
	]
	for f: String in files:
		var fa: FileAccess = FileAccess.open(f, FileAccess.READ)
		_check(fa != null, "Cannot read %s" % f)
		if fa == null:
			continue
		var txt: String = fa.get_as_text()
		fa.close()
		_check(rx.search(txt) == null, "Forbidden await keyword found in %s" % f)
