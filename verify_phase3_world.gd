extends SceneTree
## Phase 3 verification suite: 3 biome backdrops, 10 new rooms (P16-P24, R16),
## 30-room BFS reachability, vertical tiling, P17 puzzle, 3-Seal bosses,
## Spatial Gaslighting mutations, vignette isolation, and AudioDirector mappings.
## Strictly typed GDScript 2.0, zero coroutines.

const NEW_ROOMS: Array[String] = [
	"P16", "P17", "R16",
	"P18", "P19", "P20", "P21",
	"P22", "P23", "P24",
]
const ALL_30_ROOMS: Array[String] = [
	"R1", "P1", "P2", "R_SCI", "P3", "P4", "P5", "P6", "R8",
	"P9", "P10", "P11", "R12", "P13", "P14", "R15",
	"P16", "P17", "R16", "P18", "P19", "P20", "P21", "P22", "P23", "P24",
	"P25", "P26", "P27", "R17",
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
		var ok: bool = _run_phase3_checks()
		quit(0 if ok else 1)
		return true
	return false


func _run_phase3_checks() -> bool:
	var gs: Node = root.get_node_or_null("GameState")
	var ad: Node = root.get_node_or_null("AudioDirector")
	if gs == null or ad == null:
		printerr("FAIL: GameState or AudioDirector missing")
		return false

	# 1. All 3 biome backdrop PNGs load non-null
	for apath in [
		"res://assets/art/ch01/biomes/cistern_sluice_bg.png",
		"res://assets/art/ch01/biomes/lab_tile_oxblood_bg.png",
		"res://assets/art/ch01/biomes/septic_burrow_bg.png",
	]:
		if load(apath) as Texture2D == null:
			printerr("FAIL: missing biome texture: ", apath)
			return false

	var max_step_y: float = _measured_apex * 0.78
	var max_gap_x: float = _measured_reach * 0.78

	# 2. Check all 10 new rooms: oxblood solids, bayer2 fog, RotProps, NEAREST/z<0 props, clinical purity, <=78% reach
	for rname in NEW_ROOMS:
		_reset_gs(gs)
		var spath: String = "res://scenes/rooms/ch01/%s.tscn" % rname
		var ps: PackedScene = load(spath) as PackedScene
		if ps == null:
			printerr("FAIL: cannot load ", spath)
			return false
		var rm: Node = ps.instantiate()
		root.add_child(rm)

		if rm.get_node_or_null("RotProps") == null:
			printerr("FAIL: missing RotProps in ", rname)
			rm.free()
			return false
		var solids: Node = rm.get_node_or_null("Solids")
		if solids == null or StringName(solids.get(&"palette_preset")) != &"oxblood":
			printerr("FAIL: Solids.palette_preset != oxblood in ", rname)
			rm.free()
			return false
		var atmo: Node = rm.get_node_or_null("BunkerAtmosphere")
		if atmo == null or int(atmo.get(&"fog_bayer_mode")) != 2:
			printerr("FAIL: BunkerAtmosphere.fog_bayer_mode != 2 in ", rname)
			rm.free()
			return false
		if not _check_props(rm, rname, rname == "P20" or rname == "P21"):
			rm.free()
			return false
		if not _check_platform_reach(rm, rname, max_step_y, max_gap_x):
			rm.free()
			return false
		rm.free()

	# 3. Verify multi-row vertical tiling on tall rooms (P5, P18, P23)
	for tall in ["P5", "P18", "P23"]:
		_reset_gs(gs)
		var rm: Node = (load("res://scenes/rooms/ch01/%s.tscn" % tall) as PackedScene).instantiate()
		root.add_child(rm)
		var pb: Node = rm.get_node_or_null("PixelBackdrop")
		var rows_y: Dictionary = {}
		if pb != null:
			for ch in pb.get_children():
				if ch.name.begins_with("OxbloodWallTile_") and ch is Node2D:
					rows_y[int(roundf((ch as Node2D).position.y))] = true
		rm.free()
		if rows_y.size() < 2:
			printerr("FAIL: tall room ", tall, " expected >=2 vertical tile rows, got=", rows_y.keys())
			return false

	# 4. BFS reachability from R1 across ALL 30 rooms + spawn existence
	if not _verify_bfs_30(gs):
		return false

	# 5. P17 2-switch pressure puzzle -> p17_sluice_open
	_reset_gs(gs)
	var p17: Node = (load("res://scenes/rooms/ch01/P17.tscn") as PackedScene).instantiate()
	root.add_child(p17)
	var shard_scr: GDScript = load("res://scripts/player/shard_projectile.gd") as GDScript
	var shard: Area2D = shard_scr.new() as Area2D
	p17.get_node("ValveA").call("_on_area_entered", shard)
	if bool(gs.has_flag(&"p17_sluice_open")):
		printerr("FAIL: P17 sluice opened after only 1 valve")
		shard.free()
		p17.free()
		return false
	p17.get_node("ValveB").call("_on_area_entered", shard)
	shard.free()
	if not bool(gs.has_flag(&"p17_sluice_open")):
		printerr("FAIL: P17 sluice did not open after both valves")
		p17.free()
		return false
	p17.free()

	# 6. 3-Seal bosses: R16 SluiceMatriarchBoss -> seal_cistern, P10 FlayedArchivist -> seal_prison, R15 RatKingBoss -> seal_burrow
	_reset_gs(gs)
	gs.set("next_spawn", &"from_p17")
	var r16: Node = (load("res://scenes/rooms/ch01/R16.tscn") as PackedScene).instantiate()
	root.add_child(r16)
	var r16_player: CharacterBody2D = r16.get_node("Player") as CharacterBody2D
	var matriarch: CharacterBody2D = r16.get_node("SluiceMatriarchBoss") as CharacterBody2D
	var to_p17: Node = r16.get_node("ToP17")
	var to_p5_r16: Node = r16.get_node("ToP5")
	matriarch.call("spawn_ticks_now")
	matriarch.call("spawn_ticks_now")
	matriarch.call("spawn_ticks_now")
	if int(matriarch.call("get_active_tick_count")) != 2:
		printerr("FAIL: SluiceMatriarchBoss tick cap != 2")
		r16.free()
		return false
	var hp0: float = float(matriarch.get("health"))
	var test_shard: Area2D = shard_scr.new() as Area2D
	test_shard.set("source_body", r16_player)
	r16.add_child(test_shard)
	test_shard.call("_on_body_entered", matriarch)
	if is_instance_valid(test_shard):
		test_shard.free()
	if float(matriarch.get("health")) >= hp0:
		printerr("FAIL: SluiceMatriarchBoss ignored ShardProjectile damage")
		r16.free()
		return false
	if not bool(to_p17.get("temporarily_locked")):
		printerr("FAIL: SluiceMatriarchBoss aggro did not lock ToP17")
		r16.free()
		return false
	var melee_scr: GDScript = load("res://scripts/player/melee_slash.gd") as GDScript
	var slash: Area2D = melee_scr.new() as Area2D
	slash.set("source_player", r16_player)
	r16.add_child(slash)
	var hp1: float = float(matriarch.get("health"))
	slash.call("_on_body_entered", matriarch)
	if is_instance_valid(slash):
		slash.free()
	if float(matriarch.get("health")) >= hp1:
		printerr("FAIL: SluiceMatriarchBoss ignored MeleeSlash damage")
		r16.free()
		return false
	r16_player.call("set_sanity", 45.0)
	matriarch.call("take_damage", 240.0)
	if not bool(gs.get("seal_cistern")) or absf(float(r16_player.get("sanity")) - 100.0) > 0.05:
		printerr("FAIL: SluiceMatriarchBoss death did not set seal_cistern + refill sanity")
		r16.free()
		return false
	if bool(to_p17.get("temporarily_locked")) or not bool(to_p5_r16.call("_is_unlocked")):
		printerr("FAIL: SluiceMatriarchBoss death did not unseal ToP17 & ToP5")
		r16.free()
		return false
	r16.free()

	# Verify P10 GuardMiniBoss locks/unlocks secondary ToP20 + sets seal_prison
	var p10: Node = (load("res://scenes/rooms/ch01/P10.tscn") as PackedScene).instantiate()
	root.add_child(p10)
	var arch: CharacterBody2D = p10.get_node("GuardMiniBoss") as CharacterBody2D
	var p10_to_p20: Node = p10.get_node("ToP20")
	arch.call("take_damage", 10.0)
	if not bool(p10_to_p20.get("temporarily_locked")):
		printerr("FAIL: GuardMiniBoss did not lock secondary exit ToP20")
		p10.free()
		return false
	arch.call("take_damage", 200.0)
	if not bool(gs.get("seal_prison")) or bool(p10_to_p20.get("temporarily_locked")):
		printerr("FAIL: GuardMiniBoss death did not set seal_prison & unlock ToP20")
		p10.free()
		return false
	p10.free()

	# Verify R15 RatKingBoss sets seal_burrow -> has_all_seals() == true
	var r15: Node = (load("res://scenes/rooms/ch01/R15.tscn") as PackedScene).instantiate()
	root.add_child(r15)
	var rat: CharacterBody2D = r15.get_node("RatKingBoss") as CharacterBody2D
	rat.call("take_damage", 240.0)
	if not bool(gs.get("seal_burrow")) or not bool(gs.call("has_all_seals")):
		printerr("FAIL: 3 seals not complete after RatKingBoss death")
		r15.free()
		return false
	r15.free()

	# 7. Spatial Gaslighting mutations on P5, P6, R_SCI, P11 + vignette isolation reset
	_reset_gs(gs)
	var p11_s0: Node = (load("res://scenes/rooms/ch01/P11.tscn") as PackedScene).instantiate()
	root.add_child(p11_s0)
	var p11_rad_0: float = float(((p11_s0.get_node("SanityOverlay/DarknessVignette") as ColorRect).material as ShaderMaterial).get_shader_parameter(&"max_radius"))
	p11_s0.free()

	var p5_s0: Node = (load("res://scenes/rooms/ch01/P5.tscn") as PackedScene).instantiate()
	root.add_child(p5_s0)
	var p5_rad_0: float = float(((p5_s0.get_node("SanityOverlay/DarknessVignette") as ColorRect).material as ShaderMaterial).get_shader_parameter(&"max_radius"))
	var p5_stage_0: int = int(p5_s0.call("get_gaslighting_stage"))
	var p5_roots_0: Node = p5_s0.get_node_or_null("GaslightShrineRoots")
	p5_s0.free()
	if p5_stage_0 != 0 or p5_roots_0 != null or absf(p5_rad_0 - 0.72) > 0.01:
		printerr("FAIL: P5 stage 0 mismatch stage=", p5_stage_0, " rad=", p5_rad_0, " (vignette leak!)")
		return false

	gs.set("seal_cistern", true)
	gs.set("seal_prison", true)
	for g_room in ["P5", "P6", "R_SCI", "P11"]:
		var gr: Node = (load("res://scenes/rooms/ch01/%s.tscn" % g_room) as PackedScene).instantiate()
		root.add_child(gr)
		if int(gr.call("get_gaslighting_stage")) != 2:
			printerr("FAIL: gaslighting stage != 2 in ", g_room)
			gr.free()
			return false
		if g_room == "P5":
			if gr.get_node_or_null("GaslightShrineRoots") == null:
				printerr("FAIL: P5 missing GaslightShrineRoots at stage 2")
				gr.free()
				return false
			if not _has_unblinking_eye(gr):
				printerr("FAIL: P5 eyes not unblinking at stage 2")
				gr.free()
				return false
		elif g_room == "P11":
			var p11_rad_2: float = float(((gr.get_node("SanityOverlay/DarknessVignette") as ColorRect).material as ShaderMaterial).get_shader_parameter(&"max_radius"))
			if p11_rad_2 >= p11_rad_0 - 0.01:
				printerr("FAIL: P11 vignette did not tighten at stage 2: ", p11_rad_0, " -> ", p11_rad_2)
				gr.free()
				return false
			if not _has_unblinking_eye(gr):
				printerr("FAIL: P11 eyes not unblinking at stage 2")
				gr.free()
				return false
		elif g_room == "R_SCI":
			if not _has_unblinking_eye(gr):
				printerr("FAIL: R_SCI eyes not unblinking at stage 2")
				gr.free()
				return false
		gr.free()

	# 8. AudioDirector surface mappings + P24 Playdead Silence-as-Floor
	var want_surf: Dictionary = {
		"P16": &"wet_sludge", "P17": &"wet_sludge", "R16": &"wet_sludge",
		"P18": &"tile", "P19": &"metal_grate", "P20": &"tile", "P21": &"tile",
		"P22": &"organic_rot", "P23": &"organic_rot", "P24": &"organic_rot",
	}
	for rname in want_surf.keys():
		var got_s: StringName = StringName(ad.call(&"resolve_room_surface", String(rname)))
		if got_s != StringName(want_surf[rname]):
			printerr("FAIL: AudioDirector surface mismatch for ", rname, " got=", got_s, " want=", want_surf[rname])
			return false
	ad.call(&"enter_room", "P24")
	ad.call(&"step_simulation", 0.05)
	if float(ad.call(&"get_ambience_target_db")) > -79.0:
		printerr("FAIL: P24 did not enforce Playdead Silence-as-Floor (got dB=", ad.call(&"get_ambience_target_db"), ")")
		return false

	print("VERIFY_PHASE3_OK: biomes=3 new_rooms=10 bfs_30=true vertical_tile=true p17_puzzle=true seals_3_of_3=true gaslighting=true vignette_isolated=true audio_p24_silent=true")
	return true


func _check_props(node: Node, rname: String, check_clinical: bool) -> bool:
	var flora_rot_kinds: Dictionary = {0: true, 1: true, 2: true, 4: true, 5: true, 6: true}
	var stack: Array[Node] = [node]
	while not stack.is_empty():
		var cur: Node = stack.pop_back()
		for ch in cur.get_children():
			stack.append(ch)
		var scr: Script = cur.get_script() as Script
		if scr == null:
			continue
		var gname: StringName = scr.get_global_name()
		if gname == &"HandDrawnProp":
			if (cur as Node2D).z_index >= 0:
				printerr("FAIL: HandDrawnProp z_index >= 0 in ", rname, " node=", cur.name)
				return false
			var art: Sprite2D = cur.get_node_or_null("ArtSprite") as Sprite2D
			if art == null or art.texture_filter != CanvasItem.TEXTURE_FILTER_NEAREST:
				printerr("FAIL: HandDrawnProp non-NEAREST in ", rname, " node=", cur.name)
				return false
			if check_clinical:
				var tag: StringName = cur.get(&"biome_tag")
				var tex: Texture2D = cur.get(&"texture") as Texture2D
				var tp: String = tex.resource_path if tex != null else ""
				if tag == &"flora" or tag == &"botanical" or "/flora/" in tp:
					printerr("FAIL: clinical purity violated in ", rname, " prop=", cur.name)
					return false
		elif check_clinical and gname == &"RotProp":
			if flora_rot_kinds.has(int(cur.get(&"kind"))):
				printerr("FAIL: wild RotProp flora in clinical ", rname, " node=", cur.name)
				return false
		# Forest/Earth terrain (briar_stalker) is intentionally allowed in P20/P21; wild flora props remain banned above.
	return true


func _has_unblinking_eye(node: Node) -> bool:
	var scr: Script = node.get_script() as Script
	if scr != null and scr.get_global_name() == &"WatchingEye":
		return bool(node.get(&"unblinking"))
	for ch in node.get_children():
		if _has_unblinking_eye(ch):
			return true
	return false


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
		var missing: Array[String] = []
		for rname in ALL_30_ROOMS:
			var rp: String = "res://scenes/rooms/ch01/%s.tscn" % rname
			if not visited.has(rp):
				missing.append(rname)
		printerr("FAIL: BFS reached only ", visited.size(), "/30 rooms; missing=", missing)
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
