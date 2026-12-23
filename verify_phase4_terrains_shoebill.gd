extends SceneTree
## Phase 4 verification suite: 12 new PNGs, 5 new WAVs, 30-room BFS reachability,
## jump reachability across P16..P27/R16/R17, original Ch1 enemy preservation,
## 4 outer horror terrains, underground bunker finale purity, 4 new creatures,
## and full HollowShoebillBoss 2-phase + wing-sever + rubble-throw + reload persistence.
## Strictly typed GDScript 2.0, zero coroutines.

const ALL_30_ROOMS: Array[String] = [
	"R1", "P1", "P2", "R_SCI", "P3", "P4", "P5", "P6", "R8",
	"P9", "P10", "P11", "R12", "P13", "P14", "R15",
	"P16", "P17", "R16", "P18", "P19", "P20", "P21", "P22", "P23", "P24",
	"P25", "P26", "P27", "R17",
]

const P4_REACH_ROOMS: Array[String] = [
	"P16", "P17", "R16",
	"P18", "P19", "P20", "P21",
	"P22", "P23", "P24",
	"P25", "P26", "P27", "R17",
]

const NEW_PNGS: Array[String] = [
	"res://assets/art/ch01/biomes/lake_water_bg.png",
	"res://assets/art/ch01/biomes/forest_earth_bg.png",
	"res://assets/art/ch01/biomes/ice_glacier_bg.png",
	"res://assets/art/ch01/biomes/blood_moon_sky_bg.png",
	"res://assets/art/ch01/enemies/undertow_leech_sheet.png",
	"res://assets/art/ch01/enemies/briar_stalker_sheet.png",
	"res://assets/art/ch01/enemies/rime_skater_sheet.png",
	"res://assets/art/ch01/enemies/eclipse_wraith_sheet.png",
	"res://assets/art/ch01/enemies/sluice_matriarch_sheet.png",
	"res://assets/art/ch01/enemies/shoebill_phase1_sheet.png",
	"res://assets/art/ch01/enemies/shoebill_phase2_sheet.png",
	"res://assets/art/ch01/enemies/shoebill_severed_wing.png",
]

const NEW_WAVS: Array[String] = [
	"res://assets/audio/ch01/foley/shoebill_bill_clack.wav",
	"res://assets/audio/ch01/psycho/shoebill_sonic_scream.wav",
	"res://assets/audio/ch01/foley/shoebill_wing_sever.wav",
	"res://assets/audio/ch01/foley/shoebill_rubble_rip.wav",
	"res://assets/audio/ch01/foley/ice_crunch_step.wav",
]

var _phase: int = 0
var _ticks: int = 0
var _ground: StaticBody2D = null
var _m_player: CharacterBody2D = null
var _start_pos: Vector2 = Vector2.ZERO
var _apex: float = 0.0
var _airborne: bool = false
var _measured_apex: float = 0.0
var _measured_reach: float = 0.0
var _reload_r12: Node = null
var _reload_ticks: int = 0


func _initialize() -> void:
	_ground = StaticBody2D.new()
	var shape := CollisionShape2D.new()
	shape.shape = WorldBoundaryShape2D.new()
	_ground.add_child(shape)
	root.add_child(_ground)

	var packed: PackedScene = load("res://scenes/player.tscn") as PackedScene
	_m_player = packed.instantiate() as CharacterBody2D
	_m_player.position = Vector2(0.0, -64.0)
	root.add_child(_m_player)


func _physics_process(_delta: float) -> bool:
	if _phase < 3:
		_ticks += 1
		if _phase == 0 and _ticks >= 30:
			_phase = 1
			_ticks = 0
			Input.action_press(&"move_right")
		elif _phase == 1 and _ticks >= 30:
			_phase = 2
			_ticks = 0
			_start_pos = _m_player.position
			Input.action_press(&"jump")
		elif _phase == 2:
			_apex = maxf(_apex, _start_pos.y - _m_player.position.y)
			if not _m_player.is_on_floor():
				_airborne = true
			elif _airborne:
				Input.action_release(&"jump")
				Input.action_release(&"move_right")
				_measured_apex = _apex
				_measured_reach = _m_player.position.x - _start_pos.x
				_m_player.free()
				_ground.free()
				_phase = 3
		return false

	if _phase == 3:
		var ok: bool = _run_phase4_main()
		if not ok:
			quit(1)
			return true
		_phase = 4
		_reload_ticks = 0
		return false

	if _phase == 4:
		_reload_ticks += 1
		if _reload_ticks < 2:
			return false
		var ok2: bool = _check_r12_reload_deferred()
		quit(0 if ok2 else 1)
		return true

	return false


func _run_phase4_main() -> bool:
	var gs: Node = root.get_node_or_null("GameState")
	var ad: Node = root.get_node_or_null("AudioDirector")
	if gs == null or ad == null:
		printerr("FAIL: GameState or AudioDirector missing")
		return false

	# 1. All 12 new PNGs & 5 new WAVs load non-null
	for p in NEW_PNGS:
		if load(p) as Texture2D == null:
			printerr("FAIL: PNG failed to load: ", p)
			return false
	for w in NEW_WAVS:
		if load(w) as AudioStream == null:
			printerr("FAIL: WAV failed to load: ", w)
			return false

	var max_step_y: float = _measured_apex * 0.78
	var max_gap_x: float = _measured_reach * 0.78

	# 2. 30-room BFS reachability from R1 + spawn marker checks
	if not _verify_bfs_30(gs):
		return false

	# 3. <= 78% single-jump reach across P16..P27, R16, R17
	for rname in P4_REACH_ROOMS:
		_reset_gs(gs)
		var rm: Node = (load("res://scenes/rooms/ch01/%s.tscn" % rname) as PackedScene).instantiate()
		root.add_child(rm)
		if not _check_platform_reach(rm, rname, max_step_y, max_gap_x):
			rm.free()
			return false
		rm.free()

	# 4. Confirm canonical Phase B underground enemy roster intact
	var orig_checks: Dictionary = {
		"P2": &"RoachEnemy",
		"P5": &"BatEnemy",
		"P6": &"WeepingWatcher",
		"P9": &"HuskCrawler",
		"P10": &"GuardEnemy",
		"P11": &"MoleEnemy",
		"P14": &"CannibalApexRat",
		"R15": &"RatKingBoss",
	}
	for rname in orig_checks.keys():
		_reset_gs(gs)
		var want_class: StringName = orig_checks[rname] as StringName
		var rm: Node = (load("res://scenes/rooms/ch01/%s.tscn" % rname) as PackedScene).instantiate()
		root.add_child(rm)
		var found: int = _count_class(rm, want_class)
		if rname == "P9" and rm.get_node_or_null("Crawler0") == null:
			found = 0
		rm.free()
		if found < 1:
			printerr("FAIL: original Ch1 enemy missing in ", rname, " expected=", want_class)
			return false

	# 5. Confirm 4 outer terrains + enemy populations + ice traction + P27 silence
	if not _check_outer_terrain(gs, ad, ["P16", "P17"], &"lake_water", &"UndertowLeech", false, false):
		return false
	if not _check_outer_terrain(gs, ad, ["P18", "P19", "P20", "P21"], &"forest_earth", &"BriarStalker", false, false):
		return false
	if not _check_outer_terrain(gs, ad, ["P22", "P23"], &"ice_glacier", &"RimeSkater", true, false):
		return false
	if not _check_outer_terrain(gs, ad, ["P24"], &"ice_glacier", &"", true, true):
		return false
	if not _check_outer_terrain(gs, ad, ["P25", "P26"], &"blood_moon_sky", &"EclipseWraith", false, false):
		return false
	if not _check_outer_terrain(gs, ad, ["P27"], &"blood_moon_sky", &"", false, true):
		return false

	# 6. Confirm R12, P13, R17 are UNDERGROUND BUNKER (oxblood_lab / oxblood_prison, ZERO blood_moon_sky) + R12/R17 clinical purity
	var bunker_themes: Dictionary = {
		"R12": &"oxblood_lab",
		"P13": &"oxblood_prison",
		"R17": &"oxblood_prison",
	}
	for rname in bunker_themes.keys():
		_reset_gs(gs)
		var rm: Node = (load("res://scenes/rooms/ch01/%s.tscn" % rname) as PackedScene).instantiate()
		root.add_child(rm)
		var pb: Node = rm.get_node_or_null("PixelBackdrop")
		var theme_val: StringName = StringName(pb.get(&"theme")) if pb != null else &""
		if theme_val != (bunker_themes[rname] as StringName) or theme_val == &"blood_moon_sky":
			printerr("FAIL: bunker room ", rname, " wrong theme=", theme_val, " expected=", bunker_themes[rname])
			rm.free()
			return false
		if rname == "R12" or rname == "R17":
			if not _check_clinical_purity(rm, rname):
				rm.free()
				return false
		rm.free()

	# 7. Unit-test all 4 new creatures
	if not _test_four_creatures(gs):
		return false

	# 8. Full HollowShoebillBoss test in R12.tscn (reload verified in phase 4 after deferred execution)
	if not _test_hollow_shoebill(gs):
		return false

	return true


func _check_outer_terrain(gs: Node, ad: Node, rooms: Array[String], want_theme: StringName, want_enemy: StringName, want_icy: bool, want_silent: bool) -> bool:
	for rname in rooms:
		_reset_gs(gs)
		var rm: Node = (load("res://scenes/rooms/ch01/%s.tscn" % rname) as PackedScene).instantiate()
		root.add_child(rm)
		var pb: Node = rm.get_node_or_null("PixelBackdrop")
		var got_theme: StringName = StringName(pb.get(&"theme")) if pb != null else &""
		if got_theme != want_theme:
			printerr("FAIL: ", rname, " theme=", got_theme, " expected=", want_theme)
			rm.free()
			return false
		if want_icy:
			var icy: bool = bool(rm.get(&"is_icy_terrain"))
			var player: Node = rm.get_node_or_null("Player")
			var traction: float = float(player.get(&"floor_traction_scale")) if player != null else -1.0
			if not icy or absf(traction - 0.36) > 0.005:
				printerr("FAIL: ", rname, " icy=", icy, " traction=", traction, " expected true/0.36")
				rm.free()
				return false
		if want_silent:
			if _count_any_enemy(rm) != 0:
				printerr("FAIL: silence room ", rname, " has non-zero enemies")
				rm.free()
				return false
			ad.call(&"enter_room", rname)
			ad.call(&"step_simulation", 0.05)
			if float(ad.call(&"get_ambience_target_db")) > -79.0:
				printerr("FAIL: silence room ", rname, " ambience dB=", ad.call(&"get_ambience_target_db"))
				rm.free()
				return false
		elif not want_enemy.is_empty():
			if _count_class(rm, want_enemy) < 1:
				printerr("FAIL: ", rname, " missing expected enemy ", want_enemy)
				rm.free()
				return false
		rm.free()
	return true


func _test_four_creatures(gs: Node) -> bool:
	_reset_gs(gs)
	var arena := Node2D.new()
	root.add_child(arena)
	var floor_body := StaticBody2D.new()
	var fcs := CollisionShape2D.new()
	var frect := RectangleShape2D.new()
	frect.size = Vector2(2000.0, 80.0)
	fcs.shape = frect
	fcs.position = Vector2(600.0, 540.0)
	floor_body.add_child(fcs)
	arena.add_child(floor_body)

	var player: CharacterBody2D = (load("res://scenes/player.tscn") as PackedScene).instantiate() as CharacterBody2D
	player.name = &"Player"
	player.position = Vector2(600.0, 500.0)
	player.set(&"sanity_drain_paused", true)
	arena.add_child(player)

	# UndertowLeech: submerged immunity & breach vulnerability
	var leech: CharacterBody2D = (load("res://scenes/enemies/undertow_leech.tscn") as PackedScene).instantiate() as CharacterBody2D
	leech.position = Vector2(960.0, 500.0)
	arena.add_child(leech)
	var leech_hp0: float = float(leech.get(&"health"))
	if not bool(leech.call(&"is_submerged")):
		printerr("FAIL: UndertowLeech did not start submerged")
		arena.free()
		return false
	leech.call(&"take_damage", 20.0)
	if absf(float(leech.get(&"health")) - leech_hp0) > 0.01:
		printerr("FAIL: UndertowLeech took damage while submerged")
		arena.free()
		return false
	leech.call(&"trigger_breach_now")
	if bool(leech.call(&"is_submerged")):
		printerr("FAIL: UndertowLeech remained submerged after trigger_breach_now")
		arena.free()
		return false
	leech.call(&"take_damage", 10.0)
	if float(leech.get(&"health")) >= leech_hp0:
		printerr("FAIL: UndertowLeech ignored damage after breach")
		arena.free()
		return false
	leech.free()

	# BriarStalker: root snare spawns 3 spikes & applies player.is_snared()
	var stalker: CharacterBody2D = (load("res://scenes/enemies/briar_stalker.tscn") as PackedScene).instantiate() as CharacterBody2D
	stalker.position = Vector2(820.0, 500.0)
	arena.add_child(stalker)
	stalker.call(&"trigger_snare_now")
	if int(stalker.call(&"get_active_snare_count")) != 3:
		printerr("FAIL: BriarStalker expected 3 snares, got=", stalker.call(&"get_active_snare_count"))
		arena.free()
		return false
	for _i in range(8):
		stalker.call(&"_physics_process", 0.05)
	if not bool(player.call(&"is_snared")):
		printerr("FAIL: BriarStalker snare did not apply player.is_snared()")
		arena.free()
		return false
	stalker.free()

	# RimeSkater: frost spit spawns 3 diverging shards
	var skater: CharacterBody2D = (load("res://scenes/enemies/rime_skater.tscn") as PackedScene).instantiate() as CharacterBody2D
	skater.position = Vector2(860.0, 500.0)
	arena.add_child(skater)
	skater.call(&"trigger_frost_spit_now")
	if int(skater.call(&"get_active_shard_count")) != 3:
		printerr("FAIL: RimeSkater expected 3 frost shards, got=", skater.call(&"get_active_shard_count"))
		arena.free()
		return false
	skater.free()

	# EclipseWraith: swoop drops 2 crimson ash cinders
	var wraith: CharacterBody2D = (load("res://scenes/enemies/eclipse_wraith.tscn") as PackedScene).instantiate() as CharacterBody2D
	wraith.position = Vector2(720.0, 260.0)
	arena.add_child(wraith)
	wraith.call(&"trigger_swoop_now")
	for _i in range(8):
		wraith.call(&"_physics_process", 0.05)
	if int(wraith.call(&"get_active_cinder_count")) != 2:
		printerr("FAIL: EclipseWraith expected 2 ash cinders during swoop, got=", wraith.call(&"get_active_cinder_count"))
		arena.free()
		return false
	wraith.free()

	arena.free()
	return true


func _test_hollow_shoebill(gs: Node) -> bool:
	_reset_gs(gs)
	gs.set("next_spawn", &"from_p27")
	var r12: Node = (load("res://scenes/rooms/ch01/R12.tscn") as PackedScene).instantiate()
	root.add_child(r12)
	var player: CharacterBody2D = r12.get_node("Player") as CharacterBody2D
	var boss: CharacterBody2D = r12.get_node_or_null("HollowShoebillBoss") as CharacterBody2D
	if boss == null:
		printerr("FAIL: R12 missing HollowShoebillBoss")
		r12.free()
		return false
	if int(boss.call(&"get_phase")) != 1 or boss.global_position.y < 300.0 or boss.global_position.y > 460.0:
		printerr("FAIL: HollowShoebillBoss did not start airborne Phase 1, phase=", boss.call(&"get_phase"), " y=", boss.global_position.y)
		r12.free()
		return false

	boss.call(&"trigger_sonic_scream_now")
	if int(boss.call(&"get_sonic_scream_count")) < 1:
		printerr("FAIL: trigger_sonic_scream_now did not increment count")
		r12.free()
		return false
	boss.call(&"trigger_eagle_dive_now")
	if int(boss.call(&"get_eagle_dive_count")) < 1:
		printerr("FAIL: trigger_eagle_dive_now did not increment count")
		r12.free()
		return false

	# Damage via ShardProjectile & MeleeSlash to drop Phase 1 HP to <= 0 -> WING_SEVER_FINISHER
	var shard_scr: GDScript = load("res://scripts/player/shard_projectile.gd") as GDScript
	var melee_scr: GDScript = load("res://scripts/player/melee_slash.gd") as GDScript
	var hp_p1_start: float = float(boss.get(&"health"))
	var shard: Area2D = shard_scr.new() as Area2D
	shard.set(&"source_body", player)
	r12.add_child(shard)
	shard.call(&"_on_body_entered", boss)
	if is_instance_valid(shard):
		shard.free()
	var slash: Area2D = melee_scr.new() as Area2D
	slash.set(&"source_player", player)
	r12.add_child(slash)
	slash.call(&"_on_body_entered", boss)
	if is_instance_valid(slash):
		slash.free()
	if float(boss.get(&"health")) >= hp_p1_start:
		printerr("FAIL: HollowShoebillBoss ignored ShardProjectile/MeleeSlash damage")
		r12.free()
		return false

	# Finish Phase 1 HP -> WING_SEVER_FINISHER
	boss.call(&"take_damage", 300.0)
	if not bool(boss.call(&"is_wing_severed")):
		printerr("FAIL: HollowShoebillBoss did not sever wing on P1 lethal damage")
		r12.free()
		return false
	if r12.get_node_or_null("SeveredWingDebris") == null:
		printerr("FAIL: SeveredWingDebris not spawned during WING_SEVER_FINISHER")
		r12.free()
		return false

	# Step through WING_SEVER_FINISHER + CRASH_LAND into Phase 2
	for _i in range(45):
		boss.call(&"_physics_process", 0.05)
		if bool(boss.call(&"is_phase_two")):
			break
	if not bool(boss.call(&"is_phase_two")):
		printerr("FAIL: HollowShoebillBoss did not transition to Phase 2")
		r12.free()
		return false
	var p2_max: float = float(boss.get(&"max_health_p2"))
	if absf(float(boss.get(&"health")) - p2_max) > 0.05:
		printerr("FAIL: HollowShoebillBoss did not refill full P2 HP, got=", boss.get(&"health"), " expected=", p2_max)
		r12.free()
		return false

	# Trigger Phase 2 Demolisher rubble throw
	boss.call(&"trigger_rubble_throw_now")
	if int(boss.call(&"get_rubble_throw_count")) < 1:
		printerr("FAIL: trigger_rubble_throw_now did not increment count")
		r12.free()
		return false

	# Lethal Phase 2 damage -> r12_boss_dead, unlocked_poison_shard, sanity refill, unseal ToP27 & ToP13
	player.call(&"set_sanity", 35.0)
	boss.call(&"take_damage", 300.0)
	if not bool(gs.get(&"r12_boss_dead")) or not bool(gs.get(&"unlocked_poison_shard")):
		printerr("FAIL: HollowShoebillBoss P2 defeat missing r12_boss_dead / unlocked_poison_shard")
		r12.free()
		return false
	if absf(float(player.get(&"sanity")) - 100.0) > 0.05:
		printerr("FAIL: HollowShoebillBoss P2 defeat did not refill sanity to 100.0")
		r12.free()
		return false
	if bool(r12.get_node("ToP27").get(&"temporarily_locked")) or bool(r12.get_node("ToP13").get(&"temporarily_locked")):
		printerr("FAIL: HollowShoebillBoss P2 defeat did not unseal ToP27/ToP13")
		r12.free()
		return false
	r12.free()

	# Prepare R12 reload for deferred verification in phase 4
	_reload_r12 = (load("res://scenes/rooms/ch01/R12.tscn") as PackedScene).instantiate()
	root.add_child(_reload_r12)
	return true


func _check_r12_reload_deferred() -> bool:
	if _reload_r12 == null:
		printerr("FAIL: _reload_r12 is null")
		return false
	var wing: Node = _reload_r12.get_node_or_null("SeveredWingDebris")
	var boss: Node = _reload_r12.get_node_or_null("HollowShoebillBoss")
	var ok: bool = true
	if wing == null:
		printerr("FAIL: R12 reload did not respawn SeveredWingDebris")
		ok = false
	if boss != null and not boss.is_queued_for_deletion():
		printerr("FAIL: R12 reload did not free HollowShoebillBoss")
		ok = false
	_reload_r12.free()
	_reload_r12 = null
	if ok:
		print("VERIFY_PHASE4_OK: pngs=12 wavs=5 bfs_30=true reach_78pct=true orig_ch1_intact=true terrains_4=true bunker_pure=true creatures_4=true shoebill_2phase_rubble_reload=true")
	return ok


func _count_class(node: Node, target_class: StringName) -> int:
	var total: int = 0
	var scr: Script = node.get_script() as Script
	if scr != null and scr.get_global_name() == target_class:
		total += 1
	for ch in node.get_children():
		total += _count_class(ch, target_class)
	return total


func _count_any_enemy(node: Node) -> int:
	var enemy_classes: Dictionary = {
		&"HuskCrawler": true, &"SporeTick": true, &"WeepingWatcher": true,
		&"FlayedArchivist": true, &"RatKingBoss": true, &"SluiceMatriarchBoss": true,
		&"UndertowLeech": true, &"BriarStalker": true, &"RimeSkater": true,
		&"EclipseWraith": true, &"HollowShoebillBoss": true,
		&"RoachEnemy": true, &"MoleEnemy": true, &"BatEnemy": true,
		&"GuardEnemy": true, &"ScientistEnemy": true,
		&"RegularRat": true, &"CannibalApexRat": true,
	}
	var total: int = 0
	var scr: Script = node.get_script() as Script
	if scr != null and enemy_classes.has(scr.get_global_name()):
		total += 1
	for ch in node.get_children():
		total += _count_any_enemy(ch)
	return total


func _check_clinical_purity(room: Node, rname: String) -> bool:
	var flora_rot_kinds: Dictionary = {0: true, 1: true, 2: true, 4: true, 5: true, 6: true}
	var stack: Array[Node] = [room]
	while not stack.is_empty():
		var cur: Node = stack.pop_back()
		for ch in cur.get_children():
			stack.append(ch)
		var scr: Script = cur.get_script() as Script
		if scr == null:
			continue
		var gname: StringName = scr.get_global_name()
		if gname == &"HandDrawnProp":
			var tag: StringName = cur.get(&"biome_tag")
			var tex: Texture2D = cur.get(&"texture") as Texture2D
			var tp: String = tex.resource_path if tex != null else ""
			if tag == &"flora" or tag == &"botanical" or "/flora/" in tp:
				printerr("FAIL: wild flora in clinical ", rname, " node=", cur.name)
				return false
		elif gname == &"RotProp":
			if flora_rot_kinds.has(int(cur.get(&"kind"))):
				printerr("FAIL: wild RotProp flora in clinical ", rname, " node=", cur.name)
				return false
	return true


func _check_platform_reach(room: Node, rname: String, max_step_y: float, max_gap_x: float) -> bool:
	var solids: Node = room.get_node_or_null("Solids")
	if solids == null:
		return false
	var platforms: Array[Rect2] = []
	for child in solids.get_children():
		if not (child is CollisionShape2D):
			continue
		var cs: CollisionShape2D = child as CollisionShape2D
		if not (cs.shape is RectangleShape2D):
			continue
		var sz: Vector2 = (cs.shape as RectangleShape2D).size
		if sz.x > sz.y and cs.position.y > 100.0:
			platforms.append(Rect2(cs.position - sz * 0.5, sz))
	if platforms.size() <= 1:
		return true
	platforms.sort_custom(func(a: Rect2, b: Rect2) -> bool: return a.position.y > b.position.y)
	for i in range(1, platforms.size()):
		var upper: Rect2 = platforms[i]
		var reachable: bool = false
		for j in range(i):
			var lower: Rect2 = platforms[j]
			var dy: float = lower.position.y - upper.position.y
			if dy > max_step_y:
				continue
			var dx: float = 0.0
			if upper.end.x < lower.position.x:
				dx = lower.position.x - upper.end.x
			elif lower.end.x < upper.position.x:
				dx = upper.position.x - lower.end.x
			if dx <= max_gap_x:
				reachable = true
				break
		if not reachable:
			printerr("FAIL: unreachable platform (>78%% reach) in ", rname, " rect=", upper)
			return false
	return true


func _verify_bfs_30(gs: Node) -> bool:
	var adj: Dictionary = {}
	var spawns_by_room: Dictionary = {}
	var edges: Array[Dictionary] = []

	for rname in ALL_30_ROOMS:
		_reset_gs(gs)
		var rpath: String = "res://scenes/rooms/ch01/%s.tscn" % rname
		var rm: Node = (load(rpath) as PackedScene).instantiate()
		root.add_child(rm)
		var sp_set: Dictionary = {}
		var sp_root: Node = rm.get_node_or_null("Spawns")
		if sp_root != null:
			for m in sp_root.get_children():
				sp_set[String(m.name)] = true
		spawns_by_room[rpath] = sp_set
		var nbrs: Array[String] = []
		for ch in rm.get_children():
			var scr: Script = ch.get_script() as Script
			if scr != null and scr.get_global_name() == &"DoorTrigger":
				var ts: String = String(ch.get(&"target_scene"))
				var tsp: String = String(ch.get(&"target_spawn"))
				if not ts.is_empty():
					nbrs.append(ts)
					edges.append({"from": rpath, "to": ts, "spawn": tsp})
		adj[rpath] = nbrs
		rm.free()

	for e in edges:
		var dst: String = String(e["to"])
		var sp: String = String(e["spawn"])
		if not spawns_by_room.has(dst):
			printerr("FAIL: DoorTrigger target missing from 30-room graph: ", e)
			return false
		if not (spawns_by_room[dst] as Dictionary).has(sp):
			printerr("FAIL: DoorTrigger spawn missing: ", e)
			return false

	var start: String = "res://scenes/rooms/ch01/R1.tscn"
	var visited: Dictionary = {start: true}
	var queue: Array[String] = [start]
	while not queue.is_empty():
		var cur: String = queue.pop_front()
		for nxt in (adj.get(cur, []) as Array):
			var ns: String = String(nxt)
			if not visited.has(ns):
				visited[ns] = true
				queue.append(ns)
	if visited.size() != 30:
		printerr("FAIL: BFS reached only ", visited.size(), "/30 rooms")
		return false
	return true


func _reset_gs(gs: Node) -> void:
	gs.set("_fade_phase", 0)
	gs.set("_fade_timer", 0.0)
	gs.set("_pending_scene", "")
	gs.call("_set_fade_alpha", 0.0)
	gs.set("sanity", 100.0)
	gs.set("death_count", 0)
	gs.set("p4_shortcut_open", false)
	gs.set("p10_miniboss_dead", false)
	gs.set("has_boss_key", false)
	gs.set("r12_gate_open", false)
	gs.set("r12_boss_dead", false)
	gs.set("rat_king_dead", false)
	gs.set("unlocked_poison_shard", false)
	gs.set("unlocked_greed_siphon", false)
	gs.set("chapter01_complete", false)
	gs.set("pickup_p4_taken", false)
	gs.set("pickup_r8_taken", false)
	gs.set("pickup_p11_taken", false)
	gs.set("seal_cistern", false)
	gs.set("seal_prison", false)
	gs.set("seal_burrow", false)
	gs.set("checkpoint_room", "res://scenes/rooms/ch01/R1.tscn")
	gs.set("checkpoint_spawn", "start")
	gs.set("next_spawn", &"start")
	(gs.get("pickup_ids_taken") as Dictionary).clear()
	(gs.get("flags") as Dictionary).clear()
