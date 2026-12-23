extends SceneTree
## Phase C verification suite: corpse consumption (E), 4 Shapeshift forms
## (Roach/Bat/Mole/Rat), Guard Static Pulse & Scientist Volatile Rupture,
## invisible noclip PhantomEnemy with 2-3f attack flash, escalating 20%->93%
## probability curve independent of transform cooldown, and haunted zones.
## Strictly typed GDScript 2.0, zero coroutines.

const EXPECTED_CURVE: Array[float] = [0.20, 0.35, 0.50, 0.60, 0.70, 0.78, 0.85, 0.90, 0.93]

var _phase: int = 0
var _ticks: int = 0
var _arena: Node2D = null
var _player: CharacterBody2D = null
var _sc: Node = null
var _roach_wall_ok: bool = false
var _bat_climb_ok: bool = false
var _bat_start_y: float = 0.0
var _mole_burrow_ok: bool = false
var _rat_speed_ok: bool = false
var _phantom: CharacterBody2D = null
var _phantom_noclip_ok: bool = false
var _phantom_start_x: float = 0.0
var _failed: bool = false


func _initialize() -> void:
	# 1. InputMap actions + Phantom sprite sheet / nearest filter
	for act in [&"consume", &"shapeshift", &"ability_cast", &"slot_1", &"slot_2"]:
		if not InputMap.has_action(act):
			_fail("Missing InputMap action: " + String(act))
			return
	if load("res://assets/art/ch01/enemies/phantom_sheet.png") as Texture2D == null:
		_fail("phantom_sheet.png failed to load")
		return
	var ph_tmp: Node = (load("res://scenes/enemies/phantom.tscn") as PackedScene).instantiate()
	var ph_spr: Sprite2D = ph_tmp.get_node_or_null("Sprite2D") as Sprite2D
	if ph_spr == null or ph_spr.texture_filter != CanvasItem.TEXTURE_FILTER_NEAREST:
		_fail("phantom.tscn Sprite2D not TEXTURE_FILTER_NEAREST")
		ph_tmp.free()
		return
	ph_tmp.free()

	# Build closed arena for real-tick form & Phantom tests
	_arena = Node2D.new()
	root.add_child(_arena)
	var solids := StaticBody2D.new()
	_add_rect_solid(solids, Vector2(800.0, 620.0), Vector2(1600.0, 80.0))  # floor top=580
	_add_rect_solid(solids, Vector2(800.0, 80.0), Vector2(1600.0, 80.0))   # ceiling bot=120
	_add_rect_solid(solids, Vector2(40.0, 350.0), Vector2(80.0, 540.0))    # left wall right=80
	_add_rect_solid(solids, Vector2(760.0, 350.0), Vector2(80.0, 540.0))   # mid wall (x=720..800)
	_arena.add_child(solids)

	_player = (load("res://scenes/player.tscn") as PackedScene).instantiate() as CharacterBody2D
	_player.name = &"Player"
	_player.position = Vector2(640.0, 578.0)
	_player.set(&"sanity_drain_paused", true)
	_arena.add_child(_player)

	_phantom = (load("res://scenes/enemies/phantom.tscn") as PackedScene).instantiate() as CharacterBody2D
	_phantom.position = Vector2(860.0, 500.0) # behind mid wall at x=720..800!
	_arena.add_child(_phantom)
	_phantom_start_x = _phantom.position.x


func _physics_process(_delta: float) -> bool:
	if _failed:
		quit(1)
		return true

	if _phase == 0:
		if _ticks == 0:
			var gs0: Node = root.get_node_or_null("GameState")
			if gs0 != null:
				_reset_gs(gs0)
			_sc = _player.call(&"get_shapeshift_controller") as Node
			if _sc == null:
				_fail("PlayerFSM missing ShapeshiftController")
				return true
			# Test Roach Form wall climb + secret crack perception
			gs0.set(&"last_consumed_form", &"roach")
			_player.call(&"set_sanity", 90.0)
			if not bool(_sc.call(&"try_toggle_shapeshift")):
				_fail("Failed to enter Roach Form")
				return true
			var cap: CapsuleShape2D = (_player.get_node("CollisionShape2D") as CollisionShape2D).shape as CapsuleShape2D
			if cap.height >= 40.0:
				_fail("Roach Form did not shrink collider height: " + str(cap.height))
				return true
			Input.action_press(&"move_right")
		_ticks += 1
		if (_sc.call(&"get_surface_normal") as Vector2) != Vector2.UP:
			_roach_wall_ok = true
		if _phantom != null and _phantom.position.x < 710.0:
			_phantom_noclip_ok = true
		if _ticks >= 90 or (_roach_wall_ok and _phantom_noclip_ok):
			Input.action_release(&"move_right")
			_sc.call(&"revert_to_normal", false)
			_sc.set(&"transform_cooldown_remaining", 0.0)
			_ticks = 0
			_phase = 1
		return false

	if _phase == 1:
		if _ticks == 0:
			var gs1: Node = root.get_node_or_null("GameState")
			gs1.set(&"last_consumed_form", &"bat")
			_player.position = Vector2(360.0, 460.0)
			_player.velocity = Vector2.ZERO
			_player.call(&"set_sanity", 90.0)
			_bat_start_y = _player.position.y
			_sc.call(&"try_toggle_shapeshift")
			Input.action_press(&"move_up")
		_ticks += 1
		if _ticks == 10:
			var ph_spr: Sprite2D = _phantom.get_node("Sprite2D") as Sprite2D
			if not ph_spr.visible:
				Input.action_release(&"move_up")
				_fail("Bat Form sonar did not reveal PhantomEnemy")
				return true
			if bool(_phantom.call(&"is_visible_to_normal_player")):
				Input.action_release(&"move_up")
				_fail("Phantom sonar reveal wrongly flagged normal-player visibility")
				return true
		if _ticks >= 25:
			Input.action_release(&"move_up")
			if _player.position.y < _bat_start_y - 60.0:
				_bat_climb_ok = true
			_sc.call(&"revert_to_normal", false)
			_sc.set(&"transform_cooldown_remaining", 0.0)
			_ticks = 0
			_phase = 2
		return false

	if _phase == 2:
		if _ticks == 0:
			var gs2: Node = root.get_node_or_null("GameState")
			gs2.set(&"last_consumed_form", &"mole")
			_player.position = Vector2(360.0, 578.0)
			_player.velocity = Vector2.ZERO
			_player.call(&"set_sanity", 90.0)
			_sc.call(&"try_toggle_shapeshift")
			Input.action_press(&"move_down")
		_ticks += 1
		if _ticks >= 25:
			Input.action_release(&"move_down")
			if bool(_sc.call(&"is_mole_burrowing")) and _player.collision_mask == 0 and _player.position.y > 590.0:
				_mole_burrow_ok = true
			_sc.call(&"revert_to_normal", false)
			if _player.collision_mask != 1:
				_fail("Mole revert did not restore collision_mask = 1")
				return true
			_sc.set(&"transform_cooldown_remaining", 0.0)
			_ticks = 0
			_phase = 3
		return false

	if _phase == 3:
		if _ticks == 0:
			var gs3: Node = root.get_node_or_null("GameState")
			gs3.set(&"last_consumed_form", &"rat")
			_player.position = Vector2(300.0, 578.0)
			_player.velocity = Vector2.ZERO
			_player.call(&"set_sanity", 90.0)
			_sc.call(&"try_toggle_shapeshift")
			Input.action_press(&"move_right")
		_ticks += 1
		if absf(_player.velocity.x) >= 420.0:
			_rat_speed_ok = true
		if _ticks >= 15:
			Input.action_release(&"move_right")
			_sc.call(&"revert_to_normal", false)
			_phase = 4
		return false

	if _phase == 4:
		_phase = 5
		var ok: bool = _run_sync_checks()
		quit(0 if ok else 1)
		return true
	return false


func _run_sync_checks() -> bool:
	var gs: Node = root.get_node_or_null("GameState")
	if gs == null:
		return _fail("GameState missing")

	if not _roach_wall_ok:
		return _fail("Roach Form did not climb wall (surface normal stayed UP)")
	if not _bat_climb_ok:
		return _fail("Bat Form did not climb freely without floor")
	if not _mole_burrow_ok:
		return _fail("Mole Form did not burrow through solid floor with mask=0")
	if not _rat_speed_ok:
		return _fail("Rat Form did not achieve high ground speed (>=420)")
	if not _phantom_noclip_ok:
		return _fail("PhantomEnemy did not noclip through solid wall x=720..800")

	_arena.free()
	_arena = null
	_player = null
	_phantom = null

	# 2. Corpse consumption (0 Light / 0 Hearts), transform lockout, hit-revert, 10s duration & 3s CD
	if not _test_consumption_and_shift_rules(gs):
		return false

	# 3. Guard Static Pulse & Scientist Volatile Rupture abilities
	if not _test_abilities(gs):
		return false

	# 4. Phantom 2-3f attack flash, melee/pebble kill, +45 Light, probability curve, cooldown independence
	if not _test_phantom_rules(gs):
		return false

	# 5. Haunted zones & perception secrets in P2, P5, P11, P14 (vs safe R1)
	if not _test_rooms(gs):
		return false

	print("VERIFY_PHASE_C_OK: inputs=5 consume_0light=true forms_4=true hit_revert=true abilities_2=true phantom_flash_noclip_curve=true haunted_zones=true")
	return true


func _test_consumption_and_shift_rules(gs: Node) -> bool:
	_reset_gs(gs)
	var a := Node2D.new()
	root.add_child(a)
	var p: CharacterBody2D = (load("res://scenes/player.tscn") as PackedScene).instantiate() as CharacterBody2D
	p.name = &"Player"
	p.position = Vector2(300.0, 500.0)
	p.set(&"sanity_drain_paused", true)
	a.add_child(p)
	var sc: Node = p.call(&"get_shapeshift_controller") as Node
	var roach: CharacterBody2D = (load("res://scenes/enemies/roach.tscn") as PackedScene).instantiate() as CharacterBody2D
	roach.position = Vector2(320.0, 500.0)
	a.add_child(roach)
	roach.call(&"take_damage", 40.0) # dead corpse
	p.call(&"set_hearts", 3)
	p.call(&"set_sanity", 50.0)
	gs.set(&"sanity", 50.0)

	var ctype: StringName = StringName(p.call(&"try_consume_nearby_corpse"))
	if ctype != &"roach" or StringName(gs.get(&"last_consumed_form")) != &"roach":
		a.free()
		return _fail("Corpse consumption did not store &'roach'")
	if absf(float(p.get(&"sanity")) - 50.0) > 0.01 or int(p.get(&"hearts")) != 3:
		a.free()
		return _fail("Consuming corpse wrongly restored Light or Hearts")

	# Activate shapeshift -> costs 15 Light (50 -> 35), duration 10s
	if not bool(sc.call(&"try_toggle_shapeshift")):
		a.free()
		return _fail("Shapeshift failed to activate")
	if absf(float(p.get(&"sanity")) - 35.0) > 0.01 or absf(float(sc.get(&"form_time_remaining")) - 10.0) > 0.05:
		a.free()
		return _fail("Shapeshift Light cost (15) or duration (10s) mismatch")

	# Block consumption, healing, ability cast while transformed
	var r2: CharacterBody2D = (load("res://scenes/enemies/regular_rat.tscn") as PackedScene).instantiate() as CharacterBody2D
	r2.position = p.position
	a.add_child(r2)
	r2.call(&"take_damage", 40.0)
	if StringName(p.call(&"try_consume_nearby_corpse")) != &"":
		a.free()
		return _fail("Corpse consumption was NOT blocked while transformed")
	gs.call(&"record_consumed_corpse", &"guard")
	gs.call(&"record_consumed_corpse", &"guard")
	gs.call(&"record_consumed_corpse", &"guard")
	var ac: Node = p.call(&"get_ability_controller") as Node
	if bool(ac.call(&"try_cast_selected")):
		a.free()
		return _fail("Ability cast was NOT blocked while transformed")

	# Hit-revert restores normal capsule (height=72) & starts 3s transform CD
	p.call(&"take_heart_damage", 1, Vector2(200.0, 500.0), 0.0, false)
	var cap: CapsuleShape2D = (p.get_node("CollisionShape2D") as CollisionShape2D).shape as CapsuleShape2D
	if bool(sc.call(&"is_transformed")) or absf(cap.height - 72.0) > 0.5 or float(sc.get(&"transform_cooldown_remaining")) < 2.5:
		a.free()
		return _fail("Taking damage while transformed did not revert & restore capsule/cooldown")

	# Cannot re-transform during cooldown
	if bool(sc.call(&"try_toggle_shapeshift")):
		a.free()
		return _fail("Shapeshift allowed during transform cooldown")

	a.free()
	return true


func _test_abilities(gs: Node) -> bool:
	_reset_gs(gs)
	var a := Node2D.new()
	root.add_child(a)
	var p: CharacterBody2D = (load("res://scenes/player.tscn") as PackedScene).instantiate() as CharacterBody2D
	p.name = &"Player"
	p.position = Vector2(400.0, 500.0)
	p.set(&"sanity_drain_paused", true)
	a.add_child(p)
	var ac: Node = p.call(&"get_ability_controller") as Node
	var g: CharacterBody2D = (load("res://scenes/enemies/guard_enemy.tscn") as PackedScene).instantiate() as CharacterBody2D
	g.position = Vector2(520.0, 500.0)
	a.add_child(g)

	for _i in range(3):
		gs.call(&"record_consumed_corpse", &"guard")
	for _j in range(3):
		gs.call(&"record_consumed_corpse", &"scientist")
	if not bool(gs.call(&"has_ability", &"static_pulse")) or not bool(gs.call(&"has_ability", &"volatile_rupture")):
		a.free()
		return _fail("3 Guards/Scientists did not unlock static_pulse + volatile_rupture")

	# Slot 1: Static Pulse (20 Light, 2.0s CD, 1.8s stun)
	p.call(&"set_sanity", 80.0)
	ac.call(&"select_slot", 1)
	if not bool(ac.call(&"try_cast_selected")):
		a.free()
		return _fail("Static Pulse failed to cast")
	if absf(float(p.get(&"sanity")) - 60.0) > 0.05 or int(g.get(&"current_state")) != 5:
		a.free()
		return _fail("Static Pulse cost or stun failed")
	if bool(ac.call(&"try_cast_selected")):
		a.free()
		return _fail("Static Pulse bypassed cooldown")

	# Clear CD -> Slot 2: Volatile Rupture (25 Light, 50 dmg)
	ac.call(&"step", 3.5)
	ac.call(&"select_slot", 2)
	var hp_pre: float = float(g.get(&"health"))
	if not bool(ac.call(&"try_cast_selected")):
		a.free()
		return _fail("Volatile Rupture failed to cast")
	if absf(float(p.get(&"sanity")) - 35.0) > 0.05 or absf((hp_pre - float(g.get(&"health"))) - 50.0) > 0.05:
		a.free()
		return _fail("Volatile Rupture cost (25) or dmg (50) mismatch")

	a.free()
	return true


func _test_phantom_rules(gs: Node) -> bool:
	_reset_gs(gs)
	# Verify probability curve & cooldown independence
	for i in range(EXPECTED_CURVE.size()):
		gs.set(&"phantom_stage", i)
		if absf(float(gs.call(&"get_phantom_spawn_probability")) - EXPECTED_CURVE[i]) > 0.001:
			return _fail("Phantom prob curve mismatch at stage " + str(i))
	gs.set(&"phantom_stage", 0)
	gs.set(&"phantom_cooldown_remaining", 0.0)
	gs.set(&"active_shapeshift_phantom", false)
	if not bool(gs.call(&"roll_phantom_spawn", 0.05)):
		return _fail("Phantom roll 0.05 < 0.20 should have spawned")
	if int(gs.get(&"phantom_stage")) != 1 or not bool(gs.get(&"active_shapeshift_phantom")):
		return _fail("Phantom spawn did not advance stage / set active flag")
	# Subsequent roll during 45s cooldown must NOT spawn or advance stage
	gs.call(&"notify_phantom_killed", true)
	if bool(gs.call(&"roll_phantom_spawn", 0.01)) or int(gs.get(&"phantom_stage")) != 1:
		return _fail("Phantom cooldown did not block spawn/stage stacking")
	# Tick cooldown past 45s -> next roll succeeds and advances to stage 2
	gs.call(&"tick_phantom_cooldown", 46.0)
	if not bool(gs.call(&"roll_phantom_spawn", 0.10)) or int(gs.get(&"phantom_stage")) != 2:
		return _fail("Phantom did not roll cleanly after cooldown expired")

	# Phantom 2-3f attack flash + damage + Pebble kill + +45 Light + non-consumable
	_reset_gs(gs)
	var a := Node2D.new()
	root.add_child(a)
	var p: CharacterBody2D = (load("res://scenes/player.tscn") as PackedScene).instantiate() as CharacterBody2D
	p.name = &"Player"
	p.position = Vector2(300.0, 500.0)
	p.set(&"sanity_drain_paused", true)
	a.add_child(p)
	var ph: CharacterBody2D = (load("res://scenes/enemies/phantom.tscn") as PackedScene).instantiate() as CharacterBody2D
	ph.position = Vector2(340.0, 500.0)
	ph.set(&"is_shapeshift_spawned", true)
	a.add_child(ph)
	gs.set(&"active_shapeshift_phantom", true)
	if bool(ph.call(&"is_visible_to_normal_player")):
		a.free()
		return _fail("Phantom started visible to normal player")
	ph.call(&"trigger_attack_flash_now")
	if not bool(ph.call(&"is_visible_to_normal_player")) or int(ph.call(&"get_flash_frames_remaining")) != 3:
		a.free()
		return _fail("Phantom attack flash did not start at 3 visible frames")
	for _f in range(3):
		ph.call(&"_physics_process", 1.0 / 60.0)
	if bool(ph.call(&"is_visible_to_normal_player")) or int(p.get(&"hearts")) != 4:
		a.free()
		return _fail("Phantom flash did not deal 1 Heart and return invisible after 3 frames")
	# Kill with Pebble + Melee -> +45 Light & clears active_shapeshift_phantom
	gs.set(&"sanity", 40.0)
	var peb_scr: GDScript = load("res://scripts/player/pebble_projectile.gd") as GDScript
	var peb: Area2D = peb_scr.new() as Area2D
	peb.set(&"source_player", p)
	a.add_child(peb)
	peb.call(&"_handle_body_hit", ph)
	if is_instance_valid(peb):
		peb.free()
	ph.call(&"take_damage", 80.0)
	if absf(float(gs.get(&"sanity")) - 85.0) > 0.05 or bool(gs.get(&"active_shapeshift_phantom")):
		a.free()
		return _fail("Phantom kill did not award +45 Light or clear active_shapeshift_phantom")
	if ph.is_in_group(&"consumable_corpse"):
		a.free()
		return _fail("Phantom must NOT be consumable as a transformation form")
	a.free()
	return true


func _test_rooms(gs: Node) -> bool:
	_reset_gs(gs)
	var p11: Node = (load("res://scenes/rooms/ch01/P11.tscn") as PackedScene).instantiate()
	root.add_child(p11)
	if not bool(p11.get(&"is_haunted_zone")) or p11.get_node_or_null("BuriedSecret") == null:
		p11.free()
		return _fail("P11 missing haunted zone flag or BuriedSecret")
	p11.free()

	_reset_gs(gs)
	var p14: Node = (load("res://scenes/rooms/ch01/P14.tscn") as PackedScene).instantiate()
	root.add_child(p14)
	var pd: Node = p14.call(&"get_phantom_director") as Node
	if not bool(p14.get(&"is_haunted_zone")) or pd == null or pd.call(&"get_active_phantom") == null:
		p14.free()
		return _fail("P14 missing natural PhantomDirector spawn")
	p14.free()

	_reset_gs(gs)
	var r1: Node = (load("res://scenes/rooms/ch01/R1.tscn") as PackedScene).instantiate()
	root.add_child(r1)
	var r1_pd: Node = r1.call(&"get_phantom_director") as Node
	if bool(r1.get(&"is_haunted_zone")) or (r1_pd != null and r1_pd.call(&"get_active_phantom") != null):
		r1.free()
		return _fail("R1 should not be a haunted zone or spawn a Phantom")
	r1.free()

	_reset_gs(gs)
	var p2: Node = (load("res://scenes/rooms/ch01/P2.tscn") as PackedScene).instantiate()
	root.add_child(p2)
	if p2.get_node_or_null("SecretCrack") == null:
		p2.free()
		return _fail("P2 missing SecretCrack")
	p2.free()

	_reset_gs(gs)
	var p5: Node = (load("res://scenes/rooms/ch01/P5.tscn") as PackedScene).instantiate()
	root.add_child(p5)
	if p5.get_node_or_null("SoundEcho") == null:
		p5.free()
		return _fail("P5 missing SoundEcho")
	p5.free()

	return true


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
