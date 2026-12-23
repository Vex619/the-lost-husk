extends SceneTree
## Phase 1 headless movement, wall-jump, Silksong transitions, damped lantern, and surface metadata suite.
## Strict GDScript 2.0 static typing, zero coroutines (driven via SceneTree._physics_process).

const ALL_ACTIONS: Array[StringName] = [
	&"move_left", &"move_right", &"move_up", &"move_down", &"jump", &"attack",
]

var _arena: Node2D = null
var _player: PlayerFSM = null
var _ad: Node = null
var _failures: Array[String] = []
var _stage: int = 0
var _tick: int = 0
var _wk_before: int = 0
var _steps_before: int = 0
var _saw_run_anim: bool = false
var _saw_land_anim: bool = false
var _lantern_before_flip_x: float = 0.0
var _lantern_flip_checked: bool = false
var _wall_jump_fired_frame: int = -1
var _landed_ticks: int = 0
var _ready_to_step: bool = false
var _passed_checks: int = 0
var _test_crawler: Node2D = null
var _r12_room: Node = null
var _r12_player: PlayerFSM = null
var _sanity_after_first: float = 0.0


func _init() -> void:
	call_deferred(&"_setup")


func _setup() -> void:
	_ad = root.get_node_or_null("AudioDirector")
	_check(_ad != null, "AudioDirector autoload missing")
	var gs: Node = root.get_node_or_null("GameState")
	if gs != null:
		gs.set(&"sanity", 100.0)
		gs.set(&"chapter01_complete", false)
		gs.set(&"current_room_id", &"R1")
	if _ad != null and _ad.has_method(&"reset_audio_state"):
		_ad.call(&"reset_audio_state")
	if _ad != null and _ad.has_method(&"enter_room"):
		_ad.call(&"enter_room", "R1")

	_arena = Node2D.new()
	_arena.name = "Phase1MovementArena"
	root.add_child(_arena)

	# Stone floor spanning x = -1200 .. 1700, top at y = 0
	_add_static_box("FloorStone", Vector2(250.0, 16.0), Vector2(2900.0, 32.0), &"")
	# Metal grate floor spanning x = 1700 .. 3600, top at y = 0
	_add_static_box("FloorMetalGrate", Vector2(2650.0, 16.0), Vector2(1900.0, 32.0), &"metal_grate")
	# Right wall: left face at x = 120
	_add_static_box("RightWall", Vector2(136.0, -300.0), Vector2(32.0, 800.0), &"")
	# Left wall: right face at x = -120
	_add_static_box("LeftWall", Vector2(-136.0, -300.0), Vector2(32.0, 800.0), &"")

	var player_ps: PackedScene = load("res://scenes/player.tscn") as PackedScene
	_check(player_ps != null, "Failed to load res://scenes/player.tscn")
	if player_ps == null or _ad == null:
		_finish()
		return
	_player = player_ps.instantiate() as PlayerFSM
	_check(_player != null, "Player scene root is not PlayerFSM")
	if _player == null:
		_finish()
		return
	_player.sanity_drain_paused = true
	_arena.add_child(_player)

	_release_all()
	_stage = 10
	_tick = 0
	_ready_to_step = true


func _add_static_box(node_name: String, center: Vector2, size: Vector2, surface_meta: StringName) -> StaticBody2D:
	var body := StaticBody2D.new()
	body.name = node_name
	body.position = center
	if surface_meta != &"":
		body.set_meta(&"surface_type", surface_meta)
	var col := CollisionShape2D.new()
	var rect := RectangleShape2D.new()
	rect.size = size
	col.shape = rect
	body.add_child(col)
	_arena.add_child(body)
	return body


func _release_all() -> void:
	for act: StringName in ALL_ACTIONS:
		if InputMap.has_action(act) and Input.is_action_pressed(act):
			Input.action_release(act)


func _reset_player(pos: Vector2, vel: Vector2, next_state: PlayerFSM.State, face: float = 1.0) -> void:
	_release_all()
	_player.position = pos
	_player.velocity = vel
	_player.facing_direction = face
	_player.set(&"_wall_coyote_timer", 0.0)
	_player.set(&"_wall_stick_timer", 0.0)
	_player.set(&"_wall_jump_lock_timer", 0.0)
	_player.set(&"_jump_buffer_timer", 0.0)
	_player.set(&"_last_wall_normal_x", 0.0)
	_player.set(&"_last_air_vy", 0.0)
	_player.call(&"_clear_transition_anim")
	_player.transition_to(next_state)
	_player.reset_physics_interpolation()
	_player.force_update_transform()


func _check(cond: bool, msg: String) -> void:
	if cond:
		_passed_checks += 1
	else:
		_failures.append(msg)
		printerr("FAIL: " + msg)


func _finish() -> bool:
	_ready_to_step = false
	_release_all()
	if _test_crawler != null and is_instance_valid(_test_crawler):
		_test_crawler.free()
		_test_crawler = null
	if _r12_room != null and is_instance_valid(_r12_room):
		if _r12_room.get_parent() == root:
			root.remove_child(_r12_room)
		_r12_room.free()
		_r12_room = null
		_r12_player = null
	if _arena != null and is_instance_valid(_arena):
		root.remove_child(_arena)
		_arena.free()
		_arena = null
	if _failures.is_empty():
		print("PASS: verify_phase1_movement (%d checks: T1 W+A simultaneous, T2 A-3f-before-W, T3 W-buffered-3f, T4 run_start/run/steps/turn/lantern/run_stop/land, T5 metal_grate meta, T6 crawler dmg/phantom/R12 barrier/boss bar)" % _passed_checks)
		quit(0)
	else:
		printerr("FAIL: verify_phase1_movement (%d failures, %d passed)" % [_failures.size(), _passed_checks])
		quit(1)
	return true


func _physics_process(_delta: float) -> bool:
	if not _ready_to_step:
		return false
	if _tick > 240:
		_check(false, "Timed out in stage %d" % _stage)
		return _finish()

	match _stage:
		# --- Test 1: W+A simultaneous on right wall ---
		10:
			# Allow 2 physics frames for broadphase registration + clean airborne state.
			_tick += 1
			if _tick == 1:
				_reset_player(Vector2(102.0, -220.0), Vector2(0.0, 60.0), PlayerFSM.State.FALL, 1.0)
			elif _tick >= 3:
				_wk_before = int(_ad.call(&"get_wall_kick_count"))
				Input.action_press(&"move_right")
				_stage = 11
				_tick = 0
		11:
			_tick += 1
			if (_player.current_state == PlayerFSM.State.WALL_SLIDE and _tick >= 4) or _tick >= 20:
				_check(_player.current_state == PlayerFSM.State.WALL_SLIDE, "T1 setup: expected WALL_SLIDE, got %s (pos=%s, wl=%s, flr=%s)" % [PlayerFSM.State.keys()[_player.current_state], str(_player.position), str(_player.is_on_wall_only()), str(_player.is_on_floor())])
				Input.action_release(&"move_right")
				Input.action_press(&"move_left")
				Input.action_press(&"jump")
				_stage = 12
				_tick = 0
		12:
			# Input.action_press inside SceneTree._physics_process sets is_action_just_pressed on frame N+1,
			# so Player._physics_process consumes the buffered jump by frame N+2.
			_tick += 1
			if _tick < 2:
				return false
			_check(_player.current_state == PlayerFSM.State.JUMP, "T1: expected JUMP state, got %s (pos=%s, flr=%s)" % [PlayerFSM.State.keys()[_player.current_state], str(_player.position), str(_player.is_on_floor())])
			_check(_player.velocity.x <= -300.0, "T1: expected vx <= -300.0, got %.2f" % _player.velocity.x)
			_check(_player.velocity.y <= -600.0, "T1: expected vy <= -600.0, got %.2f" % _player.velocity.y)
			_check(_player.facing_direction == -1.0, "T1: expected facing -1.0, got %.2f" % _player.facing_direction)
			_check(int(_ad.call(&"get_wall_kick_count")) == _wk_before + 1, "T1: wall_kick_count did not increment (%d -> %d)" % [_wk_before, int(_ad.call(&"get_wall_kick_count"))])
			_stage = 20
			_tick = 0

		# --- Test 2: A pressed 3 frames BEFORE W on right wall ---
		20:
			_reset_player(Vector2(102.0, -220.0), Vector2(0.0, 60.0), PlayerFSM.State.FALL, 1.0)
			_wk_before = int(_ad.call(&"get_wall_kick_count"))
			Input.action_press(&"move_right")
			_stage = 21
			_tick = 0
		21:
			_tick += 1
			if (_player.current_state == PlayerFSM.State.WALL_SLIDE and _tick >= 4) or _tick >= 20:
				_check(_player.current_state == PlayerFSM.State.WALL_SLIDE, "T2 setup: expected WALL_SLIDE, got %s" % PlayerFSM.State.keys()[_player.current_state])
				Input.action_release(&"move_right")
				Input.action_press(&"move_left")
				_stage = 22
				_tick = 0
		22:
			_tick += 1
			if _tick >= 3:
				Input.action_press(&"jump")
				_stage = 23
				_tick = 0
		23:
			_tick += 1
			if _tick < 2:
				return false
			_check(_player.current_state == PlayerFSM.State.JUMP, "T2: expected JUMP state after A-3f-before-W, got %s" % PlayerFSM.State.keys()[_player.current_state])
			_check(_player.velocity.x <= -300.0, "T2: expected vx <= -300.0, got %.2f" % _player.velocity.x)
			_check(_player.velocity.y <= -600.0, "T2: expected vy <= -600.0, got %.2f" % _player.velocity.y)
			_check(_player.facing_direction == -1.0, "T2: expected facing -1.0, got %.2f" % _player.facing_direction)
			_check(int(_ad.call(&"get_wall_kick_count")) == _wk_before + 1, "T2: wall_kick_count did not increment (%d -> %d)" % [_wk_before, int(_ad.call(&"get_wall_kick_count"))])
			_stage = 30
			_tick = 0

		# --- Test 3: W buffered 3 frames BEFORE touching right wall ---
		30:
			# Right wall left face at x=120, capsule radius=16 -> wall contact at x=104, probe=4px -> x=100.
			# Place at x=96 (24px left of wall, 8px clear of wall / 4px clear of probe) moving right at 120 px/s (2px/frame).
			_reset_player(Vector2(96.0, -240.0), Vector2(120.0, 120.0), PlayerFSM.State.FALL, 1.0)
			_wk_before = int(_ad.call(&"get_wall_kick_count"))
			_wall_jump_fired_frame = -1
			Input.action_press(&"move_right")
			_stage = 31
			_tick = 0
		31:
			_tick += 1
			if _tick == 1:
				Input.action_press(&"jump")
			if int(_ad.call(&"get_wall_kick_count")) > _wk_before:
				_wall_jump_fired_frame = _tick
				_check(_wall_jump_fired_frame >= 2, "T3: wall-jump fired too early (tick=%d, before contact buffer test)" % _wall_jump_fired_frame)
				_check(_player.current_state == PlayerFSM.State.JUMP, "T3: expected JUMP state on buffered wall-jump, got %s" % PlayerFSM.State.keys()[_player.current_state])
				_check(_player.velocity.x <= -300.0, "T3: expected vx <= -300.0, got %.2f" % _player.velocity.x)
				_check(_player.velocity.y <= -600.0, "T3: expected vy <= -600.0, got %.2f" % _player.velocity.y)
				_check(_player.facing_direction == -1.0, "T3: expected facing -1.0, got %.2f" % _player.facing_direction)
				_stage = 40
				_tick = 0
			elif _tick >= 12:
				_check(false, "T3: buffered jump never triggered wall-jump (x=%.2f, vx=%.2f, vy=%.2f, state=%s)" % [_player.position.x, _player.velocity.x, _player.velocity.y, PlayerFSM.State.keys()[_player.current_state]])
				_stage = 40
				_tick = 0

		# --- Test 4: Silksong transitions + damped lantern + contact-frame footsteps ---
		40:
			_reset_player(Vector2(400.0, 0.0), Vector2.ZERO, PlayerFSM.State.IDLE, 1.0)
			_saw_run_anim = false
			_saw_land_anim = false
			_lantern_flip_checked = false
			_steps_before = int(_ad.call(&"get_footstep_count"))
			_stage = 41
			_tick = 0
		41:
			_tick += 1
			if _tick >= 3 and _player.is_on_floor():
				Input.action_press(&"move_right")
				_stage = 42
				_tick = 0
		42:
			_check(_player.get_active_animation() == &"run_start", "T4a: expected run_start on frame 1 of running, got %s" % String(_player.get_active_animation()))
			_stage = 43
			_tick = 0
		43:
			_tick += 1
			if _player.get_active_animation() == &"run":
				_saw_run_anim = true
			if _saw_run_anim and absf(_player.velocity.x) >= _player.move_speed * 0.9 and int(_ad.call(&"get_footstep_count")) > _steps_before:
				_lantern_before_flip_x = _player.lantern_light.position.x
				Input.action_release(&"move_right")
				Input.action_press(&"move_left")
				_stage = 44
				_tick = 0
			elif _tick >= 120:
				_check(_saw_run_anim, "T4b: never entered run animation (last=%s, vx=%.2f)" % [String(_player.get_active_animation()), _player.velocity.x])
				_check(int(_ad.call(&"get_footstep_count")) > _steps_before, "T4b: no contact-frame footsteps fired during run (%d -> %d)" % [_steps_before, int(_ad.call(&"get_footstep_count"))])
				_stage = 45
				_tick = 0
		44:
			_tick += 1
			if _tick == 1:
				_check(_player.get_active_animation() == &"turn", "T4c: expected turn on sharp reversal, got %s" % String(_player.get_active_animation()))
			elif _tick == 2:
				# 1 frame after facing_direction flipped to -1.0, LanternLight target flipped to ~+26+.
				# Verify damped trailing: it must NOT snap instantaneously to target (+26.0 * -facing).
				var snap_target_x: float = -26.0 * _player.facing_direction
				var cur_lx: float = _player.lantern_light.position.x
				_check(absf(cur_lx - snap_target_x) > 10.0 and cur_lx < snap_target_x - 10.0, "T4f: LanternLight snapped too fast on flip (before=%.2f, now=%.2f, target=%.2f)" % [_lantern_before_flip_x, cur_lx, snap_target_x])
				_lantern_flip_checked = true
				Input.action_release(&"move_left")
				Input.action_press(&"move_right")
				_stage = 45
				_tick = 0
		45:
			_tick += 1
			if absf(_player.velocity.x) > 220.0 and _tick >= 20:
				Input.action_release(&"move_right")
				_stage = 46
				_tick = 0
			elif _tick >= 90:
				_check(false, "T4d: failed to regain speed before run_stop (vx=%.2f)" % _player.velocity.x)
				_stage = 47
				_tick = 0
		46:
			_check(_player.get_active_animation() == &"run_stop", "T4d: expected run_stop on releasing fast run, got %s" % String(_player.get_active_animation()))
			_reset_player(Vector2(900.0, -220.0), Vector2.ZERO, PlayerFSM.State.FALL, 1.0)
			_landed_ticks = 0
			_stage = 47
			_tick = 0
		47:
			_tick += 1
			if _player.get_active_animation() == &"land":
				_saw_land_anim = true
			if _player.is_on_floor() and _tick >= 4:
				_landed_ticks += 1
				# Wait 2 frames after move_and_slide sets is_on_floor so _state_fall calls _on_landed().
				if _landed_ticks < 2:
					return false
				_check(_saw_land_anim, "T4e: expected land animation after drop from y=-220 (last=%s, st=%s)" % [String(_player.get_active_animation()), PlayerFSM.State.keys()[_player.current_state]])
				if not _lantern_flip_checked:
					_check(false, "T4f: lantern damping check was skipped")
				_stage = 50
				_tick = 0
			elif _tick >= 90:
				_check(false, "T4e: player never landed from y=-220 (y=%.2f)" % _player.position.y)
				_stage = 50
				_tick = 0

		# --- Test 5: Surface metadata override (metal_grate) ---
		50:
			_reset_player(Vector2(2000.0, 0.0), Vector2.ZERO, PlayerFSM.State.IDLE, 1.0)
			_steps_before = int(_ad.call(&"get_footstep_count"))
			_stage = 51
			_tick = 0
		51:
			_tick += 1
			if _tick >= 3 and _player.is_on_floor():
				Input.action_press(&"move_right")
				_stage = 52
				_tick = 0
		52:
			_tick += 1
			if int(_ad.call(&"get_footstep_count")) > _steps_before:
				var last_surf: StringName = StringName(_ad.call(&"get_last_footstep_surface"))
				var col_info: String = "none"
				if _player.get_slide_collision_count() > 0:
					var c: KinematicCollision2D = _player.get_slide_collision(0)
					if c != null and c.get_collider() != null:
						col_info = "%s meta=%s norm=%s" % [str(c.get_collider().get(&"name")), str(c.get_collider().has_meta(&"surface_type")), str(c.get_normal())]
				_check(last_surf == &"metal_grate", "T5: expected footstep surface metal_grate, got %s (pos=%s, cols=%d, col0=[%s], detect=%s, tick=%d)" % [String(last_surf), str(_player.position), _player.get_slide_collision_count(), col_info, String(_player.call(&"_detect_floor_surface")), _tick])
				_stage = 60
				_tick = 0
			elif _tick >= 120:
				_check(false, "T5: no footstep fired on metal_grate floor (x=%.2f, anim=%s)" % [_player.position.x, String(_player.get_active_animation())])
				_stage = 60
				_tick = 0

		# --- Test 6: Enemy contact damage, phantom safety, R12 locked-door barrier & boss HP bar ---
		60:
			# T6a: Real HuskCrawler facing away from player on its left.
			_player.name = &"Player"
			_reset_player(Vector2(2000.0, 0.0), Vector2.ZERO, PlayerFSM.State.IDLE, 1.0)
			_player.set_sanity(100.0)
			_player.set(&"_poison_timer", 0.0)
			_player.set(&"_hurt_invuln_timer", 0.0)
			_player.set(&"_hurt_flash_timer", 0.0)
			var crawler_ps: PackedScene = load("res://scenes/enemies/husk_crawler.tscn") as PackedScene
			_test_crawler = crawler_ps.instantiate() as Node2D
			_test_crawler.position = Vector2(2035.0, 0.0)
			_test_crawler.set(&"_direction", 1.0)
			_arena.add_child(_test_crawler)
			_stage = 61
			_tick = 0
		61:
			_tick += 1
			if _tick == 2:
				_check(_player.sanity <= 88.0, "T6a: expected HuskCrawler facing away to deal >=12 sanity damage, got sanity=%.2f" % _player.sanity)
				_check(_player.velocity.x < -100.0, "T6a: expected leftward knockback away from crawler, got vx=%.2f" % _player.velocity.x)
				_check(_player.is_hurt_invulnerable(), "T6a: expected hurt i-frames active after hit")
				_sanity_after_first = _player.sanity
				_test_crawler.position = _player.position
				_test_crawler.set(&"_contact_timer", 0.0)
			elif _tick >= 5:
				_check(is_equal_approx(_player.sanity, _sanity_after_first), "T6a: expected i-frames to block second hit (%.2f -> %.2f)" % [_sanity_after_first, _player.sanity])
				_arena.remove_child(_test_crawler)
				_test_crawler.free()
				_test_crawler = null
				_stage = 62
				_tick = 0
		62:
			# T6b: Phantom HuskCrawler deals ZERO damage.
			_reset_player(Vector2(2000.0, 0.0), Vector2.ZERO, PlayerFSM.State.IDLE, 1.0)
			_player.set_sanity(100.0)
			_player.set(&"_poison_timer", 0.0)
			_player.set(&"_hurt_invuln_timer", 0.0)
			_player.set(&"_hurt_flash_timer", 0.0)
			var phantom_ps: PackedScene = load("res://scenes/enemies/husk_crawler.tscn") as PackedScene
			_test_crawler = phantom_ps.instantiate() as Node2D
			_test_crawler.set(&"is_phantom", true)
			_test_crawler.position = Vector2(2015.0, 0.0)
			_arena.add_child(_test_crawler)
			_stage = 63
			_tick = 0
		63:
			_tick += 1
			if _tick >= 4:
				_check(is_equal_approx(_player.sanity, 100.0), "T6b: phantom HuskCrawler dealt unexpected damage (sanity=%.2f)" % _player.sanity)
				if _test_crawler != null and is_instance_valid(_test_crawler):
					if _test_crawler.get_parent() == _arena:
						_arena.remove_child(_test_crawler)
					_test_crawler.free()
					_test_crawler = null
				_stage = 64
				_tick = 0
		64:
			# T6c: R12 locked ToP9 barrier keeps player inside room + boss HP bar shows/hides cleanly.
			_release_all()
			if _arena != null and is_instance_valid(_arena):
				root.remove_child(_arena)
				_arena.free()
				_arena = null
				_player = null
			var gs: Node = root.get_node_or_null("GameState")
			if gs != null:
				gs.set(&"r12_boss_dead", false)
				gs.set(&"next_spawn", &"from_p9")
				gs.set(&"sanity", 100.0)
			var r12_ps: PackedScene = load("res://scenes/rooms/ch01/R12.tscn") as PackedScene
			_r12_room = r12_ps.instantiate()
			root.add_child(_r12_room)
			_r12_player = _r12_room.get_node("Player") as PlayerFSM
			_r12_player.sanity_drain_paused = true
			var shoebill: Node = _r12_room.get_node("HollowShoebillBoss")
			shoebill.call(&"take_damage", 25.0)
			_check(float(shoebill.get(&"health")) < float(shoebill.get(&"max_health")), "T6c: boss health did not decrease after take_damage(25)")
			_check(bool(_r12_room.call(&"is_boss_health_visible")), "T6c: R12 boss health bar did not appear on aggro/damage")
			_r12_player.position = Vector2(90.0, 799.0)
			_r12_player.velocity = Vector2.ZERO
			_r12_player.reset_physics_interpolation()
			_r12_player.force_update_transform()
			Input.action_press(&"move_left")
			_stage = 65
			_tick = 0
		65:
			_tick += 1
			if _tick >= 20:
				Input.action_release(&"move_left")
				_check(_r12_player.position.x > 0.0, "T6c: player slipped past locked ToP9 barrier into void (x=%.2f)" % _r12_player.position.x)
				var boss_p1: Node = _r12_room.get_node_or_null("HollowShoebillBoss")
				if boss_p1 != null:
					boss_p1.call(&"take_damage", 500.0)
				_stage = 66
				_tick = 0
		66:
			_tick += 1
			var boss_p2: Node = _r12_room.get_node_or_null("HollowShoebillBoss")
			var ready_p2: bool = boss_p2 != null and bool(boss_p2.call(&"is_phase_two"))
			if ready_p2 or boss_p2 == null or _tick >= 240:
				_check(ready_p2, "T6c: HollowShoebillBoss did not enter phase 2 after wing-sever finisher")
				if boss_p2 != null and is_instance_valid(boss_p2):
					boss_p2.call(&"take_damage", 500.0)
				_check(not bool(_r12_room.call(&"is_boss_health_visible")), "T6c: R12 boss health bar did not hide after boss death")
				var gs_clean: Node = root.get_node_or_null("GameState")
				if gs_clean != null:
					gs_clean.set(&"r12_boss_dead", false)
					gs_clean.set(&"unlocked_poison_shard", false)
				return _finish()

	return false
