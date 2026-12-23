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
		var ok: bool = _run_hub_checks()
		quit(0 if ok else 1)
		return true
	return false


func _run_hub_checks() -> bool:
	var gs: Node = root.get_node_or_null("GameState")
	if gs == null:
		printerr("FAIL: GameState autoload missing")
		return false

	if _measured_apex < 250.0 or _measured_reach < 480.0:
		printerr("FAIL: jump metrics too small apex=", _measured_apex, " reach=", _measured_reach)
		return false

	var max_step_y: float = _measured_apex * 0.78
	var max_gap_x: float = _measured_reach * 0.78

	# 1. All 7 hub rooms instantiate, DoorTriggers resolve or stub safely, <= 78% jump reach passes
	var hub_rooms: Array[String] = [
		"res://scenes/rooms/ch01/P3.tscn",
		"res://scenes/rooms/ch01/P4.tscn",
		"res://scenes/rooms/ch01/P5.tscn",
		"res://scenes/rooms/ch01/P6.tscn",
		"res://scenes/rooms/ch01/R8.tscn",
		"res://scenes/rooms/ch01/P9.tscn",
		"res://scenes/rooms/ch01/P11.tscn",
	]
	for spath in hub_rooms:
		_reset_gs(gs)
		var packed: PackedScene = load(spath) as PackedScene
		if packed == null:
			printerr("FAIL: cannot load ", spath)
			return false
		var room: Node = packed.instantiate()
		root.add_child(room)
		if room.get_node_or_null("RotProps") == null:
			printerr("FAIL: room missing RotProps: ", spath)
			room.free()
			return false
		if not _check_door_targets(room, spath):
			room.free()
			return false
		if not _check_room_platform_metrics(room, spath, max_step_y, max_gap_x):
			room.free()
			return false
		room.free()

	# 2. DoorTrigger cooldown + _needs_fresh_entry guard
	_reset_gs(gs)
	var r1: Node = (load("res://scenes/rooms/ch01/R1.tscn") as PackedScene).instantiate()
	root.add_child(r1)
	var r1_player: Node = r1.get_node("Player")
	var to_p1: Node = r1.get_node("ToP1")
	to_p1.call("_on_body_entered", r1_player)
	if bool(gs.call("is_transitioning")):
		printerr("FAIL: DoorTrigger fired during entry_cooldown")
		r1.free()
		return false
	to_p1.call("_process", 0.4)
	to_p1.call("_on_body_entered", r1_player)
	if bool(gs.call("is_transitioning")):
		printerr("FAIL: DoorTrigger fired without fresh body exit/re-entry")
		r1.free()
		return false
	to_p1.call("_on_body_exited", r1_player)
	to_p1.call("_on_body_entered", r1_player)
	if not bool(gs.call("is_transitioning")):
		printerr("FAIL: DoorTrigger failed on fresh re-entry after cooldown")
		r1.free()
		return false
	r1.free()

	# 3. P4 2-switch sinew gear puzzle -> snaps 45 deg, severs sinew, opens p4_shortcut_open + p4_vial persists
	_reset_gs(gs)
	gs.set("sanity", 40.0)
	gs.set("next_spawn", &"from_p3")
	var p4: Node = (load("res://scenes/rooms/ch01/P4.tscn") as PackedScene).instantiate()
	root.add_child(p4)
	var p4_player: Node = p4.get_node("Player")
	var sw_a: Node = p4.get_node("SwitchA")
	var sw_b: Node = p4.get_node("SwitchB")
	var pickup_p4: Node = p4.get_node("SanityPickup")
	if bool(pickup_p4.get("visible")):
		printerr("FAIL: P4 SanityPickup should stay locked until both switches active")
		p4.free()
		return false
	var shard_script: GDScript = load("res://scripts/player/shard_projectile.gd") as GDScript
	var shard: Area2D = shard_script.new() as Area2D
	sw_a.call("_on_area_entered", shard)
	sw_b.call("_on_area_entered", shard)
	shard.free()
	var wheel_a: Node2D = sw_a.get_node("Wheel") as Node2D
	var sinew_a: Node2D = sw_a.get_node("SinewGroup") as Node2D
	if absf(wheel_a.rotation - PI * 0.25) > 0.01 or sinew_a.visible:
		printerr("FAIL: GearSwitch did not snap 45 deg or sever sinew")
		p4.free()
		return false
	if not bool(gs.get("p4_shortcut_open")) or not bool(pickup_p4.get("visible")):
		printerr("FAIL: P4 2-switch puzzle did not unlock p4_shortcut_open and pickup")
		p4.free()
		return false
	pickup_p4.call("_on_body_entered", p4_player)
	if not bool(gs.call("is_pickup_taken", "p4_vial")) or absf(float(p4_player.get("sanity")) - 80.0) > 0.01:
		printerr("FAIL: P4 SanityPickup did not persist p4_vial or +40.0 sanity")
		p4.free()
		return false
	p4.free()

	var p4_again: Node = (load("res://scenes/rooms/ch01/P4.tscn") as PackedScene).instantiate()
	root.add_child(p4_again)
	for child in p4_again.get_children():
		if child.get_script() != null and (child.get_script() as Script).get_global_name() == &"SanityPickup" and not child.is_queued_for_deletion():
			printerr("FAIL: P4 SanityPickup respawned after being taken")
			p4_again.free()
			return false
	p4_again.free()

	# 4. P5 Weeping Shrine pauses drain, restores 100.0, binds checkpoint
	_reset_gs(gs)
	gs.set("sanity", 50.0)
	gs.set("next_spawn", &"from_p3")
	var p5: Node = (load("res://scenes/rooms/ch01/P5.tscn") as PackedScene).instantiate()
	root.add_child(p5)
	var p5_player: Node = p5.get_node("Player")
	var shrine: Node = p5.get_node("RestCheckpoint")
	shrine.call("_on_body_entered", p5_player)
	if not bool(p5_player.get("sanity_drain_paused")) or absf(float(p5_player.get("sanity")) - 100.0) > 0.01:
		printerr("FAIL: P5 Weeping Shrine failed to pause drain or restore 100.0")
		p5.free()
		return false
	if String(gs.get("checkpoint_room")) != "res://scenes/rooms/ch01/P5.tscn" or String(gs.get("checkpoint_spawn")) != "checkpoint":
		printerr("FAIL: P5 Weeping Shrine did not bind checkpoint_room/spawn")
		p5.free()
		return false
	p5_player.call("_update_sanity", 2.0)
	if absf(float(p5_player.get("sanity")) - 100.0) > 0.01:
		printerr("FAIL: Sanity drained while paused at P5 shrine")
		p5.free()
		return false
	shrine.call("_on_body_exited", p5_player)
	p5.free()

	# 5. R8 PoisonZone drains at 5.0/s + r8_vial persists across reload
	_reset_gs(gs)
	gs.set("sanity", 80.0)
	gs.set("next_spawn", &"from_p6")
	var r8: Node = (load("res://scenes/rooms/ch01/R8.tscn") as PackedScene).instantiate()
	root.add_child(r8)
	var r8_player: Node = r8.get_node("Player")
	var pzone: Node = r8.get_node("PoisonZone")
	r8_player.set("sanity_drain_paused", true)
	pzone.call("_on_body_entered", r8_player)
	for _i in range(60):
		pzone.call("_physics_process", 1.0 / 60.0)
	if absf(float(r8_player.get("sanity")) - 75.0) > 0.1:
		printerr("FAIL: R8 PoisonZone drain mismatch got sanity=", r8_player.get("sanity"))
		r8.free()
		return false
	var r8_pickup: Node = r8.get_node("SanityPickup")
	r8_pickup.call("_on_body_entered", r8_player)
	if not bool(gs.call("is_pickup_taken", "r8_vial")):
		printerr("FAIL: R8 pickup_id r8_vial not recorded")
		r8.free()
		return false
	r8.free()

	var r8_reload: Node = (load("res://scenes/rooms/ch01/R8.tscn") as PackedScene).instantiate()
	root.add_child(r8_reload)
	for child in r8_reload.get_children():
		if child.get_script() != null and (child.get_script() as Script).get_global_name() == &"SanityPickup" and not child.is_queued_for_deletion():
			printerr("FAIL: R8 SanityPickup respawned on reload")
			r8_reload.free()
			return false
	r8_reload.free()

	# 6. P6 Technician Voss swaps text on has_boss_key AND sanity < 40.0
	_reset_gs(gs)
	gs.set("has_boss_key", false)
	gs.set("sanity", 100.0)
	gs.set("next_spawn", &"from_p5")
	var p6: Node = (load("res://scenes/rooms/ch01/P6.tscn") as PackedScene).instantiate()
	root.add_child(p6)
	var p6_player: Node = p6.get_node("Player")
	var voss: Node = p6.get_node("TechnicianVoss")
	var voss_label: Label = voss.get_node("Line") as Label
	voss.call("_on_body_entered", p6_player)
	var normal_no_key: String = voss_label.text
	gs.set("sanity", 25.0)
	voss.call("_process", 0.05)
	var low_no_key: String = voss_label.text
	gs.set("has_boss_key", true)
	gs.set("sanity", 100.0)
	voss.call("_on_body_entered", p6_player)
	var normal_with_key: String = voss_label.text
	gs.set("sanity", 25.0)
	voss.call("_process", 0.05)
	var low_with_key: String = voss_label.text
	if "cistern lift died" not in normal_no_key or "blinked at you" not in low_no_key:
		printerr("FAIL: Voss no-key normal/low-sanity text mismatch: ", normal_no_key, " | ", low_no_key)
		p6.free()
		return false
	if "pried it out of its ribs" not in normal_with_key or "still pulsing" not in low_with_key:
		printerr("FAIL: Voss with-key normal/low-sanity text mismatch: ", normal_with_key, " | ", low_with_key)
		p6.free()
		return false
	p6.free()

	# 7. P9 GateConsole requires all 3 wing seals (seal_cistern + seal_prison + seal_burrow) to set r12_gate_open
	_reset_gs(gs)
	gs.set("seal_cistern", false)
	gs.set("seal_prison", false)
	gs.set("seal_burrow", false)
	gs.set("r12_gate_open", false)
	gs.set("next_spawn", &"from_p6")
	var p9: Node = (load("res://scenes/rooms/ch01/P9.tscn") as PackedScene).instantiate()
	root.add_child(p9)
	var p9_player: Node = p9.get_node("Player")
	var console: Node = p9.get_node("GateConsole")
	var console_prompt: Label = console.get_node("Prompt") as Label
	console.call("_on_body_entered", p9_player)
	if bool(gs.get("r12_gate_open")) or console_prompt.text != "CONTAINMENT SEALED -- 3 WING SEALS REQUIRED":
		printerr("FAIL: P9 GateConsole opened without 3 seals or wrong prompt: ", console_prompt.text)
		p9.free()
		return false
	gs.set("seal_cistern", true)
	gs.set("seal_prison", true)
	console.call("_on_body_entered", p9_player)
	if bool(gs.get("r12_gate_open")) or console_prompt.text != "CONTAINMENT SEALED -- 3 WING SEALS REQUIRED":
		printerr("FAIL: P9 GateConsole opened with only 2/3 seals: ", console_prompt.text)
		p9.free()
		return false
	gs.set("seal_burrow", true)
	console.call("_on_body_entered", p9_player)
	if not bool(gs.get("r12_gate_open")) or console_prompt.text != "TRIPLE SEAL BROKEN -- SURFACE BREACH OPEN":
		printerr("FAIL: P9 GateConsole did not open triple seal: ", console_prompt.text)
		p9.free()
		return false
	p9.free()

	# 8. P11 east blast door locked prompt + 3 MoleEnemy ONLY (0 Roach, 0 Bat) + P3 PostScientistCheckpoint
	_reset_gs(gs)
	var p3_chk: Node = (load("res://scenes/rooms/ch01/P3.tscn") as PackedScene).instantiate()
	root.add_child(p3_chk)
	if p3_chk.get_node_or_null("PostScientistCheckpoint") == null:
		printerr("FAIL: P3 missing PostScientistCheckpoint")
		p3_chk.free()
		return false
	p3_chk.free()

	gs.set("next_spawn", &"from_p5")
	var p11: Node = (load("res://scenes/rooms/ch01/P11.tscn") as PackedScene).instantiate()
	root.add_child(p11)
	var p11_player: Node = p11.get_node("Player")
	var p13_door: Node = p11.get_node("ToP13")
	p13_door.call("_process", 0.4)
	p13_door.call("_on_body_entered", p11_player)
	var p13_label: Label = p13_door.get_node_or_null("LockedLabel") as Label
	if p13_label == null or p13_label.text != "BOLTED FROM CONTAINMENT SIDE":
		printerr("FAIL: P11 east door wrong locked prompt: ", p13_label.text if p13_label != null else "null")
		p11.free()
		return false
	var mole_count: int = 0
	var roach_count: int = 0
	var bat_count: int = 0
	for child in p11.get_children():
		if child.get_script() == null:
			continue
		var gn: StringName = (child.get_script() as Script).get_global_name()
		if gn == &"MoleEnemy":
			mole_count += 1
		elif gn == &"RoachEnemy":
			roach_count += 1
		elif gn == &"BatEnemy":
			bat_count += 1
	if mole_count != 3 or roach_count != 0 or bat_count != 0:
		printerr("FAIL: P11 must have 3 Moles, 0 Roaches, 0 Bats; got moles=", mole_count, " roaches=", roach_count, " bats=", bat_count)
		p11.free()
		return false
	p11.free()

	print("VERIFY_HUB_OK: rooms=7 apex=%.1f reach=%.1f jump_78pct=true sinew_gears=true shrine=true poison=5/s voss_sanity_warp=true p9_gate=true" % [_measured_apex, _measured_reach])
	return true


func _check_door_targets(room: Node, spath: String) -> bool:
	for child in room.get_children():
		if child.get_script() == null:
			continue
		if (child.get_script() as Script).get_global_name() != &"DoorTrigger":
			continue
		var t_scene: String = String(child.get("target_scene"))
		var l_flag: StringName = child.get("locked_flag")
		if t_scene.is_empty():
			if l_flag.is_empty():
				printerr("FAIL: unguarded empty DoorTrigger in ", spath, " node=", child.name)
				return false
		elif not ResourceLoader.exists(t_scene):
			printerr("FAIL: missing DoorTrigger target_scene ", t_scene, " in ", spath)
			return false
	return true


func _check_room_platform_metrics(room: Node, spath: String, max_step_y: float, max_gap_x: float) -> bool:
	var solids: Node = room.get_node_or_null("Solids")
	if solids == null:
		printerr("FAIL: room missing Solids: ", spath)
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
	gs.set("p4_shortcut_open", false)
	gs.set("p10_miniboss_dead", false)
	gs.set("has_boss_key", false)
	gs.set("r12_gate_open", false)
	gs.set("r12_boss_dead", false)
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
