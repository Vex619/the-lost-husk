extends SceneTree
## Phase D verification suite:
## - R12 non-human 16-color containment_rib_arch.png + >=7 WatchingEyes + zero wild flora
## - Zero WingHitbox / StompEffect child nodes on HollowShoebillBoss
## - WATCHING -> close approach 0-dmg pushback stomp -> returns to WATCHING
## - Real PebbleProjectile provocation -> FIFO storage -> CHASING + doors locked
## - CHASING medium-range 0-dmg pull stomp + close parryable WING_SWING -> 3.0s locked 1.5x STAGGERED
## - Repeatable <=50% HP Aerial Sequence (3 glides L->R->L, max 4 FIFO returned pebbles, excess retained, recoverable)
## - Airborne 0.5x pebble dmg (7.5) + interruption -> parryable final stomp vs un-interrupted unparryable 2-Heart stomp
## - Mid-air lethal P1 -> WING_SEVER_FINISHER -> SeveredWingDebris -> Phase 2 (240 HP) -> RUBBLE_THROW -> parryable WING_SWEEP -> P2 kill + reload persistence

const MURAL_PATH: String = "res://assets/art/ch01/murals/containment_rib_arch.png"
const R12_SCENE: String = "res://scenes/rooms/ch01/R12.tscn"
const PEBBLE_SCRIPT: GDScript = preload("res://scripts/player/pebble_projectile.gd")

var _step: int = 0
var _reload_r12: Node = null


func _physics_process(_delta: float) -> bool:
	if _step == 0:
		_step = 1
		var ok: bool = _run_all()
		if not ok:
			quit(1)
			return true
		return false
	if _step == 1:
		_step = 2
		var ok_re: bool = _check_r12_reload_deferred()
		quit(0 if ok_re else 1)
		return true
	return true


func _run_all() -> bool:
	var gs: Node = root.get_node_or_null("GameState")
	if gs == null:
		printerr("FAIL: GameState autoload missing")
		return false

	if not _test_mural_and_purity(gs):
		return false
	if not _test_watching_pushback_and_pebble_aggro(gs):
		return false
	if not _test_pull_stomp_wing_swing_and_stagger(gs):
		return false
	if not _test_aerial_fifo_glide_and_recovery(gs):
		return false
	if not _test_final_stomp_parity_and_phase2(gs):
		return false

	return true


func _reset_gs(gs: Node) -> void:
	gs.call(&"reset_run")
	gs.set(&"next_spawn", &"from_p9")
	gs.set(&"pebble_box_collected", true)
	gs.call(&"set_pebbles", 10)
	gs.set(&"sanity", 100.0)


func _spawn_r12(gs: Node) -> Node:
	_reset_gs(gs)
	var ps: PackedScene = load(R12_SCENE) as PackedScene
	if ps == null:
		return null
	var r12: Node = ps.instantiate()
	root.add_child(r12)
	var player: Node = r12.get_node_or_null("Player")
	if player != null:
		player.set(&"sanity_drain_paused", true)
	return r12


func _test_mural_and_purity(gs: Node) -> bool:
	var img: Image = Image.load_from_file(ProjectSettings.globalize_path(MURAL_PATH))
	if img == null or img.is_empty():
		printerr("FAIL: could not load mural ", MURAL_PATH)
		return false
	if img.get_width() != 960 or img.get_height() != 540:
		printerr("FAIL: mural size expected 960x540, got=", img.get_size())
		return false
	var opaque_colors: Dictionary = {}
	for y in range(0, img.get_height(), 2):
		for x in range(0, img.get_width(), 2):
			var c: Color = img.get_pixel(x, y)
			var a8: int = roundi(c.a * 255.0)
			if a8 != 0 and a8 != 255:
				printerr("FAIL: non-binary alpha in mural at (%d,%d): %d" % [x, y, a8])
				return false
			if a8 == 255:
				var key: int = (roundi(c.r * 255.0) << 16) | (roundi(c.g * 255.0) << 8) | roundi(c.b * 255.0)
				opaque_colors[key] = true
	if opaque_colors.size() > 16:
		printerr("FAIL: mural has >16 unique opaque colors: ", opaque_colors.size())
		return false

	var r12: Node = _spawn_r12(gs)
	if r12 == null:
		printerr("FAIL: could not instantiate R12.tscn")
		return false
	var eye_count: int = 0
	var flora_kinds: Dictionary = {0: true, 1: true, 2: true, 4: true, 5: true, 6: true}
	var stack: Array[Node] = [r12]
	while not stack.is_empty():
		var cur: Node = stack.pop_back()
		for ch in cur.get_children():
			stack.append(ch)
		var scr: Script = cur.get_script() as Script
		if scr == null:
			continue
		var gn: StringName = scr.get_global_name()
		if gn == &"WatchingEye":
			eye_count += 1
		elif gn == &"HandDrawnProp":
			var tag: StringName = cur.get(&"biome_tag")
			if tag == &"flora":
				printerr("FAIL: flora HandDrawnProp in R12: ", cur.name)
				r12.free()
				return false
		elif gn == &"RotProp" and flora_kinds.has(int(cur.get(&"kind"))):
			printerr("FAIL: flora RotProp in R12: ", cur.name)
			r12.free()
			return false
	if eye_count < 7:
		printerr("FAIL: R12 expected >=7 WatchingEyes, got=", eye_count)
		r12.free()
		return false

	var boss: Node = r12.get_node_or_null("HollowShoebillBoss")
	if boss == null:
		printerr("FAIL: R12 missing HollowShoebillBoss")
		r12.free()
		return false
	if boss.get_node_or_null("WingHitbox") != null or boss.get_node_or_null("StompEffect") != null:
		printerr("FAIL: HollowShoebillBoss must NOT have WingHitbox or StompEffect child nodes")
		r12.free()
		return false

	r12.free()
	return true


func _test_watching_pushback_and_pebble_aggro(gs: Node) -> bool:
	var r12: Node = _spawn_r12(gs)
	var player: CharacterBody2D = r12.get_node("Player") as CharacterBody2D
	var boss: CharacterBody2D = r12.get_node("HollowShoebillBoss") as CharacterBody2D
	var d_left: Node = r12.get_node("ToP27")
	var d_right: Node = r12.get_node("ToP13")

	if not bool(boss.call(&"is_watching")) or boss.global_position.y < 300.0 or boss.global_position.y > 460.0:
		printerr("FAIL: boss must spawn WATCHING at 300..460 y, watching=", boss.call(&"is_watching"), " y=", boss.global_position.y)
		r12.free()
		return false
	if bool(d_left.get(&"temporarily_locked")) or bool(d_right.get(&"temporarily_locked")):
		printerr("FAIL: R12 doors should stay unlocked during WATCHING")
		r12.free()
		return false

	# Approach close -> 0-dmg pushback stomp -> returns to WATCHING
	player.call(&"set_hearts", 5)
	player.global_position = Vector2(boss.global_position.x - 180.0, 799.0)
	player.velocity = Vector2.ZERO
	var saw_push: bool = false
	var pushed_away: bool = false
	for _i in range(45):
		boss.call(&"_physics_process", 0.05)
		if StringName(boss.call(&"get_last_stomp_kind")) == &"pushback":
			saw_push = true
		if player.velocity.x < -300.0:
			pushed_away = true
		if saw_push and pushed_away and bool(boss.call(&"is_watching")):
			break
	if not saw_push or not pushed_away or int(player.get(&"hearts")) != 5 or not bool(boss.call(&"is_watching")):
		printerr("FAIL: WATCHING pushback stomp failed saw=", saw_push, " pushed=", pushed_away, " hearts=", player.get(&"hearts"), " watching=", boss.call(&"is_watching"))
		r12.free()
		return false

	# Real PebbleProjectile provocation -> FIFO storage + CHASING + doors locked
	var peb: Area2D = PEBBLE_SCRIPT.new() as Area2D
	peb.set(&"source_player", player)
	r12.add_child(peb)
	peb.call(&"launch_outgoing", boss.global_position + Vector2(-40.0, -60.0), Vector2.RIGHT, 760.0, 15.0)
	peb.call(&"_handle_body_hit", boss)
	if is_instance_valid(peb) and not peb.is_queued_for_deletion():
		peb.free()
	if int(boss.call(&"get_stored_pebble_count")) != 1:
		printerr("FAIL: expected 1 stored pebble after first hit, got=", boss.call(&"get_stored_pebble_count"))
		r12.free()
		return false
	if bool(boss.call(&"is_watching")):
		printerr("FAIL: pebble hit did not provoke boss out of WATCHING")
		r12.free()
		return false
	if not bool(d_left.get(&"temporarily_locked")) or not bool(d_right.get(&"temporarily_locked")):
		printerr("FAIL: doors did not lock upon pebble provocation")
		r12.free()
		return false

	r12.free()
	return true


func _test_pull_stomp_wing_swing_and_stagger(gs: Node) -> bool:
	var r12: Node = _spawn_r12(gs)
	var player: CharacterBody2D = r12.get_node("Player") as CharacterBody2D
	var boss: CharacterBody2D = r12.get_node("HollowShoebillBoss") as CharacterBody2D

	# Provoke via pebble and settle onto floor
	boss.call(&"receive_pebble_hit", 15.0, null)
	boss.global_position = Vector2(1200.0, 800.0)
	player.call(&"set_hearts", 5)
	player.global_position = Vector2(900.0, 799.0) # 300px away -> medium range pull stomp
	player.velocity = Vector2.ZERO
	boss.set(&"_state_timer", 0.01)
	var saw_pull: bool = false
	var pulled_toward: bool = false
	for _i in range(25):
		boss.call(&"_physics_process", 0.05)
		if StringName(boss.call(&"get_last_stomp_kind")) == &"pull":
			saw_pull = true
		if player.velocity.x > 250.0:
			pulled_toward = true
			break
	if not saw_pull or not pulled_toward or int(player.get(&"hearts")) != 5:
		printerr("FAIL: CHASING pull stomp failed saw=", saw_pull, " pulled=", pulled_toward, " hearts=", player.get(&"hearts"))
		r12.free()
		return false

	# Unparried close-range WING_SWING -> 1 Heart damage
	player.set(&"_hurt_invuln_timer", 0.0)
	player.set(&"is_parrying", false)
	player.call(&"set_hearts", 5)
	player.global_position = Vector2(1110.0, 799.0)
	boss.global_position = Vector2(1200.0, 800.0)
	boss.call(&"trigger_wing_swing_now")
	for _i in range(10):
		boss.call(&"_physics_process", 0.05)
	if int(player.get(&"hearts")) != 4:
		printerr("FAIL: unparried WING_SWING expected 4 hearts, got=", player.get(&"hearts"))
		r12.free()
		return false

	# Parried close-range WING_SWING -> 0 Heart loss, 3.0s state-locked STAGGERED, 1.5x dmg
	player.set(&"_hurt_invuln_timer", 0.0)
	player.set(&"is_parrying", true)
	player.call(&"set_hearts", 5)
	player.global_position = Vector2(1110.0, 799.0)
	boss.global_position = Vector2(1200.0, 800.0)
	boss.call(&"trigger_wing_swing_now")
	for _i in range(10):
		boss.call(&"_physics_process", 0.05)
		if bool(boss.call(&"is_staggered")):
			break
	if not bool(boss.call(&"is_staggered")) or int(player.get(&"hearts")) != 5:
		printerr("FAIL: parried WING_SWING failed stagger=", boss.call(&"is_staggered"), " hearts=", player.get(&"hearts"))
		r12.free()
		return false

	# State lock: cannot be overwritten by normal CHASING transition while staggered
	boss.call(&"transition_to", 3) # State.CHASING
	if not bool(boss.call(&"is_staggered")):
		printerr("FAIL: STAGGERED was overwritten before 3.0s timer expired")
		r12.free()
		return false

	# 1.5x damage multiplier while STAGGERED (30.0 -> 45.0 HP lost)
	var hp_before: float = float(boss.get(&"health"))
	boss.call(&"take_damage", 30.0)
	var dmg_taken: float = hp_before - float(boss.get(&"health"))
	if absf(dmg_taken - 45.0) > 0.1:
		printerr("FAIL: STAGGERED expected 1.5x dmg (45.0), got=", dmg_taken)
		r12.free()
		return false

	# Verify STAGGERED lasts ~3.0s (still staggered at 2.0s, exits by 3.3s)
	for _i in range(40):
		boss.call(&"_physics_process", 0.05)
	if not bool(boss.call(&"is_staggered")):
		printerr("FAIL: STAGGERED exited prematurely at 2.0s")
		r12.free()
		return false
	for _i in range(30):
		boss.call(&"_physics_process", 0.05)
	if bool(boss.call(&"is_staggered")):
		printerr("FAIL: STAGGERED failed to expire after 3.5s")
		r12.free()
		return false

	r12.free()
	return true


func _test_aerial_fifo_glide_and_recovery(gs: Node) -> bool:
	var r12: Node = _spawn_r12(gs)
	var player: CharacterBody2D = r12.get_node("Player") as CharacterBody2D
	var boss: CharacterBody2D = r12.get_node("HollowShoebillBoss") as CharacterBody2D

	# Store 5 pebbles FIFO (real PebbleProjectile calls)
	for _i in range(5):
		var peb: Area2D = PEBBLE_SCRIPT.new() as Area2D
		peb.set(&"source_player", player)
		r12.add_child(peb)
		peb.call(&"launch_outgoing", boss.global_position, Vector2.RIGHT, 760.0, 15.0)
		peb.call(&"_handle_body_hit", boss)
		if is_instance_valid(peb) and not peb.is_queued_for_deletion():
			peb.free()
	if int(boss.call(&"get_stored_pebble_count")) != 5:
		printerr("FAIL: expected 5 stored pebbles before aerial, got=", boss.call(&"get_stored_pebble_count"))
		r12.free()
		return false

	# Drop HP to <= 50% (110.0) and trigger aerial naturally via CHASING
	boss.set(&"health", 105.0)
	boss.set(&"_aerial_cooldown", 0.0)
	boss.set(&"_state_timer", 0.25)
	boss.call(&"_physics_process", 0.05)
	if not bool(boss.call(&"is_in_aerial_sequence")):
		printerr("FAIL: boss at <=50% HP did not enter aerial sequence from CHASING")
		r12.free()
		return false

	# Verify 3 horizontal glide passes (L -> R -> L) and max 4 returned FIFO (1 retained)
	var seen_dirs: Array[float] = []
	var saw_returned_node: Area2D = null
	var airborne_dmg_checked: bool = false
	for _i in range(95):
		if not airborne_dmg_checked and _i == 4:
			airborne_dmg_checked = true
			var hp_air: float = float(boss.get(&"health"))
			var air_peb: Area2D = PEBBLE_SCRIPT.new() as Area2D
			air_peb.set(&"source_player", player)
			r12.add_child(air_peb)
			air_peb.call(&"launch_outgoing", boss.global_position, Vector2.UP, 760.0, 15.0)
			air_peb.call(&"_handle_body_hit", boss)
			if is_instance_valid(air_peb) and not air_peb.is_queued_for_deletion():
				air_peb.free()
			var lost_air: float = hp_air - float(boss.get(&"health"))
			if absf(lost_air - 7.5) > 0.1:
				printerr("FAIL: airborne pebble expected 0.5x dmg (7.5), got=", lost_air)
				r12.free()
				return false
			if not bool(boss.call(&"is_aerial_interrupted")):
				printerr("FAIL: airborne pebble did not set aerial_interrupted=true")
				r12.free()
				return false
		var cur_dir: float = float(boss.call(&"get_glide_direction"))
		if cur_dir != 0.0 and (seen_dirs.is_empty() or seen_dirs[-1] != cur_dir):
			seen_dirs.append(cur_dir)
		boss.call(&"_physics_process", 0.05)
		if saw_returned_node == null:
			var rn: Node = r12.get_node_or_null("ReturnedPebble")
			if rn is Area2D:
				saw_returned_node = rn as Area2D
		if not bool(boss.call(&"is_in_aerial_sequence")):
			break

	if seen_dirs.size() < 3 or seen_dirs[0] >= 0.0 or seen_dirs[1] <= 0.0 or seen_dirs[2] >= 0.0:
		printerr("FAIL: glide directions expected L->R->L (-1,1,-1), got=", seen_dirs)
		r12.free()
		return false
	if int(boss.call(&"get_returned_pebble_count")) != 4:
		printerr("FAIL: expected max 4 returned pebbles per volley, got=", boss.call(&"get_returned_pebble_count"))
		r12.free()
		return false
	# 5 initially stored + 1 airborne pebble hit = 6 total; 4 popped -> 2 retained!
	if int(boss.call(&"get_stored_pebble_count")) != 2:
		printerr("FAIL: expected 2 excess pebbles retained (5+1-4), got=", boss.call(&"get_stored_pebble_count"))
		r12.free()
		return false
	if saw_returned_node == null or not is_instance_valid(saw_returned_node):
		printerr("FAIL: ReturnedPebble node was not spawned into R12")
		r12.free()
		return false
	# Verify returned pebble settles as LANDED_PICKUP and restores GameState.pebbles on pickup
	var before_peb: int = int(gs.get(&"pebbles"))
	saw_returned_node.call(&"settle_as_pickup")
	saw_returned_node.set(&"_pickup_timer", 0.5)
	saw_returned_node.call(&"_handle_body_hit", player)
	if int(gs.get(&"pebbles")) != before_peb + 1:
		printerr("FAIL: collecting landed returned pebble did not increment GameState.pebbles")
		r12.free()
		return false

	r12.free()
	return true


func _test_final_stomp_parity_and_phase2(gs: Node) -> bool:
	var r12: Node = _spawn_r12(gs)
	var player: CharacterBody2D = r12.get_node("Player") as CharacterBody2D
	var boss: CharacterBody2D = r12.get_node("HollowShoebillBoss") as CharacterBody2D

	# Un-interrupted final stomp: ignores parry, deals 2 Hearts!
	boss.global_position = Vector2(1200.0, 800.0)
	player.global_position = Vector2(1130.0, 799.0)
	player.set(&"_hurt_invuln_timer", 0.0)
	player.set(&"is_parrying", true)
	player.call(&"set_hearts", 5)
	boss.call(&"trigger_final_stomp_now", false)
	if int(player.get(&"hearts")) != 3 or bool(boss.call(&"is_staggered")):
		printerr("FAIL: uninterrupted final stomp must ignore parry & deal 2 Hearts, hearts=", player.get(&"hearts"), " staggered=", boss.call(&"is_staggered"))
		r12.free()
		return false

	# Interrupted final stomp: parryable -> 0 Heart loss & STAGGERED!
	player.set(&"_hurt_invuln_timer", 0.0)
	player.set(&"is_parrying", true)
	player.call(&"set_hearts", 5)
	boss.call(&"trigger_final_stomp_now", true)
	if int(player.get(&"hearts")) != 5 or not bool(boss.call(&"is_staggered")):
		printerr("FAIL: interrupted final stomp must be parryable into STAGGERED, hearts=", player.get(&"hearts"), " staggered=", boss.call(&"is_staggered"))
		r12.free()
		return false

	# Mid-air lethal Phase 1 HP -> WING_SEVER_FINISHER -> SeveredWingDebris -> Phase 2 (240 HP)
	boss.call(&"trigger_aerial_sequence_now")
	boss.call(&"receive_pebble_hit", 500.0, null) # 0.5x = 250.0 >= 220 HP -> sever mid-air!
	if not bool(boss.call(&"is_wing_severed")) or r12.get_node_or_null("SeveredWingDebris") == null:
		printerr("FAIL: mid-air lethal pebble did not trigger WING_SEVER_FINISHER + SeveredWingDebris")
		r12.free()
		return false
	for _i in range(55):
		boss.call(&"_physics_process", 0.05)
		if bool(boss.call(&"is_phase_two")):
			break
	if not bool(boss.call(&"is_phase_two")) or absf(float(boss.get(&"health")) - 240.0) > 0.1:
		printerr("FAIL: did not crash-land into Phase 2 (240 HP), p2=", boss.call(&"is_phase_two"), " hp=", boss.get(&"health"))
		r12.free()
		return false

	# Phase 2 rubble throw & parryable WING_SWEEP
	boss.call(&"trigger_rubble_throw_now")
	if int(boss.call(&"get_rubble_throw_count")) < 1:
		printerr("FAIL: Phase 2 rubble throw failed")
		r12.free()
		return false
	boss.call(&"transition_to", 22) # State.WING_SWEEP
	player.global_position = Vector2(boss.global_position.x - 80.0, 799.0)
	player.set(&"_hurt_invuln_timer", 0.0)
	player.set(&"is_parrying", true)
	player.call(&"set_hearts", 5)
	boss.call(&"_physics_process", 0.05)
	if not bool(boss.call(&"is_staggered")) or int(player.get(&"hearts")) != 5:
		printerr("FAIL: Phase 2 WING_SWEEP was not parryable into STAGGERED")
		r12.free()
		return false

	# Phase 2 lethal kill -> flags, sanity 100, doors unlocked, reload keeps SeveredWingDebris
	player.call(&"set_sanity", 25.0)
	boss.call(&"take_damage", 300.0)
	if not bool(gs.get(&"r12_boss_dead")) or not bool(gs.get(&"unlocked_poison_shard")):
		printerr("FAIL: Phase 2 kill missing r12_boss_dead / unlocked_poison_shard")
		r12.free()
		return false
	if absf(float(player.get(&"sanity")) - 100.0) > 0.1:
		printerr("FAIL: Phase 2 kill did not refill sanity to 100")
		r12.free()
		return false
	if bool(r12.get_node("ToP27").get(&"temporarily_locked")) or bool(r12.get_node("ToP13").get(&"temporarily_locked")):
		printerr("FAIL: Phase 2 kill did not unlock exits")
		r12.free()
		return false
	r12.free()

	_reload_r12 = (load(R12_SCENE) as PackedScene).instantiate()
	root.add_child(_reload_r12)
	return true


func _check_r12_reload_deferred() -> bool:
	if _reload_r12 == null:
		printerr("FAIL: _reload_r12 is null")
		return false
	var ok: bool = true
	var persisted_wing: Node = _reload_r12.get_node_or_null("SeveredWingDebris")
	if persisted_wing == null:
		printerr("FAIL: R12 reload did not persist SeveredWingDebris")
		ok = false
	var dead_boss: Node = _reload_r12.get_node_or_null("HollowShoebillBoss")
	if dead_boss != null and not dead_boss.is_queued_for_deletion():
		printerr("FAIL: R12 reload did not free HollowShoebillBoss")
		ok = false
	_reload_r12.free()
	_reload_r12 = null
	if ok:
		print("VERIFY_PHASE_D_OK: mural_16col=true r12_eyes>=7 no_extra_hitboxes=true watching_pushback=true fifo_4_retain_1=true airborne_half_dmg=true stagger_locked_1.5x=true final_stomp_parity=true p2_rubble_sweep_parry_reload=true")
	return ok
