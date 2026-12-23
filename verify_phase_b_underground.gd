extends SceneTree
## Phase B verification suite: 7 non-human underground enemy sprite sheets,
## TEXTURE_FILTER_NEAREST, every enemy's mechanics across real physics ticks,
## corpse consumption hooks, and partner's canonical underground room layout.
## Strictly typed GDScript 2.0, zero coroutines.

const SHEETS: Array[String] = [
	"res://assets/art/ch01/enemies/roach_sheet.png",
	"res://assets/art/ch01/enemies/mole_sheet.png",
	"res://assets/art/ch01/enemies/bat_sheet.png",
	"res://assets/art/ch01/enemies/guard_carapace_sheet.png",
	"res://assets/art/ch01/enemies/scientist_husk_sheet.png",
	"res://assets/art/ch01/enemies/regular_rat_sheet.png",
	"res://assets/art/ch01/enemies/apex_rat_sheet.png",
]

const ENEMY_SCENES: Array[String] = [
	"res://scenes/enemies/roach.tscn",
	"res://scenes/enemies/mole.tscn",
	"res://scenes/enemies/bat.tscn",
	"res://scenes/enemies/guard_enemy.tscn",
	"res://scenes/enemies/scientist_enemy.tscn",
	"res://scenes/enemies/regular_rat.tscn",
	"res://scenes/enemies/cannibal_apex_rat.tscn",
]

var _phase: int = 0
var _ticks: int = 0
var _arena: Node2D = null
var _player: CharacterBody2D = null
var _roach: CharacterBody2D = null
var _bat: CharacterBody2D = null
var _bat_pebble: Area2D = null
var _roach_climbed: bool = false
var _roach_wall_airborne_ticks: int = 0
var _p2_room: Node = null
var _p2_roach: CharacterBody2D = null
var _p2_ticks: int = 0
var _p2_saw_wall: bool = false
var _p2_reached_top: bool = false
var _p2_airborne_ticks: int = 0
var _bat_bounced: bool = false
var _bat_hp_before_pebble: float = 0.0
var _failed: bool = false


func _initialize() -> void:
	# 1. Sprite sheets + nearest filter check across all 7 scenes
	for p in SHEETS:
		if load(p) as Texture2D == null:
			_fail("Missing sprite sheet: " + p)
			return
	for sp in ENEMY_SCENES:
		var inst: Node = (load(sp) as PackedScene).instantiate()
		var spr: Sprite2D = inst.get_node_or_null("Sprite2D") as Sprite2D
		if spr == null or spr.texture_filter != CanvasItem.TEXTURE_FILTER_NEAREST:
			_fail("Non-nearest Sprite2D in " + sp)
			inst.free()
			return
		inst.free()

	# Build closed physics arena for real-tick Roach climb + Bat bounce/pebble test
	_arena = Node2D.new()
	root.add_child(_arena)
	var solids := StaticBody2D.new()
	_add_rect_solid(solids, Vector2(600.0, 620.0), Vector2(1200.0, 80.0))  # floor top=580
	_add_rect_solid(solids, Vector2(600.0, 120.0), Vector2(1200.0, 80.0))  # ceiling bot=160
	_add_rect_solid(solids, Vector2(40.0, 370.0), Vector2(80.0, 500.0))    # left wall right=80
	_add_rect_solid(solids, Vector2(760.0, 370.0), Vector2(80.0, 500.0))   # right wall left=720
	_arena.add_child(solids)

	_player = (load("res://scenes/player.tscn") as PackedScene).instantiate() as CharacterBody2D
	_player.name = &"Player"
	_player.position = Vector2(240.0, 579.0)
	_player.set(&"sanity_drain_paused", true)
	_arena.add_child(_player)

	_roach = (load("res://scenes/enemies/roach.tscn") as PackedScene).instantiate() as CharacterBody2D
	_roach.position = Vector2(640.0, 578.0)
	_roach.set(&"initial_crawl_sign", 1.0)
	_arena.add_child(_roach)

	_bat = (load("res://scenes/enemies/bat.tscn") as PackedScene).instantiate() as CharacterBody2D
	_bat.position = Vector2(640.0, 220.0)
	_bat.set(&"min_y", 190.0)
	_bat.set(&"max_y", 300.0)
	_bat.set(&"rng_seed", 42)
	_arena.add_child(_bat)
	_bat_hp_before_pebble = float(_bat.get(&"health"))


func _physics_process(_delta: float) -> bool:
	if _failed:
		quit(1)
		return true

	if _phase == 0:
		if _ticks == 0:
			var gs0: Node = root.get_node_or_null("GameState")
			if gs0 != null:
				_reset_gs(gs0)
		_ticks += 1
		if _roach != null and _roach.call(&"get_surface_normal") != Vector2.UP:
			_roach_climbed = true
		if _roach != null and int(_roach.get(&"current_state")) == 1:
			_roach_wall_airborne_ticks += 1
		if _bat != null and int(_bat.call(&"get_bounce_count")) >= 1:
			_bat_bounced = true
		if _ticks == 10:
			var peb_scr: GDScript = load("res://scripts/player/pebble_projectile.gd") as GDScript
			_bat_pebble = peb_scr.new() as Area2D
			_bat_pebble.set(&"source_player", _player)
			_bat_pebble.position = _bat.position
			_arena.add_child(_bat_pebble)
			_bat_pebble.call(&"_handle_body_hit", _bat)
			if is_instance_valid(_bat_pebble):
				_bat_pebble.free()
			_bat_pebble = null
		if _ticks >= 240 or (_roach_climbed and _bat_bounced and _ticks >= 40):
			_p2_room = (load("res://scenes/rooms/ch01/P2.tscn") as PackedScene).instantiate()
			root.add_child(_p2_room)
			var p2_pl: Node = _p2_room.get_node_or_null("Player")
			if p2_pl != null:
				p2_pl.set(&"sanity_drain_paused", true)
				(p2_pl as Node2D).global_position = Vector2(420.0, 719.0)
			_p2_roach = _p2_room.get_node_or_null("Roach1") as CharacterBody2D
			if _p2_roach != null:
				_p2_roach.global_position = Vector2(2150.0, 719.0)
				_p2_roach.reset_physics_interpolation()
			_phase = 1
		return false

	if _phase == 1:
		_p2_ticks += 1
		if _p2_roach != null:
			var st: int = int(_p2_roach.get(&"current_state"))
			var n: Vector2 = _p2_roach.call(&"get_surface_normal") as Vector2
			if st == 1:
				_p2_airborne_ticks += 1
			if n == Vector2.LEFT:
				_p2_saw_wall = true
			if _p2_roach.global_position.x >= 2255.0 and _p2_roach.global_position.y <= 604.0 and n == Vector2.UP:
				_p2_reached_top = true
		if _p2_ticks >= 210 or (_p2_saw_wall and _p2_reached_top):
			var p2_spr: Sprite2D = _p2_roach.get_node_or_null("Sprite2D") as Sprite2D if _p2_roach != null else null
			var p2_flip_ok: bool = p2_spr != null and not p2_spr.flip_h
			if _p2_room != null:
				root.remove_child(_p2_room)
				_p2_room.free()
				_p2_room = null
				_p2_roach = null
			if not _p2_saw_wall or not _p2_reached_top or _p2_airborne_ticks > 0 or not p2_flip_ok:
				_fail("P2 Roach1 wall-climb regression: wall=%s top=%s air=%d head_first=%s" % [str(_p2_saw_wall), str(_p2_reached_top), _p2_airborne_ticks, str(p2_flip_ok)])
				quit(1)
				return true
			_phase = 2
		return false

	if _phase == 2:
		_phase = 3
		var ok: bool = _run_sync_checks()
		quit(0 if ok else 1)
		return true
	return false


func _run_sync_checks() -> bool:
	var gs: Node = root.get_node_or_null("GameState")
	if gs == null:
		return _fail("GameState missing")

	# Validate Phase 0 physics results
	if not _roach_climbed or _roach_wall_airborne_ticks > 0:
		return _fail("RoachEnemy did not climb wall/ceiling smoothly (climbed=%s air=%d)" % [str(_roach_climbed), _roach_wall_airborne_ticks])
	if not _bat_bounced:
		return _fail("BatEnemy did not bounce off arena wall/bounds")
	var bat_col: CollisionShape2D = _bat.get_node("CollisionShape2D") as CollisionShape2D
	var bat_sz: Vector2 = (bat_col.shape as RectangleShape2D).size
	if bat_sz.x > 44.0 or bat_sz.y > 44.0:
		return _fail("BatEnemy collider too large: " + str(bat_sz))
	if float(_bat.get(&"health")) >= _bat_hp_before_pebble:
		return _fail("BatEnemy was not damaged by airborne PebbleProjectile")

	# Roach kill + Light reward (10) + corpse consume
	_reset_gs(gs)
	gs.set(&"sanity", 50.0)
	_player.call(&"set_sanity", 50.0)
	_roach.call(&"take_damage", 40.0)
	if absf(float(gs.get(&"sanity")) - 60.0) > 0.05:
		return _fail("Roach kill reward mismatch got=" + str(gs.get(&"sanity")))
	if not bool(_roach.call(&"is_corpse")) or StringName(_roach.call(&"consume_corpse")) != &"roach":
		return _fail("Roach corpse/consume contract failed")

	# Bat kill + Light reward (12) + corpse
	gs.set(&"sanity", 50.0)
	_player.call(&"set_sanity", 50.0)
	_bat.call(&"take_damage", 50.0)
	if absf(float(gs.get(&"sanity")) - 62.0) > 0.05:
		return _fail("Bat kill reward mismatch got=" + str(gs.get(&"sanity")))
	if not bool(_bat.call(&"is_corpse")) or StringName(_bat.call(&"consume_corpse")) != &"bat":
		return _fail("Bat corpse/consume contract failed")

	_arena.free()
	_arena = null

	# 2. MoleEnemy: underground immunity, warning spot, emerge vulnerability, 15 Light reward, corpse
	if not _test_mole(gs):
		return false

	# 3. GuardEnemy: 110 HP, 25% KB resist, baton 1 Heart + KB + 1.2s stun, parryable, delta stun decel, 20 Light
	if not _test_guard(gs):
		return false

	# 4. ScientistEnemy: 100 HP, ZERO Heart dmg & ZERO knockback poison hit, 20 Light
	if not _test_scientist(gs):
		return false

	# 5. RegularRat + CannibalApexRat: exact feeding stack table (0..4) + knockback prey release
	if not _test_rats(gs):
		return false

	# 6. Partner's underground room layout audit
	if not _test_room_layouts(gs):
		return false

	print("VERIFY_PHASE_B_OK: sheets=7 nearest=true roach_crawl=true mole_burrow=true bat_bounce_pebble=true guard_kb_parry=true scientist_poison_nokb=true apex_rat_stacks=0..4 rooms_verified=true")
	return true


func _test_mole(gs: Node) -> bool:
	_reset_gs(gs)
	var a := Node2D.new()
	root.add_child(a)
	var p: CharacterBody2D = (load("res://scenes/player.tscn") as PackedScene).instantiate() as CharacterBody2D
	p.name = &"Player"
	p.position = Vector2(520.0, 500.0)
	p.set(&"sanity_drain_paused", true)
	a.add_child(p)
	var m: CharacterBody2D = (load("res://scenes/enemies/mole.tscn") as PackedScene).instantiate() as CharacterBody2D
	m.position = Vector2(600.0, 500.0)
	a.add_child(m)
	if not bool(m.call(&"is_underground")):
		a.free()
		return _fail("MoleEnemy did not start underground")
	m.call(&"take_damage", 40.0)
	if absf(float(m.get(&"health")) - 65.0) > 0.01:
		a.free()
		return _fail("MoleEnemy took damage while underground")
	m.call(&"trigger_emerge_now")
	if not bool(m.call(&"is_warning_visible")):
		a.free()
		return _fail("MoleEnemy warning spot not visible before emergence")
	m.call(&"trigger_emerge_now")
	if bool(m.call(&"is_underground")):
		a.free()
		return _fail("MoleEnemy stayed underground after second trigger_emerge_now")
	gs.set(&"sanity", 50.0)
	p.call(&"set_sanity", 50.0)
	m.call(&"take_damage", 70.0)
	if absf(float(gs.get(&"sanity")) - 65.0) > 0.05 or StringName(m.call(&"consume_corpse")) != &"mole":
		a.free()
		return _fail("MoleEnemy reward/corpse mismatch")
	a.free()
	return true


func _test_guard(gs: Node) -> bool:
	_reset_gs(gs)
	var a := Node2D.new()
	root.add_child(a)
	var p: CharacterBody2D = (load("res://scenes/player.tscn") as PackedScene).instantiate() as CharacterBody2D
	p.name = &"Player"
	p.position = Vector2(440.0, 500.0)
	p.set(&"sanity_drain_paused", true)
	a.add_child(p)
	var g: CharacterBody2D = (load("res://scenes/enemies/guard_enemy.tscn") as PackedScene).instantiate() as CharacterBody2D
	g.position = Vector2(520.0, 500.0)
	a.add_child(g)
	if absf(float(g.get(&"max_health")) - 110.0) > 0.01:
		a.free()
		return _fail("GuardEnemy default HP != 110")
	g.call(&"apply_knockback", Vector2(400.0, 0.0))
	if absf(g.velocity.x - 300.0) > 1.0:
		a.free()
		return _fail("GuardEnemy 25% KB resist mismatch vx=" + str(g.velocity.x))

	# Parry baton strike -> Guard stunned, player unhurt
	p.set(&"is_parrying", true)
	g.call(&"transition_to", 3) # BATON_STRIKE
	if int(p.get(&"hearts")) != 5 or int(g.get(&"current_state")) != 5: # STUNNED
		a.free()
		return _fail("GuardEnemy parry did not stun Guard / protect player")
	var vx_before: float = g.velocity.x
	g.call(&"_physics_process", 0.1)
	if absf(g.velocity.x) >= absf(vx_before):
		a.free()
		return _fail("GuardEnemy stun did not decelerate with delta")

	# Unparried baton strike -> 1 Heart + 1.2s stun
	p.set(&"is_parrying", false)
	p.set(&"_hurt_invuln_timer", 0.0)
	g.set(&"_dead", false)
	g.set(&"current_state", 1)
	g.call(&"transition_to", 3)
	if int(p.get(&"hearts")) != 4 or not bool(p.call(&"is_stunned")):
		a.free()
		return _fail("GuardEnemy baton did not apply 1 Heart + stun")

	gs.set(&"sanity", 50.0)
	p.call(&"set_sanity", 50.0)
	g.call(&"take_damage", 120.0)
	if absf(float(gs.get(&"sanity")) - 70.0) > 0.05 or StringName(g.call(&"consume_corpse")) != &"guard":
		a.free()
		return _fail("GuardEnemy reward/corpse mismatch")
	a.free()
	return true


func _test_scientist(gs: Node) -> bool:
	_reset_gs(gs)
	var a := Node2D.new()
	root.add_child(a)
	var p: CharacterBody2D = (load("res://scenes/player.tscn") as PackedScene).instantiate() as CharacterBody2D
	p.name = &"Player"
	p.position = Vector2(450.0, 500.0)
	p.set(&"sanity_drain_paused", true)
	a.add_child(p)
	var s: CharacterBody2D = (load("res://scenes/enemies/scientist_enemy.tscn") as PackedScene).instantiate() as CharacterBody2D
	s.position = Vector2(510.0, 500.0)
	a.add_child(s)
	if absf(float(s.get(&"max_health")) - 100.0) > 0.01:
		a.free()
		return _fail("ScientistEnemy HP != 100")
	p.velocity = Vector2.ZERO
	p.call(&"set_sanity", 80.0)
	s.call(&"trigger_poison_attack_now")
	if int(p.get(&"hearts")) != 5:
		a.free()
		return _fail("ScientistEnemy poison hit dealt Heart damage!")
	if p.velocity.length() > 0.1:
		a.free()
		return _fail("ScientistEnemy poison hit applied knockback! vel=" + str(p.velocity))
	p.set(&"sanity_drain_paused", false)
	for _i in range(60):
		p.call(&"_update_sanity", 1.0 / 60.0)
	var got_san: float = float(p.get(&"sanity"))
	if got_san >= 76.0:
		a.free()
		return _fail("ScientistEnemy poison did not drain ~5 Light/s, got=" + str(got_san))
	# Ranged dart launch check
	p.position = Vector2(220.0, 500.0)
	s.call(&"trigger_poison_attack_now")
	if int(s.call(&"get_active_dart_count")) < 1:
		a.free()
		return _fail("ScientistEnemy did not spawn ranged poison dart")
	gs.set(&"sanity", 50.0)
	p.call(&"set_sanity", 50.0)
	s.call(&"take_damage", 110.0)
	if absf(float(gs.get(&"sanity")) - 70.0) > 0.05 or StringName(s.call(&"consume_corpse")) != &"scientist":
		a.free()
		return _fail("ScientistEnemy reward/corpse mismatch")
	a.free()
	return true


func _test_rats(gs: Node) -> bool:
	_reset_gs(gs)
	var a := Node2D.new()
	root.add_child(a)
	var p: CharacterBody2D = (load("res://scenes/player.tscn") as PackedScene).instantiate() as CharacterBody2D
	p.name = &"Player"
	p.position = Vector2(100.0, 500.0)
	p.set(&"sanity_drain_paused", true)
	a.add_child(p)
	var apex: CharacterBody2D = (load("res://scenes/enemies/cannibal_apex_rat.tscn") as PackedScene).instantiate() as CharacterBody2D
	apex.position = Vector2(400.0, 500.0)
	a.add_child(apex)

	# Stack 0 baseline
	if absf(float(apex.get(&"max_health")) - 85.0) > 0.01 or absf(float(apex.call(&"get_effective_speed")) - 115.0) > 0.01 or int(apex.call(&"get_bite_heart_damage")) != 1:
		a.free()
		return _fail("ApexRat stack 0 baseline mismatch")

	# Knockback during FEEDING releases prey without gaining stack
	var prey_rel: CharacterBody2D = (load("res://scenes/enemies/regular_rat.tscn") as PackedScene).instantiate() as CharacterBody2D
	prey_rel.position = Vector2(420.0, 500.0)
	a.add_child(prey_rel)
	apex.call(&"force_start_feeding", prey_rel)
	if not bool(apex.call(&"is_feeding")) or not bool(prey_rel.get(&"is_grabbed")):
		a.free()
		return _fail("ApexRat did not grab prey on force_start_feeding")
	apex.call(&"apply_knockback", Vector2(-240.0, 0.0))
	if bool(apex.call(&"is_feeding")) or bool(prey_rel.get(&"is_grabbed")) or int(apex.call(&"get_feeding_stacks")) != 0:
		a.free()
		return _fail("ApexRat knockback failed to release prey without gaining stack")
	prey_rel.free()

	# Feed through stacks 1..4 verifying exact Character Bible §3.2 table
	var expect_hp: Array[float] = [81.0, 77.0, 73.0, 69.0]
	var expect_spd: Array[float] = [130.0, 145.0, 160.0, 175.0]
	var expect_dmg: Array[int] = [1, 1, 2, 2]
	var expect_scl: Array[float] = [1.01, 1.02, 1.03, 1.04]
	for idx in range(4):
		var prey: CharacterBody2D = (load("res://scenes/enemies/regular_rat.tscn") as PackedScene).instantiate() as CharacterBody2D
		prey.position = apex.position
		a.add_child(prey)
		apex.call(&"force_start_feeding", prey)
		for _t in range(16):
			apex.call(&"_physics_process", 0.05)
		if int(apex.call(&"get_feeding_stacks")) != idx + 1:
			a.free()
			return _fail("ApexRat stack count mismatch at step " + str(idx + 1))
		if absf(float(apex.get(&"max_health")) - expect_hp[idx]) > 0.05:
			a.free()
			return _fail("ApexRat max_health mismatch got=" + str(apex.get(&"max_health")))
		if absf(float(apex.call(&"get_effective_speed")) - expect_spd[idx]) > 0.05:
			a.free()
			return _fail("ApexRat speed mismatch")
		if int(apex.call(&"get_bite_heart_damage")) != expect_dmg[idx]:
			a.free()
			return _fail("ApexRat bite damage mismatch at stack " + str(idx + 1))
		if absf(apex.scale.x - expect_scl[idx]) > 0.005:
			a.free()
			return _fail("ApexRat scale mismatch got=" + str(apex.scale.x))

	if absf(float(apex.call(&"get_light_reward")) - 22.0) > 0.01:
		a.free()
		return _fail("ApexRat 4-stack Light reward != 22")
	gs.set(&"sanity", 50.0)
	p.call(&"set_sanity", 50.0)
	apex.call(&"take_damage", 90.0)
	if absf(float(gs.get(&"sanity")) - 72.0) > 0.05 or StringName(apex.call(&"consume_corpse")) != &"rat":
		a.free()
		return _fail("ApexRat 4-stack kill reward/corpse mismatch")
	a.free()
	return true


func _test_room_layouts(gs: Node) -> bool:
	var checks: Array[Dictionary] = [
		{"room": "P2", "req": {&"RoachEnemy": 2, &"MoleEnemy": 1}, "ban": []},
		{"room": "P3", "req": {&"RestCheckpoint": 1}, "ban": []},
		{"room": "P5", "req": {&"RoachEnemy": 2, &"BatEnemy": 2}, "ban": []},
		{"room": "P10", "req": {&"GuardEnemy": 1, &"ScientistEnemy": 1, &"PebbleSupplyBox": 1}, "ban": []},
		{"room": "P11", "req": {&"MoleEnemy": 3}, "ban": [&"RoachEnemy", &"BatEnemy"]},
		{"room": "P14", "req": {&"RegularRat": 2, &"CannibalApexRat": 1}, "ban": []},
		{"room": "R15", "req": {&"RatKingBoss": 1, &"RegularRat": 2, &"CannibalApexRat": 1}, "ban": []},
	]
	for spec in checks:
		_reset_gs(gs)
		var rname: String = String(spec["room"])
		var rm: Node = (load("res://scenes/rooms/ch01/%s.tscn" % rname) as PackedScene).instantiate()
		root.add_child(rm)
		var req: Dictionary = spec["req"] as Dictionary
		for cls in req.keys():
			var got: int = _count_class(rm, cls as StringName)
			if got < int(req[cls]):
				rm.free()
				return _fail(rname + " missing " + String(cls) + " got=" + str(got))
		for bad in (spec["ban"] as Array):
			if _count_class(rm, bad as StringName) > 0:
				rm.free()
				return _fail(rname + " contains forbidden " + String(bad))
		if rname == "P10":
			var box: Node = rm.get_node_or_null("PebbleSupplyBox")
			if box == null or int(box.call(&"collect_now", rm.get_node("Player"))) != 8:
				rm.free()
				return _fail("P10 PebbleSupplyBox did not grant 8 pebbles")
		rm.free()
	return true


func _count_class(node: Node, target: StringName) -> int:
	var n: int = 0
	var scr: Script = node.get_script() as Script
	if scr != null and scr.get_global_name() == target:
		n += 1
	for ch in node.get_children():
		n += _count_class(ch, target)
	return n


func _add_rect_solid(parent_body: StaticBody2D, pos: Vector2, sz: Vector2) -> void:
	var cs := CollisionShape2D.new()
	var rect := RectangleShape2D.new()
	rect.size = sz
	cs.shape = rect
	cs.position = pos
	parent_body.add_child(cs)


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
