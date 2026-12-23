extends SceneTree
## Phase F verification suite: 12 metroidvania art PNGs, bunker_mv_tileset.tres,
## MVTrimLayer across 9+ rooms, /level-design metrics/flag-aware graph/pacing,
## /platformer coyote + corner correction + terminal velocity, /camera-systems
## look-ahead framerate parity + additive shake, and live physics checks for all
## 4 shapeshift gates, VerticalUpdraft, CrumbleBridge, HiddenCache, and 4 BiomeHazards.
## Strictly typed GDScript 2.0, zero coroutines.

const MV_PNGS: Array[String] = [
	"res://assets/art/ch01/metroidvania/bat_sonar_ceiling_sheet.png",
	"res://assets/art/ch01/metroidvania/crumble_bridge_sheet.png",
	"res://assets/art/ch01/metroidvania/hazard_eclipse_ward_sheet.png",
	"res://assets/art/ch01/metroidvania/hazard_ice_shelf_sheet.png",
	"res://assets/art/ch01/metroidvania/hazard_spore_geyser_sheet.png",
	"res://assets/art/ch01/metroidvania/hazard_undertow_jet_sheet.png",
	"res://assets/art/ch01/metroidvania/hidden_cache_sheet.png",
	"res://assets/art/ch01/metroidvania/mole_burrow_seam_sheet.png",
	"res://assets/art/ch01/metroidvania/mv_trim_tiles_atlas.png",
	"res://assets/art/ch01/metroidvania/rat_scent_nest_sheet.png",
	"res://assets/art/ch01/metroidvania/roach_vent_grate.png",
	"res://assets/art/ch01/metroidvania/updraft_vent_sheet.png",
]

const REQUIRED_TRIM_ROOMS: Array[String] = [
	"P2", "P5", "P6", "P11", "P14", "P16", "P19", "P22", "P25",
]

const ALL_30_ROOMS: Array[String] = [
	"R1", "P1", "P2", "R_SCI", "P3", "P4", "P5", "P6", "R8",
	"P9", "P10", "P11", "R12", "P13", "P14", "R15",
	"P16", "P17", "R16", "P18", "P19", "P20", "P21", "P22", "P23", "P24",
	"P25", "P26", "P27", "R17",
]

const PRESERVED_SECRETS: Dictionary = {
	"P2": "SecretCrack",
	"P5": "SoundEcho",
	"P11": "BuriedSecret",
	"P14": "FoodTrail",
}

const NO_FLORA_ROOMS: Array[String] = ["P11", "P20", "P21", "R12", "R17"]
const ZERO_ENEMY_ROOMS: Array[String] = ["R1", "P13", "P24", "P27"]

const PLAYER_SCENE: PackedScene = preload("res://scenes/player.tscn")
const LEVEL_CTRL_SCRIPT: Script = preload("res://scripts/environment/level_controller.gd")
const ROACH_VENT_SCRIPT: Script = preload("res://scripts/world/roach_crawl_vent.gd")
const MOLE_SEAM_SCRIPT: Script = preload("res://scripts/world/mole_burrow_seam.gd")
const BAT_CEIL_SCRIPT: Script = preload("res://scripts/world/bat_sonar_ceiling.gd")
const UPDRAFT_SCRIPT: Script = preload("res://scripts/world/vertical_updraft.gd")
const RAT_NEST_SCRIPT: Script = preload("res://scripts/world/rat_scent_nest.gd")
const CRUMBLE_SCRIPT: Script = preload("res://scripts/world/crumble_bridge.gd")
const HAZARD_SCRIPT: Script = preload("res://scripts/world/biome_hazard.gd")
const CACHE_SCRIPT: Script = preload("res://scripts/world/hidden_cache.gd")

enum Phase {
	JUMP_SETTLE,
	JUMP_RUNUP,
	JUMP_FLIGHT,
	COYOTE_TICK6_SETUP,
	COYOTE_TICK6_RUN,
	COYOTE_TICK7_SETUP,
	COYOTE_TICK7_RUN,
	CORNER_CLIP_SETUP,
	CORNER_CLIP_RUN,
	CORNER_CENTER_SETUP,
	CORNER_CENTER_RUN,
	FREEFALL_RUN,
	ROACH_VENT_NORMAL,
	ROACH_VENT_ROACH,
	SYNC_FINISH,
}

var _phase: Phase = Phase.JUMP_SETTLE
var _ticks: int = 0
var _failed: bool = false

# Shared arena handles
var _arena: Node2D = null
var _floor: StaticBody2D = null
var _player: PlayerFSM = null

# Jump metrics
var _jump_start: Vector2 = Vector2.ZERO
var _jump_apex: float = 0.0
var _jump_airborne: bool = false
var _measured_apex: float = 0.0
var _measured_reach: float = 0.0

# Coyote checks
var _coyote_air_ticks: int = 0
var _coyote6_ok: bool = false
var _coyote6_no_double: bool = false
var _coyote6_jumped: bool = false
class TraumaHost extends Node2D:
	var trauma_calls: int = 0
	var last_trauma: float = 0.0
	func add_camera_trauma(amount: float) -> void:
		trauma_calls += 1
		last_trauma = amount


var _trim_room_count: int = 0
var _coyote7_pressed: bool = false
var _coyote7_failed_ok: bool = false

# Corner correction checks
var _clip_max_up: float = 0.0
var _clip_nudge_dx: float = 0.0
var _center_blocked_ok: bool = false
var _center_start_y: float = 0.0

# Freefall
var _max_fall_vy: float = 0.0

# Roach vent
var _vent_normal_blocked: bool = false
var _vent_roach_entered: bool = false


func _initialize() -> void:
	_setup_jump_arena()


func _physics_process(_delta: float) -> bool:
	if _failed:
		quit(1)
		return true

	match _phase:
		Phase.JUMP_SETTLE:
			_ticks += 1
			if _ticks >= 20:
				_ticks = 0
				Input.action_press(&"move_right")
				_phase = Phase.JUMP_RUNUP
		Phase.JUMP_RUNUP:
			_ticks += 1
			if _ticks >= 30:
				_ticks = 0
				_jump_start = _player.position
				Input.action_press(&"jump")
				_phase = Phase.JUMP_FLIGHT
		Phase.JUMP_FLIGHT:
			_jump_apex = maxf(_jump_apex, _jump_start.y - _player.position.y)
			if not _player.is_on_floor():
				_jump_airborne = true
			elif _jump_airborne:
				Input.action_release(&"jump")
				Input.action_release(&"move_right")
				_measured_apex = _jump_apex
				_measured_reach = _player.position.x - _jump_start.x
				_teardown_arena()
				if _measured_apex < 250.0 or _measured_reach < 480.0:
					_fail("Jump metrics too low apex=%.1f reach=%.1f" % [_measured_apex, _measured_reach])
					quit(1)
					return true
				_phase = Phase.COYOTE_TICK6_SETUP

		Phase.COYOTE_TICK6_SETUP:
			_setup_coyote_arena()
			_ticks = 0
			_coyote_air_ticks = 0
			_coyote6_jumped = false
			_phase = Phase.COYOTE_TICK6_RUN
		Phase.COYOTE_TICK6_RUN:
			_ticks += 1
			if _ticks == 10:
				# Drop floor right underneath standing player so player steps off into air cleanly
				_floor.queue_free()
				_floor = null
			elif _ticks > 10:
				if not _player.is_on_floor():
					_coyote_air_ticks += 1
				if _coyote_air_ticks == 5 and not _coyote6_jumped:
					# Input.action_press fires is_action_just_pressed on the NEXT physics tick (air=6, coyote=1).
					Input.action_press(&"jump")
				elif _coyote_air_ticks == 7 and not _coyote6_jumped:
					# Visible after Player's air=6 tick has executed.
					Input.action_release(&"jump")
					if _player.current_state == PlayerFSM.State.JUMP and _player.velocity.y <= -680.0:
						_coyote6_ok = true
					else:
						_fail("Coyote tick 6 failed: state=%d vy=%.1f coyote=%d" % [int(_player.current_state), _player.velocity.y, _player.get_coyote_ticks()])
						quit(1)
						return true
					_coyote6_jumped = true
					# Attempt immediate double-jump inside what would have been the coyote window
					_player.velocity.y = 40.0
					Input.action_press(&"jump")
				elif _coyote6_jumped and _coyote_air_ticks >= 9:
					Input.action_release(&"jump")
					_coyote6_no_double = (_player.velocity.y > -200.0 and _player.get_coyote_ticks() == 0)
					_teardown_arena()
					if not _coyote6_no_double:
						_fail("Player double-jumped inside coyote window")
						quit(1)
						return true
					_phase = Phase.COYOTE_TICK7_SETUP

		Phase.COYOTE_TICK7_SETUP:
			_setup_coyote_arena()
			_ticks = 0
			_coyote_air_ticks = 0
			_coyote7_pressed = false
			_phase = Phase.COYOTE_TICK7_RUN
		Phase.COYOTE_TICK7_RUN:
			_ticks += 1
			if _ticks == 10:
				_floor.queue_free()
				_floor = null
			elif _ticks > 10:
				if not _player.is_on_floor():
					_coyote_air_ticks += 1
				if _coyote_air_ticks == 6 and not _coyote7_pressed:
					# Fires is_action_just_pressed on air=7 when coyote_ticks == 0.
					Input.action_press(&"jump")
					_coyote7_pressed = true
				elif _coyote_air_ticks == 8:
					Input.action_release(&"jump")
					if _player.current_state == PlayerFSM.State.FALL and _player.velocity.y >= 0.0:
						_coyote7_failed_ok = true
					else:
						_fail("Coyote tick 7 unexpectedly jumped: state=%d vy=%.1f coyote=%d" % [int(_player.current_state), _player.velocity.y, _player.get_coyote_ticks()])
						quit(1)
						return true
					_teardown_arena()
					_phase = Phase.CORNER_CLIP_SETUP

		Phase.CORNER_CLIP_SETUP:
			# Ceiling slab x=[0..200], y=[160..200] (bottom=200).
			# Player capsule r=16 -> at x=210, left edge=194 (6 px overlap with ceiling right corner at x=200).
			_setup_corner_arena(210.0)
			_ticks = 0
			_clip_max_up = 0.0
			_phase = Phase.CORNER_CLIP_RUN
		Phase.CORNER_CLIP_RUN:
			_ticks += 1
			if _ticks == 2:
				_player.velocity = Vector2(0.0, -720.0)
				_player.transition_to(PlayerFSM.State.JUMP)
			elif _ticks >= 3 and _ticks <= 16:
				_clip_max_up = maxf(_clip_max_up, 278.0 - _player.position.y)
				_clip_nudge_dx = maxf(_clip_nudge_dx, _player.position.x - 210.0)
			elif _ticks > 16:
				_teardown_arena()
				if _clip_nudge_dx < 5.0 or _clip_max_up < 80.0:
					_fail("Ceiling corner correction failed: dx=%.1f max_up=%.1f" % [_clip_nudge_dx, _clip_max_up])
					quit(1)
					return true
				_phase = Phase.CORNER_CENTER_SETUP

		Phase.CORNER_CENTER_SETUP:
			# Centered 20 px overlap: player at x=196 -> left=180 (20px under x=200 > 8px corner_correction_px)
			_setup_corner_arena(196.0)
			_ticks = 0
			_center_start_y = 278.0
			_phase = Phase.CORNER_CENTER_RUN
		Phase.CORNER_CENTER_RUN:
			_ticks += 1
			if _ticks == 2:
				_player.velocity = Vector2(0.0, -720.0)
				_player.transition_to(PlayerFSM.State.JUMP)
			elif _ticks >= 12:
				var top_y: float = _player.position.y - 72.0
				_center_blocked_ok = (top_y >= 198.0 and absf(_player.position.x - 196.0) < 1.0)
				if not _center_blocked_ok:
					_teardown_arena()
					_fail("Centered 20px ceiling clip was not blocked: pos=%s top=%.1f" % [str(_player.position), top_y])
					quit(1)
					return true
				# Reuse open arena without ceiling for long freefall terminal velocity check
				var ceil_node: Node = _arena.get_node_or_null("CeilingSlab")
				if ceil_node != null:
					ceil_node.queue_free()
				_player.position = Vector2(400.0, -2000.0)
				_player.velocity = Vector2.ZERO
				_player.transition_to(PlayerFSM.State.FALL)
				_max_fall_vy = 0.0
				_ticks = 0
				_phase = Phase.FREEFALL_RUN

		Phase.FREEFALL_RUN:
			_ticks += 1
			_max_fall_vy = maxf(_max_fall_vy, _player.velocity.y)
			if _ticks >= 130:
				var cap: float = _player.max_fall_speed + 1.0
				var ok_fall: bool = (_max_fall_vy <= cap and _max_fall_vy >= _player.max_fall_speed * 0.95)
				_teardown_arena()
				if not ok_fall:
					_fail("Freefall terminal velocity out of bounds: max_vy=%.1f cap=%.1f" % [_max_fall_vy, cap])
					quit(1)
					return true
				_setup_roach_vent_arena(false)
				_ticks = 0
				_phase = Phase.ROACH_VENT_NORMAL

		Phase.ROACH_VENT_NORMAL:
			_ticks += 1
			if _ticks == 5:
				Input.action_press(&"move_right")
			elif _ticks >= 45:
				Input.action_release(&"move_right")
				# Vent centered at x=400, width=180 -> left lip starts at x=310, player r=16 -> stopped around x<=298
				_vent_normal_blocked = (_player.position.x < 306.0)
				_teardown_arena()
				if not _vent_normal_blocked:
					_fail("Normal 72px player entered RoachCrawlVent (x=%.1f)" % _player.position.x)
					quit(1)
					return true
				_setup_roach_vent_arena(true)
				_ticks = 0
				_phase = Phase.ROACH_VENT_ROACH

		Phase.ROACH_VENT_ROACH:
			_ticks += 1
			if _ticks == 5:
				Input.action_press(&"move_right")
			elif _ticks >= 60:
				Input.action_release(&"move_right")
				# Roach form must pass under left lip (x=310..334) well into vent cavity (x>360)
				_vent_roach_entered = (_player.position.x >= 360.0)
				_teardown_arena()
				if not _vent_roach_entered:
					_fail("Roach form failed to enter RoachCrawlVent (x=%.1f)" % _player.position.x)
					quit(1)
					return true
				_phase = Phase.SYNC_FINISH

		Phase.SYNC_FINISH:
			var ok: bool = _run_sync_suite()
			quit(0 if ok else 1)
			return true

	return false


func _run_sync_suite() -> bool:
	var gs: Node = root.get_node_or_null("GameState")
	if gs == null:
		return _fail("GameState autoload missing")

	# 1. All 12 MV PNGs + bunker_mv_tileset.tres + MVTrimLayer across 9+ rooms
	if not _check_assets_and_trim_layers(gs):
		return false

	# 2. /level-design: flag-aware goal_reachable(), return-to-checkpoint from every room, pacing, purity
	if not _check_level_design_graph_and_pacing(gs):
		return false

	# 3. /camera-systems: look-ahead framerate parity (1/30 vs 1/144) + additive shake composition
	if not _check_camera_systems(gs):
		return false

	# 4. Shapeshift gates (Mole, Bat, Rat) + Updraft + CrumbleBridge + HiddenCache + 4 BiomeHazards
	if not _check_mv_mechanics(gs):
		return false

	var fmt: String = (
		"VERIFY_PHASE_F_OK: pngs=12 tileset=surface_type trim_rooms=%d "
		+ "jump=(%.1f,%.1f) coyote6=%s coyote7_block=%s nodbl=%s corner_nudge=%.1f center_block=%s fall_cap=%.1f "
		+ "roach_vent=(block=%s,enter=%s) graph_30=ok return_ckpt=ok pacing=ok cam_parity=ok mv_gates=ok hazards=4"
	)
	print(
		fmt % [
			_trim_room_count,
			_measured_apex, _measured_reach,
			str(_coyote6_ok), str(_coyote7_failed_ok), str(_coyote6_no_double),
			_clip_nudge_dx, str(_center_blocked_ok), _max_fall_vy,
			str(_vent_normal_blocked), str(_vent_roach_entered),
		]
	)
	return true


func _check_assets_and_trim_layers(gs: Node) -> bool:
	for p in MV_PNGS:
		if load(p) as Texture2D == null:
			return _fail("Failed to load MV PNG: " + p)

	var ts: TileSet = load("res://assets/tiles/bunker_mv_tileset.tres") as TileSet
	if ts == null:
		return _fail("Failed to load bunker_mv_tileset.tres")
	if ts.get_custom_data_layer_by_name("surface_type") < 0:
		return _fail("bunker_mv_tileset.tres missing custom data layer 'surface_type'")

	var trim_count: int = 0
	for rname in ALL_30_ROOMS:
		_reset_gs(gs)
		var rpath: String = "res://scenes/rooms/ch01/%s.tscn" % rname
		var rm: Node = (load(rpath) as PackedScene).instantiate()
		root.add_child(rm)

		var trim: TileMapLayer = rm.get_node_or_null("MVTrimLayer") as TileMapLayer
		if trim != null:
			if trim.texture_filter != CanvasItem.TEXTURE_FILTER_NEAREST:
				rm.free()
				return _fail("MVTrimLayer non-nearest in " + rname)
			if trim.z_index != -1:
				rm.free()
				return _fail("MVTrimLayer z_index != -1 in " + rname)
			var cells: Array[Vector2i] = trim.get_used_cells()
			if cells.is_empty():
				rm.free()
				return _fail("MVTrimLayer has 0 used cells in " + rname)
			var td: TileData = trim.get_cell_tile_data(cells[0])
			if td == null or String(td.get_custom_data("surface_type")).is_empty():
				rm.free()
				return _fail("MVTrimLayer tile missing surface_type custom data in " + rname)
			trim_count += 1
		elif rname in REQUIRED_TRIM_ROOMS:
			rm.free()
			return _fail("Missing MVTrimLayer in required room " + rname)

		if PRESERVED_SECRETS.has(rname):
			var sname: String = String(PRESERVED_SECRETS[rname])
			if rm.get_node_or_null(sname) == null:
				rm.free()
				return _fail("Preserved secret missing: %s/%s" % [rname, sname])

		if rname in NO_FLORA_ROOMS:
			if _has_flora_prop(rm):
				rm.free()
				return _fail("Forbidden flora prop found in clinical/relic room " + rname)

		if rname == "P2":
			var roach_zone := Rect2(1900.0, 540.0, 480.0, 180.0)
			for ch in rm.get_children():
				var ch_scr: Script = ch.get_script() as Script
				if ch_scr == null:
					continue
				var gnm: StringName = ch_scr.get_global_name()
				if gnm in [&"RoachCrawlVent", &"MoleBurrowSeam", &"BatSonarCeiling", &"CrumbleBridge"]:
					var np: Vector2 = (ch as Node2D).position
					if roach_zone.has_point(np):
						var bad_mv: String = String(ch.name)
						rm.free()
						return _fail("P2 MV node placed inside Roach1 climb zone: " + bad_mv)
			var solids: Node = rm.get_node_or_null("Solids")
			if solids != null:
				for ch in solids.get_children():
					if ch is CollisionShape2D and (ch as CollisionShape2D).shape is RectangleShape2D:
						if String(ch.name) == "Shape3":
							continue # Canonical raised ledge that Roach1 climbs in verify_phase_b_underground.gd
						var cs: CollisionShape2D = ch as CollisionShape2D
						var sz: Vector2 = (cs.shape as RectangleShape2D).size
						var rect := Rect2(cs.position - sz * 0.5, sz)
						if rect.intersects(roach_zone):
							var bad_name: String = String(cs.name)
							rm.free()
							return _fail("P2 solid intersects Roach1 climb zone: " + bad_name)

		rm.free()

	if trim_count < 8:
		return _fail("Expected >= 8 rooms with MVTrimLayer, got %d" % trim_count)
	_trim_room_count = trim_count
	return true


func _check_level_design_graph_and_pacing(gs: Node) -> bool:
	var adj: Dictionary = {}
	var flag_providers: Dictionary = {}
	var enemy_counts: Dictionary = {}
	var spawns_by_room: Dictionary = {}
	var boss_in_r12: bool = false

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
		spawns_by_room[rname] = sp_set

		var doors: Array[Dictionary] = []
		var provides: Array[StringName] = []
		for ch in rm.get_children():
			var scr: Script = ch.get_script() as Script
			if scr == null:
				continue
			var gname: StringName = scr.get_global_name()
			if gname == &"DoorTrigger":
				var ts: String = String(ch.get(&"target_scene"))
				if not ts.is_empty():
					var dst: String = ts.get_file().get_basename()
					doors.append({
						"to": dst,
						"spawn": String(ch.get(&"target_spawn")),
						"flag": StringName(ch.get(&"locked_flag")),
					})
			elif gname == &"GearSwitch":
				var uf: StringName = StringName(ch.get(&"unlock_flag"))
				var sf: StringName = StringName(ch.get(&"switch_flag"))
				if not uf.is_empty():
					if not provides.has(uf):
						provides.append(uf)
				elif not sf.is_empty():
					if not provides.has(sf):
						provides.append(sf)

		# Boss death flag providers verified from enemy scripts
		if rname == "P10":
			provides.append(&"p10_miniboss_dead")
			provides.append(&"seal_prison")
		elif rname == "R16":
			provides.append(&"seal_cistern")
		elif rname == "R15":
			provides.append(&"seal_burrow")
		elif rname == "R12":
			provides.append(&"r12_boss_dead")
			if _count_node_matching(rm, &"HollowShoebillBoss") > 0:
				boss_in_r12 = true

		adj[rname] = doors
		flag_providers[rname] = provides
		enemy_counts[rname] = _count_enemies(rm)
		rm.free()

	# Verify door targets & spawns exist
	for src in ALL_30_ROOMS:
		for d in (adj[src] as Array):
			var dst: String = String(d["to"])
			var sp: String = String(d["spawn"])
			if not spawns_by_room.has(dst):
				return _fail("Door target missing: %s -> %s" % [src, dst])
			if not (spawns_by_room[dst] as Dictionary).has(sp):
				return _fail("Door spawn missing: %s -> %s#%s" % [src, dst, sp])

	# Fixpoint key/flag-aware reachability simulation from R1
	var unlocked_flags: Dictionary = {}
	var reached: Dictionary = {"R1": true}
	var changed: bool = true
	while changed:
		changed = false
		for rname in reached.keys():
			for pf in (flag_providers.get(rname, []) as Array):
				var fsn: StringName = pf as StringName
				if not unlocked_flags.has(fsn):
					unlocked_flags[fsn] = true
					changed = true
			for d in (adj.get(rname, []) as Array):
				var req: StringName = d["flag"] as StringName
				if not req.is_empty() and not unlocked_flags.has(req):
					continue
				var dst: String = String(d["to"])
				if not reached.has(dst):
					reached[dst] = true
					changed = true

	if not reached.has("P13"):
		return _fail("goal_reachable() failed: R1 cannot reach P13 under key/flag simulation")
	if reached.size() != 30:
		return _fail("Flag-aware BFS reached only %d/30 rooms" % reached.size())

	# Return-to-checkpoint (P3 or P5) reachability from EVERY room (zero softlocks!)
	for start_room in ALL_30_ROOMS:
		var seen: Dictionary = {start_room: true}
		var q: Array[String] = [start_room]
		var found_ckpt: bool = (start_room == "P3" or start_room == "P5")
		while not q.is_empty() and not found_ckpt:
			var cur: String = q.pop_front()
			for d in (adj.get(cur, []) as Array):
				var req: StringName = d["flag"] as StringName
				if not req.is_empty() and not unlocked_flags.has(req):
					continue
				var nxt: String = String(d["to"])
				if nxt == "P3" or nxt == "P5":
					found_ckpt = true
					break
				if not seen.has(nxt):
					seen[nxt] = true
					q.append(nxt)
		if not found_ckpt:
			return _fail("Softlock detected: cannot return to P3 or P5 from " + start_room)

	# Pacing checks: safe start (R1), rising threat, breathers (P24/P27), finale (R12), quiet epilogue (P13)
	for zr in ZERO_ENEMY_ROOMS:
		if int(enemy_counts.get(zr, -1)) != 0:
			return _fail("Expected 0 enemies in safe/breather/epilogue room %s, got %d" % [zr, int(enemy_counts.get(zr, -1))])
	for threat in ["P2", "P5", "P11", "P14", "P16", "P18", "P19", "P22", "P25", "P26"]:
		if int(enemy_counts.get(threat, 0)) < 1:
			return _fail("Expected rising threat (>=1 enemy) in " + threat)
	if not boss_in_r12:
		return _fail("Finale room R12 missing HollowShoebillBoss")
	return true


func _check_camera_systems(gs: Node) -> bool:
	var res30: Dictionary = _simulate_look_ahead(gs, 1.0 / 30.0)
	var res144: Dictionary = _simulate_look_ahead(gs, 1.0 / 144.0)
	var pos30: Vector2 = res30["look"] as Vector2
	var pos144: Vector2 = res144["look"] as Vector2
	var diff: float = pos30.distance_to(pos144)
	if diff >= 0.6:
		return _fail("Camera look-ahead parity failed (1/30 vs 1/144 diff=%.3f px >= 0.6)" % diff)
	if pos30.x < 10.0:
		return _fail("Camera look-ahead did not move positively while running right: " + str(pos30))

	# Additive shake composition: look-ahead writes Camera2D.position; trauma writes Camera2D.offset independently
	var holder := Node2D.new()
	root.add_child(holder)
	var p: PlayerFSM = PLAYER_SCENE.instantiate() as PlayerFSM
	p.position = Vector2(200.0, 400.0)
	p.velocity = Vector2(340.0, 0.0)
	p.facing_direction = 1.0
	p.set(&"sanity_drain_paused", true)
	holder.add_child(p)
	var lc: Node2D = LEVEL_CTRL_SCRIPT.new() as Node2D
	lc.set(&"player", p)
	holder.add_child(lc)

	var cam: Camera2D = p.get_node("Camera2D") as Camera2D
	lc.call(&"step_camera_look_ahead", 0.25)
	var base_pos := Vector2(0.0, -80.0)
	var pos_after_look: Vector2 = cam.position
	if pos_after_look.distance_to(base_pos) < 10.0:
		holder.free()
		return _fail("Camera2D.position was not updated by look-ahead: " + str(pos_after_look))
	var offset_before_shake: Vector2 = cam.offset
	lc.call(&"add_trauma", 0.85, Vector2(1.0, 0.5))
	lc.call(&"_update_camera_shake", 0.016)
	var pos_after_shake: Vector2 = cam.position
	var offset_after_shake: Vector2 = cam.offset
	holder.free()
	if offset_after_shake.length() <= offset_before_shake.length() + 0.5:
		return _fail("Camera2D.offset was not updated by active trauma: " + str(offset_after_shake))
	if pos_after_shake != pos_after_look:
		return _fail("Camera2D.position mutated by trauma shake: %s -> %s" % [str(pos_after_look), str(pos_after_shake)])
	return true


func _simulate_look_ahead(gs: Node, dt: float) -> Dictionary:
	_reset_gs(gs)
	var holder := Node2D.new()
	root.add_child(holder)
	var p: PlayerFSM = PLAYER_SCENE.instantiate() as PlayerFSM
	p.position = Vector2(200.0, 400.0)
	p.velocity = Vector2(340.0, 0.0)
	p.facing_direction = 1.0
	p.set(&"sanity_drain_paused", true)
	holder.add_child(p)
	var lc: Node2D = LEVEL_CTRL_SCRIPT.new() as Node2D
	lc.set(&"player", p)
	holder.add_child(lc)
	lc.call(&"reset_camera_look_ahead")
	var t: float = 0.0
	while t + 0.00001 < 0.25:
		var step: float = minf(dt, 0.25 - t)
		lc.call(&"step_camera_look_ahead", step)
		t += step
	var out: Vector2 = lc.call(&"get_camera_look_ahead") as Vector2
	holder.free()
	return {"look": out}


func _check_mv_mechanics(gs: Node) -> bool:
	# A. MoleBurrowSeam: rejects normal player, breaches on Mole, persists flag
	_reset_gs(gs)
	var a := Node2D.new()
	root.add_child(a)
	var p: PlayerFSM = _spawn_test_player(a, Vector2(200.0, 400.0))
	var seam: StaticBody2D = MOLE_SEAM_SCRIPT.new() as StaticBody2D
	seam.set(&"persistent_flag", &"test_f_mole_seam")
	seam.position = Vector2(200.0, 420.0)
	a.add_child(seam)
	if bool(seam.call(&"try_breach_by_player", p)) or bool(seam.call(&"is_breached")):
		a.free()
		return _fail("MoleBurrowSeam breached by normal player")
	_force_form(gs, p, &"mole")
	if not bool(seam.call(&"try_breach_by_player", p)) or not bool(seam.call(&"is_breached")):
		a.free()
		return _fail("MoleBurrowSeam did not breach on Mole form")
	if not bool(gs.call(&"has_flag", &"test_f_mole_seam")):
		a.free()
		return _fail("MoleBurrowSeam did not persist flag")
	var seam_col: CollisionShape2D = seam.get_node("CollisionShape2D") as CollisionShape2D
	if not seam_col.disabled:
		a.free()
		return _fail("MoleBurrowSeam collider stayed enabled after breach")
	# Persistence check on fresh instance
	var seam2: StaticBody2D = MOLE_SEAM_SCRIPT.new() as StaticBody2D
	seam2.set(&"persistent_flag", &"test_f_mole_seam")
	a.add_child(seam2)
	if not bool(seam2.call(&"is_breached")):
		a.free()
		return _fail("MoleBurrowSeam did not reload breached from GameState flag")
	a.free()

	# B. BatSonarCeiling: rejects non-sonar, opens on Bat sonar + ticks, persists flag
	_reset_gs(gs)
	a = Node2D.new()
	root.add_child(a)
	p = _spawn_test_player(a, Vector2(200.0, 220.0))
	p.name = &"Player"
	var ceil_slab: StaticBody2D = BAT_CEIL_SCRIPT.new() as StaticBody2D
	ceil_slab.set(&"persistent_flag", &"test_f_bat_ceil")
	ceil_slab.position = Vector2(200.0, 140.0)
	a.add_child(ceil_slab)
	_force_form(gs, p, &"bat")
	for _i in range(12):
		ceil_slab.call(&"_physics_process", 0.02)
	if not bool(ceil_slab.call(&"is_phased_open")) or not bool(gs.call(&"has_flag", &"test_f_bat_ceil")):
		a.free()
		return _fail("BatSonarCeiling did not phase open under Bat sonar")
	var c_col: CollisionShape2D = ceil_slab.get_node("CollisionShape2D") as CollisionShape2D
	if not c_col.disabled:
		a.free()
		return _fail("BatSonarCeiling collider stayed enabled after sonar open")
	a.free()

	# C. RatScentNest + required_flag HiddenCache
	_reset_gs(gs)
	a = Node2D.new()
	root.add_child(a)
	p = _spawn_test_player(a, Vector2(200.0, 400.0))
	var nest: Area2D = RAT_NEST_SCRIPT.new() as Area2D
	nest.set(&"unlock_flag", &"test_f_rat_cache")
	nest.position = Vector2(200.0, 400.0)
	a.add_child(nest)
	var gated_cache: Area2D = CACHE_SCRIPT.new() as Area2D
	gated_cache.set(&"cache_id", "test_f_gated_cache")
	gated_cache.set(&"required_flag", &"test_f_rat_cache")
	gated_cache.set(&"sanity_reward", 35.0)
	gated_cache.set(&"pebble_reward", 4)
	gated_cache.set(&"heart_reward", 1)
	gated_cache.position = Vector2(520.0, 400.0)
	a.add_child(gated_cache)
	if gated_cache.visible or gated_cache.monitoring:
		a.free()
		return _fail("Gated HiddenCache should start hidden & non-monitoring")
	if bool(nest.call(&"discover_now", p)):
		a.free()
		return _fail("RatScentNest discovered by non-Rat player")
	_force_form(gs, p, &"rat")
	nest.call(&"_on_body_entered", p)
	nest.call(&"_physics_process", 0.016)
	if not bool(nest.call(&"is_discovered")) or not gated_cache.visible or not gated_cache.monitoring:
		a.free()
		return _fail("RatScentNest did not unlock/reveal gated HiddenCache")
	# Collect cache & verify rewards + reload persistence
	p.set_sanity(40.0)
	p.set_hearts(2)
	gs.set(&"pebbles", 1)
	if not bool(gated_cache.call(&"collect_now", p)):
		a.free()
		return _fail("HiddenCache.collect_now returned false")
	if absf(p.sanity - 75.0) > 0.1 or p.get_hearts() != 3 or int(gs.get(&"pebbles")) != 5:
		a.free()
		return _fail("HiddenCache rewards mismatch sanity=%.1f hearts=%d pebbles=%d" % [p.sanity, p.get_hearts(), int(gs.get(&"pebbles"))])
	var cache2: Area2D = CACHE_SCRIPT.new() as Area2D
	cache2.set(&"cache_id", "test_f_gated_cache")
	a.add_child(cache2)
	if not bool(cache2.call(&"is_collected")):
		a.free()
		return _fail("HiddenCache did not persist collected state")
	a.free()

	# D. VerticalUpdraft: lifts normal player & supercharges Bat form
	_reset_gs(gs)
	a = Node2D.new()
	root.add_child(a)
	p = _spawn_test_player(a, Vector2(200.0, 400.0))
	p.velocity = Vector2.ZERO
	var updraft: Area2D = UPDRAFT_SCRIPT.new() as Area2D
	updraft.position = Vector2(200.0, 440.0)
	a.add_child(updraft)
	updraft.call(&"_on_body_entered", p)
	updraft.call(&"_physics_process", 0.10)
	var vy_norm: float = p.velocity.y
	if vy_norm >= -100.0:
		a.free()
		return _fail("VerticalUpdraft failed to lift normal player: vy=%.1f" % vy_norm)
	var d_norm: float = float(updraft.call(&"get_lift_velocity_delta", 0.10, false))
	var d_bat: float = float(updraft.call(&"get_lift_velocity_delta", 0.10, true))
	if d_bat <= d_norm * 1.1:
		a.free()
		return _fail("VerticalUpdraft did not supercharge Bat form lift")
	a.free()

	# E. CrumbleBridge: intact -> shaking -> collapsed -> respawned intact
	_reset_gs(gs)
	a = Node2D.new()
	root.add_child(a)
	var bridge: StaticBody2D = CRUMBLE_SCRIPT.new() as StaticBody2D
	bridge.set(&"collapse_delay", 0.25)
	bridge.set(&"respawn_delay", 0.50)
	a.add_child(bridge)
	var b_col: CollisionShape2D = bridge.get_node("CollisionShape2D") as CollisionShape2D
	bridge.call(&"step_collapse_trigger")
	if int(bridge.call(&"get_bridge_state")) != 1:
		a.free()
		return _fail("CrumbleBridge did not enter SHAKING")
	bridge.call(&"_physics_process", 0.30)
	if not bool(bridge.call(&"is_collapsed")) or not b_col.disabled:
		a.free()
		return _fail("CrumbleBridge did not collapse & disable collider")
	bridge.call(&"_physics_process", 0.55)
	if bool(bridge.call(&"is_collapsed")) or b_col.disabled:
		a.free()
		return _fail("CrumbleBridge did not respawn intact & re-enable collider")
	a.free()

	# F. All 4 BiomeHazard kinds
	if not _check_biome_hazard(gs, 0, Vector2(-260.0, 0.0)):
		return false
	if not _check_biome_hazard(gs, 1, Vector2.ZERO):
		return false
	if not _check_biome_hazard(gs, 2, Vector2.ZERO):
		return false
	if not _check_biome_hazard(gs, 3, Vector2.ZERO):
		return false
	return true


func _check_biome_hazard(gs: Node, kind: int, push_vec: Vector2) -> bool:
	_reset_gs(gs)
	var a := TraumaHost.new()
	root.add_child(a)
	var p: PlayerFSM = _spawn_test_player(a, Vector2(200.0, 400.0))
	p.set_sanity(80.0)
	p.velocity = Vector2.ZERO
	var h: Area2D = HAZARD_SCRIPT.new() as Area2D
	h.set(&"hazard_kind", kind)
	h.set(&"cycle_period", 3.0)
	h.set(&"active_window", 1.0)
	h.set(&"telegraph_window", 0.5)
	h.set(&"phase_offset", 0.0)
	h.set(&"push_vector", push_vec)
	h.set(&"light_drain_rate", 20.0)
	a.add_child(h)
	h.call(&"_on_body_entered", p)
	# Inactive window (t=0.1)
	h.call(&"force_phase_time", 0.1)
	h.call(&"_physics_process", 0.05)
	if p.sanity < 79.9 or p.is_snared() or absf(p.velocity.x) > 0.1 or a.trauma_calls > 0:
		a.free()
		return _fail("BiomeHazard kind=%d fired during inactive window" % kind)
	# Active window (t=2.5)
	h.call(&"force_phase_time", 2.5)
	h.call(&"_physics_process", 0.10)
	var ok: bool = false
	match kind:
		0:
			ok = (p.velocity.x < -40.0)
		1:
			ok = (p.is_snared() and float(p.get(&"_poison_timer")) > 0.0)
		2:
			ok = (p.sanity < 79.0 and p.is_snared())
		3:
			ok = (p.sanity < 79.0 and a.trauma_calls > 0)
	var vx_out: float = p.velocity.x
	var san_out: float = p.sanity
	var snare_out: bool = p.is_snared()
	var trauma_out: int = a.trauma_calls
	a.free()
	if not ok:
		return _fail("BiomeHazard kind=%d failed active effect (vx=%.1f san=%.1f snare=%s trauma=%d)" % [kind, vx_out, san_out, str(snare_out), trauma_out])
	return true


func _setup_jump_arena() -> void:
	_arena = Node2D.new()
	root.add_child(_arena)
	_floor = StaticBody2D.new()
	var cs := CollisionShape2D.new()
	cs.shape = WorldBoundaryShape2D.new()
	_floor.add_child(cs)
	_arena.add_child(_floor)
	_player = _spawn_test_player(_arena, Vector2(0.0, -4.0))


func _setup_coyote_arena() -> void:
	_arena = Node2D.new()
	root.add_child(_arena)
	_floor = StaticBody2D.new()
	var cs := CollisionShape2D.new()
	var rect := RectangleShape2D.new()
	rect.size = Vector2(400.0, 40.0)
	cs.shape = rect
	cs.position = Vector2(200.0, 420.0)
	_floor.add_child(cs)
	_arena.add_child(_floor)
	_player = _spawn_test_player(_arena, Vector2(200.0, 399.0))


func _setup_corner_arena(player_x: float) -> void:
	_arena = Node2D.new()
	root.add_child(_arena)
	var ceil_body := StaticBody2D.new()
	ceil_body.name = &"CeilingSlab"
	var cs := CollisionShape2D.new()
	var rect := RectangleShape2D.new()
	rect.size = Vector2(200.0, 40.0)
	cs.shape = rect
	cs.position = Vector2(100.0, 180.0) # bottom=200, right=200
	ceil_body.add_child(cs)
	_arena.add_child(ceil_body)
	_player = _spawn_test_player(_arena, Vector2(player_x, 278.0))


func _setup_roach_vent_arena(as_roach: bool) -> void:
	var gs: Node = root.get_node_or_null("GameState")
	if gs != null:
		_reset_gs(gs)
	_arena = Node2D.new()
	root.add_child(_arena)
	_floor = StaticBody2D.new()
	var cs := CollisionShape2D.new()
	var rect := RectangleShape2D.new()
	rect.size = Vector2(1000.0, 80.0)
	cs.shape = rect
	cs.position = Vector2(400.0, 540.0) # top=500
	_floor.add_child(cs)
	_arena.add_child(_floor)
	var vent: Node2D = ROACH_VENT_SCRIPT.new() as Node2D
	vent.position = Vector2(400.0, 444.0) # bottom=500, x=[310..490]
	vent.set(&"vent_width", 180.0)
	vent.set(&"vent_height", 112.0)
	vent.set(&"crawl_clearance", 42.0)
	vent.set(&"open_left", true)
	vent.set(&"open_right", false)
	_arena.add_child(vent)
	_player = _spawn_test_player(_arena, Vector2(250.0, 499.0))
	if as_roach and gs != null:
		_force_form(gs, _player, &"roach")


func _spawn_test_player(parent_node: Node, pos: Vector2) -> PlayerFSM:
	var p: PlayerFSM = PLAYER_SCENE.instantiate() as PlayerFSM
	p.name = &"Player"
	p.position = pos
	p.set(&"sanity_drain_paused", true)
	parent_node.add_child(p)
	return p


func _force_form(gs: Node, p: PlayerFSM, form: StringName) -> void:
	gs.set(&"last_consumed_form", form)
	p.set_sanity(100.0)
	var sc: Node = p.get_shapeshift_controller()
	if sc != null:
		sc.set(&"transform_cooldown_remaining", 0.0)
		sc.call(&"try_toggle_shapeshift")


func _teardown_arena() -> void:
	Input.action_release(&"move_left")
	Input.action_release(&"move_right")
	Input.action_release(&"jump")
	if _arena != null:
		_arena.free()
		_arena = null
	_floor = null
	_player = null


func _has_flora_prop(node: Node) -> bool:
	var scr: Script = node.get_script() as Script
	if scr != null:
		var gname: StringName = scr.get_global_name()
		if gname == &"HandDrawnProp":
			var tag: StringName = StringName(node.get(&"biome_tag"))
			if tag == &"flora":
				return true
		elif gname == &"RotProp":
			var k: int = int(node.get(&"kind"))
			if k == 0 or k == 1 or k == 2:
				return true
	for ch in node.get_children():
		if _has_flora_prop(ch):
			return true
	return false


func _count_node_matching(node: Node, target: StringName) -> int:
	var total: int = 0
	var scr: Script = node.get_script() as Script
	if scr != null and scr.get_global_name() == target:
		total += 1
	for ch in node.get_children():
		total += _count_node_matching(ch, target)
	return total


func _count_enemies(node: Node) -> int:
	var total: int = 0
	if node is CharacterBody2D and not (node is PlayerFSM):
		var nm: String = String(node.name)
		if nm != "Player":
			total += 1
	for ch in node.get_children():
		total += _count_enemies(ch)
	return total


func _reset_gs(gs: Node) -> void:
	gs.call(&"reset_run")
	gs.set(&"_fade_phase", 0)
	gs.set(&"_fade_timer", 0.0)
	gs.set(&"_pending_scene", "")
	gs.call(&"_set_fade_alpha", 0.0)


func _fail(msg: String) -> bool:
	printerr("FAIL: ", msg)
	_failed = true
	return false
