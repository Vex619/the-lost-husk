extends SceneTree
## Phase 2 Compendium verification (standalone SceneTree, zero autoload-dependent class_name refs, zero await).
## Uses a real _physics_process tick-driven state machine so move_and_slide() integrates real physics deltas.

const TEST_SAVE_DIR: String = "user://p2_core5_test_saves/"
const CORE5_PATHS: Dictionary = {
	"segment_choir": "res://scenes/enemies/segment_choir.tscn",
	"spike_buster": "res://scenes/enemies/spike_buster.tscn",
	"wick_leech": "res://scenes/enemies/wick_leech.tscn",
	"null_hound": "res://scenes/enemies/null_hound.tscn",
	"seam_eater": "res://scenes/enemies/seam_eater.tscn",
}
const XDIM_CUES: Array[StringName] = [
	&"dry_click",
	&"low_inhale",
	&"stone_scrape",
	&"segment_rattle",
	&"short_silence",
	&"death_rattle",
]
const ROOM_EXPECTATIONS: Dictionary = {
	"P2": ["SeamEater0"],
	"P5": ["SegmentChoirPreview"],
	"P6": ["SpikeBuster0"],
	"P10": ["SeamEater0"],
	"P11": ["NullHound0"],
	"P14": ["SpikeBuster0", "WickLeech0", "ApexRat0", "Rat0"],
	"P16": ["WickLeech0"],
	"P20": ["NullHound0"],
	"P22": ["SpikeBuster0"],
	"P25": ["SegmentChoir0"],
	"P26": ["SegmentChoir0"],
}

var _failures: Array[String] = []
var _stage: int = 0
var _wait_ticks: int = 0
var _ctx: Dictionary = {}
var _c1: CharacterBody2D = null
var _c2: CharacterBody2D = null
var _metric_f1: float = 0.0
var _metric_f2: float = 0.0
var _metric_v1: Vector2 = Vector2.ZERO
var _gs: Node = null
var _ad: Node = null


func _physics_process(_delta: float) -> bool:
	if _wait_ticks > 0:
		_wait_ticks -= 1
		return false

	if _stage == 0:
		_gs = root.get_node_or_null("GameState")
		_ad = root.get_node_or_null("AudioDirector")
		_check(_gs != null, "GameState autoload missing")
		_check(_ad != null, "AudioDirector autoload missing")
		if _gs == null or _ad == null:
			quit(1)
			return true
		_gs.call(&"reset_run")
		_gs.set(&"cinematics_suppressed", true)
		_ad.call(&"reset_audio_state")
		_test_audio_cues(_gs, _ad)
		_test_boundary_attack_and_hostility(_gs)
		_test_room_placements(_gs)
		_test_zero_await_in_new_scripts()
		# Stage 1 setup: SegmentChoir pebble stagger + real physics drop
		_gs.call(&"reset_run")
		_gs.set(&"cinematics_suppressed", true)
		_ctx = _build_test_arena(_gs, true, 0.0, 0.0)
		_c1 = (load(String(CORE5_PATHS["segment_choir"])) as PackedScene).instantiate() as CharacterBody2D
		_c1.position = Vector2(780.0, 220.0)
		(_ctx["arena"] as Node2D).add_child(_c1)
		_stage = 1
		_wait_ticks = 3
		return false

	if _stage == 1:
		_metric_f1 = _c1.global_position.y
		var consumed: bool = bool(_c1.call(&"receive_pebble_hit", 5.0, null))
		_check(not consumed, "SegmentChoir.receive_pebble_hit() must return false")
		_check(bool(_c1.call(&"are_segments_exposed")), "SegmentChoir segments should be exposed after pebble hit")
		_check(int(_c1.call(&"get_vulnerable_segment_count")) == 2, "SegmentChoir must expose 2 countable vulnerable segments")
		_check(bool(_c1.call(&"is_stagger_dropped")), "SegmentChoir should enter stagger drop after pebble hit")
		_stage = 2
		_wait_ticks = 45
		return false

	if _stage == 2:
		_check(_c1.global_position.y > _metric_f1 + 40.0, "SegmentChoir did not descend during stagger drop (start=%.1f now=%.1f)" % [_metric_f1, _c1.global_position.y])
		_check(StringName(_c1.call(&"get_last_cue_played")) == &"segment_rattle", "SegmentChoir did not play segment_rattle on pebble stagger")
		_free_arena(_ctx)
		# Stage 3 setup: WickLeech trail tracking + real physics move
		_gs.call(&"reset_run")
		_gs.set(&"cinematics_suppressed", true)
		_ctx = _build_test_arena(_gs, true, 0.0, 0.0)
		_c1 = (load(String(CORE5_PATHS["wick_leech"])) as PackedScene).instantiate() as CharacterBody2D
		_c1.position = Vector2(1060.0, 320.0)
		(_ctx["arena"] as Node2D).add_child(_c1)
		_stage = 3
		_wait_ticks = 2
		return false

	if _stage == 3:
		_metric_v1 = Vector2(720.0, 330.0)
		(_ctx["ltm"] as Node).call(&"register_trail", _metric_v1, Vector2(840.0, 330.0), 72.0, 1.2, 0.95, &"shard")
		_metric_f1 = _c1.global_position.x
		_check(bool(_c1.call(&"is_tracking_trail")), "WickLeech did not start tracking newly registered light trail")
		_check(float(_c1.call(&"get_tracking_delay_remaining")) > 0.0, "WickLeech missing visible tracking delay before moving")
		var tracked_orig: Vector2 = _c1.call(&"get_tracked_trail_origin") as Vector2
		_check(tracked_orig.distance_to(_metric_v1) < 5.0, "WickLeech did not lock onto trail origin")
		_stage = 4
		_wait_ticks = 65
		return false

	if _stage == 4:
		_check(_c1.global_position.x < _metric_f1 - 40.0, "WickLeech did not move toward trail origin after tracking delay (start=%.1f now=%.1f)" % [_metric_f1, _c1.global_position.x])
		_free_arena(_ctx)
		# Stage 5 setup: NullHound acoustic decoy + strictly non-homing pounce
		_gs.call(&"reset_run")
		_gs.set(&"cinematics_suppressed", true)
		_ctx = _build_test_arena(_gs, true, 0.0, 0.0)
		_c1 = (load(String(CORE5_PATHS["null_hound"])) as PackedScene).instantiate() as CharacterBody2D
		_c1.position = Vector2(920.0, 499.0)
		(_ctx["arena"] as Node2D).add_child(_c1)
		_stage = 5
		_wait_ticks = 2
		return false

	if _stage == 5:
		_metric_v1 = Vector2(1260.0, 499.0)
		(_ctx["ltm"] as Node).call(&"emit_sound_event", Vector2(520.0, 499.0), 0.55, &"footstep")
		(_ctx["ltm"] as Node).call(&"emit_sound_event", _metric_v1, 1.0, &"pebble_impact")
		_check(StringName(_c1.call(&"get_last_heard_kind")) == &"pebble_impact", "NullHound did not prioritize loud pebble_impact decoy")
		_check((_c1.call(&"get_last_heard_pos") as Vector2).distance_to(_metric_v1) < 5.0, "NullHound did not triangulate decoy position")
		_check(StringName(_c1.call(&"get_last_cue_played")) == &"dry_click", "NullHound did not play dry_click on lock")
		_stage = 6
		_wait_ticks = 1
		_metric_f2 = 0.0
		return false

	if _stage == 6:
		if bool(_c1.call(&"is_pouncing")):
			var committed_vx: float = float(_c1.call(&"get_pounce_vx"))
			var committed_target: Vector2 = _c1.call(&"get_committed_pounce_target") as Vector2
			_check(committed_vx > 0.0, "NullHound should pounce right (+X) toward pebble decoy, got vx=%.1f" % committed_vx)
			_check(committed_target.distance_to(_metric_v1) < 5.0, "NullHound committed target mismatch")
			_metric_f2 = committed_vx
			(_ctx["player"] as CharacterBody2D).position = Vector2(200.0, 499.0)
			_metric_f1 = _c1.global_position.x
			_stage = 7
			_wait_ticks = 12
			return false
		_metric_f2 += 1.0
		if _metric_f2 > 60.0:
			_check(false, "NullHound failed to enter POUNCE after dry_click lock")
			_free_arena(_ctx)
			_stage = 8
		return false

	if _stage == 7:
		_check(_c1.global_position.x > _metric_f1 + 10.0, "NullHound homed/reversed mid-pounce after player moved (before=%.1f after=%.1f)" % [_metric_f1, _c1.global_position.x])
		_check(is_equal_approx(float(_c1.call(&"get_pounce_vx")), _metric_f2), "NullHound altered pounce_vx mid-pounce")
		_free_arena(_ctx)
		_stage = 8
		return false

	if _stage == 8:
		# Stage 8 setup: SpikeBuster delayed death fuse + sibling friendly fire
		_gs.call(&"reset_run")
		_gs.set(&"cinematics_suppressed", true)
		_ctx = _build_test_arena(_gs, true, 0.0, 0.0)
		_c1 = (load(String(CORE5_PATHS["spike_buster"])) as PackedScene).instantiate() as CharacterBody2D
		_c1.position = Vector2(900.0, 499.0)
		(_ctx["arena"] as Node2D).add_child(_c1)
		_c2 = (load(String(CORE5_PATHS["null_hound"])) as PackedScene).instantiate() as CharacterBody2D
		_c2.position = Vector2(1010.0, 499.0)
		(_ctx["arena"] as Node2D).add_child(_c2)
		_stage = 9
		_wait_ticks = 2
		return false

	if _stage == 9:
		_metric_f1 = float(_c2.get(&"health"))
		_c1.call(&"take_damage", 200.0)
		_check(bool(_c1.call(&"is_in_death_fuse")), "SpikeBuster should enter delayed DEATH_FUSE on lethal damage")
		_check(StringName(_c1.call(&"get_last_cue_played")) == &"death_rattle", "SpikeBuster did not play death_rattle on entering death fuse")
		_stage = 10
		_wait_ticks = 62
		return false

	if _stage == 10:
		_check(bool(_c1.call(&"has_detonated")), "SpikeBuster failed to detonate after death fuse")
		_check(int(_c1.call(&"get_last_blast_hits")) >= 1, "SpikeBuster death blast did not hit adjacent X-Dim creature")
		var nb_hp_after: float = float(_c2.get(&"health"))
		_check(nb_hp_after < _metric_f1, "Adjacent X-Dim creature HP did not drop from SpikeBuster blast (%.1f -> %.1f)" % [_metric_f1, nb_hp_after])
		_free_arena(_ctx)
		_gs.call(&"reset_run")
		_ad.call(&"reset_audio_state")
		_cleanup_test_dir()
		if _failures.is_empty():
			print("VERIFY_COMPENDIUM_P2_CORE5_OK: audio=6/6 boundary=5/5 attackable=5/5 hostile=5/5 choir_pebble=OK ecology=3/3 rooms=11/11 await=0")
			quit(0)
		else:
			printerr("VERIFY_COMPENDIUM_P2_CORE5_FAILED (%d failures)" % _failures.size())
			quit(1)
		return true

	return true


func _check(cond: bool, msg: String) -> void:
	if not cond:
		_failures.append(msg)
		printerr("FAIL: " + msg)


func _cleanup_test_dir() -> void:
	if not DirAccess.dir_exists_absolute(TEST_SAVE_DIR):
		return
	var d: DirAccess = DirAccess.open(TEST_SAVE_DIR)
	if d == null:
		return
	d.list_dir_begin()
	var name: String = d.get_next()
	while name != "":
		if not d.current_is_dir():
			d.remove(name)
		name = d.get_next()
	d.list_dir_end()


func _make_player(pos: Vector2, sanity_val: float) -> CharacterBody2D:
	var ps: PackedScene = load("res://scenes/player.tscn") as PackedScene
	var pl: CharacterBody2D = ps.instantiate() as CharacterBody2D
	pl.position = pos
	pl.set(&"sanity_drain_paused", true)
	pl.set(&"sanity", sanity_val)
	return pl


func _build_test_arena(gs: Node, x_dim: bool, sanity_val: float, radius_px: float) -> Dictionary:
	var arena := Node2D.new()
	arena.name = "P2TestArena"

	var floor_body := StaticBody2D.new()
	var col := CollisionShape2D.new()
	var rect := RectangleShape2D.new()
	rect.size = Vector2(3000.0, 80.0)
	col.shape = rect
	col.position = Vector2(1000.0, 540.0)
	floor_body.add_child(col)
	arena.add_child(floor_body)

	var ltm_script: Script = load("res://scripts/systems/light_trail_manager.gd") as Script
	var ltm: Node = ltm_script.new()
	ltm.name = "LightTrailManager"
	arena.add_child(ltm)

	var xdir_script: Script = load("res://scripts/systems/x_dimension_director.gd") as Script
	var xdir: Node = xdir_script.new()
	xdir.name = "XDimensionDirector"
	arena.add_child(xdir)

	var pl: CharacterBody2D = _make_player(Vector2(500.0, 499.0), sanity_val)
	arena.add_child(pl)

	root.add_child(arena)
	gs.set(&"cinematics_suppressed", true)
	gs.set(&"sanity", sanity_val)
	gs.set(&"light_radius_px", radius_px)
	gs.call(&"set_x_dim_active", x_dim)
	xdir.call(&"setup", arena, pl, ltm)
	pl.set(&"sanity", sanity_val)
	pl.set(&"sanity_drain_paused", true)
	return {
		"arena": arena,
		"ltm": ltm,
		"xdir": xdir,
		"player": pl,
	}


func _free_arena(ctx: Dictionary) -> void:
	var arena: Node = ctx.get("arena") as Node
	if arena != null and is_instance_valid(arena):
		root.remove_child(arena)
		arena.free()


func _step_arena(ctx: Dictionary, creatures: Array, dt: float, ticks: int) -> void:
	var ltm: Node = ctx["ltm"] as Node
	var xdir: Node = ctx["xdir"] as Node
	for _i: int in range(ticks):
		ltm.call(&"step", dt)
		xdir.call(&"step", dt)
		for c_val in creatures:
			var c: Node = c_val as Node
			if c != null and is_instance_valid(c) and c.is_inside_tree():
				c.call(&"_physics_process", dt)


func _test_audio_cues(gs: Node, ad: Node) -> void:
	var loaded: int = int(ad.call(&"get_loaded_count"))
	_check(loaded >= 86, "Expected >= 86 loaded AudioDirector streams, got %d" % loaded)
	for cue: StringName in XDIM_CUES:
		var st: AudioStream = ad.call(&"get_stream", cue) as AudioStream
		_check(st != null, "Missing canonical X-Dim stream: %s" % String(cue))
	_check(ad.has_method(&"play_xdim_cue"), "AudioDirector missing play_xdim_cue")
	_check(ad.has_method(&"get_xdim_cue_count"), "AudioDirector missing get_xdim_cue_count")

	var ctx: Dictionary = _build_test_arena(gs, false, 80.0, 220.0)
	var before_silence: int = int(ad.call(&"get_xdim_cue_count", &"short_silence"))
	var before_rattle: int = int(ad.call(&"get_xdim_cue_count", &"segment_rattle"))
	gs.set(&"sanity", 0.0)
	gs.call(&"set_x_dim_active", true)
	_step_arena(ctx, [], 0.05, 20)
	var after_silence: int = int(ad.call(&"get_xdim_cue_count", &"short_silence"))
	var after_rattle: int = int(ad.call(&"get_xdim_cue_count", &"segment_rattle"))
	_check(after_silence > before_silence, "short_silence did not play on Zero-Light transition")
	_check(after_rattle > before_rattle, "distant segment_rattle did not play on Zero-Light transition")
	_free_arena(ctx)


func _test_boundary_attack_and_hostility(gs: Node) -> void:
	var radius: float = 220.0
	for cid: String in CORE5_PATHS.keys():
		gs.call(&"reset_run")
		gs.set(&"cinematics_suppressed", true)
		var ctx: Dictionary = _build_test_arena(gs, false, 80.0, radius)
		var arena: Node2D = ctx["arena"] as Node2D
		var xdir: Node = ctx["xdir"] as Node
		var ps: PackedScene = load(String(CORE5_PATHS[cid])) as PackedScene
		_check(ps != null, "Failed to load scene: %s" % String(CORE5_PATHS[cid]))
		if ps == null:
			_free_arena(ctx)
			continue

		var c: CharacterBody2D = ps.instantiate() as CharacterBody2D
		var spawn_y: float = 499.0 if cid in ["spike_buster", "null_hound", "seam_eater"] else 360.0
		c.position = Vector2(560.0, spawn_y)
		arena.add_child(c)

		_step_arena(ctx, [c], 0.05, 10)
		var light_center: Vector2 = xdir.call(&"get_safe_light_center") as Vector2
		var dist_from_center: float = c.global_position.distance_to(light_center)
		_check(dist_from_center >= radius - 1.0, "%s violated safe Light boundary when Light > 0 (dist=%.1f < r=%.1f)" % [cid, dist_from_center, radius])
		_check(not bool(c.call(&"is_hostile")), "%s should be passive when Light > 0" % cid)
		_check(not bool(c.call(&"is_corpse")), "%s is_corpse() must always return false" % cid)

		var stepper: Node = c.get_node_or_null("UncannyStepper")
		var passive_fps: float = float(stepper.get(&"step_fps")) if stepper != null else 0.0

		var hp_before: float = float(c.get(&"health"))
		c.call(&"take_damage", 15.0)
		var hp_after: float = float(c.get(&"health"))
		_check(hp_after < hp_before, "%s must be attackable from inside Light (before=%.1f after=%.1f)" % [cid, hp_before, hp_after])

		gs.set(&"sanity", 0.0)
		gs.call(&"set_x_dim_active", true)
		_step_arena(ctx, [c], 0.05, 4)
		var hostile_fps: float = float(stepper.get(&"step_fps")) if stepper != null else 0.0
		_check(bool(c.call(&"is_hostile")), "%s did not shift to HOSTILE at Zero-Light" % cid)
		_check(hostile_fps > passive_fps, "%s step_fps did not increase on hostility (%.1f -> %.1f)" % [cid, passive_fps, hostile_fps])
		_check(int(c.call(&"get_cue_play_count")) >= 1, "%s did not emit canonical sound cue on Zero-Light activation" % cid)

		var sanity_before_kill: float = float(gs.get(&"sanity"))
		c.call(&"take_damage", 500.0)
		if cid == "spike_buster":
			_step_arena(ctx, [c], 0.05, 22)
		var sanity_after_kill: float = float(gs.get(&"sanity"))
		_check(is_equal_approx(sanity_before_kill, sanity_after_kill), "%s kill during x_dim_active restored Light (%.1f -> %.1f)" % [cid, sanity_before_kill, sanity_after_kill])
		_check(bool(c.call(&"is_dead")), "%s should be dead after lethal damage" % cid)
		_free_arena(ctx)


func _test_room_placements(gs: Node) -> void:
	for room_id: String in ROOM_EXPECTATIONS.keys():
		gs.call(&"reset_run")
		gs.set(&"cinematics_suppressed", true)
		var path: String = "res://scenes/rooms/ch01/%s.tscn" % room_id
		var ps: PackedScene = load(path) as PackedScene
		_check(ps != null, "Failed to load room scene: %s" % path)
		if ps == null:
			continue
		var room: Node = ps.instantiate()
		root.add_child(room)
		for expected_name: String in ROOM_EXPECTATIONS[room_id] as Array:
			_check(room.get_node_or_null(expected_name) != null, "Room %s missing expected node %s" % [room_id, expected_name])
		if room_id == "P11":
			for ch: Node in room.get_children():
				var scr: Script = ch.get_script() as Script
				if scr != null:
					var sp: String = scr.resource_path
					_check(not sp.ends_with("/roach.gd") and not sp.ends_with("/bat.gd"), "P11 must not contain Roach or Bat")
		root.remove_child(room)
		room.free()


func _test_zero_await_in_new_scripts() -> void:
	var paths: Array[String] = [
		"res://scripts/enemies/x_dim_creature.gd",
		"res://scripts/enemies/segment_choir.gd",
		"res://scripts/enemies/spike_buster.gd",
		"res://scripts/enemies/wick_leech.gd",
		"res://scripts/enemies/null_hound.gd",
		"res://scripts/enemies/seam_eater.gd",
		"res://scripts/autoload/audio_director.gd",
		"res://scripts/systems/x_dimension_director.gd",
	]
	var rx := RegEx.new()
	rx.compile("\\bawait\\b")
	for p: String in paths:
		var fa: FileAccess = FileAccess.open(p, FileAccess.READ)
		_check(fa != null, "Could not open script for await audit: %s" % p)
		if fa == null:
			continue
		var txt: String = fa.get_as_text()
		fa.close()
		_check(rx.search(txt) == null, "Forbidden coroutine keyword 'await' found in %s" % p)
