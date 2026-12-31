extends SceneTree
## Phase 4 Compendium verification suite (standalone SceneTree, zero autoload-dependent
## class_name refs, zero await, real 60 Hz _physics_process state machine).
## Validates Wing III/IV mechanics, R12 Shoebill Phase 1 (220) -> wing-sever -> Phase 2 (240)
## + arena floor-plate fracture / cover-slab shift, all 4 optional X-Dim secret routes
## (Light > 0 blocked vs. Light == 0 accessible, 0 Light restore), and world_map.json integrity.

const XDIM_SECRETS: Array[Dictionary] = [
	{"room": "P5", "wall": "XDimWallP5", "cache": "XDimCacheP5", "flag": &"xdim_secret_p5_found"},
	{"room": "P11", "wall": "XDimWallP11", "cache": "XDimCacheP11", "flag": &"xdim_secret_p11_found"},
	{"room": "P16", "wall": "XDimWallP16", "cache": "XDimCacheP16", "flag": &"xdim_secret_p16_found"},
	{"room": "P25", "wall": "XDimWallP25", "cache": "XDimCacheP25", "flag": &"xdim_secret_p25_found"},
]

var _failures: Array[String] = []
var _stage: int = 0
var _wait_ticks: int = 0
var _gs: Node = null
var _room: Node = null
var _cover_start_y: float = 0.0
var _ice_ledge_start_y: float = 0.0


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
		_test_zero_await()
		_test_world_map_json()
		_test_p14_feeding_chain()
		_test_p23_sonar_anchors()
		_test_p24_silent_pulse_plates()
		_test_p9_three_seal_sockets()
		_test_p25_eclipse_cover()
		_test_p26_updraft_and_human_niche()
		_test_p27_silent_airflow_layers()
		_test_xdim_secret_routes()
		# Stage 1: P22 brittle ice 2-step load + Mole safe cross + lowered secret ledge
		_reset_gs()
		_room = (load("res://scenes/rooms/ch01/P22.tscn") as PackedScene).instantiate()
		root.add_child(_room)
		_stage = 1
		_wait_ticks = 2
		return false

	if _stage == 1:
		var bridge: Node = _room.get_node_or_null("IceBridge0")
		var ledge: Node2D = _room.get_node_or_null("IceSecretLedge") as Node2D
		var pl: Node = _room.get_node_or_null("Player")
		_check(bridge != null and ledge != null and pl != null, "P22 missing IceBridge0 / IceSecretLedge / Player")
		if bridge != null and ledge != null and pl != null:
			_ice_ledge_start_y = ledge.position.y
			_check(int(bridge.get(&"load_steps_to_break")) == 2, "P22 IceBridge0 load_steps_to_break != 2")
			_check(bool(bridge.get(&"allow_mole_safe_cross")), "P22 IceBridge0 allow_mole_safe_cross must be true")
			# First step cracks but does NOT collapse
			bridge.call(&"_on_trigger_body_entered", pl)
			_check(int(bridge.call(&"get_load_count")) == 1 and int(bridge.call(&"get_bridge_state")) == 0, "P22 IceBridge0 should survive 1st step (load_count=1)")
			# Second step triggers collapse -> force_collapse finishes cleanly
			bridge.call(&"_on_trigger_body_entered", pl)
			_check(int(bridge.call(&"get_bridge_state")) == 1, "P22 IceBridge0 should start shaking on 2nd step")
			bridge.call(&"force_collapse")
			_check(bool(_gs.call(&"has_flag", &"p22_ice_shelf_collapsed")), "P22 p22_ice_shelf_collapsed flag not set")
		_stage = 2
		_wait_ticks = 30
		return false

	if _stage == 2:
		var ledge2: Node2D = _room.get_node_or_null("IceSecretLedge") as Node2D
		if ledge2 != null:
			_check(ledge2.position.y > _ice_ledge_start_y + 40.0, "P22 IceSecretLedge did not lower after collapse (start=%.1f now=%.1f)" % [_ice_ledge_start_y, ledge2.position.y])
		_free_room()
		# Stage 3: R12 Shoebill Phase 1 (220 HP) -> wing sever -> Phase 2 (240 HP) + ArenaFloorPlate fracture -> cover slab rise
		_reset_gs()
		_room = (load("res://scenes/rooms/ch01/R12.tscn") as PackedScene).instantiate()
		root.add_child(_room)
		_stage = 3
		_wait_ticks = 3
		return false

	if _stage == 3:
		var boss: Node = _room.get_node_or_null("HollowShoebillBoss")
		var plate: Node = _room.get_node_or_null("ArenaFloorPlate")
		var cover: Node2D = _room.get_node_or_null("ArenaCoverSlab") as Node2D
		_check(boss != null and plate != null and cover != null, "R12 missing HollowShoebillBoss / ArenaFloorPlate / ArenaCoverSlab")
		if boss != null and plate != null and cover != null:
			_cover_start_y = cover.position.y
			_check(is_equal_approx(float(boss.get(&"max_health_p1")), 220.0), "R12 Shoebill P1 HP != 220")
			_check(is_equal_approx(float(boss.get(&"max_health_p2")), 240.0), "R12 Shoebill P2 HP != 240")
			# Light hit rejected on ArenaFloorPlate
			plate.call(&"take_damage", 20.0)
			_check(not bool(plate.call(&"is_broken")), "R12 ArenaFloorPlate must resist light attacks")
			# Boss attack fractures plate near boss impact pos
			boss.call(&"_notify_arena_machinery", (plate as Node2D).global_position, 280.0)
			_check(bool(plate.call(&"is_broken")) and bool(_gs.call(&"has_flag", &"r12_arena_plate_fractured")), "R12 ArenaFloorPlate did not fracture from boss attack")
			# Verify P1 lethal -> wing sever transition -> P2 240 HP intact
			boss.call(&"take_damage", 240.0)
			_check(bool(boss.call(&"is_wing_severed")) or int(boss.get(&"current_state")) == 16, "R12 Shoebill did not enter wing-sever transition")
		_stage = 4
		_wait_ticks = 30
		return false

	if _stage == 4:
		var cover4: Node2D = _room.get_node_or_null("ArenaCoverSlab") as Node2D
		if cover4 != null:
			_check(cover4.position.y < _cover_start_y - 40.0, "R12 ArenaCoverSlab did not rise after plate fracture (start=%.1f now=%.1f)" % [_cover_start_y, cover4.position.y])
		_free_room()
		_reset_gs()
		if _failures.is_empty():
			print("VERIFY_COMPENDIUM_P4_WINGS_OK: wing3=P14,P22,P23,P24 wing4=P9,P25,P26,P27,R12 xdim_secrets=4/4 world_map=OK await=0")
			quit(0)
		else:
			printerr("VERIFY_COMPENDIUM_P4_WINGS_FAILED (%d failures)" % _failures.size())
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


func _test_p14_feeding_chain() -> void:
	_reset_gs()
	var rm: Node = (load("res://scenes/rooms/ch01/P14.tscn") as PackedScene).instantiate()
	root.add_child(rm)
	var span: Node = rm.get_node_or_null("BurrowCrumbleSpan")
	var apex: Node = rm.get_node_or_null("ApexRat0")
	var cache: Node = rm.get_node_or_null("HiddenCacheP14Chain")
	_check(span != null and apex != null and cache != null, "P14 missing BurrowCrumbleSpan / ApexRat0 / HiddenCacheP14Chain")
	if span != null and apex != null:
		_check(bool(span.get(&"accept_enemy_weight")), "P14 BurrowCrumbleSpan must accept enemy weight")
		span.call(&"_on_trigger_body_entered", apex)
		_check(int(span.call(&"get_bridge_state")) == 1, "P14 BurrowCrumbleSpan did not shake under ApexRat0")
		span.call(&"force_collapse")
		_check(bool(_gs.call(&"has_flag", &"p14_apex_separated")), "P14 p14_apex_separated flag not set")
	root.remove_child(rm)
	rm.free()


func _test_p23_sonar_anchors() -> void:
	_reset_gs()
	var rm: Node = (load("res://scenes/rooms/ch01/P23.tscn") as PackedScene).instantiate()
	root.add_child(rm)
	var safe_w: Node = rm.get_node_or_null("SonarAnchorSafeW")
	var safe_m: Node = rm.get_node_or_null("SonarAnchorSafeMid")
	var hollow: Node = rm.get_node_or_null("IceAcousticShelf")
	_check(safe_w != null and safe_m != null and hollow != null, "P23 missing 3 echo anchors")
	if safe_w != null and safe_m != null and hollow != null:
		_check(not bool(safe_w.call(&"is_hollow_acoustic_pocket")) and not bool(safe_m.call(&"is_hollow_acoustic_pocket")), "P23 safe anchors must NOT be hollow")
		_check(bool(hollow.call(&"is_hollow_acoustic_pocket")), "P23 IceAcousticShelf must be hollow pocket")
		_check(float(hollow.call(&"get_echo_length_sec")) > float(safe_w.call(&"get_echo_length_sec")) * 2.0, "P23 hollow pocket echo must be clearly longer than safe anchor")
		_check(bool(safe_w.call(&"ping_sonar")) and not bool(safe_w.call(&"is_phased_open")), "P23 safe anchor must remain solid after sonar ping")
		_check(bool(hollow.call(&"ping_sonar")) and bool(hollow.call(&"is_phased_open")), "P23 hollow pocket must phase open after sonar ping")
	root.remove_child(rm)
	rm.free()


func _test_p24_silent_pulse_plates() -> void:
	_reset_gs()
	var rm: Node = (load("res://scenes/rooms/ch01/P24.tscn") as PackedScene).instantiate()
	root.add_child(rm)
	var count: int = 0
	for n: String in ["BroodPulsePlateW", "BroodPulsePlateMid", "BroodPulsePlateE"]:
		var pl: Node = rm.get_node_or_null(n)
		if pl != null and float(pl.get(&"pulse_period_sec")) > 0.0:
			count += 1
	_check(count == 3, "P24 expected 3 rhythmic floor pulse plates, got %d" % count)
	_check(_count_enemies(rm) == 0, "P24 must stay zero-enemy quiet room")
	root.remove_child(rm)
	rm.free()


func _test_p9_three_seal_sockets() -> void:
	_reset_gs()
	_gs.set(&"seal_cistern", false)
	_gs.set(&"seal_prison", false)
	_gs.set(&"seal_burrow", false)
	var rm: Node = (load("res://scenes/rooms/ch01/P9.tscn") as PackedScene).instantiate()
	root.add_child(rm)
	var sc: Node = rm.get_node_or_null("SealSocketCistern")
	var sp: Node = rm.get_node_or_null("SealSocketPrison")
	var sb: Node = rm.get_node_or_null("SealSocketBurrow")
	_check(sc != null and sp != null and sb != null, "P9 missing 3 seal sockets")
	if sc != null and sp != null and sb != null:
		_check(not bool(sc.call(&"is_socket_confirmed")) and not bool(sp.call(&"is_socket_confirmed")) and not bool(sb.call(&"is_socket_confirmed")), "P9 sockets should start unconfirmed")
		_gs.set(&"seal_cistern", true)
		sc.call(&"_physics_process", 0.05)
		_check(bool(sc.call(&"is_socket_confirmed")) and not bool(sp.call(&"is_socket_confirmed")), "P9 SealSocketCistern should confirm independently")
		_gs.set(&"seal_prison", true)
		_gs.set(&"seal_burrow", true)
		sp.call(&"_physics_process", 0.05)
		sb.call(&"_physics_process", 0.05)
		_check(bool(sp.call(&"is_socket_confirmed")) and bool(sb.call(&"is_socket_confirmed")), "P9 all 3 seal sockets should confirm")
	root.remove_child(rm)
	rm.free()


func _test_p25_eclipse_cover() -> void:
	_reset_gs()
	var rm: Node = (load("res://scenes/rooms/ch01/P25.tscn") as PackedScene).instantiate()
	root.add_child(rm)
	for req: String in ["EclipseCoverPillar", "EclipseWardMid", "MoonAltarDuct", "RampartSpanW", "RampartSpanE", "XDimWallP25", "XDimCacheP25"]:
		_check(rm.get_node_or_null(req) != null, "P25 missing %s" % req)
	root.remove_child(rm)
	rm.free()


func _test_p26_updraft_and_human_niche() -> void:
	_reset_gs()
	var rm: Node = (load("res://scenes/rooms/ch01/P26.tscn") as PackedScene).instantiate()
	root.add_child(rm)
	var up: Node = rm.get_node_or_null("SpireSideUpdraft")
	var niche_cache: Node = rm.get_node_or_null("HiddenCacheP26Niche")
	var pl: Node = rm.get_node_or_null("Player")
	_check(up != null and niche_cache != null and pl != null, "P26 missing updraft / niche cache / Player")
	if niche_cache != null and pl != null:
		_check(bool(niche_cache.get(&"require_normal_form")), "P26 HiddenCacheP26Niche must require normal human form")
		_check(bool(niche_cache.call(&"collect_now", pl)), "P26 normal-form player should claim niche cache")
	root.remove_child(rm)
	rm.free()


func _test_p27_silent_airflow_layers() -> void:
	_reset_gs()
	var rm: Node = (load("res://scenes/rooms/ch01/P27.tscn") as PackedScene).instantiate()
	root.add_child(rm)
	for req: String in ["SafePocketLedge", "DescentAirflowW", "DescentAirflowE"]:
		_check(rm.get_node_or_null(req) != null, "P27 missing %s" % req)
	_check(_count_enemies(rm) == 0, "P27 must stay zero-enemy silence room")
	root.remove_child(rm)
	rm.free()


func _test_xdim_secret_routes() -> void:
	for entry: Dictionary in XDIM_SECRETS:
		_reset_gs()
		var rname: String = String(entry["room"])
		var rm: Node = (load("res://scenes/rooms/ch01/%s.tscn" % rname) as PackedScene).instantiate()
		root.add_child(rm)
		var wall: Node = rm.get_node_or_null(String(entry["wall"]))
		var cache: Node = rm.get_node_or_null(String(entry["cache"]))
		var pl: Node = rm.get_node_or_null("Player")
		_check(wall != null and cache != null and pl != null, "%s missing X-Dim wall/cache/Player" % rname)
		if wall != null and cache != null and pl != null:
			# Light > 0: wall SOLID, cache blocked
			_gs.set(&"sanity", 80.0)
			_gs.call(&"set_x_dim_active", false)
			wall.call(&"force_evaluate")
			cache.call(&"_sync_availability")
			_check(bool(wall.call(&"is_solid")), "%s X-Dim wall must be SOLID when Light > 0" % rname)
			_check(not bool(cache.call(&"is_accessible_now")), "%s X-Dim cache must be blocked when Light > 0" % rname)
			_check(not bool(cache.call(&"collect_now", pl)), "%s X-Dim cache collect_now must fail when Light > 0" % rname)
			# Light == 0 (Zero-Light): wall INTANGIBLE, cache accessible, restores 0 Light
			_gs.set(&"sanity", 0.0)
			_gs.call(&"set_x_dim_active", true)
			wall.call(&"force_evaluate")
			cache.call(&"_sync_availability")
			_check(not bool(wall.call(&"is_solid")), "%s X-Dim wall must be INTANGIBLE when x_dim_active" % rname)
			_check(bool(cache.call(&"is_accessible_now")), "%s X-Dim cache must be accessible when x_dim_active" % rname)
			_check(bool(cache.call(&"collect_now", pl)), "%s X-Dim cache failed to collect during Zero-Light" % rname)
			_check(is_equal_approx(float(_gs.get(&"sanity")), 0.0), "%s X-Dim cache must NOT restore Light at Zero-Light" % rname)
		root.remove_child(rm)
		rm.free()


func _test_world_map_json() -> void:
	var txt: String = FileAccess.get_file_as_string("res://data/codex/world_map.json")
	_check(not txt.is_empty(), "Missing data/codex/world_map.json")
	var parsed: Variant = JSON.parse_string(txt)
	_check(parsed is Dictionary, "world_map.json failed to parse as Dictionary")


func _count_enemies(rm: Node) -> int:
	var cnt: int = 0
	for ch: Node in rm.get_children():
		var scr: Script = ch.get_script() as Script
		if scr != null and scr.resource_path.begins_with("res://scripts/enemies/"):
			cnt += 1
	return cnt


func _test_zero_await() -> void:
	var rx := RegEx.new()
	rx.compile("\\bawait\\b")
	for f: String in [
		"res://scripts/world/hidden_cache.gd",
		"res://scripts/puzzles/light_matter_block.gd",
		"res://scripts/world/crumble_bridge.gd",
		"res://scripts/world/bat_sonar_ceiling.gd",
		"res://scripts/puzzles/counterweight_plate.gd",
		"res://scripts/puzzles/pressure_valve.gd",
		"res://scripts/puzzles/brittle_conduit.gd",
		"res://scripts/enemies/hollow_shoebill_boss.gd",
	]:
		var fa: FileAccess = FileAccess.open(f, FileAccess.READ)
		_check(fa != null, "Cannot read %s" % f)
		if fa == null:
			continue
		var txt: String = fa.get_as_text()
		fa.close()
		_check(rx.search(txt) == null, "Forbidden await found in %s" % f)
