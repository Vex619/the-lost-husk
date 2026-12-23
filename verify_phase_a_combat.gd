extends SceneTree
## Phase A headless verification suite (real PhysicsServer2D + Input stepping, zero await).

class MockEnemy extends CharacterBody2D:
	var hp: float = 100.0
	var hit_count: int = 0
	var last_damage: float = 0.0
	var last_kb: Vector2 = Vector2.ZERO

	func _init() -> void:
		var cs := CollisionShape2D.new()
		var rect := RectangleShape2D.new()
		rect.size = Vector2(40.0, 56.0)
		cs.shape = rect
		cs.position = Vector2(0.0, -28.0)
		add_child(cs)

	func take_damage(amount: float) -> void:
		hp -= amount
		hit_count += 1
		last_damage = amount

	func apply_knockback(vec: Vector2) -> void:
		last_kb = vec
		velocity += vec

	func is_dissolving() -> bool:
		return hp <= 0.0


var _failed: int = 0
var _stage: int = 0
var _tick: int = 0
var _gs: Node = null
var _rc_scr: Script = null
var _pbox_scr: Script = null
var _peb_scr: Script = null
var _kz_scr: Script = null

var _r1: Node = null
var _r1_player: CharacterBody2D = null
var _r1_hud: Control = null

var _arena: Node2D = null
var _player: CharacterBody2D = null
var _e1: MockEnemy = null
var _e2: MockEnemy = null
var _melee_dirs: Array[Vector2] = []
var _peb: Area2D = null
var _rpeb: Area2D = null
var _rpeb2: Area2D = null
var _target: MockEnemy = null
var _kz: Area2D = null
var _safe_pt: Vector2 = Vector2(300.0, 399.0)


func _check(cond: bool, msg: String) -> void:
	if not cond:
		printerr("FAIL: ", msg)
		_failed += 1


func _release_all() -> void:
	for act: StringName in [&"move_left", &"move_right", &"move_up", &"move_down", &"jump", &"attack", &"pebble_throw", &"heal", &"parry"]:
		if InputMap.has_action(act) and Input.is_action_pressed(act):
			Input.action_release(act)


func _free_arena() -> void:
	if _arena != null and is_instance_valid(_arena):
		root.remove_child(_arena)
		_arena.free()
	_arena = null
	_player = null


func _spawn_arena() -> void:
	_free_arena()
	_gs.set(&"hearts", 5)
	_gs.set(&"sanity", 80.0)
	_gs.set(&"pebbles", 0)
	_gs.set(&"pebble_box_collected", false)
	_gs.set(&"last_safe_position", Vector2.INF)

	_arena = Node2D.new()
	_arena.name = &"PhaseAArena"
	root.add_child(_arena)

	var floor_body := StaticBody2D.new()
	floor_body.name = &"Floor"
	var floor_cs := CollisionShape2D.new()
	var floor_rect := RectangleShape2D.new()
	floor_rect.size = Vector2(1800.0, 80.0)
	floor_cs.shape = floor_rect
	floor_cs.position = Vector2(600.0, 440.0)
	floor_body.add_child(floor_cs)
	_arena.add_child(floor_body)

	_player = (load("res://scenes/player.tscn") as PackedScene).instantiate() as CharacterBody2D
	_player.position = Vector2(300.0, 399.0)
	_arena.add_child(_player)
	_player.call(&"set_hearts", 5)
	_player.call(&"set_sanity", 80.0)
	_player.set(&"sanity_drain_paused", true)
	_player.call(&"set_last_safe_position", _player.global_position)


func _physics_process(_delta: float) -> bool:
	_tick += 1
	match _stage:
		0:
			_gs = root.get_node_or_null("GameState")
			if _gs == null:
				printerr("FAIL: GameState missing")
				quit(1)
				return true
			_rc_scr = load("res://scripts/world/rest_checkpoint.gd") as Script
			_pbox_scr = load("res://scripts/world/pebble_supply_box.gd") as Script
			_peb_scr = load("res://scripts/player/pebble_projectile.gd") as Script
			_kz_scr = load("res://scripts/world/kill_zone.gd") as Script

			# 1. InputMap actions
			for act: StringName in [&"pebble_throw", &"heal", &"parry", &"consume", &"shapeshift", &"ability_cast"]:
				_check(InputMap.has_action(act), "Missing InputMap action: %s" % String(act))

			# 2. GameState defaults + R1 HUD + RestCheckpoint full restore
			_gs.call(&"reset_run")
			_gs.set(&"_fade_phase", 0)
			_gs.set(&"_pending_scene", "")
			_check(int(_gs.get(&"hearts")) == 5, "Default hearts expected 5")
			_check(is_equal_approx(float(_gs.get(&"sanity")), 80.0), "Default Light expected 80.0")
			_check(int(_gs.get(&"pebbles")) == 0, "Default pebbles expected 0")

			_r1 = (load("res://scenes/rooms/ch01/R1.tscn") as PackedScene).instantiate()
			root.add_child(_r1)
			_r1_player = _r1.get_node("Player") as CharacterBody2D
			_r1_hud = _r1.call(&"get_player_hud") as Control
			_check(_r1_hud != null, "R1.tscn missing PlayerHUD")
			if _r1_hud != null:
				_check(int(_r1_hud.call(&"get_displayed_hearts")) == 5, "HUD hearts expected 5")
				_check(is_equal_approx(float(_r1_hud.call(&"get_displayed_light")), 80.0), "HUD light expected 80")
				_check(int(_r1_hud.call(&"get_displayed_pebbles")) == 0, "HUD pebbles expected 0")

			_r1_player.call(&"set_hearts", 2)
			_r1_player.call(&"set_sanity", 35.0)
			var shrine: Area2D = _rc_scr.new() as Area2D
			_r1.add_child(shrine)
			shrine.global_position = _r1_player.global_position
			shrine.call(&"_on_body_entered", _r1_player)
			_check(int(_gs.get(&"hearts")) == 5 and int(_r1_player.call(&"get_hearts")) == 5, "RestCheckpoint did not restore 5 Hearts")
			_check(is_equal_approx(float(_gs.get(&"sanity")), 100.0) and is_equal_approx(float(_r1_player.get(&"sanity")), 100.0), "RestCheckpoint did not restore 100 Light")

			# 3. Passive Light drain (1.25/s) + 5s zero-Light grayscale grace
			_r1_player.set(&"sanity_drain_paused", false)
			_r1_player.call(&"set_sanity", 80.0)
			for _i in range(80):
				_r1_player.call(&"_physics_process", 0.05)
			_check(absf(float(_r1_player.get(&"sanity")) - 75.0) < 0.2, "Expected 1.25/s drain (80->75), got %.2f" % float(_r1_player.get(&"sanity")))

			_r1_player.call(&"set_sanity", 0.0)
			_check(bool(_r1_player.call(&"is_in_grace_phase")), "Light=0 did not enter grace phase")
			_check(int(_r1_player.get(&"current_state")) != 6, "Light=0 killed player immediately without 5s grace")
			if _r1_hud != null:
				_check(bool(_r1_hud.call(&"is_grace_warning_visible")), "HUD missing grace warning")

			for _i in range(50):
				_r1_player.call(&"_physics_process", 0.05)
			for _i in range(25):
				_r1.call(&"_process", 0.05)
			_check(int(_r1_player.get(&"current_state")) != 6, "Player died early at 2.5s into 5s grace")
			var dr: ColorRect = _r1.get_node_or_null("SanityOverlay/DarknessVignette") as ColorRect
			var dm: ShaderMaterial = dr.material as ShaderMaterial if dr != null else null
			var gval: float = float(dm.get_shader_parameter(&"grace_grayscale")) if dm != null else 0.0
			_check(gval > 0.5, "Shader grace_grayscale did not rise (got %.2f)" % gval)

			_r1_player.call(&"restore_sanity", 25.0)
			_check(not bool(_r1_player.call(&"is_in_grace_phase")), "Restoring Light did not exit grace phase")
			if _r1_hud != null:
				_check(not bool(_r1_hud.call(&"is_grace_warning_visible")), "HUD grace warning stayed active")

			_r1_player.call(&"set_sanity", 0.0)
			for _i in range(105):
				_r1_player.call(&"_physics_process", 0.05)
			_check(int(_r1_player.get(&"current_state")) == 6, "Full 5s grace expiry did not trigger DEATH")

			root.remove_child(_r1)
			_r1.free()
			_r1 = null

			# Start arena for Focus Heal
			_spawn_arena()
			_stage = 10
			_tick = 0
		10:
			if _tick >= 10:
				_player.call(&"set_hearts", 3)
				_player.call(&"set_sanity", 80.0)
				Input.action_press(&"heal")
				_stage = 11
				_tick = 0
		11:
			# 1.0s channel at 60Hz = 60 ticks (+ margin)
			if _tick >= 68:
				Input.action_release(&"heal")
				_check(int(_player.call(&"get_hearts")) == 4, "Focus Heal did not restore +1 Heart (got %d)" % int(_player.call(&"get_hearts")))
				_check(absf(float(_player.get(&"sanity")) - 50.0) < 0.2, "Focus Heal did not spend 30 Light (got %.2f)" % float(_player.get(&"sanity")))
				# Start cancel-by-move test
				Input.action_press(&"heal")
				_stage = 12
				_tick = 0
		12:
			if _tick == 20:
				Input.action_press(&"move_right")
			elif _tick >= 24:
				_release_all()
				_check(int(_player.call(&"get_hearts")) == 4 and absf(float(_player.get(&"sanity")) - 50.0) < 0.2, "Focus Heal not cancelled by movement")
				_player.velocity = Vector2.ZERO
				_stage = 13
				_tick = 0
		13:
			if _tick == 8:
				Input.action_press(&"heal")
			elif _tick == 28:
				_player.call(&"take_heart_damage", 1, Vector2(400.0, 399.0), 0.0, false)
			elif _tick >= 32:
				_release_all()
				_check(int(_player.call(&"get_hearts")) == 3 and absf(float(_player.get(&"sanity")) - 50.0) < 0.2, "Focus Heal not cancelled by damage")
				# Blocked in grace phase
				_player.call(&"set_sanity", 0.0)
				Input.action_press(&"heal")
				_stage = 14
				_tick = 0
		14:
			if _tick >= 66:
				_release_all()
				_check(int(_player.call(&"get_hearts")) == 3 and not bool(_player.call(&"is_healing")), "Focus Heal ran during zero-Light grace phase")
				# Spawn arena for 360 Melee
				_spawn_arena()
				_stage = 20
				_tick = 0
		20:
			if _tick >= 10:
				_e1 = MockEnemy.new()
				_e1.position = _player.position + Vector2(62.0, -56.0)
				_arena.add_child(_e1)
				_e2 = MockEnemy.new()
				_e2.position = _player.position + Vector2(72.0, -40.0)
				_arena.add_child(_e2)
				_melee_dirs.clear()
				_player.connect(&"melee_attack_triggered", func(d: Vector2) -> void: _melee_dirs.append(d))
				Input.action_press(&"attack")
				_stage = 21
				_tick = 0
		21:
			if _tick == 1:
				Input.action_release(&"attack")
			if _tick >= 16:
				_check(_melee_dirs.size() == 1 and _melee_dirs[0].y < -0.2, "Melee did not auto-aim diagonally: %s" % str(_melee_dirs))
				_check(_e1.hit_count == 1 and is_equal_approx(_e1.last_damage, 35.0), "Melee e1 expected 1x35, got %dx%.1f" % [_e1.hit_count, _e1.last_damage])
				_check(_e2.hit_count == 1 and is_equal_approx(_e2.last_damage, 35.0), "Melee e2 expected 1x35, got %dx%.1f" % [_e2.hit_count, _e2.last_damage])
				_check(is_equal_approx(float(_player.get(&"sanity")), 80.0), "Melee should cost 0 Light")
				# Attempt re-attack during 0.6s cooldown (~0.27s elapsed)
				Input.action_press(&"attack")
				_stage = 22
				_tick = 0
		22:
			if _tick == 1:
				Input.action_release(&"attack")
			if _tick == 4:
				_check(_melee_dirs.size() == 1, "Melee bypassed 0.6s cooldown")
			if _tick == 30: # total elapsed ~0.82s > 0.60s
				Input.action_press(&"attack")
			if _tick == 31:
				Input.action_release(&"attack")
			if _tick >= 36:
				_check(_melee_dirs.size() == 2, "Melee not ready after 0.6s cooldown (got %d)" % _melee_dirs.size())
				# Spawn arena for Pebbles & Parry
				_spawn_arena()
				_stage = 30
				_tick = 0
		30:
			if _tick >= 10:
				var pbox: Area2D = _pbox_scr.new() as Area2D
				_arena.add_child(pbox)
				pbox.global_position = _player.global_position
				var gained: int = int(pbox.call(&"collect_now", _player))
				_check(gained == 8 and int(_gs.get(&"pebbles")) == 8, "PebbleSupplyBox expected 8, got %d/%d" % [gained, int(_gs.get(&"pebbles"))])
				_target = MockEnemy.new()
				_target.position = _player.position + Vector2(180.0, 0.0)
				_arena.add_child(_target)
				_stage = 31
				_tick = 0
		31:
			if _tick == 2:
				_peb = _player.call(&"throw_pebble_dir", Vector2.RIGHT) as Area2D
				_check(_peb != null and int(_gs.get(&"pebbles")) == 7, "Throw pebble did not decrement 8->7")
			elif _tick >= 24:
				_check(_target.hit_count == 1 and is_equal_approx(_target.last_damage, 15.0), "Pebble expected 1x15 dmg, got %dx%.1f" % [_target.hit_count, _target.last_damage])
				_check(_peb != null and is_instance_valid(_peb) and int(_peb.get(&"state")) == 1, "Hit pebble should settle as LANDED_PICKUP")
				if _peb != null and is_instance_valid(_peb):
					_player.global_position = _peb.global_position
				_stage = 32
				_tick = 0
		32:
			if _tick >= 16:
				_check(int(_gs.get(&"pebbles")) == 8, "Walking over landed pebble did not recover 7->8 (got %d)" % int(_gs.get(&"pebbles")))
				_player.position = Vector2(300.0, 399.0)
				_player.call(&"set_hearts", 5)
				_rpeb = _peb_scr.new() as Area2D
				_arena.add_child(_rpeb)
				_rpeb.call(&"launch_returned", _player.global_position + Vector2(44.0, -32.0), Vector2.LEFT, 400.0)
				_stage = 33
				_tick = 0
		33:
			if _tick >= 12:
				_check(int(_player.call(&"get_hearts")) == 4, "Returned pebble did not deal 1 Heart to unparried player (got %d)" % int(_player.call(&"get_hearts")))
				_check(is_instance_valid(_rpeb) and int(_rpeb.get(&"state")) == 1, "Returned pebble destroyed instead of settling as pickup")
				_stage = 34
				_tick = 0
		34:
			# Wait out 1.0s hurt invuln (65 ticks)
			if _tick == 68:
				Input.action_press(&"parry")
			elif _tick == 70:
				Input.action_release(&"parry")
				_check(bool(_player.get(&"is_parrying")), "Parry action did not activate is_parrying")
				_rpeb2 = _peb_scr.new() as Area2D
				_arena.add_child(_rpeb2)
				_rpeb2.call(&"launch_returned", _player.global_position + Vector2(22.0, -32.0), Vector2.LEFT, 400.0)
			elif _tick >= 80:
				_check(int(_player.call(&"get_hearts")) == 4, "Parrying player took Heart damage from returned pebble")
				_check(not bool(_player.get(&"is_parrying")), "Parry state should clear after successful parry")
				Input.action_press(&"parry")
				_stage = 35
				_tick = 0
		35:
			if _tick == 2:
				Input.action_release(&"parry")
				_check(bool(_player.get(&"is_parrying")), "Parry window did not start on second press")
			if _tick >= 16: # ~0.27s > 0.20s
				_check(not bool(_player.get(&"is_parrying")), "Parry window did not expire after 0.20s")
				_spawn_arena()
				_stage = 40
				_tick = 0
		40:
			if _tick >= 10:
				_player.set(&"sanity_drain_paused", false)
				_player.call(&"set_hearts", 5)
				_player.call(&"set_sanity", 80.0)
				_player.velocity = Vector2.ZERO
				_player.call(&"apply_poison_hit", 3.0)
				_check(int(_player.call(&"get_hearts")) == 5 and absf(_player.velocity.x) < 1.0, "Scientist poison hit dealt heart dmg or knockback")
				for _i in range(40):
					_player.call(&"_physics_process", 0.05)
				_check(absf(float(_player.get(&"sanity")) - 67.5) < 0.8, "Expected passive+poison drain ~12.5, got %.2f" % float(_player.get(&"sanity")))

				_player.set(&"sanity_drain_paused", true)
				_player.call(&"take_heart_damage", 1, _player.global_position + Vector2(-40.0, 0.0), 1.2, true)
				_check(int(_player.call(&"get_hearts")) == 4 and bool(_player.call(&"is_stunned")) and _player.velocity.x > 50.0, "Heart damage with stun+knockback failed")

				for _i in range(30):
					_player.call(&"_physics_process", 0.05)
				_player.call(&"set_last_safe_position", _safe_pt)
				_kz = _kz_scr.new() as Area2D
				_arena.add_child(_kz)
				_kz.global_position = Vector2(900.0, 600.0)
				_player.global_position = _kz.global_position
				_kz.call(&"_trigger_on_player", _player)
				_kz.call(&"_trigger_on_player", _player)
				_check(int(_player.call(&"get_hearts")) == 3, "KillZone debounce failed (got %d)" % int(_player.call(&"get_hearts")))
				_check(_player.global_position.distance_to(_safe_pt) < 4.0, "KillZone did not return player to last_safe_position")

				for _h in range(4):
					for _i in range(25):
						_player.call(&"_physics_process", 0.05)
					_player.call(&"take_heart_damage", 1, Vector2.INF, 0.0, false)
				_check(int(_player.call(&"get_hearts")) == 0 and int(_player.get(&"current_state")) == 6, "Depleting 5 Hearts did not trigger DEATH")
				_release_all()
				_free_arena()
				if _failed > 0:
					printerr("VERIFY_PHASE_A_FAILED: failures=%d" % _failed)
					quit(1)
					return true
				print("VERIFY_PHASE_A_OK: inputs=6 defaults_5_80=true grace_5s_gray=true focus_heal=true melee_360_35=true pebbles_recover=true parry_020=true poison_stun_kb=true killzone_safe=true hud=true")
				quit(0)
				return true

	return false
