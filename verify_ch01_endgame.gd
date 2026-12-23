extends SceneTree

var _phase: int = 0
var _ticks: int = 0
var _ground: StaticBody2D = null
var _m_player: CharacterBody2D = null
var _start_pos: Vector2 = Vector2.ZERO
var _apex: float = 0.0
var _airborne: bool = false
var _measured_apex: float = 0.0
var _measured_reach: float = 0.0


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
		_phase = 4
		var ok: bool = _run_endgame_checks()
		quit(0 if ok else 1)
		return true
	return false


func _run_endgame_checks() -> bool:
	var gs: Node = root.get_node_or_null("GameState")
	if gs == null:
		printerr("FAIL: GameState autoload missing")
		return false

	# 1. All 7 new finale PNG assets load non-null
	var assets: Array[String] = [
		"res://assets/art/ch01/enemies/spore_tick_sheet.png",
		"res://assets/art/ch01/enemies/grafted_choir_sheet.png",
		"res://assets/art/ch01/enemies/rat_king_sheet.png",
		"res://assets/art/ch01/murals/containment_rib_arch.png",
		"res://assets/art/ch01/murals/crypt_bone_pile.png",
		"res://assets/art/ch01/murals/slumped_predecessor.png",
		"res://assets/art/ch01/murals/false_horizon_shafts.png",
	]
	for apath in assets:
		if load(apath) as Texture2D == null:
			printerr("FAIL: asset failed to load: ", apath)
			return false

	# 2. Shader uniforms glitch_impulse & dread_override exist and compile cleanly
	var sh: Shader = load("res://shaders/sanity_darkness.gdshader") as Shader
	if sh == null:
		printerr("FAIL: sanity_darkness.gdshader missing")
		return false
	var uniform_names: Dictionary = {}
	for u in sh.get_shader_uniform_list():
		uniform_names[String(u["name"])] = true
	if not uniform_names.has("glitch_impulse") or not uniform_names.has("dread_override"):
		printerr("FAIL: shader missing glitch_impulse or dread_override uniform")
		return false

	var max_step_y: float = _measured_apex * 0.78
	var max_gap_x: float = _measured_reach * 0.78

	# 3. Verify R12, P13, P14, R15 instantiate, z_index < 0 for all background props, <=78% jump reach
	for rpath in [
		"res://scenes/rooms/ch01/R12.tscn",
		"res://scenes/rooms/ch01/P13.tscn",
		"res://scenes/rooms/ch01/P14.tscn",
		"res://scenes/rooms/ch01/R15.tscn",
	]:
		_reset_gs(gs)
		var rm: Node = (load(rpath) as PackedScene).instantiate()
		root.add_child(rm)
		if not _check_bg_z_index(rm, rpath):
			rm.free()
			return false
		if not _check_room_platform_metrics(rm, rpath, max_step_y, max_gap_x):
			rm.free()
			return false
		rm.free()

	# 4. R12 clinical purity (0 wild flora), 7 observation WatchingEyes, hyperglitch cooldown/decay,
	#    HollowShoebillBoss Phase 1 (airborne) -> Wing-Sever Finisher -> SeveredWingDebris -> Phase 2 -> defeat, Poison Shard +35%
	_reset_gs(gs)
	gs.set("next_spawn", &"from_p27")
	var r12: Node = (load("res://scenes/rooms/ch01/R12.tscn") as PackedScene).instantiate()
	root.add_child(r12)
	if not _check_r12_purity_and_gallery(r12):
		r12.free()
		return false

	# Test hyperglitch delta decay & 0.45s photosensitivity cooldown
	var r12_player: CharacterBody2D = r12.get_node("Player") as CharacterBody2D
	r12_player.call("take_heavy_hit", 10.0, 0.0)
	if float(r12.call("get_glitch_impulse")) < 0.80:
		printerr("FAIL: heavy hit did not trigger hyperglitch impulse")
		r12.free()
		return false
	# Decay over 0.30s -> should reach 0.0; re-trigger at 0.30s (< 0.45s cooldown) must be blocked
	for _i in range(6):
		r12.call("_process", 0.05)
	if float(r12.call("get_glitch_impulse")) > 0.01:
		printerr("FAIL: glitch_impulse did not decay within 0.30s")
		r12.free()
		return false
	gs.call("emit_hyperglitch", 0.9)
	if float(r12.call("get_glitch_impulse")) > 0.01:
		printerr("FAIL: hyperglitch bypassed 0.45s photosensitivity cooldown")
		r12.free()
		return false
	# Advance past 0.45s cooldown
	for _i in range(5):
		r12.call("_process", 0.05)

	# HollowShoebillBoss tick cap <= 2
	var boss: CharacterBody2D = r12.get_node("HollowShoebillBoss") as CharacterBody2D
	boss.call("spawn_ticks_now")
	boss.call("spawn_ticks_now")
	boss.call("spawn_ticks_now")
	if int(boss.call("get_active_tick_count")) != 2:
		printerr("FAIL: HollowShoebillBoss failed to cap SporeTick adds <= 2, got=", boss.call("get_active_tick_count"))
		r12.free()
		return false

	# Verify ShardProjectile base damage BEFORE Poison Shard unlock
	var shard_scr: GDScript = load("res://scripts/player/shard_projectile.gd") as GDScript
	var base_shard: Area2D = shard_scr.new() as Area2D
	r12.add_child(base_shard)
	var base_dmg: float = float(base_shard.call("get_effective_damage"))
	base_shard.free()

	# Phase 1 airborne -> Wing-Sever Finisher -> SeveredWingDebris -> Phase 2 crash-land
	if int(boss.call("get_phase")) != 1 or boss.global_position.y > 460.0:
		printerr("FAIL: HollowShoebillBoss did not start airborne in Phase 1, phase=", boss.call("get_phase"), " y=", boss.global_position.y)
		r12.free()
		return false
	boss.call("take_damage", 240.0) # lethal P1 -> WING_SEVER_FINISHER
	if not bool(boss.call("is_wing_severed")) or r12.get_node_or_null("SeveredWingDebris") == null:
		printerr("FAIL: HollowShoebillBoss P1 lethal hit did not trigger wing sever + SeveredWingDebris")
		r12.free()
		return false
	if float(r12.call("get_glitch_impulse")) < 0.90:
		printerr("FAIL: HollowShoebillBoss wing-sever finisher did not trigger hyperglitch")
		r12.free()
		return false
	for _i in range(45):
		boss.call("_physics_process", 0.05)
		r12.call("_process", 0.05)
		if bool(boss.call("is_phase_two")):
			break
	for _i in range(20):
		r12.call("_process", 0.05)
	if not bool(boss.call("is_phase_two")):
		printerr("FAIL: HollowShoebillBoss did not complete crash-land into Phase 2")
		r12.free()
		return false
	if float(r12.call("get_dread_override")) < 0.60:
		printerr("FAIL: Phase 2 did not ramp dread_override -> 0.65, got=", r12.call("get_dread_override"))
		r12.free()
		return false
	r12_player.call("set_sanity", 40.0)
	boss.call("take_damage", 260.0) # Lethal Phase 2!

	if not bool(gs.get("r12_boss_dead")) or not bool(gs.get("unlocked_poison_shard")):
		printerr("FAIL: HollowShoebillBoss death did not set r12_boss_dead + unlocked_poison_shard")
		r12.free()
		return false
	if absf(float(r12_player.get("sanity")) - 100.0) > 0.05:
		printerr("FAIL: HollowShoebillBoss death did not refill sanity to 100.0")
		r12.free()
		return false
	if bool(r12.get_node("ToP13").get("temporarily_locked")) or bool(r12.get_node("ToP27").get("temporarily_locked")):
		printerr("FAIL: HollowShoebillBoss death did not unseal ToP13 & ToP27")
		r12.free()
		return false
	if r12.get_node_or_null("SeveredWingDebris") == null:
		printerr("FAIL: HollowShoebillBoss death did not keep SeveredWingDebris on floor")
		r12.free()
		return false

	# Verify +35% Poison Shard damage after unlock
	var up_shard: Area2D = shard_scr.new() as Area2D
	r12.add_child(up_shard)
	var up_dmg: float = float(up_shard.call("get_effective_damage"))
	up_shard.free()
	if absf(up_dmg - base_dmg * 1.35) > 0.05:
		printerr("FAIL: unlocked_poison_shard did not grant +35% damage: base=", base_dmg, " up=", up_dmg)
		r12.free()
		return false
	r12.free()

	# Reload R12 -> boss stays dead & unseals exits
	var r12_re: Node = (load("res://scenes/rooms/ch01/R12.tscn") as PackedScene).instantiate()
	root.add_child(r12_re)
	var dead_boss: Node = r12_re.get_node_or_null("HollowShoebillBoss")
	if dead_boss != null and not dead_boss.is_queued_for_deletion():
		printerr("FAIL: HollowShoebillBoss respawned on R12 reload")
		r12_re.free()
		return false
	r12_re.free()

	# 5. P13 Funeral Controller: letterbox compression, delayed shadow echo, dread_override ramp,
	#    false-horizon reveal, End Card, and reset_run()
	_reset_gs(gs)
	gs.set("r12_boss_dead", true)
	gs.set("death_count", 2)
	gs.set("next_spawn", &"from_r12")
	var p13: Node = (load("res://scenes/rooms/ch01/P13.tscn") as PackedScene).instantiate()
	root.add_child(p13)
	var p13_player: Node2D = p13.get_node("Player") as Node2D
	var ctrl: Node = p13.get_node("P13FuneralController")
	# Walk east in steps so history accumulates for delayed 5-FPS shadow echo
	for step_i in range(1, 21):
		p13_player.global_position = Vector2(180.0 + float(step_i) * 90.0, 719.0)
		ctrl.call("_process", 0.10)
		p13.call("_process", 0.10)
	var lb_h: float = float(ctrl.call("get_letterbox_height"))
	var shadow_pos: Vector2 = ctrl.call("get_shadow_echo_position")
	var p13_dread: float = float(p13.call("get_dread_override"))
	if lb_h < 50.0 or shadow_pos.x >= p13_player.global_position.x - 10.0 or p13_dread < 0.60:
		printerr("FAIL: P13 funeral walk metrics invalid lb=", lb_h, " shadow_x=", shadow_pos.x, " player_x=", p13_player.global_position.x, " dread=", p13_dread)
		p13.free()
		return false
	if "His lamp went out" not in String(p13.call("get_last_whisper_text")):
		printerr("FAIL: P13 predecessor proximity caption did not fire: ", p13.call("get_last_whisper_text"))
		p13.free()
		return false

	# Step into east pale fissure -> false-horizon reveal + chapter01_complete + End Card after 1.2s
	p13_player.global_position = Vector2(2260.0, 719.0)
	ctrl.call("_process", 0.05)
	if not bool(ctrl.call("is_reveal_triggered")) or not bool(gs.get("chapter01_complete")):
		printerr("FAIL: P13 east fissure did not trigger false-horizon reveal & chapter01_complete")
		p13.free()
		return false
	for _i in range(30):
		ctrl.call("_process", 0.05)
	if not bool(ctrl.call("is_end_card_visible")):
		printerr("FAIL: P13 End Card did not fade in after 1.2s reveal hold")
		p13.free()
		return false
	if String(ctrl.call("get_end_card_title")) != "CHAPTER 01: THE SUNKEN HUSK -- COMPLETE":
		printerr("FAIL: P13 End Card title mismatch: ", ctrl.call("get_end_card_title"))
		p13.free()
		return false
	ctrl.call("press_restart_button")
	if bool(gs.get("chapter01_complete")) or bool(gs.get("r12_boss_dead")) or int(gs.get("death_count")) != 0:
		printerr("FAIL: GameState.reset_run() did not cleanly reset flags/death_count")
		p13.free()
		return false
	p13.free()

	# 6. R15 RatKingBoss: tick cap <= 2, death sets rat_king_dead + unlocked_greed_siphon (+30 sanity/kill)
	_reset_gs(gs)
	gs.set("next_spawn", &"from_p14")
	var r15: Node = (load("res://scenes/rooms/ch01/R15.tscn") as PackedScene).instantiate()
	root.add_child(r15)
	var r15_player: Node = r15.get_node("Player")
	var rat: CharacterBody2D = r15.get_node("RatKingBoss") as CharacterBody2D
	rat.call("spawn_ticks_now")
	rat.call("spawn_ticks_now")
	rat.call("spawn_ticks_now")
	if int(rat.call("get_active_tick_count")) != 2:
		printerr("FAIL: RatKingBoss failed to cap SporeTick adds <= 2")
		r15.free()
		return false
	rat.call("take_damage", 100.0)
	rat.call("take_damage", 120.0)
	if not bool(gs.get("rat_king_dead")) or not bool(gs.get("unlocked_greed_siphon")):
		printerr("FAIL: RatKingBoss death did not set rat_king_dead + unlocked_greed_siphon")
		r15.free()
		return false
	# Verify Greed Siphon awards +30.0 sanity on normal enemy kill
	r15_player.call("set_sanity", 50.0)
	gs.call("notify_enemy_killed", 20.0)
	if absf(float(r15_player.get("sanity")) - 80.0) > 0.05:
		printerr("FAIL: unlocked_greed_siphon did not upgrade kill reward to +30.0, sanity=", r15_player.get("sanity"))
		r15.free()
		return false
	if String(r15.get_node("ToP0").get("locked_message")) != "UNDERCROFT P0 -- SEALED BEYOND THIS CHAPTER":
		printerr("FAIL: R15 P0 grate prompt mismatch")
		r15.free()
		return false
	r15.free()

	# 7. Full Chapter 01 world graph door/spawn resolution across ALL 30 rooms (critical + optional paths)
	if not _verify_full_ch01_graph(gs):
		return false

	print("VERIFY_ENDGAME_OK: assets=7 glitch_dread=true r12_pure_7eyes=true shoebill_p2_poison_shard=true p13_funeral_reset=true ratking_greed_siphon=true graph_rooms=30")
	return true


func _check_r12_purity_and_gallery(room: Node) -> bool:
	var flora_rot_kinds: Dictionary = {0: true, 1: true, 2: true, 4: true, 5: true, 6: true}
	var eye_count: int = 0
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
			var tag: StringName = cur.get("biome_tag")
			var tex: Texture2D = cur.get("texture") as Texture2D
			var tp: String = tex.resource_path if tex != null else ""
			if tag == &"flora" or "/flora/" in tp:
				printerr("FAIL: wild flora found in clinical R12: ", cur.name)
				return false
		elif gname == &"RotProp":
			if flora_rot_kinds.has(int(cur.get("kind"))):
				printerr("FAIL: wild RotProp flora found in clinical R12: ", cur.name)
				return false
		elif gname == &"WatchingEye":
			eye_count += 1
	if eye_count < 7:
		printerr("FAIL: R12 expected >= 7 observation-gallery WatchingEyes, got=", eye_count)
		return false
	return true


func _check_bg_z_index(room: Node, spath: String) -> bool:
	var art: Node = room.get_node_or_null("HandDrawnArt")
	if art == null:
		return true
	var stack: Array[Node] = [art]
	while not stack.is_empty():
		var cur: Node = stack.pop_back()
		for ch in cur.get_children():
			stack.append(ch)
		var scr: Script = cur.get_script() as Script
		if scr == null:
			continue
		var gname: StringName = scr.get_global_name()
		if gname == &"HandDrawnProp":
			var n2d: Node2D = cur as Node2D
			if n2d.z_index >= 0:
				printerr("FAIL: HandDrawnProp non-background z_index=", n2d.z_index, " in ", spath, " node=", cur.name)
				return false
	return true


func _verify_full_ch01_graph(gs: Node) -> bool:
	var all_rooms: Array[String] = [
		"res://scenes/rooms/ch01/R1.tscn",
		"res://scenes/rooms/ch01/P1.tscn",
		"res://scenes/rooms/ch01/P2.tscn",
		"res://scenes/rooms/ch01/R_SCI.tscn",
		"res://scenes/rooms/ch01/P3.tscn",
		"res://scenes/rooms/ch01/P4.tscn",
		"res://scenes/rooms/ch01/P5.tscn",
		"res://scenes/rooms/ch01/P6.tscn",
		"res://scenes/rooms/ch01/R8.tscn",
		"res://scenes/rooms/ch01/P9.tscn",
		"res://scenes/rooms/ch01/P10.tscn",
		"res://scenes/rooms/ch01/P11.tscn",
		"res://scenes/rooms/ch01/R12.tscn",
		"res://scenes/rooms/ch01/P13.tscn",
		"res://scenes/rooms/ch01/P14.tscn",
		"res://scenes/rooms/ch01/R15.tscn",
		"res://scenes/rooms/ch01/P16.tscn",
		"res://scenes/rooms/ch01/P17.tscn",
		"res://scenes/rooms/ch01/R16.tscn",
		"res://scenes/rooms/ch01/P18.tscn",
		"res://scenes/rooms/ch01/P19.tscn",
		"res://scenes/rooms/ch01/P20.tscn",
		"res://scenes/rooms/ch01/P21.tscn",
		"res://scenes/rooms/ch01/P22.tscn",
		"res://scenes/rooms/ch01/P23.tscn",
		"res://scenes/rooms/ch01/P24.tscn",
		"res://scenes/rooms/ch01/P25.tscn",
		"res://scenes/rooms/ch01/P26.tscn",
		"res://scenes/rooms/ch01/P27.tscn",
		"res://scenes/rooms/ch01/R17.tscn",
	]
	var spawns_by_room: Dictionary = {}
	var doors_to_check: Array[Dictionary] = []

	for rpath in all_rooms:
		_reset_gs(gs)
		var rm: Node = (load(rpath) as PackedScene).instantiate()
		root.add_child(rm)
		var sp_set: Dictionary = {}
		var sp_root: Node = rm.get_node_or_null("Spawns")
		if sp_root != null:
			for m in sp_root.get_children():
				sp_set[String(m.name)] = true
		spawns_by_room[rpath] = sp_set
		for ch in rm.get_children():
			var scr: Script = ch.get_script() as Script
			if scr != null and scr.get_global_name() == &"DoorTrigger":
				var ts: String = String(ch.get("target_scene"))
				var tsp: String = String(ch.get("target_spawn"))
				var lf: StringName = ch.get("locked_flag")
				if not ts.is_empty():
					doors_to_check.append({"from": rpath, "node": String(ch.name), "to": ts, "spawn": tsp})
				elif lf.is_empty():
					printerr("FAIL: unguarded empty DoorTrigger in ", rpath, " node=", ch.name)
					rm.free()
					return false
		rm.free()

	for d in doors_to_check:
		var target_room: String = String(d["to"])
		var target_spawn: String = String(d["spawn"])
		if not spawns_by_room.has(target_room):
			printerr("FAIL: DoorTrigger target not in Chapter 01 rooms: ", d)
			return false
		var sp_dict: Dictionary = spawns_by_room[target_room] as Dictionary
		if not sp_dict.has(target_spawn):
			printerr("FAIL: DoorTrigger target_spawn missing: ", d)
			return false
	return true


func _check_room_platform_metrics(room: Node, spath: String, max_step_y: float, max_gap_x: float) -> bool:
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
			printerr("FAIL: unreachable platform (>78%% reach) in ", spath, " rect=", upper)
			return false
	return true


func _reset_gs(gs: Node) -> void:
	gs.set("_fade_phase", 0)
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
	var pdict: Dictionary = gs.get("pickup_ids_taken")
	pdict.clear()
	var fdict: Dictionary = gs.get("flags")
	fdict.clear()
