extends SceneTree
## Phase 1 Compendium verification suite (zero await/coroutines, tick-driven).
## Uses dynamic load/call/get so SceneTree compiles cleanly before autoload registration.

const TEST_SAVE_DIR: String = "user://p1_xdim_test_saves/"

var _done: bool = false
var _failed: int = 0
var _xdim_signals: int = 0
var _last_xdim_signal_val: bool = false
var _beats_seen: Array[int] = []
var _distant_cues_seen: int = 0
var _sound_kinds_seen: Array[StringName] = []


func _check(cond: bool, msg: String) -> void:
	if not cond:
		printerr("FAIL: ", msg)
		_failed += 1


func _physics_process(_delta: float) -> bool:
	if _done:
		return true
	_done = true
	_run_all()
	_cleanup_save_dir()
	if _failed == 0:
		print("VERIFY_COMPENDIUM_P1_XDIM_OK")
		quit(0)
	else:
		printerr("VERIFY_COMPENDIUM_P1_XDIM_FAILED: %d failure(s)" % _failed)
		quit(1)
	return true


func _run_all() -> void:
	var gs: Node = root.get_node_or_null("GameState")
	var sm: Node = root.get_node_or_null("SaveManager")
	var ad: Node = root.get_node_or_null("AudioDirector")
	_check(gs != null and sm != null and ad != null, "Missing required autoload (GameState/SaveManager/AudioDirector)")
	if gs == null or sm == null or ad == null:
		return

	_test_zero_await()
	_test_shader_uniforms()
	_test_r1_idle_90s(gs)
	_test_zero_light_xdim_trails_and_recovery(gs, ad)
	_test_p3_checkpoint_detected(gs)
	_test_save_roundtrip(gs, sm)

	gs.call(&"reset_run")
	gs.set(&"_fade_phase", 0)
	gs.set(&"_pending_scene", "")
	sm.call(&"set_save_dir_override", "")


func _test_zero_await() -> void:
	var rx := RegEx.new()
	rx.compile("\\bawait\\b")
	for root_dir: String in ["res://scripts", "res://scenes"]:
		_scan_no_await(root_dir, rx)


func _scan_no_await(dir_path: String, rx: RegEx) -> void:
	for fname: String in DirAccess.get_files_at(dir_path):
		if not fname.ends_with(".gd") and not fname.ends_with(".tscn"):
			continue
		var fpath: String = dir_path.path_join(fname)
		var txt: String = FileAccess.get_file_as_string(fpath)
		var line_num: int = 0
		for raw_line: String in txt.split("\n"):
			line_num += 1
			var s: String = raw_line.strip_edges()
			if s.begins_with("#") or s.begins_with(";"):
				continue
			var hash_pos: int = s.find("#")
			var code: String = s.substr(0, hash_pos) if hash_pos >= 0 else s
			if rx.search(code) != null:
				_check(false, "Found forbidden await in %s:%d: %s" % [fpath, line_num, s])
	for sub: String in DirAccess.get_directories_at(dir_path):
		if not sub.begins_with("."):
			_scan_no_await(dir_path.path_join(sub), rx)


func _test_shader_uniforms() -> void:
	var sh: Shader = load("res://shaders/sanity_darkness.gdshader") as Shader
	_check(sh != null, "Failed to load sanity_darkness.gdshader")
	if sh == null:
		return
	var names: Dictionary[String, bool] = {}
	for u: Dictionary in sh.get_shader_uniform_list():
		names[String(u["name"])] = true
	for req: String in [
		"sanity", "max_radius", "grace_grayscale",
		"x_dim_collapse", "x_dim_exterior_desat", "x_dim_exterior_dark",
		"checkpoint_beacon", "trail_count", "trail_ab", "trail_meta",
	]:
		_check(names.has(req), "sanity_darkness.gdshader missing uniform: " + req)


func _reset_gs_clean(gs: Node) -> void:
	gs.call(&"reset_run")
	gs.set(&"_fade_phase", 0)
	gs.set(&"_pending_scene", "")
	gs.set(&"_fade_timer", 0.0)


func _test_r1_idle_90s(gs: Node) -> void:
	_reset_gs_clean(gs)
	var r1: Node = (load("res://scenes/rooms/ch01/R1.tscn") as PackedScene).instantiate()
	root.add_child(r1)
	var p: CharacterBody2D = r1.get_node_or_null("Player") as CharacterBody2D
	_check(p != null, "R1.tscn missing Player")
	if p != null:
		_check(bool(p.get(&"sanity_drain_paused")), "R1 should pause Light drain before P2 is visited")
		var start_san: float = float(p.get(&"sanity"))
		for _i: int in range(1800):
			p.call(&"_physics_process", 0.05)
		_check(int(p.get(&"current_state")) != 6, "R1 idle died after 90s")
		_check(is_equal_approx(float(p.get(&"sanity")), start_san), "R1 idle drained Light before P2 (%.2f -> %.2f)" % [start_san, float(p.get(&"sanity"))])
		_check(not bool(gs.get(&"x_dim_active")), "R1 idle entered X-Dimension before P2")
	root.remove_child(r1)
	r1.free()

	gs.call(&"mark_room_visited", &"P2")
	var r1_after: Node = (load("res://scenes/rooms/ch01/R1.tscn") as PackedScene).instantiate()
	root.add_child(r1_after)
	var p2: CharacterBody2D = r1_after.get_node_or_null("Player") as CharacterBody2D
	_check(p2 != null and not bool(p2.get(&"sanity_drain_paused")), "R1 kept drain paused after P2 visited")
	if p2 != null:
		var before_san: float = float(p2.get(&"sanity"))
		for _i: int in range(40):
			p2.call(&"_physics_process", 0.05)
		_check(float(p2.get(&"sanity")) < before_san - 1.0, "R1 did not drain Light after visiting P2 (%.2f -> %.2f)" % [before_san, float(p2.get(&"sanity"))])
	root.remove_child(r1_after)
	r1_after.free()


func _on_xdim_changed(active: bool) -> void:
	_xdim_signals += 1
	_last_xdim_signal_val = active


func _on_beat_changed(beat: int) -> void:
	_beats_seen.append(beat)


func _on_distant_cue() -> void:
	_distant_cues_seen += 1


func _on_sound_event(_pos: Vector2, _int: float, kind: StringName) -> void:
	if not _sound_kinds_seen.has(kind):
		_sound_kinds_seen.append(kind)


func _test_zero_light_xdim_trails_and_recovery(gs: Node, ad: Node) -> void:
	_reset_gs_clean(gs)
	gs.set(&"cinematics_suppressed", true)
	_xdim_signals = 0
	_last_xdim_signal_val = false
	_beats_seen.clear()
	_distant_cues_seen = 0
	_sound_kinds_seen.clear()

	var xcb := Callable(self, &"_on_xdim_changed")
	if not gs.is_connected(&"x_dim_state_changed", xcb):
		gs.connect(&"x_dim_state_changed", xcb)

	var p5: Node = (load("res://scenes/rooms/ch01/P5.tscn") as PackedScene).instantiate()
	root.add_child(p5)
	var player: CharacterBody2D = p5.get_node_or_null("Player") as CharacterBody2D
	var ltm: Node = p5.call(&"get_light_trail_manager") as Node
	var xdir: Node = p5.call(&"get_x_dimension_director") as Node
	var cp: Area2D = p5.get_node_or_null("RestCheckpoint") as Area2D
	_check(player != null and ltm != null and xdir != null and cp != null, "P5 missing Player/LightTrailManager/XDimensionDirector/RestCheckpoint")
	if player == null or ltm == null or xdir == null or cp == null:
		gs.disconnect(&"x_dim_state_changed", xcb)
		root.remove_child(p5)
		p5.free()
		return

	_check(int(xdir.call(&"get_checkpoint_count")) >= 1, "P5 XDimensionDirector did not discover RestCheckpoint")
	xdir.connect(&"transition_beat_changed", Callable(self, &"_on_beat_changed"))
	xdir.connect(&"distant_activation_triggered", Callable(self, &"_on_distant_cue"))
	ltm.connect(&"sound_event_emitted", Callable(self, &"_on_sound_event"))

	# Drain from 0.5 -> 0.0 and survive 11.0s past legacy 5s grace death.
	player.set(&"sanity_drain_paused", false)
	player.call(&"set_sanity", 0.5)
	var saw_hand_active: bool = false
	var saw_silence_active: bool = false
	for _i: int in range(220):
		player.call(&"_physics_process", 0.05)
		xdir.call(&"step", 0.05)
		p5.call(&"_process", 0.05)
		if bool(xdir.call(&"is_hand_anim_active")):
			saw_hand_active = true
		if float(ad.get(&"_temp_silence_timer")) > 0.0:
			saw_silence_active = true

	_check(int(player.get(&"current_state")) != 6, "Player died at Zero-Light instead of entering X-Dimension")
	_check(bool(gs.get(&"x_dim_active")), "GameState.x_dim_active did not become true at Light=0")
	_check(int(gs.get(&"x_dim_transition_count")) >= 1, "x_dim_transition_count did not increment")
	_check(_xdim_signals >= 1 and _last_xdim_signal_val, "x_dim_state_changed(true) did not emit")
	_check(is_equal_approx(float(gs.get(&"light_radius_px")), 0.0), "light_radius_px must be 0.0 in Zero-Light")
	_check(saw_silence_active, "Zero-Light transition did not trigger brief silence drop on AudioDirector")
	_check(saw_hand_active, "Zero-Light transition did not play diegetic hand reach animation")
	_check(not bool(xdir.call(&"is_hand_anim_active")), "Hand reach animation did not finish cleanly after 11s")
	_check(bool(xdir.call(&"has_distant_cue_fired")) and _distant_cues_seen >= 1, "Zero-Light distant activation cue did not fire")
	# TransitionBeat: INACTIVE=0, SILENCE_DROP=1, HAND_REACH=2, DISTANT_CUE=3, ACTIVE_HOSTILE=4
	_check(_beats_seen.has(1), "TransitionBeat.SILENCE_DROP missing")
	_check(_beats_seen.has(2), "TransitionBeat.HAND_REACH missing")
	_check(_beats_seen.has(3), "TransitionBeat.DISTANT_CUE missing")
	_check(int(xdir.call(&"get_transition_beat")) == 4, "Expected ACTIVE_HOSTILE beat after transition (got %d)" % int(xdir.call(&"get_transition_beat")))
	_check(float(xdir.call(&"get_xdim_collapse")) >= 0.99, "Expected x_dim_collapse >= 0.99 (got %.2f)" % float(xdir.call(&"get_xdim_collapse")))
	_check(not bool(xdir.call(&"is_inside_safe_light", player.global_position)), "is_inside_safe_light must be false at Zero-Light")

	var dr: ColorRect = p5.get_node_or_null("SanityOverlay/DarknessVignette") as ColorRect
	var dm: ShaderMaterial = dr.material as ShaderMaterial if dr != null else null
	_check(dm != null, "P5 DarknessVignette ShaderMaterial missing")
	if dm != null:
		var cb_val: Vector4 = dm.get_shader_parameter(&"checkpoint_beacon") as Vector4
		_check(cb_val.w > 0.1 and cb_val.z > 0.01, "checkpoint_beacon uniform not active in Zero-Light (got %s)" % str(cb_val))

	# Test blocked restoration during x_dim_active.
	var pickup: Area2D = (load("res://scenes/world/sanity_pickup.tscn") as PackedScene).instantiate() as Area2D
	pickup.set(&"pickup_id", "test_p1_blocked_vial")
	pickup.set(&"sanity_amount", 40.0)
	p5.add_child(pickup)
	pickup.call(&"_on_body_entered", player)
	_check(is_equal_approx(float(gs.get(&"sanity")), 0.0) and is_equal_approx(float(player.get(&"sanity")), 0.0), "SanityPickup illegally restored Light in Zero-Light")
	_check(bool(gs.get(&"x_dim_active")), "SanityPickup illegally exited x_dim_active")
	_check(not bool(gs.call(&"is_pickup_taken", "test_p1_blocked_vial")), "Blocked SanityPickup was consumed/marked taken in Zero-Light")
	p5.remove_child(pickup)
	pickup.free()

	var kills_before: int = int((gs.get(&"bestiary_kills") as Dictionary).get(&"guard_enemy", 0))
	gs.call(&"notify_enemy_killed", 20.0, &"guard_enemy")
	var kills_after: int = int((gs.get(&"bestiary_kills") as Dictionary).get(&"guard_enemy", 0))
	_check(kills_after == kills_before + 1, "notify_enemy_killed stopped recording bestiary kill during Zero-Light")
	_check(is_equal_approx(float(gs.get(&"sanity")), 0.0) and is_equal_approx(float(player.get(&"sanity")), 0.0), "Normal kill illegally restored Light during x_dim_active")

	gs.call(&"refill_sanity")
	_check(is_equal_approx(float(gs.get(&"sanity")), 0.0), "refill_sanity illegally bypassed Zero-Light recovery")

	gs.call(&"record_consumed_corpse", &"roach")
	gs.call(&"record_consumed_corpse", &"guard")
	_check(is_equal_approx(float(gs.get(&"sanity")), 0.0) and is_equal_approx(float(player.get(&"sanity")), 0.0), "Corpse consumption illegally restored Light in Zero-Light")

	# Combat light trails & sound events (MeleeSlash, ShardProjectile, PebbleProjectile).
	ltm.call(&"clear_all")
	_sound_kinds_seen.clear()

	var slash_scr: Script = load("res://scripts/player/melee_slash.gd") as Script
	var shard_scr: Script = load("res://scripts/player/shard_projectile.gd") as Script
	var peb_scr: Script = load("res://scripts/player/pebble_projectile.gd") as Script

	var slash: Area2D = slash_scr.new() as Area2D
	slash.set(&"source_player", player)
	slash.set(&"slash_dir", Vector2.RIGHT)
	slash.position = Vector2(58.0, -42.0)
	player.add_child(slash)

	var shard: Area2D = shard_scr.new() as Area2D
	shard.set(&"source_body", player)
	shard.set(&"direction", 1.0)
	shard.position = player.global_position + Vector2(32.0, -42.0)
	p5.add_child(shard)
	shard.call(&"_physics_process", 0.05)

	var peb: Area2D = peb_scr.new() as Area2D
	peb.set(&"source_player", player)
	p5.add_child(peb)
	peb.call(&"launch_outgoing", player.global_position + Vector2(20.0, -42.0), Vector2(1.0, 0.25), 600.0, 15.0)
	peb.call(&"_physics_process", 0.05)
	peb.call(&"_handle_body_hit", p5.get_node_or_null("Solids") as Node2D)

	_check(int(ltm.call(&"get_active_trail_count")) >= 3, "Expected >= 3 active combat light trails (got %d)" % int(ltm.call(&"get_active_trail_count")))
	_check(_sound_kinds_seen.has(&"melee_swing"), "MeleeSlash did not emit melee_swing sound event")
	_check(_sound_kinds_seen.has(&"shard_fire"), "ShardProjectile did not emit shard_fire sound event")
	_check(_sound_kinds_seen.has(&"pebble_throw"), "PebbleProjectile did not emit pebble_throw sound event")
	_check(_sound_kinds_seen.has(&"pebble_impact"), "PebbleProjectile impact did not emit pebble_impact sound event")

	p5.call(&"_process", 0.016)
	if dm != null:
		_check(int(dm.get_shader_parameter(&"trail_count")) >= 3, "Shader trail_count uniform not populated (got %s)" % str(dm.get_shader_parameter(&"trail_count")))

	# Trails must NEVER restore safe Light protection.
	_check(is_equal_approx(float(gs.get(&"sanity")), 0.0), "Combat light trail illegally restored sanity")
	_check(bool(gs.get(&"x_dim_active")), "Combat light trail illegally exited x_dim_active")
	_check(not bool(xdir.call(&"is_inside_safe_light", slash.global_position)), "Active combat trail illegally granted safe Light protection")
	_check(float(ltm.call(&"get_trail_illumination_at", slash.global_position)) > 0.1, "Expected local trail illumination query > 0.1 on active slash")

	# Decay trails completely (temporary only).
	player.remove_child(slash)
	slash.free()
	p5.remove_child(shard)
	shard.free()
	p5.remove_child(peb)
	peb.free()
	for _i: int in range(24):
		ltm.call(&"step", 0.05)
	_check(int(ltm.call(&"get_active_trail_count")) == 0, "Combat light trails did not decay to 0 after 1.2s (got %d)" % int(ltm.call(&"get_active_trail_count")))
	p5.call(&"_process", 0.016)
	if dm != null:
		_check(int(dm.get_shader_parameter(&"trail_count")) == 0, "Shader trail_count stayed > 0 after decay")

	# RestCheckpoint restores 100% Light and exits x_dim_active.
	player.call(&"set_hearts", 2)
	cp.call(&"_on_body_entered", player)
	_check(not bool(gs.get(&"x_dim_active")), "RestCheckpoint did not exit x_dim_active")
	_check(is_equal_approx(float(gs.get(&"sanity")), 100.0) and is_equal_approx(float(player.get(&"sanity")), 100.0), "RestCheckpoint did not restore 100%% Light (gs=%.1f p=%.1f)" % [float(gs.get(&"sanity")), float(player.get(&"sanity"))])
	_check(int(gs.get(&"hearts")) == int(gs.get(&"max_hearts")), "RestCheckpoint did not restore max hearts")

	p5.call(&"_process", 0.05)
	_check(float(gs.get(&"light_radius_px")) > 50.0, "light_radius_px did not restore in normal world (got %.1f)" % float(gs.get(&"light_radius_px")))
	_check(bool(xdir.call(&"is_inside_safe_light", player.global_position + Vector2(0.0, -40.0))), "Player center should be inside safe Light after checkpoint recovery")
	_check(not bool(xdir.call(&"is_inside_safe_light", player.global_position + Vector2(2000.0, 0.0))), "Far point should be outside safe Light radius")

	# Normal-world kill rewards preserved; corpse consumption still never restores Light.
	player.call(&"set_sanity", 50.0)
	gs.set(&"sanity", 50.0)
	gs.call(&"notify_enemy_killed", 20.0, &"roach")
	_check(is_equal_approx(float(gs.get(&"sanity")), 70.0), "Normal-world kill Light reward broken (expected 70.0, got %.1f)" % float(gs.get(&"sanity")))
	gs.call(&"record_consumed_corpse", &"bat")
	_check(is_equal_approx(float(gs.get(&"sanity")), 70.0), "Consuming corpse in normal world illegally restored Light (got %.1f)" % float(gs.get(&"sanity")))

	gs.disconnect(&"x_dim_state_changed", xcb)
	root.remove_child(p5)
	p5.free()


func _test_p3_checkpoint_detected(gs: Node) -> void:
	_reset_gs_clean(gs)
	var p3: Node = (load("res://scenes/rooms/ch01/P3.tscn") as PackedScene).instantiate()
	root.add_child(p3)
	var xdir: Node = p3.call(&"get_x_dimension_director") as Node
	_check(xdir != null and int(xdir.call(&"get_checkpoint_count")) >= 1, "P3 PostScientistCheckpoint not detected by XDimensionDirector")
	root.remove_child(p3)
	p3.free()


func _test_save_roundtrip(gs: Node, sm: Node) -> void:
	_cleanup_save_dir()
	sm.call(&"set_save_dir_override", TEST_SAVE_DIR)
	sm.set(&"allow_headless_autosave", false)
	_reset_gs_clean(gs)

	gs.call(&"set_x_dim_active", true)
	gs.set(&"sanity", 0.0)
	gs.set(&"x_dim_boss_dead", true)
	gs.set(&"x_dim_portal_open", true)
	var expected_count: int = int(gs.get(&"x_dim_transition_count"))
	_check(expected_count == 1, "Expected x_dim_transition_count == 1 before save (got %d)" % expected_count)

	var save_err: int = int(sm.call(&"save_slot", 1))
	_check(save_err == OK, "SaveManager.save_slot(1) failed with %d" % save_err)

	gs.call(&"exit_x_dim_to_normal")
	gs.set(&"x_dim_boss_dead", false)
	gs.set(&"x_dim_transition_count", 0)
	_check(not bool(gs.get(&"x_dim_active")), "Failed to clear x_dim_active before load check")

	var loaded: Dictionary = sm.call(&"load_save_file", String(sm.call(&"get_slot_path", 1))) as Dictionary
	_check(bool(loaded.get("ok", false)), "Failed to load slot 1 for x_dim round-trip")
	if bool(loaded.get("ok", false)):
		gs.call(&"apply_state", loaded["data"] as Dictionary)
		_check(bool(gs.get(&"x_dim_active")), "SaveManager round-trip lost x_dim_active=true")
		_check(is_equal_approx(float(gs.get(&"sanity")), 0.0), "SaveManager round-trip did not keep sanity=0.0 in x_dim_active")
		_check(int(gs.get(&"x_dim_transition_count")) == expected_count, "SaveManager round-trip altered x_dim_transition_count (%d != %d)" % [int(gs.get(&"x_dim_transition_count")), expected_count])
		_check(bool(gs.get(&"x_dim_boss_dead")), "SaveManager round-trip lost x_dim_boss_dead")
		_check(bool(gs.get(&"x_dim_portal_open")), "SaveManager round-trip lost x_dim_portal_open")


func _cleanup_save_dir() -> void:
	var abs_dir: String = ProjectSettings.globalize_path(TEST_SAVE_DIR)
	if DirAccess.dir_exists_absolute(abs_dir):
		var d: DirAccess = DirAccess.open(TEST_SAVE_DIR)
		if d != null:
			d.list_dir_begin()
			var f: String = d.get_next()
			while not f.is_empty():
				if not d.current_is_dir():
					DirAccess.remove_absolute(abs_dir.path_join(f))
				f = d.get_next()
			d.list_dir_end()
		DirAccess.remove_absolute(abs_dir)
