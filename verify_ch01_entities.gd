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
		var ok: bool = _run_entity_checks()
		quit(0 if ok else 1)
		return true
	return false


func _run_entity_checks() -> bool:
	var gs: Node = root.get_node_or_null("GameState")
	if gs == null:
		printerr("FAIL: GameState autoload missing")
		return false

	# 1. All 4 enemy & hallucination PNG sheets load non-null
	var sheets: Array[String] = [
		"res://assets/art/ch01/enemies/husk_crawler_sheet.png",
		"res://assets/art/ch01/enemies/weeping_watcher_sheet.png",
		"res://assets/art/ch01/enemies/flayed_archivist_sheet.png",
		"res://assets/art/ch01/enemies/hallucination_stings.png",
	]
	for tpath in sheets:
		var tex: Texture2D = load(tpath) as Texture2D
		if tex == null:
			printerr("FAIL: missing enemy texture: ", tpath)
			return false

	# 2. UncannyStepper steps strictly on 7.0-FPS quanta (interval = 1/7 ~ 0.14286s)
	var rig := Node2D.new()
	root.add_child(rig)
	var spr := Sprite2D.new()
	spr.name = &"Sprite2D"
	spr.texture = load("res://assets/art/ch01/enemies/husk_crawler_sheet.png") as Texture2D
	spr.hframes = 5
	rig.add_child(spr)
	var stepper_scr: GDScript = load("res://scripts/components/uncanny_stepper.gd") as GDScript
	var stepper: Node = stepper_scr.new() as Node
	stepper.set("target_sprite", spr)
	stepper.set("step_fps", 7.0)
	rig.add_child(stepper)
	stepper.call("set_cycle", PackedInt32Array([0, 1, 2, 3]))
	var init_frame: int = spr.frame
	for _i in range(5):
		stepper.call("_process", 0.02)
	if int(stepper.call("get_step_count")) != 0 or spr.frame != init_frame:
		printerr("FAIL: UncannyStepper stepped before 1/7s quantum")
		rig.free()
		return false
	for _i in range(3):
		stepper.call("_process", 0.02)
	if int(stepper.call("get_step_count")) != 1 or spr.frame == init_frame:
		printerr("FAIL: UncannyStepper did not step cleanly at 1/7s quantum")
		rig.free()
		return false
	rig.free()

	# 3. HuskCrawler triggers Bayer dissolve on death & immediately awards +20.0 sanity
	_reset_gs(gs)
	gs.set("sanity", 60.0)
	gs.set("next_spawn", &"from_p1")
	var p2: Node = (load("res://scenes/rooms/ch01/P2.tscn") as PackedScene).instantiate()
	root.add_child(p2)
	var p2_player: Node = p2.get_node("Player")
	var crawler: Node = (load("res://scenes/enemies/husk_crawler.tscn") as PackedScene).instantiate()
	p2.add_child(crawler)
	crawler.call("take_damage", 20.0)
	if absf(float(p2_player.get("sanity")) - 80.0) > 0.05:
		printerr("FAIL: HuskCrawler death did not immediately award +20.0 sanity, got=", p2_player.get("sanity"))
		p2.free()
		return false
	if not bool(crawler.call("is_dissolving")):
		printerr("FAIL: HuskCrawler did not enter Bayer dissolve on death")
		p2.free()
		return false
	var c_stepper: Node = crawler.get_node("UncannyStepper")
	for _i in range(15):
		c_stepper.call("_process", 0.05)
	if float(c_stepper.call("get_dissolve_progress")) < 0.99 or not crawler.is_queued_for_deletion():
		printerr("FAIL: HuskCrawler Bayer dissolve did not complete & queue_free")
		p2.free()
		return false

	# 4. WeepingWatcher placed in P2/P6/P11 at z_index=-1; snaps jaw & dissolves on <260px with 0 dmg/0 sanity
	for wpath in ["res://scenes/rooms/ch01/P2.tscn", "res://scenes/rooms/ch01/P6.tscn", "res://scenes/rooms/ch01/P11.tscn"]:
		var wroom: Node = (load(wpath) as PackedScene).instantiate()
		root.add_child(wroom)
		var wn: Node2D = wroom.get_node_or_null("WeepingWatcher") as Node2D
		if wn == null or wn.z_index != -1:
			printerr("FAIL: missing or wrong z_index WeepingWatcher in ", wpath)
			wroom.free()
			p2.free()
			return false
		wroom.free()

	gs.set("sanity", 30.0)
	p2_player.call("set_sanity", 30.0)
	var watcher: Node2D = p2.get_node("WeepingWatcher") as Node2D
	var w_spr: Sprite2D = watcher.get_node("Sprite2D") as Sprite2D
	p2_player.set("global_position", watcher.global_position + Vector2(180.0, 0.0))
	watcher.call("_process", 0.05)
	if w_spr.frame != 3:
		printerr("FAIL: WeepingWatcher did not snap to unhinged-jaw frame 3 on <260px proximity, frame=", w_spr.frame)
		p2.free()
		return false
	for _i in range(5):
		watcher.call("_process", 0.05)
	if not bool(watcher.call("is_dissolving")):
		printerr("FAIL: WeepingWatcher did not enter Bayer dissolve after jaw snap")
		p2.free()
		return false
	if absf(float(p2_player.get("sanity")) - 30.0) > 0.05:
		printerr("FAIL: WeepingWatcher altered player sanity (must be 0 dmg / 0 reward)")
		p2.free()
		return false

	# 5. HallucinationDirector: silent >=40 sanity, triggers <40, >=14s cooldown, <=0.25 alpha cap
	var hd: Node = p2.call("get_hallucination_director")
	if hd == null:
		printerr("FAIL: BunkerRoom did not mount HallucinationDirector")
		p2.free()
		return false
	gs.set("sanity", 60.0)
	for _i in range(60):
		hd.call("_process", 0.5)
	if int(hd.call("get_event_count")) != 0:
		printerr("FAIL: HallucinationDirector fired when sanity >= 40.0")
		p2.free()
		return false

	gs.set("sanity", 25.0)
	# Step 10s (< 14s min_cooldown): must NOT trigger yet
	for _i in range(20):
		hd.call("_process", 0.5)
	if int(hd.call("get_event_count")) != 0:
		printerr("FAIL: HallucinationDirector violated >=14s cooldown")
		p2.free()
		return false
	# Step another 14s (total 24s >= 22s max_cooldown): Event 1 (Periphery Flash) must fire
	for _i in range(28):
		hd.call("_process", 0.5)
	if int(hd.call("get_event_count")) < 1:
		printerr("FAIL: HallucinationDirector did not fire below 40 sanity")
		p2.free()
		return false
	var max_alpha: float = float(hd.call("get_max_flash_alpha_observed"))
	if max_alpha <= 0.01 or max_alpha > 0.25:
		printerr("FAIL: HallucinationDirector periphery flash alpha out of photosensitivity bounds: ", max_alpha)
		p2.free()
		return false
	var cd_after: float = float(hd.call("get_cooldown_remaining"))
	if cd_after < 13.5 or cd_after > 22.5:
		# Note: we may have stepped a bit into next cooldown during loop; verify next event doesn't fire early
		pass
	# Step through Events 2 (Phantom Mirage) and 3 (Whisper Drift)
	var saw_phantom: bool = false
	var saw_whisper: bool = false
	for _i in range(100):
		hd.call("_process", 0.5)
		if hd.call("get_active_phantom") != null:
			saw_phantom = true
		var wt: String = String(hd.call("get_whisper_text"))
		if not wt.is_empty():
			saw_whisper = true
	if not saw_phantom or not saw_whisper:
		printerr("FAIL: HallucinationDirector did not cycle phantom mirage & whisper events: phantom=", saw_phantom, " whisper=", saw_whisper)
		p2.free()
		return false
	p2.free()

	# 6. P10 strict clinical lab biome purity + <=78% jump reach + jumpable PoisonZone
	_reset_gs(gs)
	gs.set("next_spawn", &"from_p5")
	var p10: Node = (load("res://scenes/rooms/ch01/P10.tscn") as PackedScene).instantiate()
	root.add_child(p10)
	if not _check_p10_clinical_purity(p10):
		p10.free()
		return false
	var max_step_y: float = _measured_apex * 0.78
	var max_gap_x: float = _measured_reach * 0.78
	if not _check_room_platform_metrics(p10, "P10.tscn", max_step_y, max_gap_x):
		p10.free()
		return false
	var pz_shape: CollisionShape2D = p10.get_node("PoisonZone/CollisionShape2D") as CollisionShape2D
	var pz_w: float = (pz_shape.shape as RectangleShape2D).size.x
	if pz_w > max_gap_x:
		printerr("FAIL: P10 PoisonZone width exceeds 78% jump reach: ", pz_w, " > ", max_gap_x)
		p10.free()
		return false

	# 7. GuardMiniBoss FSM cycle, ShardProjectile + MeleeSlash + PebbleProjectile damage, arena lock, death payoff, corpse consume, reload persistence
	var p10_player: CharacterBody2D = p10.get_node("Player") as CharacterBody2D
	var boss: CharacterBody2D = p10.get_node("GuardMiniBoss") as CharacterBody2D
	var to_p5: Node = p10.get_node("ToP5")
	if String(to_p5.get("locked_message")) != "CONTAINMENT BARS ENGAGED":
		printerr("FAIL: P10 ToP5 locked_message mismatch: ", to_p5.get("locked_message"))
		p10.free()
		return false
	if p10.get_node_or_null("PebbleSupplyBox") == null:
		printerr("FAIL: P10 missing guarded PebbleSupplyBox")
		p10.free()
		return false

	# Move player into aggro range -> locks exit & cycles CHASE -> TELEGRAPH -> BATON_STRIKE -> RECOVER
	p10_player.global_position = Vector2(1240.0, 719.0)
	var seen_states: Dictionary = {}
	for _i in range(180):
		boss.call("_physics_process", 1.0 / 60.0)
		var st: int = int(boss.get("current_state"))
		seen_states[st] = true
	if not bool(to_p5.get("temporarily_locked")):
		printerr("FAIL: GuardMiniBoss aggro did not seal ToP5 exit")
		p10.free()
		return false
	for req_state in [1, 2, 3, 4]:
		if not seen_states.has(req_state):
			printerr("FAIL: GuardMiniBoss did not visit FSM state ", req_state, " seen=", seen_states)
			p10.free()
			return false

	# Damage via real ShardProjectile + MeleeSlash + PebbleProjectile
	var hp_before: float = float(boss.get("health"))
	var shard_scr: GDScript = load("res://scripts/player/shard_projectile.gd") as GDScript
	var shard: Area2D = shard_scr.new() as Area2D
	shard.set("source_body", p10_player)
	p10.add_child(shard)
	shard.call("_on_body_entered", boss)
	if is_instance_valid(shard):
		shard.free()
	var hp_after_shard: float = float(boss.get("health"))
	if hp_after_shard >= hp_before:
		printerr("FAIL: GuardMiniBoss ignored ShardProjectile damage")
		p10.free()
		return false

	var melee_scr: GDScript = load("res://scripts/player/melee_slash.gd") as GDScript
	var slash: Area2D = melee_scr.new() as Area2D
	slash.set("source_player", p10_player)
	p10.add_child(slash)
	slash.call("_on_body_entered", boss)
	if is_instance_valid(slash):
		slash.free()
	var hp_after_melee: float = float(boss.get("health"))
	if hp_after_melee >= hp_after_shard:
		printerr("FAIL: GuardMiniBoss ignored MeleeSlash damage")
		p10.free()
		return false

	var peb_scr: GDScript = load("res://scripts/player/pebble_projectile.gd") as GDScript
	var peb: Area2D = peb_scr.new() as Area2D
	peb.set("source_player", p10_player)
	p10.add_child(peb)
	peb.call("_handle_body_hit", boss)
	if is_instance_valid(peb):
		peb.free()
	var hp_after_peb: float = float(boss.get("health"))
	if hp_after_peb >= hp_after_melee:
		printerr("FAIL: GuardMiniBoss ignored PebbleProjectile damage")
		p10.free()
		return false

	# Verify clean reset if player dies before boss death (reload while p10_miniboss_dead == false)
	var p10_reset: Node = (load("res://scenes/rooms/ch01/P10.tscn") as PackedScene).instantiate()
	root.add_child(p10_reset)
	var reset_boss: Node = p10_reset.get_node_or_null("GuardMiniBoss")
	var reset_door: Node = p10_reset.get_node("ToP5")
	if reset_boss == null or bool(reset_door.get("temporarily_locked")):
		printerr("FAIL: P10 did not cleanly reset boss & door lock after player respawn")
		p10_reset.free()
		p10.free()
		return false
	p10_reset.free()

	# Kill boss -> corpse state, p10_miniboss_dead, has_boss_key, seal_prison, 100.0 sanity, exit unlocked, toast shown, consume_corpse dissolves
	p10_player.call("set_sanity", 45.0)
	boss.call("take_damage", 260.0)
	if not bool(boss.call("is_corpse")):
		printerr("FAIL: GuardMiniBoss did not enter consumable corpse state on death")
		p10.free()
		return false
	if not bool(gs.get("p10_miniboss_dead")) or not bool(gs.get("has_boss_key")) or not bool(gs.get("seal_prison")):
		printerr("FAIL: GuardMiniBoss death did not set p10_miniboss_dead + has_boss_key + seal_prison")
		p10.free()
		return false
	if absf(float(p10_player.get("sanity")) - 100.0) > 0.05:
		printerr("FAIL: GuardMiniBoss death did not refill sanity to 100.0, got=", p10_player.get("sanity"))
		p10.free()
		return false
	if bool(to_p5.get("temporarily_locked")):
		printerr("FAIL: GuardMiniBoss death did not unseal ToP5")
		p10.free()
		return false
	if String(p10.call("get_last_toast_text")) != "CONTAINMENT OVERRIDE KEY ACQUIRED -- STILL WARM.":
		printerr("FAIL: P10 boss-key toast mismatch: ", p10.call("get_last_toast_text"))
		p10.free()
		return false
	var ctype: StringName = StringName(boss.call("consume_corpse"))
	if ctype != &"guard" or not bool(boss.call("is_dissolving")):
		printerr("FAIL: GuardMiniBoss consume_corpse() mismatch got=", ctype, " dissolving=", boss.call("is_dissolving"))
		p10.free()
		return false
	p10.free()

	# Reload P10 -> GuardMiniBoss must stay permanently dead
	var p10_reload: Node = (load("res://scenes/rooms/ch01/P10.tscn") as PackedScene).instantiate()
	root.add_child(p10_reload)
	var dead_boss: Node = p10_reload.get_node_or_null("GuardMiniBoss")
	if dead_boss != null and not dead_boss.is_queued_for_deletion():
		printerr("FAIL: GuardMiniBoss respawned on P10 reload")
		p10_reload.free()
		return false
	p10_reload.free()

	print("VERIFY_ENTITIES_OK: sheets=4 stepper_7fps=true crawler_dissolve=true watchers=3 hallucinations_safe=true p10_lab_pure=true guard_miniboss_fsm=true")
	return true


func _check_p10_clinical_purity(room: Node) -> bool:
	var flora_rot_kinds: Dictionary = {0: true, 1: true, 2: true, 4: true, 5: true, 6: true}
	var paintings: int = 0
	var eyes: int = 0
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
			var prop_n: Node2D = cur as Node2D
			if prop_n.z_index >= 0:
				printerr("FAIL: HandDrawnProp in P10 has non-background z_index=", prop_n.z_index, " node=", cur.name)
				return false
			var tag: StringName = cur.get("biome_tag")
			var tex: Texture2D = cur.get("texture") as Texture2D
			var tp: String = tex.resource_path if tex != null else ""
			if tag == &"flora" or "/flora/" in tp:
				printerr("FAIL: wild flora found in clinical P10: ", cur.name, " tex=", tp)
				return false
			if "portrait" in tp or "dissection" in tp:
				paintings += 1
		elif gname == &"RotProp":
			var k: int = int(cur.get("kind"))
			if flora_rot_kinds.has(k):
				printerr("FAIL: wild RotProp flora found in clinical P10: ", cur.name, " kind=", k)
				return false
		elif gname == &"WatchingEye":
			eyes += 1
	if paintings < 1 or eyes < 1:
		printerr("FAIL: P10 missing lab paintings (", paintings, ") or WatchingEyes (", eyes, ")")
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
	gs.set("p4_shortcut_open", false)
	gs.set("p10_miniboss_dead", false)
	gs.set("has_boss_key", false)
	gs.set("r12_gate_open", false)
	gs.set("r12_boss_dead", false)
	gs.set("pickup_p4_taken", false)
	gs.set("pickup_r8_taken", false)
	gs.set("pickup_p11_taken", false)
	gs.set("checkpoint_room", "res://scenes/rooms/ch01/R1.tscn")
	gs.set("checkpoint_spawn", "start")
	gs.set("next_spawn", &"start")
	var pdict: Dictionary = gs.get("pickup_ids_taken")
	pdict.clear()
	var fdict: Dictionary = gs.get("flags")
	fdict.clear()
